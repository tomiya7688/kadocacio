# {
#   責務: [ReplayRecorder: 試合の刻みごとに状態を読み取り、既存の出来事の記録（MatchActionLog）と文章の出来事（MatchEventLog）から記録する出来事を一度ずつ集め、出来事の前後の場面だけを残します]
#   フィールド: [_seed_text: 試合の種（記録の手掛かり）; BEFORE_SECONDS: 出来事より前に残す試合時計の秒（2秒）; AFTER_SECONDS: 出来事より後に残す試合時計の秒（4秒）; _kernel: 記録する試合核（読むだけ）; _state: 試合状態（読むだけ。試合核の非公開項目を読む既存の書き方に合わせる）; _log: 試合核に付いた出来事の記録; _ring: 直近2秒の場面の短い輪（時刻と場面の対の配列）; _candidates: 出来事の候補（種類は終了時に決める）; _open: まだ後の場面を集めている候補; _log_seen・_text_seen: 読み終えた出来事の件数; _names: 選手IDから表示名; _teams: 両チームの名前と略称; error: 失敗の理由]
#   補足: [試合を計算し直さず、刻みの中の状態を読むだけです。場面は試合時計の秒で数えるため、1刻みが0.5秒なら前に4場面・後に8場面を残します。毎刻みの全量は保存せず、出来事の前後の場面だけを残します]
# }
class_name ReplayRecorder
extends RefCounted

const BEFORE_SECONDS: float = 2.0
const AFTER_SECONDS: float = 4.0
# 後の場面の上限数です（試合時計が止まる間も場面が増え続けないよう、時刻とは別に数えます）。
const AFTER_MAX_FRAMES: int = 12
const EPS: float = 0.000001
# 出来事の記録の種類から、記録の種類への対応です（セーブは好セーブとして残します）。
const LOG_KINDS: Dictionary = {"goal": "goal", "shot_on_target": "shot_on_target", "card": "card", "save": "major_save"}
# 文章の出来事から決める種類です（交代は文章の形で判定します）。
# 上限を超えても必ず残す出来事の種類です（試合の流れと結果を示すもの）。
const ESSENTIAL_KINDS: Array[String] = ["kickoff", "halftime", "goal", "card", "substitution", "final_whistle"]
const TEXT_KINDS: Dictionary = {"キックオフ！": "kickoff", "ハーフタイム": "halftime", "試合終了": "final_whistle"}

var error: String = ""
var _kernel: MatchKernel = null
var _state: MatchState = null
var _log: MatchActionLog = null
var _match_id: String = ""
var _seed_text: String = ""
var _ring: Array = []
var _candidates: Array = []
var _open: Array = []
var _log_seen: int = 0
var _text_seen: int = 0
var _names: Dictionary = {}
var _teams: Array[Dictionary] = []
var _team_names: Dictionary = {}
# 選手IDから背番号への表です（記録の player_numbers になります）。
var _numbers: Dictionary = {}
# チームごとに、交代の文を読んだ回数です（退いた選手の記録を順に引くために使います）。
var _subs_seen: Dictionary = {}
var _finished: bool = false


# {
#   責務: [attach: 開始済みの試合核に記録を付けます（出来事の記録が付いていることが前提です）]
#   処理: [1: 試合が始まっているか確かめる; 2: 出来事の記録が付いているか確かめる; 3: 選手とチームの名前を集める; 4: 開始時点（キックオフ）の場面を一度読む]
#   引数: [kernel: 開始済みで出来事の記録（enable_action_log）を付けた試合核; match_id: 試合のID; seed_text: 試合の種（記録の手掛かり）]
#   戻り値: [bool: 付けられたらtrue。失敗時は error に理由が入る]
#   副作用: [記録の内部の状態を作ります。試合核は変えません]
#   エラー: [試合が始まっていない; 出来事の記録が無い]
# }
func attach(kernel: MatchKernel, match_id: String, seed_text: String) -> bool:
	if kernel == null or not kernel.is_ready():
		error = "試合が始まっていないため記録を付けられません"
		return false
	if kernel.action_log() == null:
		error = "出来事の記録（enable_action_log）が付いていません"
		return false
	_kernel = kernel
	_log = kernel.action_log()
	_state = kernel._state
	_match_id = match_id
	_seed_text = seed_text
	_teams = [_team_info(_state.home, "HOME"), _team_info(_state.away, "AWAY")]
	_collect_names(_state.home)
	_collect_names(_state.away)
	_observe()
	error = ""
	return true


# {
#   責務: [game_time: 今の試合時計の秒を返します（読むだけ）]
#   処理: [1: 試合状態が無ければ0; 2: 試合時計の秒を返す]
#   引数: []
#   戻り値: [float: 試合時計の秒]
# }
func game_time() -> float:
	return _state.clock.game_time if _state != null else 0.0


# {
#   責務: [observe_step: 一刻みの後に呼び、場面の短い輪と出来事の候補を更新します]
#   処理: [1: 記録が付いていなければ何もしない; 2: 場面を読んで短い輪へ入れる; 3: 開いている候補へ後の場面を足す; 4: 新しく増えた出来事を候補にする]
#   引数: []
#   戻り値: [void: 内部の状態だけを更新します]
#   副作用: [場面の短い輪・候補・開いている候補の一覧を変えます。試合状態は変えません]
# }
func observe_step() -> void:
	if _state == null or _finished:
		return
	_observe()


# {
#   責務: [finish: 試合の終わりに候補を閉じ、残す出来事（得点・枠内シュート・カード・好セーブ・キックオフ・交代・ハーフタイム・試合終了）を決めて記録にします]
#   処理: [1: 開いている候補を閉じる; 2: 出来事の記録を一度だけ辞書にする; 3: 候補ごとに種類を決め、上限内の出来事と場面を作る; 4: 最終結果と両チームの数字を入れる]
#   引数: []
#   戻り値: [MatchReplayRecord: 作った記録（記録が付いていない時は空の記録）]
#   副作用: [候補と開いている一覧を空にします。試合状態は変えません]
# }
func finish() -> MatchReplayRecord:
	var record: MatchReplayRecord = MatchReplayRecord.new()
	record.match_id = _match_id
	record.seed_text = _seed_text
	record.teams = _teams.duplicate(true)
	record.player_names = _names.duplicate(true)
	record.team_names = _team_names.duplicate(true)
	record.player_numbers = _numbers.duplicate(true)
	if _state == null:
		return record
	for candidate: Dictionary in _open:
		candidate["open"] = false
	_open.clear()
	_finished = true
	var actions: Array[Dictionary] = _log.to_array() if _log != null else []
	var counts: Dictionary = {"home_cards": 0, "away_cards": 0, "home_substitutions": 0, "away_substitutions": 0}
	# 上限は、必ず残す種類を先に数え、残りの枠を時刻の早い順に他の種類へ使います（終盤の得点や試合終了を落とさない）。
	var built_list: Array[Dictionary] = []
	for candidate: Dictionary in _candidates:
		var built: Dictionary = _build(candidate, actions)
		if built.is_empty():
			continue
		built_list.append(built)
		var kind: String = str(built["kind"])
		# カードと交代は、残す上限に関係なく両チームの数字に数えます。
		if kind == "card" or kind == "substitution":
			var side: String = "home" if _team_of(str(built["team"])) == 0 else "away"
			var key: String = side + ("_cards" if kind == "card" else "_substitutions")
			counts[key] = (counts[key] as int) + 1
	var kinds: Array = []
	for built: Dictionary in built_list:
		kinds.append(str(built["kind"]))
	var keep: Array[bool] = choose_kept(kinds, MatchReplayRecord.MAX_EVENTS)
	for index: int in built_list.size():
		var built: Dictionary = built_list[index]
		var kind: String = str(built["kind"])
		if not keep[index]:
			record.dropped += 1
			continue
		record.key_snapshots.append(built["frames"])
		var event: MatchTimelineEvent = MatchTimelineEvent.new("e%04d" % (record.timeline.size() + 1), (built["time"] as float), kind, str(built["team"]), built["players"] as Array[String], (built["home"] as int), (built["away"] as int), built["metadata"] as Dictionary, record.key_snapshots.size() - 1)
		record.timeline.append(event)
	record.final_result = _final_result(counts)
	return record


# {
#   責務: [_observe: 現在の刻みの場面を読み、短い輪・開いている候補・新しい出来事を更新します]
#   処理: [1: 場面を読む; 2: 短い輪へ入れて古い場面を捨てる; 3: 開いている候補へ後の場面を足して閉じるものを閉じる; 4: 新しい出来事の記録と文章の出来事を候補にする]
#   引数: []
#   戻り値: [void: 内部の状態だけを更新します]
# }
func _observe() -> void:
	var time: float = _state.clock.game_time
	var frame: PackedFloat32Array = _frame(time)
	_ring.append([time, frame])
	while not _ring.is_empty() and ((_ring[0] as Array)[0] as float) < time - BEFORE_SECONDS - EPS:
		_ring.pop_front()
	# 開いている候補には今の場面を後の場面として足し、時刻が過ぎたら閉じる。
	for candidate: Dictionary in _open.duplicate():
		(candidate["frames"] as Array).append(frame)
		candidate["after"] = (candidate["after"] as int) + 1
		if time >= (candidate["until"] as float) - EPS or (candidate["after"] as int) >= AFTER_MAX_FRAMES:
			candidate["open"] = false
			_open.erase(candidate)
	# 出来事の記録は増えた分だけ読み、文章の出来事は新しい文だけ読む（既存の記録を二重に集めない）。
	while _log_seen < _log.size():
		_log_seen += 1
		_new_candidate({"source": "log", "index": _log_seen - 1})
	if _state.events.last_sequence() > _text_seen:
		for item: Dictionary in _state.events.after(_text_seen):
			_text_seen += 1
			var text: String = str(item.get("text", ""))
			var info: Dictionary = _text_info(text)
			if not info.is_empty():
				info["source"] = "text"
				info["text"] = text
				_new_candidate(info)


# {
#   責務: [_new_candidate: 出来事の候補を作り、短い輪の前の場面と今の場面を持たせて開きます]
#   処理: [1: 短い輪から出来事の前2秒の場面を取る（今の場面を含む）; 2: 得点・時刻・候補の元の値を入れる; 3: 後4秒まで開いた一覧へ入れる]
#   引数: [data: 候補の元の値（source・index、または文章の出来事の kind・team・players・text）]
#   戻り値: [void: 候補の一覧へ加えます]
#   副作用: [候補の一覧・開いている一覧を変えます]
# }
func _new_candidate(data: Dictionary) -> void:
	var time: float = _state.clock.game_time
	var frames: Array = []
	for entry: Array in _ring:
		if (entry[0] as float) >= time - BEFORE_SECONDS - EPS:
			frames.append(entry[1])
	var candidate: Dictionary = data.duplicate()
	candidate["time"] = time
	candidate["home"] = _state.home.score
	candidate["away"] = _state.away.score
	candidate["frames"] = frames
	candidate["until"] = time + AFTER_SECONDS
	candidate["open"] = true
	candidate["after"] = 0
	_candidates.append(candidate)
	_open.append(candidate)


# {
#   責務: [_build: 候補から記録の出来事の種類・時刻・チーム・選手・補足・場面を決めます（残さない候補は空）]
#   処理: [1: 出来事の記録の候補なら対応する種類と辞書の値を写す; 2: 文章の候補ならその種類を使う; 3: 種類が無ければ空を返す]
#   引数: [candidate: 出来事の候補; actions: 出来事の記録の辞書の配列（finish時に一度だけ作ったもの）]
#   戻り値: [Dictionary: kind・time・team・players・home・away・metadata・frames を持つ辞書。残さない候補は空]
# }
func _build(candidate: Dictionary, actions: Array[Dictionary]) -> Dictionary:
	var kind: String = ""
	var team: String = ""
	var players: Array[String] = []
	var metadata: Dictionary = {}
	var time: float = (candidate["time"] as float)
	if str(candidate["source"]) == "log":
		var index: int = (candidate["index"] as int)
		if index >= actions.size():
			return {}
		var action: Dictionary = actions[index]
		kind = str(LOG_KINDS.get(str(action.get("event_type", "")), ""))
		if kind.is_empty():
			return {}
		time = (action.get("match_time", time) as float)
		team = str(action.get("team_id", ""))
		players.append(str(action.get("player_id", "")))
		if not str(action.get("secondary_player_id", "")).is_empty():
			players.append(str(action["secondary_player_id"]))
		metadata = (action.get("metadata", {}) as Dictionary).duplicate(true)
	else:
		kind = str(candidate["kind"])
		team = str(candidate.get("team", ""))
		players.assign(candidate.get("players", []) as Array)
		metadata = {"text": str(candidate["text"])}
	if kind == "card":
		metadata["card"] = str(metadata.get("card", ""))
	return {"kind": kind, "time": time, "team": team, "players": players, "home": candidate["home"], "away": candidate["away"], "metadata": metadata, "frames": _scene_frames(candidate, kind)}


# {
#   責務: [choose_kept: 出来事の種類の並びから、上限内に残す出来事を決めます（必ず残す種類を先に残し、残りの枠は時刻の早い順に使います）]
#   処理: [1: 必ず残す種類の数を数える; 2: 残りの枠を数える; 3: 順に、必ず残す種類は残し、他は枠がある間だけ残す]
#   引数: [kinds: 時刻の順の出来事の種類の並び; limit: 残す上限の件数]
#   戻り値: [Array[bool]: 各出来事を残すかの並び（kinds と同じ長さ）]
# }
static func choose_kept(kinds: Array, limit: int) -> Array[bool]:
	var essential: int = 0
	for kind: Variant in kinds:
		if _is_essential(str(kind)):
			essential += 1
	var budget: int = limit - essential
	var keep: Array[bool] = []
	for kind: Variant in kinds:
		if _is_essential(str(kind)):
			keep.append(true)
		elif budget > 0:
			budget -= 1
			keep.append(true)
		else:
			keep.append(false)
	return keep


# {
#   責務: [_is_essential: 上限を超えても必ず残す種類か（キックオフ・ハーフタイム・得点・カード・交代・試合終了）を返します]
#   処理: [1: 必ず残す種類の一覧に含まれるかを返す]
#   引数: [kind: 出来事の種類]
#   戻り値: [bool: 必ず残すならtrue]
# }
static func _is_essential(kind: String) -> bool:
	return kind in ESSENTIAL_KINDS


# {
#   責務: [_text_info: 文章の出来事から記録する種類・チーム・選手を判定します（記録しない文章は空）]
#   処理: [1: 固定の文（キックオフ・ハーフタイム・試合終了）を種類に変える; 2: 「交代 」と「→」を含む文を交代とし、チームを略称の先頭で決め、出た選手をIDで探す; 3: それ以外は空]
#   引数: [text: 文章の出来事の文]
#   戻り値: [Dictionary: kind・team・players を持つ辞書。記録しない文は空]
# }
func _text_info(text: String) -> Dictionary:
	if TEXT_KINDS.has(text):
		return {"kind": TEXT_KINDS[text], "team": "", "players": []}
	if text.contains("交代 ") and text.contains("→"):
		var rest: String = text.substr(text.find("交代 ") + 3)
		var outgoing: String = rest.split("→")[0]
		var home_short: String = str(_state.home.choice.get("short", ""))
		var team: TeamState = _state.home if not home_short.is_empty() and text.begins_with(home_short) else _state.away
		var players: Array[String] = []
		# 退いた選手は名前ではなく、試合核が退かせた順に持つ記録から ID で引きます（同名の選手があっても取り違えない）。
		var team_id: String = str(team.choice.get("id", ""))
		var seen: int = _subs_seen.get(team_id, 0) as int
		_subs_seen[team_id] = seen + 1
		if seen < team.substituted_out.size():
			players.append(MatchActionRecorder._player_id(team.substituted_out[seen]))
		return {"kind": "substitution", "team": team_id, "players": players}
	return {}


# {
#   責務: [_frame: 今の試合状態から一場面の数値（時刻・球・得点・選手の位置）を作ります]
#   処理: [1: 時刻・球の位置・両チームの得点を入れる; 2: ホーム・アウェイの選手の位置を11人ずつ入れる（足りない枠は-1）]
#   引数: [time: 試合時計の秒]
#   戻り値: [PackedFloat32Array: MatchReplayRecord.FRAME_VALUES 個の数値]
#   補足: [観測用の全量辞書（MatchSnapshot）は刻みごとには作りません。作ると試合の1刻みの時間が増えるためです]
# }
func _frame(time: float) -> PackedFloat32Array:
	var frame: PackedFloat32Array = PackedFloat32Array()
	frame.resize(MatchReplayRecord.FRAME_VALUES)
	frame[0] = time
	frame[1] = _state.ball.position.x
	frame[2] = _state.ball.position.y
	frame[3] = _state.home.score
	frame[4] = _state.away.score
	_write_players(frame, 5, _state.home)
	_write_players(frame, 27, _state.away)
	_write_numbers(frame, 49, _state.home)
	_write_numbers(frame, 60, _state.away)
	return frame


# {
#   責務: [_write_players: 一チームの選手の位置を場面の数値へ書きます]
#   処理: [1: 先頭から11人まで順に x・y を書く; 2: 足りない枠は-1で埋める]
#   引数: [frame: 書く場面; offset: 書き始めの添字; team: 書くチーム]
#   戻り値: [void: frame を直接書き換えます]
# }
func _write_players(frame: PackedFloat32Array, offset: int, team: TeamState) -> void:
	for slot: int in 11:
		var at: int = offset + slot * 2
		if slot < team.players.size():
			var position: SimulationCoordinate = team.players[slot].position
			frame[at] = position.x
			frame[at + 1] = position.y
		else:
			frame[at] = -1.0
			frame[at + 1] = -1.0


# {
#   責務: [_collect_names: チームの出場中の選手の表示名を、記録で使うIDで集めます]
#   処理: [1: 選手ごとに記録と同じIDを求める; 2: 表示名を入れる]
#   引数: [team: 集めるチーム]
#   戻り値: [void: 名前の辞書を更新します]
# }
func _collect_names(team: TeamState) -> void:
	for player: PlayerState in team.players:
		_names[MatchActionRecorder._player_id(player)] = player.definition.name
		_numbers[MatchActionRecorder._player_id(player)] = player.definition.number
	# 控えの選手も、交代で出た時に同じIDで引けるよう名前を集めます（試合は変えません）。
	for reserve: Variant in team.bench:
		var record: Dictionary = reserve as Dictionary
		_names[_reserve_id(record)] = str(record.get("name", ""))
		_numbers[_reserve_id(record)] = int(record.get("number", -1) as int)
	_team_names[str(team.choice.get("id", ""))] = str(team.choice.get("short", ""))


# {
#   責務: [_reserve_id: 控えの選手の記録IDを、行動の記録と同じ規則（ID・選手ID・背番号の順）で返します]
#   処理: [1: 原票の ID か 選手ID の空でない最初の値を使う; 2: 無ければ背番号を使う]
#   引数: [record: 控えの選手の記録（raw・number を持つ）]
#   戻り値: [String: 記録で使うID]
# }
static func _reserve_id(record: Dictionary) -> String:
	var raw: Dictionary = record.get("raw", {}) as Dictionary
	for key: String in ["ID", "選手ID"]:
		var value: Variant = raw.get(key, null)
		if value != null and str(value) != "":
			return str(value)
	return str(record.get("number", ""))


# {
#   責務: [_team_info: チームの名前と略称と側を辞書にします]
#   処理: [1: 選択データからID・名前・略称を取る; 2: 側の名前を入れる]
#   引数: [team: チーム; side: HOME か AWAY]
#   戻り値: [Dictionary: id・name・short・side]
# }
func _team_info(team: TeamState, side: String) -> Dictionary:
	return {"id": str(team.choice.get("id", "")), "name": str(team.choice.get("name", "")), "short": str(team.choice.get("short", "")), "side": side}


# {
#   責務: [_team_of: チームのIDが両チームのどちらかを返します]
#   処理: [1: ホームのIDと一致なら0; 2: それ以外は1]
#   引数: [team_id: チームのID]
#   戻り値: [int: ホームなら0、アウェイなら1]
# }
func _team_of(team_id: String) -> int:
	return 0 if _teams.size() > 0 and str(_teams[0]["id"]) == team_id else 1


# {
#   責務: [_final_result: 試合の終わりの数字を辞書にします]
#   処理: [1: 両チームの得点・シュートを試合状態から読む; 2: 支配率は観測（リーグ結果と同じ値）から一度だけ読む; 3: カードと交代の数を足す; 4: 試合時計と終了の真偽を入れる]
#   引数: [counts: 両チームのカードと交代の数]
#   戻り値: [Dictionary: 最終結果（得点・シュート・支配率・カード・交代・試合時計・終了の真偽）]
# }
func _final_result(counts: Dictionary) -> Dictionary:
	# 支配率は終了時の観測から読みます（状態の生の値とは単位が違うため）。
	return {"home_team_id": str(_teams[0]["id"]), "away_team_id": str(_teams[1]["id"]),
		"home_score": _state.home.score, "away_score": _state.away.score,
		"home_shots": _state.home.shots, "away_shots": _state.away.shots,
		"home_possession": _possession_of("home"), "away_possession": _possession_of("away"),
		"home_cards": counts["home_cards"], "away_cards": counts["away_cards"],
		"home_substitutions": counts["home_substitutions"], "away_substitutions": counts["away_substitutions"],
		"game_time": _state.clock.game_time, "fulltime": _state.clock.state == "FULLTIME"}


# {
#   責務: [_possession_of: 指定のチームの支配率（％）を終了時の観測から返します]
#   処理: [1: 観測の辞書を一度読む; 2: チームの支配率を返す]
#   引数: [side: "home" か "away"]
#   戻り値: [float: 支配率（％）。読めなければ0.0]
#   副作用: [観測を1回行います（終了時だけ。毎刻みは行いません）]
# }
func _possession_of(side: String) -> float:
	var observation: Dictionary = _kernel.observe()["snapshot"] as Dictionary
	var team: Dictionary = observation[side] as Dictionary
	return team["possession"] as float


# {
#   責務: [_scene_frames: 出来事の場面を作ります。得点は、得点の刻みで並びが初期化された後の枠を外します（得点の直前の、ボールがゴールに近い枠を残す）]
#   処理: [1: 得点以外は候補の場面をそのまま返す; 2: 得点は候補の得点の後の合計（得点の刻み以降）に届く最初の枠で切る; 3: 切った場面を返す]
#   引数: [candidate: 候補（frames と home・away を持つ）; kind: 出来事の種類]
#   戻り値: [Array: 場面の並び（PackedFloat32Array の配列）]
# }
func _scene_frames(candidate: Dictionary, kind: String) -> Array:
	var frames: Array = candidate["frames"] as Array
	if kind != "goal":
		return frames
	var total: int = (candidate["home"] as int) + (candidate["away"] as int)
	var kept: Array = []
	for frame: Variant in frames:
		var values: PackedFloat32Array = frame as PackedFloat32Array
		if int(values[3]) + int(values[4]) >= total:
			break
		kept.append(frame)
	return kept


# {
#   責務: [_write_numbers: 一チームの11人の背番号を場面の枠へ書きます（席に人がいない時は -1）]
#   処理: [1: 席ごとに選手の背番号を読む; 2: 席に選手がいなければ -1 を書く]
#   引数: [frame: 書く場面の枠; offset: この枠での先頭の位置; team: チーム]
#   戻り値: [void: 枠の値を書き換えます]
# }
func _write_numbers(frame: PackedFloat32Array, offset: int, team: TeamState) -> void:
	for slot: int in 11:
		frame[offset + slot] = float(team.players[slot].definition.number) if slot < team.players.size() else -1.0
