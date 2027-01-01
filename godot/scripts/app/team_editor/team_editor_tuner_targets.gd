# {
#   責務: [TeamEditorTunerTargets: 分野ごとのカードを並べ、基準値の入力・ランク指定・平均と評価を表示します]
#   フィールド: [tuner: チューナーの状態; _cards: 分野のIDからカードの部品（name・line・rank・grade・text）の辞書; _ranks: ランク指定の並び（表示名）]
#   補足: [幅に合わせて列数を変えます。数値は下書きから計算し、入力と選択の結果はチューナーへ渡します]
# }
class_name TeamEditorTunerTargets
extends GridContainer

# 文字が明るい背景の上で読めるよう、ランクごとの色は暗い背景に合わせた明るい色にします。
const GRADE_COLORS: Dictionary = {
	"S": Color("f6c85f"), "A": Color("7fe0a6"), "B": Color("8cc8f2"),
	"C": Color("d3d9e2"), "D": Color("f0b49a"), "E": Color("ff9e91"),
}
const CARD_MIN_WIDTH: float = 200.0
const COLUMNS_MAX: int = 4
const CARD_BG: Color = Color("1b3338")
const CARD_BORDER: Color = Color("3e6269")
# 計算中に無効になった欄の文字の色です。カードの背景に対して4.5対1以上になるよう明るくします。
const DISABLED_TEXT: Color = Color("b4c6c2")

var tuner: TeamEditorTuner
var _cards: Dictionary = {}
var _ranks: PackedStringArray = PackedStringArray()


# {
#   責務: [_init: チューナーの状態を受け取り、分野ごとのカードを作ります]
#   処理: [1: 目標ランクの並びを契約から作る; 2: 分野ごとにカードの部品を作る; 3: 幅が変わったら列数を合わせる]
#   引数: [state: チューナーの状態]
#   戻り値: [void: 子部品を作ります]
# }
func _init(state: TeamEditorTuner = null) -> void:
	tuner = state
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("h_separation", 8)
	add_theme_constant_override("v_separation", 8)
	_ranks = TeamRank.rank_labels()
	for category: Variant in tuner.categories:
		_add_card(category as Dictionary)
	resized.connect(_fit_columns)
	_fit_columns()


# {
#   責務: [refresh: 下書きの値に合わせて、すべてのカードの文字・ランク・入力の可否を直します]
#   処理: [1: 下書きが無ければ何もしない; 2: 分野の平均とランクを計算する; 3: 表示対象（選手単体かチーム全体か）に合わせて文字を作る; 4: 入力中の欄は書き換えない]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	if tuner.draft == null:
		return
	var payload: Dictionary = tuner.draft.payload
	var summaries: Dictionary = TeamAdjustService.category_summaries(payload, tuner.options)
	var has_player: bool = tuner.has_player()
	var player: Dictionary = tuner.draft.current_player() if has_player else {}
	var busy: bool = tuner.is_busy()
	for category: Variant in tuner.categories:
		var definition: Dictionary = category as Dictionary
		var category_id: String = str(definition.get("id"))
		var card: Dictionary = _cards[category_id] as Dictionary
		_set_card_name(card, definition)
		var summary: Array = summaries.get(category_id, [0.0, "E"]) as Array
		var team_average: float = TeamEditorNumber.as_float(summary[0])
		var team_grade: String = str(summary[1])
		var player_average: float = TeamTunerAdjust.category_average(player, definition) if has_player else 0.0
		var player_grade: String = TeamRank.rank_for_average(player_average)
		var showing_player: bool = tuner.scope_is_player()
		var average: float = player_average if showing_player else team_average
		var grade: String = player_grade if showing_player else team_grade
		(card["grade"] as Label).text = grade
		var grade_color: Color = GRADE_COLORS.get(grade, Color("edf4f2")) as Color
		(card["grade"] as Label).add_theme_color_override("font_color", grade_color)
		var prefix: String = "PLAYER" if showing_player else "TEAM"
		(card["text"] as Label).text = "%s %.0f" % [prefix, average]
		(card["text"] as Label).tooltip_text = (card["text"] as Label).text
		_set_secondary(card, has_player, showing_player, team_average, team_grade, player_average, player_grade, category_id)
		_set_input(card, category_id, busy)


# {
#   責務: [_add_card: 分野1件のカードを作り、入力とランクの変更をチューナーへつなぎます]
#   処理: [1: 見た目の箱と部品を作る; 2: 基準値の入力とランク指定を作る; 3: 入力と選択の通知をつなぐ; 4: 表へ追加する]
#   引数: [category: 分野の定義]
#   戻り値: [void: 子部品を追加します]
# }
func _add_card(category: Dictionary) -> void:
	var category_id: String = str(category.get("id"))
	var box: PanelContainer = PanelContainer.new()
	box.add_theme_stylebox_override("panel", _box_style())
	box.custom_minimum_size.x = CARD_MIN_WIDTH
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(box)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	box.add_child(column)
	var name_label: Label = _clipped_label(13)
	column.add_child(name_label)
	var input_row: HBoxContainer = HBoxContainer.new()
	column.add_child(input_row)
	var caption: Label = TeamEditorWidgets.caption("基準")
	caption.add_theme_font_size_override("font_size", 13)
	input_row.add_child(caption)
	var line: LineEdit = LineEdit.new()
	line.accessibility_name = "基準値 " + str(category.get("label", category_id))
	line.custom_minimum_size.x = 76
	line.max_length = 5
	# 計算中の入力欄の文字も暗い背景の上で4.5対1以上の対比になるよう、明るい色を使います。
	line.add_theme_color_override("font_uneditable_color", DISABLED_TEXT)
	line.text_changed.connect(func(text: String) -> void: tuner.set_target(category_id, text))
	line.text_submitted.connect(func(_text: String) -> void: tuner.commit_targets())
	line.focus_exited.connect(tuner.commit_targets)
	input_row.add_child(line)
	var rank: OptionButton = TeamEditorWidgets.options("目標ランク " + str(category.get("label", category_id)), [])
	rank.custom_minimum_size.x = 84
	for label: String in _ranks:
		TeamEditorWidgets.add_value(rank, label)
	rank.item_selected.connect(func(index: int) -> void: tuner.set_target_rank(category_id, _ranks[index]))
	input_row.add_child(rank)
	var grade_row: HBoxContainer = HBoxContainer.new()
	column.add_child(grade_row)
	var grade: Label = Label.new()
	grade.add_theme_font_size_override("font_size", 26)
	grade.custom_minimum_size.x = 40
	grade.accessibility_name = "評価 " + str(category.get("label", category_id))
	grade_row.add_child(grade)
	var text: Label = _clipped_label(13)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grade_row.add_child(text)
	var secondary: Label = _clipped_label(12)
	column.add_child(secondary)
	_cards[category_id] = {"name": name_label, "line": line, "rank": rank, "grade": grade, "text": text, "secondary": secondary, "definition": category}


# {
#   責務: [_clipped_label: 文字を省略して表示する一行の文字部品を作ります（全文はツールチップに出します）]
#   処理: [1: 折り返しを止める; 2: 欄から溢れた分を切る; 3: 文字の大きさを決める]
#   引数: [font_size: 文字の大きさ]
#   戻り値: [Label: 親に追加していない文字部品]
# }
func _clipped_label(font_size: int) -> Label:
	var label: Label = Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	label.add_theme_font_size_override("font_size", font_size)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


# {
#   責務: [_set_card_name: カードの分野名と裏能力の印を書きます]
#   処理: [1: 分野名を作る; 2: 裏能力なら印を付ける; 3: 全文をツールチップに出す]
#   引数: [card: カードの部品; definition: 分野の定義]
#   戻り値: [void: 文字を書きます]
# }
func _set_card_name(card: Dictionary, definition: Dictionary) -> void:
	var label_text: String = str(definition.get("label", definition.get("id")))
	if TeamEditorNumber.truthy(definition.get("hidden", false)):
		label_text += "  ※裏"
	var name_label: Label = card["name"] as Label
	name_label.text = label_text
	name_label.tooltip_text = label_text
	name_label.accessibility_name = label_text


# {
#   責務: [_set_secondary: 二行目（対象の反対側の平均と目標ランク）を書きます]
#   処理: [1: 選手がいなければ空にする; 2: 選手単体の表示ならチームの平均を、チーム全体の表示なら選手の平均を添える; 3: 目標ランクを添える]
#   引数: [card: カードの部品; has_player: 選手がいるか; showing_player: 選手単体の表示か; team_average・team_grade: チームの平均とランク; player_average・player_grade: 選手の平均とランク; category_id: 分野のID]
#   戻り値: [void: 文字を書きます]
# }
func _set_secondary(card: Dictionary, has_player: bool, showing_player: bool, team_average: float, team_grade: String, player_average: float, player_grade: String, category_id: String) -> void:
	var secondary: Label = card["secondary"] as Label
	if not has_player:
		secondary.text = ""
		secondary.tooltip_text = ""
		return
	var other: String = "TEAM %.0f  %s" % [team_average, team_grade] if showing_player else "選手 %.0f  %s" % [player_average, player_grade]
	var target: float = TeamEditorNumber.to_number(tuner.target_text(category_id))
	secondary.text = "%s　目標%s" % [other, TeamRank.rank_for_average(target)]
	secondary.tooltip_text = secondary.text


# {
#   責務: [_set_input: 基準値の入力欄とランクの選択を、値と計算中かに合わせます]
#   処理: [1: 入力中（フォーカスあり）なら文字を書き換えない; 2: 違う時だけ文字を入れる; 3: ランクを目標値に合わせて選ぶ（通知は出さない）; 4: 計算中は入力と選択を止める]
#   引数: [card: カードの部品; category_id: 分野のID; busy: 計算中か]
#   戻り値: [void: 入力欄の状態を書きます]
# }
func _set_input(card: Dictionary, category_id: String, busy: bool) -> void:
	var line: LineEdit = card["line"] as LineEdit
	var text: String = tuner.target_text(category_id)
	if not line.has_focus() and line.text != text:
		line.text = text
	line.editable = not busy
	var rank: OptionButton = card["rank"] as OptionButton
	var target_rank: String = TeamRank.rank_for_average(TeamEditorNumber.to_number(text))
	var index: int = _ranks.find(target_rank)
	if index >= 0 and rank.selected != index:
		rank.select(index)
	rank.disabled = busy
	rank.add_theme_color_override("font_disabled_color", DISABLED_TEXT)


# {
#   責務: [_fit_columns: 幅に合わせてカードの列数を決めます]
#   処理: [1: 幅を見て入る列数を計算する; 2: 列数の上限と下限（1）の内に収める]
#   引数: []
#   戻り値: [void: 列数を変えます]
# }
func _fit_columns() -> void:
	var width: float = size.x
	columns = clampi(int(floorf(width / (CARD_MIN_WIDTH + 8.0))), 1, COLUMNS_MAX)


# {
#   責務: [_box_style: カードの背景と縁の見た目を作ります]
#   処理: [1: 背景色と縁の色を決める; 2: 角の丸みと余白を入れる]
#   引数: []
#   戻り値: [StyleBoxFlat: 見た目]
# }
func _box_style() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = CARD_BG
	box.border_color = CARD_BORDER
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	return box
