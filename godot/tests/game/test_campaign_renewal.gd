# {
#   責務: [test_campaign_renewal: 新しいクラブの3季の更改の比較（全件・優先順・無更改）・予算0での増額の拒否・GKの補いと、次の季の最初の公式戦（方針ごとに1件と予算0で1件）を試験します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _root: 試験用の保存先の絶対パス; _measure_lines: 数値の表示用の行]
#   補足: [作成・締め・短い試合を行うため、実行時間を抑えて1ファイル60秒以内に収めます。クラブの作成の検査は test_campaign_factory.gd にあります]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_CAMPAIGN_RENEWAL_TESTS:"
const TEST_SEED: int = 170001
const RENEWAL_SEEDS: int = 12
const RENEWAL_SEASONS: int = 3
const NEXT_STEP_LIMIT: int = 3000
const MATCH_SEED_INDEX: int = 0

var _assertions: int = 0
var _failures: int = 0
var _root: String = ""
var _measure_lines: PackedStringArray = []


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 更改と予算とGKの検査を順に行い、完了の印と終了コードを出します]
#   処理: [1: 試験用の保存先を作り直す; 2: 3季の更改の比較を行う; 3: 予算0の検査を行う; 4: GKの補いを行う; 5: 数値を表示し、完了の印を出して終了する]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_root = OS.get_user_data_dir().path_join("campaign_renewal_test")
	if DirAccess.dir_exists_absolute(_root):
		CampaignPackageWriter._remove_tree(_root)
	DirAccess.make_dir_recursive_absolute(_root)
	var t0: int = Time.get_ticks_msec()
	_check_renewal_three_seasons()
	print("TIMING _check_renewal_three_seasons %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	_check_budget_zero_blocks_raises()
	print("TIMING _check_budget_zero_blocks_raises %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	_check_keeper_swap_on_bench()
	print("TIMING _check_keeper_swap_on_bench %d ms" % (Time.get_ticks_msec() - t0))
	for line: String in _measure_lines:
		print(line)
	print(MARKER + " assertions=%d failures=%d" % [_assertions, _failures])
	CampaignPackageWriter._remove_tree(_root)
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_request: 既定の入力を作ります]
#   処理: [1: 架空の名前と色を入れた入力を作る]
#   引数: [seed_value: 乱数の種; root_dir: 未使用の予備（保存先は工場に渡す）]
#   戻り値: [CampaignCreateRequest: 入力]
# }
func _request(seed_value: int) -> CampaignCreateRequest:
	var request: CampaignCreateRequest = CampaignCreateRequest.new()
	request.manager_name = "試験 太郎"
	request.club_name = "テストFC"
	request.club_short_name = "テスト"
	request.home_town = "試験町"
	request.primary_color = Color(0.1, 0.3, 0.6, 1.0)
	request.secondary_color = Color(0.9, 0.9, 0.9, 1.0)
	request.campaign_template_id = &"local_start"
	request.seed = seed_value
	return request

# {
#   責務: [_club_choice: 作成したクラブの保存文書からチームの選択データを作ります]
#   処理: [1: club.json の team を既存の読込で読む; 2: 選択データに変える]
#   引数: [folder: 保存先のフォルダ]
#   戻り値: [Dictionary: 選択データ（失敗時は空）]
# }
func _club_choice(folder: String) -> Dictionary:
	var doc: Dictionary = _read_json(folder.path_join("club.json"))
	var loaded: TeamLoadResult = TeamJsonRepository.new().load_payload(doc.get("team", {}), "test:club")
	if not loaded.is_valid():
		return {}
	return loaded.team.to_choice()

# {
#   責務: [_read_json: JSON のファイルを辞書として読みます（失敗時は空）]
#   処理: [1: 文字列を読む; 2: 解析して辞書なら返す]
#   引数: [path: ファイルの絶対パス]
#   戻り値: [Dictionary: 読めた内容（失敗時は空）]
# }
func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return (parsed as Dictionary).duplicate(true)
	return {}

# {
#   責務: [_min_of / _max_of / _mean_of: 実数の並びの最小・最大・平均を返します]
#   処理: [1: 並びを順に比べる、または合計を件数で割る]
#   引数: [values: 実数の並び]
#   戻り値: [float: 求めた値（空なら0）]
# }
func _min_of(values: Array[float]) -> float:
	var result: float = values[0]
	for value: float in values:
		result = minf(result, value)
	return result

func _max_of(values: Array[float]) -> float:
	var result: float = values[0]
	for value: float in values:
		result = maxf(result, value)
	return result

func _mean_of(values: Array[float]) -> float:
	var total: float = 0.0
	for value: float in values:
		total += value
	return total / float(values.size())

# {
#   責務: [_check_renewal_three_seasons: 新しいクラブが3季続いた時の、更改・締め・人数・予算の実測と、更改の上限・結果の確認・締めの後の squad 条件を検査します]
#   処理: [1: 種ごとに三つの方針（全件更改・優先順の更改・無更改）で作る; 2: 季ごとの表（依頼・成功・拒否の理由・締めの後の人数・緊急更改・年俸・予算）を作る; 3: 成功した更改が実際に有効になっていることと、希望額が上限以下であることを確かめる; 4: 締めの後の squad 条件を確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
#   補足: [試合は行わず、季の終わりの移籍の処理だけを回します。能力の成績は作成時の値のままです]
# }
func _check_renewal_three_seasons() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var transfer: TransferService = CampaignFactory.services_for(env)["transfer"] as TransferService
	var rules: TransferRules = env["transfer"] as TransferRules
	var runs_by_policy: Dictionary = {"all_renew": [], "priority": [], "no_renew": []}
	var failed_runs: int = 0
	var violations: int = 0
	var unmatched: int = 0
	var squad_failures: int = 0
	var starter_bad: int = 0
	var over_raises: int = 0
	var over_seasons: int = 0
	var match_results: Array[Dictionary] = []
	for index: int in RENEWAL_SEEDS:
		var seed_value: int = TEST_SEED + 2000 + index * 104729
		for policy: String in ["all_renew", "priority", "no_renew"]:
			var run: Dictionary = _renewal_run(transfer, seed_value, policy, _root.path_join("renewal_" + policy), -1.0, index == MATCH_SEED_INDEX)
			if not (run["ok"] as bool):
				failed_runs += 1
				continue
			violations += JsonValue.integer(run["violations"])
			unmatched += JsonValue.integer(run["unmatched"])
			over_raises += JsonValue.integer(run["over_budget_raises"])
			over_seasons += JsonValue.integer(run["over_budget_seasons"])
			if index == MATCH_SEED_INDEX:
				match_results.append(run["match"] as Dictionary)
			(runs_by_policy[policy] as Array).append(run["seasons"])
			for season_row: Variant in run["seasons"] as Array:
				var row: Dictionary = season_row as Dictionary
				if index < 3:
					_measure_lines.append("TABLE seed=%d policy=%s season=%d 依頼=%d 成功=%d 拒否=%s 締め後の人数=%d 緊急更改=%d 年俸=%.0f 予算=%d 年俸÷予算=%.3f 最少年俸=%d 先発GK条件=%s" % [index, policy, JsonValue.integer(row["season"]), JsonValue.integer(row["asked"]), JsonValue.integer(row["ok"]), str(row["reasons"]), JsonValue.integer(row["headcount"]), JsonValue.integer(row["emergency"]), JsonValue.number(row["bill"], 0.0), JsonValue.integer(row["budget"]), JsonValue.number(row["ratio"], 0.0), JsonValue.integer(row["min_salary"]), ("ok" if str(row["squad"]).is_empty() else str(row["squad"]))])
				if not str(row["squad"]).is_empty():
					squad_failures += 1
				# 緊急更改で11人まで埋め、届かない分だけ shortfall に出ることを確かめます。
				var lineup: Dictionary = row["lineup"] as Dictionary
				if JsonValue.integer(lineup["starters"]) + JsonValue.integer(row["shortfall"]) != rules.max_starters:
					starter_bad += 1
	_expect(failed_runs == 0, "更改の試験の作成と季の処理が全件で通る: 失敗 %d" % failed_runs)
	_expect(violations == 0, "更改の希望額は上限を超えない（超過 %d）" % violations)
	_expect(unmatched == 0, "成功と答えた更改は、市場で有効な契約になっている（不一致 %d）" % unmatched)
	_expect(squad_failures == 0, "締めの後のクラブは25人枠・先発・GKの条件を満たす（満たさない季 %d）" % squad_failures)
	# 上限率の候補を比べます（優先順の更改で、人数を保てるかを見ます）。
	for limit: float in [0.10, 0.0]:
		# 上限0.10の優先順は上の方針の試験と同じ種・同じ入力なので、結果を使い回します（同じ確認を二度回さない）。0.00 だけ新しく回します。
		var sweep: Array = (runs_by_policy["priority"] as Array) if limit == 0.10 else []
		var sweep_count: int = RENEWAL_SEEDS if limit != 0.10 else 0
		for index: int in sweep_count:
			var run: Dictionary = _renewal_run(transfer, TEST_SEED + 2000 + index * 104729, "priority", _root.path_join("renewal_cap"), limit)
			if not (run["ok"] as bool):
				failed_runs += 1
				continue
			violations += JsonValue.integer(run["violations"])
			unmatched += JsonValue.integer(run["unmatched"])
			sweep.append(run["seasons"])
		for season_index: int in RENEWAL_SEASONS:
			var heads: Array[float] = []
			var ratios_sweep: Array[float] = []
			for run_rows: Variant in sweep:
				var row_sweep: Dictionary = (run_rows as Array)[season_index] as Dictionary
				heads.append(float(JsonValue.integer(row_sweep["headcount"])))
				ratios_sweep.append(JsonValue.number(row_sweep["ratio"], 0.0))
			_measure_lines.append("MEASURE cap%.2f priority season%d 締め後の人数 min=%.0f mean=%.1f max=%.0f 年俸÷予算 min=%.3f mean=%.3f max=%.3f n=%d" % [limit, season_index + 1, _min_of(heads), _mean_of(heads), _max_of(heads), _min_of(ratios_sweep), _mean_of(ratios_sweep), _max_of(ratios_sweep), heads.size()])
	for policy: String in ["all_renew", "priority", "no_renew"]:
		var runs: Array = runs_by_policy[policy] as Array
		_expect(runs.size() >= 10, "10種以上で測れる（%s: %d）" % [policy, runs.size()])
		for season_index: int in RENEWAL_SEASONS:
			var ratios: Array[float] = []
			var headcounts: Array[float] = []
			for run: Variant in runs:
				var row: Dictionary = (run as Array)[season_index] as Dictionary
				ratios.append(JsonValue.number(row["ratio"], 0.0))
				headcounts.append(float(JsonValue.integer(row["headcount"])))
			_measure_lines.append("MEASURE renewal %s season%d 年俸÷予算 min=%.3f mean=%.3f max=%.3f 締め後の人数 min=%.0f mean=%.1f max=%.0f n=%d" % [policy, season_index + 1, _min_of(ratios), _mean_of(ratios), _max_of(ratios), _min_of(headcounts), _mean_of(headcounts), _max_of(headcounts), ratios.size()])
	_expect(starter_bad == 0, "締めの後の先発は、11人か、届かない数（shortfall）を足して11人になる（不一致 %d）" % starter_bad)
	_expect(over_raises == 0, "予算を超えている間は、新しい契約と増える更改を断る（通った増額 %d）" % over_raises)
	var match_bad: int = 0
	for match_row: Dictionary in match_results:
		if not (match_row["ok"] as bool):
			match_bad += 1
	_expect(match_results.size() == 3 and match_bad == 0, "締めの後の次の季の最初の公式戦を、予算0でも短く試合できる（失敗 %d / %d）" % [match_bad, match_results.size()])
	_measure_lines.append("MEASURE over_budget seasons=%d raises_accepted=%d" % [over_seasons, over_raises])
	# 休む（更改しない）方が総合力で得にならないかを、季ごとの総合力の平均で比べます。
	var exploit_bad: int = 0
	for season_index: int in RENEWAL_SEASONS:
		var none_totals: Array[float] = _totals_at(runs_by_policy["no_renew"] as Array, season_index)
		var priority_totals: Array[float] = _totals_at(runs_by_policy["priority"] as Array, season_index)
		var all_totals: Array[float] = _totals_at(runs_by_policy["all_renew"] as Array, season_index)
		_measure_lines.append("EXPLOIT season%d 総合力の合計 none mean=%.1f priority mean=%.1f all_renew mean=%.1f（n=%d）" % [season_index + 1, _mean_of(none_totals), _mean_of(priority_totals), _mean_of(all_totals), none_totals.size()])
		if _mean_of(none_totals) > _mean_of(priority_totals):
			exploit_bad += 1
	_expect(exploit_bad == 0, "休む（更改しない）方が、総合力の平均で優先の更改より得にならない（得になる季 %d）" % exploit_bad)
	_expect(rules.min_starters >= 1, "先発の最小人数の設定が読める")

# {
#   責務: [_squad_problem_of: 締めの後の自クラブの選手が、25人枠・先発・GKの条件を満たすかを返します（試験の確認用）]
#   処理: [1: 市場を読む（失敗なら理由を返す）; 2: 補う選手を無しにして _check_roster_shape で判定する]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態（読むだけ）]
#   戻り値: [String: 空なら条件を満たす。違えば理由]
# }
func _squad_problem_of(transfer: TransferService, state: CampaignState) -> String:
	var loaded: Dictionary = transfer.read_market(state)
	if not (loaded["ok"] as bool):
		return str(loaded["error"])
	var none: Array[String] = []
	return transfer._check_roster_shape(loaded["market"] as TransferMarketState, state.club_id, none)

# {
#   責務: [_check_keeper_swap_on_bench: 先発が11人のフィールド選手で埋まり、GKが控えだけの時も締めが失敗せず、GKを先発に入れて総合力の低いフィールド選手1人を控えへ回すことを確かめます]
#   処理: [1: 12種で作成し、全員を来季まで切れない契約にして、先発の印を11人のフィールド選手だけに付ける; 2: 季の終わりの処理と締めを行う; 3: 締めが成功し、先発が11人でGKを1人以上含み、緊急更改の不足が0であることを確かめる]
#   引数: []
#   戻り値: [void: 検査の結果を記録します]
#   副作用: [保存先に試験用のクラブを作ります]
# }
func _check_keeper_swap_on_bench() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var transfer: TransferService = CampaignFactory.services_for(env)["transfer"] as TransferService
	var rules: TransferRules = env["transfer"] as TransferRules
	var bad_close: int = 0
	var bad_lineup: int = 0
	for index: int in RENEWAL_SEEDS:
		var folder: String = _root.path_join("keeper_swap")
		var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(TEST_SEED + 4000 + index * 104729))
		var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id) if created.ok else {"ok": false}
		if not (loaded["ok"] as bool):
			bad_close += 1
			continue
		var state: CampaignState = loaded["state"] as CampaignState
		var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var field_ids: Array[String] = []
		var keeper_count: int = 0
		for player_id: String in TransferMarketState._sorted_keys(market.contracts):
			var contract: PlayerContract = market.contracts[player_id] as PlayerContract
			if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
				continue
			contract.status = PlayerContract.STATUS_ACTIVE
			contract.start_season = state.season
			contract.end_season = state.season + 1
			(market.records[player_id] as Dictionary)["starter"] = false
			if transfer._is_keeper_id(market, player_id):
				keeper_count += 1
			else:
				field_ids.append(player_id)
		if field_ids.size() < rules.max_starters or keeper_count == 0:
			bad_lineup += 1
			continue
		for starter_index: int in rules.max_starters:
			(market.records[field_ids[starter_index]] as Dictionary)["starter"] = true
		transfer._write_market(state, market)
		if not (transfer.begin_season_end(state)["ok"] as bool):
			bad_close += 1
			continue
		var closed: Dictionary = transfer.close_season(state, {"season": state.season, "final_rank": 9})
		if not (closed["ok"] as bool):
			bad_close += 1
			continue
		var after: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var starters: int = 0
		var keeper_starters: int = 0
		for player_id: String in TransferMarketState._sorted_keys(after.contracts):
			var contract: PlayerContract = after.contracts[player_id] as PlayerContract
			if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
				continue
			if (after.records[player_id] as Dictionary)["starter"] == true:
				starters += 1
				if transfer._is_keeper_id(after, player_id):
					keeper_starters += 1
		if starters != rules.max_starters or keeper_starters < rules.min_goalkeepers or JsonValue.integer(closed["emergency_shortfall"]) != 0:
			bad_lineup += 1
	_expect(bad_close == 0, "GKが控えだけで先発11人が埋まる時も締めが失敗しない（失敗 %d）" % bad_close)
	_expect(bad_lineup == 0, "GKを先発に入れ、フィールド選手1人を控えへ回して先発11人・GK1人以上になる（不一致 %d）" % bad_lineup)

# {
#   責務: [_check_budget_zero_blocks_raises: 1季目の締めの後に予算を0にして超過の状態を作り、次の季で増額が断られ、締めは続けられることを確かめます]
#   処理: [1: 12種・2方針（優先順・無更改）で作成し、1季目を締める; 2: 年間予算を0にして保存する; 3: 2季目の始めに年俸+1の更改を試す（通れば違反）; 4: 2季目を締めて成功することを確かめる]
#   引数: []
#   戻り値: [void: 検査の結果を記録します]
#   副作用: [保存先に試験用のクラブを作ります]
# }
func _check_budget_zero_blocks_raises() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var transfer: TransferService = CampaignFactory.services_for(env)["transfer"] as TransferService
	var runs: int = 0
	var over_seasons: int = 0
	var accepted: int = 0
	var closed_bad: int = 0
	var budget_matches: int = 0
	for index: int in RENEWAL_SEEDS:
		var seed_value: int = TEST_SEED + 3000 + index * 104729
		for policy: String in ["priority", "no_renew"]:
			var folder: String = _root.path_join("zero_" + policy)
			var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(seed_value))
			if not created.ok:
				closed_bad += 1
				continue
			var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id)
			if not (loaded["ok"] as bool):
				closed_bad += 1
				continue
			var state: CampaignState = loaded["state"] as CampaignState
			if not (transfer.begin_season_end(state)["ok"] as bool) or not (transfer.close_season(state, {"season": state.season, "final_rank": 9})["ok"] as bool):
				closed_bad += 1
				continue
			state.season += 1
			var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
			club.annual_budget = 0
			if transfer._economy.save_club(state, club) != OK:
				closed_bad += 1
				continue
			runs += 1
			if not (transfer.begin_season_end(state)["ok"] as bool):
				closed_bad += 1
				continue
			var expiring: Array[String] = transfer.list_season_end_contracts(state)
			var probe: Dictionary = _probe_over_budget(transfer, state, expiring)
			over_seasons += JsonValue.integer(probe["seasons"])
			accepted += JsonValue.integer(probe["accepted"])
			var closed: Dictionary = transfer.close_season(state, {"season": state.season, "final_rank": 9})
			if not (closed["ok"] as bool) or JsonValue.integer(closed["emergency_shortfall"]) < 0:
				closed_bad += 1
			# 予算0の季の次の季の最初の公式戦を、方針ごとではなく1件だけ（種0・優先順）行います。
			if index == MATCH_SEED_INDEX and policy == "priority":
				budget_matches += 1
				if not (_next_season_match(transfer, state, created.directory)["ok"] as bool):
					closed_bad += 1
	_measure_lines.append("MEASURE budget0 runs=%d over_budget_seasons=%d raises_accepted=%d close_failures=%d" % [runs, over_seasons, accepted, closed_bad])
	_expect(runs == RENEWAL_SEEDS * 2 and over_seasons == runs, "予算0（超過）の季を全件で作れる（%d / %d）" % [over_seasons, runs])
	_expect(accepted == 0, "予算0（超過）の季は、年俸を上げる更改を断る（通った %d）" % accepted)
	_expect(closed_bad == 0, "予算0の季でも締めまで進む（失敗 %d）" % closed_bad)
	_expect(budget_matches == 1, "予算0の季の次の季の最初の公式戦を、短く1件試合できる（%d件）" % budget_matches)

# {
#   責務: [_totals_at: 方針の試験の結果から、指定の季の自クラブの総合力の合計を集めます]
#   処理: [1: 試験の各回の季の行を順に見る; 2: 指定の季の lineup の総合力を集める]
#   引数: [runs: 方針ごとの季の行の配列; season_index: 0始まりの季の番号]
#   戻り値: [Array[float]: 試験の回ごとの総合力の合計]
# }
func _totals_at(runs: Array, season_index: int) -> Array[float]:
	var totals: Array[float] = []
	for run: Variant in runs:
		var row: Dictionary = (run as Array)[season_index] as Dictionary
		totals.append(JsonValue.number((row["lineup"] as Dictionary)["overall_total"], 0.0))
	return totals

# {
#   責務: [_renewal_run: 一つの種と一つの方針で、3季の季の終わりの処理を行い、季ごとの表の行を返します]
#   処理: [1: 作成して状態を読む; 2: 季ごとに季の開始・契約の一覧・方針に従う更改（依頼と結果を数える）・締めを行う; 3: 成功した更改が市場で有効か確かめる; 4: 締めの後の人数・緊急更改・年俸・予算・squad 条件を集める]
#   引数: [transfer: 移籍の業務; seed_value: 種; policy: all_renew・priority・no_renew のいずれか; folder: 保存先]
#   戻り値: [Dictionary: ok・seasons（季ごとの行）・violations（上限超過の数）・unmatched（成功と答えたのに有効でない数）]
#   副作用: [保存先に作成した試験用のクラブを作ります]
# }
func _renewal_run(transfer: TransferService, seed_value: int, policy: String, folder: String, limit: float = -1.0, with_match: bool = false) -> Dictionary:
	var saved_limit: float = transfer._rules.renewal_raise_limit
	if limit >= 0.0:
		transfer._rules.renewal_raise_limit = limit
	var run: Dictionary = _renewal_run_with_limit(transfer, seed_value, policy, folder, with_match)
	transfer._rules.renewal_raise_limit = saved_limit
	return run

# {
#   責務: [_renewal_run_with_limit: _renewal_run の本体です。上限率は呼び出し側が設定した値を使います]
#   処理: [1: 作成して状態を読む; 2: 季ごとに季の開始・方針に従う更改・締めを行い、更改の結果と予算の整合を確かめる; 3: 締めの後の表の行を集める]
#   引数: [transfer: 移籍の業務; seed_value: 種; policy: 方針; folder: 保存先]
#   戻り値: [Dictionary: ok・seasons・violations・unmatched]
# }
func _renewal_run_with_limit(transfer: TransferService, seed_value: int, policy: String, folder: String, with_match: bool) -> Dictionary:
	var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(seed_value))
	if not created.ok:
		return {"ok": false, "seasons": [], "violations": 0, "unmatched": 0}
	var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id)
	if not (loaded["ok"] as bool):
		return {"ok": false, "seasons": [], "violations": 0, "unmatched": 0}
	var state: CampaignState = loaded["state"] as CampaignState
	var seasons: Array = []
	var violations: int = 0
	var unmatched: int = 0
	var over_budget_seasons: int = 0
	var over_budget_raises: int = 0
	var match_result: Dictionary = {"ok": false, "error": "未実行", "starters": 0, "game_time": 0.0}
	for season_index: int in RENEWAL_SEASONS:
		if not (transfer.begin_season_end(state)["ok"] as bool):
			return {"ok": false, "seasons": seasons, "violations": violations, "unmatched": unmatched}
		var expiring: Array[String] = transfer.list_season_end_contracts(state)
		var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var probe: Dictionary = _probe_over_budget(transfer, state, expiring)
		over_budget_seasons += JsonValue.integer(probe["seasons"])
		over_budget_raises += JsonValue.integer(probe["accepted"])
		var order: Array = _renewal_order(market, expiring, policy)
		var asked: int = 0
		var ok_count: int = 0
		var reasons: Dictionary = {}
		var renewed: Dictionary = {}
		for item: Variant in order:
			if policy == "no_renew":
				break
			var player_id: String = str((item as Array)[1])
			asked += 1
			var ask: Dictionary = transfer.renewal_ask(state, player_id)
			if not (ask["ok"] as bool):
				return {"ok": false, "seasons": seasons, "violations": violations, "unmatched": unmatched}
			var salary: int = JsonValue.integer(ask["salary"])
			if salary > JsonValue.integer(ask["cap"]):
				violations += 1
			var result: Dictionary = transfer.renew_contract(state, player_id, salary)
			if result["ok"] as bool:
				ok_count += 1
				renewed[player_id] = true
			else:
				var reason: String = str(result["error"])
				reasons[reason] = JsonValue.integer(reasons.get(reason, 0)) + 1
		var after: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var committed: int = (transfer._economy.read_club(state)["club"] as ClubState).committed_salary
		if committed != _bill_of(after, state.club_id):
			unmatched += 1
		for player_id: String in renewed.keys():
			var contract: PlayerContract = after.contracts.get(player_id) as PlayerContract
			if contract == null or contract.status != PlayerContract.STATUS_ACTIVE or contract.end_season != state.season + 1 or contract.salary < 1:
				unmatched += 1
		var closed: Dictionary = transfer.close_season(state, {"season": state.season, "final_rank": 9})
		if not (closed["ok"] as bool):
			return {"ok": false, "seasons": seasons, "violations": violations, "unmatched": unmatched}
		seasons.append(_season_row(transfer, state, season_index + 1, asked, ok_count, reasons, expiring, renewed))
		var row: Dictionary = seasons[seasons.size() - 1] as Dictionary
		row["lineup"] = _lineup_of(transfer, state)
		row["shortfall"] = JsonValue.integer(closed["emergency_shortfall"])
		if with_match and season_index == RENEWAL_SEASONS - 1:
			match_result = _next_season_match(transfer, state, created.directory)
		state.season += 1
	return {"ok": true, "seasons": seasons, "violations": violations, "unmatched": unmatched, "over_budget_seasons": over_budget_seasons, "over_budget_raises": over_budget_raises, "match": match_result}

# {
#   責務: [_probe_over_budget: 予算を超えている季の始めに、切れる選手の年俸を1円上げる更改が断られることを確かめます]
#   処理: [1: 確定の年俸が予算以下、または切れる選手が居なければ何もしない; 2: 切れる選手ごとに年俸+1の更改を試し、通った数を数える]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態; expiring: 切れる選手のID]
#   戻り値: [Dictionary: seasons（超えていた季は1、そうでなければ0）・accepted（通ってしまった増額の数）]
#   副作用: [通った増額は契約を変えるため、通った数は違反として数えます]
# }
func _probe_over_budget(transfer: TransferService, state: CampaignState, expiring: Array[String]) -> Dictionary:
	var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
	if club.committed_salary <= club.annual_budget or expiring.is_empty():
		return {"seasons": 0, "accepted": 0}
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var accepted: int = 0
	for player_id: String in expiring:
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		var raised: Dictionary = transfer.renew_contract(state, player_id, contract.salary + 1)
		if raised["ok"] as bool:
			accepted += 1
	return {"seasons": 1, "accepted": accepted}

# {
#   責務: [_lineup_of: 締めの後の自クラブの先発の数と、25人の総合力の合計を数えます]
#   処理: [1: 自クラブの自由契約でない選手を数える; 2: 先発の印が真の数を数える; 3: 総合力を足す]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態]
#   戻り値: [Dictionary: starters（先発の数）・overall_total（総合力の合計）]
# }
func _lineup_of(transfer: TransferService, state: CampaignState) -> Dictionary:
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var starters: int = 0
	var overall_total: float = 0.0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
			continue
		var record: Dictionary = market.records[player_id] as Dictionary
		overall_total += JsonValue.number(record["overall"], 0.0)
		if record["starter"] == true:
			starters += 1
	return {"starters": starters, "overall_total": overall_total}

# {
#   責務: [_next_season_match: 締めの後の次の季の最初の公式戦の入力を作り、予算を0にした状態で短い試合を行います]
#   処理: [1: 確定の年俸に合わせて予算を0にして保存する; 2: 自クラブの試合用のチームを作る; 3: 相手を一つ選び、短い試合を行う; 4: 先発の数と試合の時間を返す]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態（予算を書き換える）; folder: 作成したキャンペーンのフォルダ]
#   戻り値: [Dictionary: ok・error・starters（先発の数）・game_time（試合の時間）]
#   副作用: [予算の確定の年俸を保存します（試験用のキャンペーン）]
# }
func _next_season_match(transfer: TransferService, state: CampaignState, folder: String) -> Dictionary:
	var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
	club.annual_budget = club.committed_salary
	if transfer._economy.save_club(state, club) != OK:
		return {"ok": false, "error": "予算0を保存できません", "starters": 0, "game_time": 0.0}
	if club.available_budget() != 0:
		return {"ok": false, "error": "予算0になっていません", "starters": 0, "game_time": 0.0}
	var base: Dictionary = _club_choice(folder)
	if base.is_empty():
		return {"ok": false, "error": "クラブのデータを読めません", "starters": 0, "game_time": 0.0}
	var built: Dictionary = transfer.build_club_team_choice(state, base)
	if not (built["ok"] as bool):
		return {"ok": false, "error": "次の季の試合用のチームを作れません: " + str(built["error"]), "starters": 0, "game_time": 0.0}
	var team: Dictionary = built["team"] as Dictionary
	var rival: Dictionary = {}
	for candidate: Variant in AiEvaluatorTeams.team_choices():
		if str((candidate as Dictionary).get("id", "")) != state.club_id:
			rival = candidate as Dictionary
			break
	if rival.is_empty():
		return {"ok": false, "error": "相手のチームがありません", "starters": 0, "game_time": 0.0}
	var fixture: Dictionary = {"id": "fx_next_" + state.club_id, "year": state.season + 1, "day": 1, "home_id": state.club_id, "away_id": str(rival["id"]), "played": false}
	var result: Dictionary = LeagueMatchSimulator.play_match(fixture, team, rival, NEXT_STEP_LIMIT, 1.0, Callable(), true)
	return {"ok": true, "error": "", "starters": (team["starters"] as Array).size(), "game_time": JsonValue.number(result["game_time"], 0.0)}

# {
#   責務: [_bill_of: 自クラブの自由契約でない契約の年俸の合計を返します（確定の年俸と比べる時に使います）]
#   処理: [1: 市場の契約を順に見る; 2: 自クラブで自由契約でないものの年俸を足す]
#   引数: [market: 移籍市場の状態; club_id: 自クラブのID]
#   戻り値: [int: 年俸の合計]
# }
func _bill_of(market: TransferMarketState, club_id: String) -> int:
	var total: int = 0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id == club_id and contract.status != PlayerContract.STATUS_FREE_AGENT:
			total += contract.salary
	return total

# {
#   責務: [_renewal_order: 今季末に切れる契約を、方針の順に並べます（全件は契約の順、優先順は総合値の高い順。同じならIDの順）]
#   処理: [1: 切れる選手の総合値を記録から求める; 2: 方針に従って並べる; 3: 同じ値はIDで決める]
#   引数: [market: 移籍市場の状態; expiring: 切れる選手のID; policy: 方針]
#   戻り値: [Array: [総合値の降順の鍵, ID] の並び（優先順の時は総合値順、それ以外はIDの順）]
# }
func _renewal_order(market: TransferMarketState, expiring: Array[String], policy: String) -> Array:
	var order: Array = []
	for player_id: String in expiring:
		var record: Dictionary = market.records.get(player_id, {}) as Dictionary
		var overall: float = JsonValue.number(record.get("overall", 0.0), 0.0)
		order.append([-overall if policy == "priority" else 0.0, player_id])
	order.sort_custom(_renewal_less)
	return order

# {
#   責務: [_renewal_less: 更改の並びの比較（鍵の小さい順、同じならIDの順）]
#   処理: [1: 鍵を比べる; 2: 同じならIDを比べる]
#   引数: [a: 一つ目の [鍵, ID]; b: 二つ目の [鍵, ID]]
#   戻り値: [bool: a を前に置くなら真]
# }
func _renewal_less(a: Array, b: Array) -> bool:
	if (a[0] as float) != (b[0] as float):
		return (a[0] as float) < (b[0] as float)
	return str(a[1]) < str(b[1])

# {
#   責務: [_season_row: 締めの後の一季分の表の行（依頼・成功・拒否・人数・緊急更改・年俸・予算・squad の条件）を作ります]
#   処理: [1: 締めの後のクラブの契約を数える（人数・年俸の合計・最少年俸）; 2: 切れて更改されなかった選手のうち残ったものを緊急更改の数とする; 3: 予算と確定の年俸の比を作る; 4: squad の条件を確かめる]
#   引数: [transfer: 移籍の業務; state: 状態; season: 季の番号（表示用）; asked: 依頼数; ok_count: 成功数; reasons: 拒否の理由と数; expiring: 切れる選手; renewed: 成功した選手の集合]
#   戻り値: [Dictionary: 表の一行]
# }
func _season_row(transfer: TransferService, state: CampaignState, season: int, asked: int, ok_count: int, reasons: Dictionary, expiring: Array[String], renewed: Dictionary) -> Dictionary:
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var headcount: int = 0
	var bill: float = 0.0
	var min_salary: int = 0
	var emergency: int = 0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
			continue
		headcount += 1
		bill += float(contract.salary)
		if min_salary == 0 or contract.salary < min_salary:
			min_salary = contract.salary
		if expiring.has(player_id) and not renewed.has(player_id):
			emergency += 1
	var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
	var budget: int = club.annual_budget
	return {"season": season, "asked": asked, "ok": ok_count, "reasons": reasons, "headcount": headcount, "emergency": emergency, "bill": bill, "budget": budget, "ratio": bill / maxf(float(budget), 1.0), "min_salary": min_salary, "squad": _squad_problem_of(transfer, state)}

# {
#   責務: [_expect: 検査条件を記録します（満たさない時は失敗として数え、理由を出します）]
#   処理: [1: 検査の数を増やす; 2: 条件が偽なら失敗を増やして理由を出す]
#   引数: [condition: 満たすべき条件; message: 理由]
#   戻り値: [void: 記録のみ]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAILED: " + message)
