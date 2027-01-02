# {
#   責務: [TransferPlayerIds: クラブごとに元のIDが重なる選手へ、クラブIDを付けた一意のIDを与えるチームデータの複製を作ります]
#   フィールド: [SEPARATOR: クラブIDと元のIDの区切り（「:」は #163 の組のキーが使うため使いません）; ORIGINAL_KEY: 元のIDを残す項目名]
#   補足: [付け直しは何度通しても変わりません（既に付いている選手は付け直しません）。元のチームデータは書き換えず、複製を返します]
# }
class_name TransferPlayerIds
extends RefCounted

const SEPARATOR: String = "/"
const ORIGINAL_KEY: String = "元のID"


# {
#   責務: [scope_choice: チームデータの全選手（先発と控え）へ、クラブIDを付けたIDを与えた複製を返します]
#   処理: [1: チームデータを深く複製する; 2: 先発と控えの各選手に scope_record を適用する; 3: 複製を返す]
#   引数: [club_id: 選手の所属クラブID（空は不可）; choice: チームデータ（先発と控えの一覧を持つ辞書）]
#   戻り値: [Dictionary: IDを付けた複製。クラブIDが空なら元の内容の複製をそのまま返す]
#   副作用: [引数は書き換えません]
# }
static func scope_choice(club_id: String, choice: Dictionary) -> Dictionary:
	var result: Dictionary = choice.duplicate(true)
	if club_id.is_empty():
		return result
	for list_key: String in ["starters", "bench"]:
		var records: Variant = result.get(list_key, [])
		if not records is Array:
			continue
		var scoped: Array = []
		for record: Variant in records as Array:
			if record is Dictionary:
				scoped.append(scope_record(club_id, record as Dictionary))
			else:
				scoped.append(record)
		result[list_key] = scoped
	return result


# {
#   責務: [scope_record: 1人の選手の記録へ、クラブIDを付けたIDを与えた複製を返します]
#   処理: [1: 記録を深く複製する; 2: raw のIDを読む（無ければそのまま返す）; 3: 既にクラブIDの区切りで始まるなら付け直さない; 4: 元のIDを ORIGINAL_KEY に残し、ID と選手ID の項目を新しいIDにする]
#   引数: [club_id: 所属クラブID; record: 選手の記録（raw を持つ辞書）]
#   戻り値: [Dictionary: 新しいIDの記録の複製]
#   副作用: [引数は書き換えません]
# }
static func scope_record(club_id: String, record: Dictionary) -> Dictionary:
	var result: Dictionary = record.duplicate(true)
	var raw: Variant = result.get("raw")
	if not raw is Dictionary:
		return result
	var source: Dictionary = raw as Dictionary
	var original: String = player_id_of(result)
	if original.is_empty():
		return result
	var prefix: String = club_id + SEPARATOR
	if original.begins_with(prefix):
		return result
	if not source.has(ORIGINAL_KEY):
		source[ORIGINAL_KEY] = original
	var scoped: String = prefix + original
	source["ID"] = scoped
	if source.has("選手ID"):
		source["選手ID"] = scoped
	return result


# {
#   責務: [player_id_of: 選手の記録から、raw のIDを取り出します（ID と 選手ID の順）]
#   処理: [1: raw が辞書か確かめる; 2: ID を読み、空なら 選手ID を読む; 3: 文字列にして返す]
#   引数: [record: 選手の記録]
#   戻り値: [String: 選手ID（無ければ空）]
# }
static func player_id_of(record: Dictionary) -> String:
	var raw: Variant = record.get("raw")
	if not raw is Dictionary:
		return ""
	var source: Dictionary = raw as Dictionary
	var value: String = str(source.get("ID", ""))
	if value.is_empty():
		value = str(source.get("選手ID", ""))
	return value
