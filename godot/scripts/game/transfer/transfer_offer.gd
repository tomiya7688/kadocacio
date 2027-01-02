# {
#   責務: [TransferOffer: 自クラブから選手へのオファー（年俸・提出の週・返答の週・状態・乱数の流れの名前）を保持し、市場の保存の形へ変換します]
#   フィールド: [offer_id: オファーのID（選手IDと提出の週から決まる）; player_id: 対象の選手ID; from_club_id: 今の所属クラブ（自由契約は空）; to_club_id: 獲得するクラブのID; salary: 提示年俸（整数）; submitted_week: 提出した週; resolve_week: 返答の週（この週の終わりに決める）; status: pending・accepted・rejected・cancelled・expired のいずれか; rng_key: 返答の乱数の流れの名前]
#   補足: [同じ提出の週と選手の組からは同じ乱数の流れを使うため、取り消して出し直しても返答は変わりません]
# }
class_name TransferOffer
extends RefCounted

const STATUS_PENDING: StringName = &"pending"
const STATUS_ACCEPTED: StringName = &"accepted"
const STATUS_REJECTED: StringName = &"rejected"
const STATUS_CANCELLED: StringName = &"cancelled"
const STATUS_EXPIRED: StringName = &"expired"
const STATUSES: Array[StringName] = [&"pending", &"accepted", &"rejected", &"cancelled", &"expired"]

var offer_id: String = ""
var player_id: String = ""
var from_club_id: String = ""
var to_club_id: String = ""
var salary: int = 0
var submitted_week: int = 0
var resolve_week: int = 0
var status: StringName = STATUS_PENDING
var rng_key: String = ""


# {
#   責務: [copy: オファーの複製を作ります]
#   処理: [1: 新しいオファーへ全ての項目を写す]
#   引数: []
#   戻り値: [TransferOffer: 項目が同じ別のオファー]
# }
func copy() -> TransferOffer:
	var result: TransferOffer = TransferOffer.new()
	result.offer_id = offer_id
	result.player_id = player_id
	result.from_club_id = from_club_id
	result.to_club_id = to_club_id
	result.salary = salary
	result.submitted_week = submitted_week
	result.resolve_week = resolve_week
	result.status = status
	result.rng_key = rng_key
	return result


# {
#   責務: [to_section: オファーを保存用の辞書へ変換します]
#   処理: [1: 項目を決まったキーで並べた辞書を作る; 2: 状態は文字列にする]
#   引数: []
#   戻り値: [Dictionary: 保存用の辞書（JSONへ変換できる値だけ）]
# }
func to_section() -> Dictionary:
	return {
		"offer_id": offer_id,
		"player_id": player_id,
		"from_club_id": from_club_id,
		"to_club_id": to_club_id,
		"salary": salary,
		"submitted_week": submitted_week,
		"resolve_week": resolve_week,
		"status": String(status),
		"rng_key": rng_key,
	}


# {
#   責務: [from_section: 保存用の辞書からオファーを作り、値を検証します]
#   処理: [1: 辞書であることと文字列・整数の型を確かめる; 2: 状態が既知か、年俸と週の範囲が正しいかを確かめる; 3: 返答の週が提出の週以後かを確かめる]
#   引数: [value: 保存用の値]
#   戻り値: [Dictionary: {ok: bool, offer: TransferOffer（失敗時は null）, error: String}]
# }
static func from_section(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("オファーがオブジェクトではありません")
	var data: Dictionary = value as Dictionary
	for key: String in ["offer_id", "player_id", "from_club_id", "to_club_id", "status", "rng_key"]:
		if not data.get(key) is String:
			return _failure("オファーの文字列が不正です: " + key)
	var salary_value: Variant = _whole(data.get("salary"))
	var submitted_value: Variant = _whole(data.get("submitted_week"))
	var resolve_value: Variant = _whole(data.get("resolve_week"))
	if salary_value == null or submitted_value == null or resolve_value == null:
		return _failure("オファーの整数が不正です")
	var offer: TransferOffer = TransferOffer.new()
	offer.offer_id = data["offer_id"] as String
	offer.player_id = data["player_id"] as String
	offer.from_club_id = data["from_club_id"] as String
	offer.to_club_id = data["to_club_id"] as String
	offer.salary = salary_value as int
	offer.submitted_week = submitted_value as int
	offer.resolve_week = resolve_value as int
	offer.status = StringName(data["status"] as String)
	offer.rng_key = data["rng_key"] as String
	if offer.offer_id.is_empty() or offer.player_id.is_empty() or offer.to_club_id.is_empty() or not STATUSES.has(offer.status):
		return _failure("オファーのIDか状態が不正です: " + offer.offer_id)
	if offer.salary < 1 or offer.submitted_week < 0 or offer.resolve_week < offer.submitted_week:
		return _failure("オファーの年俸か週の範囲が不正です: " + offer.offer_id)
	return {"ok": true, "offer": offer, "error": ""}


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
#   戻り値: [Dictionary: {ok: false, offer: null, error: 理由}]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "offer": null, "error": message}
