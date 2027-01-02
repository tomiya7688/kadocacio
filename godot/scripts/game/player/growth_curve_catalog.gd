# {
#   責務: [GrowthCurveCatalog: 成長の係数のデータ（成長曲線・伸びしろの範囲・自主練・衰え）を読み、検証して保持します。係数はコードに書きません]
#   フィールド: [DEFAULT_PATH: 配布版の成長データの場所; FORMAT_VERSION: 対応するデータの版; _curves: 曲線の名前から GrowthCurve への辞書; _curve_ids: 曲線の名前の昇順の配列; _training_low・_training_high: 伸びしろの倍率の範囲; _training_floor: 特訓の倍率の下限（曲線の終わりが0でも特訓が効くための値）; _default_curve_id: 曲線が見つからない時に使う曲線の名前; _max_stored_points: 端数として貯める点の上限（絶対値）; _base_points: 週の基本の端数（点）; _points_unit: 1点の能力の変化量; _max_points: 1週に動かせる点の上限; _inactive_decay・_inactive_min: 活動の減衰と下限; _default_age・_age_min・_age_max: 年齢（年）の既定と範囲; _decline_default: 新しい選手の衰えの初期値; _growth_stats: 自主練の対象の能力（昇順）; _decline_pool: 衰えの対象の能力と週の率（能力の昇順）]
#   補足: [読込は失敗時に何も保持しません（ok が偽の時の catalog は null です）。能力キーは team_contract.json の stat_keys と一致する必要があります]
# }
class_name GrowthCurveCatalog
extends RefCounted

const DEFAULT_PATH: String = "res://data/game/growth_curves.json"
const FORMAT_VERSION: int = 1
const MAX_AGE_YEARS: float = 99.0

var _curves: Dictionary = {}
var _curve_ids: Array[String] = []
var _training_low: float = 0.55
var _training_high: float = 1.45
var _training_floor: float = 0.0
var _default_curve_id: String = ""
var _max_stored_points: float = 0.0
var _base_points: float = 0.0
var _points_unit: int = 1
var _max_points: int = 1
var _inactive_decay: float = 0.0
var _inactive_min: float = 1.0
var _default_age: float = 22.0
var _age_min: float = 1.0
var _age_max: float = 99.0
var _decline_default: bool = true
var _growth_stats: Array[String] = []
var _decline_pool: Array[Dictionary] = []


# {
#   責務: [load_from_path: 指定の場所のJSONを読み、検証して成長データを作ります]
#   処理: [1: ファイルを UTF-8 で読む; 2: JSONとして解析する; 3: from_payload で検証して作る]
#   引数: [path: 成長データの場所（通常は DEFAULT_PATH）]
#   戻り値: [Dictionary: ok（成功の真偽）・catalog（成功時のカタログ、失敗時はnull）・error（失敗の理由。成功時は空文字）]
#   副作用: [ファイルを読むだけで、書き込みません]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("成長データが見つかりません: " + path)
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		return _failure("成長データのJSONが解析できません: " + path)
	return from_payload(parsed)


# {
#   責務: [from_payload: 解析済みの成長データを検証し、カタログを作ります]
#   処理: [1: 版を確かめる; 2: 伸びしろの範囲と年齢の範囲を検証する; 3: 週の係数を検証する; 4: 衰えの区分と能力キーを検証する; 5: 曲線の点を検証する; 6: 全て通ったら保持する]
#   引数: [payload: JSONを解析した値（辞書であること）]
#   戻り値: [Dictionary: ok・catalog・error（失敗の理由）]
#   エラー: [版が違う・項目が無い・範囲外・能力キーが不正・曲線の点が昇順でない時は、理由つきで失敗を返す]
# }
static func from_payload(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("成長データの一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	if _whole_or_null(data.get("format_version")) != FORMAT_VERSION:
		return _failure("成長データの版が対応していません")
	var catalog: GrowthCurveCatalog = GrowthCurveCatalog.new()
	var training: Variant = _number_list(data.get("training_range"), 2)
	if training == null or (training as Array)[0] < 0.0 or (training as Array)[1] <= (training as Array)[0]:
		return _failure("training_rangeは0以上の2数で、低い値が高い値より小さい必要があります")
	catalog._training_low = (training as Array)[0]
	catalog._training_high = (training as Array)[1]
	var floor_value: Variant = _finite_or_null(data.get("training_floor"))
	if floor_value == null or (floor_value as float) < 0.0 or (floor_value as float) > 1.0:
		return _failure("training_floorは0以上1以下の数で書く必要があります")
	catalog._training_floor = floor_value as float
	var default_curve: Variant = data.get("default_curve_id")
	if not default_curve is String or (default_curve as String).is_empty():
		return _failure("default_curve_idは曲線の名前で書く必要があります")
	catalog._default_curve_id = default_curve as String
	var ages: Variant = data.get("age_years")
	if not ages is Dictionary:
		return _failure("age_yearsがオブジェクトではありません")
	var age_default: Variant = _finite_or_null((ages as Dictionary).get("default"))
	var age_min: Variant = _finite_or_null((ages as Dictionary).get("min"))
	var age_max: Variant = _finite_or_null((ages as Dictionary).get("max"))
	if age_default == null or age_min == null or age_max == null:
		return _failure("age_yearsのdefault・min・maxは数で書く必要があります")
	var low_age: float = age_min as float
	var default_age: float = age_default as float
	var high_age: float = age_max as float
	if not (low_age >= 1.0 and low_age <= default_age and default_age <= high_age and high_age <= MAX_AGE_YEARS):
		return _failure("age_yearsは1以上99以下で、min・default・maxの順に並ぶ必要があります")
	catalog._default_age = default_age
	catalog._age_min = low_age
	catalog._age_max = high_age
	var weekly_error: String = catalog._read_weekly(data.get("weekly"))
	if not weekly_error.is_empty():
		return _failure(weekly_error)
	var decline_error: String = catalog._read_decline(data.get("decline"))
	if not decline_error.is_empty():
		return _failure(decline_error)
	if catalog._growth_stats.is_empty():
		return _failure("自主練の対象の能力が1つもありません")
	var curve_error: String = catalog._read_curves(data.get("curves"))
	if not curve_error.is_empty():
		return _failure(curve_error)
	if not catalog._curves.has(catalog._default_curve_id):
		return _failure("default_curve_idが曲線にありません: " + catalog._default_curve_id)
	return {"ok": true, "catalog": catalog, "error": ""}


# {
#   責務: [curve: 曲線の名前から成長曲線を返します]
#   処理: [1: 辞書から名前で探す; 2: 無ければnullを返す]
#   引数: [curve_id: 曲線の名前]
#   戻り値: [GrowthCurve: 見つかった曲線（無い時はnull）]
# }
func curve(curve_id: String) -> GrowthCurve:
	return _curves.get(curve_id, null) as GrowthCurve


# {
#   責務: [curve_ids: 曲線の名前の一覧を昇順で返します]
#   処理: [1: 保持している昇順の配列を複製して返す]
#   引数: []
#   戻り値: [Array[String]: 曲線の名前の昇順の配列]
# }
func curve_ids() -> Array[String]:
	return _curve_ids.duplicate()


# {
#   責務: [training_low: 伸びしろの倍率の下限（潜在能力0のときの係数）を返します]
#   処理: [1: 保持している下限を返す]
#   引数: []
#   戻り値: [float: 下限]
# }
# {
#   責務: [training_floor: 特訓の倍率の下限（曲線の終わりが0でも特訓が効くための値）を返します]
#   処理: [1: 保持している下限を返す]
#   引数: []
#   戻り値: [float: 特訓の倍率の下限（0以上1以下）]
# }
func training_floor() -> float:
	return _training_floor


# {
#   責務: [default_curve_id: 曲線が見つからない時に使う既定の曲線の名前を返します]
#   処理: [1: 保持している名前を返す]
#   引数: []
#   戻り値: [String: 既定の曲線の名前（データにある名前）]
# }
func default_curve_id() -> String:
	return _default_curve_id


# {
#   責務: [max_stored_points: 端数として貯める点の上限（絶対値）を返します]
#   処理: [1: 保持している上限を返す]
#   引数: []
#   戻り値: [float: 上限]
# }
func max_stored_points() -> float:
	return _max_stored_points


# {
#   責務: [training_low: 伸びしろの倍率の下限（潜在能力0のときの係数）を返します]
#   処理: [1: 保持している下限を返す]
#   引数: []
#   戻り値: [float: 下限]
# }
func training_low() -> float:
	return _training_low


# {
#   責務: [training_high: 伸びしろの倍率の上限（潜在能力1のときの係数）を返します]
#   処理: [1: 保持している上限を返す]
#   引数: []
#   戻り値: [float: 上限]
# }
func training_high() -> float:
	return _training_high


# {
#   責務: [base_points: 週の自主練の基本の端数（点）を返します]
#   処理: [1: 保持している値を返す]
#   引数: []
#   戻り値: [float: 伸び率1・潜在能力の係数1のときの週あたりの点数]
# }
func base_points() -> float:
	return _base_points


# {
#   責務: [points_unit: 1点で動く能力の量を返します]
#   処理: [1: 保持している値を返す]
#   引数: []
#   戻り値: [int: 1点あたりの能力の変化量（内部の値の単位）]
# }
func points_unit() -> int:
	return _points_unit


# {
#   責務: [max_points: 1週に動かせる点数の上限（増えも減りも同じ）を返します]
#   処理: [1: 保持している値を返す]
#   引数: []
#   戻り値: [int: 1週の点数の上限]
# }
func max_points() -> int:
	return _max_points


# {
#   責務: [inactive_decay: 活動しない週ごとの自主練の減衰を返します]
#   処理: [1: 保持している値を返す]
#   引数: []
#   戻り値: [float: 1週ごとに減らす割合]
# }
func inactive_decay() -> float:
	return _inactive_decay


# {
#   責務: [inactive_min: 活動の減衰の下限を返します]
#   処理: [1: 保持している値を返す]
#   引数: []
#   戻り値: [float: 下限（0〜1）]
# }
func inactive_min() -> float:
	return _inactive_min


# {
#   責務: [default_age_years: 年齢が無い・不正な時の既定の年齢（年）を返します]
#   処理: [1: 保持している値を返す]
#   引数: []
#   戻り値: [float: 既定の年齢]
# }
func default_age_years() -> float:
	return _default_age


# {
#   責務: [age_years_range: 受け付ける年齢（年）の範囲を返します]
#   処理: [1: 下限と上限の配列を作って返す]
#   引数: []
#   戻り値: [Array[float]: [下限, 上限]]
# }
func age_years_range() -> Array[float]:
	return [_age_min, _age_max]


# {
#   責務: [decline_enabled_default: 新しい選手の衰えの初期値を返します]
#   処理: [1: 保持している値を返す]
#   引数: []
#   戻り値: [bool: 衰えを有効にするか]
# }
func decline_enabled_default() -> bool:
	return _decline_default


# {
#   責務: [growth_stats: 自主練の対象の能力キーの昇順の配列を返します]
#   処理: [1: 保持している配列を複製して返す]
#   引数: []
#   戻り値: [Array[String]: 能力キーの配列]
# }
func growth_stats() -> Array[String]:
	return _growth_stats.duplicate()


# {
#   責務: [decline_pool: 衰えの対象の能力と週の率の一覧を返します]
#   処理: [1: 率が0より大きいものを能力キーの昇順で複製して返す]
#   引数: []
#   戻り値: [Array[Dictionary]: 各要素は stat（能力キー）と rate（1週に失う点数の期待値）]
# }
func decline_pool() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: Dictionary in _decline_pool:
		result.append(item.duplicate())
	return result


# {
#   責務: [decline_total_rate: 衰えの対象全体の1週の点数の期待値（能力ごとの率の和）を返します]
#   処理: [1: 衰えの対象の率を足し合わせる]
#   引数: []
#   戻り値: [float: 1週に失う点数の和]
# }
func decline_total_rate() -> float:
	var total: float = 0.0
	for item: Dictionary in _decline_pool:
		total += item["rate"] as float
	return total


# {
#   責務: [_read_weekly: 週の係数を検証して保持します]
#   処理: [1: 辞書であることを確かめる; 2: 基本の点数・点の単位・上限・減衰・下限を数として読む; 3: 範囲外を拒否する]
#   引数: [value: weekly の値]
#   戻り値: [String: 失敗の理由（成功は空文字）]
# }
func _read_weekly(value: Variant) -> String:
	if not value is Dictionary:
		return "weeklyがオブジェクトではありません"
	var data: Dictionary = value as Dictionary
	var base: Variant = _finite_or_null(data.get("base_points_per_week"))
	var unit: Variant = _whole_or_null(data.get("points_unit"))
	var limit: Variant = _whole_or_null(data.get("max_points_per_week"))
	var decay: Variant = _finite_or_null(data.get("inactive_decay_per_week"))
	var floor_value: Variant = _finite_or_null(data.get("inactive_min_factor"))
	var stored: Variant = _finite_or_null(data.get("max_stored_points"))
	if base == null or unit == null or limit == null or decay == null or floor_value == null or stored == null:
		return "weeklyの項目が数で書かれていません"
	if (stored as float) < 0.0:
		return "weekly.max_stored_pointsは0以上で書く必要があります"
	var base_points: float = base as float
	var decay_rate: float = decay as float
	var min_factor: float = floor_value as float
	if base_points < 0.0 or (unit as int) < 1 or (limit as int) < 1 or decay_rate < 0.0 or min_factor < 0.0 or min_factor > 1.0:
		return "weeklyの値が範囲外です"
	_base_points = base_points
	_points_unit = unit as int
	_max_points = limit as int
	_inactive_decay = decay_rate
	_inactive_min = min_factor
	_max_stored_points = stored as float
	return ""


# {
#   責務: [_read_decline: 衰えの設定と能力の区分を検証して保持します]
#   処理: [1: 初期値の真偽を読む; 2: 区分の配列を一つずつ読み、率が0以上か確かめる; 3: 能力キーが team_contract の stat_keys にあり、重複しないことを確かめる; 4: 自主練の対象（全区分の能力）と衰えの対象（率が0より大きい能力）を昇順で作る]
#   引数: [value: decline の値]
#   戻り値: [String: 失敗の理由（成功は空文字）]
# }
func _read_decline(value: Variant) -> String:
	if not value is Dictionary:
		return "declineがオブジェクトではありません"
	var data: Dictionary = value as Dictionary
	if not data.get("enabled_by_default") is bool:
		return "decline.enabled_by_defaultは真偽で書く必要があります"
	_decline_default = data["enabled_by_default"] as bool
	if not data.get("categories") is Array:
		return "decline.categoriesが配列ではありません"
	var valid_stats: Array = TeamContract.values()["stat_keys"] as Array
	var seen: Dictionary = {}
	var rates: Dictionary = {}
	for item: Variant in data["categories"] as Array:
		if not item is Dictionary:
			return "declineの区分がオブジェクトではありません"
		var category: Dictionary = item as Dictionary
		var rate_value: Variant = _finite_or_null(category.get("rate_per_week"))
		if rate_value == null or (rate_value as float) < 0.0:
			return "区分の率は0以上の数で書く必要があります"
		var rate: float = rate_value as float
		if not category.get("stats") is Array:
			return "区分の能力が配列ではありません"
		for stat: Variant in category["stats"] as Array:
			var key: String = str(stat)
			if not valid_stats.has(key):
				return "存在しない能力キーです: " + key
			if seen.has(key):
				return "能力が複数の区分にあります: " + key
			seen[key] = true
			rates[key] = rate
	var names: Array = seen.keys()
	names.sort()
	for key: Variant in names:
		_growth_stats.append(str(key))
		if (rates[key] as float) > 0.0:
			_decline_pool.append({"stat": str(key), "rate": rates[key] as float})
	return ""


# {
#   責務: [_read_curves: 成長曲線の一覧を検証して保持します]
#   処理: [1: 曲線の辞書であることを確かめる; 2: 曲線ごとにピークの年齢と点（年齢の昇順・伸び率0以上）を検証する; 3: GrowthCurve を作り名前の昇順で保持する; 4: 曲線が一つも無い時は拒否する]
#   引数: [value: curves の値]
#   戻り値: [String: 失敗の理由（成功は空文字）]
# }
func _read_curves(value: Variant) -> String:
	if not value is Dictionary or (value as Dictionary).is_empty():
		return "curvesは1つ以上の曲線のオブジェクトで書く必要があります"
	var data: Dictionary = value as Dictionary
	var names: Array = data.keys()
	names.sort()
	for name: Variant in names:
		var entry: Variant = data[name]
		if not entry is Dictionary:
			return "曲線がオブジェクトではありません: " + str(name)
		var peak_value: Variant = _finite_or_null((entry as Dictionary).get("peak_age_years"))
		if peak_value == null or (peak_value as float) < _age_min or (peak_value as float) > _age_max:
			return "peak_age_yearsが年齢の範囲外です: " + str(name)
		var peak: float = peak_value as float
		var points: Array[Vector2] = []
		var last_age: float = -INF
		var raw_points: Variant = (entry as Dictionary).get("growth")
		if not raw_points is Array or (raw_points as Array).is_empty():
			return "growthは1つ以上の点の配列で書く必要があります: " + str(name)
		for pair: Variant in raw_points as Array:
			var numbers: Variant = _number_list(pair, 2)
			if numbers == null:
				return "growthの点は[年齢, 伸び率]の2数で書く必要があります: " + str(name)
			var age: float = (numbers as Array)[0] as float
			var multiplier: float = (numbers as Array)[1] as float
			if age <= last_age or multiplier < 0.0:
				return "growthの年齢は昇順で、伸び率は0以上にする必要があります: " + str(name)
			last_age = age
			points.append(Vector2(age, multiplier))
		_curves[str(name)] = GrowthCurve.new(StringName(str(name)), peak, points)
		_curve_ids.append(str(name))
	return ""


# {
#   責務: [_failure: 読込の失敗を統一の形で返します]
#   処理: [1: ok を偽にして理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok（偽）・catalog（null）・error（理由）]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "catalog": null, "error": message}


# {
#   責務: [_finite_or_null: 有限の数なら実数を返し、それ以外は null を返します]
#   処理: [1: 真偽・文字列・欠落を除く; 2: 有限の数ならその実数を返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: 有限の実数、または null]
# }
static func _finite_or_null(value: Variant) -> Variant:
	if not (value is int or value is float):
		return null
	var number: float = JsonValue.number(value, NAN)
	return number if is_finite(number) else null


# {
#   責務: [_whole_or_null: 整数値（小数表記の整数値も含む）なら int を返し、それ以外は null を返します]
#   処理: [1: 有限の数か確かめる; 2: 整数値ならintにして返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: int、または null]
# }
static func _whole_or_null(value: Variant) -> Variant:
	var number: Variant = _finite_or_null(value)
	if number == null or floorf(number as float) != (number as float):
		return null
	return int(number as float)


# {
#   責務: [_number_list: 指定の個数の有限の数の配列を読みます]
#   処理: [1: 配列で個数が合うか確かめる; 2: 各要素を有限の実数にする]
#   引数: [value: 読む値; count: 必要な個数]
#   戻り値: [Variant: Array[float]、または null]
# }
static func _number_list(value: Variant, count: int) -> Variant:
	if not value is Array or (value as Array).size() != count:
		return null
	var result: Array[float] = []
	for item: Variant in value as Array:
		var number: Variant = _finite_or_null(item)
		if number == null:
			return null
		result.append(number as float)
	return result
