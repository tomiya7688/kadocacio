# {
#   責務: [MatchActionLog: 一試合の構造化された出来事を発生順に保持し、件数の上限を守ります]
#   フィールド: [MAX_EVENTS: 一試合で保持する出来事の上限件数; _events: 発生順の出来事; dropped: 上限を超えて捨てた件数; finished: 試合の終わりの記録（走行距離など）を作り終えたか; possession_spell: 続いている保持の区間（side・team・player・start_time・start_xの辞書。無ければ空）; pending_pass: 届くのを待っているパス（蹴った選手・チーム・outcome・時刻。無ければ空）; distance_tracks: 走行距離の追跡（選手ごとの辞書の配列。追跡を始めた順）; distance_index: 選手の実体IDから追跡の位置への対応]
#   補足: [試合の状態（MatchState）の項目ではなく、状態に付けた観測用のメタ情報として持ちます。そのため試合状態の保存・ハッシュの対象にはならず、結果を変えません。上限に達したら以降の出来事は捨てて件数だけ数えます]
# }
class_name MatchActionLog
extends RefCounted

const MAX_EVENTS: int = 3000
# 上限を超えても必ず残す出来事（出場の記録・得点・カード）。件数は少なく、連携と疲労の反映に必要です。
const KEPT_KINDS: Array[StringName] = [&"stamina", &"goal", &"card"]

var _events: Array[MatchActionEvent] = []
var dropped: int = 0
var finished: bool = false
var possession_spell: Dictionary = {}
var distance_tracks: Array = []
var distance_index: Dictionary = {}
# 届くのを待っているパス（蹴った選手・チーム・outcome・時刻）。無ければ空の辞書です。
var pending_pass: Dictionary = {}
# 出場の区間（選手の実体から、入った時刻と出た時刻（秒））。交代で入った選手は入った時刻を、退場・交代で出た選手は出た時刻を持ちます。無ければ先発は0から、試合の終わりまでです。
var entry_time: Dictionary = {}
var exit_time: Dictionary = {}


# {
#   責務: [append: 出来事を発生順の末尾に加えます（上限を超えたら捨てて件数を数えます）]
#   処理: [1: 件数が上限未満なら末尾へ加える; 2: 上限に達していれば捨てて dropped を増やす]
#   引数: [event: 加える出来事]
#   戻り値: [bool: 保持できたらtrue、捨てたらfalse]
#   副作用: [保持する一覧か捨てた件数を変えます]
# }
func append(event: MatchActionEvent) -> bool:
	if _events.size() >= MAX_EVENTS and not KEPT_KINDS.has(event.event_type):
		dropped += 1
		return false
	_events.append(event)
	return true


# {
#   責務: [size: 保持している出来事の件数を返します]
#   処理: [1: 一覧の件数を返す]
#   引数: []
#   戻り値: [int: 保持している件数（捨てた件数は含みません）]
# }
func size() -> int:
	return _events.size()


# {
#   責務: [to_array: 保持している出来事を発生順の辞書の配列にします]
#   処理: [1: 各出来事をto_dictで辞書にして順に詰める]
#   引数: []
#   戻り値: [Array[Dictionary]: 発生順の出来事の辞書（呼び出し側が変えても内部へ影響しない）]
# }
func to_array() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event: MatchActionEvent in _events:
		result.append(event.to_dict())
	return result


# {
#   責務: [count_by_type: 出来事の種類ごとの件数を返します（試験と報告に使います）]
#   処理: [1: 種類の文字列を鍵に件数を数える]
#   引数: []
#   戻り値: [Dictionary: 種類の文字列から件数（int）への辞書]
# }
func count_by_type() -> Dictionary:
	var counts: Dictionary = {}
	for event: MatchActionEvent in _events:
		var key: String = String(event.event_type)
		counts[key] = (counts.get(key, 0) as int) + 1
	return counts
