# {
#   責務: [LeagueEditorSchedulePanel: 表示中のリーグの通常の試合を頁ごとに並べ、試合日を前後へずらす表示です]
#   フィールド: [caption_label: 注意の文; list_box: 今の頁の試合の行; page_label: 頁の表示; prev_button: 前の頁; next_button: 次の頁; _session: 画面の状態; _actions: 操作の中継]
#   補足: [1頁はLeagueEditorSession.SCHEDULE_PER_PAGE件です。入れ替え戦は固定のため一覧に出しません（Python参照と同じ）]
# }
class_name LeagueEditorSchedulePanel
extends VBoxContainer

var caption_label: Label
var template_note: Label
var list_box: VBoxContainer
var page_label: Label
var prev_button: Button
var next_button: Button
var _session: LeagueEditorSession
var _actions: LeagueEditorActions


# {
#   責務: [_init: 操作する状態と中継を受け取ります]
#   処理: [1: 状態と中継を覚えます]
#   引数: [session: 画面の状態; actions: 操作の中継]
#   戻り値: [void: 部品はまだ作りません]
# }
func _init(session: LeagueEditorSession, actions: LeagueEditorActions) -> void:
	_session = session
	_actions = actions


# {
#   責務: [_ready: 注意の文・行の置き場・頁の操作を作り、状態の変化をつなぎます]
#   処理: [1: 注意の文を作ります; 2: 行を並べる箱を作ります; 3: 頁の操作を作り、changedをつないで写します]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	caption_label = UiLayout.label("自動生成後の未消化試合日を変更できます（入れ替え戦は固定）", 13)
	add_child(caption_label)
	# テンプレートでの変更は確認用です（テンプレートに保存欄が無く、開き直すと消えます）。
	template_note = UiLayout.label("ここでの変更は確認用で、テンプレートには保存されません。進行中のリーグの『リーグ戦編集』で変更できます", 13)
	template_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(template_note)
	list_box = VBoxContainer.new()
	list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(list_box)
	var pager: HFlowContainer = HFlowContainer.new()
	add_child(pager)
	prev_button = TeamEditorWidgets.button("前へ", _turn.bind(-1))
	pager.add_child(prev_button)
	next_button = TeamEditorWidgets.button("次へ", _turn.bind(1))
	pager.add_child(next_button)
	page_label = UiLayout.label("", 13)
	pager.add_child(page_label)
	_session.changed.connect(refresh)
	refresh()


# {
#   責務: [refresh: 今の頁の試合の行と頁の表示を作り直します]
#   処理: [1: 試合の一覧と頁の数を求めて頁を収めます; 2: 行の箱を空にしてから今の頁の行を作ります; 3: 注意と頁の操作の有効さを写します]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func refresh() -> void:
	if list_box == null or _session.state == null:
		return
	template_note.visible = not _session.season_mode
	var fixtures: Array = _session.schedule_fixtures()
	var per_page: int = LeagueEditorSession.SCHEDULE_PER_PAGE
	var last_page: int = maxi(0, ceili(float(fixtures.size()) / per_page) - 1)
	if _session.schedule_page > last_page:
		_session.schedule_page = last_page
	var focus_key: String = LeagueEditorFocus.remember(list_box)
	for child: Node in list_box.get_children():
		list_box.remove_child(child)
		child.queue_free()
	if fixtures.is_empty():
		list_box.add_child(UiLayout.label("2チーム以上配置するとホーム＆アウェーの日程が自動生成されます", 15))
	var start: int = _session.schedule_page * per_page
	for fixture: Variant in fixtures.slice(start, start + per_page):
		list_box.add_child(_build_row(fixture as Dictionary))
	LeagueEditorFocus.restore(list_box, focus_key)
	page_label.text = "%d/%d" % [_session.schedule_page + 1, last_page + 1]
	prev_button.disabled = _session.schedule_page <= 0
	next_button.disabled = _session.schedule_page >= last_page
	prev_button.visible = last_page > 0
	next_button.visible = last_page > 0
	page_label.visible = last_page > 0


# {
#   責務: [_turn: 頁を前後へ送ります]
#   処理: [1: 今の頁に足した値を状態へ渡します（範囲は状態の表示で収めます）]
#   引数: [amount: 送る頁数（負で前）]
#   戻り値: [void: 表示は状態から更新します]
# }
func _turn(amount: int) -> void:
	_session.set_schedule_page(_session.schedule_page + amount)


# {
#   責務: [_build_row: 試合1件の行（節・対戦・日・ずらすボタン）を作ります]
#   処理: [1: 節と対戦の名前を入れます; 2: 日を中央に出します; 3: -7・-1・+1・+7のボタンを並べます]
#   引数: [fixture: 試合の辞書]
#   戻り値: [Control: 行]
# }
func _build_row(fixture: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var round_label: Label = UiLayout.label("第%d節" % JsonValue.integer(fixture.get("round", 0)), 13)
	round_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	# 1行で出します（「第N節」が縦に折り返さないように、幅も確保します）
	round_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	round_label.custom_minimum_size = Vector2(72, 0)
	row.add_child(round_label)
	# 対戦名は空きいっぱいまで出し、入りきらない時だけ省略記号にします（全文はツールチップで見せます）。
	var full_match: String = "%s vs %s" % [str(fixture.get("home_name", "")), str(fixture.get("away_name", ""))]
	var match_label: Label = UiLayout.label(full_match, 14)
	match_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	match_label.clip_text = true
	match_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	match_label.tooltip_text = full_match
	match_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(match_label)
	# 数値とボタンを1つの並びにして離さないようにします（-7 -1 日付 +1 +7）。
	var fixture_id: String = str(fixture.get("id", ""))
	var day_box: HBoxContainer = HBoxContainer.new()
	day_box.add_theme_constant_override("separation", 4)
	row.add_child(day_box)
	for amount: int in [-7, -1]:
		day_box.add_child(LeagueEditorFocus.mark(TeamEditorWidgets.button("%+d" % amount, _actions.shift_fixture.bind(fixture_id, amount)), "fixture:%s:%d" % [fixture_id, amount]))
	var day_label: Label = UiLayout.label("%d日目" % JsonValue.integer(fixture.get("day", 0)), 14)
	day_label.custom_minimum_size = Vector2(80, 0)
	day_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	day_box.add_child(day_label)
	for amount: int in [1, 7]:
		day_box.add_child(LeagueEditorFocus.mark(TeamEditorWidgets.button("%+d" % amount, _actions.shift_fixture.bind(fixture_id, amount)), "fixture:%s:%d" % [fixture_id, amount]))
	return row
