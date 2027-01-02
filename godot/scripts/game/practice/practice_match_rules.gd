# {
#   責務: [PracticeMatchRules: 練習試合の係数を godot/data/game/practice_match_rules.json から読んで検証し、読み取り口を一か所に置きます]
#   フィールド: [FORMAT_VERSION: 対応する版; DEFAULT_PATH: 配布版の係数の場所; OFFER_KEYS: 候補の内訳の三つの名前; _default_duration: 既定の試合時間（分）; _allowed_durations: 選べる試合時間（分）; _full_match_minutes: 公式戦の一試合の分数; _offer_counts: 候補の内訳ごとの数; _reward_curve・_fatigue_curve: 強さの比から倍率への折れ線（x昇順の[比, 値]）; _window_weeks: 同じ相手の逓減を数える週数; _repeat_multipliers: 同じ相手の回数ごとの報酬の倍率]
#   補足: [係数は全てデータに置きます。値が不正な時は読込を失敗にし、練習試合を作りません。比が範囲の外の時は両端の値を使います（0除算を起こしません）]
# }
class_name PracticeMatchRules
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/practice_match_rules.json"
const OFFER_KEYS: Array[String] = ["same_tier", "adjacent_tier", "strong"]

var _default_duration: int = 45
var _allowed_durations: Array[int] = []
var _full_match_minutes: int = 90
var _offer_counts: Dictionary = {}
var _reward_curve: Array = []
var _fatigue_curve: Array = []
var _window_weeks: int = 4
var _repeat_multipliers: Array[float] = []


# {
#   責務: [load_from_path: 指定の場所のJSONを読み、検証して係数を作ります]
#   処理: [1: ファイルの存在を確かめる; 2: 文字列として読み、JSONとして解析する; 3: from_payloadで検証して作る]
#   引数: [path: 係数の場所（通常は DEFAULT_PATH）]
#   戻り値: [Dictionary: ok（成功の真偽）・rules（成功時の係数、失敗時はnull）・error（失敗の理由。成功時は空文字）]
#   副作用: [ファイルを読むだけで、書き込みません]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("練習試合の係数のデータが見つかりません: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		return _failure("練習試合の係数のJSONが解析できません: " + path)
	return from_payload(parsed)


# {
#   責務: [from_payload: 解析済みの係数のデータを検証し、係数を作ります]
#   処理: [1: 版を確かめる; 2: 試合時間（既定と選択肢・公式の分数）を読む; 3: 候補の内訳の数を読む; 4: 二つの折れ線（x昇順・正の値）を読む; 5: 逓減の週数と倍率（1以下・非増加）を読む]
#   引数: [payload: JSONを解析した値（辞書であること）]
#   戻り値: [Dictionary: ok・rules・error（失敗の理由）]
#   エラー: [版が違う・項目が無い・範囲外・既定の時間が選択肢に無い・折れ線の x が昇順でない・倍率が増える時は理由つきで失敗を返す]
# }
static func from_payload(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("練習試合の係数の一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	if not _whole_in(data.get("format_version"), FORMAT_VERSION, FORMAT_VERSION):
		return _failure("練習試合の係数の版が対応していません")
	var rules: PracticeMatchRules = PracticeMatchRules.new()
	if not _whole_in(data.get("full_match_minutes"), 1, 1000):
		return _failure("full_match_minutesが不正です")
	rules._full_match_minutes = whole_of(data["full_match_minutes"])
	if not _whole_in(data.get("default_duration_minutes"), 1, 1000):
		return _failure("default_duration_minutesが不正です")
	rules._default_duration = whole_of(data["default_duration_minutes"])
	var durations: Variant = data.get("allowed_durations_minutes")
	if not durations is Array or (durations as Array).is_empty():
		return _failure("allowed_durations_minutesが空か配列ではありません")
	for value: Variant in durations as Array:
		if not _whole_in(value, 1, 1000):
			return _failure("allowed_durations_minutesの値が不正です")
		rules._allowed_durations.append(whole_of(value))
	if not rules._allowed_durations.has(rules._default_duration):
		return _failure("既定の試合時間が選べる時間にありません")
	var counts: Variant = data.get("offer_counts")
	if not counts is Dictionary:
		return _failure("offer_countsがオブジェクトではありません")
	for key: String in OFFER_KEYS:
		if not _whole_in((counts as Dictionary).get(key), 0, 20):
			return _failure("候補の数が不正です: " + key)
		rules._offer_counts[key] = whole_of((counts as Dictionary)[key])
	var reward_points: Variant = _curve_points(data.get("strength_reward_curve"))
	if reward_points == null:
		return _failure("strength_reward_curveが不正です")
	rules._reward_curve = reward_points as Array
	var fatigue_points: Variant = _curve_points(data.get("strength_fatigue_curve"))
	if fatigue_points == null:
		return _failure("strength_fatigue_curveが不正です")
	rules._fatigue_curve = fatigue_points as Array
	var repeat: Variant = data.get("repeat")
	if not repeat is Dictionary:
		return _failure("repeatがオブジェクトではありません")
	if not _whole_in((repeat as Dictionary).get("window_weeks"), 1, 52):
		return _failure("repeat.window_weeksが不正です")
	rules._window_weeks = whole_of((repeat as Dictionary)["window_weeks"])
	var multipliers: Variant = (repeat as Dictionary).get("multipliers")
	if not multipliers is Array or (multipliers as Array).is_empty():
		return _failure("repeat.multipliersが空か配列ではありません")
	var previous: float = 1.0
	for value: Variant in multipliers as Array:
		if not (value is float or value is int) or not is_finite(PracticeMatchRules.real_of(value)) or PracticeMatchRules.real_of(value) <= 0.0 or PracticeMatchRules.real_of(value) > previous:
			return _failure("repeat.multipliersは1以下の正の値で非増加にしてください")
		previous = PracticeMatchRules.real_of(value)
		rules._repeat_multipliers.append(PracticeMatchRules.real_of(value))
	return {"ok": true, "rules": rules, "error": ""}


# {
#   責務: [default_duration: 既定の練習試合の時間（分）を返します]
#   処理: [1: 読んだ既定の時間を返す]
#   引数: []
#   戻り値: [int: 分]
# }
func default_duration() -> int:
	return _default_duration


# {
#   責務: [allowed_durations: 選べる練習試合の時間（分）の一覧を返します]
#   処理: [1: 複製を返す]
#   引数: []
#   戻り値: [Array[int]: 分の一覧（昇順とは限らない。読んだ順）]
# }
func allowed_durations() -> Array[int]:
	return _allowed_durations.duplicate()


# {
#   責務: [full_match_minutes: 公式戦の一試合の分数を返します（刻み上限の換算に使います）]
#   処理: [1: 読んだ分数を返す]
#   引数: []
#   戻り値: [int: 分]
# }
func full_match_minutes() -> int:
	return _full_match_minutes


# {
#   責務: [offer_count: 候補の内訳（same_tier・adjacent_tier・strong）ごとの数を返します]
#   処理: [1: 内訳の数を読む; 2: 内訳の名前が無ければ0を返す]
#   引数: [category: 内訳の名前]
#   戻り値: [int: 候補の数]
# }
func offer_count(category: String) -> int:
	return whole_of(_offer_counts.get(category, 0))


# {
#   責務: [reward_multiplier_for: 強さの比から、強い相手ほど高くなる報酬の倍率を線形補間で返します]
#   処理: [1: 比が両端の外なら両端の値を返す; 2: 二点の間なら線形補間する]
#   引数: [ratio: 相手の強さ÷自クラブの強さ]
#   戻り値: [float: 報酬の倍率（両端の値の間）]
# }
func reward_multiplier_for(ratio: float) -> float:
	return _interpolate(_reward_curve, ratio)


# {
#   責務: [fatigue_multiplier_for: 強さの比から、格上ほど高くなる疲労の倍率を線形補間で返します（最大1.15）]
#   処理: [1: 比が両端の外なら両端の値を返す; 2: 二点の間なら線形補間する]
#   引数: [ratio: 相手の強さ÷自クラブの強さ]
#   戻り値: [float: 疲労の倍率]
# }
func fatigue_multiplier_for(ratio: float) -> float:
	return _interpolate(_fatigue_curve, ratio)


# {
#   責務: [window_weeks: 同じ相手を数える週数（4週以内）を返します]
#   処理: [1: 読んだ週数を返す]
#   引数: []
#   戻り値: [int: 週数]
# }
func window_weeks() -> int:
	return _window_weeks


# {
#   責務: [repeat_multiplier: 同じ相手との直近の回数から、報酬の逓減の倍率を返します]
#   処理: [1: 回数が倍率の数以上なら最後の倍率を返す; 2: それ以外は回数の位置の倍率を返す]
#   引数: [count: 直近の期間内に同じ相手と行った回数（0以上）]
#   戻り値: [float: 倍率（1.0・0.8・0.6・0.5 を既定とする）]
# }
func repeat_multiplier(count: int) -> float:
	if _repeat_multipliers.is_empty():
		return 1.0
	var index: int = clampi(count, 0, _repeat_multipliers.size() - 1)
	return _repeat_multipliers[index]


# {
#   責務: [real_of: 任意の値を実数として読みます（整数も実数として扱い、それ以外は NAN を返します）]
#   処理: [1: 実数ならそのまま返す; 2: 整数なら実数にする; 3: それ以外は NAN を返す]
#   引数: [value: JSONや保存から読んだ値]
#   戻り値: [float: 実数（読めない時は NAN）]
# }
static func real_of(value: Variant) -> float:
	if value is float:
		return value as float
	if value is int:
		return float(value as int)
	return NAN


# {
#   責務: [whole_of: 任意の値を整数として読みます（小数は切り捨て、読めない時は0を返します）]
#   処理: [1: 整数ならそのまま返す; 2: 実数なら切り捨てる; 3: それ以外は0を返す]
#   引数: [value: JSONや保存から読んだ値]
#   戻り値: [int: 整数（読めない時は0）]
# }
static func whole_of(value: Variant) -> int:
	if value is int:
		return value as int
	if value is float and is_finite(value as float):
		return int(value as float)
	return 0


# {
#   責務: [_interpolate: 折れ線の上の値を、比の位置で線形補間して返します]
#   処理: [1: 比が非有限なら先頭の値を返す; 2: 先頭より小さいか末尾より大きければ端の値; 3: 二点の間で線形補間する]
#   引数: [points: [x, y] の組の一覧（xが昇順・2点以上）; x: 位置]
#   戻り値: [float: 補間した値]
# }
static func _interpolate(points: Array, x: float) -> float:
	if points.is_empty():
		return 1.0
	if not is_finite(x):
		return PracticeMatchRules.real_of((points[0] as Array)[1])
	var first: Array = points[0] as Array
	var last: Array = points[points.size() - 1] as Array
	if x <= PracticeMatchRules.real_of(first[0]):
		return PracticeMatchRules.real_of(first[1])
	if x >= PracticeMatchRules.real_of(last[0]):
		return PracticeMatchRules.real_of(last[1])
	for index: int in range(1, points.size()):
		var right: Array = points[index] as Array
		var left: Array = points[index - 1] as Array
		if x <= PracticeMatchRules.real_of(right[0]):
			var span: float = PracticeMatchRules.real_of(right[0]) - PracticeMatchRules.real_of(left[0])
			var t: float = (x - PracticeMatchRules.real_of(left[0])) / span
			return PracticeMatchRules.real_of(left[1]) + (PracticeMatchRules.real_of(right[1]) - PracticeMatchRules.real_of(left[1])) * t
	return PracticeMatchRules.real_of(last[1])


# {
#   責務: [_curve_points: 折れ線の[x, y]の一覧を検証して読みます]
#   処理: [1: 配列で2点以上あるか確かめる; 2: 各点を二つの実数として読み、yは正の有限値にする; 3: xが厳密に昇順か確かめる]
#   引数: [value: JSONの値]
#   戻り値: [Variant: 検証済みの一覧（Array）。不正なら null]
# }
static func _curve_points(value: Variant) -> Variant:
	if not value is Array or (value as Array).size() < 2:
		return null
	var points: Array = []
	var previous_x: float = -INF
	for item: Variant in value as Array:
		if not item is Array or (item as Array).size() != 2:
			return null
		var pair: Array = item as Array
		if not (pair[0] is float or pair[0] is int) or not (pair[1] is float or pair[1] is int):
			return null
		var x: float = PracticeMatchRules.real_of(pair[0])
		var y: float = PracticeMatchRules.real_of(pair[1])
		if not is_finite(x) or not is_finite(y) or y <= 0.0 or x <= previous_x:
			return null
		previous_x = x
		points.append([x, y])
	return points


# {
#   責務: [_whole_in: 値が範囲内の整数かを確かめます]
#   処理: [1: int、または小数部の無い実数か確かめる; 2: 範囲の中か確かめる]
#   引数: [value: JSONの値; low: 下限（含む）; high: 上限（含む）]
#   戻り値: [bool: 範囲内の整数ならtrue]
# }
static func _whole_in(value: Variant, low: int, high: int) -> bool:
	if value is int:
		return (value as int) >= low and (value as int) <= high
	if value is float and is_finite(value as float) and (value as float) == floorf(value as float):
		return int(value as float) >= low and PracticeMatchRules.whole_of(value as float) <= high
	return false


# {
#   責務: [_failure: 失敗の結果の辞書を作ります]
#   処理: [1: ok を偽にし、理由を入れ、rules は null にする]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・rules=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "rules": null, "error": message}
