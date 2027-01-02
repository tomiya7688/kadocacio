# {
#   責務: [CampaignCreateRequest: 新規クラブの作成の入力（監督名・クラブ名・略称・ホームタウン・色・テンプレート・種）を保持し、入力の検査を行います]
#   フィールド: [manager_name: 監督名; club_name: クラブ名; club_short_name: 略称; home_town: ホームタウン; primary_color: 主の色（不透明度は1）; secondary_color: 副の色（不透明度は1）; campaign_template_id: 開始の雛形のID; seed: 乱数の基になる整数]
#   補足: [検査は前後の空白を除いてから行います。画面の文言は validate の理由を使います。乱数は種だけから作ります]
# }
class_name CampaignCreateRequest
extends RefCounted

const IDEOGRAPHIC_SPACE: String = "\u3000"

const NAME_MAX_LENGTH: int = 40
const SHORT_NAME_MAX_LENGTH: int = 8

var manager_name: String = ""
var club_name: String = ""
var club_short_name: String = ""
var home_town: String = ""
var primary_color: Color = Color(0.26, 0.52, 0.84, 1.0)
var secondary_color: Color = Color(1.0, 1.0, 1.0, 1.0)
var campaign_template_id: StringName = &"local_start"
var seed: int = 0


# {
#   責務: [trim: 前後の空白（半角・改行・タブと全角の空白）を除きます]
#   処理: [1: 通常の前後の空白を除く; 2: 全角の空白が前後に残らなくなるまで除く]
#   引数: [text: 入力文字列]
#   戻り値: [String: 前後の空白を除いた文字列]
# }
static func trim(text: String) -> String:
	var result: String = text.strip_edges()
	while result.begins_with(IDEOGRAPHIC_SPACE) or result.ends_with(IDEOGRAPHIC_SPACE):
		result = result.trim_prefix(IDEOGRAPHIC_SPACE).trim_suffix(IDEOGRAPHIC_SPACE).strip_edges()
	return result


# {
#   責務: [copy_normalized: 前後の空白を除いた独立した入力の複製を作ります]
#   処理: [1: 文字列の項目の前後の空白を除く; 2: 色・テンプレート・種を写す]
#   引数: []
#   戻り値: [CampaignCreateRequest: 正規化した新しい入力（元は変えません）]
# }
func copy_normalized() -> CampaignCreateRequest:
	var result: CampaignCreateRequest = CampaignCreateRequest.new()
	result.manager_name = trim(manager_name)
	result.club_name = trim(club_name)
	result.club_short_name = trim(club_short_name)
	result.home_town = trim(home_town)
	result.primary_color = primary_color
	result.secondary_color = secondary_color
	result.campaign_template_id = campaign_template_id
	result.seed = seed
	return result


# {
#   責務: [validate: 入力の全項目を検査し、問題の一覧を返します（問題が無ければ空）]
#   処理: [1: 監督名・クラブ名・ホームタウンを1〜40文字で検査する; 2: 略称を1〜8文字で検査する; 3: 各文字列の制御文字を検査する; 4: 色の不透明度が1か検査する; 5: テンプレートIDが空でないか検査する]
#   引数: []
#   戻り値: [Array[Dictionary]: 問題の一覧。各要素は field（項目名）と message（利用者向けの日本語）]
#   補足: [テンプレートIDの存在は雛形の読込で検査します（この関数は形だけを検査します）]
# }
func validate() -> Array[Dictionary]:
	var normalized: CampaignCreateRequest = copy_normalized()
	var problems: Array[Dictionary] = []
	_check_text(problems, "manager_name", "監督名", normalized.manager_name, NAME_MAX_LENGTH)
	_check_text(problems, "club_name", "クラブ名", normalized.club_name, NAME_MAX_LENGTH)
	_check_text(problems, "club_short_name", "略称", normalized.club_short_name, SHORT_NAME_MAX_LENGTH)
	_check_text(problems, "home_town", "ホームタウン", normalized.home_town, NAME_MAX_LENGTH)
	_check_alpha(problems, "primary_color", "主の色", primary_color)
	_check_alpha(problems, "secondary_color", "副の色", secondary_color)
	if String(campaign_template_id).strip_edges().is_empty():
		problems.append(_problem("campaign_template_id", "開始の雛形を選んでください"))
	return problems


# {
#   責務: [_check_text: 一つの文字列の空・長さ・制御文字を検査し、問題を追加します]
#   処理: [1: 空なら「入力してください」を追加する; 2: 上限を超えたら文字数を示して追加する; 3: 制御文字が一つでもあれば追加する]
#   引数: [problems: 問題の一覧（追加先）; field: 項目名; label: 画面に出す項目の名前; text: 検査する文字列（前後の空白は除いてある）; max_length: 最大の文字数]
#   戻り値: [void: 問題の一覧へ追加します]
#   副作用: [problems を書き換えます]
# }
static func _check_text(problems: Array[Dictionary], field: String, label: String, text: String, max_length: int) -> void:
	var trimmed: String = trim(text)
	if trimmed.is_empty():
		problems.append(_problem(field, label + "を入力してください"))
		return
	if trimmed.length() > max_length:
		problems.append(_problem(field, "%sは%d文字以内で入力してください（現在%d文字）" % [label, max_length, trimmed.length()]))
	if has_control_character(trimmed):
		problems.append(_problem(field, label + "に改行や制御文字は使えません"))


# {
#   責務: [_check_alpha: 色の不透明度が1（100%）か検査します]
#   処理: [1: アルファが1と一致するか見る; 2: 一致しなければ問題を追加する]
#   引数: [problems: 問題の一覧（追加先）; field: 項目名; label: 画面に出す色の名前; color: 検査する色]
#   戻り値: [void: 問題の一覧へ追加します]
#   副作用: [problems を書き換えます]
# }
static func _check_alpha(problems: Array[Dictionary], field: String, label: String, color: Color) -> void:
	if not is_equal_approx(color.a, 1.0):
		problems.append(_problem(field, label + "は不透明（100%）で指定してください"))


# {
#   責務: [has_control_character: 文字列に制御文字（C0・DEL・C1・書式の見えない文字）が含まれるかを返します]
#   処理: [1: 各文字のコードポイントを見る; 2: 制御と見えない書式の範囲に入るものがあれば真を返す]
#   引数: [text: 調べる文字列]
#   戻り値: [bool: 一つでもあれば真]
# }
static func has_control_character(text: String) -> bool:
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		if code < 0x20 or (code >= 0x7F and code <= 0x9F):
			return true
		if code == 0x200B or (code >= 0x200E and code <= 0x200F) or (code >= 0x202A and code <= 0x202E) or (code >= 0x2060 and code <= 0x2064) or code == 0xFEFF:
			return true
	return false


# {
#   責務: [_problem: 項目名と説明の組の辞書を作ります]
#   処理: [1: field と message を入れた辞書を返す]
#   引数: [field: 項目名; message: 利用者向けの説明]
#   戻り値: [Dictionary: field と message]
# }
static func _problem(field: String, message: String) -> Dictionary:
	return {"field": field, "message": message}
