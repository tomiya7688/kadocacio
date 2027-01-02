# {
#   責務: [test_match_replay_full: 実際の1試合を出来事の記録つきで最後まで進め、時計の正確さ・記録の最終結果との一致・出来事の順序・場面の上限・保存の読み直し・再生で記録と試合が変わらないことを検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
#   補足: [試合は1試合（約1万1千刻み）を計算するため、約20秒かかります。軽い検査は test_match_replay.gd にあります]
# }
extends SceneTree

const SEED_TEXT: String = "20260101"
const MAX_STEPS: int = 30000

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 1試合を記録つきで走らせ、検査を順に行って結果を出力します]
#   処理: [1: 試合の入力を作り、記録つきの試合を開始する; 2: 終了まで進める; 3: 結果と記録を検査する; 4: 再生で記録と結果が変わらないことを検査する; 5: 完了の印と大きさを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _initialize() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 3, "検査用のチームが3つ以上ある")
	var payload: Dictionary = AiEvaluatorJob._payload(teams[1] as Dictionary, teams[2] as Dictionary, SEED_TEXT)
	var run: CampaignMatchRun = CampaignMatchRun.create(payload, "fixture_full", SEED_TEXT)
	_expect(run.error.is_empty(), "記録つきの試合を作れる: " + run.error)
	if not run.error.is_empty():
		_finish()
		return
	# 作った直後は試合前で、メンバーの命令を受け付けます（窓口は試合の状態から局面を読みます）。
	_expect(run.phase() == MatchViewPolicy.PRE_MATCH, "作成の直後は試合前の局面")
	_expect((run.gate.submit({"kind": "LINEUP", "team": "HOME", "payload": {}})["ok"] as bool), "試合前のメンバーの命令を受け付ける")
	_expect(run.start(), "試合を開始できる: " + run.error)
	_expect(run.handed_over().size() == 1, "開始の時に試合前の予約を #164 へ引き渡す")
	var taken: int = 0
	var holds: int = 0
	var half_checked: bool = false
	var stop_holds: int = 0
	var playing_checked: bool = false
	# 試合中は交代の予約だけ受け付け、メンバーと戦術は拒否します。中断は予約があっても止めません（ハーフタイムだけ止めます）。
	while not run.is_finished() and run.error.is_empty() and taken < MAX_STEPS:
		if run.is_held():
			holds += 1
			var now: String = run.phase()
			if now == MatchViewPolicy.STOPPAGE:
				stop_holds += 1
			if now == MatchViewPolicy.HALF_TIME and not half_checked:
				half_checked = true
				_expect(run.advance_steps(10) == 0, "ハーフタイムは続けるまで進まない")
				_expect((run.gate.submit({"kind": "SUBSTITUTION", "team": "HOME", "payload": {}})["ok"] as bool), "ハーフタイムの交代を予約できる")
			_expect(run.continue_window(), "窓を続けられる")
			continue
		if not playing_checked and run.phase() == MatchViewPolicy.PLAYING:
			playing_checked = true
			_expect((run.gate.submit({"kind": "SUBSTITUTION", "team": "AWAY", "payload": {}})["ok"] as bool), "試合中の交代は予約できる")
			_expect(not (run.gate.submit({"kind": "LINEUP", "team": "HOME", "payload": {}})["ok"] as bool), "試合中のメンバー変更は拒否する")
			_expect(not (run.gate.submit({"kind": "TACTIC", "team": "HOME", "payload": {"tactic": "ATTACK"}})["ok"] as bool), "試合中の戦術変更は拒否する")
		taken += run.advance_steps(500)
	print("KADOCALCIO_MATCH_REPLAY_FULL_HOLDS: %d" % holds)
	_expect(half_checked, "ハーフタイムで止まって続けるを待つ")
	_expect(holds == 1, "予約が有っても中断では止まらず、止まるのはハーフタイムの1回だけ（%d回）" % holds)
	_expect(stop_holds == 0 and playing_checked, "中断の止まりは0回（待つ選択が無い時）")
	_expect(run.handed_over().size() >= 3, "予約が次の窓で #164 へ引き渡される（%d件）" % run.handed_over().size())
	_expect(run.error.is_empty(), "刻みが拒否されずに終わる: " + run.error)
	_expect(run.is_finished(), "試合が終了まで進む")
	var result: Dictionary = run.result()
	# 試合時計は正確に90分（5400秒）で止まること。1刻みは0.5秒（0.05秒×10倍）なので、刻みの数もほぼ決まります。
	_expect(is_equal_approx((result["game_time"] as float), 5400.0), "試合時計は正確に5400秒（90分）で止まる: %s" % str(result["game_time"]))
	_expect((result["fulltime"] as bool), "終了の判定が終了（FULLTIME）")
	_expect(taken >= 10800 and taken < 14000, "刻みの数が時計から見て妥当（%d刻み）" % taken)
	var record: MatchReplayRecord = run.finish_record()
	_check_record(record, result)
	_check_replay(record, result)
	_check_scenes(record, result)
	_check_scorers_and_numbers(record)
	_check_substitutions(record)
	_check_wait_and_cancel()
	_finish()


# {
#   責務: [_check_wait_and_cancel: 次の中断で待つ選択が1回だけ効くこと、予約が次の中断で引き渡されること、予約の取り消しを短い走行で検査します]
#   処理: [1: 試合中に交代を予約して次の中断で待つ選択を有効にし、最初の中断で止まって引き渡し済みを確かめて続ける; 2: 以後の中断では止まらないことを確かめる; 3: 別の試合で予約を2件入れて1件取り消す]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
#   副作用: [試合を2つ作って短く進めます（記録は作りません）]
# }
func _check_wait_and_cancel() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	var payload: Dictionary = AiEvaluatorJob._payload(teams[1] as Dictionary, teams[2] as Dictionary, SEED_TEXT)
	var wait: CampaignMatchRun = CampaignMatchRun.create(payload, "fixture_wait", SEED_TEXT)
	_expect(wait.error.is_empty() and wait.start(), "待つ検査の試合を開始できる: " + wait.error)
	var steps: int = 0
	while wait.phase() != MatchViewPolicy.PLAYING and steps < MAX_STEPS and wait.error.is_empty():
		var moved: int = wait.advance_steps(100)
		steps += moved
		if moved == 0:
			break
	_expect((wait.gate.submit({"kind": "SUBSTITUTION", "team": "HOME", "payload": {}})["ok"] as bool), "試合中の交代を予約できる")
	wait.set_wait_at_next_stoppage(true)
	_expect(wait.waits_at_next_stoppage(), "次の中断で待つ選択が有効になる")
	steps = 0
	while not wait.is_finished() and wait.error.is_empty() and steps < MAX_STEPS and not wait.is_held():
		steps += wait.advance_steps(200)
	_expect(wait.is_held() and wait.phase() == MatchViewPolicy.STOPPAGE, "次の中断で1回止まる（%d刻み後）" % steps)
	_expect(wait.handed_over().size() == 1, "止まった時点で予約が #164 へ引き渡し済み")
	_expect(not wait.waits_at_next_stoppage(), "1回止めると選択は解除される")
	_expect(wait.continue_window(), "中断の窓を続けられる")
	var later_stoppage_holds: int = 0
	var extra: int = 0
	while not wait.is_finished() and wait.error.is_empty() and extra < 4000:
		if wait.is_held():
			if wait.phase() == MatchViewPolicy.STOPPAGE:
				later_stoppage_holds += 1
			wait.continue_window()
			continue
		var got: int = wait.advance_steps(200)
		if got == 0:
			break
		extra += got
	_expect(later_stoppage_holds == 0, "選択は1回だけ効き、以後の中断では止まらない（%d回）" % later_stoppage_holds)
	var cancel: CampaignMatchRun = CampaignMatchRun.create(payload, "fixture_cancel", SEED_TEXT)
	_expect(cancel.error.is_empty() and cancel.start(), "取り消しの検査の試合を開始できる: " + cancel.error)
	steps = 0
	while cancel.phase() != MatchViewPolicy.PLAYING and steps < MAX_STEPS and cancel.error.is_empty():
		var moved_c: int = cancel.advance_steps(100)
		steps += moved_c
		if moved_c == 0:
			break
	_expect((cancel.gate.submit({"kind": "SUBSTITUTION", "team": "HOME", "payload": {}})["ok"] as bool), "取り消す予約の1件目を受け付ける")
	_expect((cancel.gate.submit({"kind": "SUBSTITUTION", "team": "AWAY", "payload": {}})["ok"] as bool), "取り消す予約の2件目を受け付ける")
	_expect(cancel.gate.pending_commands().size() == 2, "未引き渡しの予約は2件")
	_expect(cancel.gate.cancel_pending(0), "未引き渡しの予約を1件取り消せる")
	_expect(cancel.gate.pending_commands().size() == 1 and str(cancel.gate.pending_commands()[0]["team"]) == "AWAY", "取り消したのは先頭で、残りはAWAYの予約")
	_expect(not cancel.gate.cancel_pending(5), "範囲外の取り消しは拒否する")


# {
#   責務: [_check_record: 記録の最終結果・出来事の順序・種類・場面の上限・保存の読み直しを検査します]
#   処理: [1: 最終結果が試合の結果と一致するか; 2: 得点の出来事の数が総得点と一致するか; 3: 時刻が昇順で、キックオフが先頭・試合終了が末尾か; 4: 場面の数が上限内か; 5: 保存して読み直せるか]
#   引数: [record: 試合の記録; result: 試合の結果]
#   戻り値: [void: 結果を数えます]
# }
func _check_record(record: MatchReplayRecord, result: Dictionary) -> void:
	var final: Dictionary = record.final_result
	_expect((final["home_score"] as int) == (result["home_score"] as int) and (final["away_score"] as int) == (result["away_score"] as int), "記録の最終得点が試合の結果と一致する")
	_expect(is_equal_approx((final["home_possession"] as float), (result["home_possession"] as float)), "記録の支配率が試合の結果と一致する")
	_expect((final["home_shots"] as int) == (result["home_shots"] as int), "記録のシュートが試合の結果と一致する")
	var goals: int = 0
	var previous: float = -1.0
	for event: MatchTimelineEvent in record.timeline:
		if event.event_type == "goal":
			goals += 1
		_expect(event.match_time >= previous, "出来事は時刻の昇順: " + event.event_id)
		previous = event.match_time
	_expect(goals == (result["home_score"] as int) + (result["away_score"] as int), "得点の出来事の数が総得点と一致する（%d件）" % goals)
	_expect(not record.timeline.is_empty() and record.timeline[0].event_type == "kickoff", "先頭はキックオフ")
	_expect(record.timeline.size() > 0 and record.timeline[record.timeline.size() - 1].event_type == "final_whistle", "末尾は試合終了")
	var kinds: Dictionary = {}
	for event: MatchTimelineEvent in record.timeline:
		kinds[event.event_type] = true
	_expect(kinds.has("halftime"), "ハーフタイムが記録される")
	_expect(record.timeline.size() <= MatchReplayRecord.MAX_EVENTS, "出来事の件数が上限内（%d件）" % record.timeline.size())
	_expect(record.key_snapshots.size() <= MatchReplayRecord.MAX_EVENTS, "場面の数が上限内")
	var largest: int = 0
	for scene: Variant in record.key_snapshots:
		largest = maxi(largest, (scene as Array).size())
	_expect(largest <= 17, "一つの出来事の場面は17枚以内（最大%d枚）" % largest)
	var saved: String = JSON.stringify(record.to_dict())
	var read: Dictionary = MatchReplayRecord.from_dict(JSON.parse_string(saved))
	_expect((read["ok"] as bool), "保存した記録を読み直せる: " + str(read["error"]))
	if (read["ok"] as bool):
		var again: String = JSON.stringify((read["record"] as MatchReplayRecord).to_dict())
		var second: Dictionary = MatchReplayRecord.from_dict(JSON.parse_string(again))
		_expect((second["ok"] as bool) and JSON.stringify((second["record"] as MatchReplayRecord).to_dict()) == again, "読み直した保存形は何度読んでも同じ")
	print("KADOCALCIO_MATCH_REPLAY_FULL_INFO: events=%d scenes=%d dropped=%d bytes=%d" % [record.timeline.size(), record.key_snapshots.size(), record.dropped, record.size_bytes()])


# {
#   責務: [_check_replay: 出来事を順送り・逆送りで何周再生しても、記録と試合の結果が変わらないことを検査します]
#   処理: [1: 再生の前の記録と結果を保存する; 2: 全出来事を3周送って場面を進める; 3: 記録と結果が前と同じか確かめる]
#   引数: [record: 試合の記録; result: 試合の結果]
#   戻り値: [void: 結果を数えます]
# }
# {
#   責務: [_check_substitutions: 交代の出来事の退く選手が、名前ではなくIDで入ること（同名の選手がいても正しいこと）を確かめます]
#   処理: [1: 交代ごとに選手IDが1件あるか確かめる; 2: そのIDの名前が交代の文の退く選手の名前と一致するか確かめる]
#   引数: [record: 検査する記録]
#   戻り値: [void: 結果を数えます]
# }
func _check_substitutions(record: MatchReplayRecord) -> void:
	var total: int = 0
	var matched: int = 0
	for event: MatchTimelineEvent in record.timeline:
		if event.event_type != "substitution":
			continue
		total += 1
		if event.player_ids.size() != 1:
			continue
		var name: String = str(record.player_names.get(event.player_ids[0], ""))
		if not name.is_empty() and event.text({}).contains("交代 " + name + "→"):
			matched += 1
	_expect(total > 0 and total == matched, "交代の退く選手がIDで入り、文の名前と一致する（%d件中%d件）" % [total, matched])


# {
#   責務: [_check_scorers_and_numbers: 得点者が名前と背番号で引けること（途中出場の選手も含む）と、場面の背番号の形を確かめます]
#   処理: [1: 得点ごとに得点者のIDの名前が空でなく選手不明でないことを確かめる; 2: 得点者の背番号が記録にあることを確かめる; 3: 場面の枠が71個の形で入ることを確かめる]
#   引数: [record: 検査する記録]
#   戻り値: [void: 結果を数えます]
# }
func _check_scorers_and_numbers(record: MatchReplayRecord) -> void:
	var goals: int = 0
	var named: int = 0
	var numbered: int = 0
	for event: MatchTimelineEvent in record.timeline:
		if event.event_type != "goal" or event.player_ids.is_empty():
			continue
		goals += 1
		var id: String = event.player_ids[0]
		var name: String = str(record.player_names.get(id, ""))
		if name != "" and name != "選手不明":
			named += 1
		if record.player_numbers.has(id):
			numbered += 1
	_expect(goals == named, "得点者の名前が全て記録から引ける（%d件中%d件）" % [goals, named])
	_expect(goals == numbered, "得点者の背番号が全て記録から引ける（%d件中%d件）" % [goals, numbered])
	var frames_ok: bool = true
	for scene: Variant in record.key_snapshots:
		for frame: Variant in scene as Array:
			frames_ok = frames_ok and (frame as PackedFloat32Array).size() == MatchReplayRecord.FRAME_VALUES
	_expect(frames_ok, "場面の枠が全て71個の数値の形")
	# 背番号は名簿の値（既存の観戦画面と同じ definition.number）で、各チームの11人は別々の番号になります。
	var numbers_ok: bool = false
	if not record.key_snapshots.is_empty() and not (record.key_snapshots[0] as Array).is_empty():
		var first: PackedFloat32Array = (record.key_snapshots[0] as Array)[0] as PackedFloat32Array
		var home_set: Dictionary = {}
		var away_set: Dictionary = {}
		for slot: int in 11:
			home_set[int(first[49 + slot])] = true
			away_set[int(first[60 + slot])] = true
		numbers_ok = home_set.size() == 11 and away_set.size() == 11
	_expect(numbers_ok, "各チームの11人の背番号が別々の番号（名簿どおり）")


# {
#   責務: [_check_scenes: 得点の場面（ボールがゴール近く、得点後の並びを含まない）・支配率の合計・得点者の名前・時刻の行を確かめます]
#   処理: [1: 得点ごとに場面の最後の枠のボールがゴール線の近くかを見る; 2: 得点前の得点数を超える枠が無いかを見る; 3: 支配率の割合の合計が100になるかを見る; 4: 得点者に選手不明が無いか、全ての行に時刻があるかを見る]
#   引数: [record: 読み直した記録; result: 試合の結果の辞書]
#   戻り値: [void: 検査の結果を加えます]
# }
func _check_scenes(record: MatchReplayRecord, result: Dictionary) -> void:
	var field: Rect2 = MatchPitchSpace.field()
	var centre_y: float = field.position.y + field.size.y * 0.5
	var goal_half: float = MatchPitchSpace.goal_half_width()
	var goal_index: int = 0
	for event: MatchTimelineEvent in record.timeline:
		if event.event_type != "goal":
			continue
		var frames: Array = record.key_snapshots[event.snapshot_ref] as Array
		_expect(not frames.is_empty(), "得点の場面がある（%s）" % event.event_id)
		if not frames.is_empty():
			var last: PackedFloat32Array = frames[frames.size() - 1] as PackedFloat32Array
			var near_line: bool = minf(absf(last[1] - field.position.x), absf(last[1] - (field.position.x + field.size.x))) <= 60.0
			_expect(near_line and absf(last[2] - centre_y) <= goal_half + 60.0, "得点の場面の最後の枠でボールがゴール線の近くにある（%s）" % event.event_id)
		var before_total: int = goal_index
		for frame: Variant in frames:
			var values: PackedFloat32Array = frame as PackedFloat32Array
			_expect(int(values[3]) + int(values[4]) <= before_total, "得点の場面に得点後の並びを含まない（%s）" % event.event_id)
		goal_index += 1
	var summary: Dictionary = MatchResultSummary.build(record)
	var shares: Array = summary["stats"] as Array
	var possession_row: Dictionary = shares[1] as Dictionary
	var total: int = (possession_row["home"] as int) + (possession_row["away"] as int)
	_expect(total == 100 or total == 99 or total == 101, "支配率の割合の合計が100%%（%d%%）" % total)
	for scorer: Variant in summary["scorers"] as Array:
		_expect(str((scorer as Dictionary)["player"]) != "選手不明", "得点者の名前が分かる（%s）" % str(scorer))
	for row: Variant in summary["timeline"] as Array:
		_expect(str((row as Dictionary)["text"]).find("分") > 0, "時系列の行に時刻がある: " + str((row as Dictionary)["text"]))


func _check_replay(record: MatchReplayRecord, result: Dictionary) -> void:
	var before_record: String = JSON.stringify(record.to_dict())
	var before_result: String = JSON.stringify(result)
	var player: ReplayPlayer = ReplayPlayer.new(record)
	for round: int in 3:
		for index: int in record.timeline.size():
			player.select(index)
			player.advance(0.6)
			player.text()
		for index: int in record.timeline.size():
			player.select(record.timeline.size() - 1 - index)
			player.advance(0.3)
	_expect(JSON.stringify(record.to_dict()) == before_record, "何周再生しても記録は変わらない")
	_expect(JSON.stringify(result) == before_result, "再生で試合の結果（キャンペーンの入力）は変わらない")
	var summary: Dictionary = MatchResultSummary.build(record)
	_expect((summary["scorers"] as Array).size() == (result["home_score"] as int) + (result["away_score"] as int), "結果画面の得点者の数が総得点と一致する")


# {
#   責務: [_expect: 条件を一つ検査し、満たされなければ失敗として数えます]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やして理由を出す]
#   引数: [condition: 満たすべき条件; message: 条件の説明]
#   戻り値: [void: 結果を数えます]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAIL: " + message)


# {
#   責務: [_finish: 結果の印を出して終了します]
#   処理: [1: 検査数と失敗数を出す; 2: 失敗が無ければ0、あれば1で終了する]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_MATCH_REPLAY_FULL_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
