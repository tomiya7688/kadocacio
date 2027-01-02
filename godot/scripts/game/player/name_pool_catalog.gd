# {
#   責務: [NamePoolCatalog: 架空の名前の候補（姓・名・クラブ名・ホームタウン・監督名）を data/game/name_pools_ja.json から読み、読込時に検証して保持します]
#   フィールド: [FORMAT_VERSION: 候補の版; DEFAULT_PATH: 配布版の候補の場所; family_names: 姓の候補; given_names: 名の候補; club_name_candidates: クラブ名の候補; town_candidates: ホームタウンの候補; manager_name_candidates: 監督名の候補]
#   補足: [候補は架空のものだけを入れます。実在の選手・クラブ・地名は使いません]
# }
class_name NamePoolCatalog
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/name_pools_ja.json"
const MAX_LENGTH: int = 40

var family_names: Array[String] = []
var given_names: Array[String] = []
var club_name_candidates: Array[String] = []
var town_candidates: Array[String] = []
var manager_name_candidates: Array[String] = []


# {
#   責務: [load_from_path: 候補のファイルを読み、検証して NamePoolCatalog を作ります]
#   処理: [1: ファイルの存在を確かめる; 2: JSONとして読む; 3: from_payload で検証する]
#   引数: [path: 候補のファイルのパス]
#   戻り値: [Dictionary: ok・catalog（成功時の候補）・error（失敗の理由）]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("名前の候補のファイルが見つかりません: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return _failure("名前の候補のJSONが解析できません: " + path)
	return from_payload(parsed as Dictionary)


# {
#   責務: [from_payload: 読み込んだ辞書の候補を検証し、カタログを作ります]
#   処理: [1: 版を確かめる; 2: 各候補の配列が空でなく、重複が無く、長さと制御文字の条件を満たすか検査する; 3: 検査済みの候補を保持する]
#   引数: [payload: JSONを読んだ辞書]
#   戻り値: [Dictionary: ok・catalog・error]
# }
static func from_payload(payload: Dictionary) -> Dictionary:
	if _version(payload.get("format_version", -1)) != FORMAT_VERSION:
		return _failure("名前の候補の版が未対応です")
	var catalog: NamePoolCatalog = NamePoolCatalog.new()
	var errors: Array[String] = [
		_fill(catalog.family_names, payload.get("family_names", null), "family_names"),
		_fill(catalog.given_names, payload.get("given_names", null), "given_names"),
		_fill(catalog.club_name_candidates, payload.get("club_name_candidates", null), "club_name_candidates"),
		_fill(catalog.town_candidates, payload.get("town_candidates", null), "town_candidates"),
		_fill(catalog.manager_name_candidates, payload.get("manager_name_candidates", null), "manager_name_candidates"),
	]
	for error: String in errors:
		if not error.is_empty():
			return _failure(error)
	return {"ok": true, "catalog": catalog, "error": ""}


# {
#   責務: [_fill: 一つの候補の配列を検査して、対象の配列へ写します]
#   処理: [1: 配列で1件以上あるか見る; 2: 各文字列の空・長さ・制御文字・重複を確かめる; 3: 対象へ追加する]
#   引数: [target: 写し先の配列; value: 読み込んだ値; key: 項目名（説明用）]
#   戻り値: [String: 問題の説明（問題が無ければ空）]
#   副作用: [target を書き換えます（問題があれば途中まで書かれるため、呼び出し側は失敗なら捨てます）]
# }
static func _fill(target: Array[String], value: Variant, key: String) -> String:
	if not value is Array or (value as Array).is_empty():
		return key + "は1件以上の配列で指定します"
	var seen: Dictionary = {}
	for raw: Variant in value as Array:
		if not raw is String:
			return key + "の項目は文字列で指定します"
		var text: String = (raw as String).strip_edges()
		if text.is_empty() or text.length() > MAX_LENGTH:
			return "%sの項目は1〜%d文字で指定します: %s" % [key, MAX_LENGTH, raw]
		if text != (raw as String):
			return key + "の項目の前後に空白は使えません: " + (raw as String)
		if seen.has(text):
			return key + "の項目が重複しています: " + text
		if CampaignCreateRequest.has_control_character(text):
			return key + "の項目に制御文字は使えません"
		seen[text] = true
		target.append(text)
	return ""


# {
#   責務: [_version: 版の数値を整数として読みます（整数値の実数も認めます）]
#   処理: [1: int ならそのまま返す; 2: 整数値の float なら int にする; 3: それ以外は -1]
#   引数: [value: 読み込んだ値]
#   戻り値: [int: 版の整数（不正なら -1）]
# }
static func _version(value: Variant) -> int:
	if value is int:
		return value as int
	if value is float and is_equal_approx(value as float, roundf(value as float)):
		return int(roundf(value as float))
	return -1


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽にし、理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok・catalog（null）・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "catalog": null, "error": message}
