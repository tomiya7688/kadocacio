# {
#   責務: [test_player_availability: 選手の疲労・怪我・カードと出場停止・直近の出場を、固定の入力で検査します（出場量と疲労・連戦と回復・怪我の確率と耐性・怪我中の特訓の拒否・残り週の保存・カードの閾値と赤・大会の独立・週の消化・試合の記録の一度だけの反映・保存の前後と同じ種での一致・古い保存の既定値）]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; INJURY_TRIALS: 怪我の確率を比べる試行数; FULL_DISTANCE: 基準の走行距離]
#   補足: [参照fixtureを使わず、配布版の係数・課題・チームを読みます。試合の記録は手で作った出来事を使うため、試合の計算は行いません]
# }
extends SceneTree

const CAMPAIGN_ID: String = "camp_availability"
const CAMPAIGN_SEED: int = 880077
const INJURY_TRIALS: int = 2000
const FULL_DISTANCE: float = 37000.0
const LEAGUE_ID: String = "league_main"
const CUP_ID: String = "cup_main"

var _assertions: int = 0
var _failures: int = 0


# 特訓の効果を変える伸びしろの差し込み口の試験用の代わり（倍率は1.5）。
class FixedGrowth extends TrainingHooks:
	# {
	#   責務: [growth_multiplier: 試験用に常に1.5を返します]
	#   処理: [1: 1.5 を返す]
	#   引数: [_player_id: 選手ID; _stat_key: 能力キー]
	#   戻り値: [float: 1.5]
	# }
	func growth_multiplier(_player_id: String, _stat_key: String) -> float:
		return 1.5


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 係数と各検査を順に実行し、完了の印と終了コードを出します]
#   処理: [1: 配布版の係数を読む（失敗なら検査を止める）; 2: 各検査を順に行う; 3: 完了の印を出して終了する]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var loaded: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	_expect(loaded["ok"] as bool, "配布版の係数を読める: " + str(loaded["error"]))
	if loaded["ok"] as bool:
		var rules: FatigueRules = loaded["rules"] as FatigueRules
		_check_rules_payload()
		_check_fatigue_curve(rules)
		_check_injury_statistics(rules)
		_check_injury_block(rules)
		_check_injury_save(rules)
		_check_cards(rules)
		_check_suspension_by_competition(rules)
		_check_week_flow(rules)
		_check_atomic(rules)
		_check_old_save(rules)
		_check_match_record(rules)
		_check_penalty_and_team(rules)
		_check_match_team_shape_with_fatigue(rules)
		_check_hook_chain(rules)
	print("KADOCALCIO_PLAYER_AVAILABILITY_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_rules_payload: 係数のデータの検証（版・範囲・怪我の種類・カードの規則）を確かめます]
#   処理: [1: 配布版を解析して作り直せることを確かめる; 2: 版・範囲外の値・空の怪我の種類・不正な大会の規則が失敗することを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_rules_payload() -> void:
	var payload: Variant = JSON.parse_string(FileAccess.get_file_as_string(FatigueRules.DEFAULT_PATH))
	_expect(FatigueRules.from_payload(payload)["ok"] as bool, "配布版の係数のデータは検証を通る")
	var wrong_version: Dictionary = (payload as Dictionary).duplicate(true)
	wrong_version["format_version"] = 2
	_expect(not (FatigueRules.from_payload(wrong_version)["ok"] as bool), "未対応の版は拒否する")
	var out_of_range: Dictionary = (payload as Dictionary).duplicate(true)
	((out_of_range["fatigue"] as Dictionary)["match_penalty"] as Dictionary)["max_penalty"] = 2.0
	_expect(not (FatigueRules.from_payload(out_of_range)["ok"] as bool), "範囲外の係数は拒否する")
	var no_injury: Dictionary = (payload as Dictionary).duplicate(true)
	(no_injury["injury"] as Dictionary)["durations"] = []
	_expect(not (FatigueRules.from_payload(no_injury)["ok"] as bool), "怪我の種類が空なら拒否する")
	var bad_card: Dictionary = (payload as Dictionary).duplicate(true)
	((bad_card["cards"] as Dictionary)["default"] as Dictionary)["yellow_threshold"] = 0
	_expect(not (FatigueRules.from_payload(bad_card)["ok"] as bool), "カードの閾値が0以下なら拒否する")


# {
#   責務: [_check_fatigue_curve: 出場量と疲労・連戦の累積・休養の回復・能力のペナルティを確かめます]
#   処理: [1: 90分相当と30分相当の出場量を比べる; 2: 連戦で疲労が積もることを確かめる; 3: 休養の選手の回復が大きいことを確かめる; 4: 疲労が開始の値を超えると能力が下がり、0なら変わらないことを確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_fatigue_curve(rules: FatigueRules) -> void:
	var service: FatigueService = FatigueService.new(rules)
	var full: float = service.match_gain(FULL_DISTANCE, 0.5)
	var third: float = service.match_gain(FULL_DISTANCE / 3.0, 0.5)
	_expect(full > third and third > 0.0, "90分相当の出場は30分相当より疲労が大きい: %.3f > %.3f" % [full, third])
	var availability: PlayerAvailabilityState = PlayerAvailabilityState.new()
	service.apply_match_load(availability, FULL_DISTANCE, 0.5)
	var after_one: float = availability.fatigue
	service.apply_match_load(availability, FULL_DISTANCE, 0.5)
	service.apply_match_load(availability, FULL_DISTANCE, 0.5)
	_expect(availability.fatigue > after_one and availability.fatigue <= PlayerAvailabilityState.FATIGUE_MAX, "連戦で疲労が積もり100を超えない")
	var rested: PlayerAvailabilityState = PlayerAvailabilityState.new()
	rested.fatigue = 60.0
	var working: PlayerAvailabilityState = rested.copy()
	service.apply_week_recovery(rested, true)
	service.apply_week_recovery(working, false)
	_expect(rested.fatigue < working.fatigue, "休養の選手は通常の週より回復が大きい")
	_expect(is_equal_approx(service.match_penalty(0.0), 0.0), "疲労0では能力の下げ幅は0")
	_expect(is_equal_approx(service.match_penalty(100.0), rules.number("max_penalty")), "疲労100では最大の下げ幅になる")
	var stats: Dictionary = _stats(2000)
	_expect(service.penalized_stats(stats, 0.0) == stats, "疲労が低い時は能力を変えない")
	_expect(TrainingService.whole_value(service.penalized_stats(stats, 100.0)["DashSpeed"]) < 2000, "疲労が高い時は能力が下がる")


# {
#   責務: [_check_injury_statistics: 疲労が高いほど怪我が増えることを、同じ確率の試行の数で確かめます]
#   処理: [1: 確率の式の比較（高い疲労の方が高い）; 2: 種だけを変えた試行で、低い疲労と高い疲労の怪我の数を数える; 3: 高い疲労の方が多いことを確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_injury_statistics(rules: FatigueRules) -> void:
	var injury: InjuryService = InjuryService.new(rules)
	var base: float = rules.number("match_base_probability")
	_expect(injury.probability(base, 95.0, 1.0, 0.5) > injury.probability(base, 5.0, 1.0, 0.5), "高い疲労の怪我の確率は低い疲労より高い")
	var low_hits: int = 0
	var high_hits: int = 0
	for trial: int in INJURY_TRIALS:
		var state: CampaignState = CampaignState.new()
		state.seed = CAMPAIGN_SEED + trial
		state.season = 1
		state.week_index = 2
		var low: PlayerAvailabilityState = PlayerAvailabilityState.new()
		low.fatigue = 5.0
		if injury.roll(state, "p_stat", low, "match", base, 1.0, 0.5):
			low_hits += 1
		var high: PlayerAvailabilityState = PlayerAvailabilityState.new()
		high.fatigue = 95.0
		if injury.roll(state, "p_stat", high, "match", base, 1.0, 0.5):
			high_hits += 1
	_expect(high_hits > low_hits and high_hits > 0, "高い疲労の方が怪我が多い: 高%d・低%d（%d回）" % [high_hits, low_hits, INJURY_TRIALS])
	_expect(injury.probability(base, 50.0, 1.0, 1.0) < injury.probability(base, 50.0, 1.0, 0.0), "疲労耐性が高いと怪我の確率が下がる")


# {
#   責務: [_check_injury_block: 怪我中の選手は特訓の予告で拒否され、確定もできず、出場もできないことを確かめます。健康な選手は特訓でき、疲労が加わります]
#   処理: [1: 配布版のチームと課題・レシピを読み、特訓の窓口を作る（疲労の差し込み口つき）; 2: 健康な状態で予告・確定し、疲労が増えることを確かめる; 3: 別に作った状態で怪我を付け、予告の拒否・確定の拒否・出場の拒否を確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_injury_block(rules: FatigueRules) -> void:
	var tasks: TrainingTaskCatalog = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)["catalog"] as TrainingTaskCatalog
	var recipes: TrainingRecipeCatalog = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks)["catalog"] as TrainingRecipeCatalog
	var choice: Dictionary = (AiEvaluatorTeams.team_choices() as Array)[0] as Dictionary
	var campaign: CampaignService = CampaignService.new(null)
	var availability: AvailabilityService = AvailabilityService.new(rules)
	var service: TrainingService = TrainingService.new(campaign, recipes, FatigueTrainingHooks.new(rules))
	var task_ids: Array[StringName] = [&"finishing_basic"]
	var state: CampaignState = _training_state(campaign, service, choice)
	var pid: String = _first_player_id(choice)
	_expect(not pid.is_empty(), "先発の選手IDを読める")
	var healthy: TrainingPreview = service.preview(state, pid, task_ids)
	_expect(healthy.validation_errors.is_empty(), "健康な選手は特訓の予告を通る: %s" % str(healthy.validation_errors))
	_expect(availability.can_play(state, pid, LEAGUE_ID), "健康な選手は出場できる")
	var before_fatigue: float = _availability_of(state, pid).fatigue
	var committed: TrainingCommitResult = service.commit(state, healthy)
	_expect(committed.ok, "健康な選手の特訓は確定できる")
	var expected: float = PlayerAvailabilityState.clamp_fatigue(before_fatigue + healthy.fatigue_delta)
	_expect(is_equal_approx(_availability_of(state, pid).fatigue, expected), "特訓の疲労が予告どおり加わる")
	_expect(is_equal_approx(JsonValue.number((state.player_campaign_states[pid] as Dictionary)["fatigue"], -1.0), expected), "疲労の互換の項目も同じ値になる")
	var injured_state: CampaignState = _training_state(campaign, service, choice)
	var entry: Dictionary = injured_state.player_campaign_states[pid] as Dictionary
	var injured: PlayerAvailabilityState = _availability_of(injured_state, pid)
	injured.injury_id = "sprain"
	injured.injury_weeks_remaining = 2
	injured.injury_week = 0
	injured.write(entry)
	var blocked: TrainingPreview = service.preview(injured_state, pid, task_ids)
	_expect(not blocked.validation_errors.is_empty(), "怪我中の選手は特訓の予告で拒否される")
	_expect(not service.commit(injured_state, blocked).ok, "怪我中の選手は特訓を確定できない")
	_expect(not availability.can_play(injured_state, pid, LEAGUE_ID), "怪我中の選手は出場できない（ラインナップの共通の参照）")
	_expect(not availability.training_block_reason(injured_state, pid).is_empty(), "怪我中の理由が返る")


# {
#   責務: [_training_state: 配布版のチームを登録し、課題を2個持たせた試験用の状態を作ります]
#   処理: [1: 配布版のクラブIDでキャンペーンを作る; 2: チームの選手を登録する; 3: 課題 finishing_basic を2個入れる]
#   引数: [campaign: 週の進行サービス; service: 登録に使う特訓の窓口; choice: 配布版のチームの選択データ]
#   戻り値: [CampaignState: 登録済みの新しい状態]
# }
func _training_state(campaign: CampaignService, service: TrainingService, choice: Dictionary) -> CampaignState:
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, str(choice.get("id", "")), LEAGUE_ID)
	_expect(created["ok"] as bool, "試験のキャンペーンを作れる")
	var state: CampaignState = created["state"] as CampaignState
	_expect(service.register_team(state, choice) == OK, "チームの選手を登録できる")
	_grant(state, "finishing_basic", 2)
	return state


# {
#   責務: [_check_injury_save: 怪我の残り週と出場停止の保存・読込の後も値が保たれ、週の終わりで一週ずつ減ることを確かめます]
#   処理: [1: 怪我と出場停止を付けて保存して読み直す; 2: 読み直した値が同じことを確かめる; 3: 怪我を付けた週の終わりは減らさず、翌週の終わりに1減ることを確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_injury_save(rules: FatigueRules) -> void:
	var state: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_inj"])
	var availability: PlayerAvailabilityState = _availability_of(state, "p_inj")
	availability.fatigue = 42.5
	availability.injury_id = "sprain"
	availability.injury_weeks_remaining = 3
	availability.injury_week = 0
	availability.suspended_matches_by_competition = {LEAGUE_ID: 1}
	availability.suspension_weeks_by_competition = {LEAGUE_ID: 0}
	availability.write(state.player_campaign_states["p_inj"] as Dictionary)
	var reloaded: CampaignState = _round_trip(state)
	_expect(reloaded != null, "怪我の入った状態を保存して読み直せる")
	if reloaded == null:
		return
	var restored: PlayerAvailabilityState = _availability_of(reloaded, "p_inj")
	_expect(restored.injury_weeks_remaining == 3 and restored.injury_id == "sprain", "怪我の残り週と種類が読み直しで保たれる")
	_expect(is_equal_approx(restored.fatigue, 42.5) and restored.suspended_in(LEAGUE_ID) == 1, "疲労と出場停止が読み直しで保たれる")
	var campaign: CampaignService = _campaign(rules)
	state.week.played_competition_ids = [LEAGUE_ID]
	var first: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(first.ok and _availability_of(state, "p_inj").injury_weeks_remaining == 3, "怪我を付けた週の終わりは残り週を減らさない")
	_expect(_availability_of(state, "p_inj").suspended_in(LEAGUE_ID) == 1, "出場停止を付けた週（同じ大会の試合がある週）は消化しない")
	var second: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(second.ok and _availability_of(state, "p_inj").injury_weeks_remaining == 2, "翌週の終わりに怪我の残り週が1減る")
	_expect(_availability_of(state, "p_inj").suspended_in(LEAGUE_ID) == 1, "大会の試合の無い週は出場停止を消化しない")
	state.week.played_competition_ids = [LEAGUE_ID]
	var third: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(third.ok and _availability_of(state, "p_inj").suspended_in(LEAGUE_ID) == 0, "大会の試合がある翌週の終わりに出場停止が1消化される")


# {
#   責務: [_check_cards: 黄色の閾値・赤・大会ごとの独立・季の終わりの扱い・大会ごとの規則の上書きを確かめます]
#   処理: [1: 黄色5枚で1試合の出場停止と累積の消去; 2: 赤で出場停止; 3: 大会を分けた累積が混ざらないこと; 4: 消化と季の終わりの扱い; 5: 大会の規則の上書きが効くこと]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_cards(rules: FatigueRules) -> void:
	var suspension: SuspensionService = SuspensionService.new(rules)
	var availability: PlayerAvailabilityState = PlayerAvailabilityState.new()
	for index: int in 4:
		suspension.apply_card(availability, LEAGUE_ID, "YELLOW", 3)
	_expect(availability.suspended_in(LEAGUE_ID) == 0 and availability.yellow_in(LEAGUE_ID) == 4, "黄色4枚では出場停止にならない")
	suspension.apply_card(availability, LEAGUE_ID, "YELLOW", 3)
	_expect(availability.suspended_in(LEAGUE_ID) == 1 and availability.yellow_in(LEAGUE_ID) == 0, "黄色5枚で1試合の出場停止になり累積が0に戻る")
	_expect(availability.suspension_week_in(LEAGUE_ID) == 3, "出場停止の付いた週を大会ごとに記録する")
	suspension.apply_card(availability, CUP_ID, "RED", 3)
	_expect(availability.suspended_in(CUP_ID) == 1 and availability.suspended_in(LEAGUE_ID) == 1, "赤は出場停止になり、別の大会の残りと混ざらない")
	var split: PlayerAvailabilityState = PlayerAvailabilityState.new()
	for index: int in 4:
		suspension.apply_card(split, LEAGUE_ID, "YELLOW", 1)
		suspension.apply_card(split, CUP_ID, "YELLOW", 1)
	_expect(split.suspended_in(LEAGUE_ID) == 0 and split.suspended_in(CUP_ID) == 0, "大会ごとの黄色は別々に数える")
	suspension.apply_card(split, LEAGUE_ID, "YELLOW", 1)
	_expect(split.suspended_in(LEAGUE_ID) == 1 and split.suspended_in(CUP_ID) == 0, "一方の大会の閾値で他方の大会は停止しない")
	var both_played: Array[String] = [LEAGUE_ID, CUP_ID]
	suspension.tick_week(availability, 3, both_played)
	_expect(availability.suspended_in(LEAGUE_ID) == 1, "出場停止の付いた週の終わりは消化しない")
	suspension.tick_week(availability, 4, both_played)
	_expect(availability.suspended_in(LEAGUE_ID) == 0 and availability.suspended_in(CUP_ID) == 0, "翌週の終わりに出場停止が消化される")
	availability.yellow_cards_by_competition[LEAGUE_ID] = 3
	suspension.reset_for_season_end(availability)
	_expect(availability.yellow_in(LEAGUE_ID) == 0, "季の終わりに規則で黄色の累積を消す")
	var payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FatigueRules.DEFAULT_PATH))
	((payload["cards"] as Dictionary)["competitions"] as Dictionary)[CUP_ID] = {"yellow_threshold": 2}
	var custom: FatigueRules = FatigueRules.from_payload(payload)["rules"] as FatigueRules
	var custom_service: SuspensionService = SuspensionService.new(custom)
	var custom_state: PlayerAvailabilityState = PlayerAvailabilityState.new()
	custom_service.apply_card(custom_state, CUP_ID, "YELLOW", 0)
	custom_service.apply_card(custom_state, CUP_ID, "YELLOW", 0)
	_expect(custom_state.suspended_in(CUP_ID) == 1, "大会ごとの規則の閾値が効く")
	_expect(custom_state.suspended_in(LEAGUE_ID) == 0, "上書きしていない大会は既定の規則のまま")


# {
#   責務: [_check_suspension_by_competition: 出場停止の消化が大会ごとに、その大会の試合がその週にあった時だけ行われることを確かめます]
#   処理: [1: 試合の無い週と別の大会の試合では減らないことを確かめる; 2: 同じ週に受けた停止は減らさないことを確かめる; 3: 別の大会のカードが他の大会の消化を止めないことを確かめる; 4: 保存の読み直しと、0になった時の週の記録の削除を確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_suspension_by_competition(rules: FatigueRules) -> void:
	var suspension: SuspensionService = SuspensionService.new(rules)
	var availability: PlayerAvailabilityState = PlayerAvailabilityState.new()
	var league_played: Array[String] = [LEAGUE_ID]
	var cup_played: Array[String] = [CUP_ID]
	var none: Array[String] = []
	suspension.apply_card(availability, LEAGUE_ID, "RED", 1)
	suspension.apply_card(availability, LEAGUE_ID, "RED", 1)
	suspension.apply_card(availability, CUP_ID, "RED", 3)
	suspension.tick_week(availability, 4, cup_played)
	_expect(availability.suspended_in(CUP_ID) == 0 and availability.suspended_in(LEAGUE_ID) == 2, "消化していない大会の出場停止は減らない")
	suspension.tick_week(availability, 5, none)
	_expect(availability.suspended_in(LEAGUE_ID) == 2, "試合の無い週は出場停止を減らさない")
	suspension.apply_card(availability, LEAGUE_ID, "RED", 5)
	suspension.tick_week(availability, 5, league_played)
	_expect(availability.suspended_in(LEAGUE_ID) == 3, "同じ週に受けた停止は、その週の消化で減らない")
	suspension.tick_week(availability, 6, league_played)
	_expect(availability.suspended_in(LEAGUE_ID) == 2, "翌週の試合で1消化される")
	suspension.apply_card(availability, CUP_ID, "RED", 6)
	suspension.tick_week(availability, 7, league_played)
	_expect(availability.suspended_in(LEAGUE_ID) == 1 and availability.suspended_in(CUP_ID) == 1, "別の大会のカードはリーグの消化を止めない")
	var restored: PlayerAvailabilityState = PlayerAvailabilityState.from_dictionary(availability.to_dictionary(), 0.0)["state"] as PlayerAvailabilityState
	_expect(restored.suspension_week_in(CUP_ID) == 6 and restored.suspension_week_in(LEAGUE_ID) == 5, "大会ごとの出場停止の週は保存の読み直しで保たれる")
	suspension.tick_week(availability, 8, league_played)
	_expect(availability.suspended_in(LEAGUE_ID) == 0 and availability.suspension_week_in(LEAGUE_ID) == PlayerAvailabilityState.NO_WEEK, "残りが0になった大会は週の記録も外す")
	_expect(availability.suspended_in(CUP_ID) == 1, "残りが0になっていない大会は消化されない")


# {
#   責務: [_check_week_flow: 保存の前後・同じ種・入れる順の違いで、週の進行の結果が同じになり、回復は1週1回だけ効くことを確かめます]
#   処理: [1: 同じ入力の状態を2つ作り、片方は保存して読み直してから、両方を2週進める; 2: 結果の文字列が一致することを確かめる; 3: 選手の入れる順を変えても結果が同じことを確かめる; 4: 1週の回復の量を確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_week_flow(rules: FatigueRules) -> void:
	var campaign: CampaignService = _campaign(rules)
	var original: CampaignState = _busy_state(CAMPAIGN_SEED, ["p_a", "p_b"])
	var reloaded_source: CampaignState = _busy_state(CAMPAIGN_SEED, ["p_a", "p_b"])
	var reloaded: CampaignState = _round_trip(reloaded_source)
	_expect(reloaded != null, "週の進行の試験の状態を保存して読み直せる")
	if reloaded == null:
		return
	var original_week: CampaignAdvanceResult = campaign.advance_week(original)
	var reloaded_week: CampaignAdvanceResult = campaign.advance_week(reloaded)
	_expect(original_week.ok and reloaded_week.ok, "週の進行が成功する")
	var original_saved: String = TrainingService.canonical_text(CampaignSaveCodec.encode(original))
	_expect(original_saved == TrainingService.canonical_text(CampaignSaveCodec.encode(reloaded)), "保存の前後で1週の結果が同じ")
	var same_seed: CampaignState = _busy_state(CAMPAIGN_SEED, ["p_a", "p_b"])
	campaign.advance_week(same_seed)
	_expect(original_saved == TrainingService.canonical_text(CampaignSaveCodec.encode(same_seed)), "同じ種と入力で結果が同じ")
	var reversed: CampaignState = _busy_state(CAMPAIGN_SEED, ["p_b", "p_a"])
	campaign.advance_week(reversed)
	_expect(original_saved == TrainingService.canonical_text(CampaignSaveCodec.encode(reversed)), "選手の入れる順を変えても結果が同じ")
	var recovered: float = _availability_of(original, "p_a").fatigue
	_expect(absf(recovered - maxf(0.0, 33.333 - rules.number("weekly_recovery") - rules.number("weekly_recovery_ratio") * 33.333)) < 0.01, "1週の回復は1回だけ効く: %.3f" % recovered)
	var rested_value: float = _availability_of(original, "p_b").fatigue
	_expect(absf(rested_value - maxf(0.0, 20.0 - rules.number("weekly_recovery") - rules.number("weekly_recovery_ratio") * 20.0 - rules.number("rest_bonus"))) < 0.01, "休養の選手は上乗せの回復を得る: %.3f" % rested_value)
	var second: CampaignAdvanceResult = campaign.advance_week(original)
	_expect(second.ok and _availability_of(original, "p_a").fatigue >= 0.0, "2週目も進み疲労は0未満にならない")


# {
#   責務: [_check_atomic: 段階の一つが壊れた状態を見つけた時、週の進行は拒否され状態を一切変えないことを確かめます]
#   処理: [1: 一人の稼働の状態を壊した状態を作る; 2: 週の進行を行い、拒否されることを確かめる; 3: 保存の形が元と同じことを確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_atomic(rules: FatigueRules) -> void:
	var state: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_ok", "p_bad"])
	(state.player_campaign_states["p_bad"] as Dictionary)["availability"] = {"fatigue": "bad"}
	var before: String = TrainingService.canonical_text(CampaignSaveCodec.encode(state))
	var result: CampaignAdvanceResult = _campaign(rules).advance_week(state)
	_expect(not result.ok, "壊れた選手の状態があると週の進行を拒否する")
	_expect(TrainingService.canonical_text(CampaignSaveCodec.encode(state)) == before, "拒否された週の進行では状態が変わらない")


# {
#   責務: [_check_old_save: 項目の無い古い保存を既定値で読み、週を進めると新しい項目が書き込まれることを確かめます]
#   処理: [1: 疲労が #160 の fatigue だけの保存を読む（疲労はその値）; 2: 何も無い保存を読む（疲労0）; 3: 項目の不足した availability を読む; 4: 未知の項目は拒否する; 5: 週を進めて新しい項目が入り、回復が効く]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_old_save(rules: FatigueRules) -> void:
	var legacy: Dictionary = {"stats": _stats(2000), "player_type": "基本", "skills": [], "fatigue": 7}
	var legacy_read: Dictionary = PlayerAvailabilityState.read(legacy)
	_expect(legacy_read["ok"] as bool and is_equal_approx((legacy_read["state"] as PlayerAvailabilityState).fatigue, 7.0), "availabilityの無い古い保存は fatigue の値で読む")
	var bare: Dictionary = {"stats": _stats(2000), "player_type": "基本", "skills": []}
	var bare_read: Dictionary = PlayerAvailabilityState.read(bare)
	_expect(bare_read["ok"] as bool and (bare_read["state"] as PlayerAvailabilityState).fatigue == 0.0, "何も無い古い保存は疲労0で読む")
	var partial: Dictionary = PlayerAvailabilityState.from_dictionary({"fatigue": 20}, 0.0)
	_expect(partial["ok"] as bool and (partial["state"] as PlayerAvailabilityState).injury_weeks_remaining == 0, "項目の不足した availability は既定値で補う")
	_expect(not (PlayerAvailabilityState.from_dictionary({"unknown": 1}, 0.0)["ok"] as bool), "未知の項目のある availability は拒否する")
	var state: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_old"])
	(state.player_campaign_states["p_old"] as Dictionary)["fatigue"] = 7
	var campaign: CampaignService = _campaign(rules)
	var result: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(result.ok, "古い保存の状態で週を進められる")
	var entry: Dictionary = state.player_campaign_states["p_old"] as Dictionary
	_expect(entry.has(PlayerAvailabilityState.DICTIONARY_KEY), "週の進行の後に availability が書き込まれる")
	_expect(absf(JsonValue.number(entry["fatigue"], -1.0) - maxf(0.0, 7.0 - rules.number("weekly_recovery") - rules.number("weekly_recovery_ratio") * 7.0)) < 0.01, "7の疲労は1週の回復の式どおりに下がる")


# {
#   責務: [_check_match_record: 試合の記録からの反映（出場・疲労・カード・直近の出場）が一試合につき一度だけで、出来事の順に依らず、壊れていれば状態を変えないことを確かめます]
#   処理: [1: 手で作った出来事（出場・不出場・相手・カード）を公式戦の記録へ入れて反映する; 2: 出場の値を確かめる; 3: 同じ試合の再記録が拒否され値が変わらないことを確かめる; 4: 出来事の順を変えても結果が同じことを確かめる; 5: 壊れた選手がいると状態が変わらないことを確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_match_record(rules: FatigueRules) -> void:
	var tasks: TrainingTaskCatalog = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)["catalog"] as TrainingTaskCatalog
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.fixtures = [{"id": "fx_avail", "year": 1, "day": 3, "league": LEAGUE_ID, "home_id": "club_a", "away_id": "rival", "played": true}]
	var state: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_play", "p_bench"])
	state.week.official_fixture_id = "fx_avail"
	var career: PlayerCareerState = PlayerCareerState.new()
	career.player_id = "p_play"
	career.curve_id = &"early"
	career.potential = 0.5
	career.weeks_since_last_match = 5
	(state.player_campaign_states["p_play"] as Dictionary)["career"] = career.to_dictionary()
	var campaign: CampaignService = _campaign(rules)
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(tasks)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards, AvailabilityMatchService.new(rules))
	var events: Array = _match_events()
	var result: Dictionary = {"match_actions": events}
	var before: String = TrainingService.canonical_text(CampaignSaveCodec.encode(state))
	var recorded: Dictionary = matches.record_official_match(state, league, "fx_avail", result, 50.0, 50.0)
	_expect(recorded["ok"] as bool, "公式戦の記録を反映できる: " + str(recorded["error"]))
	var playing: PlayerAvailabilityState = _availability_of(state, "p_play")
	_expect(playing.fatigue > 0.0 and playing.last_match_week == 0, "出場した選手は疲労が増え直近の出場が今週になる")
	_expect(playing.yellow_in(LEAGUE_ID) == 1, "黄色カードを大会ごとに数える")
	_expect(_availability_of(state, "p_bench").fatigue == 0.0 and _availability_of(state, "p_bench").last_match_week == -1, "出場していない選手と相手の選手は変わらない")
	# 相手チームが同じ選手IDを持つ出来事は、疲労・カード・直近の出場のどれにも数えません（自クラブの出来事だけを使う）。
	var opponent_only: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_play", "p_bench"])
	opponent_only.week.official_fixture_id = "fx_avail"
	var rival_events: Array = [
		{"event_type": "stamina", "player_id": "p_bench", "team_id": "rival", "metadata": {"distance": FULL_DISTANCE, "stamina_ratio": 0.5, "minutes": 90.0, "quality": 1.0}},
		{"event_type": "card", "player_id": "p_bench", "team_id": "rival", "metadata": {"card": "YELLOW"}},
	]
	var opponent_matches: CampaignMatchService = CampaignMatchService.new(_campaign(rules), MatchTaskRewardService.new(tasks), AvailabilityMatchService.new(rules))
	_expect((opponent_matches.record_official_match(opponent_only, league, "fx_avail", {"match_actions": rival_events}, 50.0, 50.0))["ok"] as bool, "相手の出来事だけの試合も記録できる")
	var opponent_bench: PlayerAvailabilityState = _availability_of(opponent_only, "p_bench")
	_expect(opponent_bench.fatigue == 0.0 and opponent_bench.last_match_week == -1 and opponent_bench.yellow_in(LEAGUE_ID) == 0, "相手チームの同じ選手IDは疲労・カード・直近の出場に数えない")
	# 分数が0の体力の出来事は出場に数えません（疲労も直近の出場も変えない）。
	var zero_minutes: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_bench"])
	zero_minutes.week.official_fixture_id = "fx_avail"
	var zero_events: Array = [{"event_type": "stamina", "player_id": "p_bench", "team_id": "club_a", "metadata": {"distance": FULL_DISTANCE, "stamina_ratio": 1.0, "minutes": 0.0, "quality": 1.0}}]
	_expect((opponent_matches.record_official_match(zero_minutes, league, "fx_avail", {"match_actions": zero_events}, 50.0, 50.0))["ok"] as bool, "分数0の記録も反映できる")
	_expect(_availability_of(zero_minutes, "p_bench").last_match_week == -1 and _availability_of(zero_minutes, "p_bench").fatigue == 0.0, "分数0の体力の出来事は出場に数えない")
	# 結果に試合IDと両チームのIDがあれば、リーグの試合と一致する時だけ記録します（違えば何も変えない）。
	var mismatched: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_play", "p_bench"])
	mismatched.week.official_fixture_id = "fx_avail"
	var before_mismatch: String = TrainingService.canonical_text(CampaignSaveCodec.encode(mismatched))
	var wrong_result: Dictionary = {"match_actions": events, "fixture_id": "fx_avail", "home_id": "club_a", "away_id": "other"}
	_expect(not (matches.record_official_match(mismatched, league, "fx_avail", wrong_result, 50.0, 50.0)["ok"] as bool), "結果の相手チームIDが試合と違えば記録しない")
	_expect(TrainingService.canonical_text(CampaignSaveCodec.encode(mismatched)) == before_mismatch, "試合の不一致では状態を変えない")
	var matching_result: Dictionary = {"match_actions": events, "fixture_id": "fx_avail", "home_id": "club_a", "away_id": "rival"}
	_expect((matches.record_official_match(mismatched, league, "fx_avail", matching_result, 50.0, 50.0))["ok"] as bool, "試合IDと両チームIDが一致する結果は記録できる")
	var career_after: PlayerCareerState = PlayerCareerState.from_dictionary("p_play", (state.player_campaign_states["p_play"] as Dictionary)["career"])["career"] as PlayerCareerState
	_expect(career_after.weeks_since_last_match == 0, "出場した選手の活動の空白が0になる（#161へ接続）")
	var after_first: String = _availability_text(state)
	var again: Dictionary = matches.record_official_match(state, league, "fx_avail", result, 50.0, 50.0)
	_expect(not (again["ok"] as bool), "同じ試合の記録は二度反映されない")
	_expect(_availability_text(state) == after_first, "二度目の記録で状態が変わらない")
	var reversed: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_bench", "p_play"])
	reversed.week.official_fixture_id = "fx_avail"
	(reversed.player_campaign_states["p_play"] as Dictionary)["career"] = career.to_dictionary()
	var reversed_events: Array = events.duplicate()
	reversed_events.reverse()
	var reversed_matches: CampaignMatchService = CampaignMatchService.new(_campaign(rules), MatchTaskRewardService.new(tasks), AvailabilityMatchService.new(rules))
	reversed_matches.record_official_match(reversed, league, "fx_avail", {"match_actions": reversed_events}, 50.0, 50.0)
	_expect(_availability_text(reversed) == after_first, "出来事の順を変えても稼働の結果が同じ")
	var broken: CampaignState = _bare_state(CAMPAIGN_SEED, ["p_play"])
	broken.week.official_fixture_id = "fx_avail"
	(broken.player_campaign_states["p_play"] as Dictionary)["availability"] = {"fatigue": "bad"}
	var broken_before: String = TrainingService.canonical_text(CampaignSaveCodec.encode(broken))
	var broken_result: Dictionary = CampaignMatchService.new(_campaign(rules), MatchTaskRewardService.new(tasks), AvailabilityMatchService.new(rules)).record_official_match(broken, league, "fx_avail", {"match_actions": events}, 50.0, 50.0)
	_expect(not (broken_result["ok"] as bool), "壊れた選手の状態があると記録を拒否する")
	_expect(TrainingService.canonical_text(CampaignSaveCodec.encode(broken)) == broken_before, "拒否された記録では状態も完了の印も変わらない")
	_expect(before != after_first, "記録で状態が変わる")


# {
#   責務: [_check_penalty_and_team: 疲労による能力の下げを試合へ渡す複製にだけ反映し、保存している能力は変えないことを確かめます]
#   処理: [1: 配布版の先発の選手を登録し疲労を100にする; 2: 試合用のチームを作り、能力が下がること（最大体力を含む）を確かめる; 3: 保存の能力が変わらないことを確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_penalty_and_team(rules: FatigueRules) -> void:
	var tasks: TrainingTaskCatalog = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)["catalog"] as TrainingTaskCatalog
	var recipes: TrainingRecipeCatalog = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks)["catalog"] as TrainingRecipeCatalog
	var choice: Dictionary = (AiEvaluatorTeams.team_choices() as Array)[0] as Dictionary
	var campaign: CampaignService = CampaignService.new(null)
	var service: TrainingService = TrainingService.new(campaign, recipes, FatigueTrainingHooks.new(rules))
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, str(choice.get("id", "")), LEAGUE_ID)
	var state: CampaignState = created["state"] as CampaignState
	service.register_team(state, choice)
	var pid: String = _first_player_id(choice)
	var availability: AvailabilityService = AvailabilityService.new(rules)
	var stats_before: String = TrainingService.canonical_text((state.player_campaign_states[pid] as Dictionary)["stats"])
	var choice_before: String = TrainingService.canonical_text(choice)
	var normal: Dictionary = availability.build_match_team(state, choice, service)
	var tired: PlayerAvailabilityState = _availability_of(state, pid)
	tired.fatigue = 100.0
	tired.write(state.player_campaign_states[pid] as Dictionary)
	var penalized: Dictionary = availability.build_match_team(state, choice, service)
	var normal_max: int = _raw_value(normal, "MaxStamina")
	var tired_max: int = _raw_value(penalized, "MaxStamina")
	_expect(tired_max < normal_max, "疲労の高い選手は試合用の最大体力が下がる: %d→%d" % [normal_max, tired_max])
	_expect(TrainingService.canonical_text((state.player_campaign_states[pid] as Dictionary)["stats"]) == stats_before, "保存している能力は変わらない")
	_expect(TrainingService.canonical_text(choice) == choice_before, "元のチームデータは書き換えない")


# {
#   責務: [_match_raw: チームデータの中の選手IDの記録から、正準名の生の値を読みます（試験用）]
#   処理: [1: 先発と控えの記録を順に見る; 2: 選手IDが一致する記録の正準名の値を返す]
#   引数: [team: チームデータ; pid: 選手ID; key: 正準名の能力キー]
#   戻り値: [Variant: 生の値（見つからなければ null）]
# }
func _match_raw(team: Dictionary, pid: String, key: String) -> Variant:
	for list_key: String in ["starters", "bench"]:
		for record: Variant in team.get(list_key, []) as Array:
			var raw: Dictionary = (record as Dictionary).get("raw", {}) as Dictionary
			var canonical: Dictionary = TeamPayloadDecoder.canonical_keys(raw, true)
			if str(canonical.get("ID", "")) == pid:
				return canonical.get(key)
	return null


# {
#   責務: [_check_match_team_shape_with_fatigue: 疲労の下げ幅を掛ける時も、形が不正な選手は0を渡さず元のチームデータの値で渡すことを確かめます]
#   処理: [1: 能力を文字列にし疲労を高くした選手の状態を作る; 2: 疲労で下げた試合用のチームを作る; 3: その選手の値が元のチームデータと同じか確かめる]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_match_team_shape_with_fatigue(rules: FatigueRules) -> void:
	var tasks: TrainingTaskCatalog = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)["catalog"] as TrainingTaskCatalog
	var recipes: TrainingRecipeCatalog = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks)["catalog"] as TrainingRecipeCatalog
	var choice: Dictionary = (AiEvaluatorTeams.team_choices() as Array)[0] as Dictionary
	var campaign: CampaignService = CampaignService.new(null)
	var service: TrainingService = TrainingService.new(campaign, recipes, FatigueTrainingHooks.new(rules))
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, str(choice.get("id", "")), LEAGUE_ID)
	var state: CampaignState = created["state"] as CampaignState
	service.register_team(state, choice)
	var pid: String = _first_player_id(choice)
	((state.player_campaign_states[pid] as Dictionary)["stats"] as Dictionary)["Mental"] = "abc"
	var tired: PlayerAvailabilityState = _availability_of(state, pid)
	tired.fatigue = 90.0
	tired.write(state.player_campaign_states[pid] as Dictionary)
	var original: Variant = _match_raw(choice, pid, "Mental")
	var built: Dictionary = AvailabilityService.new(rules).build_match_team(state, choice, service)
	var same_value: bool = str(_match_raw(built, pid, "Mental")) == str(original)
	_expect(original != null and same_value, "疲労で下げる時も、能力が数でない選手は0を渡さず元の値で渡す")


# {
#   責務: [_check_hook_chain: 伸びしろの差し込み口と疲労の差し込みを一つにまとめて使えることを確かめます]
#   処理: [1: 伸びしろの倍率が委ねた差し込み口から返る; 2: 疲労の加算が稼働の状態と互換の項目の両方に入る]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_hook_chain(rules: FatigueRules) -> void:
	var hooks: FatigueTrainingHooks = FatigueTrainingHooks.new(rules, FixedGrowth.new())
	_expect(is_equal_approx(hooks.growth_multiplier("p_x", "DashSpeed"), 1.5), "伸びしろの倍率は委ねた差し込み口の値になる")
	var entry: Dictionary = {"stats": _stats(2000), "player_type": "基本", "skills": [], "fatigue": 10}
	_expect(hooks.apply_fatigue(entry, 6) == OK, "疲労の加算が成功する")
	var availability: PlayerAvailabilityState = _availability_of_entry(entry)
	_expect(is_equal_approx(availability.fatigue, 16.0) and is_equal_approx(JsonValue.number(entry["fatigue"], -1.0), 16.0), "疲労の加算は稼働の状態と互換の項目の両方に入る")
	var broken: Dictionary = {"stats": _stats(2000), "player_type": "基本", "skills": [], "availability": {"fatigue": "bad"}}
	_expect(hooks.apply_fatigue(broken, 6) == ERR_INVALID_DATA, "壊れた稼働の状態は加算を拒否する")


# {
#   責務: [_campaign: 試験用の週の進行サービスを、配布版の段階（availability・fatigue_recovery）つきで作ります]
#   処理: [1: 段階の部品を作る; 2: 日程なしの週の進行サービスを作る]
#   引数: [rules: 検証済みの係数]
#   戻り値: [CampaignService: 試験用の週の進行サービス]
# }
func _campaign(rules: FatigueRules) -> CampaignService:
	var phases: Dictionary = {&"availability": AvailabilityWeekPhase.new(rules), &"fatigue_recovery": FatigueWeekPhase.new(rules)}
	return CampaignService.new(null, phases)


# {
#   責務: [_bare_state: 能力だけを持つ選手の試験用の状態を作ります（チームデータを使わない）]
#   処理: [1: 状態の基本の値を入れる; 2: 各選手に能力2500・型・技・疲労0の辞書を入れる]
#   引数: [seed: 乱数の基になる値; player_ids: 選手IDの一覧]
#   戻り値: [CampaignState: 試験用の状態]
# }
func _bare_state(seed_value: int, player_ids: Array) -> CampaignState:
	var state: CampaignState = CampaignState.new()
	state.campaign_id = CAMPAIGN_ID
	state.seed = seed_value
	state.season = 1
	state.week_index = 0
	state.club_id = "club_a"
	state.competition_state_id = LEAGUE_ID
	for player_id: Variant in player_ids:
		state.player_campaign_states[str(player_id)] = {"stats": _stats(2500), "player_type": "基本", "skills": [], "fatigue": 0}
	return state


# {
#   責務: [_busy_state: 疲労と怪我と出場停止のある試験用の状態を作ります（週の進行の試験に使う）]
#   処理: [1: 試験用の状態を作る; 2: p_a に疲労33.333、p_b に疲労20と休養を入れる; 3: p_a に怪我と出場停止を付けて書き戻す]
#   引数: [seed_value: 乱数の基になる値; player_ids: 選手IDの一覧（p_a と p_b を含む）]
#   戻り値: [CampaignState: 試験用の状態]
# }
func _busy_state(seed_value: int, player_ids: Array) -> CampaignState:
	var state: CampaignState = _bare_state(seed_value, player_ids)
	var first: PlayerAvailabilityState = _availability_of(state, "p_a")
	first.fatigue = 33.333
	first.injury_id = "strain"
	first.injury_weeks_remaining = 2
	first.injury_week = -1
	first.suspended_matches_by_competition = {LEAGUE_ID: 1}
	first.suspension_weeks_by_competition = {LEAGUE_ID: -1}
	first.write(state.player_campaign_states["p_a"] as Dictionary)
	var second: PlayerAvailabilityState = _availability_of(state, "p_b")
	second.fatigue = 20.0
	second.write(state.player_campaign_states["p_b"] as Dictionary)
	state.week.rested_player_ids = ["p_b"]
	return state


# {
#   責務: [_round_trip: 状態を保存の辞書にしてJSONで書き、読み直します]
#   処理: [1: 保存の辞書を作る; 2: JSONの文字列にして解析し直す; 3: 読み直す]
#   引数: [state: 保存する状態]
#   戻り値: [CampaignState: 読み直した状態（失敗時はnull）]
# }
func _round_trip(state: CampaignState) -> CampaignState:
	var text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(text))
	if not (decoded["ok"] as bool):
		return null
	return decoded["state"] as CampaignState


# {
#   責務: [_availability_of: 選手の稼働の状態を取り出します（読めなければ既定値）]
#   処理: [1: 選手の辞書を読む; 2: 失敗なら既定の状態を返す]
#   引数: [state: キャンペーンの状態; player_id: 選手ID]
#   戻り値: [PlayerAvailabilityState: 稼働の状態]
# }
func _availability_of(state: CampaignState, player_id: String) -> PlayerAvailabilityState:
	return _availability_of_entry(state.player_campaign_states[player_id] as Dictionary)


# {
#   責務: [_availability_of_entry: 選手の辞書から稼働の状態を取り出します（読めなければ既定値）]
#   処理: [1: 稼働の状態を読む; 2: 成功なら状態を返す; 3: 失敗なら既定の状態を返す]
#   引数: [entry: 選手の辞書]
#   戻り値: [PlayerAvailabilityState: 稼働の状態]
# }
func _availability_of_entry(entry: Dictionary) -> PlayerAvailabilityState:
	var parsed: Dictionary = PlayerAvailabilityState.read(entry)
	if parsed["ok"] as bool:
		return parsed["state"] as PlayerAvailabilityState
	return PlayerAvailabilityState.new()


# {
#   責務: [_availability_text: 全選手の稼働の状態を、順序の決まった文字列にします（比較用）]
#   処理: [1: 選手IDごとに稼働の状態の辞書を集める; 2: 順序の決まった文字列にする]
#   引数: [state: キャンペーンの状態]
#   戻り値: [String: 稼働の状態の比較用の文字列]
# }
func _availability_text(state: CampaignState) -> String:
	var parts: Dictionary = {}
	for key: Variant in state.player_campaign_states.keys():
		parts[str(key)] = _availability_of(state, str(key)).to_dictionary()
	return TrainingService.canonical_text(parts)


# {
#   責務: [_match_events: 試験用の試合の記録（出場・不出場・相手・黄色カード）を作ります]
#   処理: [1: 出場の体力の記録（走行距離あり）を作る; 2: 不出場の体力の記録（0）と相手の体力の記録を作る; 3: 黄色カードを作る]
#   引数: []
#   戻り値: [Array: match_actions と同じ形の出来事の辞書の一覧]
# }
func _match_events() -> Array:
	return [
		{"event_type": "stamina", "player_id": "p_play", "team_id": "club_a", "metadata": {"distance": FULL_DISTANCE, "stamina_ratio": 0.6, "quality": 1.0}},
		{"event_type": "stamina", "player_id": "p_bench", "team_id": "club_a", "metadata": {"distance": 0.0, "stamina_ratio": 1.0, "quality": 0.0}},
		{"event_type": "stamina", "player_id": "rival_1", "team_id": "rival", "metadata": {"distance": FULL_DISTANCE, "stamina_ratio": 0.5, "quality": 1.0}},
		{"event_type": "card", "player_id": "p_play", "team_id": "club_a", "metadata": {"card": "YELLOW"}},
	]


# {
#   責務: [_stats: 全ての能力キーに同じ値を入れた辞書を作ります]
#   処理: [1: 能力キーの一覧を読む; 2: 各キーへ値を入れる]
#   引数: [value: 入れる値]
#   戻り値: [Dictionary: 能力キーから整数の辞書]
# }
func _stats(value: int) -> Dictionary:
	var stats: Dictionary = {}
	for key: Variant in TeamContract.values()["stat_keys"] as Array:
		stats[str(key)] = value
	return stats


# {
#   責務: [_raw_value: 試合用のチームデータの先発の一人目の生の値を整数で返します]
#   処理: [1: 先発の一人目の生の値を読む; 2: 整数にして返す]
#   引数: [team: 試合用のチームデータ; key: 能力キー]
#   戻り値: [int: 生の値（無ければ0）]
# }
func _raw_value(team: Dictionary, key: String) -> int:
	var record: Dictionary = (team["starters"] as Array)[0] as Dictionary
	var raw: Dictionary = record["raw"] as Dictionary
	return TrainingService.whole_value(raw.get(key, 0))


# {
#   責務: [_first_player_id: チームの先発の一人目の選手IDを読みます]
#   処理: [1: 先発の一人目を選手の定義へ読む; 2: 選手IDを返す]
#   引数: [choice: チームの選択データ]
#   戻り値: [String: 選手ID（無ければ空）]
# }
func _first_player_id(choice: Dictionary) -> String:
	var record: Dictionary = (choice["starters"] as Array)[0] as Dictionary
	var definition: PlayerDefinition = TeamPayloadDecoder.decode_record(record, 0.5)
	return str(definition.raw.get("ID", ""))


# {
#   責務: [_grant: 在庫と由来のtokenへ課題を加えます]
#   処理: [1: 個数の分だけtokenを作って積む; 2: 在庫の個数を増やす]
#   引数: [state: キャンペーンの状態; task_id: 課題ID; count: 加える個数]
#   戻り値: [void]
#   副作用: [state の training_tokens と training_inventory を増やします]
# }
func _grant(state: CampaignState, task_id: String, count: int) -> void:
	var key: StringName = StringName(task_id)
	for index: int in count:
		var token: TrainingTaskToken = TrainingTaskToken.new()
		token.task_id = key
		token.category = &"finishing"
		token.source_player_id = "1"
		token.source_event_type = &"shot"
		token.source_match_id = "fx_test"
		token.rarity = 1
		token.earned_week = 0
		state.training_tokens.append(token)
	state.training_inventory[key] = (state.training_inventory.get(key, 0) as int) + count


# {
#   責務: [_expect: 条件を数え、満たされなければ失敗を記録して理由を出します]
#   処理: [1: 検査の数を増やす; 2: 条件が偽なら失敗の数を増やして理由を出す]
#   引数: [condition: 満たすべき条件; message: 条件の説明]
#   戻り値: [void]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAILED: " + message)
