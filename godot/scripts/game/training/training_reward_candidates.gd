# {
#   責務: [TrainingRewardCandidates: 自クラブの試合イベントから、課題の報酬の候補を集計します。表示用の文章は見ず、イベントの種類と選手だけを使います]
#   補足: [イベントの品質は metadata の quality（0〜2に収める。無ければ1）で決めます。候補はID順に並べ、入力の辞書の並び順に依存しないようにします]
# }
class_name TrainingRewardCandidates
extends RefCounted

const DEFAULT_QUALITY: float = 1.0
const MIN_QUALITY: float = 0.0
const MAX_QUALITY: float = 2.0


# {
#   責務: [build: 自クラブのイベントを候補の課題へ割り当て、課題ごとに重みと由来を集計します]
#   処理: [1: イベントを入力の順に見る; 2: イベントの種類に対応する課題を取り出す; 3: 課題ごとに候補を作るか既存の候補へ重みと件数を足す（由来は最初に一致したもの）; 4: 候補をIDの文字列順に並べて返す]
#   引数: [catalog: 課題カタログ; own_events: 自クラブの選手が関わったイベントの辞書の配列（入力の順）]
#   戻り値: [Array[TrainingRewardCandidate]: 候補の一覧（ID順。候補が無ければ空）]
# }
static func build(catalog: TrainingTaskCatalog, own_events: Array[Dictionary]) -> Array[TrainingRewardCandidate]:
	var by_id: Dictionary = {}
	for event: Dictionary in own_events:
		var event_type: StringName = StringName(str(event.get("event_type", "")))
		var quality: float = _quality_of(event)
		for entry: TrainingTaskEntry in catalog.entries_for_event(event_type):
			var candidate: TrainingRewardCandidate = by_id.get(entry.id, null) as TrainingRewardCandidate
			# 初めて一致した課題は、このイベントを由来として候補を作ります。
			if candidate == null:
				candidate = TrainingRewardCandidate.new()
				candidate.entry = entry
				candidate.source_player_id = str(event.get("player_id", ""))
				candidate.source_event_type = event_type
				by_id[entry.id] = candidate
			candidate.weight += entry.weight * quality
			candidate.matched_count += 1
	var ids: Array = by_id.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var result: Array[TrainingRewardCandidate] = []
	for id: StringName in ids:
		result.append(by_id[id] as TrainingRewardCandidate)
	return result


# {
#   責務: [matched_event_count: 候補のどれかに一致したイベントの数を返します（報酬の数の上限に使います）]
#   処理: [1: イベントを一件ずつ見る; 2: その種類を候補にする課題が一つでもあれば数える]
#   引数: [catalog: 課題カタログ; own_events: 自クラブのイベントの辞書の配列]
#   戻り値: [int: 一致したイベントの数]
# }
static func matched_event_count(catalog: TrainingTaskCatalog, own_events: Array[Dictionary]) -> int:
	var count: int = 0
	for event: Dictionary in own_events:
		var event_type: StringName = StringName(str(event.get("event_type", "")))
		if not catalog.entries_for_event(event_type).is_empty():
			count += 1
	return count


# {
#   責務: [_quality_of: イベントの品質を metadata の quality から読みます]
#   処理: [1: metadataが辞書か確かめる; 2: qualityが数値なら0〜2に収める; 3: 無ければ既定値1を返す]
#   引数: [event: イベントの辞書]
#   戻り値: [float: 品質（0〜2）]
# }
static func _quality_of(event: Dictionary) -> float:
	var metadata: Variant = event.get("metadata", {})
	if not metadata is Dictionary:
		return DEFAULT_QUALITY
	var value: float = JsonValue.number((metadata as Dictionary).get("quality"), DEFAULT_QUALITY)
	return clampf(value, MIN_QUALITY, MAX_QUALITY)
