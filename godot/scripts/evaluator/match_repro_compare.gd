# {
#   責務: [MatchReproCompare: 二つの試合の最後の状態と出来事を比べ、違う項目と最初の違う出来事を示します]
#   処理: [1: 共通の項目を一つずつ比べて違う項目の名前を集める; 2: 出来事の履歴の件数とSHA-256を作る; 3: 最初に違う出来事の位置と両方の内容を作る]
#   補足: [Python版 compare_matches・_first_event_difference・_event_digest と同じ判定です]
# }
class_name MatchReproCompare
extends RefCounted


# {
#   責務: [compare: 二つの状態の辞書（MatchReproState.capture）を比べた報告を作ります]
#   処理: [1: 刻み数が違えば steps を違う項目に入れる; 2: 両方の辞書の項目を比べて違う項目を集める; 3: 出来事の件数・ダイジェスト・最初の違いを入れる]
#   引数: [left: 左の状態（captureの結果）; right: 右の状態; left_steps: 左の刻み数; right_steps: 右の刻み数]
#   戻り値: [Dictionary: same_state・different_fields・left_event_count・right_event_count・left_event_digest・right_event_digest・first_event_difference]
# }
static func compare(left: Dictionary, right: Dictionary, left_steps: int, right_steps: int) -> Dictionary:
	var different: Array = []
	if left_steps != right_steps:
		different.append("steps")
	for key: Variant in left.keys():
		if JSON.stringify(left[key]) != JSON.stringify(right.get(key)):
			different.append(str(key))
	var left_events: Array = left["events"] as Array
	var right_events: Array = right["events"] as Array
	return {
		"same_state": different.is_empty(),
		"different_fields": different,
		"left_event_count": left_events.size(),
		"right_event_count": right_events.size(),
		"left_event_digest": MatchReproState.digest(left_events),
		"right_event_digest": MatchReproState.digest(right_events),
		"first_event_difference": first_event_difference(left_events, right_events),
	}


# {
#   責務: [first_event_difference: 出来事の履歴で最初に違う位置と両方の内容を返します]
#   処理: [1: 先頭から同じ位置の出来事を比べる; 2: 違えば位置と両方の内容を返す; 3: 片方だけ長い時は、無い側を null にして返す; 4: 全部同じなら null]
#   引数: [left: 左の出来事の配列; right: 右の出来事の配列]
#   戻り値: [Variant: 違いの辞書（index・left・right）、無ければ null]
# }
static func first_event_difference(left: Array, right: Array) -> Variant:
	var longest: int = maxi(left.size(), right.size())
	for index: int in longest:
		var left_item: Variant = left[index] if index < left.size() else null
		var right_item: Variant = right[index] if index < right.size() else null
		if JSON.stringify(left_item) != JSON.stringify(right_item):
			return {"index": index, "left": left_item, "right": right_item}
	return null
