class_name MatchLogBlock
extends VBoxContainer
# {
#   責務: [MatchLogBlock: 試合ログの新しい順の行を、新しく増えた時だけ書き換えて表示します]
#   フィールド: [HISTORY: 保持する件数の上限（Pythonのdeque maxlen=8と同じ）; SHOWN_ROWS: 画面に並べる行数; _entries: 保持中の行（新しい順）; _rows: 表示用の文字]
#   補足: [イベントの追加は親が読み取り関数で取り出して渡します。この部品は状態を読まず、受け取った分だけ記録します]
# }

const HISTORY: int = 8
const SHOWN_ROWS: int = 6

var _entries: Array[Dictionary] = []
var _rows: Array[Label] = []


# {
#   責務: [_ready: 見出しと表示用の行を作ります]
#   処理: [1: 見出しを作る; 2: 表示行を作って空にする]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 2)
	var title: Label = Label.new()
	title.text = "試合ログ"
	title.accessibility_name = "試合ログ"
	title.add_theme_font_size_override("font_size", 15)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	for index: int in SHOWN_ROWS:
		var row: Label = Label.new()
		row.add_theme_font_size_override("font_size", 12)
		row.clip_text = true
		row.custom_minimum_size = Vector2(232, 0)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(row)
		_rows.append(row)
	_render()


# {
#   責務: [append: 新しく増えたイベントを新しい順の先頭へ加え、上限を超えた古い行を捨てます]
#   処理: [1: 空なら何もしない; 2: 受け取った順に先頭へ挿入する; 3: 上限を超えた分を末尾から削る; 4: 表示を更新する]
#   引数: [events: 古い順の新しいイベント（sequence・game_time・textを持つ）]
#   戻り値: [void]
# }
func append(events: Array[Dictionary]) -> void:
	if events.is_empty():
		return
	for event: Dictionary in events:
		_entries.push_front({"minute": int(floorf((event["game_time"] as float) / 60.0)), "text": event["text"] as String})
	while _entries.size() > HISTORY:
		_entries.pop_back()
	_render()


# {
#   責務: [_render: 保持中の行を表示用の文字へ写します]
#   処理: [1: 件数の分だけ分と内容を並べる; 2: 残りの行は空にする]
#   引数: []
#   戻り値: [void]
# }
func _render() -> void:
	for index: int in _rows.size():
		var row: Label = _rows[index]
		if index < _entries.size():
			var entry: Dictionary = _entries[index]
			var text: String = "%02d' %s" % [entry["minute"] as int, entry["text"] as String]
			if row.text != text:
				row.text = text
				row.accessibility_name = text
		elif not row.text.is_empty():
			row.text = ""
			row.accessibility_name = "試合ログ（空）"
