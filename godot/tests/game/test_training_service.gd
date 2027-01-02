# {
#   責務: [test_training_service: 特訓の窓口（課題1〜3個の選択・汎用と特別なレシピ・在庫と未特訓の検証・予告と確定の照合・原子的な更新・技と型の抽選・保存と読込後の制約・試合側の能力への反映）を検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; BASE_STAT: 試験の基準の能力値; CUSTOM_TEXT: 試験専用のレシピ（負の上がり幅・確率・消費なし）]
#   補足: [試合の記録は使わず、配布版のチームの先発を使います。1件ごとに新しい状態を作るため、同じ週の他の検査と干渉しません]
# }
extends SceneTree

const CAMPAIGN_ID: String = "training_service_test"
const CAMPAIGN_SEED: int = 880077
const BASE_STAT: int = 1000
const CUSTOM_TEXT: String = "{\"format_version\":1,\"generic\":{\"1\":{\"stat_deltas\":{\"TrapTechnique\":5}},\"2\":{\"stat_deltas\":{\"TrapTechnique\":8}},\"3\":{\"stat_deltas\":{\"TrapTechnique\":10}}},\"recipes\":[{\"id\":\"drain\",\"requires\":[\"tackling_dispossess\"],\"stat_deltas\":{\"Mental\":-50,\"ShotAccuracy\":100},\"fatigue_delta\":0},{\"id\":\"coin\",\"requires\":[\"aerial_header\"],\"stat_deltas\":{\"Mental\":1},\"skill_chance\":[{\"skill\":\"キャノンミドル\",\"chance\":0.5}],\"type_shift\":{\"ストライカー\":0.5}},{\"id\":\"sure\",\"requires\":[\"passing_clean\"],\"stat_deltas\":{\"Mental\":1},\"skill_chance\":[{\"skill\":\"ダイレクトボレー\",\"chance\":1.0},{\"skill\":\"スライドフィニッシュ\",\"chance\":0.0}]},{\"id\":\"keep\",\"requires\":[\"defending_interception\"],\"consume\":false,\"stat_deltas\":{\"Mental\":1}}]}"

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [FailingHooks: 疲労の記録だけを失敗させる差し込み口（途中の失敗で元の状態が変わらないことを確かめるための試験用）]
#   補足: [試験専用の型です。本体の既定の差し込み口は変えません]
# }
class FailingHooks extends TrainingHooks:
	# {
	#   責務: [apply_fatigue: 必ず失敗を返し、状態へ何も書きません]
	#   処理: [1: ERR_UNAVAILABLE を返す]
	#   引数: [_player_state: 選手の状態（使わない）; _delta: 疲労の加算（使わない）]
	#   戻り値: [Error: 常に ERR_UNAVAILABLE]
	# }
	func apply_fatigue(_player_state: Dictionary, _delta: int) -> Error:
		return ERR_UNAVAILABLE


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 配布版のチームで各検査を実行し、完了の印と終了コードを出します]
#   処理: [1: 配布版のチームを読む; 2: レシピの検証を確かめる; 3: 特訓の流れを確かめる; 4: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(not teams.is_empty(), "配布版のチームが読める")
	if not teams.is_empty():
		_check_catalog()
		_check_flow(teams[0] as Dictionary)
		_check_custom_rules(teams[0] as Dictionary)
		_check_review_fixes(teams[0] as Dictionary)
		_check_match_team_shape(teams[0] as Dictionary)
		_check_type_commit_path(teams[0] as Dictionary)
	print("KADOCALCIO_TRAINING_SERVICE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_catalog: 配布版のレシピが検証を通り、特別な組み合わせが10種以上あり、存在しない項目は拒否されることを確かめます]
#   処理: [1: 配布版のレシピを読む; 2: 特別なレシピの件数を数える; 3: 不正な能力キー・技・型・課題・範囲・汎用の欠落・重複を拒否できるか確かめる]
#   引数: []
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_catalog() -> void:
	var tasks: TrainingTaskCatalog = _tasks()
	var loaded: Dictionary = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks)
	_expect(loaded["ok"] as bool, "配布版のレシピが検証を通る: " + str(loaded["error"]))
	if not (loaded["ok"] as bool):
		return
	var catalog: TrainingRecipeCatalog = loaded["catalog"] as TrainingRecipeCatalog
	_expect(catalog.recipes().size() >= 10, "特別なレシピは10種以上: %d" % catalog.recipes().size())
	var generic: String = "\"generic\":{\"1\":{\"stat_deltas\":{}},\"2\":{\"stat_deltas\":{}},\"3\":{\"stat_deltas\":{}}}"
	var bad_cases: Dictionary = {
		"存在しない能力キー": "{\"format_version\":1," + generic + ",\"recipes\":[{\"id\":\"x\",\"requires\":[\"finishing_basic\"],\"stat_deltas\":{\"ShotAccuracyX\":5}}]}",
		"存在しない技": "{\"format_version\":1," + generic + ",\"recipes\":[{\"id\":\"x\",\"requires\":[\"finishing_basic\"],\"stat_deltas\":{},\"skill_chance\":[{\"skill\":\"direct_shot\",\"chance\":0.1}]}]}",
		"存在しない型": "{\"format_version\":1," + generic + ",\"recipes\":[{\"id\":\"x\",\"requires\":[\"finishing_basic\"],\"stat_deltas\":{},\"type_shift\":{\"attacking\":0.1}}]}",
		"存在しない課題": "{\"format_version\":1," + generic + ",\"recipes\":[{\"id\":\"x\",\"requires\":[\"movement_basic\"],\"stat_deltas\":{}}]}",
		"範囲外の上がり幅": "{\"format_version\":1," + generic + ",\"recipes\":[{\"id\":\"x\",\"requires\":[\"finishing_basic\"],\"stat_deltas\":{\"ShotAccuracy\":6000}}]}",
		"汎用の3個がない": "{\"format_version\":1,\"generic\":{\"1\":{\"stat_deltas\":{}},\"2\":{\"stat_deltas\":{}}},\"recipes\":[]}",
		"組み合わせの重複": "{\"format_version\":1," + generic + ",\"recipes\":[{\"id\":\"a\",\"requires\":[\"finishing_basic\",\"passing_clean\"],\"stat_deltas\":{}},{\"id\":\"b\",\"requires\":[\"passing_clean\",\"finishing_basic\"],\"stat_deltas\":{}}]}",
		"課題が4個": "{\"format_version\":1," + generic + ",\"recipes\":[{\"id\":\"x\",\"requires\":[\"finishing_basic\",\"finishing_basic\",\"finishing_basic\",\"finishing_basic\"],\"stat_deltas\":{}}]}",
	}
	for label: String in bad_cases:
		var bad: Dictionary = TrainingRecipeCatalog.parse(bad_cases[label] as String, tasks)
		_expect(not (bad["ok"] as bool), "起動時に拒否する: " + label)


# {
#   責務: [_check_flow: 配布版のチームの先発を使い、特訓の流れ（汎用・特別・在庫・未特訓・照合・原子性・試合側・保存）を順に確かめます]
#   処理: [1: 先発の選手IDを集める; 2: 1〜3個の汎用、特別（並び順違い）、在庫不足、4個、二重、古い予告、上限・下限の補正、試合の入力、保存と読込の各場面を、新しい状態で確かめる]
#   引数: [choice: 配布版のチームの選択データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_flow(choice: Dictionary) -> void:
	var tasks: TrainingTaskCatalog = _tasks()
	var recipes: TrainingRecipeCatalog = _recipes(tasks)
	var players: Array[String] = _player_ids(choice)
	_expect(players.size() >= 8, "先発の選手が8人以上ある: %d" % players.size())
	if players.size() < 8 or recipes == null:
		return
	var campaign: CampaignService = _campaign()
	var service: TrainingService = TrainingService.new(campaign, recipes)

	# 場面A: 1〜3個の汎用の特訓は generic_n になり、課題の在庫を個数どおりに消費します。
	var generic_sets: Array = [["tackling_dispossess"], ["tackling_dispossess", "aerial_header"], ["tackling_dispossess", "aerial_header", "stamina_endurance"]]
	var state: CampaignState = _state(campaign, choice, service)
	for index: int in generic_sets.size():
		var task_list: Array = generic_sets[index] as Array
		for task_id: Variant in task_list:
			_grant(state, str(task_id), 1)
		var pv: TrainingPreview = service.preview(state, players[index], _ids(task_list))
		_expect(pv.is_valid(), "汎用%d個は検証を通る: %s" % [index + 1, str(pv.validation_errors)])
		_expect(pv.recipe_id == "generic_%d" % (index + 1), "汎用%d個のレシピIDになる: %s" % [index + 1, pv.recipe_id])
		var result: TrainingCommitResult = service.commit(state, pv)
		_expect(result.ok, "汎用%d個の確定が成功する: %s" % [index + 1, result.error])
		for task_id: Variant in task_list:
			_expect(_int(state.training_inventory.get(StringName(str(task_id)), 0)) == 0, "汎用の消費が個数どおり: " + str(task_id))

	# 場面B: 特別な組み合わせは並び順に依らず同じレシピになり、上がり幅は定義どおりです。
	state = _state(campaign, choice, service)
	_set_stat(state, players[3], "ShotAccuracy", BASE_STAT)
	_grant(state, "finishing_basic", 1)
	_grant(state, "passing_clean", 1)
	var quick: TrainingPreview = service.preview(state, players[3], _ids(["finishing_basic", "passing_clean"]))
	_expect(quick.recipe_id == "quick_finish", "2個の特別なレシピに一致する: " + quick.recipe_id)
	_expect(_int(quick.stat_deltas.get("ShotAccuracy", 0)) == 35, "上がり幅はレシピどおり35: %s" % str(quick.stat_deltas))
	var quick_result: TrainingCommitResult = service.commit(state, quick)
	_expect(quick_result.ok, "特別なレシピの確定が成功する: " + quick_result.error)
	_expect(_stat(state, players[3], "ShotAccuracy") == BASE_STAT + 35, "確定後の能力が予告どおり")
	_expect(_int(quick.after_stats.get("ShotAccuracy", 0)) == _stat(state, players[3], "ShotAccuracy"), "予告の後の値と確定後の値が一致")
	_expect(_int(state.training_inventory.get(&"finishing_basic", 0)) == 0 and _int(state.training_inventory.get(&"passing_clean", 0)) == 0, "特別なレシピは2個とも消費する")
	_grant(state, "passing_clean", 1)
	_grant(state, "finishing_basic", 1)
	var reversed: TrainingPreview = service.preview(state, players[4], _ids(["passing_clean", "finishing_basic"]))
	_expect(reversed.recipe_id == "quick_finish", "並び順を逆にしても同じレシピ: " + reversed.recipe_id)

	# 場面C: 在庫不足は拒否し、状態を変えません。
	state = _state(campaign, choice, service)
	_grant(state, "finishing_basic", 1)
	var before_short: String = TrainingService.state_fingerprint(state)
	var short: TrainingPreview = service.preview(state, players[5], _ids(["finishing_basic", "passing_clean"]))
	_expect(not short.is_valid(), "在庫が足りない予告は無効")
	_expect(not service.commit(state, short).ok, "在庫不足の確定は拒否")
	_expect(TrainingService.state_fingerprint(state) == before_short, "在庫不足の拒否で状態が変わらない")

	# 場面D: 4個は拒否し、同じ週の二重の特訓も拒否します。
	state = _state(campaign, choice, service)
	_grant(state, "finishing_basic", 4)
	var four: TrainingPreview = service.preview(state, players[6], _ids(["finishing_basic", "finishing_basic", "finishing_basic", "finishing_basic"]))
	_expect(not four.is_valid(), "4個の課題は拒否")
	_expect(not service.commit(state, four).ok, "4個の確定は拒否")
	_grant(state, "finishing_basic", 0)
	_grant(state, "passing_clean", 1)
	var first: TrainingPreview = service.preview(state, players[3], _ids(["finishing_basic"]))
	_expect(service.commit(state, first).ok, "同じ週の最初の特訓は成功する")
	var again: TrainingPreview = service.preview(state, players[3], _ids(["passing_clean"]))
	_expect(not again.is_valid(), "同じ週の二重の特訓は予告の段階で拒否")
	_expect(not service.commit(state, again).ok, "同じ週の二重の特訓は確定で拒否")

	# 場面E: 試合側の選手の能力へ実際に反映されることを、TeamState（試合核）で確かめます。
	state = _state(campaign, choice, service)
	_set_stat(state, players[6], "ShotAccuracy", BASE_STAT)
	_grant(state, "finishing_basic", 1)
	_grant(state, "passing_clean", 1)
	var before_match: CampaignState = state.copy()
	var matched: TrainingPreview = service.preview(state, players[6], _ids(["finishing_basic", "passing_clean"]))
	_expect(service.commit(state, matched).ok, "試合側の確かめ用の特訓が成功する")
	_expect(_int(matched.after_stats.get("ShotAccuracy", 0)) == _stat(state, players[6], "ShotAccuracy"), "試合側の確かめ用の予告と確定後の値が一致")
	_check_match_effect(service, before_match, state, choice, players[6])

	# 場面F: 予告の後に状態が変わったら、古い予告として拒否します。
	state = _state(campaign, choice, service)
	_grant(state, "finishing_basic", 1)
	_grant(state, "passing_clean", 1)
	var stale: TrainingPreview = service.preview(state, players[7], _ids(["finishing_basic", "passing_clean"]))
	_grant(state, "tackling_dispossess", 1)
	var stale_before: String = TrainingService.state_fingerprint(state)
	var stale_result: TrainingCommitResult = service.commit(state, stale)
	_expect(not stale_result.ok and stale_result.error.contains("古い"), "古い予告は拒否: " + stale_result.error)
	_expect(TrainingService.state_fingerprint(state) == stale_before, "古い予告の拒否で状態が変わらない")

	_check_clamp(choice, tasks)
	_check_atomic(choice, recipes, campaign)
	_check_save_reload(choice, recipes, campaign)


# {
#   責務: [_check_match_effect: 特訓の結果が、試合核のチーム（TeamState）の選手の正規化した能力へ反映されることを確かめ、元のチームデータが変わらないことも確かめます]
#   処理: [1: 特訓の前の状態から試合用のチームを作る; 2: 特訓後の状態から試合用のチームを作る; 3: 同じ選手の能力の値が上がったことを比べる; 4: 元のチームの辞書が変わっていないことを比べる]
#   引数: [service: 特訓の窓口; before: 特訓の前の状態の複製; state: 特訓済みの状態; choice: 元のチームデータ; pid: 確かめる選手ID]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_match_effect(service: TrainingService, before: CampaignState, state: CampaignState, choice: Dictionary, pid: String) -> void:
	var original_text: String = JSON.stringify(choice)
	var plain: TeamState = TeamState.new(service.build_match_team(before, choice), "HOME", 1, ObservedMatchRandom.new("4242"))
	var trained: TeamState = TeamState.new(service.build_match_team(state, choice), "HOME", 1, ObservedMatchRandom.new("4242"))
	var before_value: float = _normalized(plain, pid, "ShotAccuracy")
	var after_value: float = _normalized(trained, pid, "ShotAccuracy")
	_expect(after_value > before_value, "試合核の選手のシュート精度が上がる: %f -> %f" % [before_value, after_value])
	_expect(is_equal_approx(after_value, StatScale.normalize(_stat(state, pid, "ShotAccuracy"), 0.0)), "試合核の値は保存された能力の値と一致")
	_expect(JSON.stringify(choice) == original_text, "元のチームデータは書き換えない")


# {
#   責務: [_check_clamp: 能力の上限（5500）と下限（0）に収めることと、予告の値が確定後の値と同じことを確かめます]
#   処理: [1: 上限付近の能力に+35を加えて5500に収める; 2: 負の上がり幅で0未満にならないことを確かめる]
#   引数: [choice: 配布版のチームの選択データ; tasks: 課題カタログ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_clamp(choice: Dictionary, tasks: TrainingTaskCatalog) -> void:
	var campaign: CampaignService = _campaign()
	var service: TrainingService = TrainingService.new(campaign, _recipes(tasks))
	var state: CampaignState = _state(campaign, choice, service)
	var pid: String = _player_ids(choice)[0]
	_set_stat(state, pid, "ShotAccuracy", 5480)
	_grant(state, "finishing_basic", 1)
	_grant(state, "passing_clean", 1)
	var pv: TrainingPreview = service.preview(state, pid, _ids(["finishing_basic", "passing_clean"]))
	_expect(_int(pv.after_stats.get("ShotAccuracy", 0)) == 5500, "上限は5500に収まる: %s" % str(pv.after_stats.get("ShotAccuracy")))
	_expect(service.commit(state, pv).ok, "上限付近の確定が成功する")
	_expect(_stat(state, pid, "ShotAccuracy") == 5500, "上限の確定後の値は5500")


# {
#   責務: [_check_review_fixes: 登録の全員検査、能力値が数であること、上限で切った後の増減、型の抽選の確率、型の確率の合計の検証を確かめます]
#   処理: [1: ID の無い選手を含む登録が1人も加えないことを確かめる; 2: 能力値が文字列の選手の予告が不正になり確定できないことを確かめる; 3: 上限で切った後の増減が能力の差と一致することを確かめる; 4: 型の抽選が確率の累積どおりに一つだけ選ぶことを確かめる; 5: 型の確率の合計が1を超えるレシピを拒否することを確かめる]
#   引数: [choice: 配布版のチームの選択データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_review_fixes(choice: Dictionary) -> void:
	var tasks: TrainingTaskCatalog = _tasks()
	var recipes: TrainingRecipeCatalog = _recipes(tasks)
	if recipes == null:
		_expect(false, "レシピが読める")
		return
	var campaign: CampaignService = _campaign()
	var service: TrainingService = TrainingService.new(campaign, recipes)
	var players: Array[String] = _player_ids(choice)

	var fresh: CampaignState = (campaign.create_campaign(CAMPAIGN_ID + "_atomic", CAMPAIGN_SEED + 1, 1, str(choice.get("id", "")), "league_main")["state"] as CampaignState)
	var bad: Dictionary = choice.duplicate(true)
	var starters: Array = (bad["starters"] as Array).duplicate(true)
	# 実在する記録の選手IDだけを空にして、最後に入れます（登録の途中で失敗する形）。
	var blank_id: Dictionary = (starters[0] as Dictionary).duplicate(true)
	((blank_id["raw"] as Dictionary))["ID"] = ""
	starters.append(blank_id)
	bad["starters"] = starters
	var before_count: int = fresh.player_campaign_states.size()
	_expect(service.register_team(fresh, bad) != OK, "ID の無い選手がいれば登録を拒否する")
	_expect(fresh.player_campaign_states.size() == before_count, "拒否された登録では1人も追加しない")

	var text_state: CampaignState = _state(campaign, choice, service)
	var pid: String = players[0]
	_grant(text_state, "finishing_basic", 1)
	((text_state.player_campaign_states[pid] as Dictionary)["stats"] as Dictionary)["Mental"] = "abc"
	var text_preview: TrainingPreview = service.preview(text_state, pid, _ids(["finishing_basic"]))
	_expect(not text_preview.is_valid(), "能力値が数でない選手は予告が不正になる")
	_expect(not service.commit(text_state, text_preview).ok, "能力値が数でない選手は確定できない")

	var capped: CampaignState = _state(campaign, choice, service)
	_set_stat(capped, pid, "ShotAccuracy", 5480)
	_grant(capped, "finishing_basic", 1)
	_grant(capped, "passing_clean", 1)
	var capped_preview: TrainingPreview = service.preview(capped, pid, _ids(["finishing_basic", "passing_clean"]))
	var consistent: bool = true
	for key: Variant in capped_preview.stat_deltas:
		var gap: int = _int(capped_preview.after_stats[key]) - _int(capped_preview.before_stats[key])
		consistent = consistent and (capped_preview.stat_deltas[key] as int) == gap
	_expect(consistent and _int(capped_preview.stat_deltas.get("ShotAccuracy", 0)) == 20, "表示の増減は上限で切った後の増減（after - before）と一致する")

	var chosen: Dictionary = {"A": 0, "B": 0, "none": 0}
	for index: int in 1000:
		var picked: String = TrainingService.pick_type_shift({"B": 0.3, "A": 0.2}, float(index) / 1000.0)
		var label: String = picked if not picked.is_empty() else "none"
		chosen[label] = (chosen[label] as int) + 1
	var counted: bool = (chosen["A"] as int) == 200 and (chosen["B"] as int) == 300 and (chosen["none"] as int) == 500
	_expect(counted, "型の抽選は確率の累積どおりに一つだけ選ぶ: %s" % str(chosen))
	var over: String = CUSTOM_TEXT.replace("{\"ストライカー\":0.5}", "{\"ストライカー\":0.6,\"アタッカー\":0.6}")
	var over_result: Dictionary = TrainingRecipeCatalog.parse(over, tasks)
	_expect(not (over_result["ok"] as bool) and str(over_result["error"]).contains("合計"), "型の確率の合計が1を超えるレシピを拒否する")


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
#   責務: [_check_match_team_shape: 状態の形が不正な選手は試合へ0を渡さず元のチームデータの値で渡すことを確かめます]
#   処理: [1: 能力の一つを文字列にした選手の状態を作る; 2: 試合用のチームを作り、その選手の値が元のチームデータと同じか確かめる]
#   引数: [choice: 配布版のチームの選択データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_match_team_shape(choice: Dictionary) -> void:
	var campaign: CampaignService = _campaign()
	var service: TrainingService = TrainingService.new(campaign, _recipes(_tasks()))
	var state: CampaignState = _state(campaign, choice, service)
	var pid: String = _player_ids(choice)[0]
	((state.player_campaign_states[pid] as Dictionary)["stats"] as Dictionary)["Mental"] = "abc"
	var original: Variant = _match_raw(choice, pid, "Mental")
	var built: Dictionary = service.build_match_team(state, choice)
	var same_value: bool = str(_match_raw(built, pid, "Mental")) == str(original)
	_expect(original != null and same_value, "能力が数でない選手は元のチームデータの値で試合へ渡す（0を渡さない）")


# {
#   責務: [_check_type_commit_path: 確定の経路でも型の抽選が乱数1回の累積で決まることを確かめます]
#   処理: [1: 型の抽選が二つあるレシピを作る; 2: 種を変えて30回確定し、各回の型が「乱数を1回引いて累積で選んだ型」と一致するか確かめる]
#   引数: [choice: 配布版のチームの選択データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_type_commit_path(choice: Dictionary) -> void:
	var tasks: TrainingTaskCatalog = _tasks()
	var shift_text: String = CUSTOM_TEXT.replace("\"recipes\":[", "\"recipes\":[{\"id\":\"shift\",\"requires\":[\"tackling_dispossess\",\"aerial_header\",\"defending_interception\"],\"stat_deltas\":{\"Mental\":1},\"type_shift\":{\"アタッカー\":0.3,\"ストライカー\":0.3}},")
	var loaded: Dictionary = TrainingRecipeCatalog.parse(shift_text, tasks)
	_expect(loaded["ok"] as bool, "型の抽選の試験用レシピが検証を通る: " + str(loaded["error"]))
	if not (loaded["ok"] as bool):
		return
	var shifts: Dictionary = {"アタッカー": 0.3, "ストライカー": 0.3}
	var campaign: CampaignService = _campaign()
	var service: TrainingService = TrainingService.new(campaign, loaded["catalog"] as TrainingRecipeCatalog)
	var pid: String = _player_ids(choice)[0]
	var matched: int = 0
	for index: int in 30:
		var state: CampaignState = _state(campaign, choice, service)
		state.seed = CAMPAIGN_SEED + index
		(state.player_campaign_states[pid] as Dictionary)["player_type"] = "未定"
		_grant(state, "tackling_dispossess", 1)
		_grant(state, "aerial_header", 1)
		_grant(state, "defending_interception", 1)
		var preview: TrainingPreview = service.preview(state, pid, _ids(["tackling_dispossess", "aerial_header", "defending_interception"]))
		var rng: RandomNumberGenerator = CampaignRandomStream.create(state.seed, state.season, state.week_index, StringName(TrainingService.ROLL_PREFIX + preview.deterministic_roll_key))
		var expected: String = TrainingService.pick_type_shift(shifts, rng.randf())
		if expected.is_empty():
			expected = "未定"
		var committed: TrainingCommitResult = service.commit(state, preview)
		var actual: String = str((state.player_campaign_states[pid] as Dictionary)["player_type"])
		if committed.ok and actual == expected:
			matched += 1
	_expect(matched == 30, "確定の型は乱数1回の累積で決まる（一致 %d/30）" % matched)


# {
#   責務: [_check_custom_rules: 試験専用のレシピで、負の上がり幅の下限・消費しない課題・技と型の抽選の再現性と、確率0と1の扱いを確かめます]
#   処理: [1: 試験用のレシピを読む; 2: 負の上がり幅で0未満にならないことを確かめる; 3: 消費しない課題が在庫に残ることを確かめる; 4: 同じ状態の複製で同じ技と型になることを確かめる; 5: 確率1は必ず付き、0は付かないことを確かめる]
#   引数: [choice: 配布版のチームの選択データ]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_custom_rules(choice: Dictionary) -> void:
	var tasks: TrainingTaskCatalog = _tasks()
	var loaded: Dictionary = TrainingRecipeCatalog.parse(CUSTOM_TEXT, tasks)
	_expect(loaded["ok"] as bool, "試験用のレシピが検証を通る: " + str(loaded["error"]))
	if not (loaded["ok"] as bool):
		return
	var campaign: CampaignService = _campaign()
	var service: TrainingService = TrainingService.new(campaign, loaded["catalog"] as TrainingRecipeCatalog)
	var state: CampaignState = _state(campaign, choice, service)
	var players: Array[String] = _player_ids(choice)

	# 負の上がり幅は0で止まり、消費しない課題は在庫に残ります。
	_set_stat(state, players[0], "Mental", 10)
	_grant(state, "tackling_dispossess", 1)
	var drain: TrainingPreview = service.preview(state, players[0], _ids(["tackling_dispossess"]))
	_expect(service.commit(state, drain).ok, "負の上がり幅の確定が成功する")
	_expect(_stat(state, players[0], "Mental") == 0, "下限は0に収まる: %d" % _stat(state, players[0], "Mental"))
	_grant(state, "defending_interception", 1)
	var keep: TrainingPreview = service.preview(state, players[1], _ids(["defending_interception"]))
	_expect(keep.recipe_id == "keep", "消費しないレシピに一致する")
	_expect(service.commit(state, keep).ok, "消費しないレシピの確定が成功する")
	_expect(_int(state.training_inventory.get(&"defending_interception", 0)) == 1, "消費しない課題は在庫に残る")

	# 同じ状態の複製では、技と型の抽選が同じ結果になります。
	var state_a: CampaignState = _state(campaign, choice, service)
	_grant(state_a, "aerial_header", 1)
	var state_b: CampaignState = state_a.copy()
	var pv_a: TrainingPreview = service.preview(state_a, players[2], _ids(["aerial_header"]))
	var pv_b: TrainingPreview = service.preview(state_b, players[2], _ids(["aerial_header"]))
	var result_a: TrainingCommitResult = service.commit(state_a, pv_a)
	var result_b: TrainingCommitResult = service.commit(state_b, pv_b)
	_expect(result_a.ok and result_b.ok, "同じ状態の確定が両方成功する")
	_expect(str(result_a.applied_skills) == str(result_b.applied_skills), "同じ状態なら同じ技の結果: %s / %s" % [str(result_a.applied_skills), str(result_b.applied_skills)])
	_expect(result_a.player_type_after == result_b.player_type_after, "同じ状態なら同じ型の結果")

	# 確率1の技は必ず付き、0の技は付きません。
	var state_c: CampaignState = _state(campaign, choice, service)
	_grant(state_c, "passing_clean", 1)
	var sure: TrainingPreview = service.preview(state_c, players[3], _ids(["passing_clean"]))
	var sure_result: TrainingCommitResult = service.commit(state_c, sure)
	_expect(sure_result.ok, "確率の試験の確定が成功する")
	_expect(sure_result.applied_skills.has("ダイレクトボレー"), "確率1の技は必ず付く")
	_expect(not sure_result.applied_skills.has("スライドフィニッシュ"), "確率0の技は付かない")


# {
#   責務: [_check_atomic: 途中の差し込み口が失敗した時に、在庫・由来・能力・今週の記録が一切変わらないことを確かめます]
#   処理: [1: 疲労の記録だけ失敗する窓口を作る; 2: 課題を用意して予告を作る; 3: 確定の失敗と状態の不変を確かめる]
#   引数: [choice: 配布版のチームの選択データ; recipes: レシピのカタログ; campaign: 週の進行サービス]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_atomic(choice: Dictionary, recipes: TrainingRecipeCatalog, campaign: CampaignService) -> void:
	var service: TrainingService = TrainingService.new(campaign, recipes, FailingHooks.new())
	var state: CampaignState = _state(campaign, choice, service)
	var pid: String = _player_ids(choice)[0]
	_grant(state, "finishing_basic", 1)
	_grant(state, "passing_clean", 1)
	var before: String = TrainingService.state_fingerprint(state)
	var pv: TrainingPreview = service.preview(state, pid, _ids(["finishing_basic", "passing_clean"]))
	var result: TrainingCommitResult = service.commit(state, pv)
	_expect(not result.ok, "差し込み口の失敗で確定は拒否")
	_expect(TrainingService.state_fingerprint(state) == before, "途中の失敗で在庫・由来・能力・今週の記録が変わらない")
	_expect(campaign.can_train_player(state, pid), "途中の失敗の後も未特訓のまま")


# {
#   責務: [_check_save_reload: 保存して読み直した後も、照合の値・今週の特訓済み・試合側の能力が保たれることを確かめます]
#   処理: [1: 特訓を1件確定する; 2: 保存の辞書をJSONへ通して読み直す; 3: 照合の値が同じか、特訓済みが保たれるか、試合側の値が同じかを比べる]
#   引数: [choice: 配布版のチームの選択データ; recipes: レシピのカタログ; campaign: 週の進行サービス]
#   戻り値: [void: 条件を _expect で記録します]
# }
func _check_save_reload(choice: Dictionary, recipes: TrainingRecipeCatalog, campaign: CampaignService) -> void:
	var service: TrainingService = TrainingService.new(campaign, recipes)
	var state: CampaignState = _state(campaign, choice, service)
	var pid: String = _player_ids(choice)[2]
	_set_stat(state, pid, "ShotAccuracy", BASE_STAT)
	_grant(state, "finishing_basic", 1)
	_grant(state, "passing_clean", 1)
	var before_save: CampaignState = state.copy()
	var result: TrainingCommitResult = service.commit(state, service.preview(state, pid, _ids(["finishing_basic", "passing_clean"])))
	_expect(result.ok, "保存の試験用の特訓が成功する: " + result.error)
	var before_hash: String = TrainingService.state_fingerprint(state)
	var json_text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(json_text))
	_expect(decoded["ok"] as bool, "保存した状態を読み直せる: " + str(decoded["error"]))
	if not (decoded["ok"] as bool):
		return
	var reloaded: CampaignState = decoded["state"] as CampaignState
	_expect(TrainingService.state_fingerprint(reloaded) == before_hash, "読み直した後も照合の値が変わらない")
	_expect(not campaign.can_train_player(reloaded, pid), "読み直した後も今週の特訓済みの制約が保たれる")
	var again: TrainingPreview = service.preview(reloaded, pid, _ids(["finishing_basic"]))
	_expect(not again.is_valid(), "読み直した後の二重の特訓は拒否")
	var plain: TeamState = TeamState.new(service.build_match_team(before_save, choice), "HOME", 1, ObservedMatchRandom.new("4243"))
	var restored: TeamState = TeamState.new(service.build_match_team(reloaded, choice), "HOME", 1, ObservedMatchRandom.new("4243"))
	_expect(is_equal_approx(_normalized(restored, pid, "ShotAccuracy"), StatScale.normalize(BASE_STAT + 35, 0.0)), "読み直した後も試合側の能力が保たれる")
	_expect(_normalized(restored, pid, "ShotAccuracy") > _normalized(plain, pid, "ShotAccuracy"), "読み直した後も特訓の効果が試合側に残る")


# {
#   責務: [_tasks: 配布版の課題カタログを読みます]
#   処理: [1: 既定の場所から読み、成功したカタログを返す]
#   引数: []
#   戻り値: [TrainingTaskCatalog: 課題カタログ（失敗時は null）]
# }
func _tasks() -> TrainingTaskCatalog:
	var loaded: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	return loaded["catalog"] as TrainingTaskCatalog if (loaded["ok"] as bool) else null


# {
#   責務: [_recipes: 配布版のレシピのカタログを読みます]
#   処理: [1: 課題カタログで検証しながら読む; 2: 成功したカタログを返す]
#   引数: [tasks: 課題カタログ]
#   戻り値: [TrainingRecipeCatalog: レシピのカタログ（失敗時は null）]
# }
func _recipes(tasks: TrainingTaskCatalog) -> TrainingRecipeCatalog:
	if tasks == null:
		return null
	var loaded: Dictionary = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks)
	return loaded["catalog"] as TrainingRecipeCatalog if (loaded["ok"] as bool) else null


# {
#   責務: [_campaign: 試験用の週の進行サービスを作ります（公式戦の日程は空）]
#   処理: [1: 空のリーグから日程を作る; 2: 進行サービスを作る]
#   引数: []
#   戻り値: [CampaignService: 試験用の週の進行サービス]
# }
func _campaign() -> CampaignService:
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	return CampaignService.new(CampaignCalendar.new(league))


# {
#   責務: [_state: 試験用のキャンペーンを作り、チームの選手を登録します]
#   処理: [1: 配布版のクラブIDでキャンペーンを作る; 2: 選手を登録する; 3: 状態を返す]
#   引数: [campaign: 週の進行サービス; choice: 配布版のチームの選択データ; service: 登録に使う窓口]
#   戻り値: [CampaignState: 登録済みの新しい状態]
# }
func _state(campaign: CampaignService, choice: Dictionary, service: TrainingService) -> CampaignState:
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, str(choice.get("id", "")), "league_main")
	_expect(created["ok"] as bool, "試験用のキャンペーンを作れる: " + str(created["error"]))
	var state: CampaignState = created["state"] as CampaignState
	_expect(service.register_team(state, choice) == OK, "チームの選手を登録できる")
	return state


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
	state.training_inventory[key] = _int(state.training_inventory.get(key, 0)) + count


# {
#   責務: [_set_stat: 選手の能力の値を試験用に書き換えます]
#   処理: [1: 選手の状態の能力の辞書へ値を書く]
#   引数: [state: キャンペーンの状態; pid: 選手ID; key: 能力キー; value: 値]
#   戻り値: [void]
#   副作用: [state の選手の能力を書き換えます]
# }
func _set_stat(state: CampaignState, pid: String, key: String, value: int) -> void:
	var player: Dictionary = state.player_campaign_states[pid] as Dictionary
	(player["stats"] as Dictionary)[key] = value


# {
#   責務: [_stat: 選手の能力の値を整数で読みます]
#   処理: [1: 選手の状態の能力の辞書から読む]
#   引数: [state: キャンペーンの状態; pid: 選手ID; key: 能力キー]
#   戻り値: [int: 能力の値（無ければ0）]
# }
func _stat(state: CampaignState, pid: String, key: String) -> int:
	var player: Dictionary = state.player_campaign_states[pid] as Dictionary
	return TrainingService.whole_value((player["stats"] as Dictionary).get(key, 0))


# {
#   責務: [_normalized: 試合核のチームから、選手の正規化した能力を読みます]
#   処理: [1: 選手IDが一致する選手の定義を探す; 2: 正規化した能力を返す]
#   引数: [team: 試合核のチーム; pid: 選手ID; key: 能力キー]
#   戻り値: [float: 0〜1の能力値（見つからなければ-1）]
# }
func _normalized(team: TeamState, pid: String, key: String) -> float:
	for player: PlayerState in team.players:
		if str(player.definition.raw.get("ID", "")) == pid:
			return player.definition.normalized_stats[key] as float
	return -1.0


# {
#   責務: [_player_ids: 先発の選手IDを順に集めます]
#   処理: [1: 先発の各レコードからIDを読む]
#   引数: [choice: チームの選択データ]
#   戻り値: [Array[String]: 先発の選手IDの一覧]
# }
func _player_ids(choice: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for record: Variant in choice.get("starters", []) as Array:
		ids.append(str(((record as Dictionary)["raw"] as Dictionary).get("ID", "")))
	return ids


# {
#   責務: [_ids: 課題IDの配列を StringName の型付き配列にします]
#   処理: [1: 各要素を StringName にして詰める]
#   引数: [values: 課題IDの一覧]
#   戻り値: [Array[StringName]: 型付きの課題ID一覧]
# }
func _ids(values: Array) -> Array[StringName]:
	var result: Array[StringName] = []
	for value: Variant in values:
		result.append(StringName(str(value)))
	return result


# {
#   責務: [_int: 保存の読み直しで実数になり得る値を整数として読みます]
#   処理: [1: TrainingService.whole_value へ委ねる]
#   引数: [value: 読む値]
#   戻り値: [int: 整数の値（変換できない時は0）]
# }
func _int(value: Variant) -> int:
	return TrainingService.whole_value(value)


# {
#   責務: [_expect: 検査の条件を数え、満たさない時は理由を表示します]
#   処理: [1: 検査の数を増やす; 2: 条件が偽なら失敗を増やして理由を表示する]
#   引数: [condition: 満たすべき条件; message: 理由]
#   戻り値: [void]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("検査の失敗: " + message)
		print("検査の失敗: " + message)
