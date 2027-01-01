# {
#   責務: [StatScale: Pythonから導出した能力スケールを使い、JSON能力値と内部正規化値を換算します]
#   フィールド: []
# }
class_name StatScale
extends RefCounted


# {
#   責務: [bounds: チームJSONの換算元スケールを決め、情報がない場合は旧チーム互換を保ちます]
#   処理: [1: 導出契約から旧範囲とメタデータを読みます; 2: メタデータの上下限を解釈します; 3: 不正な範囲は旧範囲へ戻します]
#   引数: [payload: 能力スケールのメタデータを含むチームJSON]
#   戻り値: [Array[float]: 換算元の最小値・最大値の順。情報の欠落や不正値には旧範囲を返します]
# }
static func bounds(payload: Dictionary) -> Array[float]:
	# スケール定数を複製せず、Python正本から導出した契約を参照します。
	var scale: Dictionary = TeamContract.values()["scale"] as Dictionary
	var legacy: Array[float] = [scale["legacy_min"] as float, scale["legacy_max"] as float]
	var metadata: Variant = payload.get(scale["metadata_key"])
	if not metadata is Dictionary:
		return legacy
	# メタデータがある場合、欠けた上下限は現行範囲の値で補います。
	var current: Dictionary = scale["current"] as Dictionary
	var low: float = JsonValue.number((metadata as Dictionary).get("最小", current["最小"]), NAN)
	var high: float = JsonValue.number((metadata as Dictionary).get("最大", current["最大"]), NAN)
	return bounds_from_numbers(low, high)


# {
#   責務: [bounds_from_numbers: 解釈済みの最小値・最大値を検証し、換算元の範囲を決めます]
#   処理: [1: 両方が有限で最大が最小より大きいか確かめます; 2: 満たさない場合は旧チーム互換の範囲を返します]
#   引数: [low: 換算元の最小値（解釈できない場合はNAN）; high: 換算元の最大値（同上）]
#   戻り値: [Array[float]: 検証済みの最小値・最大値。不正な場合は旧範囲]
# }
static func bounds_from_numbers(low: float, high: float) -> Array[float]:
	# 非有限値や逆転・同値の範囲を、換算式へ渡さないようにします。
	var scale: Dictionary = TeamContract.values()["scale"] as Dictionary
	if not is_finite(low) or not is_finite(high) or high <= low:
		return [scale["legacy_min"] as float, scale["legacy_max"] as float]
	return [low, high]


# {
#   責務: [current_bounds: 現行能力スケールの上下限を、共有契約から取得します]
#   処理: [1: 現行メタデータの最小値と最大値を順に取り出します]
#   引数: []
#   戻り値: [Array[float]: 現行範囲の最小値・最大値を持つ新しい配列]
# }
static func current_bounds() -> Array[float]:
	# 呼び出し元へ独立した配列を返し、契約内のメタデータを変更させません。
	var current: Dictionary = (TeamContract.values()["scale"] as Dictionary)["current"] as Dictionary
	return [current["最小"] as float, current["最大"] as float]


# {
#   責務: [normalize: 現行スケールの能力値を、試合計算に使う0..1へ変換します]
#   処理: [1: 値を数値へ変換し現行範囲へ制限します; 2: 最小値と範囲幅から正規化します]
#   引数: [value: 現行スケールでの能力値; fallback: 変換できない入力に使う現行スケールの既定値]
#   戻り値: [float: 0..1の能力値。NaNの制限方法もPython参照と同じです]
# }
static func normalize(value: Variant, fallback: float) -> float:
	# 入力の変換失敗と範囲外を、参照実装と同じ既定値・制限方法で処理します。
	var limits: Array[float] = current_bounds()
	var numeric: float = JsonValue.python_clamp(JsonValue.number(value, fallback), limits[0], limits[1])
	# 範囲幅が1未満の場合も、Python正本と同じ分母を使います。
	return (numeric - limits[0]) / maxf(1.0, limits[1] - limits[0])


# {
#   責務: [remap: 旧または指定スケールの能力値を、相対的な強さを保って現行スケールへ換算します]
#   処理: [1: 不正・非有限の入力を元範囲の最小値へ戻します; 2: 元範囲内の比率を計算します; 3: 現行範囲へ写して偶数丸めします]
#   引数: [value: 換算前の能力値; source: boundsなどで検証済みの最小値・最大値を持つ2要素配列]
#   戻り値: [int: 元範囲内の比率を現行範囲へ写した保存用能力値。偶数丸めによる整数化の誤差は生じます]
# }
static func remap(value: Variant, source: Array[float]) -> int:
	# JSON値の解釈に失敗した入力は、元範囲の最小値として扱います。
	return remap_number(JsonValue.number(value, source[0]), source, source[0])


# {
#   責務: [remap_number: 解釈済みの実数を、元範囲内の比率を保って現行スケールの整数へ換算します]
#   処理: [1: 非有限の入力をfallbackへ置き換えます; 2: 元範囲で制限して0..1の比率を求めます; 3: 現行範囲へ写して偶数丸めします]
#   引数: [numeric: 換算前の実数（NANや無限大も可）; source: 検証済みの元の最小値・最大値; fallback: 非有限の入力に使う実数]
#   戻り値: [int: 現行スケールの保存用能力値。Python参照のround()と同じ偶数丸め]
# }
static func remap_number(numeric: float, source: Array[float], fallback: float) -> int:
	# 非有限値は通常の上下限制限へ渡さず、呼び出し元が選んだ既定値として扱います。
	var finite_value: float = numeric if is_finite(numeric) else fallback
	# 元スケールの位置だけを求めるため、現行範囲の変更でも強さは変えません。
	var unit: float = (clampf(finite_value, source[0], source[1]) - source[0]) / maxf(1.0, source[1] - source[0])
	# 現行範囲へ写した後の0.5境界は、Pythonと同じ偶数へ丸めます。
	var current: Array[float] = current_bounds()
	return JsonValue.round_even(current[0] + clampf(unit, 0.0, 1.0) * (current[1] - current[0]))


# {
#   責務: [percentage: 戦術への忠実さなどの百分率を、能力スケールとは別に正規化します]
#   処理: [1: 変換した値を0..100へ制限し、100で割ります]
#   引数: [value: 百分率で表す値; fallback: 変換できない入力の百分率。既定は50]
#   戻り値: [float: 0..1の割合。能力値の旧スケール換算は行いません]
# }
static func percentage(value: Variant, fallback: float = 50.0) -> float:
	# 忠実さは0..100の独立した指標なので、能力値の上下限を適用しません。
	return JsonValue.python_clamp(JsonValue.number(value, fallback), 0.0, 100.0) / 100.0


# {
#   責務: [grade: 現行能力値に対応する表示ランクを、Pythonから導出したしきい値で決めます]
#   処理: [1: 降順のランク表で最初に満たす下限を探します; 2: 該当しない値は最低ランクへ戻します]
#   引数: [value: 現行スケールの能力値または能力系統の平均値]
#   戻り値: [String: 該当ランク。しきい値と同じ値は上側のランク、該当なしはE-]
# }
static func grade(value: float) -> String:
	# 契約のランク表は下限の降順なので、最初の一致で分類が決まります。
	var rows: Array = (TeamContract.values()["scale"] as Dictionary)["grades"] as Array
	for item: Variant in rows:
		var row: Dictionary = item as Dictionary
		if value >= (row["minimum"] as float):
			return row["rank"] as String
	# 最低しきい値未満やNaNのように一致しない値も、表示結果を返します。
	return "E-"


# {
#   責務: [legacy_to_current: 旧スケール（50..1250）の能力値を、比率を保って現行スケールの実数へ換算します]
#   処理: [1: 非有限の入力を旧範囲の最小値へ置き換える; 2: 旧範囲で制限して比率を求める; 3: 現行範囲へ丸めなしで写す]
#   引数: [value: 旧スケールの実数]
#   戻り値: [float: 現行スケールの実数（丸めなし）。Python参照のlegacy_player_statと同じ式]
# }
static func legacy_to_current(value: float) -> float:
	var legacy_low: float = _legacy_low()
	var legacy_high: float = _legacy_high()
	var finite_value: float = value if is_finite(value) else legacy_low
	var span: float = maxf(1.0, legacy_high - legacy_low)
	var unit: float = (clampf(finite_value, legacy_low, legacy_high) - legacy_low) / span
	var current: Array[float] = current_bounds()
	return current[0] + clampf(unit, 0.0, 1.0) * (current[1] - current[0])


# {
#   責務: [legacy_delta: 旧スケールでの差分を、現行スケールの差分へ同じ比率で換算します]
#   処理: [1: 現行範囲幅を旧範囲幅で割って係数を求める; 2: 差分へ係数を掛ける]
#   引数: [value: 旧スケールの差分]
#   戻り値: [float: 現行スケールの差分（丸めなし）]
# }
static func legacy_delta(value: float) -> float:
	var current: Array[float] = current_bounds()
	return value * (current[1] - current[0]) / (_legacy_high() - _legacy_low())


# {
#   責務: [current_to_legacy: 現行スケールの能力値を、旧スケールの実数へ戻します]
#   処理: [1: 現行範囲で正規化する（変換失敗は現行の最小値）; 2: 旧範囲へ写す]
#   引数: [value: 現行スケールの能力値（文字列や数値も可）]
#   戻り値: [float: 旧スケールの実数（丸めなし）]
# }
static func current_to_legacy(value: Variant) -> float:
	var current: Array[float] = current_bounds()
	return _legacy_low() + normalize(value, current[0]) * (_legacy_high() - _legacy_low())


# {
#   責務: [mean_tolerance: チーム平均の許容差（旧スケール±10相当）を現行スケールで返します]
#   処理: [1: 旧スケールの10をlegacy_deltaで換算する]
#   引数: []
#   戻り値: [float: 現行スケールでの平均の許容差]
# }
static func mean_tolerance() -> float:
	return legacy_delta(10.0)


# {
#   責務: [legacy_bounds: 旧スケール（50..1250）の最小値と最大値を契約から読みます]
#   処理: [1: 契約のlegacy_min・legacy_maxを順に取り出す]
#   引数: []
#   戻り値: [Array[float]: 旧スケールの最小値・最大値の順の新しい配列]
# }
static func legacy_bounds() -> Array[float]:
	return [_legacy_low(), _legacy_high()]


# {
#   責務: [_legacy_low: 旧スケールの最小値を契約から読みます]
#   処理: [1: 契約のscaleからlegacy_minを取り出す]
#   引数: []
#   戻り値: [float: 旧スケールの最小値]
# }
static func _legacy_low() -> float:
	return (TeamContract.values()["scale"] as Dictionary)["legacy_min"] as float


# {
#   責務: [_legacy_high: 旧スケールの最大値を契約から読みます]
#   処理: [1: 契約のscaleからlegacy_maxを取り出す]
#   引数: []
#   戻り値: [float: 旧スケールの最大値]
# }
static func _legacy_high() -> float:
	return (TeamContract.values()["scale"] as Dictionary)["legacy_max"] as float
