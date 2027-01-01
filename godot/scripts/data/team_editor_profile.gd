# {
#   責務: [TeamEditorProfile: 生成プロファイルの表示名と、分野ごとの目標値の再配分を、Python参照のteam_template_profileと同じ規則で行います]
#   フィールド: []
# }
class_name TeamEditorProfile
extends RefCounted


# {
#   責務: [generation_profiles: 有効な生成プロファイル一覧を返します]
#   処理: [1: idが空でない辞書だけを残します; 2: 残りがなければ既定のバランスを返します]
#   引数: [options: 編集用の選択肢（generation_profilesを持つ辞書）]
#   戻り値: [Array: 有効な生成プロファイルの辞書の配列（空にはなりません）]
# }
static func generation_profiles(options: Dictionary) -> Array:
	var result: Array = []
	var raw: Variant = options.get("generation_profiles", [])
	if raw is Array:
		for entry: Variant in raw as Array:
			if entry is Dictionary and not TeamEditorNumber.py_strip(TeamEditorNumber.py_text((entry as Dictionary).get("id", ""))).is_empty():
				result.append(entry)
	if result.is_empty():
		result.append({"id": "balanced", "label": "バランス", "modifiers": {}})
	return result


# {
#   責務: [profile_label: プロファイルIDに対応する表示名を返します]
#   処理: [1: IDが一致するプロファイルを探します; 2: 見つからなければ先頭のプロファイルを使います; 3: 表示名、なければIDを返します]
#   引数: [options: 編集用の選択肢; profile_id: 生成プロファイルのID]
#   戻り値: [String: 表示名]
# }
static func profile_label(options: Dictionary, profile_id: String) -> String:
	var profiles: Array = generation_profiles(options)
	var profile: Dictionary = _find_profile(profiles, profile_id)
	return TeamEditorNumber.py_text(profile.get("label", profile.get("id", "バランス")))


# {
#   責務: [generation_field_targets: 全体の平均を保ったまま、分野ごとの目標値を生成プロファイルの補正で配分します]
#   処理: [1: プロファイルの補正値を分野へ加算します; 2: 補正の平均を引いて全体の平均を保ちます; 3: 各分野を尺度の範囲へ収め偶数丸めします]
#   引数: [base_target: 基準の目標値; profile_id: 生成プロファイルID; options: 編集用の選択肢; stat_fields: 能力の項目名]
#   戻り値: [Dictionary: 項目名から整数の目標値への辞書]
# }
static func generation_field_targets(base_target: float, profile_id: String, options: Dictionary, stat_fields: Array) -> Dictionary:
	var fields: Array = []
	for field: Variant in stat_fields:
		fields.append(TeamEditorNumber.py_text(field))
	var profile: Dictionary = _find_profile(generation_profiles(options), profile_id)
	var modifiers_value: Variant = profile.get("modifiers", {})
	var modifiers: Dictionary = modifiers_value as Dictionary if modifiers_value is Dictionary else {}
	var category_fields: Dictionary = _category_fields(options)
	var raw_bias: Dictionary = {}
	for field: String in fields:
		raw_bias[field] = 0.0
	for category_id: Variant in modifiers.keys():
		var modifier: float = TeamEditorNumber.to_number(modifiers[category_id])
		if is_nan(modifier):
			continue
		for field: Variant in category_fields.get(TeamEditorNumber.py_text(category_id), []) as Array:
			if raw_bias.has(field):
				raw_bias[field] = TeamEditorNumber.as_float(raw_bias[field]) + modifier
	var total: float = 0.0
	for field: String in fields:
		total += TeamEditorNumber.as_float(raw_bias[field])
	var center: float = total / float(fields.size()) if not fields.is_empty() else 0.0
	var targets: Dictionary = {}
	for field: String in fields:
		var value: float = float(base_target) + TeamEditorNumber.as_float(raw_bias[field]) - center
		targets[field] = TeamEditorNumber.py_round(_clamp_stat(value))
	return targets


# {
#   責務: [_find_profile: IDが一致する生成プロファイルを返し、なければ先頭を返します]
#   処理: [1: 文字列表記でIDを比べます; 2: 一致がなければ先頭を使います]
#   引数: [profiles: 有効な生成プロファイル一覧; profile_id: 探すID]
#   戻り値: [Dictionary: 見つかったプロファイル]
# }
static func _find_profile(profiles: Array, profile_id: String) -> Dictionary:
	for entry: Variant in profiles:
		if TeamEditorNumber.py_text((entry as Dictionary).get("id")) == profile_id:
			return entry as Dictionary
	return profiles[0] as Dictionary


# {
#   責務: [_category_fields: 生成分野のIDから含まれる能力項目の一覧への対応を作ります]
#   処理: [1: 辞書の分野だけを読みます; 2: IDを文字列にして対応を作ります]
#   引数: [options: 編集用の選択肢]
#   戻り値: [Dictionary: 分野IDから項目名の配列への辞書]
# }
static func _category_fields(options: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var categories: Variant = options.get("generation_categories", [])
	if not categories is Array:
		return result
	for entry: Variant in categories as Array:
		if entry is Dictionary:
			result[TeamEditorNumber.py_text((entry as Dictionary).get("id"))] = (entry as Dictionary).get("fields", [])
	return result


# {
#   責務: [_clamp_stat: 値を能力の最小値と最大値の範囲へ収めます]
#   処理: [1: 契約の尺度範囲を読みます; 2: 上限と下限で挟みます]
#   引数: [value: 収める値]
#   戻り値: [float: 範囲内の値]
# }
static func _clamp_stat(value: float) -> float:
	var stat: Dictionary = TeamEditorContract.values()["stat"] as Dictionary
	return maxf(TeamEditorNumber.as_float(stat["min"]), minf(TeamEditorNumber.as_float(stat["max"]), value))
