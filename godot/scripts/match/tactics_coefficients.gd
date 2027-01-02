# {
#   責務: [TacticsCoefficients: 監督の戦術の係数（godot/data/game/tactics_rules.json）を読込時に検査し、試合の表（MatchTacticsTable）へ渡します]
#   フィールド: [RULES_PATH: 係数の配布ファイル; FORMATIONS_PATH: 既存の陣形名の表（team_editor_contract.json）; _cache: 検査済みの係数（一度だけ読む）; _formations: 既存の陣形名の集合]
#   補足: [係数は試合の開始時と戦術の変更時だけ読みます。判断のたびには読みません。検査に失敗したファイルは使わず、理由を返します]
# }
class_name TacticsCoefficients
extends RefCounted

const RULES_PATH: String = "res://data/game/tactics_rules.json"
const FORMATIONS_PATH: String = "res://data/team_editor_contract.json"
const ROLES: Array[String] = ["FW", "MF", "DF"]
const MARKING_MODES: Array[String] = ["none", "close", "deny_space"]

static var _cache: Dictionary = {}
static var _formations: Array[String] = []


# {
#   責務: [load_rules: 係数の辞書を読み、検査済みならキャッシュから返します]
#   処理: [1: キャッシュがあれば返す; 2: 配布ファイルを読んでJSONにする; 3: validateで幅と形を検査する; 4: 成功した時だけキャッシュする]
#   引数: []
#   戻り値: [Dictionary: ok（成功の真偽）・rules（係数。失敗時は空）・error（失敗の理由。成功時は空文字）]
#   エラー: [ファイルが読めない; JSONでない; 幅の外・形式の違い]
# }
static func load_rules() -> Dictionary:
	if not _cache.is_empty():
		return {"ok": true, "rules": _cache, "error": ""}
	if not FileAccess.file_exists(RULES_PATH):
		return {"ok": false, "rules": {}, "error": "tactics_rules.json が見つかりません"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
	if not parsed is Dictionary:
		return {"ok": false, "rules": {}, "error": "tactics_rules.json がJSONの辞書ではありません"}
	var error: String = validate(parsed as Dictionary)
	if not error.is_empty():
		return {"ok": false, "rules": {}, "error": error}
	_cache = (parsed as Dictionary).duplicate(true)
	return {"ok": true, "rules": _cache, "error": ""}


# {
#   責務: [validate: 係数の形・数値・幅を検査します]
#   処理: [1: 版とレベルの範囲を確かめる; 2: 各係数が有限で幅の内か確かめる; 3: レベル±2で係数が下限・上限の内に入ることを確かめる]
#   引数: [rules: 読込んだ係数の辞書]
#   戻り値: [String: 問題の説明。問題が無ければ空文字]
# }
static func validate(rules: Dictionary) -> String:
	if not _is_integer(rules.get("format_version")) or (rules["format_version"] as int) != 1:
		return "tactics_rules.json の format_version が不正です"
	var levels: Variant = rules.get("levels")
	if not levels is Dictionary or not _is_integer((levels as Dictionary).get("min")) or not _is_integer((levels as Dictionary).get("max")) \
			or ((levels as Dictionary)["min"] as int) != -2 or ((levels as Dictionary)["max"] as int) != 2:
		return "tactics_rules.json の levels は -2..2 にしてください"
	var limits: Variant = rules.get("limits")
	if not limits is Dictionary:
		return "tactics_rules.json に limits がありません"
	var lim: Dictionary = limits as Dictionary
	for key: String in ["factor_min", "factor_max", "shift_max", "utility_max"]:
		if not _finite_number(lim.get(key)):
			return "tactics_rules.json の limits." + key + " が数ではありません"
	var factor_min: float = (lim["factor_min"] as float)
	var factor_max: float = (lim["factor_max"] as float)
	var shift_max: float = (lim["shift_max"] as float)
	var utility_max: float = (lim["utility_max"] as float)
	if factor_min <= 0.0 or factor_min >= 1.0 or factor_max <= 1.0:
		return "tactics_rules.json の係数の下限・上限が不正です"
	# 係数の掛け率（レベル1あたり）: 掛け率は±2で下限と上限の内に必ず入ります。
	var factors: Array = [["mentality", "shot_per_level", 0.3], ["mentality", "risk_per_level", 0.3],
		["width", "spacing_per_level", 0.3], ["tempo", "redecision_per_level", 0.3]]
	for entry: Array in factors:
		var value: Variant = _group(rules, entry[0] as String).get(entry[1] as String)
		if not _finite_number(value) or (value as float) < 0.0 or (value as float) > (entry[2] as float):
			return "tactics_rules.json の %s.%s が幅の外です" % [entry[0], entry[1]]
		var low: float = 1.0 - 2.0 * (value as float)
		var high: float = 1.0 + 2.0 * (value as float)
		if low < factor_min or high > factor_max:
			return "tactics_rules.json の %s.%s が係数の幅を超えます" % [entry[0], entry[1]]
	# 加算の値（守備ライン・役割の進行度・守備の効用）は幅の外を拒否します。
	var line_value: Variant = _group(rules, "defensive_line").get("progress_per_level")
	if not _finite_number(line_value) or absf((line_value as float)) > shift_max:
		return "tactics_rules.json の defensive_line.progress_per_level が幅の外です"
	# 攻撃の姿勢の加算（保持中の中盤・前線、相手の保持中の戻り位置、外側の守備の押し上げ）は幅の外を拒否します。
	var attack_rules: Dictionary = _group(rules, "attack")
	for key: String in ["progress_per_level", "recover_per_level", "outside_back_push"]:
		var attack_value: Variant = attack_rules.get(key)
		if not _finite_number(attack_value) or absf((attack_value as float)) > shift_max:
			return "tactics_rules.json の attack." + key + " が幅の外です"
	var back_count: Variant = attack_rules.get("outside_back_count")
	if not _is_integer(back_count) or (back_count as float) < 0.0 or (back_count as float) > 2.0:
		return "tactics_rules.json の attack.outside_back_count は0から2の整数にしてください"
	# 守備ラインと攻撃の姿勢を足した加算の上限（守備ラインの最大 ±2 × progress の2倍を超えない幅）。
	var total_max: Variant = lim.get("zone_total_max")
	if not _finite_number(total_max) or (total_max as float) <= 0.0 or (total_max as float) > shift_max or (total_max as float) > 2.0 * 2.0 * absf(line_value as float):
		return "tactics_rules.json の limits.zone_total_max が幅の外です"
	# プレスの疲労の掛け率（上へ・下へ別の係数）は、±2で掛け率の下限と上限の内に必ず入ります。
	var drain_up: Variant = _group(rules, "pressing").get("drain_up_per_level")
	var drain_down: Variant = _group(rules, "pressing").get("drain_down_per_level")
	if not _finite_number(drain_up) or (drain_up as float) < 0.0 or (drain_up as float) > 0.5 or 1.0 + 2.0 * (drain_up as float) > factor_max:
		return "tactics_rules.json の pressing.drain_up_per_level が幅の外です"
	if not _finite_number(drain_down) or (drain_down as float) < 0.0 or (drain_down as float) > 0.3 or 1.0 - 2.0 * (drain_down as float) < factor_min:
		return "tactics_rules.json の pressing.drain_down_per_level が幅の外です"
	var press_value: Variant = _group(rules, "pressing").get("press_utility_per_level")
	if not _finite_number(press_value) or absf((press_value as float)) > utility_max * 0.2:
		return "tactics_rules.json の pressing.press_utility_per_level が幅の外です"
	var forward_value: Variant = _group(rules, "mentality").get("forward_pass_per_level")
	if not _finite_number(forward_value) or absf((forward_value as float)) > utility_max * 0.2:
		return "tactics_rules.json の mentality.forward_pass_per_level が幅の外です"
	var role_values: Variant = _group(rules, "role").get("progress_per_role")
	if not role_values is Dictionary:
		return "tactics_rules.json の role.progress_per_role が辞書ではありません"
	for role: String in ROLES:
		var shift: Variant = (role_values as Dictionary).get(role)
		if not _finite_number(shift) or absf((shift as float)) > shift_max:
			return "tactics_rules.json の role.progress_per_role." + role + " が幅の外です"
	var marking_values: Variant = _group(rules, "marking").get("key_utility")
	if not marking_values is Dictionary:
		return "tactics_rules.json の marking.key_utility が辞書ではありません"
	var markers: Variant = _group(rules, "marking").get("max_markers")
	if not (markers is int or markers is float) or not is_finite(markers as float) or int(markers as float) != markers or (markers as float) < 1.0 or (markers as float) > 3.0:
		return "tactics_rules.json の marking.max_markers は1から3の整数にしてください"
	for mode: String in MARKING_MODES:
		var bonus: Variant = (marking_values as Dictionary).get(mode)
		if not _finite_number(bonus) or (bonus as float) < 0.0 or (bonus as float) > utility_max:
			return "tactics_rules.json の marking.key_utility." + mode + " が幅の外です"
	return ""


# {
#   責務: [formation_names: 既存の陣形名（team_editor_contract.json の formation_templates）を返します]
#   処理: [1: 一度だけ契約ファイルの陣形名を読む; 2: 以後は同じ並びを返す]
#   引数: []
#   戻り値: [Array: 陣形名の文字列の並び（読めない時は空）]
# }
static func formation_names() -> Array[String]:
	if not _formations.is_empty():
		return _formations
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FORMATIONS_PATH)) if FileAccess.file_exists(FORMATIONS_PATH) else null
	if parsed is Dictionary and (parsed as Dictionary).get("formation_templates") is Dictionary:
		for key: Variant in ((parsed as Dictionary)["formation_templates"] as Dictionary).keys():
			_formations.append(str(key))
	return _formations


# {
#   責務: [_group: 係数の中の項目の辞書を返します（無い時は空の辞書）]
#   引数: [rules: 係数の辞書; name: 項目名]
#   戻り値: [Dictionary: 項目の辞書]
# }
static func _group(rules: Dictionary, name: String) -> Dictionary:
	var value: Variant = rules.get(name)
	return value as Dictionary if value is Dictionary else {}


# {
#   責務: [_is_integer: 整数として扱える数（intかfloatの整数値）かを返します]
#   引数: [value: 判定する値]
#   戻り値: [bool: 整数ならtrue]
# }
static func _is_integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite((value as float)) and (value as float) == floorf((value as float))


# {
#   責務: [_finite_number: 有限の数かを返します（NaN・無限大・文字列は不可）]
#   引数: [value: 判定する値]
#   戻り値: [bool: 有限の数ならtrue]
# }
static func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite((value as float))
