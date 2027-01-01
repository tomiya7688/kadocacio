# {
#   責務: [TeamTunerField: 選手1人・能力1項目について、役割・タイプから配分の向き（係数）を求めます]
#   フィールド: []
#   補足: [Python正本の _player_role・_field_factor・_number と同じ規則です。裏能力の行動傾向は契約の対応表を使います]
# }
class_name TeamTunerField
extends RefCounted


# {
#   責務: [number: 能力の値をPythonのfloat変換と同じ規則で実数にし、解釈できなければ既定値を返します]
#   処理: [1: TeamEditorNumberで実数にする; 2: NaNなら既定値を返す]
#   引数: [value: JSONから読んだ値; fallback: 解釈できない時の値]
#   戻り値: [float: 解釈した実数、または既定値]
# }
static func number(value: Variant, fallback: float = 0.0) -> float:
	var parsed: float = TeamEditorNumber.to_number(value)
	return fallback if is_nan(parsed) else parsed


# {
#   責務: [player_role: 選手の役割（GK・DF・MF・FW）を、役割名か縦位置から決めます]
#   処理: [1: ポジションが4種のいずれかならそれを返す; 2: 縦位置を整数にできなければMFとする; 3: 縦位置の範囲で役割を決める]
#   引数: [player: 選手の辞書（読むだけ）]
#   戻り値: [String: GK・DF・MF・FWのいずれか]
# }
static func player_role(player: Dictionary) -> String:
	var role: String = str(player.get("ポジション", ""))
	if role in ["GK", "DF", "MF", "FW"]:
		return role
	var raw_y: Variant = player.get("ポジションY", 0)
	var parsed: float = TeamEditorNumber.to_number(raw_y)
	# 文字列は整数の表記だけを縦位置として受け付け、Pythonのint()の失敗と同じくMFにします。
	if is_nan(parsed) or (raw_y is String and not is_integer_text(raw_y as String)):
		return "MF"
	var position_y: int = TeamEditorNumber.as_int(parsed)
	if position_y == 11:
		return "GK"
	if position_y <= 3:
		return "FW"
	if position_y <= 7:
		return "MF"
	return "DF"


# {
#   責務: [field_factor: 選手と能力名から、配分の向きを表す係数を求めます]
#   処理: [1: 役割の係数を取る; 2: タイプの係数を掛ける; 3: 行動傾向の係数を掛ける（表に無ければ掛けない）; 4: 0.58..1.38へ制限する]
#   引数: [player: 選手の辞書; field: 能力名; style_map: 能力名から行動傾向名への対応（空可）; preferences: タイプ別の行動傾向比率（空可）]
#   戻り値: [float: 0.58..1.38の係数]
# }
static func field_factor(player: Dictionary, field: String, style_map: Dictionary, preferences: Dictionary) -> float:
	var role: String = player_role(player)
	var player_type: String = str(player.get("プレイヤータイプ", "オールラウンド"))
	var factor: float = TeamTunerWeights.role_boost(role, field)
	factor *= TeamTunerWeights.type_boost(player_type, field)
	var behavior: String = str(style_map.get(field, ""))
	if not behavior.is_empty():
		var type_table: Dictionary = preferences.get(player_type, preferences.get("オールラウンド", {})) as Dictionary
		var preference: float = number(type_table.get(behavior, 0.5), 0.5)
		factor *= 0.80 + preference * 0.40
	return clampf(factor, 0.58, 1.38)


# {
#   責務: [is_integer_text: 文字列が整数の表記か確かめます]
#   処理: [1: 前後の空白を除く; 2: 符号と数字だけの形か調べる]
#   引数: [text: 調べる文字列]
#   戻り値: [bool: 整数表記ならtrue]
# }
static func is_integer_text(text: String) -> bool:
	var trimmed: String = TeamEditorNumber.py_strip(text)
	return RegEx.create_from_string("^[+-]?[0-9]+$").search(trimmed) != null
