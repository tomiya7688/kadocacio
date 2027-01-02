# {
#   責務: [NewCampaignSession: 新規クラブの画面の状態です。入力の受け取り・前後の空白の除去・色の形の検査・確認・作成を、画面に依存せず扱います]
#   フィールド: [values: 欄の名前から入力文字列（前後の空白は除去前）; confirmed: 確認が済んでいるかの印（入力が変わると偽に戻ります）; saves_dir: キャンペーンの保存先; seed_override: 試験用の固定の種（負なら作成の時に1回だけ決めます）]
#   補足: [作成の前には必ず確認を通します。問題の文言は利用者向けの日本語です。行き先（次の画面）は出しません]
# }
class_name NewCampaignSession
extends RefCounted

const FIELD_ORDER: Array[String] = ["manager_name", "club_name", "club_short_name", "home_town", "primary_color", "secondary_color"]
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
const CONFIRM_HINT: String = "内容を確認してから『作成する』を押してください"
const NEED_CONFIRM: String = "作成する前に『確認する』を押してください"
const CREATED: String = "クラブを作成しました"

var values: Dictionary = {}
var confirmed: bool = false
var saves_dir: String = ""
var seed_override: int = -1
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
	values["primary_color"] = "#1F4E96"
	values["secondary_color"] = "#E6E6E6"
	_hex_regex = RegEx.new()
	_hex_regex.compile(HEX_PATTERN)


# {
#   責務: [set_value: 欄の入力を受け取り、確認の印を外します]
#   処理: [1: 未知の欄は無視する; 2: 入力を保存する; 3: 確認の印を偽に戻す]
#   引数: [field: 欄の名前（FIELD_ORDER の一つ）; text: 入力文字列（前後の空白は含んだままでよい）]
#   戻り値: [void: 状態を変えます]
#   副作用: [確認の印を偽にします]
# }
func set_value(field: String, text: String) -> void:
	if not FIELD_ORDER.has(field):
		return
	values[field] = text
	confirmed = false


# {
#   責務: [request: 入力から作成の入力（CampaignCreateRequest）を作ります。前後の空白は除き、色は #RRGGBB から作ります]
#   処理: [1: 文字列欄の前後の空白を除く; 2: 色の欄を Color にする（形が違う時は既定の黒にし、問題の欄で別に報告する）; 3: 既定の雛形と種を入れる]
#   引数: []
#   戻り値: [CampaignCreateRequest: 作成の入力（検査は problems で行う）]
# }
func request() -> CampaignCreateRequest:
	var result: CampaignCreateRequest = CampaignCreateRequest.new()
	result.manager_name = str(values["manager_name"]).strip_edges()
	result.club_name = str(values["club_name"]).strip_edges()
	result.club_short_name = str(values["club_short_name"]).strip_edges()
	result.home_town = str(values["home_town"]).strip_edges()
	result.primary_color = _color_of(str(values["primary_color"]))
	result.secondary_color = _color_of(str(values["secondary_color"]))
	result.campaign_template_id = DEFAULT_TEMPLATE_ID
	result.seed = seed_override if seed_override >= 0 else _new_seed()
	return result


# {
#   責務: [problems: 入力の問題を欄ごとに日本語で返します（色の形と、作成の入力の検査を合わせます）]
#   処理: [1: 色の欄の形を確かめる; 2: 作成の入力の検査の結果を欄の名前つきで足す; 3: 欄の順に並べる]
#   引数: []
#   戻り値: [Array[Dictionary]: 欄（field）・文言（text）の辞書の一覧（問題が無ければ空）]
# }
func problems() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for field: String in ["primary_color", "secondary_color"]:
		if not _hex_regex.search(str(values[field]).strip_edges()):
			found.append({"field": field, "text": FIELD_LABELS[field] + ": #RRGGBB の形（例 #1F4E96）で入力してください"})
	for problem: Dictionary in request().validate():
		var field: String = str(problem.get("field", ""))
		var label: String = str(FIELD_LABELS.get(field, field))
		found.append({"field": field, "text": label + ": " + str(problem.get("message", ""))})
	return found


# {
#   責務: [confirm: 入力を検査し、問題が無ければ確認の印を付けます]
#   処理: [1: 問題を取り出す; 2: 問題があれば確認の印を外して返す; 3: 無ければ印を付ける]
#   引数: []
#   戻り値: [Array[Dictionary]: 問題の一覧（空なら確認が通った）]
#   副作用: [確認の印を変えます]
# }
func confirm() -> Array[Dictionary]:
	var found: Array[Dictionary] = problems()
	confirmed = found.is_empty()
	return found


# {
#   責務: [summary_text: 確認の画面に出す内容（入力した値の一覧）を作ります]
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
	lines.append(FIELD_LABELS["primary_color"] + ": " + _hex_text(normalized.primary_color))
	lines.append(FIELD_LABELS["secondary_color"] + ": " + _hex_text(normalized.secondary_color))
	return "\n".join(lines)


# {
#   責務: [create: 確認済みの入力からキャンペーンを作ります（確認が無ければ作りません）]
#   処理: [1: 確認の印を確かめる; 2: 工場で作る; 3: 成功したら確認の印を外す（二重の作成を防ぐ）]
#   引数: []
#   戻り値: [CampaignCreateResult: 作成の結果（失敗時は理由と問題）]
#   副作用: [成功した時だけ saves_dir の直下に新しいキャンペーンのフォルダを作ります]
# }
func create() -> CampaignCreateResult:
	if not confirmed:
		return CampaignCreateResult.failed(NEED_CONFIRM)
	var result: CampaignCreateResult = CampaignFactory.new(saves_dir).create(request())
	if result.ok:
		confirmed = false
	return result


# {
#   責務: [_color_of: #RRGGBB の文字列を不透明の色にします（形が違う時は黒）]
#   処理: [1: 形を確かめる; 2: 合えば Color.html で作る（アルファは1）; 3: 違えば黒]
#   引数: [text: 色の文字列]
#   戻り値: [Color: 不透明の色]
# }
func _color_of(text: String) -> Color:
	var trimmed: String = text.strip_edges()
	if _hex_regex.search(trimmed) == null:
		return Color(0.0, 0.0, 0.0, 1.0)
	return Color.html(trimmed)


# {
#   責務: [_hex_text: 色を #RRGGBB の大文字の文字列にします]
#   処理: [1: アルファを除いて16進にする; 2: 大文字にして先頭に#を付ける]
#   引数: [color: 色]
#   戻り値: [String: #RRGGBB]
# }
func _hex_text(color: Color) -> String:
	return "#" + color.to_html(false).to_upper()


# {
#   責務: [_new_seed: 作成の時に1回だけ種を決めます（保存すれば後で同じ結果を再現できます）]
#   処理: [1: 乱数を1つ取る; 2: 負にならないように正の整数にする]
#   引数: []
#   戻り値: [int: 種（0以上）]
# }
func _new_seed() -> int:
	return absi(randi())
