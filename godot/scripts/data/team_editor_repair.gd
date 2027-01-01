# {
#   責務: [TeamEditorRepair: 壊れたチームJSONを、Python参照のrepair_payloadと同じ順序・同じ乱数の消費で修復します。入力は変えません]
#   フィールド: []
# }
class_name TeamEditorRepair
extends RefCounted

# {
#   責務: [repair: 不正な項目を既定値や乱数で直し、整えた新しいチームJSONを返します]
#   処理: [1: 正規化して複製します; 2: チーム情報の既定値・色・戦術・ゾーン・忠実さ・積極性を直します; 3: 選手を11人にし、ID・名前・背番号・性別・年齢・タイプ・能力・スキル・配置を直します; 4: 配置の不正が残れば4-4-2を適用し、なければポジションを作り直します]
#   引数: [payload: 読み込んだ任意のチームJSON（変更しません）; rng: 乱数源（nullなら新しく作ります）]
#   戻り値: [Dictionary: 修復済みの新しい辞書]
# }
static func repair(payload: Variant, rng: PythonRandomStream) -> Dictionary:
	var stream: PythonRandomStream = rng if rng != null else PythonRandomStream.new(str(randi()))
	var contract: Dictionary = TeamEditorContract.values()
	var stat: Dictionary = contract["stat"] as Dictionary
	var repaired: Dictionary = TeamEditorNormalizer.normalize_payload(payload)
	# 辞書でない入力は正規化が尺度情報を付けないため、現行の尺度を付けて旧尺度と誤認されないようにします。
	var scale_key: String = TeamEditorNormalizer.metadata_key()
	if not repaired.has(scale_key):
		repaired[scale_key] = TeamEditorNormalizer.current_metadata()
	var info: Dictionary = repaired["チーム情報"] as Dictionary
	_fill_team_defaults(info, contract)
	info["ユニフォーム"] = UniformDecoder.normalize(info.get("ユニフォーム"))
	_repair_team_info(info, stream, contract, stat)
	var players: Array = repaired["選手一覧"] as Array
	while players.size() < 11:
		TeamEditorTemplate.add_default_player(repaired, stream)
	_repair_players(players, stream, contract, stat)
	var issues: Array[TeamEditorIssue] = TeamEditorValidator.validate_payload(repaired)
	if _has_formation_issue(issues):
		TeamEditorFormation.apply_formation(repaired, "4-4-2")
	else:
		for player: Variant in players:
			var position_y: int = int(TeamEditorNumber.to_number((player as Dictionary)["ポジションY"]))
			(player as Dictionary)["ポジション"] = TeamEditorFormation.role_for_position_y(position_y)
	return repaired


# {
#   責務: [_fill_team_defaults: 欠けたチーム情報と、名前が空のチーム名を既定値で補います]
#   処理: [1: 既定値の順に欠けた項目を入れます; 2: チーム名は空白だけのものも補います]
#   引数: [info: チーム情報（書き換えます）; contract: 契約]
#   戻り値: [void: チーム情報を直接書き換えます]
# }
static func _fill_team_defaults(info: Dictionary, contract: Dictionary) -> void:
	for key: Variant in (contract["team_defaults"] as Dictionary).keys():
		var field: String = str(key)
		var blank_name: bool = field == "チーム名" and TeamEditorNumber.py_strip(TeamEditorNumber.py_text(info.get(field, ""))).is_empty()
		if not info.has(field) or blank_name:
			info[field] = (contract["team_defaults"] as Dictionary)[field]


# {
#   責務: [_repair_team_info: 戦術・色・ゾーン・忠実さ・三つの積極性・知性を、範囲内の値へ直します]
#   処理: [1: 戦術が契約外なら乱数で選びます; 2: 色が不正なら乱数で作ります; 3: ゾーンを範囲へ直し、小さい方を手前にします; 4: 忠実さと三つの値を範囲へ直します]
#   引数: [info: チーム情報（書き換えます）; stream: 乱数源; contract: 契約; stat: 尺度]
#   戻り値: [void: チーム情報を直接書き換えます]
# }
static func _repair_team_info(info: Dictionary, stream: PythonRandomStream, contract: Dictionary, stat: Dictionary) -> void:
	var tactics: Array = contract["tactic_names"] as Array
	if not tactics.has(TeamEditorNumber.py_text(info.get("戦術"))):
		info["戦術"] = stream.choice(tactics)
	if not TeamEditorValidator.is_hex_color(info.get("チームカラー")):
		info["チームカラー"] = "#%06X" % stream.randrange(0x1000000)
	for key: String in ["ゾーン手前", "ゾーン奥"]:
		var zone: Variant = TeamEditorNumber.optional_number(info.get(key))
		if zone == null or not (TeamEditorNumber.as_float(zone) >= 1.0 and TeamEditorNumber.as_float(zone) <= 10.0):
			info[key] = str(stream.randint(1, 10))
	var near: int = int(TeamEditorNumber.to_number(info["ゾーン手前"]))
	var far: int = int(TeamEditorNumber.to_number(info["ゾーン奥"]))
	if near > far:
		var swap: int = near
		near = far
		far = swap
	info["ゾーン手前"] = str(near)
	info["ゾーン奥"] = str(far)
	if not _in_range(TeamEditorNumber.optional_number(info.get("戦術への忠実さ")), 0.0, 100.0):
		info["戦術への忠実さ"] = str(stream.randint(0, 100))
	var low: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["min"]))
	var high: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["max"]))
	for key: String in ["戦術変更への積極性", "選手交代への積極性", "インテリジェンス"]:
		if not _in_range(TeamEditorNumber.optional_number(info.get(key)), TeamEditorNumber.as_float(stat["min"]), TeamEditorNumber.as_float(stat["max"])):
			info[key] = str(stream.randint(low, high))


# {
#   責務: [_repair_players: 選手一覧の各選手の ID・名前・背番号・性別・年齢・タイプ・能力・忠実さ・スキル・配置の初期値を直します]
#   処理: [1: 非辞書の選手を作り直します; 2: IDの空・重複を直します; 3: 名前と背番号を直します; 4: 性別と年齢を必ず引きつつ不足だけ入れます; 5: タイプ・能力・忠実さを範囲へ直します; 6: スキルを既知の重複なしにします; 7: 配置の既定値を入れます]
#   引数: [players: 選手一覧（書き換えます）; stream: 乱数源; contract: 契約; stat: 尺度]
#   戻り値: [void: 選手を直接書き換えます]
# }
static func _repair_players(players: Array, stream: PythonRandomStream, contract: Dictionary, stat: Dictionary) -> void:
	var used_ids: Dictionary = {}
	var used_numbers: Dictionary = {}
	var low: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["min"]))
	var high: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["max"]))
	for offset: int in range(players.size()):
		var index: int = offset + 1
		if not players[offset] is Dictionary:
			players[offset] = TeamEditorTemplate.default_player(index, stream, TeamEditorTemplate.MODE_RANDOM, TeamEditorTemplate.goal_value(null, stat), "中", contract["player_types"] as Array, {})
		var player: Dictionary = players[offset] as Dictionary
		_repair_identity(player, index, used_ids, used_numbers, stream)
		player["性別"] = _default_or_existing(player, "性別", stream.choice(["男", "女", "未設定"]))
		player["年齢"] = _default_or_existing(player, "年齢", str(stream.randint(15, 38)))
		if not (contract["player_types"] as Array).has(player.get("プレイヤータイプ")):
			player["プレイヤータイプ"] = stream.choice(contract["player_types"] as Array)
		for key: Variant in contract["stat_fields"] as Array:
			var field: String = str(key)
			if not _in_range(TeamEditorNumber.optional_number(player.get(field)), TeamEditorNumber.as_float(stat["min"]), TeamEditorNumber.as_float(stat["max"])):
				player[field] = str(stream.randint(low, high))
		if not _in_range(TeamEditorNumber.optional_number(player.get("戦術への忠実さ")), 0.0, 100.0):
			player["戦術への忠実さ"] = str(stream.randint(0, 100))
		player["スキル"] = _known_skills(player.get("スキル"))
		if not player.has("ポジションX"):
			player["ポジションX"] = "0"
		if not player.has("ポジションY"):
			player["ポジションY"] = "0"
		if not player.has("ポジション"):
			player["ポジション"] = "控え"


# {
#   責務: [_repair_identity: 選手のIDと名前と背番号を、重複や空を避けて直します]
#   処理: [1: IDが空か重複なら番号を、それも使われていれば乱数の番号を使います; 2: 名前が空なら選手番号の名前にします; 3: 背番号が範囲外か重複なら空いている最小の番号にします]
#   引数: [player: 選手（書き換えます）; index: 一覧の位置（1始まり）; used_ids: 使用中のID集合; used_numbers: 使用中の背番号集合; stream: 乱数源]
#   戻り値: [void: 選手を直接書き換えます]
# }
static func _repair_identity(player: Dictionary, index: int, used_ids: Dictionary, used_numbers: Dictionary, stream: PythonRandomStream) -> void:
	var player_id: String = TeamEditorNumber.py_strip(TeamEditorNumber.py_text(player.get("選手ID", "")))
	if player_id.is_empty() or used_ids.has(player_id):
		player_id = str(index)
		while used_ids.has(player_id):
			player_id = str(stream.randint(1, 999999))
		player["選手ID"] = player_id
	used_ids[player_id] = true
	if TeamEditorNumber.py_strip(TeamEditorNumber.py_text(player.get("名前", ""))).is_empty():
		player["名前"] = "選手%d" % index
	var number_value: Variant = TeamEditorNumber.optional_number(player.get("背番号"))
	var number: int = index
	if number_value != null and float(TeamEditorNumber.as_int(number_value)) == TeamEditorNumber.as_float(number_value):
		number = TeamEditorNumber.as_int(number_value)
	if number < 1 or number > 999 or used_numbers.has(number):
		number = 1
		while used_numbers.has(number):
			number += 1
	player["背番号"] = str(number)
	used_numbers[number] = true


# {
#   責務: [_default_or_existing: 既存の項目を残し、無い場合だけ既定値を入れます]
#   処理: [1: 項目が存在すれば既存の値を返します; 2: 無ければ既定値を返します]
#   引数: [player: 選手; key: 項目名; fallback: 既定値（乱数の結果は呼び出し側で先に引いてあります）]
#   戻り値: [Variant: 採用する値]
# }
static func _default_or_existing(player: Dictionary, key: String, fallback: Variant) -> Variant:
	return player[key] if player.has(key) else fallback


# {
#   責務: [_known_skills: スキルの一覧から既知の名前だけを、初出の順で重複なしに残します]
#   処理: [1: 配列でなければ空を返します; 2: 既知のスキルを初出順に集めます]
#   引数: [skills: スキルの値]
#   戻り値: [Array: 既知のスキル名の配列]
# }
static func _known_skills(skills: Variant) -> Array:
	var known: Array = (TeamContract.values()["skills"] as Array)
	var result: Array = []
	if not skills is Array:
		return result
	for skill: Variant in skills as Array:
		if known.has(skill) and not result.has(skill):
			result.append(skill)
	return result


# {
#   責務: [_in_range: 有限な数値が閉区間の中にあるかを判定します]
#   処理: [1: nullなら偽; 2: 下限と上限を比べます]
#   引数: [value: 数値またはnull; lowest: 下限; highest: 上限]
#   戻り値: [bool: 範囲内ならtrue]
# }
static func _in_range(value: Variant, lowest: float, highest: float) -> bool:
	return value != null and TeamEditorNumber.as_float(value) >= lowest and TeamEditorNumber.as_float(value) <= highest


# {
#   責務: [_has_formation_issue: 検証の指摘に配置の不正が含まれるかを判定します]
#   処理: [1: 指摘のパスを順に見ます; 2: フォーメーションと配置座標・配置の末尾を判定します]
#   引数: [issues: 検証の指摘一覧]
#   戻り値: [bool: 配置の不正があればtrue]
# }
static func _has_formation_issue(issues: Array[TeamEditorIssue]) -> bool:
	for issue: TeamEditorIssue in issues:
		var path: String = issue.path
		if path == "フォーメーション" or path.contains(".ポジションX") or path.contains(".ポジションY") or path.ends_with(".配置"):
			return true
	return false
