# {
#   責務: [TacticsOverride: 試合の途中で監督が変えた戦術の記録（基になった版・変えた項目・有効になった記録の番号）を持ちます]
#   フィールド: [base_revision: 変える前の基になった版; changed_fields: 変えた項目の名前の並び; effective_from_event_id: 有効になった試合の記録の番号（無ければ0）; entries: 受理された命令と項目の並び（順に重ねて有効な戦術を求めます）]
#   補足: [保存（club_state）の基本の戦術とは別に持ちます。試合が終われば捨てられ、基本の戦術を書き換えません]
# }
class_name TacticsOverride
extends RefCounted

var base_revision: int = 0
var changed_fields: Array[String] = []
var effective_from_event_id: int = 0
var entries: Array[Dictionary] = []


# {
#   責務: [record: 受理された変更の一件を記録に足します]
#   処理: [1: 命令と項目の組を並びの最後へ足す; 2: 変えた項目の名前を重複なく足す; 3: 基になった版と有効になった記録の番号を最後の受理で更新する]
#   引数: [command: 命令名; fields: 変えた項目と値の辞書; base: 変える前の版; event_id: 試合の記録の番号]
#   戻り値: [void]
#   副作用: [この記録の並びと番号を書き換えます（試合の状態は変えません）]
# }
func record(command: String, fields: Dictionary, base: int, event_id: int) -> void:
	entries.append({"command": command, "fields": fields.duplicate(true)})
	for key: Variant in fields.keys():
		if not changed_fields.has(str(key)):
			changed_fields.append(str(key))
	base_revision = base
	effective_from_event_id = event_id


# {
#   責務: [is_empty: 試合の途中の変更が一つも無いかを返します]
#   処理: [1: 変えた項目が無いかを確かめる]
#   引数: []
#   戻り値: [bool: 無ければtrue]
# }
func is_empty() -> bool:
	return changed_fields.is_empty()
