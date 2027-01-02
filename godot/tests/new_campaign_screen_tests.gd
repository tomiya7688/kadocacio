# {
#   責務: [new_campaign_screen_tests: 新規クラブの画面の入力検査・確認・キーボードの送信・作成・戻る・1280x720での描画を試験します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _root: 試験用の保存先の絶対パス; _created_dir: 作成の完了で受け取った保存先]
#   補足: [保存先は一時フォルダだけを使います。描画の画像は環境変数 KADOCALCIO_NEW_CAMPAIGN_SHOT に保存先のパスがあった時だけ撮ります]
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
#   処理: [1: 一時フォルダを作り直す; 2: 画面を開く; 3: 入力の検査→確認→キーボード→作成→戻るの順に行う; 4: 描画を撮る（指定がある時）; 5: 完了の印を出して終了する]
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
	_check_blank_and_bad_input(view)
	_check_confirm_and_create(view)
	await _check_keyboard_submit(view)
	await _check_shot(view)
	var back_requested: Array[bool] = [false]
	view.back_requested.connect(func() -> void: back_requested[0] = true)
	view.get_viewport().push_input(_key_event(KEY_ESCAPE))
	await process_frame
	_expect(back_requested[0], "Escで戻る要求が出る")
	print(MARKER + " assertions=%d failures=%d" % [_assertions, _failures])
	CampaignPackageWriter._remove_tree(_root)
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_blank_and_bad_input: 空欄・長すぎる名前・制御文字・色の形の誤りを、日本語の文言で示し作成を止めることを確かめます]
#   処理: [1: 空の入力で確認する; 2: 問題の文言に欄の名前が入ることを検査する; 3: 作成が押せないことを検査する; 4: 色の形の誤りと制御文字を確認する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_blank_and_bad_input(view: NewCampaignView) -> void:
	view.session.set_value("manager_name", "   ")
	view.session.set_value("club_name", "")
	view._on_confirm_pressed()
	var message: String = view.message_label.text
	_expect(message.contains("監督名") and message.contains("クラブ名"), "空欄は欄の名前つきで日本語で示される: " + message)
	_expect(view.create_button.disabled, "問題があれば作成は押せない")
	view.session.set_value("club_name", "あ".repeat(41))
	view.session.set_value("primary_color", "#12")
	view._on_confirm_pressed()
	_expect(view.message_label.text.contains("クラブ名") and view.message_label.text.contains("#RRGGBB"), "長すぎる名前と色の形の誤りを示す")
	view.session.set_value("club_name", "テ\u0007FC")
	view.session.set_value("primary_color", "#1F4E96")
	view._on_confirm_pressed()
	_expect(view.message_label.text.contains("クラブ名"), "制御文字を含む名前は拒否される")


# {
#   責務: [_check_confirm_and_create: 前後に空白のある正しい入力を確認し、作成まで通ることを確かめます]
#   処理: [1: 空白つきの入力を入れて確認する; 2: 作成が押せて内容が出ることを検査する; 3: 作成して保存先ができることを検査する; 4: 確認なしの作成が拒否されることを検査する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_confirm_and_create(view: NewCampaignView) -> void:
	view.session.set_value("manager_name", "  試験 太郎  ")
	view.session.set_value("club_name", " テストFC ")
	view.session.set_value("club_short_name", "テスト")
	view.session.set_value("home_town", "試験町")
	view.session.set_value("primary_color", "#1F4E96")
	view.session.set_value("secondary_color", "#E6E6E6")
	var early: CampaignCreateResult = view.session.create()
	_expect(not early.ok, "確認の前の作成は拒否される")
	view._on_confirm_pressed()
	_expect(not view.create_button.disabled, "正しい入力の確認の後は作成できる: " + view.message_label.text)
	_expect(view.summary.visible and view.summary.text.contains("試験 太郎") and not view.summary.text.contains("  試験"), "確認の内容は前後の空白を除いて出る")
	view._on_create_pressed()
	_expect(not _created_dir.is_empty() and DirAccess.dir_exists_absolute(_created_dir), "作成の完了で保存先が分かり、フォルダができる")
	_expect(view.message_label.text == NewCampaignView.SUCCESS, "完了の文言が出る")
	_expect(not view.message_label.text.contains("ホーム画面") and not view.message_label.text.contains("次の画面"), "行き先を画面に出さない")
	_expect(view.create_button.disabled, "作成の後は二度押せない")


# {
#   責務: [_check_keyboard_submit: Enterの送信で確認が動くことを確かめます（キーボードだけの操作）]
#   処理: [1: 入力欄の送信の信号を出す; 2: 確認の結果が出ることを検査する]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_keyboard_submit(view: NewCampaignView) -> void:
	var input: LineEdit = view.inputs["club_name"] as LineEdit
	input.grab_focus()
	await process_frame
	_expect(input.has_focus(), "入力欄へキーボードで移れる")
	view.session.set_value("club_name", "別のFC")
	input.text_submitted.emit(input.text)
	await process_frame
	_expect(not view.message_label.text.is_empty(), "Enterで確認の文言が出る")


# {
#   責務: [_check_shot: 1280x720で描き、指定の保存先へ画像を残します（描けない環境では理由を出します）]
#   処理: [1: 環境変数に保存先があるか確かめる; 2: 窓の大きさを1280x720にする; 3: 数フレーム待って画像を保存する]
#   引数: [view: 画面]
#   戻り値: [void: 画像を保存します]
#   副作用: [環境変数の保存先にPNGを書きます]
# }
func _check_shot(view: NewCampaignView) -> void:
	var path: String = OS.get_environment("KADOCALCIO_NEW_CAMPAIGN_SHOT")
	if path.is_empty():
		return
	DisplayServer.window_set_size(SHOT_SIZE)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.session.set_value("club_name", "テストFC")
	view._on_confirm_pressed()
	for frame: int in 4:
		await process_frame
	var image: Image = root.get_texture().get_image()
	_expect(image.save_png(path) == OK, "画像を保存できる: " + path)
	_expect(image.get_width() == SHOT_SIZE.x and image.get_height() == SHOT_SIZE.y, "画像は1280x720")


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
