# {
#   責務: [slide_tests: スライディング開始（拒否条件・向き・残り秒）と弾き飛ばしによるボール解放（こぼれ球・予約キック取消・判断待ち）がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [タックルの判定・反則の呼出し・ボール奪取は対象外です。滑り開始と弾き飛ばしの解放だけを照合します]
# }
extends SceneTree

const TOLERANCE: float = 1e-9

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_same: 二つの値が一致するかを数値は許容差付きで記録します]
#   処理: [1: 配列は要素ごと; 2: 辞書はキーごと; 3: 数値は相対許容差; 4: それ以外は等価比較]
#   引数: [actual: Godotの値; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _same(actual: Variant, expected: Variant, label: String) -> void:
	if expected is Array:
		var actual_array: Array = actual as Array
		_assertions += 1
		if actual_array.size() != (expected as Array).size():
			_failures += 1
			push_error(label + ": size")
			return
		for index: int in actual_array.size():
			_same(actual_array[index], (expected as Array)[index], label + "[%d]" % index)
		return
	if expected is Dictionary:
		var actual_dictionary: Dictionary = actual as Dictionary
		_assertions += 1
		if actual_dictionary.size() != (expected as Dictionary).size():
			_failures += 1
			push_error(label + ": keys")
			return
		for key: String in expected:
			_same(actual_dictionary.get(key), (expected as Dictionary)[key], label + "." + key)
		return
	_assertions += 1
	var ok: bool = false
	if expected is float or expected is int:
		ok = actual != null and absf((actual as float) - (expected as float)) <= TOLERANCE * maxf(1.0, absf(expected as float))
	else:
		ok = actual == expected
	if not ok:
		_failures += 1
		push_error("%s: %s != %s" % [label, actual, expected])


# {
#   責務: [_run: 滑り開始と弾き飛ばしの全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 滑り開始を再生; 3: 弾き飛ばしを再生; 4: 結果を出力]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--fixture":
		quit(2)
		return
	var parsed: Dictionary = StrictJsonReader.read_file(args[1])
	_assertions += 1
	if not (parsed["error"] as String).is_empty():
		_failures += 1
	else:
		var data: Dictionary = parsed["data"] as Dictionary
		var slide: Dictionary = data["slide"] as Dictionary
		for item: Dictionary in slide["slides"] as Array:
			_replay_slide(data["input"] as Dictionary, item)
		for item: Dictionary in slide["knockbacks"] as Array:
			_replay_knockback(data["input"] as Dictionary, item)
		_replay_bands(slide["bands"] as Dictionary)
	print("KADOCALCIO_SLIDE_TESTS: %d assertions, %d failures; tackle judgement (contest, foul call) and AI ball recovery NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_kernel_players: 新しい核を作り、試合状態と識別名から選手への対応を返します]
#   処理: [1: 核を開始し失敗を記録; 2: 両チームの全選手を識別名で集める]
#   引数: [input: 正式試合入力]
#   戻り値: [Dictionary: {"state": MatchState, "players": Dictionary}。失敗時はstateがnull]
# }
func _kernel_players(input: Dictionary) -> Dictionary:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return {"state": null, "players": {}}
	var players: Dictionary = {}
	for team: TeamState in [kernel._state.home, kernel._state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	return {"state": kernel._state, "players": players}


# {
#   責務: [_slide_snapshot: 滑り開始に関係する身体状態を参照と同じ形で写します]
#   処理: [1: 残り秒・クールダウン・向き・未済フラグ・転倒を取る]
#   引数: [player: 選手状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _slide_snapshot(player: PlayerState) -> Dictionary:
	var body: PlayerBodyState = player.body
	return {"slide_timer": body.slide_timer, "slide_cooldown": body.slide_cooldown,
		"slide_direction": [body.slide_direction_x, body.slide_direction_y],
		"slide_kick_used": body.slide_kick_used, "slide_foul_checked": body.slide_foul_checked,
		"slide_duration": body.slide_duration, "fallen_timer": body.fallen_timer}


# {
#   責務: [_replay_slide: 一つの滑り開始ケースを新しい核で再生し、開始の可否と開始後の状態を参照と比べます]
#   処理: [1: 拒否条件を参照と同じ式で設定; 2: 開始前の状態を比べ; 3: 選手位置からの目標で開始; 4: 結果と開始後を比べる]
#   引数: [input: 正式試合入力; item: 滑り開始ケース]
#   戻り値: [void]
# }
func _replay_slide(input: Dictionary, item: Dictionary) -> void:
	var setup: Dictionary = _kernel_players(input)
	var label: String = "slide/%s/%s" % [item["player"], item["block"]]
	if setup["state"] == null:
		return
	var player: PlayerState = (setup["players"] as Dictionary)[item["player"] as String] as PlayerState
	var block: String = item["block"] as String
	player.body.slide_timer = item["slide_timer"] as float if block == "sliding" else 0.0
	player.body.slide_cooldown = 1.5 if block == "cooldown" else 0.0
	player.body.z = 4.0 if block == "airborne" else 0.0
	player.body.fallen_timer = 0.3 if block == "fallen" else 0.0
	_same(_slide_snapshot(player), item["before"], label + "/before")
	var offset: Array = item["offset"] as Array
	var target_x: float = player.position.x + (offset[0] as float)
	var target_y: float = player.position.y + (offset[1] as float)
	_same([target_x, target_y], item["target"], label + "/target")
	var started: bool = PlayerBodySystem.start_slide(player, target_x, target_y)
	_same(started, item["started"], label + "/started")
	_same(_slide_snapshot(player), item["after"], label + "/after")


# {
#   責務: [_knockback_snapshot: 弾き飛ばし後のボールと予約・選手の動作を参照と同じ形で写します]
#   処理: [1: ボールの位置・速度・所有・解放フィールドを取る; 2: 予約・判断待ち・動作の残りを取る]
#   引数: [state: 試合状態; owner: 弾き飛ばされた選手]
#   戻り値: [Dictionary: 比較用の値]
# }
func _knockback_snapshot(state: MatchState, owner: PlayerState) -> Dictionary:
	var ball: BallState = state.ball
	var recovery_name: String = "NONE"
	if ball.recovery_team != null:
		recovery_name = "HOME" if ball.recovery_team == state.home else "AWAY"
	return {"position": [ball.position.x, ball.position.y, ball.position.z],
		"velocity": [ball.velocity.x, ball.velocity.y, ball.velocity.z],
		"owner": _identity(ball.owner), "last_touch": _identity(ball.last_touch), "intended": _identity(ball.intended),
		"recovery_team": recovery_name, "decision_timer": state.decision_timer,
		"pending": null if state.pending_kick.is_empty() else state.pending_kick["command"],
		"kick_active": owner.body.kick_motion_active, "kick_elapsed": owner.body.kick_motion_elapsed,
		"curve_acceleration": ball.curve_acceleration, "knuckle_amplitude": ball.knuckle_amplitude,
		"flight_type": ball.flight_type, "recovery_timer": ball.recovery_timer, "pickup_lock": ball.pickup_lock,
		"eye_contact_bonus": ball.eye_contact_bonus, "catch_forbidden": ball.catch_forbidden,
		"last_keeper_response": ball.last_keeper_response}


# {
#   責務: [_identity: 選手を識別名へ変換し、いなければnullを返します]
#   処理: [1: nullならnull; 2: 識別名を返す]
#   引数: [player: 選手またはnull]
#   戻り値: [Variant: 識別名またはnull]
# }
func _identity(player: PlayerState) -> Variant:
	if player == null:
		return null
	return player.identity


# {
#   責務: [_replay_knockback: 一つの弾き飛ばしケースを新しい核で再生し、予約の開始結果と解放後の状態を参照と比べます]
#   処理: [1: 保持者へボールを持たせ速度を設定; 2: 予約がある場合はPASSの予約を開始; 3: 回収チームと方向を指定して解放; 4: 解放後の状態を比べる]
#   引数: [input: 正式試合入力; item: 弾き飛ばしケース]
#   戻り値: [void]
# }
func _replay_knockback(input: Dictionary, item: Dictionary) -> void:
	var setup: Dictionary = _kernel_players(input)
	var label: String = "knockback/%s/%s/%s" % [item["owner"], item["actor"], item["recovery"]]
	if setup["state"] == null:
		return
	var state: MatchState = setup["state"] as MatchState
	var players: Dictionary = setup["players"] as Dictionary
	var owner: PlayerState = players[item["owner"] as String] as PlayerState
	var actor: PlayerState = players[item["actor"] as String] as PlayerState
	var target: PlayerState = players[item["target"] as String] as PlayerState
	var velocity: Array = item["velocity"] as Array
	actor.velocity.set_values(velocity[0] as float, velocity[1] as float)
	state.ball.owner = owner
	state.pending_kick.clear()
	# Pythonの参照と同じく、開始直後の判断待ちを0.0へ揃えてから解放だけを見ます。
	state.decision_timer = 0.0
	if item["pending"] as bool:
		var begun: bool = PendingKickSystem.begin(state, owner, "PASS", target, null, 0.0, "")
		_same(begun, item["begun"], label + "/begun")
	var recovery: TeamState = null
	if item["recovery"] == "HOME":
		recovery = state.home
	elif item["recovery"] == "AWAY":
		recovery = state.away
	var direction: Array = item["direction"] as Array
	BallPossessionSystem.release_knockback(state, actor, direction[0] as float, direction[1] as float, recovery)
	_same(_knockback_snapshot(state, actor), item["result"], label + "/result")


# {
#   責務: [_replay_bands: スライディング開始距離の帯の定数と、距離ごとの開始可否を参照と比べます]
#   処理: [1: 立ちタックルとスライディングの接触距離・帯の下限と上限を比べ; 2: 距離ごとに帯の内外を比べ; 3: 帯の下限が立ちタックルの届く距離より外であることを確かめる]
#   引数: [bands: 帯の定数と距離ごとのケース]
#   戻り値: [void]
# }
func _replay_bands(bands: Dictionary) -> void:
	_same(PlayerBodySystem.STANDING_TACKLE_REACH, bands["standing_reach"], "band/standing_reach")
	_same(PlayerBodySystem.SLIDE_TACKLE_REACH, bands["slide_reach"], "band/slide_reach")
	_same(PlayerBodySystem.SLIDE_START_MIN_DISTANCE, bands["min"], "band/min")
	_same(PlayerBodySystem.SLIDE_START_MAX_DISTANCE, bands["max"], "band/max")
	for item: Dictionary in bands["cases"] as Array:
		var distance: float = item["distance"] as float
		var label: String = "band/%s" % distance
		_same(PlayerBodySystem.slide_distance_in_band(distance), item["in_band"], label + "/in_band")
		# 帯の内側なら、立ちタックルの届く距離より離れた位置からの開始になります。
		_same(distance > PlayerBodySystem.STANDING_TACKLE_REACH, item["farther_than_tackle"], label + "/farther")
		if PlayerBodySystem.slide_distance_in_band(distance):
			_same(distance > PlayerBodySystem.STANDING_TACKLE_REACH, true, label + "/band_beyond_tackle_reach")
