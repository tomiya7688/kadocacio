# {
#   責務: [PlayerContract: 選手とクラブの契約（年俸・開始の季・終了の季・状態）を保持し、市場の保存の形へ変換します]
#   フィールド: [player_id: 選手ID（安定したID）; club_id: 所属クラブのID（自由契約は空）; salary: 年俸（整数。自由契約は0）; start_season: 契約の開始の季; end_season: 契約の最後の季; status: active（契約中）・expiring（今季末で切れる）・free_agent（自由契約）のいずれか]
#   補足: [1年契約は start_season と end_season が同じ季です。保存は to_section と from_section で行い、読込時に検証します]
# }
class_name PlayerContract
extends RefCounted

const STATUS_ACTIVE: StringName = &"active"
const STATUS_EXPIRING: StringName = &"expiring"
const STATUS_FREE_AGENT: StringName = &"free_agent"
const STATUSES: Array[StringName] = [&"active", &"expiring", &"free_agent"]

var player_id: String = ""
var club_id: String = ""
var salary: int = 0
var start_season: int = 1
var end_season: int = 1
var status: StringName = STATUS_ACTIVE


# {
#   責務: [copy: 契約の複製を作ります]
#   処理: [1: 新しい契約へ全ての項目を写す]
#   引数: []
#   戻り値: [PlayerContract: 項目が同じ別の契約]
# }
func copy() -> PlayerContract:
	var result: PlayerContract = PlayerContract.new()
	result.player_id = player_id
	result.club_id = club_id
	result.salary = salary
	result.start_season = start_season
	result.end_season = end_season
	result.status = status
	return result


# {
#   責務: [to_section: 契約を保存用の辞書へ変換します]
#   処理: [1: 項目を決まったキーで並べた辞書を作る; 2: 状態は文字列にする]
#   引数: []
#   戻り値: [Dictionary: 保存用の辞書（JSONへ変換できる値だけ）]
# }
func to_section() -> Dictionary:
	return {
		"player_id": player_id,
		"club_id": club_id,
		"salary": salary,
		"start_season": start_season,
		"end_season": end_season,
		"status": String(status),
	}


# {
#   責務: [from_section: 保存用の辞書から契約を作り、値を検証します]
#   処理: [1: 辞書であることと各項目の型を確かめる; 2: 状態が既知か、年俸と季の範囲が正しいかを確かめる; 3: 自由契約は所属が空、それ以外は所属があることを確かめる]
#   引数: [value: 保存用の値]
#   戻り値: [Dictionary: {ok: bool, contract: PlayerContract（失敗時は null）, error: String}]
# }
static func from_section(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("契約がオブジェクトではありません")
	var data: Dictionary = value as Dictionary
	for key: String in ["player_id", "club_id", "status"]:
		if not data.get(key) is String:
			return _failure("契約の文字列が不正です: " + key)
	var salary_value: Variant = _whole(data.get("salary"))
	var start_value: Variant = _whole(data.get("start_season"))
	var end_value: Variant = _whole(data.get("end_season"))
	if salary_value == null or start_value == null or end_value == null:
		return _failure("契約の整数が不正です")
	var contract: PlayerContract = PlayerContract.new()
	contract.player_id = data["player_id"] as String
	contract.club_id = data["club_id"] as String
	contract.salary = salary_value as int
	contract.start_season = start_value as int
	contract.end_season = end_value as int
	contract.status = StringName(data["status"] as String)
	if contract.player_id.is_empty() or not STATUSES.has(contract.status):
		return _failure("契約の選手IDか状態が不正です: " + contract.player_id)
	if contract.start_season < 1 or contract.end_season < contract.start_season:
		return _failure("契約の季の範囲が不正です: " + contract.player_id)
	if contract.status == STATUS_FREE_AGENT:
		if not contract.club_id.is_empty() or contract.salary != 0:
			return _failure("自由契約の所属と年俸は空と0です: " + contract.player_id)
	else:
		if contract.club_id.is_empty() or contract.salary < 1:
			return _failure("契約の所属と年俸が不正です: " + contract.player_id)
	return {"ok": true, "contract": contract, "error": ""}


# {
#   責務: [_whole: 整数として扱える値を整数にします]
#   処理: [1: int はそのまま返す; 2: 有限で整数値の float は int にする; 3: それ以外は null]
#   引数: [value: 読む値]
#   戻り値: [Variant: 整数（int）または null]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value as int
	if value is float:
		var number: float = value as float
		if is_finite(number) and absf(number) < 9.0e18 and number == floorf(number):
			return int(number)
	return null


# {
#   責務: [_failure: 読込の失敗の結果を作ります]
#   処理: [1: ok を偽にして理由を入れた辞書を返す]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, contract: null, error: 理由}]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "contract": null, "error": message}
