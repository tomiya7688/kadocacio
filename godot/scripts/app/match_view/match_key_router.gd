# {
#   責務: [MatchKeyRouter: 試合画面のキー入力と選手一覧の開閉を、各操作へ振り分けます（試合の演算はしません）]
#   フィールド: [_view: 操作を受ける観戦画面; _side_before_list: 一覧を開く前の観戦欄の表示（閉じた時に戻します）]
#   補足: [キーの扱いは観戦画面の状態（確認欄・スキップ・結果欄・一覧）を読んで決めます]
# }
class_name MatchKeyRouter
extends RefCounted

const ZOOM_OUT_KEYS: Array[int] = [KEY_MINUS, KEY_KP_SUBTRACT, KEY_BRACKETLEFT]
const ZOOM_IN_KEYS: Array[int] = [KEY_EQUAL, KEY_KP_ADD, KEY_BRACKETRIGHT]

var _view: GodotMatchView
var _side_before_list: bool = true


# {
#   責務: [_init: 操作を受ける観戦画面を覚えます]
#   処理: [1: 観戦画面を覚える]
#   引数: [view: 観戦画面]
#   戻り値: [void]
# }
func _init(view: GodotMatchView) -> void:
	_view = view


# {
#   責務: [handle_input: パネルや部品より先に扱うキー（Tab・Space・結果欄の決定とT）を処理します]
#   処理: [1: 押下でないキーは扱わない; 2: Tabは選手一覧の開閉、Spaceは結果欄なら戻る・それ以外は一時停止; 3: 結果欄で一覧が閉じていれば決定キーとTで戻る; 4: 結果欄でも「戻る」以外のボタンにフォーカスがあればSpace・決定キーはそのボタンへ渡す]
#   引数: [event: 入力イベント]
#   戻り値: [bool: 扱った時true（呼び出し側が入力を消費します）]
# }
func handle_input(event: InputEvent) -> bool:
	var key: int = _pressed_key(event)
	if key < 0:
		return false
	var hud: MatchHud = _view.hud
	if key == KEY_TAB:
		toggle_player_list()
	elif key == KEY_SPACE:
		if hud.result_panel.visible:
			# 「戻る」以外のボタンにフォーカスがあれば、Spaceはそのボタンの押下にします。
			if _focus_on_other_button():
				return false
			_view.request_leave()
		else:
			_view.toggle_pause()
	elif hud.result_panel.visible and not _view.player_list.visible and [KEY_ENTER, KEY_KP_ENTER].has(key) and not _focus_on_other_button():
		_view.request_leave()
	elif hud.result_panel.visible and not _view.player_list.visible and key == KEY_T:
		_view.request_leave()
	else:
		return false
	return true


# {
#   責務: [handle_unhandled: 停止・速度・ズーム・選手一覧・戻る・再戦のキー操作を振り分けます]
#   処理: [1: 押下でないキーは扱わない; 2: P・数字・F・L・G・T・R・-・=を各操作へ振り分ける]
#   引数: [event: 入力イベント]
#   戻り値: [bool: 扱った時true（呼び出し側が入力を消費します）]
# }
func handle_unhandled(event: InputEvent) -> bool:
	var key: int = _pressed_key(event)
	if key < 0:
		return false
	# 他会場の速報を開いている間は、そのキー（閉じる・スクロール）を先に扱います。
	if _view.other_matches != null and _view.other_matches.visible and _view._other_matches_key(key):
		return true
	if key == KEY_O and _view.league_session != null:
		_view.toggle_other_matches()
		return true
	var speeds: Array = MatchProtocol.values()["speeds"] as Array
	var list_open: bool = _view.player_list.visible
	if key == KEY_P:
		_view.toggle_pause()
	elif key >= KEY_1 and key < KEY_1 + speeds.size():
		_view.set_speed(int(speeds[key - KEY_1] as float))
	elif key == KEY_F:
		cycle_speed()
	elif key == KEY_T and not list_open and (_view.hud.result_panel.visible or _view.session.kernel.is_paused()):
		_view.request_leave()
	elif key == KEY_R and not list_open:
		_view.request_rematch()
	elif key == KEY_L:
		toggle_player_list()
	elif key == KEY_G and list_open:
		# 能力ランク表示は選手一覧の表示中だけ切り替えます（閉じている時のGは何もしません）。
		_view.player_list.toggle_rank_mode()
	elif ZOOM_OUT_KEYS.has(key):
		_view.change_zoom(-1)
	elif ZOOM_IN_KEYS.has(key):
		_view.change_zoom(1)
	else:
		return false
	return true


# {
#   責務: [_focus_on_other_button: 今のフォーカスが「戻る」以外のボタンにあるかを返します（決定キーをそのボタンへ渡すため）]
#   処理: [1: 画面のフォーカス先を取る; 2: ボタンで、結果欄の戻るボタンではなければtrueを返す]
#   引数: []
#   戻り値: [bool: 他のボタンにフォーカスがあればtrue]
# }
func _focus_on_other_button() -> bool:
	var focused: Control = _view.get_viewport().gui_get_focus_owner()
	return focused is Button and focused != _view.hud.result_back_button


# {
#   責務: [_pressed_key: 扱ってよい押下のキーコードを返します（確認欄・非表示・未準備の時は-1）]
#   処理: [1: 画面が表示中で押下のキーかを調べる; 2: 確認欄・試合核・一覧が無い時は-1を返す; 3: キーコードを返す]
#   引数: [event: 入力イベント]
#   戻り値: [int: キーコード。扱わない時は-1]
# }
func _pressed_key(event: InputEvent) -> int:
	if not _view.is_visible_in_tree() or not event is InputEventKey or not event.is_pressed() or event.is_echo() or _view.is_leave_open():
		return -1
	if _view.session == null or _view.session.kernel == null or _view.player_list == null:
		return -1
	return (event as InputEventKey).keycode


# {
#   責務: [toggle_player_list: 選手一覧を開閉します（開いても試合は止めません。スキップ中と確認の表示中は開きません）]
#   処理: [1: 確認・スキップ中は何もしない; 2: 開いていれば閉じる; 3: 閉じていれば選手の値を読んで開き、閉じるボタンへフォーカスを移す]
#   引数: []
#   戻り値: [void]
# }
func toggle_player_list() -> void:
	if _view.player_list == null or _view.skip != null or _view.dialog_open:
		return
	if _view.player_list.visible:
		hide_list()
		# 観戦欄を戻してから、その中の「選手一覧」ボタンへフォーカスを移します（隠れた部品へ移さない）。
		_view.side.list_button.grab_focus()
	else:
		_show_list()
		_view.player_list.close_button.grab_focus()


# {
#   責務: [hide_list: 選手一覧を閉じ、開く前の観戦欄の表示へ戻します（経路によらず同じ戻し方にします）]
#   処理: [1: 一覧が閉じていれば何もしない; 2: 一覧を隠す; 3: 観戦欄を開く前の表示へ戻す]
#   引数: []
#   戻り値: [void]
# }
func hide_list() -> void:
	if not _view.player_list.visible:
		return
	_view.player_list.hide()
	_view.side.visible = _side_before_list


# {
#   責務: [refresh_player_list: 選手一覧を開いている時だけ、選手の値を読み直して行を作り直します]
#   処理: [1: 一覧が閉じていれば何もしない; 2: 開いていれば今の選手の値で行を描く]
#   引数: []
#   戻り値: [void]
# }
func refresh_player_list() -> void:
	if _view.player_list.visible:
		_view.player_list.show_rows(MatchFrameReader.read_player_rows(_view.session.kernel))


# {
#   責務: [cycle_speed: Fキーで再生速度を次の段へ進めます（Pythonと同じく最後の次は最初へ戻ります）]
#   処理: [1: 操作を受け付けられない時は何もしない; 2: 今の速度の段を探す; 3: 次の段の速度を送る]
#   引数: []
#   戻り値: [void]
# }
func cycle_speed() -> void:
	if not _view.can_operate():
		return
	var speeds: Array = MatchProtocol.values()["speeds"] as Array
	var current: int = _view.session.kernel.speed()
	var index: int = 0
	for item: int in speeds.size():
		if int(speeds[item] as float) == current:
			index = item
	_view.set_speed(int(speeds[(index + 1) % speeds.size()] as float))


# {
#   責務: [_show_list: 選手一覧を開き、その間は右の観戦欄を隠して背後の文字と重ならないようにします]
#   処理: [1: 一覧が開いていれば何もしない; 2: 開く前の観戦欄の表示を覚える; 3: 観戦欄を隠す; 4: 今の選手の値を読んで一覧を開く]
#   引数: []
#   戻り値: [void]
# }
func _show_list() -> void:
	if _view.player_list.visible:
		return
	_side_before_list = _view.side.visible
	_view.side.visible = false
	_view.player_list.show_rows(MatchFrameReader.read_player_rows(_view.session.kernel))


