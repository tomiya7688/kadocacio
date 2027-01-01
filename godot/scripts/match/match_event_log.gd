class_name MatchEventLog
extends RefCounted
## Existing observable message contract, not yet all structured domain events.

var _events: Array[Dictionary] = []


func append(text: String, clock: MatchClock) -> void:
	_events.append({"sequence": _events.size() + 1, "game_time": clock.game_time,
		"simulation_elapsed": clock.simulation_elapsed, "text": text})


# {
#   責務: [last_sequence: 最後に追記された連番を返します]
#   処理: [1: 連番は1から切れ目なく振るため件数がそのまま最後の連番になる]
#   引数: []
#   戻り値: [int: 最後の連番（記録が無ければ0）]
# }
func last_sequence() -> int:
	return _events.size()


# {
#   責務: [after: 指定した連番より後のイベントを複製して古い順に返します]
#   処理: [1: 連番は件数と同じ順番なので、指定の次の位置から読む; 2: 各項目を複製して追加する]
#   引数: [sequence: 画面が既に扱った最後の連番]
#   戻り値: [Array[Dictionary]: 新しいイベントの複製]
# }
func after(sequence: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index: int in range(maxi(sequence, 0), _events.size()):
		result.append(_events[index].duplicate(true))
	return result
