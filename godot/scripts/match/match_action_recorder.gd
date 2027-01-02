# {
#   責務: [MatchActionRecorder: 既存の判定が起きた場所で構造化された出来事を記録し、保持の区間と走行距離から保持・前進・持久の出来事を作ります]
#   フィールド: [META_KEY: 試合状態に記録を付けるメタ情報の名前; HOLD_SECONDS: 保持の区間を「保持」として記録する秒数; HOLD_QUALITY_SECONDS: 保持の品質が1になる秒数; PROGRESS_DISTANCE: 保持の区間で前進した距離（試合座標）の下限; PROGRESS_QUALITY_DISTANCE: 前進の品質が1になる距離; MAX_STEP_DISTANCE: 1刻みでの移動の上限（これを超える移動は再配置とみなし、走行距離に入れない）; DISTANCE_QUALITY_UNITS: 走行距離の品質が1になる距離; MAX_QUALITY: 品質の上限]
#   補足: [記録は試合状態のメタ情報として持つため、試合状態の項目・保存・ハッシュには入りません。乱数を使わず、試合状態を読むだけで記録を作ります。記録が無効（メタ情報が無い）の時は何もしません]
# }
class_name MatchActionRecorder
extends RefCounted

const META_KEY: String = "match_action_log"
const HOLD_SECONDS: float = 8.0
const HOLD_QUALITY_SECONDS: float = 20.0
const PROGRESS_DISTANCE: float = 200.0
const PROGRESS_QUALITY_DISTANCE: float = 400.0
const MAX_STEP_DISTANCE: float = 60.0
const DISTANCE_QUALITY_UNITS: float = 90000.0
const MAX_QUALITY: float = 2.0
# 役割（FW・MF・DF・GK）からゾーン名へ対応させる表（既存のゾーン名 zone_near・zone_far を使います。自陣側はDF・GK、敵陣側はMF・FW）。
const ZONE_BY_ROLE: Dictionary = {"GK": "zone_near", "DF": "zone_near", "MF": "zone_far", "FW": "zone_far"}


# {
#   責務: [attach: 試合状態へ記録を付けます（試合の項目ではなくメタ情報として付けます）]
#   処理: [1: 記録をメタ情報の名前で試合状態へ置く]
#   引数: [state: 試合状態; log: 付ける記録]
#   戻り値: [void: 試合状態へ記録を付けます]
#   副作用: [試合状態のメタ情報を一件設定します（試合の項目は変えません）]
# }
static func attach(state: MatchState, log: MatchActionLog) -> void:
	state.set_meta(META_KEY, log)


# {
#   責務: [log_of: 試合状態に付いている記録を返します]
#   処理: [1: メタ情報が無ければnullを返す; 2: 記録として返す]
#   引数: [state: 試合状態]
#   戻り値: [MatchActionLog: 記録（無効ならnull）]
# }
static func log_of(state: MatchState) -> MatchActionLog:
	if not state.has_meta(META_KEY):
		return null
	return state.get_meta(META_KEY) as MatchActionLog


# {
#   責務: [record: 主体チームの一つの出来事を、試合の記録へ加えます]
#   処理: [1: 記録が無効か主体チームが無ければ何もしない; 2: 試合時計の秒・チームID・選手IDを集めて出来事を作る; 3: 記録へ加える（上限を超えたら捨てる）]
#   引数: [state: 試合状態（時計を読む）; kind: 出来事の種類; team: 主体チーム; player: 主体の選手（無ければnull）; secondary: 副次の選手（無ければnull）; data: 補足の辞書]
#   戻り値: [void: 記録へ加えます]
#   副作用: [記録へ出来事を一件加えます（試合の状態は変えません）]
# }
static func record(state: MatchState, kind: StringName, team: TeamState, player: PlayerState, secondary: PlayerState, data: Dictionary) -> void:
	var log: MatchActionLog = log_of(state)
	if log == null or team == null:
		return
	var event: MatchActionEvent = MatchActionEvent.new(kind, state.clock.game_time, _team_id(team), _player_id(player), _player_id(secondary), data)
	log.append(event)
	# 赤いカードで退場した選手は、その時刻で出場の区間を閉じます（記録の中だけで、試合の結果は変えません）。
	if kind == &"card" and str(data.get("card", "")) == "RED" and player != null:
		log.exit_time[player] = state.clock.game_time


# {
#   責務: [observe_step: 一刻みの後に、保持の区間と走行距離を更新します（出来事は区間が終わった時だけ作ります）]
#   処理: [1: 記録が無効なら戻る; 2: 保持者から保持の区間を更新する; 3: 選手ごとに一刻みの移動を足す]
#   引数: [state: 一刻み進んだ後の試合状態]
#   戻り値: [void: 追跡の状態を更新します]
#   副作用: [記録の保持の区間と走行距離の追跡を更新します。区間が終わった時だけ記録へ加えます]
# }
static func observe_step(state: MatchState) -> void:
	var log: MatchActionLog = log_of(state)
	if log == null:
		return
	_settle_from_ball(state, log)
	_observe_possession(state, log)
	_sample_distances(state, log)


# {
#   責務: [begin_pass: 蹴ったパスを「届くのを待っているパス」として記録に1件置きます（届いたかは後の刻みで決めます）]
#   処理: [1: 記録が無効か、チーム・蹴った選手が無ければ何もしない; 2: 前の待ちを「蹴った選手が受けた」として決着させる; 3: 今回のパスを待ちとして置く]
#   引数: [state: 試合状態（時計と球を読む）; team: 蹴った選手のチーム; passer: 蹴った選手; outcome: パスの結果の文字列（CLEAN など、全ての結果を対象にする）]
#   戻り値: [void: 記録の待ちを更新します]
#   副作用: [記録の pending_pass を更新し、前の待ちが決着すれば pass_completed を1件加えます。試合状態は変えません]
# }
static func begin_pass(state: MatchState, team: TeamState, passer: PlayerState, outcome: String) -> void:
	var log: MatchActionLog = log_of(state)
	if log == null or team == null or passer == null:
		return
	_settle_pending(state, log, passer)
	log.pending_pass = {"team": team, "passer": passer, "outcome": outcome, "time": state.clock.game_time}


# {
#   責務: [end_play: プレーが切れた時（ボールが外へ出た・反則・セットプレーとスローインの開始・シュート・得点・キックオフ・ハーフタイム・試合終了）に、届いた後の決着を先にしてから待ちを消し、続いている保持の区間を切れた時点で閉じます]
#   処理: [1: 記録が無効なら何もしない; 2: 球の状態で待ちを決着させる; 3: 残った待ちは届かなかったものとして消す; 4: 続いている保持の区間を切れた時点の時間と位置で閉じる]
#   引数: [state: 試合状態]
#   戻り値: [void: 記録の待ちと保持の区間を空にします]
#   副作用: [記録の pending_pass と possession_spell を空にし、届いていれば pass_completed・保持（hold/progress）の出来事を加えます]
# }
static func end_play(state: MatchState) -> void:
	var log: MatchActionLog = log_of(state)
	if log == null:
		return
	_settle_from_ball(state, log)
	_settle_pending(state, log, null)
	# 保持の区間も切れた時点で閉じます（停止時間と再開位置を保持の秒数や前進に混ぜないため）。次の保持は新しく始めます。
	if not log.possession_spell.is_empty():
		_close_spell(state, log)


# {
#   責務: [_settle_from_ball: 球の保持者か最終接触者が蹴った選手以外になった時に、待ちのパスを決着させます]
#   処理: [1: 待ちが無ければ戻る; 2: 保持者が居れば保持者を受け手として決着させる（蹴った本人なら消す）; 3: 保持者が無く最終接触者が蹴った選手以外なら、その選手を受け手として決着させる]
#   引数: [state: 試合状態（球を読む）; log: 記録（待ちを持つ）]
#   戻り値: [void: 待ちを決着させるか、そのままにします]
#   副作用: [記録の pending_pass を空にすることがあり、届いていれば pass_completed を1件加えます]
# }
static func _settle_from_ball(state: MatchState, log: MatchActionLog) -> void:
	if log.pending_pass.is_empty():
		return
	var passer: PlayerState = log.pending_pass["passer"] as PlayerState
	var owner: PlayerState = state.ball.owner
	var touch: PlayerState = state.ball.last_touch
	if owner != null:
		_settle_pending(state, log, owner)
	elif touch != null and touch != passer:
		_settle_pending(state, log, touch)


# {
#   責務: [_settle_pending: 待ちのパスを、受けた選手で決着させます（同じチームの別の選手なら成功として記録し、それ以外は記録せず消します）]
#   処理: [1: 待ちを取り出して空にする; 2: 受け手が無い・蹴った本人・別のチームなら消すだけ; 3: 同じチームの別の選手なら pass_completed を蹴った時刻で1件加える]
#   引数: [state: 試合状態（チームの所属を読む）; log: 記録; receiver: 受けた選手（無ければnull）]
#   戻り値: [void: 待ちを空にします]
#   副作用: [記録の pending_pass を空にし、成功なら出来事を1件加えます]
# }
static func _settle_pending(state: MatchState, log: MatchActionLog, receiver: PlayerState) -> void:
	var pending: Dictionary = log.pending_pass
	log.pending_pass = {}
	if pending.is_empty() or receiver == null:
		return
	var passer: PlayerState = pending["passer"] as PlayerState
	var team: TeamState = pending["team"] as TeamState
	if receiver == passer or PassDecisionSystem.team_of(state, receiver) != team:
		return
	var event: MatchActionEvent = MatchActionEvent.new(&"pass_completed", pending["time"] as float, _team_id(team), _player_id(passer), _player_id(receiver), {"outcome": pending["outcome"] as String})
	log.append(event)


# {
#   責務: [finish: 試合の終わりの記録を作ります（保持の区間を閉じ、追跡した選手ごとに走行距離と体力の1件を作ります）]
#   処理: [1: 記録が無効か作り終えていれば戻る; 2: 続いている保持の区間を閉じる; 3: 追跡した選手の順に走行距離と体力の1件を作る; 4: 作り終えた印を立てる]
#   引数: [state: 試合状態]
#   戻り値: [void: 記録を完成させます]
#   副作用: [記録へ保持と体力の出来事を加え、作り終えた印を立てます。二度目以降は何もしません]
# }
static func finish(state: MatchState) -> void:
	var log: MatchActionLog = log_of(state)
	if log == null or log.finished:
		return
	end_play(state)
	if not log.possession_spell.is_empty():
		_close_spell(state, log)
	for track_value: Variant in log.distance_tracks:
		var track: Dictionary = track_value as Dictionary
		var player: PlayerState = track["player"] as PlayerState
		var team: TeamState = track["team"] as TeamState
		var distance: float = track["distance"] as float
		var ratio: float = player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0
		var span: Dictionary = appearance_of(state, log, player)
		record(state, &"stamina", team, player, null, {"distance": distance, "stamina_ratio": clampf(ratio, 0.0, 1.0),
			"quality": clampf(distance / DISTANCE_QUALITY_UNITS, 0.0, MAX_QUALITY),
			"entry": span["entry"], "exit": span["exit"], "minutes": MatchActionRecorder.minutes_between(span["entry"] as float, span["exit"] as float),
			"role": _role_of(player), "zone": ZONE_BY_ROLE.get(_role_of(player), "zone_near"), "tactic": str(team.choice.get("tactic", "BALANCE"))})
	log.finished = true


# {
#   責務: [record_substitution: 交代を出場の区間へ反映します（退いた選手は出た時刻、入った選手は入った時刻を記録します）]
#   処理: [1: 記録が無効か主体チームが無ければ何もしない; 2: 退いた選手の出た時刻を今の時刻にする; 3: 入った選手の入った時刻を今の時刻にする]
#   引数: [state: 試合状態（時計を読む）; team: 交代したチーム; outgoing: 退いた選手; incoming: 入った選手]
#   戻り値: [void: 記録の区間を更新します]
#   副作用: [記録の出場の区間（entry_time・exit_time）だけを変えます。試合の状態は変えません]
# }
static func record_substitution(state: MatchState, team: TeamState, outgoing: PlayerState, incoming: PlayerState) -> void:
	var log: MatchActionLog = log_of(state)
	if log == null or team == null or outgoing == null or incoming == null:
		return
	log.exit_time[outgoing] = state.clock.game_time
	log.entry_time[incoming] = state.clock.game_time


# {
#   責務: [appearance_of: 選手の出場の区間（入った時刻と出た時刻、秒）を返します]
#   処理: [1: 入った時刻は記録が無ければ0; 2: 出た時刻は記録が無ければ試合の今の時刻]
#   引数: [state: 試合状態（時計を読む）; log: 記録; player: 選手]
#   戻り値: [Dictionary: entry・exit（秒）]
# }
static func appearance_of(state: MatchState, log: MatchActionLog, player: PlayerState) -> Dictionary:
	return {"entry": log.entry_time.get(player, 0.0) as float, "exit": log.exit_time.get(player, state.clock.game_time) as float}


# {
#   責務: [minutes_between: 出場の区間（秒）から分数を返します]
#   処理: [1: 終わりから始まりを引き、負なら0にする; 2: 60で割る]
#   引数: [entry: 入った時刻（秒）; exit: 出た時刻（秒）]
#   戻り値: [float: 分数（0以上）]
# }
static func minutes_between(entry: float, exit: float) -> float:
	return maxf(0.0, exit - entry) / 60.0


# {
#   責務: [_role_of: 選手の役割（FW・MF・DF・GK）を返します]
#   処理: [1: 定義の配置の先頭を返す（無ければ空）]
#   引数: [player: 選手]
#   戻り値: [String: 役割]
# }
static func _role_of(player: PlayerState) -> String:
	var slot: Array = player.definition.slot as Array
	return str(slot[0]) if not slot.is_empty() else ""


# {
#   責務: [_observe_possession: 保持者のチームが変わった時に、前の保持の区間を閉じて新しい区間を始めます]
#   処理: [1: 保持者がいなければ区間を続けたまま戻る（パス中を含む）; 2: 保持者のチームが区間のチームと違えば区間を閉じる; 3: 区間が無ければ始める。あれば最後の保持者を更新する]
#   引数: [state: 試合状態; log: 記録（区間を持つ）]
#   戻り値: [void: 保持の区間を更新します]
#   副作用: [log.possession_spell を更新し、閉じた区間は記録へ加えることがあります]
# }
static func _observe_possession(state: MatchState, log: MatchActionLog) -> void:
	var owner: PlayerState = state.ball.owner
	if owner == null:
		return
	var team: TeamState = PassDecisionSystem.team_of(state, owner)
	if not log.possession_spell.is_empty() and str(log.possession_spell["side"]) != team.side:
		_close_spell(state, log)
	if log.possession_spell.is_empty():
		log.possession_spell = {"side": team.side, "team": team, "player": owner,
			"start_time": state.clock.game_time, "start_x": state.ball.position.x}
	else:
		log.possession_spell["player"] = owner


# {
#   責務: [_close_spell: 保持の区間を閉じ、保持（長さ）か前進（距離）の基準を満たせば出来事を一件作ります]
#   処理: [1: 区間を空にする; 2: 続いた秒数と前進の距離（攻撃方向への移動）を求める; 3: 秒数が基準以上なら保持、そうでなく前進が基準以上なら前進として記録する]
#   引数: [state: 試合状態; log: 記録（区間を持つ）]
#   戻り値: [void: 区間を空にし、基準を満たせば記録へ加えます]
#   副作用: [log.possession_spell を空にし、記録へ出来事を加えることがあります]
# }
static func _close_spell(state: MatchState, log: MatchActionLog) -> void:
	var spell: Dictionary = log.possession_spell
	log.possession_spell = {}
	var team: TeamState = spell["team"] as TeamState
	var player: PlayerState = spell["player"] as PlayerState
	var duration: float = state.clock.game_time - (spell["start_time"] as float)
	var forward: float = (state.ball.position.x - (spell["start_x"] as float)) * float(team.direction)
	if duration >= HOLD_SECONDS:
		record(state, &"possession", team, player, null, {"kind": "hold", "duration": duration,
			"quality": clampf(duration / HOLD_QUALITY_SECONDS, 0.0, MAX_QUALITY)})
	elif forward >= PROGRESS_DISTANCE:
		record(state, &"possession", team, player, null, {"kind": "progress", "forward": forward,
			"quality": clampf(forward / PROGRESS_QUALITY_DISTANCE, 0.0, MAX_QUALITY)})


# {
#   責務: [_sample_distances: 全選手の一刻みの移動を走行距離に足します（再配置の大きな移動は除きます）]
#   処理: [1: 両チームの選手を順に見る; 2: 初めて見る選手は追跡を作り、位置を覚える; 3: 既知の選手は前回の位置からの移動を足す（上限を超える移動は再配置として足さない）; 4: 位置を覚え直す]
#   引数: [state: 試合状態; log: 記録（追跡を持つ）]
#   戻り値: [void: 追跡の距離と位置を更新します]
#   副作用: [log.distance_tracks と log.distance_index を更新します]
# }
static func _sample_distances(state: MatchState, log: MatchActionLog) -> void:
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			var key: int = player.get_instance_id()
			var x: float = player.position.x
			var y: float = player.position.y
			if not log.distance_index.has(key):
				log.distance_index[key] = log.distance_tracks.size()
				log.distance_tracks.append({"team": team, "player": player, "distance": 0.0, "last_x": x, "last_y": y})
				continue
			var track: Dictionary = log.distance_tracks[log.distance_index[key] as int] as Dictionary
			var dx: float = x - (track["last_x"] as float)
			var dy: float = y - (track["last_y"] as float)
			var step: float = sqrt(dx * dx + dy * dy)
			if step <= MAX_STEP_DISTANCE:
				track["distance"] = (track["distance"] as float) + step
			track["last_x"] = x
			track["last_y"] = y


# {
#   責務: [_team_id: チームの安定したIDを返します（配布データのチームID。無ければ側の名前）]
#   処理: [1: 選択データのidを読む; 2: 無ければ側（HOMEかAWAY）を返す]
#   引数: [team: チーム]
#   戻り値: [String: チームID]
# }
static func _team_id(team: TeamState) -> String:
	return str(team.choice.get("id", team.side))


# {
#   責務: [_player_id: 選手の安定したIDを返します（「ID」、次に「選手ID」の空でない最初の値。どちらも無ければ背番号）]
#   処理: [1: 選手が無ければ空を返す; 2: 定義の元の項目から「ID」、次に「選手ID」を空でない最初の値で読む; 3: 無ければ背番号を返す]
#   引数: [player: 選手（無ければnull）]
#   戻り値: [String: 選手ID（無ければ空）]
# }
static func _player_id(player: PlayerState) -> String:
	if player == null:
		return ""
	var raw: Dictionary = player.definition.raw
	# 正式名の「ID」、次に「選手ID」の順に、空でない最初の値を使います。どちらも無ければ背番号です。
	for key: String in ["ID", "選手ID"]:
		var value: Variant = raw.get(key, null)
		if value != null and str(value) != "":
			return str(value)
	return str(player.definition.number)
