# {
#   責務: [MatchInputRecord: 再現条件と操作列を検証し独立した試合入力として保持する]
#   フィールド: [error: 不正入力の診断; _payload: 正常入力の独立コピー]
# }
class_name MatchInputRecord
extends RefCounted
## Versioned input reader. Does not start/replay a fabricated match.

var error: String = ""
var _payload: Dictionary = {}


# {
#   責務: [read: 外部入力を検証して読込結果を生成する]
#   処理: [1: 入力制約を検査; 2: 成功時だけ元値を深く複製]
#   引数: [payload: 外部JSON値]
#   戻り値: [MatchInputRecord: 入力またはerrorを保持する読込結果]
# }
static func read(payload: Variant) -> MatchInputRecord:
	var result: MatchInputRecord = MatchInputRecord.new()
	result.error = _validate(payload)
	if result.error.is_empty():
		result._payload = (payload as Dictionary).duplicate(true)
	return result


# {
#   責務: [is_valid: 演算入口へ渡せる読込済み入力か確認する]
#   処理: [1: 診断と保持値の有無を確認]
#   引数: []
#   戻り値: [bool: 正常読込済みならtrue]
# }
func is_valid() -> bool:
	return error.is_empty() and not _payload.is_empty()


# {
#   責務: [to_payload: 消費側に内部入力の可変参照を渡さない]
#   処理: [1: 保持入力を深く複製]
#   引数: []
#   戻り値: [Dictionary: 独立した契約入力]
# }
func to_payload() -> Dictionary:
	return _payload.duplicate(true)


# {
#   責務: [_validate: 再現入力と操作列を両実装で共通の制約へ制限する]
#   処理: [1: 形式・seed・予算・会場・判断頻度・AIの交代の設定を検査; 2: チームを検査; 3: START順序とSTEP予算を検査]
#   引数: [payload: 外部入力候補]
#   戻り値: [String: 最初の診断。正常なら空文字]
# }
static func _validate(payload: Variant) -> String:
	if not payload is Dictionary:
		return "unsupported match contract input"
	var data: Dictionary = payload as Dictionary
	if data.get("format") != MatchProtocol.values()["input_format"] or not MatchProtocol.is_integer(data.get("version")) or data["version"] != MatchProtocol.values()["version"]:
		return "unsupported match contract input"
	if not data.get("repro_input") is Dictionary:
		return "missing reproduction input"
	var repro: Dictionary = data["repro_input"] as Dictionary
	if repro.get("format") != "kadocalcio.match-repro-input" or not MatchProtocol.is_integer(repro.get("version")) or repro["version"] != 1 or repro.get("commands") != []:
		return "unsupported reproduction input"
	if not repro.get("settings") is Dictionary or not repro.get("teams") is Dictionary:
		return "missing settings/teams"
	var settings: Dictionary = repro["settings"] as Dictionary
	if not MatchProtocol.is_seed_text(settings.get("seed")):
		return "seed must be canonical decimal text"
	if not MatchProtocol.is_integer(settings.get("max_steps")) or (settings["max_steps"] as float) < 1:
		return "invalid step budget"
	if settings.get("fixed_physics_dt") != MatchProtocol.values()["max_dt"] or not ["HOME", "AWAY", "NEUTRAL"].has(settings.get("venue_mode")):
		return "incompatible fixed step/venue"
	# 任意の設定: AIの交代を動かさないチーム（home・awayの配列）。無い時は両チームとも AI が交代します。
	if settings.has("ai_substitution_off"):
		if not settings["ai_substitution_off"] is Array:
			return "ai_substitution_off must be an array"
		for side_value: Variant in settings["ai_substitution_off"] as Array:
			if not ["home", "away"].has(side_value):
				return "ai_substitution_off must contain home or away"
	if settings.has("hold_half_time") and not settings["hold_half_time"] is bool:
		return "hold_half_time must be a boolean"
	var multiplier: Variant = settings.get("ai_rethink_multiplier")
	if not (multiplier is int or multiplier is float) or not is_finite(multiplier as float) or (multiplier as float) < 0.5 or (multiplier as float) > 3:
		return "invalid AI frequency"
	for side: String in ["home", "away"]:
		var team_error: String = _validate_team((repro["teams"] as Dictionary).get(side))
		if not team_error.is_empty():
			return side + ": " + team_error
	# 監督の戦術は両チームの名簿がそろってから、相手の選手の指定と役割の変更を照合します。
	for side: String in ["home", "away"]:
		var roster_error: String = _validate_tactics_roster(repro["teams"] as Dictionary, side)
		if not roster_error.is_empty():
			return side + ": " + roster_error
	if not data.get("operations") is Array or (data["operations"] as Array).is_empty():
		return "operations must start with START"
	var start_count: int = 0
	var steps: int = 0
	var started: bool = false
	for item: Variant in data["operations"] as Array:
		var operation: MatchOperation = MatchOperation.read(item)
		if not operation.is_valid():
			return operation.error
		start_count += 1 if operation.kind == "START" else 0
		steps += 1 if operation.kind == "STEP" else 0
		started = started or operation.kind == "START"
		# 開始の前に置けるのは監督の変更（TACTICS）だけです。それ以外は開始の後に続きます。
		if not started and operation.kind != "START" and operation.kind != "TACTICS":
			return "exactly one leading START required"
	if start_count != 1:
		return "exactly one leading START required"
	return "physics step budget exceeded" if steps > (settings["max_steps"] as int) else ""


# {
#   責務: [_validate_tactics_roster: 一方のチームの戦術を、両チームの名簿に照らして検査します]
#   処理: [1: 戦術が無ければ何もしない; 2: 両チームの名簿（先発と控え）と先発の元の役割を集める; 3: MatchTacticsTable.check_rosterで照合する]
#   引数: [teams: 両チームの入力の辞書; side: 検査するチームの側（home・away）]
#   戻り値: [String: 不正項目の診断。正常なら空文字]
# }
static func _validate_tactics_roster(teams: Dictionary, side: String) -> String:
	var team: Dictionary = teams.get(side, {}) as Dictionary
	var tactics: Dictionary = MatchTacticsTable.read(team)
	if not (tactics["ok"] as bool) or (tactics["payload"] as Dictionary).is_empty():
		return ""
	var opponent: Dictionary = teams.get("away" if side == "home" else "home", {}) as Dictionary
	var roles: Dictionary = {}
	var starter_ids: Array = _player_ids(team, "starters")
	var starters: Array = team.get("starters", []) as Array
	# 陣形を変える時は、変更後の配置（計画）の役割で確かめます（変えない時は入力の配置のままです）。
	var cells: Array = []
	for starter: Variant in starters:
		var raw: Dictionary = (starter as Dictionary).get("raw", {}) as Dictionary
		cells.append(Vector2i(int(raw.get("PositionX", 0) as float), int(raw.get("PositionY", 0) as float)))
	var formation_id: String = str((tactics["payload"] as Dictionary).get("formation_id", ""))
	var planned: Dictionary = TacticsFormation.plan(cells, formation_id)
	if not (planned["ok"] as bool):
		return str(planned["error"])
	if not formation_id.is_empty():
		for index: int in mini(starter_ids.size(), starters.size()):
			roles[str(starter_ids[index])] = TeamPayloadDecoder.role((planned["cells"][index] as Vector2i).y)
	for index: int in mini(starter_ids.size(), starters.size()):
		var slot: Array = (starters[index] as Dictionary).get("slot", []) as Array
		if formation_id.is_empty() and not slot.is_empty():
			roles[str(starter_ids[index])] = str(slot[0])
	return MatchTacticsTable.check_roster(tactics["payload"] as Dictionary, _player_ids(team, "starters") + _player_ids(team, "bench"),
		_player_ids(opponent, "starters") + _player_ids(opponent, "bench"), roles)


# {
#   責務: [_player_ids: チームの入力から一つの群の選手IDを文字列の並びで返します]
#   引数: [team: 一チームの入力; group: 群の名（starters・bench）]
#   戻り値: [Array: 選手IDの文字列の並び（無い時は空）]
# }
static func _player_ids(team: Dictionary, group: String) -> Array:
	var ids: Variant = team.get("player_ids")
	var list: Variant = (ids as Dictionary).get(group) if ids is Dictionary else null
	var result: Array = []
	if list is Array:
		for value: Variant in list as Array:
			result.append(str(value))
	return result


# {
#   責務: [_validate_team: 境界で必要なチーム識別・先発・色の形式を確認する]
#   処理: [1: ID・名称・先発配列を確認; 2: 必要なRGB成分の整数範囲を確認]
#   引数: [payload: 一チームの選択値。能力内容の意味検証は別の読込責務]
#   戻り値: [String: 不正項目の診断。正常なら空文字]
# }
static func _validate_team(payload: Variant) -> String:
	if not payload is Dictionary:
		return "missing team"
	var team: Dictionary = payload as Dictionary
	for key: String in ["id", "name", "short"]:
		if not team.get(key) is String or (team[key] as String).is_empty():
			return "missing identity"
	if not team.get("starters") is Array or (team["starters"] as Array).is_empty():
		return "missing starters"
	# 判断の係数は任意の項目です。幅の外や未知の名前があれば拒否します。
	var judgement: Dictionary = JudgementMultipliers.read(team)
	if not (judgement["ok"] as bool):
		return str(judgement["error"])
	# 監督の戦術は任意の項目です。未知の名前や幅の外は拒否します（名簿の照合は両チームがそろった後）。
	var tactics: Dictionary = MatchTacticsTable.read(team)
	if not (tactics["ok"] as bool):
		return str(tactics["error"])
	for key: String in ["primary", "secondary"]:
		if key == "secondary" and not team.has(key):
			continue
		if not team.get(key) is Array or (team[key] as Array).size() != 3:
			return "invalid RGB color"
		for channel: Variant in team[key] as Array:
			if not MatchProtocol.is_integer(channel) or (channel as float) < 0 or (channel as float) > 255:
				return "invalid RGB color"
	return ""
