extends SceneTree
## チューナー画面の検査です。指定された一時フォルダだけを読み書きし、試合の評価は決まった結果を返す関数で置き換えます。--capture指定で描画画像を保存します。

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")
# 1280x720と800x600の窓で、配置の重なりと文字の切れを確かめます。
const LAYOUT_SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(800, 600)]
const TUNER_TAB: int = 4
const CATEGORY_IDS: PackedStringArray = ["kick", "speed", "stamina", "physical", "technique", "jump", "mental", "intelligence", "defense", "offense"]

var _failures: int = 0
var _assertions: int = 0
var _capture_dir: String = ""
var _view: GodotTeamEditorView
var _mode: String = "fixed"
var _calls: int = 0
var _own_path: String = ""


# {
#   責務: [_initialize: 引数を読み、チューナー画面の検査を開始します]
#   処理: [1: 検査を次のフレームに回す]
#   引数: []
#   戻り値: [void: 検査の結果は_runが終了コードで返します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: チームを3件作り、チューナーの全操作・離脱・適用と取消し・配置を順に確かめます]
#   処理: [1: 一時フォルダをデータ基準にする; 2: 自チームと相手2チームを保存する; 3: 画面を開き、各欄と操作を確かめる; 4: 調整・離脱・探索・取消しを確かめる; 5: 配置を2つの窓の大きさで確かめ、終了コードを返す]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1にします]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = args.find("--data-root")
	if at < 0 or at + 1 >= args.size():
		push_error("--data-root is required")
		quit(2)
		return
	var data_root: String = args[at + 1].replace("\\", "/").path_join("tuner")
	var capture_at: int = args.find("--capture")
	_capture_dir = args[capture_at + 1] if capture_at >= 0 and capture_at + 1 < args.size() else ""
	DirAccess.make_dir_recursive_absolute(data_root.path_join("teams"))
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	var app: KadocalcioBootstrap = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(app)
	await _settle()
	await _click((app.page as GodotMainMenuView).route_buttons[2])
	_view = app.page as GodotTeamEditorView
	_expect(app.current_route == "team_editor" and _view != null, "menu opens the editor")
	_view.tuner.evaluator = Callable(self, "_evaluate")
	var profile: String = TeamEditorWidgets.value_of(_view.list_panel.profile_select)
	await _make_team("相手A", profile)
	await _make_team("相手B", profile)
	_own_path = await _make_team("自チーム", profile)
	_expect(_view.session.open(_own_path), "own team opens")
	await _settle()
	await _click(_view.tab_buttons[TUNER_TAB])
	await _check_initial_view()
	await _check_scope_and_players()
	await _check_targets()
	await _check_settings_and_opponents()
	await _check_adjust_and_undo()
	await _check_leave_while_busy()
	await _check_full_run()
	await _check_cancel_run()
	await _check_edit_during_run()
	await _check_cpu_limit()
	await _check_layout()
	app.queue_free()
	await _settle()
	print("KADOCALCIO_TEAM_TUNER_SCREEN_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_make_team: 名前を付けたチームを新規に作って保存し、一覧へ戻ります]
#   処理: [1: 初期のひな形で作る; 2: 名前を入れる; 3: 保存して一覧へ戻る; 4: 保存先の相対パスを返す]
#   引数: [team_name: チーム名; profile: 生成プロファイル]
#   戻り値: [String: 保存したチームの相対パス]
# }
func _make_team(team_name: String, profile: String) -> String:
	_view.session.create(TeamEditorTemplate.MODE_INITIAL, "", "中", profile)
	_view.session.draft.set_team_field("チーム名", team_name)
	_view.session.save()
	var relative: String = _view.session.draft.source_relative
	_view.session.back()
	await _settle()
	return relative


# {
#   責務: [_evaluate: 試合の評価の代わりに、決まった結果を返します（未改変のチームには同じ点、候補ごとに違う点を返します）]
#   処理: [1: 呼ばれた回数を数える; 2: 離脱の検査では失敗だけを返す; 3: 中止の検査では3件目で中止を依頼する; 4: 編集の検査では2件目の前にチーム紹介を書き換える; 5: 候補の内容から決まった点を作って返す]
#   引数: [job: 仕事の辞書（candidate・opponent_key を持つ）]
#   戻り値: [Dictionary: 得点・指標・完走数・相手のキー（失敗は error）]
# }
func _evaluate(job: Dictionary) -> Dictionary:
	_calls += 1
	if _mode == "endless":
		# 得点が毎回上がるので収束せず、利用者が止めるまで続きます（計算中の離脱の検査用）。
		return {"score": float(_calls), "metrics": {"得点": 1.0, "失点": 0.0, "支配率": 50.0, "残スタミナ": 60.0}, "completed_matches": 1, "opponent_key": str(job["opponent_key"])}
	if _mode == "cancel" and _calls == 3:
		_view.tuner.run.cancel()
	if _mode == "edit" and _calls == 2:
		_view.session.draft.info()["チーム紹介"] = "調整中の編集"
	var score: float = float(hash(JSON.stringify(job["candidate"])) % 997) / 10.0
	return {
		"score": score,
		"metrics": {"得点": 1.0, "失点": 0.0, "支配率": 50.0, "残スタミナ": 60.0},
		"completed_matches": 1,
		"opponent_key": str(job["opponent_key"]),
	}


# {
#   責務: [_check_initial_view: 開いた直後の欄の数・既定値・表示対象・相手の初期選択を確かめます]
#   処理: [1: 分野の数と既定の基準値を確かめる; 2: 裏能力の印を確かめる; 3: 相手の初期選択（先頭から3件まで）を確かめる; 4: 開始の欄が出ていることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_initial_view() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	_expect(_view.tab_buttons[TUNER_TAB].text == "チューナー" and panel.visible, "tuner tab shows the panel")
	_expect(panel.targets.get_child_count() == CATEGORY_IDS.size(), "one card per category: %d" % panel.targets.get_child_count())
	var default_target: String = str(TeamEditorNumber.as_int(_view.tuner.options["default_target"]))
	var hidden_count: int = 0
	for category_id: String in CATEGORY_IDS:
		var card: Dictionary = panel.targets._cards[category_id] as Dictionary
		_expect((card["line"] as LineEdit).text == default_target, "default target for %s" % category_id)
		if (card["name"] as Label).text.contains("※裏"):
			hidden_count += 1
	_expect(hidden_count == 2, "two hidden categories are marked")
	_expect(_view.tuner.choices.size() == 2, "opponents exclude the own team: %d" % _view.tuner.choices.size())
	_expect(_view.tuner.selected.size() == 2, "first opponents are selected by default")
	_expect(panel.run_panel.start_button.text == "チーム全体を試合でチューニング開始", "start button idle label")


# {
#   責務: [_check_scope_and_players: 個人と全体で変わる表示と、選手の前後の送りを確かめます]
#   処理: [1: 選手単体の表示で文字が選手の平均を示すことを確かめる; 2: チーム全体へ切り替えて文字が変わることを確かめる; 3: 能力値が変わっていないことを確かめる; 4: 選手を送る]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_scope_and_players() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	var card: Dictionary = panel.targets._cards["kick"] as Dictionary
	_expect(_view.tuner.scope_is_player(), "player scope is the default")
	_expect((card["text"] as Label).text.begins_with("PLAYER "), "player scope shows PLAYER average")
	_expect((card["secondary"] as Label).text.begins_with("TEAM "), "player scope shows team average in the second line")
	_expect(panel.scope_label.text.contains("選手単体："), "scope band names the player")
	var before: Dictionary = _view.session.draft.payload.duplicate(true)
	await _click(panel.team_scope_button)
	_expect(not _view.tuner.scope_is_player() and (card["text"] as Label).text.begins_with("TEAM "), "team scope shows team average")
	_expect((card["secondary"] as Label).text.begins_with("選手 "), "team scope shows the player in the second line")
	_expect(panel.scope_label.text == "現在の表示・調整対象　チーム全体", "scope band names the team")
	_expect(_view.session.draft.payload == before and not _view.session.draft.dirty, "switching scope changes no values")
	await _click(panel.player_scope_button)
	await _capture_all("idle")
	var first: int = _view.session.draft.selected_player
	await _click(panel.next_button)
	var moved: int = _view.session.draft.selected_player
	_expect(moved != first and panel.player_caption.text.contains(_view.tuner.player_name()), "next player moves the selection")
	await _click(panel.previous_button)
	_expect(_view.session.draft.selected_player == first, "previous player returns")
	_expect(_view.session.draft.payload == before, "moving players changes no values")


# {
#   責務: [_check_targets: 基準値の入力・ランクの指定・範囲への丸めを確かめます]
#   処理: [1: 入力で基準値が変わり未保存になることを確かめる; 2: ランクの選択で目標値が入ることを確かめる; 3: 範囲外の入力が能力の範囲へ直ることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_targets() -> void:
	var card: Dictionary = _view.tuner_panel.targets._cards["kick"] as Dictionary
	var line: LineEdit = card["line"] as LineEdit
	line.text = "3100"
	line.text_changed.emit("3100")
	_expect(_view.tuner.target_text("kick") == "3100" and _view.session.draft.dirty, "typing a target stores it and marks dirty")
	_expect((card["rank"] as OptionButton).get_item_text((card["rank"] as OptionButton).selected) == TeamRank.rank_for_average(3100.0), "rank follows the typed target")
	var rank: OptionButton = card["rank"] as OptionButton
	var index: int = -1
	for item: int in rank.item_count:
		if rank.get_item_text(item) == "A-":
			index = item
	rank.select(index)
	rank.item_selected.emit(index)
	_expect(_view.tuner.target_text("kick") == str(TeamRank.target_for_rank("A-")), "rank selection sets the target")
	line.text = "99999"
	line.text_changed.emit("99999")
	_view.tuner.commit_targets()
	var clamped: int = int(_view.tuner.target_text("kick"))
	_expect(clamped <= 5500 and clamped >= 0, "out of range target is brought into the range: %d" % clamped)
	_expect(_view.tuner.set_target("kick", "abc") == false, "non-number is refused")
	_expect(_view.tuner.target_text("kick") == str(clamped), "non-number keeps the value")


# {
#   責務: [_check_settings_and_opponents: 時間・終了・裏能力・評価・相手の選択の切替を確かめます]
#   処理: [1: 終了条件を切り替えて時間の欄の文字を確かめる; 2: 裏能力と評価を切り替える; 3: 時間の文字を入れる; 4: 相手を外して選び直す]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_settings_and_opponents() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	var run: TeamEditorTunerRunPanel = panel.run_panel
	await _click(run.end_button)
	_expect(_view.tuner.settings()["終了条件"] == "収束まで" and run.time_caption.text == "時間（不使用）", "end mode switches to convergence")
	await _click(run.end_button)
	_expect(_view.tuner.settings()["終了条件"] == "時間上限" and run.time_caption.text == "時間上限（秒）", "end mode returns to time limit")
	var hidden_before: bool = TeamEditorNumber.truthy(_view.tuner.settings()["裏パラメータ自動調整"])
	await _click(run.hidden_button)
	_expect(TeamEditorNumber.truthy(_view.tuner.settings()["裏パラメータ自動調整"]) != hidden_before, "hidden parameter switch toggles")
	await _click(run.hidden_button)
	await _click(run.eval_button)
	_expect(_view.tuner.settings()["評価モード"] == "速度重視" and run.eval_button.text.begins_with("速度"), "evaluation switches to speed")
	await _click(run.eval_button)
	_expect(_view.tuner.settings()["評価モード"] == "精度重視", "evaluation returns to accuracy")
	run.time_edit.text = "900"
	run.time_edit.text_changed.emit("900")
	_expect(_view.tuner.settings()["時間上限秒"] == "900", "time limit is stored")
	var first_id: String = _view.tuner.choices[0]["id"]
	var row: CheckBox = run.opponents.rows[first_id] as CheckBox
	await _click(row)
	_expect(not _view.tuner.selected.has(first_id) and run.opponent_count.text == "対戦相手（複数選択） 1チーム", "opponent is deselected")
	await _click(row)
	_expect(_view.tuner.selected.has(first_id) and run.opponent_count.text == "対戦相手（複数選択） 2チーム", "opponent is selected again")
	_expect(row.text.contains("×") == false, "weights are not shown before the search")


# {
#   責務: [_check_adjust_and_undo: 選手単体の自動調整が他の選手を変えず、取り消しで元に戻ることを確かめます]
#   処理: [1: 調整の前の複製を取る; 2: 選手単体の自動調整を押す; 3: 他の選手が変わらないことと変更数を確かめる; 4: 取り消して元に戻ることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_adjust_and_undo() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	await _click(panel.player_scope_button)
	var before: Dictionary = _view.session.draft.payload.duplicate(true)
	var chosen: int = _view.session.draft.selected_player
	await _click(panel.adjust_button)
	var after_players: Array = _view.session.draft.players()
	var before_players: Array = before["選手一覧"] as Array
	var others_same: bool = true
	for index: int in before_players.size():
		if index != chosen and before_players[index] != after_players[index]:
			others_same = false
	_expect(others_same, "single player adjust leaves other players unchanged")
	_expect(_view.tuner.changed_items >= 0 and not panel.run_panel.changed_label.text.contains("なし"), "change count is shown")
	_expect(_view.tuner.message.contains("自動調整しました"), "adjust message is shown")
	_expect(_view.session.draft.dirty, "adjust marks the draft dirty")
	_expect(not panel.run_panel.undo_button.disabled, "undo is enabled after adjust")
	await _click(panel.run_panel.undo_button)
	_expect(_view.session.draft.payload == before, "undo restores the values before adjust")
	_expect(panel.run_panel.undo_button.disabled, "undo is disabled after restore")
	# 取消しは調整した能力の項目だけを戻し、適用の後の別の編集は残します。
	await _click(panel.adjust_button)
	_view.session.draft.info()["チーム紹介"] = "後から編集"
	await _click(panel.run_panel.undo_button)
	_expect(_view.session.draft.payload["選手一覧"] == before["選手一覧"] and _view.session.draft.info()["チーム紹介"] == "後から編集", "undo keeps a later edit of another item")
	_view.session.draft.info()["チーム紹介"] = ""
	_view.session.save()
	await _settle()


# {
#   責務: [_check_leave_while_busy: 計算中に一覧へ戻るか閉じても、計算を止めてから進むことを確かめます]
#   処理: [1: 計算を始めて計算中の状態を作る; 2: 計算中の変更が拒まれることを確かめる; 3: 計算中に戻るを押して一覧へ戻ることを確かめる; 4: 計算中の閉じる操作が計算を止めることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_leave_while_busy() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	_mode = "endless"
	await _click(panel.run_panel.start_button)
	await _frames(3)
	_expect(_view.tuner.is_busy() and panel.run_panel.start_button.text == "シミュレーションを中止", "search runs and the button becomes stop")
	_expect(panel.run_panel.opponents.rows.values()[0].disabled, "opponents cannot change while running")
	_expect(not _view.tuner.set_target("kick", "3000") and _view.tuner.message.contains("シミュレーション中"), "targets are locked while running")
	await _capture_all("busy")
	await _click(_view.back_button)
	await _frames(30)
	_expect(not _view.tuner.is_busy() and _view.session.draft == null and _view.list_panel.visible, "back stops the search and returns to the list")
	_expect(not _view.tuner.is_busy(), "no search is left running after leaving")
	_mode = "endless"
	_expect(_view.session.open(_own_path), "reopen own team after leaving")
	await _settle()
	await _click(_view.tab_buttons[TUNER_TAB])
	await _click(panel.run_panel.start_button)
	await _frames(3)
	# 計算は閉じる操作の中で止まり、未保存が無いので閉じてよい答えになります。
	var closed: bool = _view.request_close()
	_expect(closed and not _view.tuner.is_busy() and _view.tuner.message.contains("中止しました"), "closing stops the search first")
	_mode = "fixed"
	await _click(_view.back_button)
	await _settle()
	_expect(_view.session.open(_own_path), "reopen after the close check")
	await _settle()
	await _click(_view.tab_buttons[TUNER_TAB])


# {
#   責務: [_check_full_run: 開始から最後まで探索を進め、最良案の適用と取消しを確かめます]
#   処理: [1: 精度重視・収束まで・相手2件に設定する; 2: 開始して終わるまで毎フレーム進める; 3: 完了の案内と最良案の反映を確かめる; 4: 相手の重みの表示を確かめる; 5: 取消しで開始前に戻ることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_full_run() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	_mode = "fixed"
	if _view.tuner.settings()["評価モード"] != "精度重視":
		await _click(panel.run_panel.eval_button)
	if _view.tuner.settings()["終了条件"] != "収束まで":
		await _click(panel.run_panel.end_button)
	var before: Dictionary = _view.session.draft.payload.duplicate(true)
	_calls = 0
	await _click(panel.run_panel.start_button)
	var frames: int = await _until_idle(2000)
	_expect(frames < 2000 and not _view.tuner.is_busy(), "search finishes within the frame budget: %d frames" % frames)
	_expect(_view.tuner.message.begins_with("チューニング完了"), "finish message: " + _view.tuner.message)
	var best: Dictionary = _view.tuner.run.tuner.best_payload
	_expect(_view.session.draft.payload == best and _view.session.draft.dirty, "best plan is applied to the draft")
	_expect(_view.tuner.has_apply and _view.tuner.changed_items >= 0, "the applied change count is recorded")
	_expect(panel.run_panel.apply_button.disabled, "pending apply is off after auto apply")
	var labels: String = ""
	for choice_id: String in _view.tuner.selected.keys():
		labels += (panel.run_panel.opponents.rows[choice_id] as CheckBox).text
	_expect(labels.contains("×") and labels.contains("[全評価]"), "accuracy search shows weights and the all-evaluated label")
	_expect(panel.run_panel.status.text.contains("分野平均±"), "status line shows the fixed category averages")
	await _capture_all("result")
	await _click(panel.run_panel.undo_button)
	_expect(_view.session.draft.payload == before, "undo returns to the plan before the search")


# {
#   責務: [_check_cancel_run: 探索を途中で中止すると、最良案を適用しないことを確かめます]
#   処理: [1: 3件目の評価で中止を依頼する; 2: 終わるまで進める; 3: 中止の案内と、変更なしを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_cancel_run() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	_mode = "cancel"
	_calls = 0
	var before: Dictionary = _view.session.draft.payload.duplicate(true)
	await _click(panel.run_panel.start_button)
	await _until_idle(2000)
	_expect(_view.tuner.message.begins_with("チューニングを中止しました"), "cancel message: " + _view.tuner.message)
	_expect(_view.session.draft.payload == before, "cancelled search applies nothing")
	_mode = "fixed"


# {
#   責務: [_check_edit_during_run: 計算の途中で編集があった時は自動で反映せず、最良案の適用の操作で反映することを確かめます]
#   処理: [1: 2件目の評価の前に下書きを書き換える; 2: 終わるまで進める; 3: 自動で反映しないことと適用の操作の有効を確かめる; 4: 適用の操作で最良案が入ることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_edit_during_run() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	_mode = "edit"
	_calls = 0
	await _click(panel.run_panel.start_button)
	await _until_idle(2000)
	_expect(_view.tuner.message.contains("自動では反映していません"), "edit during run is not applied automatically")
	_expect(not _view.tuner.pending_best.is_empty() and not panel.run_panel.apply_button.disabled, "manual apply is offered")
	await _click(panel.run_panel.apply_button)
	_expect(_view.session.draft.payload["選手一覧"] == _view.tuner.run.tuner.best_payload["選手一覧"], "manual apply puts the best plan's player values in the draft")
	_expect(_view.session.draft.info()["チーム紹介"] == "調整中の編集", "manual apply keeps the edit made during the run")
	_mode = "fixed"


# {
#   責務: [_check_cpu_limit: 画面のCPU上限（30%）が、下書きを付け直した後も探索の設定に残ることを確かめます]
#   処理: [1: 画面のCPU上限を30%にする; 2: 探索の状態を外して画面を描き直し、下書きを付け直させる; 3: 付け直した後も探索のCPU上限が30%のままであることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_cpu_limit() -> void:
	_view.cpu_limit_percent = 30
	_view.tuner.detach()
	_view.refresh()
	await _settle()
	_expect(_view.tuner.draft == _view.session.draft, "下書きを付け直した")
	_expect(_view.tuner.run.cpu_limit_percent == 30, "CPU上限は付け直した後も30%%のまま: %d" % _view.tuner.run.cpu_limit_percent)


# {
#   責務: [_check_layout: 1280x720と800x600で、操作と文字が窓の内に収まり、重ならず、切れた文字に全文の表示があるかを確かめます]
#   処理: [1: 窓の大きさを変えて反映を待つ; 2: 表示中の操作と文字の矩形を集める; 3: 横の範囲・重なり・切れた文字の全文表示を調べる; 4: 元の窓の大きさへ戻す]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_layout() -> void:
	var original: Vector2i = root.size
	for size: Vector2i in LAYOUT_SIZES:
		root.size = size
		await _settle()
		var label: String = "%dx%d" % [size.x, size.y]
		var controls: Array[Dictionary] = _visible_controls(_view.tuner_panel)
		_expect(controls.size() >= 30, "%s has the tuner controls: %d" % [label, controls.size()])
		var canvas: Rect2 = root.get_visible_rect().grow(1.0)
		for index: int in controls.size():
			var rect: Rect2 = controls[index]["rect"] as Rect2
			var item_name: String = controls[index]["name"] as String
			_expect(canvas.position.x <= rect.position.x + 1.0 and canvas.end.x + 1.0 >= rect.end.x, "%s inside the width: %s" % [label, item_name])
			_expect(controls[index]["fits"] as bool, "%s text is not cut without a tooltip: %s" % [label, item_name])
			for other: int in index:
				var other_rect: Rect2 = controls[other]["rect"] as Rect2
				_expect(not _overlaps(other_rect, rect), "%s no overlap: %s / %s" % [label, controls[other]["name"] as String, item_name])
	root.size = original
	await _settle()


# {
#   責務: [_visible_controls: チューナー画面の表示中の操作と文字の矩形と、切れた文字に全文の表示があるかを集めます]
#   処理: [1: 表示中の部品を探す; 2: ボタン・入力・選択・文字の矩形と名前を作る; 3: 文字が欄より広いのに全文の表示が無いものを記録する]
#   引数: [panel: チューナー画面]
#   戻り値: [Array[Dictionary]: 名前・矩形・収まりの有無の一覧]
# }
func _visible_controls(panel: Control) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for node: Node in panel.find_children("*", "Control", true, false):
		var control: Control = node as Control
		if not control.is_visible_in_tree():
			continue
		if not (control is BaseButton or control is LineEdit or control is OptionButton or control is ProgressBar or (control is Label and not (control as Label).text.is_empty())):
			continue
		var fits: bool = true
		if control is Label:
			var label: Label = control as Label
			var truncated: bool = label.get_minimum_size().x > control.size.x + 1.0 and label.autowrap_mode == TextServer.AUTOWRAP_OFF
			fits = not truncated or not label.tooltip_text.is_empty()
		elif control is BaseButton:
			fits = control.get_minimum_size().x <= control.size.x + 1.0
		var item_name: String = control.accessibility_name if not control.accessibility_name.is_empty() else control.get_class()
		# 祖先のScrollContainerで切られて見えない部分は、重なりの検査から外します。
		var visible_rect: Rect2 = _clipped_rect(control)
		if visible_rect.size.x <= 0.0 or visible_rect.size.y <= 0.0:
			continue
		result.append({"name": item_name, "rect": visible_rect, "fits": fits})
	return result


# {
#   責務: [_clipped_rect: 部品の全体の矩形を、祖先のScrollContainerの表示範囲で切った矩形にします]
#   処理: [1: 部品の全体の矩形を取る; 2: 親をたどってScrollContainerの矩形と交わりを取る]
#   引数: [control: 調べる部品]
#   戻り値: [Rect2: 実際に見えている矩形（全部切れていれば大きさが0）]
# }
func _clipped_rect(control: Control) -> Rect2:
	var rect: Rect2 = control.get_global_rect()
	var parent: Node = control.get_parent()
	while parent != null:
		if parent is ScrollContainer:
			rect = rect.intersection((parent as ScrollContainer).get_global_rect())
			# 交わりが無い時は大きさが負になるため、空の矩形として扱います。
			if rect.size.x <= 0.0 or rect.size.y <= 0.0:
				return Rect2()
		parent = parent.get_parent()
	return rect


# {
#   責務: [_overlaps: 二つの矩形が、わずかな余白を除いて重なるかを返します]
#   処理: [1: 1pxだけ内側へ縮めた矩形どうしを比べる]
#   引数: [left: 一つ目; right: 二つ目]
#   戻り値: [bool: 重なればtrue]
# }
func _overlaps(left: Rect2, right: Rect2) -> bool:
	var inner_left: Rect2 = left.grow(-1.0)
	var inner_right: Rect2 = right.grow(-1.0)
	# 縮めた結果が空になる小さな部品は、重なりの対象外にします。
	if inner_left.size.x <= 0.0 or inner_left.size.y <= 0.0 or inner_right.size.x <= 0.0 or inner_right.size.y <= 0.0:
		return false
	return inner_left.intersects(inner_right)


# {
#   責務: [_until_idle: 計算が終わるまで画面の更新を進め、進んだフレーム数を返します]
#   処理: [1: 上限の回数まで1フレームずつ待つ; 2: 計算が止まったら終える]
#   引数: [limit: 待つ上限のフレーム数]
#   戻り値: [int: 待ったフレーム数]
# }
func _until_idle(limit: int) -> int:
	var frames: int = 0
	while _view.tuner.is_busy() and frames < limit:
		await process_frame
		frames += 1
	await _settle()
	return frames


# {
#   責務: [_frames: 指定の回数だけ画面を進めます]
#   処理: [1: 回数の分だけ次のフレームを待つ]
#   引数: [count: 待つ回数]
#   戻り値: [void: 画面を進めます]
# }
func _frames(count: int) -> void:
	for frame: int in count:
		await process_frame


# {
#   責務: [_capture_all: 今の状態を2つの窓の大きさで保存し、窓の大きさを元へ戻します]
#   処理: [1: 保存先が無ければ何もしない; 2: 窓の大きさごとに描画を待って保存する; 3: 元の大きさへ戻す]
#   引数: [state: 状態の名前（待機・調整中・結果）]
#   戻り値: [void: 画像を保存します]
# }
func _capture_all(state: String) -> void:
	if _capture_dir.is_empty():
		return
	var original: Vector2i = root.size
	for size: Vector2i in LAYOUT_SIZES:
		root.size = size
		await _settle()
		# 直前の操作で外側が下へ送られたままだと、右の欄の上の部品が写らないため、保存の前に先頭へ戻します。
		for node: Node in _view.tuner_panel.find_children("*", "ScrollContainer", true, false):
			(node as ScrollContainer).scroll_vertical = 0
		await _settle()
		await _capture("%s-%dx%d.png" % [state, size.x, size.y])
	root.size = original
	await _settle()


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレーム進めます]
#   引数: []
#   戻り値: [void: 反映後に戻ります]
# }
func _settle() -> void:
	for frame: int in 4:
		await process_frame
		await process_frame


# {
#   責務: [_click: 部品の中央をマウスで押します（スクロールの中なら先に見える位置へ動かします）]
#   処理: [1: 部品が入っているスクロールを動かす; 2: 押下と解放を送り、反映を待つ]
#   引数: [control: 押す部品]
#   戻り値: [void: 入力を送ります]
# }
func _click(control: Control) -> void:
	var scroll: Node = control.get_parent()
	while scroll != null and not scroll is ScrollContainer:
		scroll = scroll.get_parent()
	if scroll is ScrollContainer:
		(scroll as ScrollContainer).ensure_control_visible(control)
		await _settle()
	var point: Vector2 = control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)
		await _settle()


# {
#   責務: [_capture: 指定があれば画面の画像を保存します]
#   処理: [1: 保存先が無ければ何もしない; 2: 描画を待ってPNGを書く]
#   引数: [name: ファイル名]
#   戻り値: [void: 画像を保存します]
# }
func _capture(name: String) -> void:
	if _capture_dir.is_empty():
		return
	await _settle()
	await RenderingServer.frame_post_draw
	_expect(root.get_texture().get_image().save_png(_capture_dir.path_join(name)) == OK, "screenshot " + name)


# {
#   責務: [_expect: 条件を数え、失敗を報告します]
#   処理: [1: 件数を増やす; 2: 真でなければ失敗にする]
#   引数: [condition: 判定値; description: 失敗時の説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect(condition: Variant, description: String) -> void:
	_assertions += 1
	if not (condition is bool and condition as bool):
		_failures += 1
		push_error("Assertion failed: " + description)
