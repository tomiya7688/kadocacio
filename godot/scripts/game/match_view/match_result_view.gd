# {
#   責務: [MatchResultView: 試合の結果画面（得点と得点者・主な数字・カードと交代・手に入れた課題・次へ・ダイジェスト・時系列の一覧）を表示します]
#   フィールド: [next_pressed: 次へが押された; digest_pressed: ダイジェストが押された; timeline_pressed: 時系列の一覧の行（出来事の添字）が押された時に添字を渡す信号; _score: 得点の文字; _scorers: 得点者の文字; _stats: 主な数字の表; _cards: カードと交代の文字; _tasks: 手に入れた課題の文字; _timeline_box: 時系列の行の入れ物; _next・_digest: 次へ・ダイジェストのボタン]
#   補足: [記録の値だけを表示し、試合を計算し直しません。キーボードだけで操作できるよう、ボタンと時系列の行を順にフォーカスできます]
# }
class_name MatchResultView
extends Control

signal next_pressed
signal digest_pressed
signal timeline_pressed(index: int)

var _score: Label = null
var _scorers: Label = null
var _stats: GridContainer = null
var _cards: Label = null
var _tasks: Label = null
var _injuries: Label = null
var _timeline_box: VBoxContainer = null
var _next: Button = null
var _digest: Button = null


# {
#   責務: [_ready: 結果画面の部品を作り、キーボードで触れる順に並べます]
#   処理: [1: 見出し・得点・主な数字・カードと交代・課題の欄を作る; 2: 時系列の一覧を作る（スクロールできる）; 3: 次へ・ダイジェスト・全タイムラインの行の順で押せるようにする]
#   引数: []
#   戻り値: [void: 子の部品を作ります]
# }
func _ready() -> void:
	var column: VBoxContainer = UiLayout.page(self, "試合結果")
	column.add_theme_constant_override("separation", 8)
	_score = UiLayout.label("", 36)
	column.add_child(_score)
	_scorers = UiLayout.label("", 18)
	column.add_child(_scorers)
	var middle: HBoxContainer = HBoxContainer.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 24)
	column.add_child(middle)
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_child(left)
	_stats = GridContainer.new()
	_stats.columns = 3
	left.add_child(_stats)
	_cards = UiLayout.label("", 16)
	left.add_child(_cards)
	_tasks = UiLayout.label("", 16)
	left.add_child(_tasks)
	_injuries = UiLayout.label("", 16)
	left.add_child(_injuries)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var timeline_column: VBoxContainer = VBoxContainer.new()
	timeline_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_child(timeline_column)
	timeline_column.add_child(UiLayout.label("時系列（全タイムライン）", 18))
	timeline_column.add_child(scroll)
	_timeline_box = VBoxContainer.new()
	_timeline_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_timeline_box)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	_next = UiLayout.button("次へ")
	_next.pressed.connect(next_pressed.emit)
	row.add_child(_next)
	_digest = UiLayout.button("ダイジェスト")
	_digest.pressed.connect(digest_pressed.emit)
	row.add_child(_digest)


# {
#   責務: [show_result: 記録から結果画面の内容を作ります]
#   処理: [1: MatchResultSummary で値を作る; 2: 得点・得点者・主な数字・カードと交代を表示する; 3: 手に入れた課題を表示する; 4: 時系列の行を作り直す]
#   引数: [record: 読み直した試合の記録; earned_tasks: 手に入れた課題の名前（呼び出し側が渡す。無ければ空）; after_match_injuries: 試合後に分かった怪我の文（試合核には無いため時系列へは出さず、別の欄に出す。無ければ空）]
#   戻り値: [void: 表示を更新します]
#   副作用: [時系列の行を作り直します]
# }
func show_result(record: MatchReplayRecord, earned_tasks: Array[String], after_match_injuries: Array[String] = []) -> void:
	var summary: Dictionary = MatchResultSummary.build(record)
	var home: String = str(record.team_names.get(str(record.final_result.get("home_team_id", "")), "ホーム"))
	var away: String = str(record.team_names.get(str(record.final_result.get("away_team_id", "")), "アウェイ"))
	_score.text = "%s  %d - %d  %s" % [home, summary["score_home"], summary["score_away"], away]
	var scorer_texts: Array[String] = []
	for scorer: Dictionary in summary["scorers"] as Array:
		scorer_texts.append("%d分 %s（%s）" % [scorer["minute"], scorer["player"], scorer["team"]])
	_scorers.text = "得点: " + ("、".join(scorer_texts) if not scorer_texts.is_empty() else "なし")
	_fill_stats(summary["stats"] as Array, home, away)
	var card_texts: Array[String] = []
	for row: Dictionary in summary["cards"] as Array:
		card_texts.append(str(row["text"]))
	_cards.text = "カード: " + ("、".join(card_texts) if not card_texts.is_empty() else "なし")
	_tasks.text = "手に入れた課題: " + ("、".join(earned_tasks) if not earned_tasks.is_empty() else "なし")
	_injuries.text = "試合後に分かった怪我: " + ("、".join(after_match_injuries) if not after_match_injuries.is_empty() else "なし")
	_rebuild_timeline(summary["timeline"] as Array)
	_next.grab_focus()


# {
#   責務: [_fill_stats: 主な数字の表を、項目・ホーム・アウェイの3列で作り直します]
#   処理: [1: 既存の子を消す; 2: 見出しの行を作る; 3: 項目ごとに3つの文字を並べる]
#   引数: [stats: 項目・ホーム・アウェイの辞書の配列; home: ホームの名前; away: アウェイの名前]
#   戻り値: [void: 表を作り直します]
# }
func _fill_stats(stats: Array, home: String, away: String) -> void:
	for child: Node in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()
	for text: String in ["項目", home, away]:
		_stats.add_child(UiLayout.label(text, 18))
	for item: Variant in stats:
		var row: Dictionary = item as Dictionary
		_stats.add_child(UiLayout.label(str(row["label"]), 18))
		_stats.add_child(UiLayout.label(str(row["home"]), 18))
		_stats.add_child(UiLayout.label(str(row["away"]), 18))


# {
#   責務: [_rebuild_timeline: 時系列の行を作り直します（行は押せて、押すと出来事の添字を伝えます）]
#   処理: [1: 既存の行を消す; 2: 出来事ごとに分と文のボタンを作る; 3: 押された行の添字を信号で伝える]
#   引数: [rows: 分・文・種類・出来事IDの辞書の配列]
#   戻り値: [void: 行を作り直します]
# }
func _rebuild_timeline(rows: Array) -> void:
	# 古い行は木から外してから消します（消える前に二重に見えたり、古いボタンへ焦点が移ったりしないように）。
	for child: Node in _timeline_box.get_children():
		_timeline_box.remove_child(child)
		child.queue_free()
	for index: int in rows.size():
		var row: Dictionary = rows[index] as Dictionary
		var button: Button = UiLayout.button(str(row["mark"]) + str(row["text"]))
		button.custom_minimum_size.y = 36
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# 得点・カード・交代は色でも見分けられるようにします（文字の印と併用）。
		var tint: Color = _tint_of(str(row["kind"]))
		if tint != Color.WHITE:
			button.add_theme_color_override("font_color", tint)
		button.pressed.connect(timeline_pressed.emit.bind(index))
		_timeline_box.add_child(button)


# {
#   責務: [timeline_row_count: 時系列の行の数を返します（検査用）]
#   処理: [1: 入れ物の子の数を返す]
#   引数: []
#   戻り値: [int: 行の数]
# }
func timeline_row_count() -> int:
	return _timeline_box.get_child_count() if _timeline_box != null else 0


# {
#   責務: [_tint_of: 出来事の種類から一覧の文字色を返します]
#   処理: [1: 得点は黄、カードは赤寄り、交代は水色、その他は白を返す]
#   引数: [kind: 出来事の種類]
#   戻り値: [Color: 文字色]
# }
func _tint_of(kind: String) -> Color:
	if kind == "goal":
		return Color(1.0, 0.86, 0.3)
	if kind == "card":
		return Color(1.0, 0.5, 0.45)
	if kind == "substitution":
		return Color(0.55, 0.85, 1.0)
	return Color.WHITE
