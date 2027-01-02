# {
#   責務: [PlayerGrowthService: 選手のキャリア（伸びしろ・年齢・ピーク・衰え）を作り、特訓の倍率と週の自主練・衰えの計算を行います。能力は選手の辞書（stats・player_type・skills）を対象にします]
#   フィールド: [_catalog: 成長の係数（曲線・範囲・週の係数・衰え）のカタログ]
#   補足: [元のチームデータ（TeamDefinition の形）は書き換えません。キャリアは CampaignState.player_campaign_states の選手ごとの辞書の career の項目に保存します]
# }
class_name PlayerGrowthService
extends RefCounted

const SUBSYSTEM_CREATE: String = "player_growth/create/"
const SUBSYSTEM_GAIN: String = "player_growth/gain/"
const SUBSYSTEM_DECLINE: String = "player_growth/decline/"
const STATS_KEY: String = "stats"

var _catalog: GrowthCurveCatalog = null


# {
#   責務: [_init: 成長の係数のカタログを受け取ります]
#   処理: [1: カタログを保持する]
#   引数: [catalog: 読込と検証の済みの成長の係数]
#   戻り値: [void: サービスを作ります]
# }
func _init(catalog: GrowthCurveCatalog) -> void:
	_catalog = catalog


# {
#   責務: [create_career: キャンペーンの種と選手IDから、潜在能力と成長曲線を決めて新しいキャリアを作ります]
#   処理: [1: 種と選手IDから作った乱数の流れを作る; 2: 潜在能力を0〜1の乱数で決めて1e-6の刻みに揃える; 3: 曲線の名前を昇順の一覧から乱数で選ぶ; 4: 年齢（年）を週に直す（範囲外なら既定）; 5: 衰えの初期値を入れる]
#   引数: [campaign_seed: キャンペーンの乱数の基になる値; player_id: 選手ID; age_value: 年齢（年）。数でない・範囲外は既定の年齢を使う]
#   戻り値: [PlayerCareerState: 同じ種と選手IDなら同じ値になるキャリア]
#   副作用: [無し（作るだけで、状態や元のデータには触れません）]
# }
func create_career(campaign_seed: int, player_id: String, age_value: Variant) -> PlayerCareerState:
	var generator: RandomNumberGenerator = CampaignRandomStream.create(campaign_seed, 0, 0, StringName(SUBSYSTEM_CREATE + player_id))
	var career: PlayerCareerState = PlayerCareerState.new()
	career.player_id = player_id
	career.potential = _quantize(generator.randf())
	var ids: Array[String] = _catalog.curve_ids()
	career.curve_id = StringName(ids[generator.randi_range(0, ids.size() - 1)])
	career.age_weeks = _years_to_weeks(_age_years_or_default(age_value))
	career.decline_enabled = _catalog.decline_enabled_default()
	return career


# {
#   責務: [age_years_from_record: チームデータの年齢（age または 年齢）を年で読みます]
#   処理: [1: age を読み、無ければ 年齢 を読む; 2: 有限の数で範囲内なら年齢として返す; 3: それ以外は既定の年齢を返す]
#   引数: [raw: チームデータの選手の項目（正準名に直したもの）]
#   戻り値: [float: 年齢（年）。不正な時は既定の年齢]
# }
func age_years_from_record(raw: Dictionary) -> float:
	var value: Variant = raw.get("age", raw.get("年齢"))
	return _age_years_or_default(value)


# {
#   責務: [register_team: チームの選手のうち、キャリアの無い選手へチームの年齢から作ったキャリアを入れます（既にある選手は変えません）]
#   処理: [1: 先発と控えの選手を読み、選手IDと年齢を集める（失敗は書く前に返す）; 2: 選手の辞書が無い選手は拒否する; 3: キャリアの無い選手へ create_career の結果を入れる]
#   引数: [state: キャンペーンの状態; team_choice: チームの選択データ（starters・bench を持つ）]
#   戻り値: [Error: 成功はOK。形式が不正は ERR_INVALID_DATA、選手の状態が無いは ERR_DOES_NOT_EXIST]
#   副作用: [成功時だけ、キャリアの無い選手の辞書へ career の項目を加えます]
#   補足: [TrainingService.register_team の後に呼びます（選手の辞書が必要なため）]
# }
func register_team(state: CampaignState, team_choice: Dictionary) -> Error:
	if state == null:
		return ERR_INVALID_PARAMETER
	var loyalty: float = team_choice.get("tactical_discipline", 0.5) as float
	var pending: Array[Dictionary] = []
	for list_key: String in ["starters", "bench"]:
		var records: Variant = team_choice.get(list_key, [])
		if not records is Array:
			return ERR_INVALID_DATA
		for record: Variant in records as Array:
			if not record is Dictionary:
				return ERR_INVALID_DATA
			var definition: PlayerDefinition = TeamPayloadDecoder.decode_record(record as Dictionary, loyalty)
			var player_id: String = str(definition.raw.get("ID", ""))
			if player_id.is_empty():
				return ERR_INVALID_DATA
			if not state.player_campaign_states.has(player_id) or not state.player_campaign_states[player_id] is Dictionary:
				return ERR_DOES_NOT_EXIST
			if (state.player_campaign_states[player_id] as Dictionary).has(PlayerCareerState.DICTIONARY_KEY):
				continue
			pending.append({"id": player_id, "age": age_years_from_record(definition.raw)})
	for item: Dictionary in pending:
		var player_id: String = item["id"] as String
		var career: PlayerCareerState = create_career(state.seed, player_id, item["age"])
		(state.player_campaign_states[player_id] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] = career.to_dictionary()
	return OK


# {
#   責務: [ensure_careers: キャリアの無い古い保存の選手へ、種と選手IDから同じ値のキャリア（既定の年齢）を補います]
#   処理: [1: 選手の鍵を昇順に並べる; 2: 全員を検査し、書く内容を集める（既存のキャリアが読めない、選手の辞書が無い時は何も書かずに拒否。データに無い曲線は既定の曲線へ読み替える）; 3: 集めた内容を最後にまとめて書く]
#   引数: [state: キャンペーンの状態]
#   戻り値: [Error: 成功はOK。選手の辞書が無い・キャリアが不正は ERR_INVALID_DATA（1人分も書き換えません）]
#   副作用: [成功時だけ、キャリアの無い選手へ career の項目を加え、曲線の名前を読み替えます]
#   補足: [何度呼んでも結果は同じです（既にあるキャリアは、曲線の読み替えを除いて変えません）]
# }
func ensure_careers(state: CampaignState) -> Error:
	var keys: Array[String] = []
	for key: Variant in state.player_campaign_states.keys():
		keys.append(str(key))
	keys.sort()
	# 書く内容を先に集めます（検査の途中で失敗しても、どの選手も書き換えないため）。
	var writes: Dictionary = {}
	for player_id: String in keys:
		var entry: Variant = state.player_campaign_states[player_id]
		if not entry is Dictionary:
			return ERR_INVALID_DATA
		var data: Dictionary = entry as Dictionary
		if not data.has(PlayerCareerState.DICTIONARY_KEY):
			var created: PlayerCareerState = create_career(state.seed, player_id, _catalog.default_age_years())
			writes[player_id] = created.to_dictionary()
			continue
		var parsed: Dictionary = PlayerCareerState.from_dictionary(player_id, data[PlayerCareerState.DICTIONARY_KEY])
		if not (parsed["ok"] as bool):
			return ERR_INVALID_DATA
		# データに無い曲線の名前は既定の曲線へ読み替え、保存の辞書へ書き戻します（毎週の成長が止まらないようにするため）。
		var parsed_career: PlayerCareerState = parsed["career"] as PlayerCareerState
		if _catalog.curve(String(parsed_career.curve_id)) == null:
			var replaced: Dictionary = (data[PlayerCareerState.DICTIONARY_KEY] as Dictionary).duplicate(true)
			replaced["curve_id"] = _catalog.default_curve_id()
			writes[player_id] = replaced
	# 全員の検査が済んだ後に、集めた内容をまとめて書きます。
	for player_id: String in writes:
		(state.player_campaign_states[player_id] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] = writes[player_id]
	return OK


# {
#   責務: [training_multiplier: 特訓の上がり幅に掛ける倍率を返します（潜在能力の係数 × 曲線の倍率。曲線の終わりが0でも下限で効きます）]
#   処理: [1: キャリアの曲線を選ぶ（データに無ければ既定の曲線）; 2: 潜在能力の係数を範囲から作る; 3: 曲線の倍率と特訓の下限の大きい方を掛ける]
#   引数: [career: 選手のキャリア]
#   戻り値: [float: 特訓の倍率]
#   補足: [自主練と衰えには下限を使いません（週の成長は曲線の倍率のまま）]
# }
func training_multiplier(career: PlayerCareerState) -> float:
	var curve: GrowthCurve = curve_for(career)
	if curve == null:
		return 1.0
	return _potential_factor(career) * maxf(curve.multiplier_at(_age_years(career)), _catalog.training_floor())


# {
#   責務: [_growth_multiplier: 週の自主練の倍率（潜在能力の係数 × 曲線の倍率）を返します。特訓の下限は使いません]
#   処理: [1: キャリアの曲線を選ぶ; 2: 潜在能力の係数に曲線の倍率を掛ける]
#   引数: [career: 選手のキャリア]
#   戻り値: [float: 週の自主練の倍率（曲線が無い時は 0）]
# }
func _growth_multiplier(career: PlayerCareerState) -> float:
	var curve: GrowthCurve = curve_for(career)
	if curve == null:
		return 0.0
	return _potential_factor(career) * curve.multiplier_at(_age_years(career))


# {
#   責務: [curve_for: キャリアの成長曲線を返します。データに無い名前は既定の曲線に読み替えます]
#   処理: [1: 名前で曲線を探す; 2: 無ければ既定の曲線を返す]
#   引数: [career: 選手のキャリア]
#   戻り値: [GrowthCurve: 使う曲線（既定の曲線も無い時は null）]
# }
func curve_for(career: PlayerCareerState) -> GrowthCurve:
	var found: GrowthCurve = _catalog.curve(String(career.curve_id))
	if found != null:
		return found
	return _catalog.curve(_catalog.default_curve_id())


# {
#   責務: [_potential_factor: 潜在能力（0〜1）を特訓の倍率の範囲へ写します]
#   処理: [1: 潜在能力を0〜1に収める; 2: 範囲の下限と上限の間を線形に補間する]
#   引数: [career: 選手のキャリア]
#   戻り値: [float: 潜在能力の係数]
# }
func _potential_factor(career: PlayerCareerState) -> float:
	return lerpf(_catalog.training_low(), _catalog.training_high(), clampf(career.potential, 0.0, 1.0))


# {
#   責務: [apply_training_delta: 特訓の基本の上がり幅に倍率を掛けた上がり幅を返します]
#   処理: [1: 能力キーごとに基本の上がり幅へ training_multiplier を掛ける; 2: 四捨五入して整数にする]
#   引数: [base_delta: 能力キーから基本の上がり幅（数）の辞書; career: 選手のキャリア]
#   戻り値: [Dictionary: 能力キーから整数の上がり幅の新しい辞書（元の辞書は変えない）]
# }
func apply_training_delta(base_delta: Dictionary, career: PlayerCareerState) -> Dictionary:
	var multiplier: float = training_multiplier(career)
	var result: Dictionary = {}
	for key: Variant in base_delta:
		result[str(key)] = roundi(JsonValue.number(base_delta[key], 0.0) * multiplier)
	return result


# {
#   責務: [advance_age: 選手の年齢を1週進め、ピークの年齢に達していればピークの印を立てます]
#   処理: [1: 年齢（週）を1増やす; 2: 曲線があればピークの年齢以上かを確かめ、以上なら印を立てる]
#   引数: [career: 選手のキャリア（書き換えます）]
#   戻り値: [void: キャリアを更新します]
#   副作用: [career の年齢とピークの印を変えます]
# }
func advance_age(career: PlayerCareerState) -> void:
	career.age_weeks += 1
	var curve: GrowthCurve = _catalog.curve(String(career.curve_id))
	if curve != null and curve.is_peaked(_age_years(career)):
		career.peak_reached = true


# {
#   責務: [apply_weekly_growth: 選手の週の自主練と衰えを一回だけ計算して、能力の辞書とキャリアへ反映します]
#   処理: [1: 能力の形式を確かめる; 2: 年齢と活動の週を進める; 3: 自主練と衰えの点を端数に加え、1週の上限まで能力を動かす; 4: 動かせなかった点は端数として貯め、上限で丸める; 5: 能力とキャリアを書き戻す]
#   引数: [player: 選手の状態（stats を書き換える）; career: キャリア（成功時に書き換える）; context: 週の情報]
#   戻り値: [GrowthResult: 動かした点・能力の増減・貯めた端数・衰えの有無]
#   補足: [曲線が無い時は既定の曲線に読み替え、その値をキャリアへ書き戻します]
# }
func apply_weekly_growth(player: Dictionary, career: PlayerCareerState, context: GrowthContext) -> GrowthResult:
	var stats: Variant = _copy_stats(player.get(STATS_KEY))
	if stats == null:
		return GrowthResult.failed(ERR_INVALID_DATA, "能力の形式が不正なため週の成長を計算できません: " + career.player_id)
	var curve: GrowthCurve = curve_for(career)
	if curve == null:
		return GrowthResult.failed(ERR_INVALID_DATA, "成長曲線が見つからず既定の曲線も無いため週の成長を計算できません: " + String(career.curve_id))
	var work: PlayerCareerState = career.copy()
	work.curve_id = curve.id
	advance_age(work)
	if context.trained_this_week:
		work.weeks_since_last_match = 0
	else:
		work.weeks_since_last_match += 1
	var activity: float = maxf(_catalog.inactive_min(), 1.0 - _catalog.inactive_decay() * float(work.weeks_since_last_match))
	var growth_rate: float = _catalog.base_points() * _growth_multiplier(work) * activity
	var decline_rate: float = _catalog.decline_total_rate() if work.peak_reached and work.decline_enabled else 0.0
	var accumulated: float = _quantize(work.development_points + growth_rate - decline_rate)
	var limit: int = _catalog.max_points()
	var moved: int = clampi(floori(accumulated), -limit, limit)
	var outcome: Dictionary = _move_points(stats as Dictionary, moved, work.player_id, context)
	var applied: int = outcome["applied"] as int
	# 動かせなかった点は端数として貯めます。貯める量は上限で丸めます。
	var stored: float = _catalog.max_stored_points()
	work.development_points = _quantize(clampf(accumulated - float(applied), -stored, stored))
	var deltas: Dictionary = outcome["deltas"] as Dictionary
	var player_stats: Dictionary = stats as Dictionary
	player[STATS_KEY] = player_stats
	player[PlayerCareerState.DICTIONARY_KEY] = work.to_dictionary()
	career.assign_from(work)
	return GrowthResult.succeeded(applied, deltas, work.development_points, work.peak_reached)


# {
#   責務: [_move_points: 点数の分だけ能力を一つずつ動かします（正は増える、負は減る）。動かせる能力が無い所で止めます]
#   処理: [1: 点が0なら何もしない; 2: 一歩ごとに、その向きへ動かせる能力（上限・下限に届いていないもの）から一つ選ぶ; 3: 選べなければ止める; 4: 選んだ能力を動かし、動いた歩数を数える]
#   引数: [stats: 能力の辞書（書き換える）; moved: 動かす点数（正は増える、負は減る）; player_id: 選手ID; context: 週の情報（乱数の流れに使う）]
#   戻り値: [Dictionary: deltas（能力ごとの増減）・applied（実際に動いた歩数。符号は moved と同じ）]
#   補足: [動かせなかった分は呼び出し側が端数として貯めます]
# }
func _move_points(stats: Dictionary, moved: int, player_id: String, context: GrowthContext) -> Dictionary:
	var deltas: Dictionary = {}
	if moved == 0:
		return {"deltas": deltas, "applied": 0}
	var bounds: Array[float] = StatScale.current_bounds()
	var low: int = roundi(bounds[0])
	var high: int = roundi(bounds[1])
	var unit: int = _catalog.points_unit()
	var growth_pool: Array[String] = _catalog.growth_stats()
	var decline_pool: Array[Dictionary] = _catalog.decline_pool()
	var gain_rng: RandomNumberGenerator = CampaignRandomStream.create(context.campaign_seed, context.season, context.week_index, StringName(SUBSYSTEM_GAIN + player_id))
	var decline_rng: RandomNumberGenerator = CampaignRandomStream.create(context.campaign_seed, context.season, context.week_index, StringName(SUBSYSTEM_DECLINE + player_id))
	var direction: int = 1 if moved > 0 else -1
	var applied: int = 0
	for _step: int in range(absi(moved)):
		var key: String = _pick_movable(stats, direction, low, high, growth_pool, decline_pool, gain_rng if direction > 0 else decline_rng)
		if key.is_empty():
			break
		var before: int = roundi(JsonValue.number(stats[key], 0.0))
		var after: int = clampi(before + direction * unit, low, high)
		stats[key] = after
		deltas[key] = (deltas.get(key, 0) as int) + (after - before)
		applied += direction
	return {"deltas": deltas, "applied": applied}


# {
#   責務: [_pick_movable: 今の向きへ動かせる能力を一つ選びます（上限・下限に届いている能力は除きます）]
#   処理: [1: 増やす向きなら上限に届いていない自主練の能力を昇順に集めて一様に選ぶ; 2: 減らす向きなら下限より上の衰えの能力を率に比例して選ぶ; 3: 無ければ空を返す]
#   引数: [stats: 能力の辞書; direction: 1 は増やす、-1 は減らす; low・high: 能力の下限と上限; growth_pool: 自主練の能力の昇順の一覧; decline_pool: 衰えの能力と率の一覧; rng: この向きの乱数]
#   戻り値: [String: 選んだ能力のキー（選べなければ空）]
# }
func _pick_movable(stats: Dictionary, direction: int, low: int, high: int, growth_pool: Array[String], decline_pool: Array[Dictionary], rng: RandomNumberGenerator) -> String:
	if direction > 0:
		var growable: Array[String] = []
		for key: String in growth_pool:
			if roundi(JsonValue.number(stats[key], 0.0)) < high:
				growable.append(key)
		if growable.is_empty():
			return ""
		return growable[rng.randi_range(0, growable.size() - 1)]
	var shrinkable: Array[Dictionary] = []
	for item: Dictionary in decline_pool:
		var key: String = item["stat"] as String
		if roundi(JsonValue.number(stats[key], 0.0)) > low:
			shrinkable.append(item)
	if shrinkable.is_empty():
		return ""
	return _pick_by_rate(shrinkable, rng)


# {
#   責務: [_pick_by_rate: 衰えの対象から、率に比例して能力キーを一つ選びます]
#   処理: [1: 率の和を求める; 2: 乱数に和を掛けた値を区間に当てる; 3: 当たった能力キーを返す]
#   引数: [pool: 能力キーと率の辞書の配列（昇順）; rng: 乱数の流れ]
#   戻り値: [String: 選んだ能力キー]
# }
func _pick_by_rate(pool: Array[Dictionary], rng: RandomNumberGenerator) -> String:
	var total: float = 0.0
	for item: Dictionary in pool:
		total += item["rate"] as float
	var target: float = rng.randf() * total
	var running: float = 0.0
	for item: Dictionary in pool:
		running += item["rate"] as float
		if target < running:
			return item["stat"] as String
	return pool[pool.size() - 1]["stat"] as String


# {
#   責務: [_copy_stats: 能力の辞書を整数の値の新しい辞書として複製します（読めなければ null）]
#   処理: [1: 辞書であることを確かめる; 2: 成長の対象の能力が全てあり数であることを確かめる; 3: 値を整数にして新しい辞書へ写す]
#   引数: [value: 選手の辞書の stats の値]
#   戻り値: [Variant: 新しい能力の辞書、または null]
# }
func _copy_stats(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	var source: Dictionary = value as Dictionary
	for key: String in _catalog.growth_stats():
		if not source.has(key) or not (source[key] is int or source[key] is float):
			return null
	var result: Dictionary = {}
	for key: Variant in source:
		result[str(key)] = roundi(JsonValue.number(source[key], 0.0)) if (source[key] is int or source[key] is float) else source[key]
	return result


# {
#   責務: [_age_years: キャリアの年齢を年（小数可）で返します]
#   処理: [1: 年齢（週）を1シーズンの週数で割る]
#   引数: [career: 選手のキャリア]
#   戻り値: [float: 年齢（年）]
# }
func _age_years(career: PlayerCareerState) -> float:
	return float(career.age_weeks) / float(CampaignCalendar.weeks_per_season())


# {
#   責務: [_years_to_weeks: 年齢（年）を週に直します]
#   処理: [1: 年に1シーズンの週数を掛けて四捨五入する]
#   引数: [years: 年齢（年）]
#   戻り値: [int: 年齢（週）]
# }
func _years_to_weeks(years: float) -> int:
	return roundi(years * float(CampaignCalendar.weeks_per_season()))


# {
#   責務: [_age_years_or_default: 年齢の値を有限の数として読み、範囲外や不正なら既定の年齢を返します]
#   処理: [1: 真偽と文字列を除いた有限の数か確かめる; 2: 受け付ける範囲に入るか確かめる; 3: 外れたら既定の年齢を返す]
#   引数: [value: 読む年齢の値]
#   戻り値: [float: 年齢（年）]
# }
func _age_years_or_default(value: Variant) -> float:
	if not (value is int or value is float):
		return _catalog.default_age_years()
	var number: float = JsonValue.number(value, NAN)
	var limits: Array[float] = _catalog.age_years_range()
	if not is_finite(number) or number < limits[0] or number > limits[1]:
		return _catalog.default_age_years()
	return number


# {
#   責務: [_quantize: 実数を1e-6の刻みに揃えます（保存と読み直しで値が変わらないようにするため）]
#   処理: [1: 1e6を掛けて四捨五入し、1e6で割り戻す]
#   引数: [value: 揃える実数]
#   戻り値: [float: 揃えた実数]
# }
static func _quantize(value: float) -> float:
	return roundf(value * 1000000.0) / 1000000.0
