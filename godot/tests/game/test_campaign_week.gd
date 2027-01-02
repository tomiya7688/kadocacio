# {
#   責務: [test_campaign_week: キャンペーンの週進行（公式戦・特訓の記録、advance_weekの拒否と固定順、乱数の流れ、保存と読込、未来の版と不正なIDの拒否、保存できない値の拒否、encodeとdecodeの複製、headlessでの実行）を14件の試験で確かめます]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _case_failures: 試験ごとの失敗数]
#   補足: [GUIを使わずにSceneTreeのスクリプトとして実行します。保存の試験は一時フォルダだけを使い、終わりに消します]
# }
extends SceneTree

const CAMPAIGN_ID: String = "camp_test_1"
const CLUB_ID: String = "club_a"

var _assertions: int = 0
var _failures: int = 0
var _case_failures: int = 0


# {
#   責務: [_initialize: 14件の試験を順に実行し、結果を出力して終了コードを決めます]
#   処理: [1: 試験を番号順に呼ぶ; 2: 各試験の失敗数を出力する; 3: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _initialize() -> void:
	_run_case(1, "official無し週はadvanceできて週が進む", _test_01_advance_without_official)
	_run_case(2, "official未消化ならadvanceは拒否され状態は変わらない", _test_02_advance_rejected_when_unplayed)
	_run_case(3, "match完了後はadvanceでき次週の公式戦が入る", _test_03_advance_after_match)
	_run_case(4, "同一週の2試合目は拒否される", _test_04_second_match_rejected)
	_run_case(5, "同一選手の2回目の特訓は拒否され、週が変わると戻る", _test_05_training_once_per_week)
	_run_case(6, "保存して読み込んだ後も特訓済みの選手と値が保たれる", _test_06_save_load_keeps_values)
	_run_case(7, "同じ入力で2回advanceした結果が一致し、乱数の種が安定する", _test_07_same_input_same_result)
	_run_case(8, "週の処理の順序が固定され、失敗で中断しても状態は変わらない", _test_08_phase_order_fixed)
	_run_case(9, "未来のformat_versionと不正なIDを拒否し、保存済みファイルを上書きしない", _test_09_reject_future_and_bad_id)
	_run_case(10, "GUIの無いheadlessで全試験が動く", _test_10_headless)
	_run_case(11, "同じ週の複数の公式戦は日とIDの順に一つずつ返され、翌週へ繰り越して全部消化できる", _test_11_carry_over_fixtures)
	_run_case(12, "新しいキャンペーンは第1週の公式戦を入れ、不正なIDと空のクラブを拒否する", _test_12_create_campaign)
	_run_case(13, "JSONで値が変わる状態（NaN・無限大・辞書キー・StringName等）は理由つきで保存を拒否し、元のファイルを残す", _test_13_unsafe_values_refused)
	_run_case(14, "encodeとdecodeの結果を書き換えても元の状態へ漏れない", _test_14_encode_decode_copy_values)
	print("KADOCALCIO_CAMPAIGN_WEEK_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_run_case: 一件の試験を実行し、その件の結果を出力します]
#   処理: [1: 失敗数を0にする; 2: 試験を呼ぶ; 3: 失敗の有無を件ごとに出力する]
#   引数: [number: 試験の番号; title: 試験の題; body: 試験の関数]
#   戻り値: [void: 結果を出力します]
# }
func _run_case(number: int, title: String, body: Callable) -> void:
	var before: int = _failures
	body.call()
	var case_result: String = "PASS" if _failures == before else "FAIL"
	print("CAMPAIGN_WEEK_CASE %02d %s: %s" % [number, case_result, title])


# {
#   責務: [_expect: 一つの条件を数え、満たされなければ失敗として記録します]
#   処理: [1: 検査数を1増やす; 2: 条件が偽なら失敗数を増やし、内容を出力する]
#   引数: [condition: 満たすべき条件; detail: 失敗時に示す内容]
#   戻り値: [void: 失敗の記録だけを行います]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("  assertion failed: " + detail)


# {
#   責務: [_fixture: リーグの試合の辞書を作ります（既存の日程と同じキーを持ちます）]
#   処理: [1: 年1・指定の日・ホームとアウェイ・消化の有無を詰める]
#   引数: [fixture_id: 試合ID; day: 日（1始まり）; home_id: ホームのチームID; away_id: アウェイのチームID; played: 消化済みか]
#   戻り値: [Dictionary: 試合の辞書]
# }
func _fixture(fixture_id: String, day: int, home_id: String, away_id: String, played: bool = false) -> Dictionary:
	return {"id": fixture_id, "year": 1, "day": day, "home_id": home_id, "away_id": away_id, "played": played}


# {
#   責務: [_league: 試合の一覧を持つリーグ状態を作ります（既存のリーグ状態の日程だけを使います）]
#   処理: [1: リーグ状態を作る; 2: 年と試合の一覧を入れる]
#   引数: [fixtures: 試合辞書の配列]
#   戻り値: [LeagueSeasonState: 読取専用に使うリーグ状態]
# }
func _league(fixtures: Array) -> LeagueSeasonState:
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.fixtures = fixtures
	return league


# {
#   責務: [_state: 試験用の初期状態を作ります]
#   処理: [1: ID・乱数の種・季・週・クラブを決める; 2: 今週の公式戦はカレンダーから設定する]
#   引数: [calendar: 公式戦を読むカレンダー]
#   戻り値: [CampaignState: 第1週の状態]
# }
func _state(calendar: CampaignCalendar) -> CampaignState:
	var state: CampaignState = CampaignState.new()
	state.campaign_id = CAMPAIGN_ID
	state.seed = 12345
	state.season = 1
	state.week_index = 0
	state.club_id = CLUB_ID
	state.competition_state_id = "league_main"
	state.week.official_fixture_id = calendar.official_fixture_id(state.season, state.week_index, state.club_id)
	return state


# {
#   責務: [_temp_root: 試験ごとに一意な一時フォルダのOS絶対パスを返します]
#   処理: [1: 時刻のマイクロ秒を名前に入れる]
#   引数: []
#   戻り値: [String: 一時フォルダのパス（まだ作らない）]
# }
func _temp_root() -> String:
	return OS.get_temp_dir().replace("\\", "/").path_join("kadocacio_campaign_test_%d" % Time.get_ticks_usec())


# {
#   責務: [_remove_tree: 試験で作った一時フォルダを中身ごと消します]
#   処理: [1: 存在しなければ何もしない; 2: 中の項目を再帰的に消す; 3: フォルダ自体を消す]
#   引数: [path: 消すフォルダのOS絶対パス]
#   戻り値: [void: 一時フォルダを消します]
#   副作用: [指定のフォルダの中身を削除します（試験が作った一時フォルダだけを渡すこと）]
# }
func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir: DirAccess = DirAccess.open(path)
	dir.include_hidden = true
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if name != "." and name != "..":
			var child: String = path.path_join(name)
			if dir.current_is_dir():
				_remove_tree(child)
			else:
				DirAccess.remove_absolute(child)
		name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)


# {
#   責務: [_plain_text: 状態の保存形式の辞書を比べるための表示文字列を返します（失敗時の説明用）]
#   処理: [1: 状態を保存形式へ変える; 2: JSON風の文字列にする]
#   引数: [state: 状態]
#   戻り値: [String: 保存形式のJSON文字列]
# }
func _plain_text(state: CampaignState) -> String:
	return JSON.stringify(CampaignSaveCodec.encode(state))


# {
#   責務: [_test_01_advance_without_official: 公式戦の無い週は進められて、次の週になることを確かめます]
#   処理: [1: 2週目にだけ公式戦がある日程を作る; 2: 第1週からadvanceする; 3: 週の番号と今週の試合の印を確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_01_advance_without_official() -> void:
	# 公式戦は第3週（20日目）だけにあり、第1週には無い状態です。
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([_fixture("fx_late", 20, CLUB_ID, "rival")]))
	var service: CampaignService = CampaignService.new(calendar)
	var state: CampaignState = _state(calendar)
	_expect(state.week.official_fixture_id == "", "week 0 has no official fixture")
	var result: CampaignAdvanceResult = service.advance_week(state)
	_expect(result.ok, "advance succeeds without an official fixture")
	_expect(state.week_index == 1, "week_index becomes 1")
	_expect(result.week_index_before == 0 and result.week_index_after == 1, "result reports the week change")
	_expect(state.week.match_completed == false, "new week starts without a completed match")


# {
#   責務: [_test_02_advance_rejected_when_unplayed: 公式戦が未消化なら進められず、状態が変わらないことを確かめます]
#   処理: [1: 第1週に公式戦を置く; 2: advanceの拒否と理由を確かめる; 3: 保存形式の文字列が前後で同じか確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_02_advance_rejected_when_unplayed() -> void:
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([_fixture("fx1", 3, CLUB_ID, "rival")]))
	var service: CampaignService = CampaignService.new(calendar)
	var state: CampaignState = _state(calendar)
	var before: String = _plain_text(state)
	var result: CampaignAdvanceResult = service.advance_week(state)
	_expect(not result.ok, "advance is rejected while the official fixture is unplayed")
	_expect(result.error == ERR_UNAVAILABLE, "rejection uses ERR_UNAVAILABLE")
	_expect(_plain_text(state) == before, "rejected advance leaves the state unchanged")
	_expect(service.can_play_match(state), "the official match is still playable")


# {
#   責務: [_test_03_advance_after_match: 公式戦を完了すると進められ、次の週の公式戦が入ることを確かめます]
#   処理: [1: 第1週と第2週に公式戦を置く; 2: 第1週の試合を完了にする; 3: advanceし次週の公式戦IDを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_03_advance_after_match() -> void:
	var league: LeagueSeasonState = _league([
		_fixture("fx1", 3, CLUB_ID, "rival"),
		_fixture("fx2", 10, "rival", CLUB_ID),
	])
	var calendar: CampaignCalendar = CampaignCalendar.new(league)
	var service: CampaignService = CampaignService.new(calendar)
	var state: CampaignState = _state(calendar)
	_expect(service.mark_match_completed(state, "fx1") == OK, "the official match is marked completed")
	# リーグ側でも消化済みにしてから進めます（未消化のままだと、日程は繰り越しとして同じ試合を返すため）。
	_set_played(league, "fx1")
	var result: CampaignAdvanceResult = service.advance_week(state)
	_expect(result.ok, "advance succeeds after the match")
	_expect(state.week_index == 1, "week_index becomes 1 after the match")
	_expect(state.week.official_fixture_id == "fx2", "the next week takes its official fixture from the calendar")
	_expect(result.official_fixture_id == "fx2", "the result reports the next official fixture")
	_expect(not state.week.match_completed, "the next week starts unplayed")


# {
#   責務: [_test_04_second_match_rejected: 同じ週に2試合目を行えないことを確かめます]
#   処理: [1: 今週の公式戦を完了にする; 2: 2試合目の可否と、別のIDや同じIDでの記録を確かめる; 3: 不一致のIDは別の週でも拒否されることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_04_second_match_rejected() -> void:
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([_fixture("fx1", 3, CLUB_ID, "rival")]))
	var service: CampaignService = CampaignService.new(calendar)
	var state: CampaignState = _state(calendar)
	_expect(service.can_play_match(state), "a match is playable at first")
	_expect(service.mark_match_completed(state, "other") == ERR_INVALID_PARAMETER, "an id that is not this week's official fixture is refused")
	_expect(service.mark_match_completed(state, "fx1") == OK, "the official match is completed")
	_expect(not service.can_play_match(state), "no second match can be played in the same week")
	_expect(service.mark_match_completed(state, "fx1") == ERR_ALREADY_IN_USE, "a second match in the same week is refused")
	_expect(service.mark_match_completed(state, "other") == ERR_ALREADY_IN_USE, "a second match with another id is refused")


# {
#   責務: [_test_05_training_once_per_week: 同じ選手は1週に1回だけ特訓でき、次の週で再び可能になることを確かめます]
#   処理: [1: 選手p1を特訓する; 2: 2回目を拒否し、p2は可能なことを確かめる; 3: 空のIDを拒否する; 4: 公式戦の無い週を進めて、p1が再び可能になることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_05_training_once_per_week() -> void:
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([]))
	var service: CampaignService = CampaignService.new(calendar)
	var state: CampaignState = _state(calendar)
	_expect(service.can_train_player(state, "p1"), "p1 can train at first")
	_expect(service.mark_player_trained(state, "p1") == OK, "p1 training is recorded")
	_expect(not service.can_train_player(state, "p1"), "p1 cannot train twice in the same week")
	_expect(service.mark_player_trained(state, "p1") == ERR_ALREADY_EXISTS, "a second training for p1 is refused")
	_expect(service.can_train_player(state, "p2"), "another player can still train")
	_expect(service.mark_player_trained(state, "") == ERR_INVALID_PARAMETER, "an empty player id is refused")
	_expect(service.advance_week(state).ok, "the week advances when no official fixture is pending")
	_expect(service.can_train_player(state, "p1"), "p1 can train again in the next week")


# {
#   責務: [_test_06_save_load_keeps_values: 保存して読み込んでも値が保たれ、小数表記の整数も戻ることを確かめます]
#   処理: [1: 64ビットの最大のseedと在庫・特訓・通知・選手の状態を入れて保存する; 2: 読み込んで各値を比べる; 3: 形式版と季を小数表記にした辞書も整数へ戻ることを確かめる; 4: 一時フォルダを消す]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_06_save_load_keeps_values() -> void:
	var root: String = _temp_root()
	var store: CampaignSaveStore = CampaignSaveStore.new(root)
	var state: CampaignState = CampaignState.new()
	state.campaign_id = CAMPAIGN_ID
	state.seed = 9223372036854775807
	state.season = 2
	state.week_index = 5
	state.club_id = CLUB_ID
	state.competition_state_id = "league_main"
	state.week.official_fixture_id = "fx_saved"
	state.week.trained_player_ids = ["p1", "p2"]
	state.week.rested_player_ids = ["p3"]
	state.week.pending_notifications = [{"kind": "training_done"}]
	state.training_inventory = {&"finishing_basic": 2}
	state.player_campaign_states["p1"] = {"potential": 0.5}
	state.club_state = {"budget": 100.5}
	var saved: Dictionary = store.save(state)
	_expect((saved["ok"] as bool), "the campaign is saved: " + str(saved["error"]))
	var loaded: Dictionary = store.load(CAMPAIGN_ID)
	_expect((loaded["ok"] as bool), "the campaign is loaded: " + str(loaded["error"]))
	if (loaded["ok"] as bool):
		var restored: CampaignState = loaded["state"] as CampaignState
		_expect(restored.week.trained_player_ids == ["p1", "p2"], "trained_player_ids survive save and load")
		_expect(restored.week.rested_player_ids == ["p3"], "rested_player_ids survive save and load")
		_expect(restored.seed == 9223372036854775807, "the 64-bit seed survives as text")
		_expect(restored.season == 2 and restored.week_index == 5, "season and week_index survive")
		_expect((restored.training_inventory.get(&"finishing_basic", 0) == 2) as bool, "the inventory survives")
		_expect((restored.player_campaign_states.get("p1") == {"potential": 0.5}) as bool, "player states survive")
		_expect((restored.club_state == {"budget": 100.5}) as bool, "club_state survives")
		_expect((restored.week.pending_notifications == [{"kind": "training_done"}]) as bool, "notifications survive")
	# 小数表記の整数（JSONで2.0と書かれた季や版）も整数へ戻ることを確かめます。
	var payload: Dictionary = CampaignSaveCodec.encode(state)
	payload["format_version"] = 1.0
	payload["season"] = 2.0
	var decoded: Dictionary = CampaignSaveCodec.decode(payload)
	_expect((decoded["ok"] as bool), "integral floats are accepted")
	if (decoded["ok"] as bool):
		_expect((decoded["state"] as CampaignState).season == 2, "a float 2.0 season is restored as the integer 2")
	_remove_tree(root)


# {
#   責務: [_test_07_same_input_same_result: 同じ入力の2回のadvanceが同じ結果になり、乱数の種が安定していることを確かめます]
#   処理: [1: 乱数を使う差し込み口を一つ置く; 2: 同じ初期状態を2つ作って別々にadvanceする; 3: 保存形式の結果を比べる; 4: 既知の種の値と、季・サブシステムによる違いを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_07_same_input_same_result() -> void:
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([]))
	var first: CampaignState = _state(calendar)
	var second: CampaignState = _state(calendar)
	var first_service: CampaignService = CampaignService.new(calendar, {&"autonomous_training": DrawPhase.new(&"autonomous_training")})
	var second_service: CampaignService = CampaignService.new(calendar, {&"autonomous_training": DrawPhase.new(&"autonomous_training")})
	var first_result: CampaignAdvanceResult = first_service.advance_week(first)
	var second_result: CampaignAdvanceResult = second_service.advance_week(second)
	_expect(first_result.ok and second_result.ok, "both advances succeed")
	_expect(first_result.snapshot == second_result.snapshot, "the same input gives the same saved result")
	_expect(first.player_campaign_states.has("draw"), "the draw phase ran inside the week")
	# 既知の値: SHA-256（"kadocacio-campaign-random-v1|42|3|5|weekly_draw"）の先頭8バイトをリトルエンディアンの符号付きで読んだ値です。
	_expect(CampaignRandomStream.stream_seed(42, 3, 5, &"weekly_draw") == 2837794561055395608, "the stream seed matches the SHA-256 reference")
	_expect(CampaignRandomStream.stream_seed(42, 3, 5, &"other") != CampaignRandomStream.stream_seed(42, 3, 5, &"weekly_draw"), "another subsystem gets another stream")
	_expect(CampaignRandomStream.stream_seed(42, 4, 5, &"weekly_draw") != CampaignRandomStream.stream_seed(42, 3, 5, &"weekly_draw"), "another season gets another stream")
	_expect(CampaignRandomStream.stream_seed(42, 3, 5, &"weekly_draw") == CampaignRandomStream.stream_seed(42, 3, 5, &"weekly_draw"), "the same inputs give the same stream")


# {
#   責務: [_test_08_phase_order_fixed: 差し込み口が固定順に呼ばれ、途中の失敗で後ろが呼ばれず状態も変わらないことを確かめます]
#   処理: [1: 全ての差し込み口に記録用の部品を渡してadvanceし、呼ばれた順を固定順と比べる; 2: 試合の未消化では差し込み口が呼ばれないことを確かめる; 3: 途中で失敗する部品を置き、後ろが呼ばれず状態が変わらないことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_08_phase_order_fixed() -> void:
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([]))
	var calls: Array = []
	var recorders: Dictionary = {}
	for phase_id: StringName in CampaignService.PHASE_ORDER:
		recorders[phase_id] = RecordPhase.new(phase_id, calls)
	var service: CampaignService = CampaignService.new(calendar, recorders)
	var state: CampaignState = _state(calendar)
	var result: CampaignAdvanceResult = service.advance_week(state)
	_expect(result.ok, "advance succeeds with recording phases")
	_expect(calls == [&"negotiation", &"availability", &"fatigue_recovery", &"autonomous_training", &"cohesion_decay", &"contract_season"], "phases run in the fixed order")
	_expect(calls == CampaignService.PHASE_ORDER, "the recorded order equals PHASE_ORDER")
	# 公式戦が未消化の時は、差し込み口を一つも呼ばないことを確かめます。
	calls.clear()
	var pending_calendar: CampaignCalendar = CampaignCalendar.new(_league([_fixture("fx1", 3, CLUB_ID, "rival")]))
	var pending_service: CampaignService = CampaignService.new(pending_calendar, recorders)
	var pending_state: CampaignState = _state(pending_calendar)
	_expect(not pending_service.advance_week(pending_state).ok, "advance is rejected while unplayed")
	_expect(calls.is_empty(), "no phase runs when advance is rejected")
	# 途中の差し込み口が失敗すると、後ろは呼ばれず、状態の一部の変更も残りません。
	calls.clear()
	var failing: Dictionary = recorders.duplicate()
	failing[&"availability"] = FailingPhase.new(&"availability", calls)
	var failing_service: CampaignService = CampaignService.new(calendar, failing)
	var failing_state: CampaignState = _state(calendar)
	var before: String = _plain_text(failing_state)
	var failed: CampaignAdvanceResult = failing_service.advance_week(failing_state)
	_expect(not failed.ok, "a failing phase rejects the advance")
	_expect(failed.error == ERR_CANT_ACQUIRE_RESOURCE, "the phase error is returned as is")
	_expect(calls == [&"negotiation", &"availability"], "phases after the failure are not called")
	_expect(_plain_text(failing_state) == before, "a failed advance leaves the state unchanged")


# {
#   責務: [_test_09_reject_future_and_bad_id: 未来と旧の形式版、不正なIDを拒否し、保存済みファイルを上書きしないことを確かめます]
#   処理: [1: 版が2と0の辞書を拒否することを確かめる; 2: 不正なIDを判定で拒否し、保存も拒否する; 3: 未来の版のファイルを読み込み失敗にし、中身のバイト列が変わらないことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_09_reject_future_and_bad_id() -> void:
	var state: CampaignState = CampaignState.new()
	state.campaign_id = CAMPAIGN_ID
	state.club_id = CLUB_ID
	var payload: Dictionary = CampaignSaveCodec.encode(state)
	payload["format_version"] = 2
	var future: Dictionary = CampaignSaveCodec.decode(payload)
	_expect(not (future["ok"] as bool), "a future format_version is refused")
	_expect(str(future["error"]).contains("未来"), "the future version error names the cause")
	payload["format_version"] = 0
	_expect(not (CampaignSaveCodec.decode(payload)["ok"] as bool), "a version older than the current one is refused")
	for bad_id: String in ["../escape", "a/b", "a.b", "", "CON", "con", "has space", "x".repeat(65)]:
		_expect(not CampaignSaveCodec.is_valid_campaign_id(bad_id), "campaign_id is refused: " + bad_id)
	_expect(CampaignSaveCodec.is_valid_campaign_id("Camp-2_x"), "a plain campaign_id is accepted")
	var root: String = _temp_root()
	var store: CampaignSaveStore = CampaignSaveStore.new(root)
	_expect(not (store.save(CampaignState.new())["ok"] as bool), "saving with an empty campaign_id is refused")
	# 未来の版のファイルを置き、読込が失敗して中身が変わらないことを確かめます。
	DirAccess.make_dir_recursive_absolute(root.path_join(CAMPAIGN_ID))
	var path: String = store.campaign_path(CAMPAIGN_ID)
	payload["format_version"] = 2
	var written: Dictionary = TeamFileStore.write_json_atomic(path, payload)
	_expect((written["ok"] as bool), "the future file is written for the test")
	var bytes_before: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var loaded: Dictionary = store.load(CAMPAIGN_ID)
	_expect(not (loaded["ok"] as bool), "loading a future version fails")
	_expect(FileAccess.get_file_as_bytes(path) == bytes_before, "the failed load leaves the file unchanged")
	_remove_tree(root)


# {
#   責務: [_bare_state: 保存と読込の試験用に、最小の値を入れたキャンペーンの状態を作ります]
#   処理: [1: IDとクラブと競技の状態IDを入れる; 2: 週は既定のまま残す]
#   引数: []
#   戻り値: [CampaignState: 第1季第0週の状態]
# }
func _bare_state() -> CampaignState:
	var state: CampaignState = CampaignState.new()
	state.campaign_id = CAMPAIGN_ID
	state.club_id = CLUB_ID
	state.competition_state_id = "league_main"
	return state


# {
#   責務: [_test_13_unsafe_values_refused: JSONで値が変わる状態（NaN・無限大・文字列以外の辞書キー・StringName・JSONに無い型）を、理由つきで保存拒否し、元のファイルを残すことを確かめます]
#   処理: [1: 正常な状態を保存して元のファイルの中身を控える; 2: club_stateとplayer_campaign_statesへ不正な値を一つずつ入れて保存する; 3: 全て拒否され、理由が示され、ファイルの中身が変わらないことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_13_unsafe_values_refused() -> void:
	var root: String = _temp_root()
	var store: CampaignSaveStore = CampaignSaveStore.new(root)
	_expect((store.save(_bare_state())["ok"] as bool), "the normal state is saved first")
	var path: String = store.campaign_path(CAMPAIGN_ID)
	var bytes_before: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var bad_values: Array = [NAN, INF, -INF, &"name", Vector2(1.0, 2.0), {1: "int key"}, {"nested": NAN}, [INF]]
	for bad: Variant in bad_values:
		var club_state: CampaignState = _bare_state()
		club_state.club_state = bad
		var club_result: Dictionary = store.save(club_state)
		_expect(not (club_result["ok"] as bool), "club_state with an unsafe value is refused: " + str(bad))
		_expect(str(club_result["error"]).begins_with("保存できない状態です: club_state"), "the refusal names club_state: " + str(club_result["error"]))
		var player_state: CampaignState = _bare_state()
		player_state.player_campaign_states["p1"] = bad
		var player_result: Dictionary = store.save(player_state)
		_expect(not (player_result["ok"] as bool), "player_campaign_states with an unsafe value is refused: " + str(bad))
	_expect(FileAccess.get_file_as_bytes(path) == bytes_before, "refused saves leave the saved file unchanged")
	_remove_tree(root)


# {
#   責務: [_test_14_encode_decode_copy_values: encodeとdecodeの結果を書き換えても、元の状態や入力の値へ漏れないことを確かめます]
#   処理: [1: club_stateと選手の状態と課題tokenを入れた状態を作る; 2: encodeの結果のclub_stateと選手の状態とtokenを書き換え、元の状態が変わらないか確かめる; 3: decodeの結果を得て入力の辞書を書き換え、復元した状態が変わらないか確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_14_encode_decode_copy_values() -> void:
	var state: CampaignState = _bare_state()
	state.club_state = {"budget": {"cash": 10}, "list": [1, {"x": 2}]}
	state.player_campaign_states["p1"] = {"trained": {"count": 1}}
	state.training_inventory[&"finishing_basic"] = 1
	var token: TrainingTaskToken = TrainingTaskToken.new()
	token.task_id = &"finishing_basic"
	token.category = &"finishing"
	token.source_player_id = "p1"
	state.training_tokens.append(token)
	var original_text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var payload: Dictionary = CampaignSaveCodec.encode(state)
	((payload["club_state"] as Dictionary)["budget"] as Dictionary)["cash"] = 999
	((payload["club_state"] as Dictionary)["list"] as Array).append(3)
	((payload["player_campaign_states"] as Dictionary)["p1"] as Dictionary)["trained"] = "broken"
	(payload["training_tokens"] as Array)[0]["task_id"] = "broken"
	_expect(JSON.stringify(CampaignSaveCodec.encode(state)) == original_text, "encodeの結果を書き換えても元の状態は変わらない")
	var input: Dictionary = CampaignSaveCodec.encode(state)
	var decoded: Dictionary = CampaignSaveCodec.decode(input)
	_expect((decoded["ok"] as bool), "the encoded state is decoded: " + str(decoded["error"]))
	if not (decoded["ok"] as bool):
		return
	var loaded: CampaignState = decoded["state"] as CampaignState
	((input["club_state"] as Dictionary)["budget"] as Dictionary)["cash"] = 0
	(input["club_state"] as Dictionary)["extra"] = true
	var loaded_text: String = JSON.stringify(CampaignSaveCodec.encode(loaded))
	_expect(loaded_text == original_text, "decodeの入力の辞書を書き換えても復元した状態は変わらない")
	((loaded.club_state as Dictionary)["budget"] as Dictionary)["cash"] = -1
	_expect(JSON.stringify(CampaignSaveCodec.encode(state)) == original_text, "復元した状態を書き換えても元の状態は変わらない")


# {
#   責務: [_test_10_headless: GUIの無い実行で、サービスが動き、表示側の処理を必要としないことを確かめます]
#   処理: [1: 実行の表示方式がheadlessかを確かめる; 2: GUIの部品を使わずにadvanceの一周を行い、成功することを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_10_headless() -> void:
	_expect(DisplayServer.get_name() == "headless", "the test runs with the headless display server")
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([_fixture("fx1", 3, CLUB_ID, "rival")]))
	var service: CampaignService = CampaignService.new(calendar)
	var state: CampaignState = _state(calendar)
	_expect(service.mark_match_completed(state, "fx1") == OK, "a match is completed without any scene")
	_expect(service.advance_week(state).ok, "a full week advances without any scene")


# {
#   責務: [_test_11_carry_over_fixtures: 同じ週に試合が3つある時、一つずつ週を進めて全部消化できることを確かめます]
#   処理: [1: 第1週に3試合（日が違う）と次週に1試合の日程を作り、自クラブの試合を置く; 2: 毎週の公式戦が日とIDの順で一つずつ出ることを確かめる; 3: 消化して進めるたびに、日程の消化の印を立てて次を読む; 4: 全部消化後は公式戦が無くなることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_11_carry_over_fixtures() -> void:
	var league: LeagueSeasonState = _league([
		_fixture("fx_b", 5, CLUB_ID, "rival_b"),
		_fixture("fx_a", 2, CLUB_ID, "rival_a"),
		_fixture("fx_c", 7, "rival_c", CLUB_ID),
		_fixture("fx_d", 9, CLUB_ID, "rival_d"),
		_fixture("fx_other", 1, "rival_x", "rival_y"),
	])
	var calendar: CampaignCalendar = CampaignCalendar.new(league)
	var service: CampaignService = CampaignService.new(calendar)
	var state: CampaignState = _state(calendar)
	var expected: Array[String] = ["fx_a", "fx_b", "fx_c", "fx_d"]
	_expect(state.week.official_fixture_id == "fx_a", "第1週は日が一番早い試合: " + state.week.official_fixture_id)
	for expected_id: String in expected:
		_expect(state.week.official_fixture_id == expected_id, "今週の公式戦は %s: %s" % [expected_id, state.week.official_fixture_id])
		_expect(service.mark_match_completed(state, expected_id) == OK, "試合 %s を完了できる" % expected_id)
		_set_played(league, expected_id)
		var result: CampaignAdvanceResult = service.advance_week(state)
		_expect(result.ok, "試合 %s の後は進められる" % expected_id)
	_expect(state.week.official_fixture_id == "", "全部消化後は公式戦が無い")
	_expect(state.week_index == 4, "4週進んだ: %d" % state.week_index)


# {
#   責務: [_set_played: 日程の一件を消化済みにします（リーグ側の消化を試験で真似るため）]
#   処理: [1: 日程の辞書を探す; 2: 一致した辞書の played を true にする]
#   引数: [league: 試験用のリーグ状態; fixture_id: 消化した試合のID]
#   戻り値: [void: 日程を書き換えます]
#   副作用: [league.fixtures の該当の辞書を変えます]
# }
func _set_played(league: LeagueSeasonState, fixture_id: String) -> void:
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if str(fixture.get("id", "")) == fixture_id:
			fixture["played"] = true


# {
#   責務: [_test_12_create_campaign: 新しいキャンペーンの第1週に公式戦が入り、不正なIDと空のクラブを拒否することを確かめます]
#   処理: [1: 正しい入力で作り、第1週の公式戦と値を確かめる; 2: 不正なIDと予約名と長すぎるIDを拒否する; 3: 空のクラブと季0を拒否する]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_12_create_campaign() -> void:
	var calendar: CampaignCalendar = CampaignCalendar.new(_league([_fixture("fx_first", 4, CLUB_ID, "rival"), _fixture("fx_later", 12, CLUB_ID, "rival")]))
	var service: CampaignService = CampaignService.new(calendar)
	var made: Dictionary = service.create_campaign(CAMPAIGN_ID, 777, 1, CLUB_ID, "league_main")
	_expect((made["ok"] as bool), "正しい入力でキャンペーンを作れる: " + str(made["error"]))
	if (made["ok"] as bool):
		var state: CampaignState = made["state"] as CampaignState
		_expect(state.week.official_fixture_id == "fx_first", "第1週の公式戦は第0週の試合: " + state.week.official_fixture_id)
		_expect(state.campaign_id == CAMPAIGN_ID and state.seed == 777 and state.season == 1 and state.week_index == 0, "ID・乱数の基・季・週が入力どおり")
		_expect(state.club_id == CLUB_ID and state.competition_state_id == "league_main", "クラブとリーグ状態が入力どおり")
	for bad_id: String in ["", "bad id", "con", "a/b", "x".repeat(65)]:
		_expect(not (service.create_campaign(bad_id, 1, 1, CLUB_ID, "league_main")["ok"] as bool), "不正なcampaign_idを拒否: '%s'" % bad_id)
	_expect(not (service.create_campaign(CAMPAIGN_ID, 1, 1, "", "league_main")["ok"] as bool), "空のclub_idを拒否")
	_expect(not (service.create_campaign(CAMPAIGN_ID, 1, 0, CLUB_ID, "league_main")["ok"] as bool), "季0を拒否")


# {
#   責務: [DrawPhase: 試験用の差し込み口。週の乱数の流れから値を一つ取り、選手の状態へ記録します]
#   フィールド: [_phase_id: 差し込み口の名前]
#   補足: [CampaignRandomStreamの流れだけを使うため、同じ入力で同じ値になります]
# }
class DrawPhase extends CampaignWeekPhase:
	# {
	#   責務: [apply: 週の乱数の流れから一つ取り、状態へ記録します]
	#   処理: [1: 週と季と名前から流れを作る; 2: 一つ取り出して選手の状態の辞書へ書く]
	#   引数: [state: 作業用の状態]
	#   戻り値: [Error: 常にOK]
	# }
	func apply(state: CampaignState) -> Error:
		var generator: RandomNumberGenerator = CampaignRandomStream.create(state.seed, state.season, state.week_index, &"weekly_draw")
		state.player_campaign_states["draw"] = generator.randi()
		return OK


# {
#   責務: [RecordPhase: 試験用の差し込み口。呼ばれた名前を共有の記録へ追加します]
#   フィールド: [_log: 呼ばれた順を書く記録（試験と共有）]
# }
class RecordPhase extends CampaignWeekPhase:
	var _log: Array = []

	# {
	#   責務: [_init: 名前と記録の置き場を受け取ります]
	#   処理: [1: 名前を親へ渡す; 2: 記録の参照を保持する]
	#   引数: [phase_name: 差し込み口の名前; log_ref: 呼ばれた順を書く配列]
	#   戻り値: [void: 状態だけを作ります]
	# }
	func _init(phase_name: StringName, log_ref: Array) -> void:
		super(phase_name)
		_log = log_ref

	# {
	#   責務: [apply: 自分の名前を記録に追加します]
	#   処理: [1: phase_id を記録へ追加する]
	#   引数: [_state: 作業用の状態（使いません）]
	#   戻り値: [Error: 常にOK]
	# }
	func apply(_state: CampaignState) -> Error:
		_log.append(phase_id())
		return OK


# {
#   責務: [FailingPhase: 試験用の差し込み口。記録してから、状態を一部変えて失敗を返します]
#   フィールド: [_log: 呼ばれた順を書く記録]
# }
class FailingPhase extends CampaignWeekPhase:
	var _log: Array = []

	# {
	#   責務: [_init: 名前と記録の置き場を受け取ります]
	#   処理: [1: 名前を親へ渡す; 2: 記録の参照を保持する]
	#   引数: [phase_name: 差し込み口の名前; log_ref: 呼ばれた順を書く配列]
	#   戻り値: [void: 状態だけを作ります]
	# }
	func _init(phase_name: StringName, log_ref: Array) -> void:
		super(phase_name)
		_log = log_ref

	# {
	#   責務: [apply: 記録してから状態を一部変え、失敗を返します]
	#   処理: [1: 名前を記録する; 2: 季を一つ進めて変更の残りを確かめる; 3: 失敗を返す]
	#   引数: [state: 作業用の状態]
	#   戻り値: [Error: ERR_CANT_ACQUIRE_RESOURCE]
	# }
	func apply(state: CampaignState) -> Error:
		_log.append(phase_id())
		state.season += 1
		return ERR_CANT_ACQUIRE_RESOURCE
