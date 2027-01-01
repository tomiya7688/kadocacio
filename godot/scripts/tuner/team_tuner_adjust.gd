# {
#   責務: [TeamTunerAdjust: 分野ごとの能力値の自動調整・分野の平均と順位の集計を行います]
#   フィールド: []
#   補足: [Python正本の auto_adjust_payload・payload_category_summary・category_mean_values と同じ式と乱数消費順です。能力換算はStatScaleを使います]
# }
class_name TeamTunerAdjust
extends RefCounted


# {
#   責務: [auto_adjust_payload: 目標平均を保ったまま、役割・タイプに合わせて分野の能力値を決め直します]
#   処理: [1: 対象の選手（位置の指定があればその選手だけ）を集める; 2: 分野ごとに目標を現行範囲へ制限し旧スケールへ写す; 3: 選手×能力ごとに係数と正規乱数で値を作り現行スケールへ戻す; 4: 分野の平均を目標へ正規化する]
#   引数: [payload: チームデータ（書き換える）; targets: 分野IDから目標値; categories: 分野の定義; player_indices: 対象の選手位置（nullなら全員）; include_hidden: 裏能力を含むか; rng: 乱数源; mutation: 揺らぎの追加量]
#   戻り値: [int: 値が変わった項目の数（正規化前に数えた件数）]
#   副作用: [payloadの能力値を書き換えます。乱数を消費します]
# }
static func auto_adjust_payload(payload: Dictionary, targets: Dictionary, categories: Array, player_indices: Variant, include_hidden: bool, rng: PythonRandomStream, mutation: float = 0.0) -> int:
	var players_source: Variant = payload.get("選手一覧", [])
	if not players_source is Array:
		return 0
	var players: Array = players_source as Array
	# JSON由来の添字は浮動小数になり得るため、整数へ揃えてから照合します。
	var wanted: Array[int] = []
	if player_indices != null:
		for index_value: Variant in player_indices as Array:
			wanted.append(TeamEditorNumber.as_int(index_value))
	var selected: Array = []
	for index: int in players.size():
		var player_value: Variant = players[index]
		if not player_value is Dictionary:
			continue
		if player_indices == null or wanted.has(index):
			selected.append(player_value)
	var changes: int = 0
	var lowest: float = StatScale.current_bounds()[0]
	var highest: float = StatScale.current_bounds()[1]
	var styles: Dictionary = behavior_map()
	var preferences: Dictionary = preference_table()
	var legacy: Array[float] = StatScale.legacy_bounds()
	for category_value: Variant in categories:
		var category: Dictionary = category_value as Dictionary
		if is_hidden(category) and not include_hidden:
			continue
		var category_id: String = str(category.get("id"))
		var target: float = clampf(TeamTunerField.number(targets.get(category_id, default_stat()), default_stat()), lowest, highest)
		var legacy_target: float = StatScale.current_to_legacy(target)
		var cells: Array = []
		for player_value: Variant in selected:
			var player: Dictionary = player_value as Dictionary
			for field_value: Variant in category.get("fields", []) as Array:
				var field: String = str(field_value)
				var factor: float = TeamTunerField.field_factor(player, field, styles, preferences)
				# 旧スケールで係数と揺らぎを作り、現行の編集用スケールへ戻します（Python参照と同じ順序）。
				var jitter: float = rng.gauss(0.0, legacy_target * (0.018 + mutation))
				var legacy_value: float = clampf(legacy_target * factor + jitter, legacy[0], legacy[1])
				var value: int = TeamEditorNumber.py_round(StatScale.legacy_to_current(legacy_value))
				if str(player.get(field, "")) != str(value):
					changes += 1
				player[field] = str(value)
				cells.append([player, field])
		TeamTunerDistribution.normalize_cells(cells, target)
	return changes


# {
#   責務: [payload_category_summary: 全選手の分野ごとの平均と順位を求めます]
#   処理: [1: 選手の辞書だけを対象にする; 2: 分野ごとに選手の平均を求め、その平均の順位を決める]
#   引数: [payload: チームデータ（読むだけ）; categories: 分野の定義]
#   戻り値: [Dictionary: 分野IDから [平均(float), 順位(String)] の配列]
# }
static func payload_category_summary(payload: Dictionary, categories: Array) -> Dictionary:
	var players: Array = TeamTunerDistribution._players(payload)
	var result: Dictionary = {}
	var thresholds: Array = rank_thresholds()
	for category_value: Variant in categories:
		var category: Dictionary = category_value as Dictionary
		var total: float = 0.0
		for player_value: Variant in players:
			total += category_average(player_value as Dictionary, category)
		var average: float = total / float(players.size()) if not players.is_empty() else 0.0
		result[str(category.get("id"))] = [average, TeamRank.rank_for_average(average, thresholds)]
	return result


# {
#   責務: [category_mean_values: 全選手の分野ごとの平均だけを取り出します]
#   処理: [1: payload_category_summaryを呼ぶ; 2: 分野IDから平均だけを写す]
#   引数: [payload: チームデータ（読むだけ）; categories: 分野の定義]
#   戻り値: [Dictionary: 分野IDから平均(float)]
# }
static func category_mean_values(payload: Dictionary, categories: Array) -> Dictionary:
	var result: Dictionary = {}
	var summary: Dictionary = payload_category_summary(payload, categories)
	for category_id: Variant in summary.keys():
		result[category_id] = TeamTunerField.number((summary[category_id] as Array)[0], 0.0)
	return result


# {
#   責務: [category_average: 選手1人の分野の平均を求めます（欠けた能力は0として数えます）]
#   処理: [1: 分野の能力名ごとに数値化する（失敗は0）; 2: 合計を能力名の数で割る; 3: 能力名が無ければ0]
#   引数: [record: 選手の辞書（読むだけ）; category: 分野の定義]
#   戻り値: [float: 分野の平均]
# }
static func category_average(record: Dictionary, category: Dictionary) -> float:
	var fields: Array = category.get("fields", []) as Array
	if fields.is_empty():
		return 0.0
	var total: float = 0.0
	for field: Variant in fields:
		total += TeamTunerField.number(record.get(str(field)), 0.0)
	return total / float(fields.size())


# {
#   責務: [is_hidden: 分野が裏能力かを、JSONの真偽値から判定します]
#   処理: [1: hiddenの項目が真ならtrue]
#   引数: [category: 分野の定義]
#   戻り値: [bool: 裏能力ならtrue]
# }
static func is_hidden(category: Dictionary) -> bool:
	return TeamEditorNumber.truthy(category.get("hidden", false))


# {
#   責務: [default_stat: 能力の既定値（現行スケール）を契約から読みます]
#   処理: [1: 契約のscaleのplayer_defaultを返す]
#   引数: []
#   戻り値: [float: 既定値]
# }
static func default_stat() -> float:
	return (TeamContract.values()["scale"] as Dictionary)["player_default"] as float


# {
#   責務: [behavior_map: 能力名から行動傾向名への対応を、契約の対応表を逆に引いて作ります]
#   処理: [1: 契約のstyle_fieldsを読む; 2: 値と鍵を入れ替える]
#   引数: []
#   戻り値: [Dictionary: 内部の能力名から行動傾向名への辞書]
# }
static func behavior_map() -> Dictionary:
	var result: Dictionary = {}
	var style: Dictionary = TeamContract.values()["style_fields"] as Dictionary
	for behavior: Variant in style.keys():
		result[str(style[behavior])] = str(behavior)
	return result


# {
#   責務: [preference_table: タイプ別の行動傾向の比率を契約から読みます]
#   処理: [1: 契約のtype_preferencesを返す]
#   引数: []
#   戻り値: [Dictionary: タイプ名から行動傾向ごとの比率の辞書]
# }
static func preference_table() -> Dictionary:
	return TeamContract.values()["type_preferences"] as Dictionary


# {
#   責務: [rank_thresholds: チューナーの順位のしきい値を、契約から読みます]
#   処理: [1: 契約のチューナー設定のrank_thresholdsを返す]
#   引数: []
#   戻り値: [Array: 順位とminimumの辞書の配列（上から降順）]
# }
static func rank_thresholds() -> Array:
	return (TeamEditorContract.values()["tuner"] as Dictionary)["rank_thresholds"] as Array
