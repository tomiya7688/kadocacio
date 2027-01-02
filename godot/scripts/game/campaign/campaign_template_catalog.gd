# {
#   責務: [CampaignTemplateCatalog: 新規クラブの開始の雛形（人数・先発の配置・年齢・能力の範囲・潜在能力・規模・支持率・年俸の倍率）を data/game/campaign_templates.json から読み、読込時に検証して保持します]
#   フィールド: [FORMAT_VERSION: 雛形の版; DEFAULT_PATH: 配布版の雛形の場所; templates: 雛形のIDから検証済みの雛形の辞書; team_defaults: チームデータの既定の値（チーム情報の定数・チューナー・能力値スケール）]
#   補足: [雛形の数値は全てデータから読みます。先発の配置（slots）は、先発11人とGK・控えの人数が雛形の人数と一致することを読込時に確かめます]
# }
class_name CampaignTemplateCatalog
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/campaign_templates.json"
const POSITIONS: Array[String] = ["GK", "DF", "MF", "FW"]
const STARTER_COUNT: int = 11

var templates: Dictionary = {}
var team_defaults: Dictionary = {}


# {
#   責務: [load_from_path: 雛形のファイルを読み、検証して CampaignTemplateCatalog を作ります]
#   処理: [1: ファイルの存在を確かめる; 2: JSONとして読む; 3: from_payload で検証する]
#   引数: [path: 雛形のファイルのパス（res:// か絶対パス）]
#   戻り値: [Dictionary: ok（成功の真偽）・catalog（成功時の雛形の一覧）・error（失敗の理由。成功時は空）]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("雛形のファイルが見つかりません: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return _failure("雛形のJSONが解析できません: " + path)
	return from_payload(parsed as Dictionary)


# {
#   責務: [from_payload: 読み込んだ辞書を検証し、雛形の一覧を作ります]
#   処理: [1: 版と雛形の配列を確かめる; 2: 各雛形の項目と先発の配置を検査する; 3: 検査済みの雛形とチームの既定値を保持する]
#   引数: [payload: JSONを読んだ辞書]
#   戻り値: [Dictionary: ok・catalog・error]
# }
static func from_payload(payload: Dictionary) -> Dictionary:
	if _whole(payload.get("format_version", -1)) != FORMAT_VERSION:
		return _failure("雛形の版が未対応です")
	var items: Variant = payload.get("templates", null)
	if not items is Array or (items as Array).is_empty():
		return _failure("templatesは1件以上の配列で指定します")
	var catalog: CampaignTemplateCatalog = CampaignTemplateCatalog.new()
	for raw: Variant in items as Array:
		if not raw is Dictionary:
			return _failure("雛形が辞書ではありません")
		var checked: Dictionary = _check_template(raw as Dictionary)
		if not (checked["ok"] as bool):
			return checked
		var template: Dictionary = checked["template"] as Dictionary
		var template_id: String = str(template["id"])
		if catalog.templates.has(template_id):
			return _failure("雛形のIDが重複しています: " + template_id)
		catalog.templates[template_id] = template
	var team: Variant = payload.get("team", null)
	if not team is Dictionary:
		return _failure("teamの既定値が辞書ではありません")
	catalog.team_defaults = (team as Dictionary).duplicate(true)
	return {"ok": true, "catalog": catalog, "error": ""}


# {
#   責務: [template: IDの雛形を複製して返します（無い時は空の辞書）]
#   処理: [1: IDで辞書を引く; 2: 複製を返す]
#   引数: [template_id: 雛形のID]
#   戻り値: [Dictionary: 雛形の複製。無い時は空]
# }
func template(template_id: String) -> Dictionary:
	if not templates.has(template_id):
		return {}
	return (templates[template_id] as Dictionary).duplicate(true)


# {
#   責務: [ids: 雛形のIDを昇順で返します（画面の並びを安定させるため）]
#   処理: [1: キーを集める; 2: 昇順に並べる]
#   引数: []
#   戻り値: [Array[String]: 雛形のID]
# }
func ids() -> Array[String]:
	var result: Array[String] = []
	for key: Variant in templates.keys():
		result.append(str(key))
	result.sort()
	return result


# {
#   責務: [_check_template: 一つの雛形の項目・人数・先発の配置・能力の範囲を検査します]
#   処理: [1: IDと開始の階層と規模と支持率を確かめる; 2: 人数の内訳と先発の配置（11人・GKの人数・位置の範囲・背番号の重複）を確かめる; 3: 年齢・能力・潜在能力・年俸の倍率・能力の偏りを確かめる]
#   引数: [raw: 雛形の辞書]
#   戻り値: [Dictionary: ok・template（検査済みの複製）・error]
# }
static func _check_template(raw: Dictionary) -> Dictionary:
	var template_id: String = str(raw.get("id", ""))
	if template_id.is_empty() or not _valid_id(template_id):
		return _failure("雛形のIDが不正です: " + template_id)
	var start_tier: Variant = _whole(raw.get("start_tier", -1))
	if start_tier == null or (start_tier as int) < 1:
		return _failure("start_tierは1以上の整数で指定します: " + template_id)
	var scale: Variant = _whole(raw.get("club_scale", -1))
	if scale == null or (scale as int) < 1 or (scale as int) > 5:
		return _failure("club_scaleは1〜5の整数で指定します: " + template_id)
	var rating: Variant = _number(raw.get("supporter_rating", -1.0))
	if rating == null or (rating as float) < 0.0 or (rating as float) > 100.0:
		return _failure("supporter_ratingは0〜100で指定します: " + template_id)
	var ratio: Variant = _number(raw.get("starting_salary_ratio", -1.0))
	if ratio == null or (ratio as float) <= 0.0 or (ratio as float) > 1.0:
		return _failure("starting_salary_ratioは0より大きく1以下で指定します: " + template_id)
	var count: Variant = _whole(raw.get("roster_count", -1))
	if count == null:
		return _failure("roster_countは整数で指定します: " + template_id)
	var lineup: Dictionary = _check_slots(raw.get("slots", null), count as int, template_id)
	if not (lineup["ok"] as bool):
		return lineup
	var age_check: Dictionary = _check_ages(raw.get("age", null), template_id)
	if not (age_check["ok"] as bool):
		return age_check
	var overall_check: String = _check_ranges(raw, template_id)
	if not overall_check.is_empty():
		return _failure(overall_check)
	var profile_check: Dictionary = _check_profiles(raw.get("position_profiles", null), template_id)
	if not (profile_check["ok"] as bool):
		return profile_check
	var template: Dictionary = raw.duplicate(true)
	template["id"] = template_id
	template["start_tier"] = start_tier
	template["club_scale"] = scale
	template["supporter_rating"] = rating
	template["starting_salary_ratio"] = ratio
	template["roster_count"] = count
	template["slots"] = (lineup["slots"] as Array).duplicate(true)
	template["age"] = (age_check["bands"] as Array).duplicate(true)
	return {"ok": true, "template": template, "error": ""}


# {
#   責務: [_check_slots: 先発と控えの配置を検査し、人数の内訳を確かめます]
#   処理: [1: 配列と人数（roster_count）が一致するか見る; 2: 先発が11人か、GKが先発に一人、控えのGKが一人以上あるか見る; 3: 位置・背番号の重複・座標の範囲（先発のGKはY=11、控えはY=0、その他はX=1〜15・Y=1〜10）を見る; 4: 能力と戦術の型の文字列を確かめる]
#   引数: [slots: 配置の配列; roster_count: 雛形の人数; template_id: 雛形のID（説明用）]
#   戻り値: [Dictionary: ok・slots（検査済みの複製）・error]
# }
static func _check_slots(slots: Variant, roster_count: int, template_id: String) -> Dictionary:
	if not slots is Array or (slots as Array).size() != roster_count:
		return _failure("slotsは roster_count と同じ件数の配列で指定します: " + template_id)
	var starters: int = 0
	var keepers: int = 0
	var numbers: Dictionary = {}
	var checked: Array = []
	for raw: Variant in slots as Array:
		if not raw is Dictionary:
			return _failure("slotが辞書ではありません: " + template_id)
		var slot: Dictionary = raw as Dictionary
		var position: String = str(slot.get("position", ""))
		if not POSITIONS.has(position):
			return _failure("slotのpositionはGK/DF/MF/FWのいずれかです: " + template_id)
		var starter: Variant = slot.get("starter", null)
		if not starter is bool:
			return _failure("slotのstarterは真偽値で指定します: " + template_id)
		var number: Variant = _whole(slot.get("number", -1))
		if number == null or (number as int) < 1 or (number as int) > 99 or numbers.has(number):
			return _failure("slotの背番号は1〜99の重複しない整数で指定します: " + template_id)
		numbers[number] = true
		var x: Variant = _whole(slot.get("x", -1))
		var y: Variant = _whole(slot.get("y", -1))
		if x == null or y == null:
			return _failure("slotの座標は整数で指定します: " + template_id)
		if starter as bool:
			starters += 1
			if position == "GK":
				keepers += 1
				if (y as int) != 11:
					return _failure("先発のGKはY=11で指定します: " + template_id)
			elif (y as int) < 1 or (y as int) > 10 or (x as int) < 1 or (x as int) > 15:
				return _failure("先発の座標の範囲が不正です: " + template_id)
		else:
			if position == "GK":
				keepers += 1
			if (y as int) != 0:
				return _failure("控えのY座標は0で指定します: " + template_id)
		if str(slot.get("type", "")).strip_edges().is_empty():
			return _failure("slotのtypeが空です: " + template_id)
		checked.append({"position": position, "starter": starter, "number": number, "x": x, "y": y, "type": str(slot["type"])})
	if starters != STARTER_COUNT:
		return _failure("先発は%d人で指定します: %s" % [STARTER_COUNT, template_id])
	if keepers < 2:
		return _failure("GKは2人以上で指定します: " + template_id)
	return {"ok": true, "slots": checked, "error": ""}


# {
#   責務: [_check_ages: 年齢の分布（範囲と重み）を検査します]
#   処理: [1: 配列が空でないか見る; 2: 各区分の最小・最大（16〜45の範囲で最小以下でない）と重み（1以上）を確かめる]
#   引数: [bands: 年齢の区分の配列; template_id: 雛形のID]
#   戻り値: [Dictionary: ok・bands（検査済みの複製）・error]
# }
static func _check_ages(bands: Variant, template_id: String) -> Dictionary:
	if not bands is Array or (bands as Array).is_empty():
		return _failure("ageは1件以上の配列で指定します: " + template_id)
	var checked: Array = []
	for raw: Variant in bands as Array:
		if not raw is Dictionary:
			return _failure("age区分が辞書ではありません: " + template_id)
		var low: Variant = _whole((raw as Dictionary).get("min", -1))
		var high: Variant = _whole((raw as Dictionary).get("max", -1))
		var weight: Variant = _whole((raw as Dictionary).get("weight", 0))
		if low == null or high == null or weight == null:
			return _failure("age区分の値は整数で指定します: " + template_id)
		if (low as int) < 16 or (high as int) > 45 or (low as int) > (high as int) or (weight as int) < 1:
			return _failure("age区分の範囲（16〜45・最小以下でない・重み1以上）が不正です: " + template_id)
		checked.append({"min": low, "max": high, "weight": weight})
	return {"ok": true, "bands": checked, "error": ""}


# {
#   責務: [_check_ranges: 能力の割合・潜在能力・能力の散らばりの範囲を検査します]
#   処理: [1: 能力の割合の最小と最大が0より大きく最小以下か見る; 2: 潜在能力が0〜1で最小以下か見る; 3: 散らばりが0以上か見る]
#   引数: [raw: 雛形の辞書; template_id: 雛形のID]
#   戻り値: [String: 問題の説明（問題が無ければ空）]
# }
static func _check_ranges(raw: Dictionary, template_id: String) -> String:
	var overall: Variant = raw.get("overall", null)
	if not overall is Dictionary:
		return "overallは辞書で指定します: " + template_id
	var low: Variant = _number((overall as Dictionary).get("min_ratio", -1.0))
	var high: Variant = _number((overall as Dictionary).get("max_ratio", -1.0))
	if low == null or high == null or (low as float) <= 0.0 or (low as float) > (high as float):
		return "overallの割合（0より大きく、最小以下の最大）が不正です: " + template_id
	var potential: Variant = raw.get("potential", null)
	if not potential is Dictionary:
		return "potentialは辞書で指定します: " + template_id
	var pmin: Variant = _number((potential as Dictionary).get("min", -1.0))
	var pmax: Variant = _number((potential as Dictionary).get("max", -1.0))
	if pmin == null or pmax == null or (pmin as float) < 0.0 or (pmax as float) > 1.0 or (pmin as float) > (pmax as float):
		return "potentialの範囲（0〜1で最小以下の最大）が不正です: " + template_id
	var spread: Variant = _number(raw.get("spread", -1.0))
	if spread == null or (spread as float) < 0.0:
		return "spreadは0以上の数で指定します: " + template_id
	return ""


# {
#   責務: [_check_profiles: 位置ごとの能力の偏り（強調する能力の名前と強さ）を検査します]
#   処理: [1: 四つの位置が揃っているか見る; 2: 強さが0以上か見る; 3: 能力の名前が契約の能力の一覧に含まれるか見る]
#   引数: [profiles: 位置から偏りの辞書; template_id: 雛形のID]
#   戻り値: [Dictionary: ok・error]
# }
static func _check_profiles(profiles: Variant, template_id: String) -> Dictionary:
	if not profiles is Dictionary:
		return _failure("position_profilesは辞書で指定します: " + template_id)
	var known: Array = TeamContract.values().get("stat_keys", []) as Array
	for position: String in POSITIONS:
		if not (profiles as Dictionary).has(position):
			return _failure("position_profilesに%sがありません: %s" % [position, template_id])
		var profile: Variant = (profiles as Dictionary)[position]
		if not profile is Dictionary:
			return _failure("position_profilesの%sが辞書ではありません: %s" % [position, template_id])
		var bonus: Variant = _number((profile as Dictionary).get("bonus", -1.0))
		if bonus == null or (bonus as float) < 0.0:
			return _failure("偏りの強さは0以上の数で指定します: %s %s" % [position, template_id])
		var stats: Variant = (profile as Dictionary).get("stats", null)
		if not stats is Array or (stats as Array).is_empty():
			return _failure("偏りの能力は1件以上の配列で指定します: %s %s" % [position, template_id])
		for name: Variant in stats as Array:
			if not known.has(str(name)):
				return _failure("偏りの能力名が契約にありません: %s %s" % [str(name), template_id])
	return {"ok": true, "error": ""}


# {
#   責務: [_valid_id: 雛形のIDの書式（英小文字・数字・_・-、1〜48文字）を確かめます]
#   処理: [1: 長さを確かめる; 2: 一文字ずつ許される文字か見る]
#   引数: [text: 検査する文字列]
#   戻り値: [bool: 正しければ真]
# }
static func _valid_id(text: String) -> bool:
	if text.length() < 1 or text.length() > 48:
		return false
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		var ok: bool = (code >= 0x61 and code <= 0x7A) or (code >= 0x30 and code <= 0x39) or code == 0x5F or code == 0x2D
		if not ok:
			return false
	return true


# {
#   責務: [_whole: 整数（小数表記でも整数値のもの）を整数へ戻します。整数でなければ null]
#   処理: [1: int ならそのまま返す; 2: 実数で整数値なら int にする; 3: それ以外は null]
#   引数: [value: 読み込んだ値]
#   戻り値: [Variant: int または null]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and is_equal_approx(value as float, roundf(value as float)):
		return int(roundf(value as float))
	return null


# {
#   責務: [_number: 実数の値を float にします。数でなければ null]
#   処理: [1: int か float なら float にする; 2: それ以外は null]
#   引数: [value: 読み込んだ値]
#   戻り値: [Variant: float または null]
# }
static func _number(value: Variant) -> Variant:
	if value is int or value is float:
		var number: float = value
		return number
	return null


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽にし、理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok・catalog（null）・template（null）・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "catalog": null, "template": null, "error": message}
