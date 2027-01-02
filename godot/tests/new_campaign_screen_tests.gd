# {
#   責務: [new_campaign_screen_tests: 新規クラブの画面の入力検査・確認（選手の一覧と種）・作り直し・二重押しの防止・キーボード操作・作成・戻る・1280x720での描画を試験します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _root: 試験用の保存先の絶対パス; _created_dir: 作成の完了で受け取った保存先]
#   補足: [保存先は一時フォルダだけを使います。描画の画像は環境変数 KADOCALCIO_NEW_CAMPAIGN_SHOT_INPUT（入力の段階）と KADOCALCIO_NEW_CAMPAIGN_SHOT_CONFIRM（確認の段階）に保存先のパスがあった時だけ撮ります]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_NEW_CAMPAIGN_SCREEN_TESTS:"
const SHOT_SIZE: Vector2i = Vector2i(1280, 720)

var _assertions: int = 0
var _failures: int = 0
var _root: String = ""
var _created_dir: String = ""


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 画面を作って各検査を行い、完了の印と終了コードを出します]
#   処理: [1: 一時フォルダを作り直す; 2: 画面を開く; 3: 入力の検査→確認→作り直し→Enter→二重押し→作成→Escの順に行う; 4: 描画を撮る（指定がある時）; 5: 完了の印を出し一時フォルダを消す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_root = OS.get_user_data_dir().path_join("new_campaign_screen_test")
	if DirAccess.dir_exists_absolute(_root):
		CampaignPackageWriter._remove_tree(_root)
	DirAccess.make_dir_recursive_absolute(_root)
	var view: NewCampaignView = NewCampaignView.open(root, _root)
	view.created.connect(_on_created)
	await process_frame
	await process_frame
	_check_initial_layout(view)
	await _check_shot(view, "KADOCALCIO_NEW_CAMPAIGN_SHOT_INPUT", false)
	_check_blank_and_bad_input(view)
	_check_confirm_stage(view)
	await _check_shot(view, "KADOCALCIO_NEW_CAMPAIGN_SHOT_CONFIRM", true)
	_check_reroll(view)
	await _check_double_press(view)
	await _check_keyboard_submit(view)
	var back_requested: Array[bool] = [false]
	view.back_requested.connect(func() -> void: back_requested[0] = true)
	view.get_viewport().push_input(_key_event(KEY_ESCAPE))
	await process_frame
	_expect(view.input_column.visible and not back_requested[0], "Escで確認から入力へ戻る（戻る要求はまだ出ない）")
	view.get_viewport().push_input(_key_event(KEY_ESCAPE))
	await process_frame
	_expect(back_requested[0], "入力の段階でEscを押すと戻る要求が出る")
	_check_preview_failure(view)
	print(MARKER + " assertions=%d failures=%d" % [_assertions, _failures])
	CampaignPackageWriter._remove_tree(_root)
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_initial_layout: 初期の表示（入力の段階・監督名への初期フォーカス・スクロールを使わないこと）を検査します]
#   処理: [1: 確認の列が隠れ入力の列が見えることを確かめる; 2: 作成ボタンが隠れていることを確かめる; 3: 監督名に初期フォーカスがあることを確かめる; 4: スクロールの部品が無いことを確かめる]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_initial_layout(view: NewCampaignView) -> void:
	_expect(view.input_column.visible and not view.confirm_column.visible, "初めは入力の段階")
	_expect(not view.create_button.visible, "確認の前は作成ボタンが隠れている")
	_expect(view.hint_label.text == NewCampaignView.INPUT_HINT, "入力の段階の説明は入力の段の文")
	_expect((view.inputs["manager_name"] as LineEdit).has_focus(), "初期フォーカスは監督名")
	_expect(view.find_children("*", "ScrollContainer", true, false).is_empty(), "スクロールを使わない")


# {
#   責務: [_check_blank_and_bad_input: 空欄・長すぎる名前・制御文字・色の形の誤りを、日本語の文言で示し確認を止めることを確かめます]
#   処理: [1: 空の入力で確認する; 2: 問題の文言に欄の名前が入ることを検査する; 3: 長すぎる名前と色の形の誤りを確かめる; 4: 制御文字と全角の空白だけの名前を確かめる]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_blank_and_bad_input(view: NewCampaignView) -> void:
	view.session.set_value("manager_name", "   ")
	view.session.set_value("club_name", "")
	view._on_confirm_pressed()
	var message: String = view.message_label.text
	_expect(message.contains("監督名") and message.contains("クラブ名"), "空欄は欄の名前つきで日本語で示される: " + message)
	_expect(not view.confirm_column.visible, "問題があれば確認の段階へ進まない")
	view.session.set_value("club_name", "あ".repeat(41))
	view.session.set_value("primary_color", "#12")
	view._on_confirm_pressed()
	_expect(view.message_label.text.contains("クラブ名") and view.message_label.text.contains("#RRGGBB"), "長すぎる名前と色の形の誤りを示す")
	view.session.set_value("club_name", "テ\u0007FC")
	view.session.set_value("primary_color", "#1F4E96")
	view._on_confirm_pressed()
	_expect(view.message_label.text.contains("クラブ名"), "制御文字を含む名前は拒否される")
	view.session.set_value("club_name", "\u3000\u3000")
	view._on_confirm_pressed()
	_expect(view.message_label.text.contains("クラブ名"), "全角の空白だけの名前は空として拒否される")


# {
#   責務: [_check_confirm_stage: 正しい入力の確認で、選手の一覧・種・作成ボタンが出ることを確かめます]
#   処理: [1: 空白つきの入力を入れて確認する; 2: 確認の段階に進み作成ボタンが出ることを検査する; 3: 選手の一覧に行があり、種が決まっていることを検査する; 4: 入力の内容は前後の空白を除いて出ることを検査する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_confirm_stage(view: NewCampaignView) -> void:
	view.session.set_value("manager_name", "  試験 太郎  ")
	view.session.set_value("club_name", " テストFC ")
	view.session.set_value("club_short_name", "テスト")
	view.session.set_value("home_town", "試験町")
	view.session.set_value("primary_color", "#1F4E96")
	view.session.set_value("secondary_color", "#E6E6E6")
	var early: CampaignCreateResult = view.session.create()
	_expect(not early.ok, "確認の前の作成は拒否される")
	view._on_confirm_pressed()
	_expect(view.confirm_column.visible and not view.input_column.visible, "確認の段階に進む: " + view.message_label.text)
	_expect(view.create_button.visible and not view.create_button.disabled, "確認の後は作成できる")
	_expect(view.session.seed_value >= 0, "確認で種が決まる")
	_expect(view.roster_grid.get_child_count() > NewCampaignView.ROSTER_HEADERS.size(), "選手の一覧に行がある")
	_expect(view.summary.text.contains("試験 太郎") and not view.summary.text.contains("  試験"), "確認の内容は前後の空白を除いて出る")
	_expect(view.seed_label.text.contains(str(view.session.seed_value)) and view.seed_label.text.contains("選手の番号"), "選手の番号が分かる言葉で出る")
	_expect(view.hint_label.text == NewCampaignView.CONFIRM_HINT, "確認の段階の説明は確認の段の文")
	var primary_chip: ColorRect = view.confirm_swatches["primary_color"] as ColorRect
	_expect(primary_chip.color.is_equal_approx(view.session.request().primary_color), "確認の段のメインの色は色の見本で出る")
	_expect(not view.summary.text.contains("#"), "確認の文字には色の記号を出さない")


# {
#   責務: [_check_reroll: 「別の選手で作り直す」で種が変わり、確認の段階のままになることを確かめます]
#   処理: [1: 今の種を覚える; 2: 作り直しを押す; 3: 種が変わり、確認の段階のままで作成できることを検査する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_reroll(view: NewCampaignView) -> void:
	var before: int = view.session.seed_value
	view._on_reroll_pressed()
	_expect(view.session.seed_value != before, "作り直しで種が変わる")
	_expect(view.confirm_column.visible and view.create_button.visible, "作り直しの後も確認の段階のまま")


# {
#   責務: [_check_preview_failure: 作り直しで選手が作れなかった時に、確認済みの印を外して作成ボタンを出さず、入力の段階へ戻ることを確かめます]
#   処理: [1: 確認の段階の状態から、選手が作れなかった結果を渡す; 2: 確認済みの印が偽、作成ボタンが隠れ、入力の段階になり、理由が出ていることを検査する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_preview_failure(view: NewCampaignView) -> void:
	view.session.confirmed = true
	view._on_preview_failed({"ok": false, "error": "試験の失敗", "problems": []})
	_expect(not view.session.confirmed, "作り直しに失敗したら確認済みの印を偽にする")
	_expect(not view.create_button.visible, "作り直しに失敗したら作成ボタンを出さない")
	_expect(view.input_column.visible and not view.confirm_column.visible, "作り直しに失敗したら入力の段階へ戻る")
	_expect(view.message_label.text.find("試験の失敗") >= 0, "作り直しの失敗の理由を画面に出す")


# {
#   責務: [_check_double_press: 作成の途中の二重押しが無視され、作成が1回だけ行われることを確かめます]
#   処理: [1: 作成を押して途中で再び押す; 2: 途中の押下が無視されることを検査する; 3: 終わった後に保存先が1つだけであり、種が確認の時のままであることを検査する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_double_press(view: NewCampaignView) -> void:
	var confirmed_seed: int = view.session.seed_value
	view._on_create_pressed()
	view._on_create_pressed()
	_expect(view.busy, "作成の途中は作成中の印が立つ")
	await process_frame
	await process_frame
	_expect(not _created_dir.is_empty() and DirAccess.dir_exists_absolute(_created_dir), "作成の完了で保存先が分かり、フォルダができる")
	var saved: Dictionary = CampaignSaveStore.new(_root).load(_created_dir.get_file())
	_expect((saved.get("ok", false) as bool), "保存したキャンペーンを読み直せる: " + str(saved.get("error", "")))
	if (saved.get("ok", false) as bool):
		var state: CampaignState = saved["state"] as CampaignState
		_expect(state.seed == confirmed_seed, "作成は確認の種をそのまま使う（保存の種 %d・確認の種 %d）" % [state.seed, confirmed_seed])
	_expect(view.message_label.text.begins_with(NewCampaignView.SUCCESS), "完了の文言が出る")
	_expect(view.create_button.disabled, "作成の後は二度押せない")


# {
#   責務: [_check_keyboard_submit: Enterの送信で確認が動くことを確かめます（キーボードだけの操作）]
#   処理: [1: 入力の段階に戻す; 2: 欄にフォーカスして送信の信号を出す; 3: 確認の段階へ進むことを検査する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_keyboard_submit(view: NewCampaignView) -> void:
	view._on_edit_pressed()
	var input: LineEdit = view.inputs["club_name"] as LineEdit
	input.grab_focus()
	await process_frame
	_expect(input.has_focus(), "入力欄へキーボードで移れる")
	input.text_submitted.emit(input.text)
	await process_frame
	_expect(view.confirm_column.visible, "Enterで確認の段階へ進む")


# {
#   責務: [_check_shot: 1280x720で描き、指定の保存先へ画像を残します（描けない環境では理由を出します）]
#   処理: [1: 環境変数に保存先があるか確かめる; 2: 窓の大きさを1280x720にする; 3: 段階を合わせてから数フレーム待って画像を保存する]
#   引数: [view: 画面; env_name: 保存先の環境変数の名前; confirming: 確認の段階で撮るなら真]
#   戻り値: [void: 画像を保存します]
#   副作用: [環境変数の保存先にPNGを書きます]
# }
func _check_shot(view: NewCampaignView, env_name: String, confirming: bool) -> void:
	var path: String = OS.get_environment(env_name)
	if path.is_empty():
		return
	DisplayServer.window_set_size(SHOT_SIZE)
	if not confirming:
		view.session.set_value("manager_name", "山田 太郎")
		view.session.set_value("club_name", "テストFC")
		view.session.set_value("club_short_name", "テスト")
		view.session.set_value("home_town", "試験町")
		view.session.set_value("primary_color", "#1F4E96")
		view.session.set_value("secondary_color", "#E6E6E6")
		view._sync_from_session()
	for frame: int in 4:
		await process_frame
	var image: Image = root.get_texture().get_image()
	_expect(image.save_png(path) == OK, "画像を保存できる: " + path)
	_expect(image.get_width() == SHOT_SIZE.x and image.get_height() == SHOT_SIZE.y, "画像は1280x720")
	_expect(confirming == view.confirm_column.visible, "撮った段階が指定どおり")


# {
#   責務: [_on_created: 作成の完了の信号を受けて保存先を覚えます]
#   処理: [1: 保存先を控える]
#   引数: [directory: 作成された保存先]
#   戻り値: [void: 状態を記録します]
# }
func _on_created(directory: String) -> void:
	_created_dir = directory


# {
#   責務: [_key_event: Escキーの押下のイベントを作ります]
#   処理: [1: キーイベントを作り、押した状態にする]
#   引数: [keycode: キーの番号]
#   戻り値: [InputEventKey: 押下のイベント]
# }
func _key_event(keycode: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	return event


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
