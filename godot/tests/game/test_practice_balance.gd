extends SceneTree

# {
#   責務: [test_practice_balance: 練習試合・疲労・怪我の釣り合いを、CampaignService.advance_week を実際に呼んで12週分測り、係数の候補ごとに表を出します（#168）]
#   フィールド: [WEEKS: 測る週の数; SEEDS_DEFAULT・SAMPLES_DEFAULT: 種の数と、相手ごとに実際に計算する試合の数; OFFICIAL_WEEKS: 公式戦のある週; SCENARIOS_DEFAULT: 比べる進み方; CANDIDATES: 疲労と怪我の係数の候補]
#   副作用: [ファイルを書きません。標準出力に表を出し、完了の印と終了コードを出します]
#   補足: [試合の計算は高価なので、相手・時間・先発の組ごとに SAMPLES 試合だけ実際に計算して記録を保存し、12週の進行ではその記録を使い回します（試合IDと週だけ付け直す）。試合の記録は疲労の係数に依らないため、候補を替えても計算し直しません。週の進行は CampaignStandardPhases の標準の組を使います]
# }
const CAMPAIGN_ID: String = "camp_practice_balance"
const CAMPAIGN_SEED: int = 770011
const LEAGUE_NAME: String = "league_main"
const WEEKS: int = 12
const SEEDS_DEFAULT: int = 20
const SAMPLES_DEFAULT: int = 2
const TIER: int = 2
const RIVALS_MAX: int = 3
const OFFICIAL_WEEKS: Array[int] = [0, 1, 3, 4, 6, 7, 9, 10]
const SCENARIOS_DEFAULT: Array[String] = ["none", "weak_diverse", "weak_same", "same_tier", "strong", "fatigue_fixed", "fatigue_rest3", "training_weekly"]
const PRACTICE_SCENARIOS: Array[String] = ["weak_diverse", "weak_same", "same_tier", "strong"]
const RECENT_WINDOW: int = 4
const HIGH_FATIGUE: float = 95.0
# 係数の候補。上書きする項目だけを書きます（fatigue・injury の項目名）。
const CANDIDATES: Array = [
	{"name": "final", "match_base_gain": 22.0, "weekly_recovery": 4.0, "weekly_recovery_ratio": 0.25, "rest_bonus": 8.0, "match_base_probability": 0.003, "fatigue_weight": 0.05, "load_weight": 0.01},
]

var _assertions: int = 0
var _failures: int = 0
var _seeds: int = SEEDS_DEFAULT
var _samples: int = SAMPLES_DEFAULT
var _scenarios: Array[String] = []
var _candidates: Array = []


# {
#   責務: [_initialize: 本体を一度遅らせて実行します]
#   処理: [1: _run を呼び出し側の後で実行する]
#   引数: []
#   戻り値: [void: 何も返しません]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 係数とチームを読み、候補ごとに進み方を種の数だけ実行して表と完了の印を出します]
#   処理: [1: 係数・チーム・候補の選択を読む; 2: 相手の候補と記録の保存先を作る; 3: 候補ごとに、係数を作り直して進み方を回し、表を出す; 4: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_read_options()
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 2, "2チーム以上が必要です: %d" % teams.size())
	var env: Dictionary = _load_env()
	_expect(not env.is_empty(), "係数と課題カタログを読める")
	var loaded: Dictionary = PracticeMatchRules.load_from_path(PracticeMatchRules.DEFAULT_PATH)
	_expect(loaded.get("ok", false) as bool, "練習試合の係数を読める")
	if teams.size() >= 2 and not env.is_empty() and (loaded.get("ok", false) as bool):
		var ctx: Dictionary = _context(teams, env, loaded["rules"] as PracticeMatchRules)
		if not ctx.is_empty():
			for candidate: Variant in _candidates:
				_compare_candidate(ctx, candidate as Dictionary)
	print("KADOCALCIO_PRACTICE_BALANCE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_read_options: 利用者の指定（--seeds・--samples・--scenarios・--candidates）を読み、既定の値と差し替えます]
#   処理: [1: 既定の値を入れる; 2: 利用者の引数を読む（不正な値は既定のまま）; 3: 候補は名前で選び、無ければ無視する]
#   引数: []
#   戻り値: [void: 読んだ値を変数へ入れます]
#   補足: [引数は「--」の後に渡します（例: -- --seeds=3 --samples=1 --scenarios=strong）]
# }
func _read_options() -> void:
	_seeds = SEEDS_DEFAULT
	_samples = SAMPLES_DEFAULT
	_scenarios = SCENARIOS_DEFAULT.duplicate()
	_candidates = CANDIDATES.duplicate()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--seeds="):
			var value: int = argument.substr(8).to_int()
			if value >= 1:
				_seeds = value
		elif argument.begins_with("--samples="):
			var count: int = argument.substr(10).to_int()
			if count >= 1:
				_samples = count
		elif argument.begins_with("--scenarios="):
			var chosen: Array[String] = []
			for name: String in argument.substr(12).split(","):
				if SCENARIOS_DEFAULT.has(name) and not chosen.has(name):
					chosen.append(name)
			if not chosen.is_empty():
				_scenarios = chosen
		elif argument.begins_with("--candidates="):
			var picked: Array = []
			for candidate: Variant in CANDIDATES:
				if argument.substr(13).split(",").has(str((candidate as Dictionary)["name"])):
					picked.append(candidate)
			if not picked.is_empty():
				_candidates = picked


# {
#   責務: [_context: 全チームの選択データ・相手の候補・係数・試合の記録の保存先を一つの文脈にまとめます]
#   処理: [1: 各チームを範囲つきの選択データにする; 2: 先頭のチームを自クラブにし、残りの強さを出す; 3: 最弱・自クラブに最も近い・最強の順に重複を除いて相手の候補（最大3）を作る; 4: 記録の保存先と係数を入れる]
#   引数: [teams: 配布版のチームの選択データ; env: 係数の一式; rules: 練習試合の係数]
#   戻り値: [Dictionary: choices・club_id・rivals・strength_of・env・rules・overall_max・cache・sims。相手が一つも無い時は空]
# }
func _context(teams: Array, env: Dictionary, rules: PracticeMatchRules) -> Dictionary:
	var choices: Dictionary = {}
	for item: Variant in teams:
		var raw: Dictionary = item as Dictionary
		var team_id: String = str(raw.get("id", ""))
		choices[team_id] = TransferPlayerIds.scope_choice(team_id, raw)
	var club_id: String = str((teams[0] as Dictionary).get("id", ""))
	var overall_max: float = (env["transfer_rules"] as TransferRules).overall_max
	var fatigue_service: FatigueService = FatigueService.new(env["fatigue"] as FatigueRules)
	var strength_of: Dictionary = {}
	for team_id: Variant in choices.keys():
		strength_of[str(team_id)] = PracticeTeamStrength.of_starters((choices[str(team_id)] as Dictionary)["starters"] as Array, {}, fatigue_service, overall_max)
	var own: float = strength_of[club_id] as float
	var pool: Array[String] = []
	for team_id: Variant in choices.keys():
		if str(team_id) != club_id:
			pool.append(str(team_id))
	if pool.is_empty():
		_expect(false, "相手のチームが一つもありません")
		return {}
	pool.sort_custom(func(a: String, b: String) -> bool: return (strength_of[a] as float) < (strength_of[b] as float) or ((strength_of[a] as float) == (strength_of[b] as float) and a < b))
	var nearest: String = pool[0]
	for team_id: String in pool:
		if absf((strength_of[team_id] as float) - own) < absf((strength_of[nearest] as float) - own):
			nearest = team_id
	var rivals: Array[String] = []
	for candidate: String in [pool[0], nearest, pool[pool.size() - 1]]:
		if not rivals.has(candidate) and rivals.size() < RIVALS_MAX:
			rivals.append(candidate)
	return {"choices": choices, "club_id": club_id, "rivals": rivals, "strength_of": strength_of, "env": env, "rules": rules, "overall_max": overall_max, "cache": {}, "sims": 0}


# {
#   責務: [_compare_candidate: 一つの係数の候補で、全ての進み方を種の数だけ回して表に出します]
#   処理: [1: 候補の係数を作り、文脈の係数を差し替える; 2: 進み方ごとに種を回して集計する; 3: 表を一行ずつ出し、公式戦の週に練習試合が出ないことを確かめる]
#   引数: [ctx: _context の文脈; candidate: 係数の候補（name と上書きする項目）]
#   戻り値: [void: 表を出し、_expectで記録します]
# }
func _compare_candidate(ctx: Dictionary, candidate: Dictionary) -> void:
	var env: Dictionary = (ctx["env"] as Dictionary).duplicate()
	var fatigue: FatigueRules = _fatigue_for(candidate)
	_expect(fatigue != null, "係数の候補を作れる: %s" % str(candidate.get("name", "")))
	if fatigue == null:
		return
	env["fatigue"] = fatigue
	ctx["env"] = env
	print("== 候補 %s（%s）" % [str(candidate.get("name", "")), _describe(candidate)])
	for scenario: String in _scenarios:
		var summary: Dictionary = _evaluate(ctx, scenario)
		_expect((summary["failed"] as int) == 0, "%s: 12週を進められる（失敗 %d 件）" % [scenario, (summary["failed"] as int)])
		_expect((summary["offer_violations"] as float) == 0.0, "%s: 公式戦のある週に練習試合の候補が出ない" % scenario)
		_print_row(scenario, summary)


# {
#   責務: [_evaluate: 一つの進み方を種の数だけ回し、種ごとの結果を一つの要約にまとめます]
#   処理: [1: 種ごとに _run_one を呼ぶ; 2: 課題・疲労・怪我・高い疲労の割合を足す; 3: 怪我は種ごとの値を残して平均と標準誤差を出せるようにする]
#   引数: [ctx: _context の文脈; scenario: 進み方の名前]
#   戻り値: [Dictionary: 種の合計と、種ごとの怪我（injury_list）・failed・offer_violations を含む要約]
# }
func _evaluate(ctx: Dictionary, scenario: String) -> Dictionary:
	var summary: Dictionary = {"seeds": _seeds, "failed": 0, "official": 0.0, "practice": 0.0, "practice_matches": 0.0, "kinds": {}, "mean": [], "max": [], "high": 0.0, "cells": 0.0, "rest_after": 0.0, "rest_n": 0.0, "play_after": 0.0, "play_n": 0.0, "injury_list": [], "offer_violations": 0.0, "expected": 0.0}
	for week: int in WEEKS:
		(summary["mean"] as Array).append(0.0)
		(summary["max"] as Array).append(0.0)
	for seed_index: int in _seeds:
		var one: Dictionary = _run_one(ctx, CAMPAIGN_SEED + seed_index * 7919, scenario, seed_index)
		if not (one.get("ok", false) as bool):
			summary["failed"] = (summary["failed"] as int) + 1
			continue
		for key: String in ["official", "practice", "practice_matches", "high", "cells", "rest_after", "rest_n", "play_after", "play_n", "offer_violations", "expected"]:
			summary[key] = (summary[key] as float) + (one[key] as float)
		(summary["injury_list"] as Array).append(one["injuries"])
		var kinds: Dictionary = summary["kinds"] as Dictionary
		for key: Variant in one["kinds"]:
			kinds[key] = (kinds.get(key, 0.0) as float) + (one["kinds"][key] as float)
		for week: int in WEEKS:
			(summary["mean"] as Array)[week] = ((summary["mean"] as Array)[week] as float) + ((one["mean"] as Array)[week] as float)
			(summary["max"] as Array)[week] = ((summary["max"] as Array)[week] as float) + ((one["max"] as Array)[week] as float)
	return summary


# {
#   責務: [_print_row: 一つの進み方の要約を、種の平均と怪我の平均・標準誤差つきで一行ずつ表示します]
#   処理: [1: 種の数で割って平均を作る; 2: 怪我の平均と標準誤差を出す; 3: 課題の内訳・疲労の週ごとの平均・最大を並べる; 4: 高い疲労（95以上）の割合と、休んだ後・出た後の平均を出す]
#   引数: [scenario: 進み方の名前; summary: _evaluate の要約]
#   戻り値: [void: 標準出力に表示します]
# }
func _print_row(scenario: String, summary: Dictionary) -> void:
	var count: float = maxf(1.0, float((summary["seeds"] as int) - (summary["failed"] as int)))
	var injuries: Array = summary["injury_list"] as Array
	var injury_mean: float = _mean_of(injuries)
	var injury_se: float = _se_of(injuries)
	var kinds: Dictionary = summary["kinds"] as Dictionary
	var keys: Array = kinds.keys()
	keys.sort()
	var parts: Array[String] = []
	for key: Variant in keys:
		parts.append("%s=%.2f" % [str(key), (kinds[key] as float) / count])
	print("[%s] 種%d / 公式の課題 %.2f / 練習の課題 %.2f（練習%.2f試合）/ 合計 %.2f / 怪我 %.2f±%.2f件（期待値 %.2f）/ 高い疲労の割合 %.1f%%" % [scenario, int(count), (summary["official"] as float) / count, (summary["practice"] as float) / count, (summary["practice_matches"] as float) / count, ((summary["official"] as float) + (summary["practice"] as float)) / count, injury_mean, injury_se, (summary["expected"] as float) / count, 100.0 * (summary["high"] as float) / maxf(1.0, summary["cells"] as float)])
	var means: Array[String] = []
	var maxes: Array[String] = []
	var tail: float = 0.0
	for week: int in WEEKS:
		var value: float = ((summary["mean"] as Array)[week] as float) / count
		means.append("%.1f" % value)
		maxes.append("%.1f" % (((summary["max"] as Array)[week] as float) / count))
		if week >= 6:
			tail += value
	print("  疲労の平均（週0〜11）: " + ", ".join(means) + "  / 週6〜11の平均 %.1f" % (tail / 6.0))
	print("  疲労の最大（週0〜11）: " + ", ".join(maxes))
	if (summary["rest_n"] as float) > 0.0:
		print("  休んだ週の後の疲労の平均 %.1f / 出た週の後の平均 %.1f" % [(summary["rest_after"] as float) / (summary["rest_n"] as float), (summary["play_after"] as float) / maxf(1.0, summary["play_n"] as float)])


# {
#   責務: [_run_one: 一つの種で一つの進み方を12週分、実際の advance_week を呼んで進め、集計を返します]
#   処理: [1: 標準の段階の組つきのキャンペーンと公式戦の日程を作る; 2: 各週に、練習試合の進み方なら練習を選び、公式戦があれば記録を使い回して反映する; 3: 特訓の進み方なら先発に特訓の疲労を足す; 4: advance_week で次の週へ進め、疲労・怪我・高い疲労を数える]
#   引数: [ctx: _context の文脈; campaign_seed: 種; scenario: 進み方の名前; seed_index: 種の番号（記録の選び方に使う）]
#   戻り値: [Dictionary: ok・official・practice・practice_matches・injuries・kinds・mean・max・high・cells・rest_after・rest_n・play_after・play_n・offer_violations]
#   補足: [fatigue_ で始まる進み方は公式戦を毎週行い、練習試合は行いません。fatigue_rest3 は先発を3組に分け、週ごとに一組（先発の3分の1）を控えと入れ替えて休ませます。training_weekly は毎週、先発に特訓の疲労（レシピの平均）を足します]
# }
func _run_one(ctx: Dictionary, campaign_seed: int, scenario: String, seed_index: int) -> Dictionary:
	var choices: Dictionary = ctx["choices"] as Dictionary
	var club_id: String = str(ctx["club_id"])
	var rivals: Array[String] = []
	rivals.assign(ctx["rivals"] as Array)
	var strength_of: Dictionary = ctx["strength_of"] as Dictionary
	var env: Dictionary = ctx["env"] as Dictionary
	var rules: PracticeMatchRules = ctx["rules"] as PracticeMatchRules
	var fatigue_mode: bool = scenario.begins_with("fatigue_")
	var practice_mode: bool = PRACTICE_SCENARIOS.has(scenario)
	var rest_mode: bool = scenario == "fatigue_rest3"
	var out: Dictionary = {"ok": false, "official": 0.0, "practice": 0.0, "practice_matches": 0.0, "injuries": 0.0, "kinds": {}, "mean": [], "max": [], "high": 0.0, "cells": 0.0, "rest_after": 0.0, "rest_n": 0.0, "play_after": 0.0, "play_n": 0.0, "gain": 0.0, "gain_count": 0.0, "offer_violations": 0.0, "expected": 0.0}
	var weakest_id: String = rivals[0]

	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.day = 1
	league.choices_by_id = choices
	var fixtures: Array = []
	var official_weeks: Array[int] = []
	for week: int in WEEKS:
		if fatigue_mode or OFFICIAL_WEEKS.has(week):
			official_weeks.append(week)
	for index: int in official_weeks.size():
		var week: int = official_weeks[index]
		var rival_id: String = rivals[index % rivals.size()]
		# 公式戦は自クラブのホームで行います（記録の対戦とリーグの日程を合わせるため）。
		fixtures.append({"id": "fx_%02d" % week, "year": 1, "day": 7 * week + 3, "home_id": club_id, "away_id": rival_id, "played": false})
	league.fixtures = fixtures

	var fatigue: FatigueRules = env["fatigue"] as FatigueRules
	var economy: ClubEconomyService = ClubEconomyService.new(env["club_rules"] as ClubEconomyRules)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), env["recipes"] as TrainingRecipeCatalog)
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	var transfer: TransferService = TransferService.new(env["transfer_rules"] as TransferRules, economy, training, growth)
	# 週の進行には標準の段階の組を入れます（稼働・疲労の回復・移籍・成長・連携）。
	var phases: Dictionary = CampaignStandardPhases.build(fatigue, growth, transfer, env["cohesion"] as CohesionRules)
	var campaign: CampaignService = CampaignService.new(CampaignCalendar.new(league), phases)
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, campaign_seed, 1, club_id, LEAGUE_NAME)
	if not (created["ok"] as bool):
		return out
	var state: CampaignState = created["state"] as CampaignState
	var registered: Dictionary = transfer.register_team_contracts(state, choices[club_id] as Dictionary)
	if not (registered.get("ok", false) as bool):
		return out
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(env["tasks"] as TrainingTaskCatalog)
	var availability: AvailabilityMatchService = AvailabilityMatchService.new(fatigue)
	var cohesion: CohesionMatchService = CohesionMatchService.new(env["cohesion"] as CohesionRules)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards, availability, economy, cohesion)
	var practice: PracticeMatchService = PracticeMatchService.new(rules, rewards, availability, cohesion, campaign)
	var fatigue_service: FatigueService = FatigueService.new(fatigue)
	var overall_max: float = ctx["overall_max"] as float
	var club_starters: Array = (choices[club_id] as Dictionary)["starters"] as Array
	var club_ids: Array[String] = []
	for record: Variant in club_starters:
		club_ids.append(TransferPlayerIds.player_id_of(record as Dictionary))
	var injury_keys: Dictionary = {}
	var recent: Array[String] = []
	var kinds: Dictionary = {}
	var previous_mean: float = 0.0
	var sample_index: int = seed_index % _samples
	var training_delta: float = _training_delta()

	for week: int in WEEKS:
		var own_strength: float = PracticeTeamStrength.of_starters(club_starters, PracticeTeamStrength.fatigue_by_player(state, club_ids), fatigue_service, overall_max)
		var roster: Array = _roster(choices, club_id, rivals, strength_of, own_strength, scenario, weakest_id)
		var rest_group: int = week % 3 if rest_mode else -1
		var played_match: bool = false
		if state.week.official_fixture_id != "":
			if not practice.build_offers(state, roster).is_empty():
				out["offer_violations"] = (out["offer_violations"] as float) + 1.0
			var fixture: Dictionary = _fixture_of(league, state.week.official_fixture_id)
			if fixture.is_empty():
				return out
			var rival_id: String = str(fixture["away_id"])
			var lineup: String = "rest%d" % rest_group if rest_mode else "full"
			var sample: Dictionary = _sample(ctx, rival_id, 90, lineup, sample_index)
			var played: Dictionary = _rekey(sample, str(fixture["id"]), club_id, rival_id)
			LeagueSeasonProgress.apply_headless_results(league, [played])
			out["expected"] = (out["expected"] as float) + _expected_injuries(state, club_ids, rest_group, 90.0, fatigue)
			var before_official: int = state.training_tokens.size()
			var accepted: Dictionary = matches.record_official_match(state, league, str(fixture["id"]), played, own_strength, strength_of.get(rival_id, 0.0) as float)
			if not (accepted.get("ok", false) as bool):
				return out
			out["official"] = (out["official"] as float) + float(state.training_tokens.size() - before_official)
			_tally(kinds, state, before_official)
			played_match = true
		if practice_mode:
			var offers: Array[PracticeMatchOffer] = practice.build_offers(state, roster)
			var pick: PracticeMatchOffer = _pick(scenario, offers, strength_of, own_strength, recent)
			if pick != null:
				if practice.select_offer(state, offers, pick.offer_id) != OK:
					return out
				# 怪我の選手は練習試合に出せないため、出られる先発だけを渡します（画面と同じ手順）。
				var fit: Array = []
				var eligible: Array[String] = practice.eligible_player_ids(state, club_starters)
				for record: Variant in club_starters:
					if eligible.has(TransferPlayerIds.player_id_of(record as Dictionary)):
						fit.append(record)
				var request: Dictionary = practice.build_match_request(state, pick, {"starters": fit})
				if not (request.get("ok", false) as bool):
					return out
				var sample_practice: Dictionary = _sample(ctx, pick.opponent_team_id, pick.duration_minutes, "full", sample_index)
				var result: Dictionary = _rekey(sample_practice, pick.offer_id, club_id, pick.opponent_team_id)
				out["expected"] = (out["expected"] as float) + _expected_injuries(state, club_ids, -1, float(pick.duration_minutes), fatigue)
				var before_practice: int = state.training_tokens.size()
				var applied: Dictionary = practice.apply_result(state, result, _events_without(result, _injured_ids(state, club_ids)))
				if not (applied.get("ok", false) as bool):
					return out
				out["practice"] = (out["practice"] as float) + float(state.training_tokens.size() - before_practice)
				out["practice_matches"] = (out["practice_matches"] as float) + 1.0
				_tally(kinds, state, before_practice)
				recent.append(pick.opponent_team_id)
				if recent.size() > RECENT_WINDOW:
					recent.remove_at(0)
				played_match = true
		if scenario == "training_weekly":
			_add_training_load(state, club_ids, fatigue_service, training_delta)
		if rest_mode:
			# 休養の選択は週の状態に入れます（回復の段階が読む項目）。
			var rested_ids: Array[String] = []
			for index: int in club_ids.size():
				if index % 3 == rest_group:
					rested_ids.append(club_ids[index])
			state.week.rested_player_ids = rested_ids
		var match_mean: float = _mean_fatigue(state, club_ids)
		var advanced: CampaignAdvanceResult = campaign.advance_week(state)
		if not advanced.ok:
			return out
		var level_sum: float = 0.0
		var level_max: float = 0.0
		for index: int in club_ids.size():
			var player_id: String = club_ids[index]
			var entry: Variant = state.player_campaign_states.get(player_id)
			if entry == null:
				continue
			var parsed: Dictionary = PlayerAvailabilityState.read(entry)
			if not (parsed.get("ok", false) as bool):
				continue
			var availability_state: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
			level_sum += availability_state.fatigue
			level_max = maxf(level_max, availability_state.fatigue)
			out["cells"] = (out["cells"] as float) + 1.0
			if availability_state.fatigue >= HIGH_FATIGUE:
				out["high"] = (out["high"] as float) + 1.0
			if rest_mode:
				if index % 3 == rest_group:
					out["rest_after"] = (out["rest_after"] as float) + availability_state.fatigue
					out["rest_n"] = (out["rest_n"] as float) + 1.0
				else:
					out["play_after"] = (out["play_after"] as float) + availability_state.fatigue
					out["play_n"] = (out["play_n"] as float) + 1.0
			if not availability_state.injury_id.is_empty():
				injury_keys["%s@%d" % [player_id, availability_state.injury_week]] = true
		var end_mean: float = level_sum / float(maxi(1, club_ids.size()))
		if played_match:
			out["gain"] = (out["gain"] as float) + (match_mean - previous_mean)
			out["gain_count"] = (out["gain_count"] as float) + 1.0
		previous_mean = end_mean
		(out["mean"] as Array).append(end_mean)
		(out["max"] as Array).append(level_max)
	out["injuries"] = float(injury_keys.size())
	out["kinds"] = kinds
	out["ok"] = true
	return out


# {
#   責務: [_sample: 相手・時間・先発の組・番号ごとに、実際の試合を一度だけ計算して記録を返します（同じ条件の二回目以降は保存した記録を返す）]
#   処理: [1: 鍵（相手・組・時間・番号）が保存済みなら返す; 2: 先発の組を作る; 3: 時間に合わせた試合の時間の上限で、記録ありの試合を計算する; 4: 計算数を増やして保存し、返す]
#   引数: [ctx: _context の文脈（保存先を含む）; rival_id: 相手のチームID; duration: 試合の分数（90 か 45）; lineup: 先発の組（full・rest0〜rest2）; index: 記録の番号（種で選ぶ）]
#   戻り値: [Dictionary: play_match の結果（fixture_id・match_actions を含む。試合IDは仮のもの）]
#   補足: [試合の乱数は試合IDから決まるため、番号ごとに仮のIDを変えて別の試合にします]
# }
func _sample(ctx: Dictionary, rival_id: String, duration: int, lineup: String, index: int) -> Dictionary:
	var cache: Dictionary = ctx["cache"] as Dictionary
	var key: String = "%s_%s_%d_%d" % [rival_id, lineup, duration, index]
	if cache.has(key):
		return cache[key] as Dictionary
	var choices: Dictionary = ctx["choices"] as Dictionary
	var club_id: String = str(ctx["club_id"])
	var home: Dictionary = _lineup_choice(choices[club_id] as Dictionary, lineup)
	var away: Dictionary = choices[rival_id] as Dictionary
	var fixture: Dictionary = {"id": "sample_" + key, "year": 1, "home_id": club_id, "away_id": rival_id, "played": false}
	var steps: int = LeagueMatchSimulator.DEFAULT_STEP_LIMIT if duration >= 90 else roundi(float(LeagueMatchSimulator.DEFAULT_STEP_LIMIT) * float(duration) / 90.0)
	var result: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, steps, 1.0, Callable(), true)
	cache[key] = result
	var sims: int = ctx["sims"] as int
	ctx["sims"] = sims + 1
	return result


# {
#   責務: [_lineup_choice: 先発の組を作ります（full は全員。rest0〜rest2 は先発の番号が3で割って余りの組を控えと入れ替えた組）]
#   処理: [1: full なら元のまま返す; 2: 控えが足りなければ元のまま返す; 3: 複製の先発のうち対象の番号を、控えの先頭から順に入れ替えて返す]
#   引数: [base: チームの選択データ; lineup: 先発の組の名前]
#   戻り値: [Dictionary: 先発の組を反映した選択データ（元は変えない）]
# }
func _lineup_choice(base: Dictionary, lineup: String) -> Dictionary:
	if not lineup.begins_with("rest"):
		return base
	var group: int = lineup.substr(4).to_int()
	var bench: Array = base.get("bench", []) as Array
	var starters_in: Array = base["starters"] as Array
	var targets: Array[int] = []
	for index: int in starters_in.size():
		if index % 3 == group:
			targets.append(index)
	if bench.size() < targets.size():
		return base
	var copy: Dictionary = base.duplicate(true)
	var starters: Array = (copy["starters"] as Array).duplicate(true)
	for position: int in targets.size():
		starters[targets[position]] = (bench[position] as Dictionary).duplicate(true)
	copy["starters"] = starters
	return copy


# {
#   責務: [_rekey: 保存した記録の試合IDと対戦を、今の試合に付け直した複製を返します]
#   処理: [1: 記録を複製する; 2: 試合ID・ホーム・アウェイを付け直す; 3: 試合の辞書があれば、その中の試合IDも付け直す]
#   引数: [result: 保存した記録; fixture_id: 今の試合ID; home_id: ホームのチーム; away_id: アウェイのチーム]
#   戻り値: [Dictionary: 付け直した記録の複製（保存した記録は変えない）]
# }
func _rekey(result: Dictionary, fixture_id: String, home_id: String, away_id: String) -> Dictionary:
	var copy: Dictionary = result.duplicate(true)
	copy["fixture_id"] = fixture_id
	copy["home_id"] = home_id
	copy["away_id"] = away_id
	if copy.get("fixture") is Dictionary:
		(copy["fixture"] as Dictionary)["id"] = fixture_id
	return copy


# {
#   責務: [_events_without: 記録の出来事のうち、負傷中の選手の出来事を外した一覧を返します（負傷の選手は練習試合に出られないため）]
#   処理: [1: 記録の出来事を順に見る; 2: 選手IDが負傷中の集合にあれば外す; 3: 残りを返す]
#   引数: [result: 試合の記録; injured: 負傷中の選手IDの集合]
#   戻り値: [Array[Dictionary]: 残した出来事の一覧]
# }
func _events_without(result: Dictionary, injured: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for item: Variant in result.get("match_actions", []) as Array:
		if not item is Dictionary:
			continue
		var event: Dictionary = (item as Dictionary).duplicate(true)
		if injured.has(str(event.get("player_id", ""))):
			continue
		events.append(event)
	return events


# {
#   責務: [_injured_ids: 今負傷中の選手IDの集合を返します]
#   処理: [1: 自クラブの選手ごとに稼働の状態を読む; 2: 負傷の種類がある選手を集合に入れる]
#   引数: [state: キャンペーン状態; player_ids: 自クラブの選手ID]
#   戻り値: [Dictionary: 負傷中の選手IDを鍵にした集合]
# }
func _injured_ids(state: CampaignState, player_ids: Array[String]) -> Dictionary:
	var injured: Dictionary = {}
	for player_id: String in player_ids:
		var entry: Variant = state.player_campaign_states.get(player_id)
		if entry == null:
			continue
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if parsed.get("ok", false) as bool and not (parsed["state"] as PlayerAvailabilityState).injury_id.is_empty():
			injured[player_id] = true
	return injured


# {
#   責務: [_add_training_load: 先発の全員に、特訓の疲労を一回ずつ足します]
#   処理: [1: 選手ごとに稼働の状態を読む; 2: 特訓の疲労を足す; 3: 書き戻す]
#   引数: [state: キャンペーン状態（書き換える）; player_ids: 自クラブの選手ID; fatigue_service: 疲労の窓口; delta: 特訓の疲労の量]
#   戻り値: [void: 状態を書き換えます]
# }
func _add_training_load(state: CampaignState, player_ids: Array[String], fatigue_service: FatigueService, delta: float) -> void:
	for player_id: String in player_ids:
		var entry: Variant = state.player_campaign_states.get(player_id)
		if entry == null:
			continue
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if not (parsed.get("ok", false) as bool):
			continue
		var availability_state: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
		fatigue_service.apply_training_load(availability_state, delta)
		availability_state.write(entry as Dictionary)


# {
#   責務: [_training_delta: 特訓のレシピの疲労の量の平均を返します（training_weekly の一週の量）]
#   処理: [1: 特訓のレシピの辞書を読む; 2: 疲労の量（fatigue_delta）の平均を出す; 3: 読めなければ 6 を返す]
#   引数: []
#   戻り値: [float: 一回の特訓の疲労の量の平均]
# }
func _training_delta() -> float:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(TrainingRecipeCatalog.DEFAULT_PATH))
	if not data is Dictionary or not (data as Dictionary).get("recipes") is Array:
		return 6.0
	var total: float = 0.0
	var count: int = 0
	for item: Variant in (data as Dictionary)["recipes"] as Array:
		if item is Dictionary and (item as Dictionary).has("fatigue_delta"):
			total += JsonValue.number((item as Dictionary)["fatigue_delta"], 0.0)
			count += 1
	return total / float(maxi(1, count)) if count > 0 else 6.0


# {
#   責務: [_fatigue_for: 候補の上書きを疲労と怪我の係数に入れ、係数を作ります]
#   処理: [1: 既定の係数の JSON を読む; 2: 候補の項目を fatigue か injury の該当の辞書へ入れる; 3: 係数の読込（検証）を通して返す]
#   引数: [candidate: 係数の候補（name と上書きする項目）]
#   戻り値: [FatigueRules: 検証済みの係数。作れない時は null]
# }
func _fatigue_for(candidate: Dictionary) -> FatigueRules:
	var payload: Variant = JSON.parse_string(FileAccess.get_file_as_string(FatigueRules.DEFAULT_PATH))
	if not payload is Dictionary:
		return null
	var data: Dictionary = payload as Dictionary
	var fatigue: Dictionary = data["fatigue"] as Dictionary
	var injury: Dictionary = data["injury"] as Dictionary
	for key: Variant in candidate:
		if str(key) == "name":
			continue
		if fatigue.has(str(key)):
			fatigue[str(key)] = candidate[key] as float
		elif injury.has(str(key)):
			injury[str(key)] = candidate[key] as float
	var loaded: Dictionary = FatigueRules.from_payload(data)
	if not (loaded.get("ok", false) as bool):
		print("  係数の検証に失敗: " + str(loaded.get("error", "")))
		return null
	return loaded["rules"] as FatigueRules


# {
#   責務: [_describe: 候補の上書きを一行の文字にします（表示用）]
#   処理: [1: 名前以外の項目を並べる]
#   引数: [candidate: 係数の候補]
#   戻り値: [String: 「項目=値」の並び]
# }
func _describe(candidate: Dictionary) -> String:
	var parts: Array[String] = []
	for key: Variant in candidate:
		if str(key) != "name":
			parts.append("%s=%s" % [str(key), str(candidate[key])])
	return ", ".join(parts)


# {
#   責務: [_mean_of: 数の並びの平均を返します]
#   処理: [1: 空なら 0; 2: 合計を人数で割る]
#   引数: [values: 数の並び]
#   戻り値: [float: 平均]
# }
func _mean_of(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for value: Variant in values:
		total += (value as float)
	return total / float(values.size())


# {
#   責務: [_se_of: 数の並びの平均の標準誤差を返します]
#   処理: [1: 二つ未満なら 0; 2: 標準偏差（不偏）を出す; 3: 人数の平方根で割る]
#   引数: [values: 数の並び]
#   戻り値: [float: 標準誤差]
# }
func _se_of(values: Array) -> float:
	if values.size() < 2:
		return 0.0
	var mean: float = _mean_of(values)
	var squares: float = 0.0
	for value: Variant in values:
		squares += ((value as float) - mean) * ((value as float) - mean)
	return sqrt(squares / float(values.size() - 1)) / sqrt(float(values.size()))


# {
#   責務: [_expected_injuries: 出場する先発の怪我の確率の合計（期待値）を返します（統計の差を見るため、観測の件数より分散が小さい）]
#   処理: [1: 負傷中と休養の選手を外す; 2: 各選手の疲労から怪我の確率（基本＋疲労・出場時間の項）を作り、上限で収める; 3: 合計を返す]
#   引数: [state: キャンペーン状態; club_ids: 自クラブの先発; rest_group: 休ませる組（-1なら休ませない）; minutes: 試合の分数; fatigue: 疲労の係数]
#   戻り値: [float: 出場する選手の怪我の確率の合計]
#   補足: [抵抗（FatigueResistance）の係数は掛けていません（期待値は上限の目安）]
# }
func _expected_injuries(state: CampaignState, club_ids: Array[String], rest_group: int, minutes: float, fatigue: FatigueRules) -> float:
	var injured: Dictionary = _injured_ids(state, club_ids)
	var total: float = 0.0
	var load: float = clampf(minutes / fatigue.number("full_match_minutes"), 0.0, fatigue.number("max_distance_ratio"))
	for index: int in club_ids.size():
		if rest_group >= 0 and index % 3 == rest_group:
			continue
		var player_id: String = club_ids[index]
		if injured.has(player_id):
			continue
		var entry: Variant = state.player_campaign_states.get(player_id)
		if entry == null:
			continue
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if not (parsed.get("ok", false) as bool):
			continue
		var level: float = (parsed["state"] as PlayerAvailabilityState).fatigue
		var raw: float = fatigue.number("match_base_probability") + fatigue.number("fatigue_weight") * (level / PlayerAvailabilityState.FATIGUE_MAX) + fatigue.number("load_weight") * load
		total += clampf(raw, 0.0, fatigue.number("max_probability"))
	return total


# {
#   責務: [_mean_fatigue: 自クラブの先発の疲労の平均を返します]
#   処理: [1: 選手ごとに稼働の状態を読み、疲労を足す; 2: 人数で割る]
#   引数: [state: キャンペーン状態; player_ids: 自クラブの選手ID]
#   戻り値: [float: 疲労の平均（読めない選手は数えない）]
# }
func _mean_fatigue(state: CampaignState, player_ids: Array[String]) -> float:
	var total: float = 0.0
	var count: int = 0
	for player_id: String in player_ids:
		var entry: Variant = state.player_campaign_states.get(player_id)
		if entry == null:
			continue
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if parsed.get("ok", false) as bool:
			total += (parsed["state"] as PlayerAvailabilityState).fatigue
			count += 1
	return total / float(maxi(1, count))


# {
#   責務: [_roster: 練習試合の候補を作る相手の一覧を作ります（weak_same は最弱の一チームだけ）]
#   処理: [1: 自クラブを先頭に入れる; 2: 進み方に応じて相手を入れる]
#   引数: [choices: 選択データ; club_id: 自クラブ; rivals: 相手の候補; strength_of: 強さ; own_strength: 自クラブの強さ; scenario: 進み方; weakest_id: 最弱の相手]
#   戻り値: [Array: 候補の材料（team_id・tier・strength）]
# }
func _roster(choices: Dictionary, club_id: String, rivals: Array[String], strength_of: Dictionary, own_strength: float, scenario: String, weakest_id: String) -> Array:
	var roster: Array = [{"team_id": club_id, "tier": TIER, "strength": own_strength}]
	var ids: Array[String] = []
	if scenario == "weak_same":
		ids.append(weakest_id)
	else:
		ids.assign(rivals)
	for team_id: String in ids:
		if choices.has(team_id):
			roster.append({"team_id": team_id, "tier": TIER, "strength": strength_of[team_id] as float})
	return roster


# {
#   責務: [_pick: 進み方に応じて練習試合の候補を一つ選びます]
#   処理: [1: 候補が無ければ null; 2: weak_same は先頭; 3: weak_diverse は最弱で直近4週に無い相手; same_tier は自クラブに最も近い相手; strong は最強の相手を選ぶ]
#   引数: [scenario: 進み方; offers: 候補; strength_of: 相手の強さ; own_strength: 自クラブの強さ; recent: 直近の相手]
#   戻り値: [PracticeMatchOffer: 選んだ候補（無ければ null）]
# }
func _pick(scenario: String, offers: Array[PracticeMatchOffer], strength_of: Dictionary, own_strength: float, recent: Array[String]) -> PracticeMatchOffer:
	if offers.is_empty():
		return null
	if scenario == "weak_same":
		return offers[0]
	var best: PracticeMatchOffer = null
	var best_score: float = INF
	for offer: PracticeMatchOffer in offers:
		var opponent: float = strength_of.get(offer.opponent_team_id, 0.0) as float
		var score: float = 0.0
		if scenario == "weak_diverse":
			score = opponent + (1.0e6 if recent.has(offer.opponent_team_id) else 0.0)
		elif scenario == "same_tier":
			score = absf(opponent - own_strength)
		else:
			score = -opponent
		if best == null or score < best_score or (is_equal_approx(score, best_score) and offer.opponent_team_id < best.opponent_team_id):
			best = offer
			best_score = score
	return best


# {
#   責務: [_fixture_of: 日程の中から試合IDの試合を返します]
#   処理: [1: 日程を順に見る; 2: 試合IDが一致したものを返す]
#   引数: [league: 今季の日程; fixture_id: 試合ID]
#   戻り値: [Dictionary: 試合（無ければ空）]
# }
func _fixture_of(league: LeagueSeasonState, fixture_id: String) -> Dictionary:
	for item: Variant in league.fixtures:
		if item is Dictionary and str((item as Dictionary).get("id", "")) == fixture_id:
			return item as Dictionary
	return {}


# {
#   責務: [_tally: 反映で増えた課題の種類ごとの数を数えます]
#   処理: [1: 増えた分の課題を順に見る; 2: 種類ごとに一つ足す]
#   引数: [kinds: 種類ごとの数（書き換える）; state: キャンペーン状態; before: 反映の前の課題の数]
#   戻り値: [void: kinds を書き換えます]
# }
func _tally(kinds: Dictionary, state: CampaignState, before: int) -> void:
	for index: int in range(before, state.training_tokens.size()):
		var key: String = str(state.training_tokens[index].task_id)
		kinds[key] = (kinds.get(key, 0.0) as float) + 1.0


# {
#   責務: [_load_env: 試験に使う係数と課題カタログを読み、一つの辞書にまとめます]
#   処理: [1: 各係数を既定の場所から読む; 2: 全て成功したか確かめる; 3: 一つにまとめて返す]
#   引数: []
#   戻り値: [Dictionary: 係数の一式。読めない時は空]
# }
func _load_env() -> Dictionary:
	var transfer: Dictionary = TransferRules.load_from_path(TransferRules.DEFAULT_PATH)
	var club: Dictionary = ClubEconomyRules.load_from_path(ClubEconomyRules.DEFAULT_PATH)
	var fatigue: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	var cohesion: Dictionary = CohesionRules.load_from_path(CohesionRules.DEFAULT_PATH)
	var growth: Dictionary = GrowthCurveCatalog.load_from_path(GrowthCurveCatalog.DEFAULT_PATH)
	var tasks: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	var recipes: Dictionary = {}
	if tasks.get("ok", false) as bool:
		recipes = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks["catalog"] as TrainingTaskCatalog)
	for loaded: Dictionary in [transfer, club, fatigue, cohesion, growth, tasks, recipes]:
		if not (loaded.get("ok", false) as bool):
			print("  係数の読込に失敗: " + str(loaded.get("error", "")))
			return {}
	return {
		"transfer_rules": transfer["rules"],
		"club_rules": club["rules"],
		"fatigue": fatigue["rules"],
		"cohesion": cohesion["rules"],
		"growth": growth["catalog"],
		"tasks": tasks["catalog"],
		"recipes": recipes["catalog"],
	}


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
