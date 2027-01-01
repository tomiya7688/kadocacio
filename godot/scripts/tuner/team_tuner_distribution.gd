# {
#   責務: [TeamTunerDistribution: 能力値の配分の変異・平均の固定・カテゴリ内の正規化を行います]
#   フィールド: []
#   補足: [Python正本の _normalize_cells・mutate_payload_distribution・enforce_category_mean_limits と同じ乱数消費順です]
# }
class_name TeamTunerDistribution
extends RefCounted


# {
#   責務: [normalize_cells: 同じ分野の能力値を、目標平均と合計を保つ整数へ直します]
#   処理: [1: 範囲内へ制限した値を、平均が目標に近づくまで一様に動かす（最大40回）; 2: 整数へ丸め、目標合計との差を範囲内で1ずつ配る; 3: 文字列にして選手へ書き戻す]
#   引数: [cells: [選手の辞書, 能力名] の配列（書き換える）; target: 目標平均（現行スケール）]
#   戻り値: [void: 選手の能力値を書き換えます]
# }
static func normalize_cells(cells: Array, target: float) -> void:
	if cells.is_empty():
		return
	var lowest: float = StatScale.current_bounds()[0]
	var highest: float = StatScale.current_bounds()[1]
	var values: Array[float] = []
	for cell_value: Variant in cells:
		var cell: Array = cell_value as Array
		var raw: float = TeamTunerField.number((cell[0] as Dictionary).get(cell[1]), target)
		values.append(clampf(raw, lowest, highest))
	for _iteration: int in 40:
		var total: float = 0.0
		for value: float in values:
			total += value
		var difference: float = target - total / float(values.size())
		if absf(difference) < 0.35:
			break
		for index: int in values.size():
			values[index] = clampf(values[index] + difference, lowest, highest)
	var integers: Array[int] = []
	for value: float in values:
		integers.append(TeamEditorNumber.py_round(value))
	var integer_total: int = 0
	for integer: int in integers:
		integer_total += integer
	var remaining: int = TeamEditorNumber.py_round(target * float(integers.size())) - integer_total
	var direction: int = 1 if remaining > 0 else -1
	var cursor: int = 0
	while remaining != 0 and cursor < integers.size() * 4:
		var index: int = cursor % integers.size()
		var candidate: int = integers[index] + direction
		if candidate >= int(lowest) and candidate <= int(highest):
			integers[index] = candidate
			remaining -= direction
		cursor += 1
	for index: int in cells.size():
		var cell: Array = cells[index] as Array
		(cell[0] as Dictionary)[cell[1]] = str(integers[index])


# {
#   責務: [mutate_payload_distribution: カテゴリの合計を保ったまま、能力点を分野の中で移し替えます]
#   処理: [1: 対象分野ごとに選手×能力の組を作る; 2: 移す回数だけ2組を選び、役割の係数の高い側へ（68%）または無作為に（32%）移す; 3: 移す量を正規分布で決め、範囲内に収めて両方へ書く]
#   引数: [payload: チームデータ（書き換える）; categories: 分野の定義の配列; include_hidden: 裏能力を含むか; rng: 乱数源; strength: 変異の強さ（0.01..0.22へ制限）]
#   戻り値: [int: 書き換えた項目の数（移動1回につき2）]
#   副作用: [payloadの能力値を書き換えます。乱数を消費します]
# }
static func mutate_payload_distribution(payload: Dictionary, categories: Array, include_hidden: bool, rng: PythonRandomStream, strength: float = 0.07) -> int:
	var players: Array = _players(payload)
	var changes: int = 0
	var bounded: float = clampf(strength, 0.01, 0.22)
	var lowest: float = StatScale.current_bounds()[0]
	var highest: float = StatScale.current_bounds()[1]
	var styles: Dictionary = TeamTunerAdjust.behavior_map()
	var preferences: Dictionary = TeamTunerAdjust.preference_table()
	for category_value: Variant in categories:
		var category: Dictionary = category_value as Dictionary
		if TeamTunerAdjust.is_hidden(category) and not include_hidden:
			continue
		var cells: Array = _cells(players, category)
		if cells.size() < 2:
			continue
		var category_mean: float = 0.0
		for cell_value: Variant in cells:
			var cell: Array = cell_value as Array
			category_mean += TeamTunerField.number((cell[0] as Dictionary).get(cell[1]), TeamTunerAdjust.default_stat())
		category_mean /= float(cells.size())
		var transfer_count: int = maxi(1, TeamEditorNumber.py_round(float(cells.size()) * (0.035 + bounded * 0.42)))
		for _transfer: int in transfer_count:
			var pair: Array = rng.sample(_range_array(cells.size()), 2)
			var first: Array = cells[pair[0] as int] as Array
			var second: Array = cells[pair[1] as int] as Array
			var first_factor: float = TeamTunerField.field_factor(first[0] as Dictionary, first[1] as String, styles, preferences)
			var second_factor: float = TeamTunerField.field_factor(second[0] as Dictionary, second[1] as String, styles, preferences)
			var receiver: Array = first
			var donor: Array = second
			if rng.random() < 0.68:
				if first_factor < second_factor:
					receiver = second
					donor = first
			else:
				if not rng.random() < 0.5:
					receiver = second
					donor = first
			var receiver_value: int = TeamEditorNumber.py_round(TeamTunerField.number((receiver[0] as Dictionary).get(receiver[1]), category_mean))
			var donor_value: int = TeamEditorNumber.py_round(TeamTunerField.number((donor[0] as Dictionary).get(donor[1]), category_mean))
			var transferable: int = mini(int(highest) - receiver_value, donor_value - int(lowest))
			if transferable <= 0:
				continue
			var legacy_mean: float = StatScale.current_to_legacy(category_mean)
			var typical: float = maxf(StatScale.legacy_delta(4.0), StatScale.legacy_delta(legacy_mean * bounded * 0.55))
			var drawn: int = absi(TeamEditorNumber.py_round(rng.gauss(typical, typical * 0.42)))
			var amount: int = mini(transferable, maxi(1, drawn))
			(receiver[0] as Dictionary)[receiver[1]] = str(receiver_value + amount)
			(donor[0] as Dictionary)[donor[1]] = str(donor_value - amount)
			changes += 2
	return changes


# {
#   責務: [enforce_category_mean_limits: 分野の平均が開始時の許容差を超えた時だけ、その分野を開始時平均へ戻します]
#   処理: [1: 現在の平均を求める; 2: 分野ごとに許容差内なら何もしない; 3: 外れていれば全選手の分野の能力を開始時平均へ正規化する]
#   引数: [payload: チームデータ（書き換える）; baseline_means: 開始時の分野平均; categories: 分野の定義; include_hidden: 裏能力を含むか; tolerance: 許容差（現行スケール）]
#   戻り値: [void: 必要な分野の能力値を書き換えます]
# }
static func enforce_category_mean_limits(payload: Dictionary, baseline_means: Dictionary, categories: Array, include_hidden: bool, tolerance: float) -> void:
	var players: Array = _players(payload)
	var current_means: Dictionary = TeamTunerAdjust.category_mean_values(payload, categories)
	for category_value: Variant in categories:
		var category: Dictionary = category_value as Dictionary
		if TeamTunerAdjust.is_hidden(category) and not include_hidden:
			continue
		var category_id: String = str(category.get("id"))
		var baseline: float = TeamTunerField.number(baseline_means.get(category_id, current_means.get(category_id, TeamTunerAdjust.default_stat())), TeamTunerAdjust.default_stat())
		var current: float = TeamTunerField.number(current_means.get(category_id, baseline), baseline)
		if baseline - tolerance <= current and current <= baseline + tolerance:
			continue
		normalize_cells(_cells(players, category), baseline)


# {
#   責務: [_players: 選手一覧の辞書だけを取り出します]
#   処理: [1: 選手一覧が配列か確かめる; 2: 辞書の選手だけを残す]
#   引数: [payload: チームデータ（読むだけ）]
#   戻り値: [Array: 選手の辞書の配列（参照を共有）]
# }
static func _players(payload: Dictionary) -> Array:
	var result: Array = []
	var source: Variant = payload.get("選手一覧", [])
	if not source is Array:
		return result
	for player: Variant in source as Array:
		if player is Dictionary:
			result.append(player)
	return result


# {
#   責務: [_cells: 分野に属する選手×能力の組を作ります]
#   処理: [1: 選手ごとに分野の能力名を並べる]
#   引数: [players: 選手の辞書の配列; category: 分野の定義]
#   戻り値: [Array: [選手, 能力名] の配列]
# }
static func _cells(players: Array, category: Dictionary) -> Array:
	var cells: Array = []
	for player: Variant in players:
		for field: Variant in category.get("fields", []) as Array:
			cells.append([player, str(field)])
	return cells


# {
#   責務: [_range_array: 0からcount-1までの添字の配列を作ります]
#   処理: [1: 順に並べる]
#   引数: [count: 個数]
#   戻り値: [Array: 整数の配列]
# }
static func _range_array(count: int) -> Array:
	var result: Array = []
	for index: int in count:
		result.append(index)
	return result
