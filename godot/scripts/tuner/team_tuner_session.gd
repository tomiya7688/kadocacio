# {
#   責務: [TeamTunerSession: 候補の生成・相手の重みの校正・採点・収束・最良案の保持を、候補単位の流れとして進めます]
#   フィールド: [NO_COMPLETED_CANDIDATE_LIMIT: 完走0の候補がこの件数続いたら失敗として終える件数; no_completed_streak: 完走0の候補が続いた件数; rng: 乱数源; categories: 分野の定義; locked_category_means: 開始時の分野平均; best_payload: 最良案; opponents: 相手の選択データ; opponent_weights・opponent_classes・opponent_signals: 相手のキーごとの重み・分類・信号; active_opponent_keys: 後半の評価に使う相手の集合; trials・accepted_trials・stagnant_trials・completed_matches: 探索の計数; finished・cancelled・finish_reason: 終了の状態; best_score・last_score・last_metrics: 採点の結果; deadline・clock: 時間上限と時計]
#   補足: [試合そのものは持ちません。begin_candidateが作る評価の仕事を外側（同期または裏スレッド）で実行し、accept_resultsへ結果を渡します。Python正本の並列経路（候補単位）と同じ流れです]
# }
class_name TeamTunerSession
extends RefCounted

var rng: PythonRandomStream
var categories: Array = []
var configured_targets: Dictionary = {}
var opponents: Array = []
var opponent_names: Dictionary = {}
var opponent_keys: Array = []
var opponent_weights: Dictionary = {}
var opponent_classes: Dictionary = {}
var opponent_signals: Dictionary = {}
var opponent_weights_ready: bool = false
var adaptive_opponent_limit: int = 5
var evaluation_mode: String = "accuracy"
var speed_evaluation_game_time: float = 600.0
var minimum_score_improvement: float = 0.10
var speed_max_trials: int = 16
var active_opponent_keys: Dictionary = {}
var include_hidden: bool = true
var convergence_only: bool = true
var time_limit: float = -1.0
const NO_COMPLETED_CANDIDATE_LIMIT: int = 3
# {
#   責務: [DEFAULT_WORKER_MATCH_TIME_LIMIT: 1試合の壁時計の既定の上限（秒）。固まった試合を止める安全弁です]
#   補足: [実測（開発機）は90分の1試合が約21秒（刻み12191）。刻み上限18000の最長の試合は約31秒で、遅い機器（4倍）でも約124秒。余裕を見て180秒にします。利用者の全体の制限時間（time_limit・deadline）は別に守ります。上限に達した試合は途中まで採点し、完走数には数えません]
# }
const DEFAULT_WORKER_MATCH_TIME_LIMIT: float = 180.0

var stagnant_limit: int = 6
var no_completed_streak: int = 0
var clock_acceleration: float = 1.0
var worker_match_time_limit: float = DEFAULT_WORKER_MATCH_TIME_LIMIT
var started_at: float = 0.0
var deadline: float = INF
var clock: Callable = Callable()
var best_payload: Dictionary = {}
var locked_category_means: Dictionary = {}
var mean_tolerance: float = 0.0
var best_score: float = -INF
var fixture_seeds: Array = []
var trials: int = 0
var completed_matches: int = 0
var stagnant_trials: int = 0
var accepted_trials: int = 0
var finished: bool = false
var cancelled: bool = false
var finish_reason: String = ""
var last_score: float = 0.0
var last_metrics: Dictionary = {}
var candidate_payload: Variant = null
var candidate_expected: int = 0
var candidate_done: int = 0
var match_seconds: float = 5400.0
var worker_count: int = 1
var step_limit: int = LeagueMatchSimulator.DEFAULT_STEP_LIMIT


# {
#   責務: [_init: 相手・分野・設定から探索の状態を作り、後半の候補の種を主スレッドで決めます]
#   処理: [1: 相手が1チーム以上か確かめる; 2: 最良案と開始時の平均を複製して保存する; 3: 相手ごとの重みを既定値（1.0）で置く; 4: 相手の試合の種を乱数から作る; 5: 時間上限と収束の条件を決める]
#   引数: [payload: 開始時のチームデータ; opponents_in: 相手の選択データの配列; targets: 基準値（参考。開始時平均を使います）; categories_in: 分野の定義; options: 設定の辞書（time_limit・include_hidden・stagnant_limit・evaluation_mode・speed_evaluation_minutes・minimum_score_improvement・speed_max_trials・adaptive_opponent_limit・worker_match_time_limit（省略時はDEFAULT_WORKER_MATCH_TIME_LIMIT）・clock_acceleration・match_seconds・step_limit）; rng_source: 乱数源; clock_source: 秒を返す時計（空なら実時計）]
#   戻り値: [void]
#   エラー: [相手が空の時はfinishedを真にして理由を入れます]
# }
func _init(payload: Dictionary, opponents_in: Array, targets: Dictionary, categories_in: Array, options: Dictionary, rng_source: PythonRandomStream, clock_source: Callable = Callable()) -> void:
	rng = rng_source
	categories = categories_in.duplicate()
	configured_targets = targets.duplicate()
	clock = clock_source
	match_seconds = TeamTunerField.number(options.get("match_seconds", 5400.0), 5400.0)
	step_limit = maxi(1, TeamEditorNumber.as_int(options.get("step_limit", LeagueMatchSimulator.DEFAULT_STEP_LIMIT)))
	worker_count = maxi(1, TeamEditorNumber.as_int(options.get("worker_count", 1)))
	include_hidden = TeamEditorNumber.truthy(options.get("include_hidden", true))
	stagnant_limit = maxi(3, TeamEditorNumber.as_int(options.get("stagnant_limit", 6)))
	clock_acceleration = clampf(TeamTunerField.number(options.get("clock_acceleration", 1.0)), 1.0, 30.0)
	adaptive_opponent_limit = maxi(2, TeamEditorNumber.as_int(options.get("adaptive_opponent_limit", 5)))
	evaluation_mode = "speed" if str(options.get("evaluation_mode", "accuracy")).to_lower() == "speed" else "accuracy"
	speed_evaluation_game_time = clampf(TeamTunerField.number(options.get("speed_evaluation_minutes", 10.0)) * 60.0, 60.0, match_seconds)
	minimum_score_improvement = maxf(0.01, TeamTunerField.number(options.get("minimum_score_improvement", 0.10)))
	speed_max_trials = maxi(4, TeamEditorNumber.as_int(options.get("speed_max_trials", 16)))
	var limit_value: Variant = options.get("time_limit", null)
	convergence_only = limit_value == null
	time_limit = -1.0 if convergence_only else maxf(0.1, TeamTunerField.number(limit_value))
	var match_limit: float = maxf(1.0, TeamTunerField.number(options.get("worker_match_time_limit", DEFAULT_WORKER_MATCH_TIME_LIMIT)))
	worker_match_time_limit = match_limit if convergence_only else minf(match_limit, time_limit)
	opponents = opponents_in.duplicate()
	if opponents.is_empty():
		finished = true
		finish_reason = "対戦相手を1チーム以上選択してください"
		return
	for index: int in opponents.size():
		var key: String = opponent_key(opponents[index] as Dictionary, index)
		opponent_keys.append(key)
		opponent_names[key] = str((opponents[index] as Dictionary).get("name", "対戦相手"))
		opponent_weights[key] = 1.0
		opponent_classes[key] = "偵察前"
		opponent_signals[key] = 0.0
	active_opponent_keys = {}
	for key: Variant in opponent_keys:
		active_opponent_keys[key] = true
	started_at = _now()
	deadline = INF if convergence_only else started_at + time_limit
	best_payload = payload.duplicate(true)
	locked_category_means = TeamTunerAdjust.category_mean_values(payload, categories)
	mean_tolerance = StatScale.mean_tolerance()
	fixture_seeds = []
	for _index: int in opponents.size() * 2:
		fixture_seeds.append(rng.randrange(2147483648))


# {
#   責務: [opponent_key: 相手の選択データから重み・結果を結ぶキーを作ります]
#   処理: [1: IDを優先して使う; 2: 無ければ名前; 3: どちらも無ければ位置]
#   引数: [choice: 相手の選択データ; index: 相手の位置]
#   戻り値: [String: 相手のキー]
# }
static func opponent_key(choice: Dictionary, index: int) -> String:
	var identifier: String = str(choice.get("id", ""))
	if not identifier.is_empty():
		return identifier
	var name_text: String = str(choice.get("name", ""))
	return name_text if not name_text.is_empty() else str(index)


# {
#   責務: [begin_candidate: 次の候補を作り、評価が必要な相手と会場の仕事の一覧を返します]
#   処理: [1: 終了済みなら空を返す; 2: 時間上限を過ぎていれば終了理由を入れて空を返す; 3: 候補を変異させる（0回目は変異させない）; 4: 重みが決まっていれば有効な相手だけ、無ければ全相手の仕事を作る]
#   引数: []
#   戻り値: [Array: 仕事の辞書の配列（candidate・opponent・opponent_key・is_home・fixture_seed・wall_time_limit・target_game_time・index）]
#   副作用: [乱数を消費します（候補の変異）。候補を保持します]
# }
func begin_candidate() -> Array:
	if finished:
		return []
	if _now() >= deadline:
		_finish("時間上限に到達" if completed_matches > 0 else "時間上限に到達（完走試合なし）")
		return []
	var candidate: Dictionary = make_candidate(trials)
	candidate_payload = candidate
	candidate_done = 0
	var indexes: Array = []
	for index: int in opponents.size():
		if not opponent_weights_ready or active_opponent_keys.has(opponent_keys[index]):
			indexes.append(index)
	candidate_expected = indexes.size() * 2
	var jobs: Array = []
	var target_time: float = speed_evaluation_game_time if evaluation_mode == "speed" else match_seconds
	for index: Variant in indexes:
		for venue_index: int in 2:
			var is_home: bool = venue_index == 0
			var fixture_index: int = TeamEditorNumber.as_int(index) * 2 + venue_index
			jobs.append({
				"candidate": candidate.duplicate(true),
				"opponent": opponents[TeamEditorNumber.as_int(index)],
				"opponent_key": opponent_keys[TeamEditorNumber.as_int(index)],
				"is_home": is_home,
				"fixture_seed": fixture_seeds[fixture_index],
				"wall_time_limit": worker_match_time_limit,
				"target_game_time": target_time,
				"clock_acceleration": clock_acceleration,
				"match_seconds": match_seconds,
				"step_limit": step_limit,
				"index": fixture_index,
			})
	return jobs


# {
#   責務: [make_candidate: 最良案から候補を作り、2回目以降は能力の配分を変異させて平均を固定します]
#   処理: [1: 最良案を複製する; 2: 0回目は変異させない; 3: 採用数と停滞数から変異の強さを決める; 4: 配分を変異させ、分野平均を許容差内へ戻す]
#   引数: [trial_index: 候補の番号（0始まり）]
#   戻り値: [Dictionary: 候補のチームデータ]
#   副作用: [乱数を消費します]
# }
func make_candidate(trial_index: int) -> Dictionary:
	var candidate: Dictionary = best_payload.duplicate(true)
	if trial_index > 0:
		var strength: float = maxf(0.025, 0.085 * pow(0.94, float(mini(accepted_trials, 20))))
		if stagnant_trials >= maxi(2, stagnant_limit / 2):
			strength = minf(0.14, strength * 1.45)
		TeamTunerDistribution.mutate_payload_distribution(candidate, categories, include_hidden, rng, strength)
		TeamTunerDistribution.enforce_category_mean_limits(candidate, locked_category_means, categories, include_hidden, mean_tolerance)
	return candidate


# {
#   責務: [accept_results: 候補の評価結果を採点し、最良案・停滞・終了の判定を進めます]
#   処理: [1: 完走試合の数を加え、完走0の候補の連続数を更新する; 2: 相手の重みを未決定なら校正する; 3: 相手の重みで平均した採点と指標を作る; 4: 全仕事が完走した時だけ最良案の比較と採用を行う; 5: 時間・速度上限・収束の順に終了を判定する]
#   引数: [results: 成功した仕事の結果の配列（各要素はscore・metrics・completed_matches・opponent_key）。失敗した仕事は含めません]
#   戻り値: [void: 状態を更新します。途中結果は採用しません]
# }
func accept_results(results: Array) -> void:
	if finished or candidate_payload == null:
		return
	var completed_in_candidate: int = 0
	for result_value: Variant in results:
		completed_in_candidate += TeamEditorNumber.as_int((result_value as Dictionary).get("completed_matches", 0))
	completed_matches += completed_in_candidate
	no_completed_streak = 0 if completed_in_candidate > 0 else no_completed_streak + 1
	if not results.is_empty() and results.size() == candidate_expected:
		if completed_in_candidate == candidate_expected and not opponent_weights_ready:
			_calibrate_opponent_weights(results)
		var weights: Array = []
		var weight_total: float = 0.0
		for result_value: Variant in results:
			var weight: float = _result_weight(result_value as Dictionary)
			weights.append(weight)
			weight_total += weight
		weight_total = maxf(0.001, weight_total)
		var score: float = 0.0
		for index: int in results.size():
			score += TeamTunerField.number((results[index] as Dictionary).get("score", -999.0)) * TeamTunerField.number(weights[index])
		score /= weight_total
		last_score = score
		last_metrics = _weighted_metrics(results, weights, weight_total)
		if completed_in_candidate == candidate_expected:
			var previous: float = best_score
			var improved: bool = score > previous + (minimum_score_improvement if previous != -INF else 0.0)
			if improved:
				best_score = score
				best_payload = (candidate_payload as Dictionary).duplicate(true)
				accepted_trials += 1
				stagnant_trials = 0
			else:
				stagnant_trials += 1
		else:
			stagnant_trials = 0
	else:
		stagnant_trials += 1
	trials += 1
	candidate_payload = null
	candidate_expected = 0
	candidate_done = 0
	_check_finish()


# {
#   責務: [_check_finish: 時間上限・速度上限・収束の順に終了条件を確かめます]
#   処理: [1: 時間上限を過ぎたら終了（完走試合の有無で理由を分ける）; 2: 収束まで（時間上限なし）で完走0の候補が上限件数続いたら失敗の理由で終了（収束を待つと永遠に終わらないため。時間上限の時は締切りで終わる）; 3: 速度重視で候補数の上限に達したら終了; 4: 停滞が上限に達し完走数が十分なら収束で終了]
#   引数: []
#   戻り値: [void]
# }
func _check_finish() -> void:
	if _now() >= deadline:
		_finish("時間上限に到達" if completed_matches > 0 else "時間上限に到達（完走試合なし）")
		return
	if convergence_only and no_completed_streak >= NO_COMPLETED_CANDIDATE_LIMIT:
		_finish("完走した試合がないまま候補が%d件続いたため、失敗として終了しました（試合が完走しません）" % no_completed_streak)
		return
	if evaluation_mode == "speed" and trials >= speed_max_trials and completed_matches > 0:
		_finish("速度重視の探索候補上限に到達")
		return
	var required_completed: int = maxi(1, active_opponent_keys.size()) * 2
	if stagnant_trials >= stagnant_limit and completed_matches >= required_completed:
		_finish("結果がほぼ収束")


# {
#   責務: [_calibrate_opponent_weights: 初回の未改変チームの結果から、相手の重みと分類と後半の対象を決めます]
#   処理: [1: 相手ごとに結果を集め、全相手が揃うか確かめる; 2: 相手ごとの平均指標から優先度を求める; 3: 重みを正規化して0.35..2.40へ制限する; 4: 重みの高い順（同点は元の順）に並べ、方式に応じて後半の対象を決める]
#   引数: [results: 初回候補の結果の配列]
#   戻り値: [void: 重み・分類・信号・対象の集合を更新します]
# }
func _calibrate_opponent_weights(results: Array) -> void:
	var grouped: Dictionary = {}
	var group_order: Array = []
	for result_value: Variant in results:
		var result: Dictionary = result_value as Dictionary
		var key: String = str(result.get("opponent_key", ""))
		if key.is_empty():
			continue
		if not grouped.has(key):
			grouped[key] = []
			group_order.append(key)
		(grouped[key] as Array).append(result.get("metrics", {}))
	if grouped.size() != opponents.size():
		return
	var raw_weights: Dictionary = {}
	var raw_total: float = 0.0
	for key: Variant in group_order:
		var rows: Array = grouped[key] as Array
		var averaged: Dictionary = _average_rows(rows)
		var priority: Array = TeamTunerScoring.opponent_priority(averaged)
		raw_weights[key] = TeamTunerField.number(priority[0])
		opponent_classes[key] = str(priority[1])
		opponent_signals[key] = TeamTunerField.number(priority[2])
		raw_total += TeamTunerField.number(priority[0])
	var normalizer: float = float(raw_weights.size()) / maxf(0.001, raw_total)
	opponent_weights = {}
	for key: Variant in group_order:
		opponent_weights[key] = clampf(TeamTunerField.number(raw_weights[key]) * normalizer, 0.35, 2.40)
	var ranked: Array = _ranked_keys(group_order)
	active_opponent_keys = {}
	if evaluation_mode == "accuracy":
		for key: Variant in ranked:
			active_opponent_keys[key] = true
	else:
		var limit: int = maxi(2, adaptive_opponent_limit)
		for index: int in mini(limit, ranked.size()):
			active_opponent_keys[ranked[index]] = true
	opponent_weights_ready = true


# {
#   責務: [_ranked_keys: 相手のキーを重みの高い順に並べます（同点は元の順、重みが同じ時は信号の絶対値が小さい方）]
#   処理: [1: 元の順を保つ挿入で並べる; 2: 比較は重み・信号の絶対値の順]
#   引数: [keys: 元の順のキー配列]
#   戻り値: [Array: 並べ替えた新しい配列]
# }
func _ranked_keys(keys: Array) -> Array:
	var ranked: Array = []
	for key: Variant in keys:
		var position: int = ranked.size()
		while position > 0 and _ranks_before(key, ranked[position - 1]):
			position -= 1
		ranked.insert(position, key)
	return ranked


# {
#   責務: [_ranks_before: 二つの相手のうち、先に並べるべき方を判定します]
#   処理: [1: 重みが大きい方を先にする; 2: 同じなら信号の絶対値が大きい方を先にする; 3: どちらも同じなら先に挿入済みの方を残す]
#   引数: [left: 新しい相手のキー; right: 既に並んでいる相手のキー]
#   戻り値: [bool: leftを前に置くならtrue]
# }
func _ranks_before(left: Variant, right: Variant) -> bool:
	var left_weight: float = TeamTunerField.number(opponent_weights.get(left, 1.0))
	var right_weight: float = TeamTunerField.number(opponent_weights.get(right, 1.0))
	if left_weight != right_weight:
		return left_weight > right_weight
	return absf(TeamTunerField.number(opponent_signals.get(left, 0.0))) > absf(TeamTunerField.number(opponent_signals.get(right, 0.0)))


# {
#   責務: [_average_rows: 同じ相手の指標の行を項目ごとに平均します]
#   処理: [1: 行に現れる指標名を集める; 2: 各指標を行数で割る]
#   引数: [rows: 指標の辞書の配列]
#   戻り値: [Dictionary: 指標名から平均値]
# }
func _average_rows(rows: Array) -> Dictionary:
	var names: Dictionary = {}
	for row_value: Variant in rows:
		for name: Variant in (row_value as Dictionary).keys():
			names[name] = true
	var averaged: Dictionary = {}
	for name: Variant in names.keys():
		var total: float = 0.0
		for row_value: Variant in rows:
			total += TeamTunerField.number((row_value as Dictionary).get(name, 0.0))
		averaged[name] = total / float(rows.size())
	return averaged


# {
#   責務: [_weighted_metrics: 結果の指標を相手の重みで平均します]
#   処理: [1: 指標名を集める; 2: 重みを掛けた和を重みの合計で割る]
#   引数: [results: 結果の配列; weights: 結果ごとの重み; weight_total: 重みの合計]
#   戻り値: [Dictionary: 指標名から重み付き平均]
# }
func _weighted_metrics(results: Array, weights: Array, weight_total: float) -> Dictionary:
	var names: Dictionary = {}
	for result_value: Variant in results:
		for name: Variant in ((result_value as Dictionary).get("metrics", {}) as Dictionary).keys():
			names[name] = true
	var metrics: Dictionary = {}
	for name: Variant in names.keys():
		var total: float = 0.0
		for index: int in results.size():
			total += TeamTunerField.number(((results[index] as Dictionary).get("metrics", {}) as Dictionary).get(name, 0.0)) * TeamTunerField.number(weights[index])
		metrics[name] = total / weight_total
	return metrics


# {
#   責務: [_result_weight: 結果の相手に対応する重みを返します]
#   処理: [1: 相手のキーで重みを引く; 2: 無ければ1.0]
#   引数: [result: 結果の辞書]
#   戻り値: [float: 重み]
# }
func _result_weight(result: Dictionary) -> float:
	return TeamTunerField.number(opponent_weights.get(str(result.get("opponent_key", "")), 1.0))


# {
#   責務: [run_synchronously: 仕事を呼び出し元のスレッドで順に評価して、探索を終了まで進めます]
#   処理: [1: 候補の仕事を作る; 2: 評価関数を仕事ごとに呼び、成功した結果だけを集める; 3: 候補の結果を渡す。終了まで繰り返す]
#   引数: [evaluate: 仕事の辞書を受けて結果の辞書（error キーがあれば失敗）を返すCallable]
#   戻り値: [void: 終了時は finished が真になります]
# }
func run_synchronously(evaluate: Callable) -> void:
	while not finished:
		var jobs: Array = begin_candidate()
		if finished or jobs.is_empty():
			break
		var results: Array = []
		for job_value: Variant in jobs:
			var result: Variant = evaluate.call(job_value)
			if result is Dictionary and not (result as Dictionary).has("error"):
				results.append(result)
			candidate_done += 1
		accept_results(results)


# {
#   責務: [cancel: 探索を中止します（待ちません。裏の仕事は呼び出し側が止めます）]
#   処理: [1: 終了済みなら何もしない; 2: 中止と終了の理由を入れる]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	if finished:
		return
	cancelled = true
	_finish("ユーザーが中止")


# {
#   責務: [time_is_up: 時間上限モードで締切りを過ぎたかを返します（裏の仕事の待ちを止める判定に使います）]
#   処理: [1: 収束まで（締切りなし）なら偽; 2: 時計と締切りを比べる]
#   引数: []
#   戻り値: [bool: 締切りを過ぎていればtrue]
# }
func time_is_up() -> bool:
	return _now() >= deadline


# {
#   責務: [stop_for_deadline: 時間上限に達したので探索を終えます（途中の候補は採用しません）]
#   処理: [1: 終わっていれば何もしない; 2: 完走試合の有無で理由を分けて終える]
#   引数: []
#   戻り値: [void]
#   副作用: [探索の終了フラグを立て、途中の候補を捨てます]
# }
func stop_for_deadline() -> void:
	if finished:
		return
	_finish("時間上限に到達" if completed_matches > 0 else "時間上限に到達（完走試合なし）")


# {
#   責務: [_finish: 終了の状態と理由を入れます]
#   処理: [1: 終了フラグを立てる; 2: 理由を入れる]
#   引数: [reason: 終了理由]
#   戻り値: [void]
# }
func _finish(reason: String) -> void:
	finished = true
	finish_reason = reason
	candidate_payload = null


# {
#   責務: [progress: 探索の進み具合を0..1で返します]
#   処理: [1: 候補の評価中は完了した仕事の割合; 2: 収束モードは停滞の割合; 3: 時間上限モードは経過の割合]
#   引数: []
#   戻り値: [float: 0..1]
# }
func progress() -> float:
	if candidate_payload != null and candidate_expected > 0:
		return clampf(float(candidate_done) / float(candidate_expected), 0.0, 1.0)
	if convergence_only:
		return clampf(float(stagnant_trials) / float(maxi(1, stagnant_limit)), 0.0, 1.0)
	return clampf((_now() - started_at) / time_limit, 0.0, 1.0)


# {
#   責務: [status_text: 画面に出す探索の経過の一行を、Python正本の並列経路と同じ文で作ります]
#   処理: [1: 分野平均の固定を先頭に置く; 2: 結果がまだ無い時は、並列の評価中の文を返す; 3: 評価モードと並列数を添え、重点の相手・処理中の候補の進み・候補数・完走数・採用数・直近の結果を並べる]
#   引数: []
#   戻り値: [String: 表示用の文字]
# }
func status_text() -> String:
	var tolerance_label: String = "分野平均±%s固定　" % _python_g(mean_tolerance)
	var end_label: String = "収束まで　" if convergence_only else ""
	var fixtures: int = opponents.size() * 2
	var pending: int = 0 if finished else fixtures - _done_jobs()
	if last_metrics.is_empty():
		return "%s%s%dコアで候補1件を評価中（%d/%d試合終了）" % [tolerance_label, end_label, worker_count, fixtures - pending, fixtures]
	var mode_label: String = "精度重視" if evaluation_mode == "accuracy" else "速度重視(%s分×%d相手)" % [_python_g(speed_evaluation_game_time / 60.0), active_opponent_keys.size()]
	var prefix: String = "%s・%dコア並列　" % [mode_label, worker_count]
	var priority: String = ""
	if opponent_weights_ready and not opponent_weights.is_empty():
		var top_key: String = _top_weight_key()
		priority = "重点:%s×%.2f(%s)　" % [str(opponent_names.get(top_key, top_key)), TeamTunerField.number(opponent_weights[top_key]), str(opponent_classes.get(top_key, ""))]
	var expected: int = _next_expected()
	var progress: String = "現在の候補 %d/%d評価完了　" % [mini(_done_jobs(), expected), expected] if not finished else ""
	var completion_label: String = "評価区間完了" if evaluation_mode == "speed" else "完走試合"
	return tolerance_label + end_label + prefix + progress + priority + "候補%d件 / %s%d回 / 採用%d回　直近 %d-%d　支配率%d%%　残スタミナ%d%%" % [
		trials, completion_label, completed_matches, accepted_trials,
		TeamEditorNumber.py_round(TeamTunerField.number(last_metrics.get("得点", 0.0))),
		TeamEditorNumber.py_round(TeamTunerField.number(last_metrics.get("失点", 0.0))),
		TeamEditorNumber.py_round(TeamTunerField.number(last_metrics.get("支配率", 0.0))),
		TeamEditorNumber.py_round(TeamTunerField.number(last_metrics.get("残スタミナ", 0.0))),
	]


# {
#   責務: [_next_expected: 次に始まる候補の仕事の数を返します（begin_candidateと同じく、重みが決まるまでは全相手、決まった後は有効な相手だけ）]
#   処理: [1: 重みが未決定なら全相手; 2: 決定後は有効な相手の数; 3: 会場の2倍を返す]
#   引数: []
#   戻り値: [int: 仕事の数]
# }
func _next_expected() -> int:
	var count: int = opponents.size() if not opponent_weights_ready else active_opponent_keys.size()
	return count * 2


# {
#   責務: [_done_jobs: 処理中の候補のうち完了した仕事の数を返します（処理中の候補が無ければ0）]
#   処理: [1: 候補が処理中なら完了数、無ければ0]
#   引数: []
#   戻り値: [int: 完了した仕事の数]
# }
func _done_jobs() -> int:
	return candidate_done if candidate_payload != null else 0


# {
#   責務: [_top_weight_key: 重みが最大の相手のキーを返します]
#   処理: [1: 重みの辞書を走査し、最初に現れた最大を選ぶ]
#   引数: []
#   戻り値: [String: 相手のキー]
# }
func _top_weight_key() -> String:
	var top_key: String = ""
	var top_weight: float = -INF
	for key: Variant in opponent_weights.keys():
		if TeamTunerField.number(opponent_weights[key]) > top_weight:
			top_weight = TeamTunerField.number(opponent_weights[key])
			top_key = str(key)
	return top_key


# {
#   責務: [_python_g: 数値をPythonの「:g」と同じ有効数字6桁・末尾の0を省いた表記の文字にします]
#   処理: [1: 0なら"0"; 2: 桁数から小数の桁を決めて固定小数で書く; 3: 末尾の0と小数点を省く]
#   引数: [value: 数値]
#   戻り値: [String: 表記]
# }
static func _python_g(value: float) -> String:
	if value == 0.0:
		return "0"
	var exponent: int = int(floorf(log(absf(value)) / log(10.0)))
	var decimals: int = clampi(5 - exponent, 0, 20)
	var text: String = ("%." + str(decimals) + "f") % value
	if text.contains("."):
		text = text.rstrip("0").rstrip(".")
	return text


# {
#   責務: [_now: 現在の経過時刻（秒）を返します]
#   処理: [1: 時計のCallableが有効ならそれを使う; 2: 無ければ実時計の秒を返す]
#   引数: []
#   戻り値: [float: 秒]
# }
func _now() -> float:
	if clock.is_valid():
		return TeamTunerField.number(clock.call())
	return Time.get_ticks_usec() / 1000000.0
