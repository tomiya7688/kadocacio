# {
#   責務: [NewCampaignSession: 新規クラブの画面の状態です。入力の受け取り・前後の空白の除去・色の形の検査・確認・選手の確認（作り直し）・作成を、画面に依存せず扱います]
#   フィールド: [values: 欄の名前から入力文字列; confirmed: 確認が済んでいるかの印（入力が変わると偽に戻ります）; saves_dir: キャンペーンの保存先; seed_value: 確認で決めた種（負なら未決定）; last_preview: 直近の選手の確認結果; busy: 作成の途中かの印（二重の作成を防ぎます）]
#   補足: [作成の前には必ず確認を通します。作成は確認で決めた種をそのまま使い、作成の時に振り直しません。問題の文言は利用者向けの日本語です。行き先（次の画面）は出しません]
# }
class_name NewCampaignSession
extends RefCounted

const FIELD_ORDER: Array[String] = ["manager_name", "club_name", "club_short_name", "home_town", "primary_color", "secondary_color"]
const TEXT_FIELDS: Array[String] = ["manager_name", "club_name", "club_short_name", "home_town"]
const COLOR_FIELDS: Array[String] = ["primary_color", "secondary_color"]
const FIELD_LABELS: Dictionary = {
	"manager_name": "監督名",
	"club_name": "クラブ名",
	"club_short_name": "略称",
	"home_town": "ホームタウン",
	"primary_color": "メインの色",
	"secondary_color": "サブの色",
}
const HEX_PATTERN: String = "^#[0-9A-Fa-f]{6}$"
const DEFAULT_TEMPLATE_ID: StringName = &"local_start"
const DEFAULT_PRIMARY: String = "#1F4E96"
const DEFAULT_SECONDARY: String = "#E6E6E6"
const BUSY_TEXT: String = "作成しています。しばらくお待ちください"
const NEED_CONFIRM: String = "作成する前に『確認する』を押してください"
const BUSY_REFUSED: String = "作成の途中です"

var values: Dictionary = {}
var confirmed: bool = false
var saves_dir: String = ""
var seed_value: int = -1
var last_preview: Dictionary = {}
var busy: bool = false
var _hex_regex: RegEx = null


# {
#   責務: [_init: 保存先と既定の欄の値を設定します]
#   処理: [1: 保存先を保持する; 2: 色の欄に既定値を入れる; 3: 形の検査に使う正規表現を作る]
#   引数: [saves_dir_path: キャンペーンの保存先（絶対パス）]
#   戻り値: [void: 状態を作ります（ファイルは作りません）]
# }
func _init(saves_dir_path: String) -> void:
	saves_dir = saves_dir_path
	for field: String in FIELD_ORDER:
		values[field] = ""
	values["primary_color"] = DEFAULT_PRIMARY
	values["secondary_color"] = DEFAULT_SECONDARY
	_hex_regex = RegEx.new()
	_hex_regex.compile(HEX_PATTERN)


# {
#   責務: [set_value: 欄の入力を受け取り、確認の印と直近の確認結果を外します]
#   処理: [1: 未知の欄は無視する; 2: 入力を保存する; 3: 確認の印と直近の確認結果を消す（種は保つ）]
#   引数: [field: 欄の名前（FIELD_ORDER の一つ）; text: 入力文字列（前後の空白は含んだままでよい）]
#   戻り値: [void: 状態を変えます]
#   副作用: [確認の印を偽にします]
# }
func set_value(field: String, text: String) -> void:
	if not FIELD_ORDER.has(field):
		return
	values[field] = text
	confirmed = false
	last_preview = {}


# {
#   責務: [set_seed: 種を指定します（試験や再現のため）]
#   処理: [1: 負の値は無効として無視する; 2: 種を置き、確認の結果を消す]
#   引数: [value: 種（0以上）]
#   戻り値: [void: 状態を変えます]
# }
func set_seed(value: int) -> void:
	if value < 0:
		return
	seed_value = value
	last_preview = {}


# {
#   責務: [request: 入力から作成の入力（CampaignCreateRequest）を作ります。前後の空白は除き、色は #RRGGBB から作ります]
#   処理: [1: 文字列欄の前後の空白を除く; 2: 色の欄を Color にする（形が違う時は黒にし、問題の欄で別に報告する）; 3: 既定の雛形と、決まっている種を入れる（未決定なら今決める）]
#   引数: []
#   戻り値: [CampaignCreateRequest: 作成の入力（検査は problems で行う）]
# }
func request() -> CampaignCreateRequest:
	var result: CampaignCreateRequest = CampaignCreateRequest.new()
	result.manager_name = CampaignCreateRequest.trim(str(values["manager_name"]))
	result.club_name = CampaignCreateRequest.trim(str(values["club_name"]))
	result.club_short_name = CampaignCreateRequest.trim(str(values["club_short_name"]))
	result.home_town = CampaignCreateRequest.trim(str(values["home_town"]))
	result.primary_color = _color_of(str(values["primary_color"]))
	result.secondary_color = _color_of(str(values["secondary_color"]))
	result.campaign_template_id = DEFAULT_TEMPLATE_ID
	if seed_value < 0:
		seed_value = _new_seed()
	result.seed = seed_value
	return result


# {
#   責務: [problems: 入力の問題を欄ごとに日本語で返します（色の形と、作成の入力の検査を合わせます）]
#   処理: [1: 色の欄の形を確かめる; 2: 作成の入力の検査の結果を欄の名前つきで足す]
#   引数: []
#   戻り値: [Array[Dictionary]: 欄（field）・文言（text）の辞書の一覧（問題が無ければ空）]
# }
func problems() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for field: String in COLOR_FIELDS:
		if _hex_regex.search(CampaignCreateRequest.trim(str(values[field]))) == null:
			found.append({"field": field, "text": FIELD_LABELS[field] + ": #RRGGBB の形（例 #1F4E96）で入力してください"})
	for problem: Dictionary in request().validate():
		var field: String = str(problem.get("field", ""))
		var label: String = str(FIELD_LABELS.get(field, field))
		found.append({"field": field, "text": label + ": " + str(problem.get("message", ""))})
	return found


# {
#   責務: [confirm: 入力を検査し、問題が無ければ種を決めて確認の印を付けます]
#   処理: [1: 問題を取り出す; 2: 問題があれば確認の印を外して返す; 3: 無ければ種を決め（決まっていれば保つ）、印を付ける]
#   引数: []
#   戻り値: [Array[Dictionary]: 問題の一覧（空なら確認が通った）]
#   副作用: [確認の印と種を変えます]
# }
func confirm() -> Array[Dictionary]:
	var found: Array[Dictionary] = problems()
	confirmed = found.is_empty()
	if confirmed and seed_value < 0:
		seed_value = _new_seed()
	return found


# {
#   責務: [preview: 確認の種で作る選手の一覧を保存せずに作ります（確認の画面に並べるため）]
#   処理: [1: 入力と種で工場の preview を呼ぶ; 2: 結果を直近の確認結果として保つ]
#   引数: []
#   戻り値: [Dictionary: 工場の preview の結果（ok・players・average・error・problems）]
#   副作用: [保存しません]
# }
func preview() -> Dictionary:
	last_preview = CampaignFactory.new(saves_dir).preview(request())
	return last_preview


# {
#   責務: [reroll: 種を別の値に振り直します（「別の選手で作り直す」。確認の印は保ちます）]
#   処理: [1: 今の種と違う新しい種を決める; 2: 直近の確認結果を消す]
#   引数: []
#   戻り値: [int: 新しい種]
#   副作用: [種を変えます]
# }
func reroll() -> int:
	var next: int = _new_seed()
	if next == seed_value:
		next = (next + 1) % 2147483647
	seed_value = next
	last_preview = {}
	return seed_value


# {
#   責務: [create: 確認済みの入力からキャンペーンを作ります（確認の種をそのまま使い、作成の時に振り直しません）]
#   処理: [1: 確認の印と作成中でないことを確かめる; 2: 作成中の印を付けて工場で作る; 3: 印を外す。成功したら確認の印を外す（失敗なら確認は保ち、やり直せる）]
#   引数: []
#   戻り値: [CampaignCreateResult: 作成の結果（失敗時は理由と問題）]
#   副作用: [成功した時だけ saves_dir の直下に新しいキャンペーンのフォルダを作ります]
# }
func create() -> CampaignCreateResult:
	if busy:
		return CampaignCreateResult.failed(BUSY_REFUSED)
	if not confirmed:
		return CampaignCreateResult.failed(NEED_CONFIRM)
	busy = true
	var result: CampaignCreateResult = CampaignFactory.new(saves_dir).create(request())
	busy = false
	if result.ok:
		confirmed = false
	return result


# {
#   責務: [summary_text: 確認の画面に出す入力の内容を作ります]
#   処理: [1: 欄の順に「名前: 値」を並べる; 2: 色は #RRGGBB のまま出す]
#   引数: []
#   戻り値: [String: 複数行の文字列]
# }
func summary_text() -> String:
	var lines: PackedStringArray = []
	var normalized: CampaignCreateRequest = request()
	lines.append(FIELD_LABELS["manager_name"] + ": " + normalized.manager_name)
	lines.append(FIELD_LABELS["club_name"] + ": " + normalized.club_name)
	lines.append(FIELD_LABELS["club_short_name"] + ": " + normalized.club_short_name)
	lines.append(FIELD_LABELS["home_town"] + ": " + normalized.home_town)
	lines.append(FIELD_LABELS["primary_color"] + ": " + hex_text(normalized.primary_color))
	lines.append(FIELD_LABELS["secondary_color"] + ": " + hex_text(normalized.secondary_color))
	return "\n".join(lines)


# {
#   責務: [hex_text: 色を #RRGGBB の大文字の文字列にします]
#   処理: [1: アルファを除いて16進にする; 2: 大文字にして先頭に#を付ける]
#   引数: [color: 色]
#   戻り値: [String: #RRGGBB]
# }
static func hex_text(color: Color) -> String:
	return "#" + color.to_html(false).to_upper()


# {
#   責務: [_color_of: #RRGGBB の文字列を不透明の色にします（形が違う時は黒）]
#   処理: [1: 形を確かめる; 2: 合えば Color.html で作る（アルファは1）; 3: 違えば黒]
#   引数: [text: 色の文字列]
#   戻り値: [Color: 不透明の色]
# }
func _color_of(text: String) -> Color:
	var trimmed: String = CampaignCreateRequest.trim(text)
	if _hex_regex.search(trimmed) == null:
		return Color(0.0, 0.0, 0.0, 1.0)
	return Color.html(trimmed)


# {
#   責務: [_new_seed: 種を1つ決めます（保存すれば後で同じ結果を再現できます。時刻は使いません）]
#   処理: [1: 乱数を1つ取る; 2: 負にならないように正の整数にする]
#   引数: []
#   戻り値: [int: 種（0以上）]
# }
func _new_seed() -> int:
	return absi(randi())
