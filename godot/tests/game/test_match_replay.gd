# {
#   責務: [test_match_replay: 観戦の許可（直接操作なし・局面ごとの監督の命令）・出来事の文と保存の読み直し・再生の順序と速さ・結果の要約を、短い試験で検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
#   補足: [GUIを使わずにSceneTreeのスクリプトとして実行します。1試合の計算は含みません（全試合の検査は test_match_replay_full.gd）]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 試験を順に実行し、完了の印と終了コードを出します]
#   処理: [1: 局面と命令の試験; 2: 出来事の文と保存の試験; 3: 再生と要約の試験; 4: 完了の印を出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _initialize() -> void:
	_test_policy_has_no_direct_control()
	_test_gate_accepts_and_rejects_by_phase()
	_test_gate_validator_seam()
	_test_text_without_snapshot()
	_test_record_roundtrip_and_reject()
	_test_player_order_speed_and_record_unchanged()
	_test_result_summary()
	_test_pitch_scale_legend_and_focus()
	_test_scorer_names()
	_test_cap_keeps_essential_events()
	await _test_replay_view_reopen_and_hidden()
	await _test_result_rows_rebuild()
	print("KADOCALCIO_MATCH_REPLAY_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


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
#   責務: [_test_policy_has_no_direct_control: キャンペーンの観戦の入力に選手の直接操作が無いことを検査します]
#   処理: [1: 直接操作の許可が偽か確かめる; 2: 入力の一覧に移動・キック・パス・シュートが無いか確かめる; 3: 選手一覧は試合を止めないことを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_policy_has_no_direct_control() -> void:
	_expect(not MatchViewPolicy.direct_control_allowed(), "キャンペーンの観戦は選手の直接操作を許さない")
	for forbidden: String in ["MOVE", "KICK", "PASS", "SHOOT", "SPRINT", "TACKLE", "PLAYER_MOVE"]:
		_expect(not MatchViewPolicy.INPUT_ACTIONS.has(forbidden), "入力に選手の直接操作がない: " + forbidden)
	_expect(not MatchViewPolicy.list_stops_simulation(), "選手一覧を開いても試合は止まらない")
	_expect(MatchViewPolicy.DEFAULT_SPEED == 1, "既定の速度は1倍")
	_expect(MatchViewPolicy.phase_for(false, false, false, false) == MatchViewPolicy.PRE_MATCH, "開始前は試合前")
	_expect(MatchViewPolicy.phase_for(true, false, false, false) == MatchViewPolicy.PLAYING, "試合中は試合中")
	_expect(MatchViewPolicy.phase_for(true, false, false, true) == MatchViewPolicy.HALF_TIME, "ハーフタイムの案内の間はハーフタイム")
	_expect(MatchViewPolicy.phase_for(true, true, false, false) == MatchViewPolicy.FULL_TIME, "終了後は試合終了")


# {
#   責務: [_test_gate_accepts_and_rejects_by_phase: 試合中の戦術変更の拒否・ハーフタイムの受付など、局面ごとの命令の可否を検査します]
#   処理: [1: 試合中の戦術と交代を拒否する; 2: ハーフタイムの戦術と交代を受け付ける; 3: 試合前のメンバーと戦術を受け付ける; 4: 中断の交代を受け付ける; 5: 未知の命令を拒否する]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_gate_accepts_and_rejects_by_phase() -> void:
	var gate: ManagerCommandGate = ManagerCommandGate.new()
	var box: Array = [MatchViewPolicy.PLAYING]
	gate.bind_phase(func() -> String: return box[0] as String)
	var tactic: Dictionary = {"kind": "TACTIC", "team": "HOME", "payload": {"tactic": "ATTACK"}}
	var swap: Dictionary = {"kind": "SUBSTITUTION", "team": "HOME", "payload": {}}
	_expect(not (gate.submit(tactic)["ok"] as bool), "試合中の戦術変更は拒否する")
	_expect((gate.submit(swap)["ok"] as bool), "試合中の交代は予約として受け付ける")
	_expect(not (gate.submit({"kind": "LINEUP", "team": "HOME", "payload": {}})["ok"] as bool), "試合中のメンバー変更は拒否する")
	box[0] = MatchViewPolicy.FULL_TIME
	_expect(not (gate.submit(swap)["ok"] as bool), "試合終了後の交代は拒否する")
	box[0] = MatchViewPolicy.HALF_TIME
	_expect((gate.submit(tactic)["ok"] as bool), "ハーフタイムの戦術変更は受け付ける")
	_expect((gate.submit(swap)["ok"] as bool), "ハーフタイムの交代は受け付ける")
	box[0] = MatchViewPolicy.PRE_MATCH
	_expect((gate.submit({"kind": "LINEUP", "team": "HOME", "payload": {}})["ok"] as bool), "試合前のメンバーは受け付ける")
	_expect((gate.submit(tactic)["ok"] as bool), "試合前の戦術は受け付ける")
	_expect(not (gate.submit(swap)["ok"] as bool) and str(gate.error).contains("メンバーの変更"), "試合前の交代は拒否し、メンバーの変更で選び直すよう理由を返す")
	box[0] = MatchViewPolicy.STOPPAGE
	_expect((gate.submit(swap)["ok"] as bool), "中断の交代は受け付ける")
	# 中断の戦術は窓の判定を試合核へ任せます（受付口は受け付け、交代の停止の窓が開いた時だけ試合核が受理します）。
	_expect((gate.submit(tactic)["ok"] as bool), "中断の戦術変更は受付口で受け付け、試合核の窓で判定する")
	box[0] = MatchViewPolicy.PRE_MATCH
	_expect(not (gate.submit({"kind": "KICK", "team": "HOME", "payload": {}})["ok"] as bool), "未知の命令は拒否する")
	_expect(gate.accepted_commands().size() == 7, "受け付けた命令は7件")
	_expect(gate.rejected_count() == 5, "拒否した命令は5件")
	_expect(gate.take_handover().size() == 7 and gate.take_handover().is_empty(), "予約は一度だけ引き渡される")


# {
#   責務: [_test_gate_validator_seam: #164 の検証を差し込んだ時に、その拒否が伝わり、受付の一覧は検証を通ったものだけになることを検査します]
#   処理: [1: 常に拒否する検証を差し込み、受け付けられないことを確かめる; 2: 検証を外すと局面の許可だけになることを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_gate_validator_seam() -> void:
	var gate: ManagerCommandGate = ManagerCommandGate.new()
	var box: Array = [MatchViewPolicy.HALF_TIME]
	gate.bind_phase(func() -> String: return box[0] as String)
	gate.set_validator(Callable(self, "_refuse_all"))
	var result: Dictionary = gate.submit({"kind": "TACTIC", "team": "HOME", "payload": {}})
	_expect(not (result["ok"] as bool) and str(result["error"]) == "検証で拒否", "差し込みの検証の拒否が理由として伝わる")
	gate.set_validator(Callable())
	_expect((gate.submit({"kind": "TACTIC", "team": "HOME", "payload": {}})["ok"] as bool), "検証を外すと局面の許可だけで受け付ける")
	var unbound: ManagerCommandGate = ManagerCommandGate.new()
	_expect(not (unbound.submit({"kind": "TACTIC", "team": "HOME", "payload": {}})["ok"] as bool), "局面の取得元が無ければ受け付けない")


# {
#   責務: [_refuse_all: 試験用の検証（常に拒否）を返します]
#   処理: [1: 拒否の辞書を返す]
#   引数: [command: 命令; phase: 局面]
#   戻り値: [Dictionary: ok=false・error]
# }
func _refuse_all(command: Dictionary, phase: String) -> Dictionary:
	return {"ok": false, "error": "検証で拒否"}


# {
#   責務: [_test_text_without_snapshot: 場面が無くても出来事の文が出ること・保存の文が優先されることを検査します]
#   処理: [1: 得点の出来事を場面なしで作り、選手名と分が文に入ることを確かめる; 2: 文の記録があればその文を使うことを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_text_without_snapshot() -> void:
	var names: Dictionary = {"p1": "山田", "KAD": "KAD"}
	var goal: MatchTimelineEvent = MatchTimelineEvent.new("e0001", 1230.0, "goal", "KAD", ["p1"], 1, 0, {}, -1)
	var text: String = goal.text(names)
	_expect(text.contains("20分") and text.contains("ゴール") and text.contains("山田"), "場面が無い得点も文で表示できる: " + text)
	var kickoff: MatchTimelineEvent = MatchTimelineEvent.new("e0002", 0.0, "kickoff", "", [], 0, 0, {}, -1)
	_expect(kickoff.text({}) == "キックオフ", "キックオフの文")
	var quoted: MatchTimelineEvent = MatchTimelineEvent.new("e0003", 60.0, "substitution", "KAD", [], 0, 0, {"text": "KAD交代 山田→鈴木"}, -1)
	_expect(quoted.text({}) == "1分 KAD交代 山田→鈴木", "記録の文があればその文を使い、分を前に付ける")


# {
#   責務: [_test_record_roundtrip_and_reject: 記録の保存と読み直しが同じになること、壊れた記録が分かる理由で拒否されることを検査します]
#   処理: [1: 小さな記録を作って辞書→JSON→辞書→記録と戻し、辞書が同じか確かめる; 2: 版違い・項目の欠け・場面の添字の範囲外・場面の個数違いを拒否することを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_record_roundtrip_and_reject() -> void:
	var record: MatchReplayRecord = _sample_record()
	var saved: Dictionary = record.to_dict()
	var text: String = JSON.stringify(saved)
	var parsed: Variant = JSON.parse_string(text)
	var read: Dictionary = MatchReplayRecord.from_dict(parsed)
	_expect((read["ok"] as bool), "保存した記録を読み直せる: " + str(read["error"]))
	if read["ok"] as bool:
		# 読み直すと数は実数になるため、辞書の == ではなく「読み直した後の保存形が安定する」ことを確かめます。
		var first_text: String = JSON.stringify((read["record"] as MatchReplayRecord).to_dict())
		var again: Dictionary = MatchReplayRecord.from_dict(JSON.parse_string(first_text))
		_expect((again["ok"] as bool) and JSON.stringify((again["record"] as MatchReplayRecord).to_dict()) == first_text, "読み直した保存形は何度読んでも同じ")
		_expect((read["record"] as MatchReplayRecord).timeline.size() == record.timeline.size(), "読み直した出来事の件数は同じ")
	_expect(record.size_bytes() > 0, "記録の大きさ（バイト）を数えられる")
	var old: Dictionary = saved.duplicate(true)
	old["format_version"] = 99
	_expect(str(MatchReplayRecord.from_dict(old)["error"]).contains("未対応の記録の版"), "版が違えば未対応と分かる")
	var missing: Dictionary = saved.duplicate(true)
	missing.erase("timeline")
	_expect(str(MatchReplayRecord.from_dict(missing)["error"]).contains("timeline"), "項目が無ければ項目名が分かる")
	var bad_ref: Dictionary = saved.duplicate(true)
	(bad_ref["timeline"] as Array)[0]["snapshot_ref"] = 50
	_expect(str(MatchReplayRecord.from_dict(bad_ref)["error"]).contains("範囲外"), "場面の添字の範囲外を拒否する")
	var short_frame: Dictionary = saved.duplicate(true)
	((short_frame["key_snapshots"] as Array)[0] as Array)[0] = [1.0, 2.0]
	_expect(not (MatchReplayRecord.from_dict(short_frame)["ok"] as bool), "場面の数値の個数が違えば拒否する")
	var bad_kind: Dictionary = saved.duplicate(true)
	(bad_kind["timeline"] as Array)[0]["event_type"] = "unknown_kind"
	_expect(str(MatchReplayRecord.from_dict(bad_kind)["error"]).contains("出来事 0"), "未知の種類は出来事の番号つきで拒否する")
	_expect(not (MatchReplayRecord.from_dict("text")["ok"] as bool), "辞書でない記録は拒否する")


# {
#   責務: [_test_player_order_speed_and_record_unchanged: 出来事の順送り・逆送り・速さの選択・場面の進みと、再生の前後で記録が変わらないことを検査します]
#   処理: [1: 範囲内の順送りと逆送りを確かめる; 2: 速さは0.5・1・2・4だけ選べることを確かめる; 3: 場面を進めて今の場面が取れることを確かめる; 4: 何度再生しても記録が同じことを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_player_order_speed_and_record_unchanged() -> void:
	var record: MatchReplayRecord = _sample_record()
	var before: String = JSON.stringify(record.to_dict())
	var player: ReplayPlayer = ReplayPlayer.new(record)
	_expect(player.event_index() == 0 and player.current_event().event_id == "e0001", "先頭の出来事から始まる")
	_expect(not player.prev_event(), "先頭より前へは戻れない")
	_expect(player.next_event() and player.current_event().event_id == "e0002", "次の出来事へ進む")
	_expect(player.next_event() and player.current_event().event_id == "e0003", "順序どおりに進む")
	_expect(player.next_event() and player.current_event().event_id == "e0004", "最後の出来事まで進む")
	_expect(not player.next_event(), "最後より先へは進めない")
	_expect(player.prev_event() and player.event_index() == 2, "前の出来事へ戻る")
	_expect(player.set_speed_index(0) and player.speed() == 0.5, "速さ0.5を選べる")
	_expect(not player.set_speed_index(4), "選択肢にない速さは選べない")
	# キックオフには場面が無いので、得点（場面あり）で場面の進みを確かめます。
	player.select(1)
	player.advance(0.5)
	_expect(player.current_frame().size() == MatchReplayRecord.FRAME_VALUES, "場面が進んで今の場面を返す")
	player.select(0)
	_expect(player.current_frame().is_empty(), "場面の無い出来事は場面を返さない（文だけ表示）")
	player.select(1)
	_expect(player.current_frame().is_empty() == (record.frames_for(player.current_event()).is_empty()), "場面の有無が記録と一致する")
	for round: int in 3:
		for index: int in record.timeline.size():
			player.select(index)
			player.advance(1.0)
			player.text()
	_expect(JSON.stringify(record.to_dict()) == before, "何度再生しても記録は変わらない")


# {
#   責務: [_test_result_summary: 結果画面の値（得点・得点者・主な数字・カード・交代・時系列）が記録から作られることを検査します]
#   処理: [1: 要約を作る; 2: 得点・得点者・カード・交代・時系列の件数を確かめる; 3: 主な数字の並びを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_result_summary() -> void:
	var summary: Dictionary = MatchResultSummary.build(_sample_record())
	_expect((summary["score_home"] as int) == 1 and (summary["score_away"] as int) == 0, "得点が記録の最終結果と一致する")
	_expect((summary["scorers"] as Array).size() == 1, "得点者は1人")
	_expect((summary["cards"] as Array).size() == 1 and (summary["substitutions"] as Array).size() == 1, "カードと交代が入る")
	_expect((summary["timeline"] as Array).size() == 4, "時系列は出来事の数と同じ")
	var first: Dictionary = (summary["stats"] as Array)[0] as Dictionary
	_expect(str(first["label"]) == "シュート", "主な数字の先頭はシュート")


# {
#   責務: [_sample_record: 試験用の小さな記録を作ります（得点・カード・交代・キックオフ。場面は得点とカードに付けます）]
#   処理: [1: 両チームと名前を入れる; 2: 場面を2つ作る（1場面は13個の数値）; 3: 出来事を4件入れる（交代は場面なし）]
#   引数: []
#   戻り値: [MatchReplayRecord: 試験用の記録]
# }
func _sample_record() -> MatchReplayRecord:
	var record: MatchReplayRecord = MatchReplayRecord.new()
	record.match_id = "test_match"
	record.seed_text = "7"
	record.teams = [{"id": "KAD", "name": "カドカ", "short": "KAD", "side": "HOME"}, {"id": "RIV", "name": "ライバル", "short": "RIV", "side": "AWAY"}]
	record.player_names = {"p1": "山田", "p2": "鈴木"}
	record.team_names = {"KAD": "KAD", "RIV": "RIV"}
	record.final_result = {"home_team_id": "KAD", "away_team_id": "RIV", "home_score": 1, "away_score": 0, "home_shots": 5, "away_shots": 3, "home_possession": 55.0, "away_possession": 45.0, "home_cards": 1, "away_cards": 0, "home_substitutions": 1, "away_substitutions": 0, "game_time": 5400.0, "fulltime": true}
	var scene: Array = []
	for step: int in 13:
		var frame: PackedFloat32Array = PackedFloat32Array()
		frame.resize(MatchReplayRecord.FRAME_VALUES)
		for index: int in MatchReplayRecord.FRAME_VALUES:
			frame[index] = float(step) * 0.5 + float(index)
		scene.append(frame)
	record.key_snapshots = [scene, scene.duplicate()]
	record.timeline = [
		MatchTimelineEvent.new("e0001", 0.0, "kickoff", "", [], 0, 0, {"text": "キックオフ！"}, -1),
		MatchTimelineEvent.new("e0002", 1230.0, "goal", "KAD", ["p1"], 1, 0, {}, 0),
		MatchTimelineEvent.new("e0003", 1500.0, "card", "RIV", ["p2"], 1, 0, {"card": "YELLOW"}, 1),
		MatchTimelineEvent.new("e0004", 2000.0, "substitution", "KAD", ["p1"], 1, 0, {"text": "KAD交代 山田→鈴木"}, -1),
	]
	return record


# {
#   責務: [_test_pitch_scale_legend_and_focus: 描画の寸法・チームの色の対応・得点者の輪・背番号の保存の形を確かめます]
#   処理: [1: 中央の円が既存の定数でピッチの高さの半分より小さいことを確かめる; 2: 色と名前の対応の文を確かめる; 3: 得点者の側と背番号を確かめる; 4: 版と枠の数と背番号の往復を確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_pitch_scale_legend_and_focus() -> void:
	var field: Rect2 = MatchPitchSpace.field()
	_expect(MatchPitchSpace.CENTER_CIRCLE_RADIUS < field.size.y * 0.5, "中央の円の半径がピッチの高さの半分より小さい")
	_expect(MatchPitchSpace.PENALTY_AREA_DEPTH < field.size.x * 0.5, "ペナルティエリアの奥行きが半分のピッチより小さい")
	var record: MatchReplayRecord = _sample_record()
	_expect(ReplayView._legend_text(record) == "赤 KAD ／ 青 RIV", "色と名前の対応が赤（ホーム）と青（アウェイ）で出る")
	record.player_numbers = {"p1": 9}
	var players: Array[String] = ["p1"]
	var goal: MatchTimelineEvent = MatchTimelineEvent.new("e1", 100.0, "goal", "KAD", players, 1, 0)
	var focus: Array = ReplayView._focus_of(record, goal)
	var focus_side: int = focus[0] as int
	var focus_number: int = focus[1] as int
	_expect(focus_side == 0 and focus_number == 9, "得点者の側と背番号が輪の指定になる")
	var away_goal: MatchTimelineEvent = MatchTimelineEvent.new("e2", 200.0, "goal", "RIV", [], 1, 1)
	var no_scorer: Array = ReplayView._focus_of(record, away_goal)
	_expect((no_scorer[0] as int) == -1, "得点者の無い得点は輪を付けない")
	var card: MatchTimelineEvent = MatchTimelineEvent.new("e3", 300.0, "card", "KAD", players, 1, 0)
	var card_focus: Array = ReplayView._focus_of(record, card)
	_expect((card_focus[0] as int) == -1, "得点以外は輪を付けない")
	_expect(MatchReplayRecord.FORMAT_VERSION == 2 and MatchReplayRecord.FRAME_VALUES == 71, "保存の版は2で、場面は71個の数値")
	var restored: Dictionary = MatchReplayRecord.from_dict(record.to_dict())
	var reread: MatchReplayRecord = restored["record"] as MatchReplayRecord
	_expect((restored["ok"] as bool) and (reread.player_numbers.get("p1", -1) as int) == 9, "背番号の表が保存して読み直しても同じ")


# {
#   責務: [_test_scorer_names: 得点者の表示が3つの場合（途中出場の選手・オウンゴール・名前が引けない選手）でそれぞれ正しく出ること]
#   処理: [1: 途中出場の選手（名前の表にある）の得点の名前を確かめる; 2: 得点者の記録が空ならオウンゴールと出ることを確かめる; 3: 名前の表に無いIDなら選手不明と出ることを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_scorer_names() -> void:
	var record: MatchReplayRecord = _sample_record()
	record.player_names["p3"] = "途中出場"
	var sub_goal: Array[String] = ["p3"]
	var own_goal: Array[String] = []
	var unknown_goal: Array[String] = ["zz9"]
	record.timeline = [MatchTimelineEvent.new("g1", 2700.0, "goal", "RIV", sub_goal, 0, 1),
		MatchTimelineEvent.new("g2", 2800.0, "goal", "KAD", own_goal, 1, 1),
		MatchTimelineEvent.new("g3", 2900.0, "goal", "RIV", unknown_goal, 1, 2)]
	var scorers: Array = MatchResultSummary.build(record)["scorers"] as Array
	_expect(scorers.size() == 3, "得点者の行が3件")
	_expect(str((scorers[0] as Dictionary)["player"]) == "途中出場", "途中出場の選手の得点は名前で出る")
	_expect(str((scorers[1] as Dictionary)["player"]) == "オウンゴール", "得点者の記録が空ならオウンゴールと出る")
	_expect(str((scorers[2] as Dictionary)["player"]) == "選手不明", "名前の表に無いIDは選手不明と出る")


# {
#   責務: [_test_cap_keeps_essential_events: 上限を超えた時、得点・カード・交代・試合終了・キックオフ・ハーフタイムが残り、捨てられるのはシュートなどだけであることを確かめます]
#   処理: [1: シュートを上限より多く並べ、最後に得点と試合終了を置く; 2: 残す判定の並びを作る; 3: 必ず残す種類が全部残り、件数が上限以内で、捨てたのがシュートだけか確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_cap_keeps_essential_events() -> void:
	var kinds: Array = ["kickoff"]
	for index: int in MatchReplayRecord.MAX_EVENTS + 50:
		kinds.append("shot_on_target")
	kinds.append("goal")
	kinds.append("card")
	kinds.append("substitution")
	kinds.append("final_whistle")
	var keep: Array[bool] = ReplayRecorder.choose_kept(kinds, MatchReplayRecord.MAX_EVENTS)
	var kept: int = 0
	var essential_dropped: int = 0
	for index: int in kinds.size():
		if keep[index]:
			kept += 1
		elif ReplayRecorder._is_essential(str(kinds[index])):
			essential_dropped += 1
	_expect(kept == MatchReplayRecord.MAX_EVENTS, "上限の件数まで残る（%d件）" % kept)
	_expect(essential_dropped == 0, "必ず残す種類は捨てない")
	_expect(keep[kinds.size() - 1] and keep[kinds.size() - 2] and keep[kinds.size() - 3], "終盤の得点・カード・交代と試合終了が残る")


# {
#   責務: [_test_replay_view_reopen_and_hidden: 再生画面を開き直した時にボタンの文字と速さの選択が今の状態に合い、隠れている間は再生も入力も進まないことを確かめます]
#   処理: [1: 再生中に速さを変えて一時停止し、隠す; 2: 開き直して文字と速さの選択を確かめる; 3: 隠れている間の処理で出来事が進まないことを確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_replay_view_reopen_and_hidden() -> void:
	var view: ReplayView = (load("res://scenes/game/match/replay_view.tscn") as PackedScene).instantiate() as ReplayView
	root.add_child(view)
	await process_frame
	var record: MatchReplayRecord = _sample_record()
	view.show_record(record, 0)
	view._set_speed(2)
	view._toggle()
	view.visible = false
	view.show_record(record, 0)
	_expect(view._play.text == "一時停止", "開き直した時は再生中の文字（一時停止）になる")
	_expect(view._speed_buttons[2].button_pressed and not view._speed_buttons[1].button_pressed, "開き直した時は選んだ速さのボタンが押された状態")
	view._set_speed(2)
	var before: int = view._player.event_index()
	view._process(5.0)
	_expect(view._player.event_index() == before, "隠れている間は再生が進まない")
	view.queue_free()


# {
#   責務: [_test_result_rows_rebuild: 結果画面を作り直した時に、時系列の行が二重にならず古い行が残らないことを確かめます]
#   処理: [1: 結果画面を作って二回表示する; 2: 時系列の子の数が行の数と同じか確かめる; 3: 古い子が木に残っていないか確かめる]
#   引数: []
#   戻り値: [void: 結果を数えます]
# }
func _test_result_rows_rebuild() -> void:
	var view: MatchResultView = (load("res://scenes/game/match/match_result.tscn") as PackedScene).instantiate() as MatchResultView
	root.add_child(view)
	await process_frame
	var record: MatchReplayRecord = _sample_record()
	var rows: int = (MatchResultSummary.build(record)["timeline"] as Array).size()
	view.show_result(record, [])
	var old: Node = view._timeline_box.get_child(0)
	view.show_result(record, [])
	_expect(view._timeline_box.get_child_count() == rows, "作り直しても行が二重にならない（%d行）" % rows)
	_expect(not view._timeline_box.is_ancestor_of(old), "古い行は木に残らない")
	var focus: Control = view.get_viewport().gui_get_focus_owner()
	_expect(focus == null or not focus.is_queued_for_deletion(), "焦点は消える予定の部品にない")
	view.queue_free()
