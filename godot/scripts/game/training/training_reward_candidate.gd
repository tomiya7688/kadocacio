# {
#   責務: [TrainingRewardCandidate: 報酬の候補1件（課題の種類・集計した重み・一致したイベント数・由来のイベント）を保持します]
#   フィールド: [entry: 候補の課題; weight: 一致したイベントの重みの合計（品質つき・強さの補正前）; matched_count: 一致したイベントの数; source_player_id: 由来とする選手ID（最初に一致した自クラブのイベントの選手）; source_event_type: 由来とするイベントの種類（同じく最初に一致したもの）]
#   補足: [由来は入力のイベントの順で最初に一致したものに決めます（同じ入力なら常に同じ由来になります）]
# }
class_name TrainingRewardCandidate
extends RefCounted

var entry: TrainingTaskEntry = null
var weight: float = 0.0
var matched_count: int = 0
var source_player_id: String = ""
var source_event_type: StringName = &""
