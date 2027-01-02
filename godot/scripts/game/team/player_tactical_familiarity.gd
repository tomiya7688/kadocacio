# {
#   責務: [PlayerTacticalFamiliarity: 選手一人の戦術の慣れ（役割・ゾーンごとの値、クラブでの週数、直近の出場からの週数、既存の選手かどうか）を保持し、選手の辞書（player_campaign_states）へ読み書きします]
#   フィールド: [KEY: 選手の辞書の中で慣れを入れる名前; player_id: 選手ID; established: 既存の選手か（新加入はfalse）; weeks_at_club: クラブに居た週数; weeks_since_played: 直近に出場してからの週数; role_values: 役割（FW・MF・DF・GK）から値（保存された役割だけ）; zone_values: ゾーン（zone_near・zone_far）から値（保存されたゾーンだけ）]
#   補足: [記録の無い選手は新加入として扱います（役割・ゾーンの初期値は新加入用）。保存する値は CohesionRules の丸めた値だけです]
# }
class_name PlayerTacticalFamiliarity
extends RefCounted

const KEY: String = "tactical_familiarity"

var player_id: String = ""
var established: bool = false
var weeks_at_club: int = 0
var weeks_since_played: int = 0
var role_values: Dictionary = {}
var zone_values: Dictionary = {}


# {
#   責務: [default_record: 記録の無い選手の初期の慣れを作ります]
#   処理: [1: 選手IDと既存の選手かを入れる; 2: 週の数と値は空のままにする（値は参照時に初期値を使う）]
#   引数: [id: 選手ID; is_established: 既存の選手ならtrue（新加入はfalse）]
#   戻り値: [PlayerTacticalFamiliarity: 初期の慣れ]
# }
static func default_record(id: String, is_established: bool) -> PlayerTacticalFamiliarity:
	var record: PlayerTacticalFamiliarity = PlayerTacticalFamiliarity.new()
	record.player_id = id
	record.established = is_established
	return record


# {
#   責務: [register: 選手の在籍の区分つきで慣れの記録を登録します（開始時点の在籍は既存、開始後に入った選手は新加入）。既に記録がある時は変えません]
#   処理: [1: 記録が既にあれば何もしない; 2: 開始後に入った選手なら新加入、そうでなければ既存として記録を作る]
#   引数: [entry: 選手の辞書（player_campaign_states の一件）; player_id: 選手ID; joined_after_start: 開始後に入った選手か（契約成立の新加入は真）]
#   戻り値: [void: 返り値はありません]
#   副作用: [記録が無い時だけ entry へ記録を一件加えます]
# }
static func register(entry: Dictionary, player_id: String, joined_after_start: bool) -> void:
	if entry.has(KEY):
		return
	default_record(player_id, not joined_after_start).write(entry)


# {
#   責務: [read: 選手の辞書から慣れを読みます（項目が無ければ新加入の初期値）]
#   処理: [1: 辞書でなければ新加入の初期値; 2: KEYの項目が無ければ新加入の初期値; 3: 型と範囲を確かめて作る]
#   引数: [entry: 選手の辞書（無ければnull）; id: 選手ID]
#   戻り値: [Dictionary: ok・record（成功時の慣れ）・error（失敗の理由）]
#   エラー: [KEYの項目が辞書でない・週の数が負・値が範囲外の時は失敗]
# }
static func read(entry: Variant, id: String) -> Dictionary:
	# 記録の無い古い保存の選手は、開始時点から在籍していた既存の選手として読みます（新加入は register で記録されます）。
	if not entry is Dictionary or not (entry as Dictionary).has(KEY):
		return {"ok": true, "record": default_record(id, true), "error": ""}
	var data: Variant = (entry as Dictionary)[KEY]
	if not data is Dictionary:
		return {"ok": false, "record": null, "error": "tactical_familiarityが辞書ではありません: " + id}
	var source: Dictionary = data as Dictionary
	# 既存かの印は真偽値だけを受け付け、それ以外は新加入として読みます。
	var flag: Variant = source.get("established", true)
	var record: PlayerTacticalFamiliarity = default_record(id, not (flag is bool) or (flag as bool))
	var weeks_club: Variant = _whole_or_null(source.get("weeks_at_club", 0))
	var weeks_played: Variant = _whole_or_null(source.get("weeks_since_played", 0))
	if weeks_club == null or weeks_played == null or (weeks_club as int) < 0 or (weeks_played as int) < 0:
		return {"ok": false, "record": null, "error": "週の数が不正です: " + id}
	record.weeks_at_club = weeks_club as int
	record.weeks_since_played = weeks_played as int
	var roles: Variant = _value_map(source.get("role_values", {}))
	var zones: Variant = _value_map(source.get("zone_values", {}))
	if roles == null or zones == null:
		return {"ok": false, "record": null, "error": "役割・ゾーンの値が不正です: " + id}
	record.role_values = roles as Dictionary
	record.zone_values = zones as Dictionary
	return {"ok": true, "record": record, "error": ""}


# {
#   責務: [write: 選手の辞書へ慣れの項目を書き込みます]
#   処理: [1: to_dictionary の値を KEY の項目へ入れる]
#   引数: [entry: 書き込む選手の辞書（作業用の複製を渡すこと）]
#   戻り値: [void: 選手の辞書を書き換えます]
#   副作用: [entry の KEY の項目を置き換えます]
# }
func write(entry: Dictionary) -> void:
	entry[KEY] = to_dictionary()


# {
#   責務: [to_dictionary: 慣れを保存用の辞書にします]
#   処理: [1: 既存かと週の数を写す; 2: 役割とゾーンの値を丸めて写す]
#   引数: []
#   戻り値: [Dictionary: 保存用の辞書]
# }
func to_dictionary() -> Dictionary:
	var roles: Dictionary = {}
	for key: String in role_values.keys():
		roles[key] = TeamCohesionState.quantize(role_values[key] as float)
	var zones: Dictionary = {}
	for key: String in zone_values.keys():
		zones[key] = TeamCohesionState.quantize(zone_values[key] as float)
	return {
		"established": established,
		"weeks_at_club": float(weeks_at_club),
		"weeks_since_played": float(weeks_since_played),
		"role_values": roles,
		"zone_values": zones,
	}


# {
#   責務: [copy: 独立した複製を作ります]
#   処理: [1: 値を写し、値の辞書を複製する]
#   引数: []
#   戻り値: [PlayerTacticalFamiliarity: 元と共有しない慣れ]
# }
func copy() -> PlayerTacticalFamiliarity:
	var result: PlayerTacticalFamiliarity = default_record(player_id, established)
	result.weeks_at_club = weeks_at_club
	result.weeks_since_played = weeks_since_played
	result.role_values = role_values.duplicate(true)
	result.zone_values = zone_values.duplicate(true)
	return result


# {
#   責務: [role_value: 役割の慣れを返します（記録が無い役割は新加入か既存かの初期値）]
#   処理: [1: 保存されていればその値; 2: 既存の選手は役割の初期値（20）、新加入は新加入の初期値（10）]
#   引数: [role: 役割（FW・MF・DF・GK）; rules: 初期値を持つ係数]
#   戻り値: [float: 役割の慣れ（0〜100）]
# }
func role_value(role: String, rules: CohesionRules) -> float:
	if role_values.has(role):
		return role_values[role] as float
	return rules.number("role_value") if established else rules.number("new_member_role_value")


# {
#   責務: [zone_value: ゾーンの慣れを返します（記録が無いゾーンは既存か新加入かの初期値）]
#   処理: [1: 保存されていればその値; 2: 既存の選手はゾーンの初期値、新加入は新加入の初期値]
#   引数: [zone: ゾーン（zone_near・zone_far）; rules: 初期値を持つ係数]
#   戻り値: [float: ゾーンの慣れ（0〜100）]
# }
func zone_value(zone: String, rules: CohesionRules) -> float:
	if zone_values.has(zone):
		return zone_values[zone] as float
	return rules.number("zone_value") if established else rules.number("new_member_zone_value")


# {
#   責務: [_value_map: 役割・ゾーンの値の辞書を読みます]
#   処理: [1: 辞書かを確かめる; 2: 各値を0〜100の実数として読み、丸めて入れる]
#   引数: [value: 読む値]
#   戻り値: [Variant: 読めた辞書（不正ならnull）]
# }
static func _value_map(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	var result: Dictionary = {}
	for key: Variant in (value as Dictionary).keys():
		var number: Variant = (value as Dictionary)[key]
		if not key is String or not (number is int or number is float) or not is_finite(number as float):
			return null
		if (number as float) < 0.0 or (number as float) > 100.0:
			return null
		result[key as String] = TeamCohesionState.quantize(number as float)
	return result


# {
#   責務: [_whole_or_null: 整数として読めれば整数を返します]
#   処理: [1: 整数か、小数表記の整数なら整数にする; 2: それ以外はnull]
#   引数: [value: 読む値]
#   戻り値: [Variant: 整数（不正ならnull）]
# }
static func _whole_or_null(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and is_finite(value as float) and (value as float) == floorf(value as float):
		return int(value as float)
	return null
