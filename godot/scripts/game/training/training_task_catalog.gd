# {
#   責務: [TrainingTaskCatalog: 課題カタログ（イベントの種類からの課題の候補）をデータから読み、検証して提供します]
#   フィールド: [CATEGORIES: 課題カテゴリの固定の一覧; DEFAULT_PATH: 配布版に入るカタログの場所; _entries: 検証済みの課題の一覧（id順）]
#   補足: [試合側のコードは参照しません。カテゴリや課題の追加はデータの変更だけで行えるようにします]
# }
class_name TrainingTaskCatalog
extends RefCounted

const CATEGORIES: Array[StringName] = [&"finishing", &"passing", &"possession", &"defending", &"tackling", &"aerial", &"stamina", &"positioning", &"set_piece", &"goalkeeping"]
const DEFAULT_PATH: String = "res://data/game/training_tasks.json"
const MIN_RARITY: int = 1
const MAX_RARITY: int = 3

var _entries: Array[TrainingTaskEntry] = []


# {
#   責務: [load_from_path: 指定の場所のJSONを読み、カタログを作ります]
#   処理: [1: ファイルを文字列として読む; 2: 文字列をparseへ渡す]
#   引数: [path: 読むJSONの場所（res://で始まる）]
#   戻り値: [Dictionary: ok（成功の真偽）・catalog（成功時のカタログ、失敗時はnull）・error（失敗の理由）]
#   エラー: [ファイルが無い・読めない: 読み込みの理由; 中身が不正: parseの理由]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("カタログのファイルが見つかりません: " + path)
	return parse(FileAccess.get_file_as_string(path))


# {
#   責務: [parse: JSON文字列からカタログを作り、全ての項目を検証します]
#   処理: [1: JSONとして読み、tasksの配列を取り出す; 2: 各項目のIDの一意性・カテゴリ・イベントの種類・重み・レア度を確かめる; 3: 検証済みの項目をID順に並べて保持する]
#   引数: [text: カタログのJSON文字列]
#   戻り値: [Dictionary: ok・catalog・error（失敗時は理由。カタログは作らない）]
#   エラー: [JSONが不正; tasksが無い; IDが空か重複; カテゴリが未知; イベントの種類が空; 重みが正の有限数でない; レア度が1〜3の整数でない]
#   補足: [並びの順に結果が依存しないよう、保持する順はIDの文字列順です]
# }
static func parse(text: String) -> Dictionary:
	var payload: Variant = JSON.parse_string(text)
	if not payload is Dictionary:
		return _failure("カタログのJSONがオブジェクトではありません")
	var tasks_value: Variant = (payload as Dictionary).get("tasks")
	if not tasks_value is Array:
		return _failure("カタログにtasksの配列がありません")
	var catalog: TrainingTaskCatalog = TrainingTaskCatalog.new()
	var seen: Dictionary = {}
	for item: Variant in tasks_value as Array:
		var entry_result: Dictionary = _entry_from(item)
		if not entry_result["ok"]:
			return entry_result
		var entry: TrainingTaskEntry = entry_result["entry"] as TrainingTaskEntry
		if seen.has(entry.id):
			return _failure("課題のIDが重複しています: " + String(entry.id))
		seen[entry.id] = true
		catalog._entries.append(entry)
	catalog._entries.sort_custom(func(a: TrainingTaskEntry, b: TrainingTaskEntry) -> bool: return String(a.id) < String(b.id))
	return {"ok": true, "catalog": catalog, "error": ""}


# {
#   責務: [entries: 検証済みの課題の一覧を、ID順の複製で返します]
#   処理: [1: 保持している項目を新しい配列へ写す]
#   引数: []
#   戻り値: [Array[TrainingTaskEntry]: ID順の課題の一覧（呼び出し側が変えても内部へ影響しない）]
# }
func entries() -> Array[TrainingTaskEntry]:
	var result: Array[TrainingTaskEntry] = []
	for entry: TrainingTaskEntry in _entries:
		result.append(entry)
	return result


# {
#   責務: [entries_for_event: 指定のイベントの種類を候補にする課題を、ID順で返します]
#   処理: [1: 各項目のイベントの種類の一覧に指定の種類があるか調べる; 2: 一致する項目を保持順に集める]
#   引数: [event_type: イベントの種類]
#   戻り値: [Array[TrainingTaskEntry]: 候補の課題（無ければ空）]
# }
func entries_for_event(event_type: StringName) -> Array[TrainingTaskEntry]:
	var result: Array[TrainingTaskEntry] = []
	for entry: TrainingTaskEntry in _entries:
		if entry.event_types.has(event_type):
			result.append(entry)
	return result


# {
#   責務: [_entry_from: カタログの1件の辞書を検証して課題の項目にします]
#   処理: [1: 辞書であることを確かめる; 2: idとcategoryが空でない文字列で、カテゴリが一覧にあるか確かめる; 3: event_typesが空でない文字列の配列か確かめる; 4: weightが正の有限数か、rarityが1〜3の整数か確かめる; 5: 項目を作って返す]
#   引数: [item: JSONの1件]
#   戻り値: [Dictionary: ok・entry（成功時）・error（失敗時）]
# }
static func _entry_from(item: Variant) -> Dictionary:
	if not item is Dictionary:
		return _failure("課題の項目がオブジェクトではありません")
	var data: Dictionary = item as Dictionary
	var id_text: String = str(data.get("id", ""))
	if id_text.is_empty() or not data.get("id") is String:
		return _failure("課題のidが空か文字列ではありません")
	var category_text: String = str(data.get("category", ""))
	if not CATEGORIES.has(StringName(category_text)):
		return _failure("課題のカテゴリが未知です: " + id_text)
	var events_value: Variant = data.get("event_types")
	if not events_value is Array or (events_value as Array).is_empty():
		return _failure("event_typesが空の配列です: " + id_text)
	var events: Array[StringName] = []
	for event_value: Variant in events_value as Array:
		if not event_value is String or (event_value as String).is_empty():
			return _failure("event_typesに空か文字列でない要素があります: " + id_text)
		events.append(StringName(event_value as String))
	var weight_value: float = JsonValue.number(data.get("weight"), -1.0)
	if not is_finite(weight_value) or weight_value <= 0.0:
		return _failure("重みが正の有限数ではありません: " + id_text)
	var rarity: int = _rarity_of(data.get("rarity"))
	if rarity < 0:
		return _failure("レア度が1〜3の整数ではありません: " + id_text)
	var entry: TrainingTaskEntry = TrainingTaskEntry.new()
	entry.id = StringName(id_text)
	entry.category = StringName(category_text)
	entry.event_types = events
	entry.weight = weight_value
	entry.rarity = rarity
	return {"ok": true, "entry": entry, "error": ""}


# {
#   責務: [_rarity_of: JSONのレア度を、1〜3の整数の場合だけ整数として返します]
#   処理: [1: 真偽値と文字列を拒否する; 2: 整数はそのまま範囲を確かめる; 3: 有限の実数は整数値（2.0など）の場合だけ整数にし、小数（2.5など）は拒否する; 4: 1〜3以外は拒否する]
#   引数: [value: JSONのレア度の値]
#   戻り値: [int: 1〜3の整数。受け付けない値は-1]
#   補足: [JSONは整数と小数を区別しないため、2.0は2として受け付けます]
# }
static func _rarity_of(value: Variant) -> int:
	var number: int = -1
	if value is int:
		number = value as int
	elif value is float:
		var real: float = value as float
		if is_finite(real) and real == floorf(real) and absf(real) < 4.0:
			number = int(real)
	if number < MIN_RARITY or number > MAX_RARITY:
		return -1
	return number


# {
#   責務: [_failure: 検証の失敗結果を作ります]
#   処理: [1: カタログ無しの失敗を返す]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・catalog=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "catalog": null, "error": message, "entry": null}
