extends SceneTree

# {
#   責務: [test_fatigue_balance: 疲労の係数の目標（張り付かない・休むと下がる・強敵の方が疲れる・特訓で行き詰まらない）を、実際の FatigueService と係数で確かめます（#168）]
#   フィールド: [WEEKS: 測る週の数; STAMINA: 試合の終わりの体力の割合（実測の平均に合わせた値）; REST_WEEK: 休ませる週の番号（3週に1回）]
#   副作用: [ファイルを書きません。標準出力に判定を出し、完了の印と終了コードを出します]
#   補足: [試合の記録を使わず、90分の試合の増えを直接使うため、60秒以内に終わります。重い比較（実際の試合）は test_practice_balance.gd が行います]
# }
const WEEKS: int = 12
const STAMINA: float = 0.25
const REST_WEEK: int = 2
const FULL_MINUTES: float = 90.0
const TRAINING_DELTA: float = 6.0

var _assertions: int = 0
var _failures: int = 0
var _rules: FatigueRules = null


# {
#   責務: [_initialize: 本体を一度遅らせて実行します]
#   処理: [1: _run を呼び出し側の後で実行する]
#   引数: []
#   戻り値: [void: 何も返しません]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 係数を読み、目標の判定を行って完了の印と終了コードを出します]
#   処理: [1: 係数を読む（失敗なら終了）; 2: 固定の先発・休養・強敵・特訓の推移を作る; 3: 目標ごとに判定する; 4: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var loaded: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	_expect(loaded.get("ok", false) as bool, "疲労の係数を読める")
	if loaded.get("ok", false) as bool:
		_rules = loaded["rules"] as FatigueRules
		_check_targets()
	print("KADOCALCIO_FATIGUE_BALANCE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_targets: 目標のうち、張り付かないこと・休むと下がること・強敵の方が疲れること・特訓で行き詰まらないことを判定します]
#   処理: [1: 固定の先発の推移を作り、6週以降が上限に張り付かず目標の帯に入るか確かめる; 2: 休養の推移を作り、固定より10以上低く、休んだ後は50未満か確かめる; 3: 強敵の倍率の増えが1.15倍か確かめる; 4: 特訓だけの推移が上限に張り付かないか確かめる; 5: 比例の回復が無い古い係数が0として読まれるか確かめる]
#   引数: []
#   戻り値: [void: 判定を _expect で記録します]
# }
func _check_targets() -> void:
	var fixed: Array[float] = _weekly_run(-1, 1.0)
	var fixed_tail: float = _mean_range(fixed, 6, WEEKS - 1)
	_expect(fixed_tail >= 55.0 and fixed_tail <= 70.0, "固定の先発は6週以降 55〜70 で落ち着く（平均 %.1f）" % fixed_tail)
	_expect(_max_range(fixed, 6, WEEKS - 1) < 95.0, "固定の先発は6週以降に95へ届かず張り付かない（最大 %.1f）" % _max_range(fixed, 6, WEEKS - 1))

	var rested: Array[float] = _weekly_run(REST_WEEK, 1.0)
	var rest_tail: float = _mean_range(rested, 6, WEEKS - 1)
	_expect(fixed_tail - rest_tail >= 10.0, "3週に1回休む選手の平均は固定より10以上低い（差 %.1f）" % (fixed_tail - rest_tail))
	var after_rest: Array[float] = []
	for week: int in range(6, WEEKS):
		if week % 3 == REST_WEEK:
			after_rest.append(rested[week])
	_expect(_max_array(after_rest) < 50.0, "休んだ週の後の疲労は50未満（最大 %.1f）" % _max_array(after_rest))

	var strong_one: float = _after_one_match(1.15)
	var weak_one: float = _after_one_match(1.0)
	_expect(absf(strong_one / maxf(0.001, weak_one) - 1.15) < 0.0005, "強敵の倍率の増えは1.15倍（実際 %.4f）" % (strong_one / maxf(0.001, weak_one)))
	var strong: Array[float] = _weekly_run(-1, 1.15)
	_expect(_mean_range(strong, 2, 5) > _mean_range(fixed, 2, 5), "強敵の方が初期の疲労が高い（%.1f 対 %.1f）" % [_mean_range(strong, 2, 5), _mean_range(fixed, 2, 5)])

	var training: Array[float] = _training_run()
	_expect(_max_range(training, 0, WEEKS - 1) < 100.0 and training[WEEKS - 1] < 95.0, "特訓を毎週続けても上限に張り付かず、行き詰まらない（最終 %.1f）" % training[WEEKS - 1])

	var payload: Variant = JSON.parse_string(FileAccess.get_file_as_string(FatigueRules.DEFAULT_PATH))
	if payload is Dictionary:
		var data: Dictionary = payload as Dictionary
		(data["fatigue"] as Dictionary).erase("weekly_recovery_ratio")
		var old: Dictionary = FatigueRules.from_payload(data)
		_expect(old.get("ok", false) as bool and (old["rules"] as FatigueRules).number("weekly_recovery_ratio") == 0.0, "比例の回復の項目が無い古い係数は 0 として読まれる")
	else:
		_expect(false, "係数の JSON を読める")


# {
#   責務: [_weekly_run: 12週の週末の疲労の推移を作ります（試合は毎週行い、指定の週だけ先発を休ませる）]
#   処理: [1: 0の疲労の選手を一人作る; 2: 各週に、休む週以外は試合の増えを足す; 3: 週の回復を行い、週末の値を記録する]
#   引数: [rest_week: 休ませる週の番号（3で割った余り。-1なら休ませない）; multiplier: 試合の負荷の倍率]
#   戻り値: [Array[float]: 12週の週末の疲労]
# }
func _weekly_run(rest_week: int, multiplier: float) -> Array[float]:
	var service: FatigueService = FatigueService.new(_rules)
	var state: PlayerAvailabilityState = PlayerAvailabilityState.new()
	var values: Array[float] = []
	for week: int in WEEKS:
		var rested: bool = rest_week >= 0 and week % 3 == rest_week
		if not rested:
			service.apply_match_load(state, 0.0, STAMINA, FULL_MINUTES, multiplier)
		service.apply_week_recovery(state, rested)
		values.append(state.fatigue)
	return values


# {
#   責務: [_after_one_match: 一試合の直後（回復の前）の疲労を返します]
#   処理: [1: 0の選手に試合の増えを一回足す; 2: 足した後の値を返す]
#   引数: [multiplier: 試合の負荷の倍率]
#   戻り値: [float: 試合の直後の疲労]
# }
func _after_one_match(multiplier: float) -> float:
	var service: FatigueService = FatigueService.new(_rules)
	var state: PlayerAvailabilityState = PlayerAvailabilityState.new()
	service.apply_match_load(state, 0.0, STAMINA, FULL_MINUTES, multiplier)
	return state.fatigue


# {
#   責務: [_training_run: 毎週、特訓の疲労の量（レシピの平均の目安）だけを足し、回復を行う推移を作ります]
#   処理: [1: 0の選手を作る; 2: 各週に、試合（毎週）の増えと特訓の疲労を足す; 3: 回復を行い、週末の値を記録する]
#   引数: []
#   戻り値: [Array[float]: 12週の週末の疲労]
#   補足: [特訓は毎週、試合の後に行う想定です（試合と特訓が重なる最も厳しい場合）]
# }
func _training_run() -> Array[float]:
	var service: FatigueService = FatigueService.new(_rules)
	var state: PlayerAvailabilityState = PlayerAvailabilityState.new()
	var values: Array[float] = []
	for week: int in WEEKS:
		service.apply_match_load(state, 0.0, STAMINA, FULL_MINUTES, 1.0)
		service.apply_training_load(state, TRAINING_DELTA)
		service.apply_week_recovery(state, false)
		values.append(state.fatigue)
	return values


# {
#   責務: [_mean_range: 週の範囲（両端を含む）の平均を返します]
#   処理: [1: 範囲の値を足す; 2: 個数で割る]
#   引数: [values: 週末の疲労; first: 最初の週; last: 最後の週]
#   戻り値: [float: 平均]
# }
func _mean_range(values: Array[float], first: int, last: int) -> float:
	var total: float = 0.0
	for week: int in range(first, last + 1):
		total += values[week]
	return total / float(last - first + 1)


# {
#   責務: [_max_range: 週の範囲（両端を含む）の最大を返します]
#   処理: [1: 範囲の値の最大を取る]
#   引数: [values: 週末の疲労; first: 最初の週; last: 最後の週]
#   戻り値: [float: 最大]
# }
func _max_range(values: Array[float], first: int, last: int) -> float:
	var best: float = -INF
	for week: int in range(first, last + 1):
		best = maxf(best, values[week])
	return best


# {
#   責務: [_max_array: 数の並びの最大を返します]
#   処理: [1: 空なら 0; 2: 最大を取る]
#   引数: [values: 数の並び]
#   戻り値: [float: 最大（空なら 0）]
# }
func _max_array(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var best: float = -INF
	for value: float in values:
		best = maxf(best, value)
	return best


# {
#   責務: [_expect: 条件を一つ数え、失敗なら理由を表示します]
#   処理: [1: 試行の数を増やす; 2: 条件が偽なら失敗の数を増やし、理由を表示する]
#   引数: [condition: 満たすべき条件; detail: 理由の文章]
#   戻り値: [void: 集計を書き換えます]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("  失敗: " + detail)
	else:
		print("  OK: " + detail)
