# {
#   責務: [test_player_growth: 選手の成長（伸びしろ・年齢・ピーク・衰え・自主練・特訓への倍率・保存と読み直し・段階の失敗の扱い）を検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CAMPAIGN_ID・CAMPAIGN_SEED・CLUB_ID: 試験のキャンペーン; BASE_STAT: 試験の基準の能力値; START_AGE_YEARS: 15シーズンの試験の開始年齢; SEASONS: 試験のシーズン数]
#   補足: [同じ種と同じ入力で結果が同じことを確かめるため、乱数は種から作ります。試験の表は GROWTH_TABLE の行で出します]
# }
extends SceneTree

const CAMPAIGN_ID: String = "player_growth_test"
const CAMPAIGN_SEED: int = 550011
const CLUB_ID: String = "club_growth_test"
const BASE_STAT: int = 2979
const START_AGE_YEARS: float = 18.0
const SEASONS: int = 15

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 成長の係数を読み、各検査を実行して完了の印と終了コードを出します]
#   処理: [1: 配布版の成長データを読む; 2: 読めたら各検査を実行する; 3: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var loaded: Dictionary = GrowthCurveCatalog.load_from_path(GrowthCurveCatalog.DEFAULT_PATH)
	_expect(loaded["ok"] as bool, "配布版の成長データが検証を通る: " + str(loaded["error"]))
	if loaded["ok"] as bool:
		var catalog: GrowthCurveCatalog = loaded["catalog"] as GrowthCurveCatalog
		_check_catalog_rules()
		_check_creation(catalog)
		_check_age(catalog)
		_check_fifteen_seasons(catalog)
		_check_decline_disabled(catalog)
		_check_clamp(catalog)
		_check_order_and_save(catalog)
		_check_atomic(catalog)
		_check_training(catalog)
		_check_team_registration(catalog)
		_check_review_fixes(catalog)
		_check_ensure_atomic(catalog)
	print("KADOCALCIO_PLAYER_GROWTH_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_catalog_rules: 成長データの不正な値（版・能力キー・重複・昇順・率・年齢の範囲）を拒否できることを確かめます]
#   処理: [1: 配布版のJSONを読む; 2: 項目を一つずつ壊して from_payload が失敗するか確かめる; 3: 衰えを切った版が新しい選手の初期値に効くか確かめる]
#   引数: []
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_catalog_rules() -> void:
	var version: Dictionary = _payload()
	version["format_version"] = 2
	_expect(not GrowthCurveCatalog.from_payload(version)["ok"] as bool, "不正な成長データを拒否する: 版が違う")
	var unknown: Dictionary = _payload()
	var unknown_categories: Array = (unknown["decline"] as Dictionary)["categories"] as Array
	var unknown_stats: Array = (unknown_categories[0] as Dictionary)["stats"] as Array
	unknown_stats.append("NoSuchStat")
	_expect(not GrowthCurveCatalog.from_payload(unknown)["ok"] as bool, "不正な成長データを拒否する: 存在しない能力キー")
	var duplicate: Dictionary = _payload()
	var duplicate_categories: Array = (duplicate["decline"] as Dictionary)["categories"] as Array
	var duplicate_stats: Array = ((duplicate_categories[1]) as Dictionary)["stats"] as Array
	duplicate_stats.append("DashSpeed")
	_expect(not GrowthCurveCatalog.from_payload(duplicate)["ok"] as bool, "不正な成長データを拒否する: 能力の重複")
	var order: Dictionary = _payload()
	var early_points: Array = (((order["curves"] as Dictionary)["early"] as Dictionary)["growth"]) as Array
	early_points.reverse()
	_expect(not GrowthCurveCatalog.from_payload(order)["ok"] as bool, "不正な成長データを拒否する: 曲線の年齢が昇順でない")
	var negative: Dictionary = _payload()
	var negative_categories: Array = (negative["decline"] as Dictionary)["categories"] as Array
	(negative_categories[0] as Dictionary)["rate_per_week"] = -0.1
	_expect(not GrowthCurveCatalog.from_payload(negative)["ok"] as bool, "不正な成長データを拒否する: 負の率")
	var age_out: Dictionary = _payload()
	(age_out["age_years"] as Dictionary)["default"] = 120
	_expect(not GrowthCurveCatalog.from_payload(age_out)["ok"] as bool, "不正な成長データを拒否する: 既定の年齢が範囲外")
	var off: Dictionary = _payload()
	(off["decline"] as Dictionary)["enabled_by_default"] = false
	var off_result: Dictionary = GrowthCurveCatalog.from_payload(off)
	_expect(off_result["ok"] as bool, "衰えを初期値で切った成長データを読める")
	if off_result["ok"] as bool:
		var off_catalog: GrowthCurveCatalog = off_result["catalog"] as GrowthCurveCatalog
		_expect(not off_catalog.decline_enabled_default(), "衰えの初期値を設定から切れる")
		_expect(PlayerGrowthService.new(off_catalog).create_career(CAMPAIGN_SEED, "p_off", 22).decline_enabled == false, "衰えを切った設定で新しい選手の衰えが無効になる")


# {
#   責務: [_check_creation: 潜在能力と曲線が種と選手IDから決まり、同じ種では同じ値になることを確かめます]
#   処理: [1: 同じ種と同じ選手IDで二回作って比べる; 2: 選手IDを変えると少なくとも一つは値が違うことを確かめる; 3: 潜在能力が0〜1で、曲線が成長データの中にあることを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_creation(catalog: GrowthCurveCatalog) -> void:
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var first: Dictionary = service.create_career(CAMPAIGN_SEED, "p_1", 22).to_dictionary()
	var again: Dictionary = service.create_career(CAMPAIGN_SEED, "p_1", 22).to_dictionary()
	_expect(JSON.stringify(first) == JSON.stringify(again), "同じ種と選手IDなら同じキャリアになる")
	var differs: bool = false
	for index: int in range(1, 6):
		var other: Dictionary = service.create_career(CAMPAIGN_SEED, "p_%d" % (index + 1), 22).to_dictionary()
		differs = differs or other["potential"] != first["potential"] or other["curve_id"] != first["curve_id"]
	_expect(differs, "選手IDが違えば伸びしろか曲線の少なくとも一方が変わる")
	var potential: float = first["potential"] as float
	_expect(potential >= 0.0 and potential <= 1.0, "潜在能力は0〜1")
	_expect(catalog.curve_ids().has(first["curve_id"] as String), "曲線は成長データの中から選ばれる")


# {
#   責務: [_check_age: 年齢の読み方（チームの年齢・既定）と、1シーズン52週で年齢が増えることを確かめます]
#   処理: [1: 年齢25を週に直す; 2: 数でない・範囲外は既定の年齢になる; 3: 52週進めると年齢（週）が52増え、ピークの印が立つことを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_age(catalog: GrowthCurveCatalog) -> void:
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var weeks: int = CampaignCalendar.weeks_per_season()
	_expect(weeks == 52, "1シーズンは52週: %d" % weeks)
	_expect(service.create_career(CAMPAIGN_SEED, "p_age", 25).age_weeks == 25 * weeks, "チームの年齢25を週に直せる")
	var fallback_weeks: int = roundi(catalog.default_age_years() * float(weeks))
	_expect(service.create_career(CAMPAIGN_SEED, "p_age", "x").age_weeks == fallback_weeks, "数でない年齢は既定の年齢になる")
	_expect(service.create_career(CAMPAIGN_SEED, "p_age", 200).age_weeks == fallback_weeks, "範囲外の年齢は既定の年齢になる")
	_expect(service.age_years_from_record({"年齢": 30}) == 30.0, "年齢は日本語の項目名でも読める")
	var career: PlayerCareerState = PlayerCareerState.new()
	career.age_weeks = roundi((float(catalog.curve("early").peak_age_years) - 0.5) * float(weeks))
	career.curve_id = &"early"
	var before: int = career.age_weeks
	for _index: int in range(weeks):
		service.advance_age(career)
	_expect(career.age_weeks == before + weeks, "52週進めると年齢（週）が52増える")
	_expect(career.peak_reached, "ピークの年齢に達するとピークの印が立つ")


# {
#   責務: [_check_fifteen_seasons: 15シーズンを週ごとに進め、早熟・標準・晩成の伸びの順番、ピーク後の緩やかな低下、1週の変化の上限を確かめます]
#   処理: [1: 三人の選手（同じ潜在能力・曲線だけ違う）を作る; 2: 15シーズン分の週をキャンペーンの週の進行で進める; 3: 週ごとに能力の変化の最大値を測る; 4: シーズンの終わりの合計を記録する; 5: 伸びの順番と低下を確かめる; 6: 表を GROWTH_TABLE の行で出す]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_fifteen_seasons(catalog: GrowthCurveCatalog) -> void:
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var state: CampaignState = _state(CAMPAIGN_SEED)
	var players: Dictionary = {"early": "p_early", "standard": "p_standard", "late": "p_late"}
	for curve_id: String in players:
		_add_player(state, players[curve_id] as String, curve_id, 0.5, START_AGE_YEARS, BASE_STAT, catalog)
	var campaign: CampaignService = _campaign(service)
	var weeks: int = CampaignCalendar.weeks_per_season()
	var totals: Dictionary = {}
	for curve_id: String in players:
		totals[curve_id] = [_total(state, players[curve_id] as String)]
	var largest_step: int = 0
	var previous: Dictionary = _snapshot(state)
	var ok_all: bool = true
	for _season: int in range(SEASONS):
		for _week: int in range(weeks):
			ok_all = ok_all and campaign.advance_week(state).ok
			var current: Dictionary = _snapshot(state)
			for player_id: String in current:
				for key: String in current[player_id]:
					largest_step = maxi(largest_step, absi((current[player_id][key] as int) - (previous[player_id][key] as int)))
			previous = current
		for curve_id: String in players:
			(totals[curve_id] as Array).append(_total(state, players[curve_id] as String))
	_expect(ok_all, "15シーズンの週の進行が全て成功する")
	_expect(largest_step <= catalog.max_points() * catalog.points_unit(), "1週の能力の変化は上限以内: %d" % largest_step)
	var gains: Dictionary = {}
	for curve_id: String in players:
		var values: Array = totals[curve_id] as Array
		gains[curve_id] = (values[6] as int) - (values[0] as int)
	_expect((gains["early"] as int) > (gains["standard"] as int) and (gains["standard"] as int) > (gains["late"] as int), "18〜24歳の伸びは早熟＞標準＞晩成")
	var peaks: Dictionary = {}
	for curve_id: String in players:
		peaks[curve_id] = _peak_season(totals[curve_id] as Array)
	var early_peak: int = peaks["early"] as int
	var standard_peak: int = peaks["standard"] as int
	var late_peak: int = peaks["late"] as int
	_expect(early_peak < standard_peak and standard_peak < late_peak, "合計のピークは早熟＜標準＜晩成の順に来る: %s" % str(peaks))
	var late_after: int = (totals["late"][12] as int) - (totals["late"][9] as int)
	var early_late: int = (totals["early"][12] as int) - (totals["early"][9] as int)
	_expect(late_after > 0 and early_late < 0, "晩成は27歳から30歳まで伸び、早熟は同じ年代に下がる: %d と %d" % [late_after, early_late])
	var early_after: int = (totals["early"][SEASONS] as int) - (totals["early"][6] as int)
	_expect(early_after < 0, "早熟はピーク後に低下する: %d" % early_after)
	var per_stat_per_season: float = float(-early_after) / float(_stat_count(catalog) * (SEASONS - 6))
	_expect(per_stat_per_season <= 55.0, "ピーク後の低下は1シーズンで1能力あたり1（55単位）以下: %.1f" % per_stat_per_season)


# {
#   責務: [_check_decline_disabled: 衰えを切った選手は、ピーク後も能力が下がらないことを確かめます]
#   処理: [1: 晩成の選手で衰えを無効にして、ピーク後の52週を進める; 2: 能力の合計が一度も下がらないか確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_decline_disabled(catalog: GrowthCurveCatalog) -> void:
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var state: CampaignState = _state(CAMPAIGN_SEED + 1)
	_add_player(state, "p_off", "standard", 0.5, catalog.curve("standard").peak_age_years + 2.0, BASE_STAT, catalog)
	var career: Dictionary = (state.player_campaign_states["p_off"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary
	career["decline_enabled"] = false
	var campaign: CampaignService = _campaign(service)
	var lowest: int = _total(state, "p_off")
	var dropped: bool = false
	for _week: int in range(CampaignCalendar.weeks_per_season()):
		campaign.advance_week(state)
		var now: int = _total(state, "p_off")
		dropped = dropped or now < lowest
		lowest = mini(lowest, now)
	_expect(not dropped, "衰えを切った選手は週の合計が下がらない")
	_expect(_total(state, "p_off") > BASE_STAT * _stat_count(catalog), "衰えを切った選手も成長は続く")


# {
#   責務: [_check_clamp: 能力が上限と下限（0〜5500）の外へ出ないことを確かめます]
#   処理: [1: 能力を上限に近い値から成長させる; 2: 能力を0に近い値から衰えさせる; 3: 両方とも範囲内に収まることを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_clamp(catalog: GrowthCurveCatalog) -> void:
	var bounds: Array[float] = StatScale.current_bounds()
	var state: CampaignState = _state(CAMPAIGN_SEED + 2)
	_add_player(state, "p_top", "early", 1.0, 16.0, roundi(bounds[1]) - 5, catalog)
	_add_player(state, "p_low", "late", 0.5, 34.0, roundi(bounds[0]) + 5, catalog)
	var campaign: CampaignService = _campaign(PlayerGrowthService.new(catalog))
	var inside: bool = true
	for _week: int in range(60):
		campaign.advance_week(state)
		for player_id: String in ["p_top", "p_low"]:
			for key: String in _stats(state, player_id):
				var value: int = _stat(state, player_id, key)
				inside = inside and value >= roundi(bounds[0]) and value <= roundi(bounds[1])
	_expect(inside, "能力は下限と上限の内側に収まる")
	_expect(_stat(state, "p_top", "ShotPower") <= roundi(bounds[1]), "上限の近くの能力も上限を超えない")


# {
#   責務: [_check_order_and_save: 選手の登録順に依らず同じ結果になること、保存して読み直した後も同じ結果になることを確かめます]
#   処理: [1: 同じ三人を逆の順で入れた状態を作り、30週進めて比べる; 2: 100週を続けて進めた状態と、50週ごとに保存して読み直した状態を比べる; 3: 同じ種で二回作った結果が同じか比べる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_order_and_save(catalog: GrowthCurveCatalog) -> void:
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var forward: CampaignState = _three_players(CAMPAIGN_SEED + 3, catalog, false)
	var backward: CampaignState = _three_players(CAMPAIGN_SEED + 3, catalog, true)
	var campaign: CampaignService = _campaign(service)
	for _week: int in range(30):
		campaign.advance_week(forward)
		campaign.advance_week(backward)
	_expect(TrainingService.state_fingerprint(forward) == TrainingService.state_fingerprint(backward), "選手の登録順に依らず同じ結果になる")
	var continuous: CampaignState = _three_players(CAMPAIGN_SEED + 4, catalog, false)
	var saved: CampaignState = _three_players(CAMPAIGN_SEED + 4, catalog, false)
	for _week: int in range(100):
		campaign.advance_week(continuous)
	for _week: int in range(50):
		campaign.advance_week(saved)
	var json_text: String = JSON.stringify(CampaignSaveCodec.encode(saved))
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(json_text))
	_expect(decoded["ok"] as bool, "保存した成長の状態を読み直せる: " + str(decoded["error"]))
	if decoded["ok"] as bool:
		var reloaded: CampaignState = decoded["state"] as CampaignState
		for _week: int in range(50):
			campaign.advance_week(reloaded)
		_expect(TrainingService.state_fingerprint(reloaded) == TrainingService.state_fingerprint(continuous), "保存して読み直した後も同じ結果になる")
	var again: CampaignState = _three_players(CAMPAIGN_SEED + 4, catalog, false)
	for _week: int in range(100):
		campaign.advance_week(again)
	_expect(TrainingService.state_fingerprint(again) == TrainingService.state_fingerprint(continuous), "同じ種と同じ入力なら同じ結果になる")


# {
#   責務: [_check_atomic: 選手の一人でも不正なら週の進行を拒否し、状態を一切変えないことを確かめます]
#   処理: [1: 潜在能力が範囲外の選手を含む状態を作る; 2: 週の進行を行い拒否されることを確かめる; 3: 状態の照合の値が変わらないことを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_atomic(catalog: GrowthCurveCatalog) -> void:
	var state: CampaignState = _three_players(CAMPAIGN_SEED + 5, catalog, false)
	var career: Dictionary = (state.player_campaign_states["p_late"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary
	career["potential"] = 2.0
	var before: String = TrainingService.state_fingerprint(state)
	var result: CampaignAdvanceResult = _campaign(PlayerGrowthService.new(catalog)).advance_week(state)
	_expect(not result.ok, "不正なキャリアがあれば週の進行を拒否する")
	_expect(TrainingService.state_fingerprint(state) == before, "拒否された週の進行では状態を変えない")


# {
#   責務: [_check_training: 特訓の上がり幅に伸びしろの倍率が効き、予告と確定で同じ値になることを確かめます]
#   処理: [1: 潜在能力だけ違う二人の予告を比べる; 2: 早熟と晩成の年代別の違いを比べる; 3: 予告の後に確定し、能力が予告と一致することを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_training(catalog: GrowthCurveCatalog) -> void:
	var tasks: TrainingTaskCatalog = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)["catalog"] as TrainingTaskCatalog
	var recipes: TrainingRecipeCatalog = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks)["catalog"] as TrainingRecipeCatalog
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var state: CampaignState = _state(CAMPAIGN_SEED + 6)
	_add_player(state, "p_low", "standard", 0.0, 20.0, BASE_STAT, catalog)
	_add_player(state, "p_high", "standard", 1.0, 20.0, BASE_STAT, catalog)
	_add_player(state, "p_young", "early", 0.5, 16.0, BASE_STAT, catalog)
	_add_player(state, "p_old", "late", 0.5, 16.0, BASE_STAT, catalog)
	_add_player(state, "p_vet", "late", 0.5, 28.0, BASE_STAT, catalog)
	_add_player(state, "p_vet_early", "early", 0.5, 28.0, BASE_STAT, catalog)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), recipes, PlayerGrowthTrainingHooks.new(service, state))
	var ids: Array[StringName] = [&"finishing_basic", &"passing_clean"]
	var low_gain: int = training.preview(state, "p_low", ids).stat_deltas.get("ShotAccuracy", 0) as int
	var high_gain: int = training.preview(state, "p_high", ids).stat_deltas.get("ShotAccuracy", 0) as int
	_expect(high_gain > low_gain and low_gain > 0, "同じ能力なら潜在能力が高いほど特訓の上がり幅が大きい: %d と %d" % [low_gain, high_gain])
	var young_gain: int = training.preview(state, "p_young", ids).stat_deltas.get("ShotAccuracy", 0) as int
	var old_gain: int = training.preview(state, "p_old", ids).stat_deltas.get("ShotAccuracy", 0) as int
	_expect(young_gain > old_gain, "16歳では早熟の特訓が晩成より大きい: %d と %d" % [young_gain, old_gain])
	var vet_late: int = training.preview(state, "p_vet", ids).stat_deltas.get("ShotAccuracy", 0) as int
	var vet_early: int = training.preview(state, "p_vet_early", ids).stat_deltas.get("ShotAccuracy", 0) as int
	_expect(vet_late > vet_early, "28歳では晩成の特訓が早熟より大きい: %d と %d" % [vet_late, vet_early])
	_grant(state, "finishing_basic", 1)
	_grant(state, "passing_clean", 1)
	var preview: TrainingPreview = training.preview(state, "p_high", ids)
	var commit: TrainingCommitResult = training.commit(state, preview)
	_expect(commit.ok, "伸びしろの倍率を効かせた特訓を確定できる: " + commit.error)
	_expect(_stat(state, "p_high", "ShotAccuracy") == (preview.after_stats["ShotAccuracy"] as int), "確定の能力は予告と一致する")
	var expected: int = roundi(float(BASE_STAT) + float(preview.stat_deltas["ShotAccuracy"] as int))
	_expect(_stat(state, "p_high", "ShotAccuracy") == mini(expected, 5500), "確定の能力は倍率を掛けた上がり幅の分だけ増える")


# {
#   責務: [_peak_season: 合計の推移から一番大きい季の番号（0開始）を返します]
#   処理: [1: 先頭から順に合計を比べ、初めて最大になった番号を返す]
#   引数: [values: 季の終わりごとの合計（0番目は開始時）]
#   戻り値: [int: 合計が最大の季の番号]
# }
func _peak_season(values: Array) -> int:
	var best: int = 0
	for index: int in range(values.size()):
		if (values[index] as int) > (values[best] as int):
			best = index
	return best


# {
#   責務: [_check_review_fixes: 曲線が無い選手の読み替え、特訓の下限、動かせない点の端数と上限を確かめます]
#   処理: [1: 曲線の名前が無い選手でも週の進行が止まらず、既定の曲線へ書き戻されることを確かめる; 2: 読込（ensure_careers）でも同じ読み替えになることを確かめる; 3: 曲線の終わりが0でも特訓の倍率が下限で効くことを確かめる; 4: 全能力が上限で動かせない時は点を貯め、上限で丸めることを確かめる; 5: 動かせる能力が一つだけある時は、点をその能力へ使うことを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_review_fixes(catalog: GrowthCurveCatalog) -> void:
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var state: CampaignState = _state(CAMPAIGN_SEED + 9)
	_add_player(state, "p_missing", "standard", 0.5, 20.0, BASE_STAT, catalog)
	((state.player_campaign_states["p_missing"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary)["curve_id"] = "no_such_curve"
	var advanced: CampaignAdvanceResult = _campaign(service).advance_week(state)
	_expect(advanced.ok, "曲線の名前が無い選手がいても週の進行が止まらない")
	var stored: Dictionary = state.player_campaign_states["p_missing"] as Dictionary
	_expect(str((stored[PlayerCareerState.DICTIONARY_KEY] as Dictionary)["curve_id"]) == "standard", "曲線の名前は既定の曲線へ書き戻される")
	var loaded_state: CampaignState = _state(CAMPAIGN_SEED + 10)
	_add_player(loaded_state, "p_old", "early", 0.5, 20.0, BASE_STAT, catalog)
	((loaded_state.player_campaign_states["p_old"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary)["curve_id"] = "gone"
	_expect(service.ensure_careers(loaded_state) == OK, "読込で曲線の名前が無くても拒否しない")
	_expect(str(((loaded_state.player_campaign_states["p_old"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary)["curve_id"]) == "standard", "読込で曲線の名前を既定の曲線へ書き戻す")
	var wps: int = CampaignCalendar.weeks_per_season()
	var late_career: PlayerCareerState = PlayerCareerState.new()
	late_career.curve_id = &"late"
	late_career.potential = 0.5
	late_career.age_weeks = 34 * wps
	var expected: float = lerpf(catalog.training_low(), catalog.training_high(), 0.5) * catalog.training_floor()
	_expect(is_equal_approx(service.training_multiplier(late_career), expected), "曲線の終わりが0でも特訓の倍率は下限で効く")
	var unknown_career: PlayerCareerState = late_career.copy()
	unknown_career.curve_id = &"no_such_curve"
	unknown_career.age_weeks = 20 * wps
	var standard_career: PlayerCareerState = unknown_career.copy()
	standard_career.curve_id = &"standard"
	_expect(is_equal_approx(service.training_multiplier(unknown_career), service.training_multiplier(standard_career)), "曲線が無い時の特訓の倍率は既定の曲線と同じ")
	var bounds: Array[float] = StatScale.current_bounds()
	var maxed_state: CampaignState = _state(CAMPAIGN_SEED + 11)
	_add_player(maxed_state, "p_max", "early", 0.5, 16.0, roundi(bounds[1]), catalog)
	var maxed_player: Dictionary = maxed_state.player_campaign_states["p_max"] as Dictionary
	var maxed_career: PlayerCareerState = _career_of(maxed_player)
	maxed_career.development_points = 1.2
	maxed_player[PlayerCareerState.DICTIONARY_KEY] = maxed_career.to_dictionary()
	var before_stats: Dictionary = (maxed_player["stats"] as Dictionary).duplicate(true)
	var held: GrowthResult = service.apply_weekly_growth(maxed_player, maxed_career, GrowthContext.new(CAMPAIGN_SEED + 11, 1, 0, false))
	_expect(held.ok and (maxed_player["stats"] as Dictionary) == before_stats, "動かせる能力が無い時は能力を変えない")
	_expect(maxed_career.development_points >= 1.2, "動かせる能力が無い時は点を貯めたままにする")
	maxed_career.development_points = 100.0
	maxed_player[PlayerCareerState.DICTIONARY_KEY] = maxed_career.to_dictionary()
	service.apply_weekly_growth(maxed_player, maxed_career, GrowthContext.new(CAMPAIGN_SEED + 11, 1, 1, false))
	_expect(absf(maxed_career.development_points) <= catalog.max_stored_points() + 0.000001, "貯める点は上限で丸める")
	var one_state: CampaignState = _state(CAMPAIGN_SEED + 12)
	_add_player(one_state, "p_one", "early", 0.5, 16.0, roundi(bounds[1]), catalog)
	var one_player: Dictionary = one_state.player_campaign_states["p_one"] as Dictionary
	(one_player["stats"] as Dictionary)["ShotPower"] = BASE_STAT
	var one_career: PlayerCareerState = _career_of(one_player)
	one_career.development_points = 1.2
	one_player[PlayerCareerState.DICTIONARY_KEY] = one_career.to_dictionary()
	service.apply_weekly_growth(one_player, one_career, GrowthContext.new(CAMPAIGN_SEED + 12, 1, 0, false))
	var raised: float = JsonValue.number((one_player["stats"] as Dictionary)["ShotPower"], 0.0) - float(BASE_STAT)
	_expect(raised >= float(catalog.points_unit()), "動かせる能力が一つだけあれば点をその能力へ使う")


# {
#   責務: [_career_of: 選手の辞書から キャリアを読みます（試験用）]
#   処理: [1: career の項目を読む; 2: 読めたキャリアを返す]
#   引数: [player: 選手の辞書]
#   戻り値: [PlayerCareerState: キャリア（読めない時は新しい既定のキャリア）]
# }
func _career_of(player: Dictionary) -> PlayerCareerState:
	var parsed: Dictionary = PlayerCareerState.from_dictionary("", player[PlayerCareerState.DICTIONARY_KEY])
	if parsed["ok"] as bool:
		return parsed["career"] as PlayerCareerState
	return PlayerCareerState.new()


# {
#   責務: [_check_ensure_atomic: キャリアの補完は全員を検査してから書き、途中で失敗したら1人分も書き換えないことを確かめます]
#   処理: [1: 曲線の名前が無い選手・壊れたキャリアの選手・キャリアの無い選手を作る; 2: 補完を呼んで拒否されることを確かめる; 3: 曲線の名前もキャリアの無い選手も書き換えられていないことを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_ensure_atomic(catalog: GrowthCurveCatalog) -> void:
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	var state: CampaignState = _state(CAMPAIGN_SEED + 13)
	_add_player(state, "p_a", "early", 0.5, 20.0, BASE_STAT, catalog)
	_add_player(state, "p_b", "standard", 0.5, 20.0, BASE_STAT, catalog)
	_add_player(state, "p_c", "late", 0.5, 20.0, BASE_STAT, catalog)
	((state.player_campaign_states["p_a"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary)["curve_id"] = "gone"
	((state.player_campaign_states["p_b"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary)["age_weeks"] = "x"
	(state.player_campaign_states["p_c"] as Dictionary).erase(PlayerCareerState.DICTIONARY_KEY)
	_expect(service.ensure_careers(state) == ERR_INVALID_DATA, "壊れたキャリアがあれば補完を拒否する")
	var curve_a: String = str(((state.player_campaign_states["p_a"] as Dictionary)[PlayerCareerState.DICTIONARY_KEY] as Dictionary)["curve_id"])
	_expect(curve_a == "gone", "拒否された補完では、先に並ぶ選手の曲線の読み替えも書かない")
	_expect(not (state.player_campaign_states["p_c"] as Dictionary).has(PlayerCareerState.DICTIONARY_KEY), "拒否された補完では、キャリアの無い選手へも書かない")


# {
#   責務: [_check_team_registration: 配布版のチームの選手へキャリアを登録し、年齢は数ならチームの年齢から、チームのデータは書き換えないことを確かめます]
#   処理: [1: チームの選択データを文字列にして控える; 2: 能力の登録と、キャリアの登録を行う; 3: 全ての先発と控えにキャリアがあることを確かめる; 4: 週を進めても選択データが変わらないことを確かめる]
#   引数: [catalog: 成長データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_team_registration(catalog: GrowthCurveCatalog) -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(not teams.is_empty(), "配布版のチームが読める")
	if teams.is_empty():
		return
	var choice: Dictionary = teams[0] as Dictionary
	var before: String = JSON.stringify(choice)
	var state: CampaignState = _state(CAMPAIGN_SEED + 7)
	var service: PlayerGrowthService = PlayerGrowthService.new(catalog)
	_expect(TrainingService.new(CampaignService.new(null), null).register_team(state, choice) == OK, "チームの選手の能力を登録できる")
	_expect(service.register_team(state, choice) == OK, "チームの選手のキャリアを登録できる")
	var missing: int = 0
	for key: Variant in state.player_campaign_states:
		var entry: Dictionary = state.player_campaign_states[key] as Dictionary
		if not entry.has(PlayerCareerState.DICTIONARY_KEY):
			missing += 1
	_expect(missing == 0 and not state.player_campaign_states.is_empty(), "登録した全ての選手にキャリアがある: 欠け %d" % missing)
	_campaign(service).advance_week(state)
	_expect(JSON.stringify(choice) == before, "チームのデータは書き換えない")


# {
#   責務: [_campaign: 成長の段階だけを差し込んだキャンペーンの進行サービスを作ります]
#   処理: [1: 成長の段階を作る; 2: カレンダーなしの進行サービスへ差し込む]
#   引数: [service: 成長のサービス]
#   戻り値: [CampaignService: 進行サービス]
# }
func _campaign(service: PlayerGrowthService) -> CampaignService:
	return CampaignService.new(null, {&"autonomous_training": PlayerGrowthWeekPhase.new(service)})


# {
#   責務: [_state: 試験用のキャンペーンの状態を作ります]
#   処理: [1: キャンペーンを作る; 2: 作れた状態を返す]
#   引数: [seed_value: キャンペーンの乱数の基になる値]
#   戻り値: [CampaignState: 試験用の状態]
# }
func _state(seed_value: int) -> CampaignState:
	var created: Dictionary = CampaignService.new(null).create_campaign(CAMPAIGN_ID, seed_value, 1, CLUB_ID, "league_main")
	return created["state"] as CampaignState


# {
#   責務: [_add_player: 指定の曲線・潜在能力・年齢・能力値の選手を状態へ加えます]
#   処理: [1: 全ての能力キーへ同じ値を入れる; 2: キャリアを作って辞書へ入れる]
#   引数: [state: 状態; pid: 選手ID; curve_id: 曲線の名前; potential: 潜在能力; age_years: 年齢（年）; value: 能力の値; catalog: 成長データ]
#   戻り値: [void: 状態へ選手を加えます]
#   副作用: [state の選手の辞書を書き換えます]
# }
func _add_player(state: CampaignState, pid: String, curve_id: String, potential: float, age_years: float, value: int, catalog: GrowthCurveCatalog) -> void:
	var stats: Dictionary = {}
	for key: Variant in TeamContract.values()["stat_keys"] as Array:
		stats[str(key)] = value
	var career: PlayerCareerState = PlayerCareerState.new()
	career.player_id = pid
	career.age_weeks = roundi(age_years * float(CampaignCalendar.weeks_per_season()))
	career.potential = potential
	career.curve_id = StringName(curve_id)
	career.decline_enabled = catalog.decline_enabled_default()
	state.player_campaign_states[pid] = {"stats": stats, "player_type": "アタッカー", "skills": [], "fatigue": 0, "career": career.to_dictionary()}


# {
#   責務: [_three_players: 早熟・標準・晩成の三人を、登録の順を選んで作ります]
#   処理: [1: 状態を作る; 2: 順番どおりか逆順に選手を加える]
#   引数: [seed_value: 種; catalog: 成長データ; reverse: 逆順に入れるか]
#   戻り値: [CampaignState: 三人を入れた状態]
# }
func _three_players(seed_value: int, catalog: GrowthCurveCatalog, reverse: bool) -> CampaignState:
	var state: CampaignState = _state(seed_value)
	var rows: Array = [["p_early", "early"], ["p_standard", "standard"], ["p_late", "late"]]
	if reverse:
		rows.reverse()
	for row: Array in rows:
		_add_player(state, row[0] as String, row[1] as String, 0.5, START_AGE_YEARS, BASE_STAT, catalog)
	return state


# {
#   責務: [_payload: 配布版の成長データを解析して辞書で返します（試験で項目を壊すための元）]
#   処理: [1: ファイルを読む; 2: JSONとして解析する]
#   引数: []
#   戻り値: [Dictionary: 配布版の成長データ]
# }
func _payload() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GrowthCurveCatalog.DEFAULT_PATH)) as Dictionary


# {
#   責務: [_stats: 選手の能力キーの一覧を返します]
#   処理: [1: 選手の辞書から stats の鍵を集める]
#   引数: [state: 状態; pid: 選手ID]
#   戻り値: [Array[String]: 能力キー]
# }
func _stats(state: CampaignState, pid: String) -> Array[String]:
	var result: Array[String] = []
	for key: Variant in ((state.player_campaign_states[pid] as Dictionary)["stats"] as Dictionary).keys():
		result.append(str(key))
	return result


# {
#   責務: [_stat: 選手の能力の整数値を返します]
#   処理: [1: 選手の辞書の stats から整数にして返す]
#   引数: [state: 状態; pid: 選手ID; key: 能力キー]
#   戻り値: [int: 能力の値]
# }
func _stat(state: CampaignState, pid: String, key: String) -> int:
	return TrainingService.whole_value(((state.player_campaign_states[pid] as Dictionary)["stats"] as Dictionary).get(key, 0))


# {
#   責務: [_total: 選手の能力の合計を返します]
#   処理: [1: 全ての能力を足す]
#   引数: [state: 状態; pid: 選手ID]
#   戻り値: [int: 合計]
# }
func _total(state: CampaignState, pid: String) -> int:
	var sum: int = 0
	for key: String in _stats(state, pid):
		sum += _stat(state, pid, key)
	return sum


# {
#   責務: [_snapshot: 全選手の能力の値を辞書にして写します（週ごとの変化を測るため）]
#   処理: [1: 選手ごとに能力の値を整数で写す]
#   引数: [state: 状態]
#   戻り値: [Dictionary: 選手ID → (能力キー → 値)]
# }
func _snapshot(state: CampaignState) -> Dictionary:
	var result: Dictionary = {}
	for pid: Variant in state.player_campaign_states:
		var values: Dictionary = {}
		for key: String in _stats(state, str(pid)):
			values[key] = _stat(state, str(pid), key)
		result[str(pid)] = values
	return result


# {
#   責務: [_stat_count: 成長の対象の能力数を返します]
#   処理: [1: 成長データの自主練の対象の数を数える]
#   引数: [catalog: 成長データ]
#   戻り値: [int: 能力の数]
# }
func _stat_count(catalog: GrowthCurveCatalog) -> int:
	return catalog.growth_stats().size()


# {
#   責務: [_grant: 試験用に課題の在庫を一つずつ増やします]
#   処理: [1: 課題の在庫を個数分増やす; 2: 由来の課題tokenを同じ数だけ作る]
#   引数: [state: 状態; task_id: 課題ID; count: 個数]
#   戻り値: [void: 状態を書き換えます]
# }
func _grant(state: CampaignState, task_id: String, count: int) -> void:
	var key: StringName = StringName(task_id)
	for _index: int in range(count):
		var token: TrainingTaskToken = TrainingTaskToken.new()
		token.task_id = key
		token.category = &"finishing"
		token.source_player_id = "1"
		token.source_event_type = &"shot"
		token.source_match_id = "fx_test"
		token.rarity = 1
		token.earned_week = 0
		state.training_tokens.append(token)
	state.training_inventory[key] = TrainingService.whole_value(state.training_inventory.get(key, 0)) + count


# {
#   責務: [_expect: 条件を一つ検査して結果を数えます]
#   処理: [1: 検査の数を増やす; 2: 条件が偽なら失敗の数を増やし理由を出す]
#   引数: [condition: 満たすべき条件; message: 条件の説明]
#   戻り値: [void: 結果を数えます]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("検査の失敗: " + message)
		print("検査の失敗: " + message)
