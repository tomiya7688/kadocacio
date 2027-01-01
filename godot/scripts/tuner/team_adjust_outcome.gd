# {
#   責務: [TeamAdjustOutcome: 自動調整の結果（変更件数・基準値・調整前後の要約）を値として表します]
#   フィールド: [changes: 変更した能力値の項目数; changed_players: 値が変わった選手数; targets: 使った基準値（分野IDから整数）; include_hidden: 使った裏能力の設定; before: 調整前の分野別の [平均, 順位]; after: 調整後の分野別の [平均, 順位]]
# }
class_name TeamAdjustOutcome
extends RefCounted

var changes: int = 0
var changed_players: int = 0
var targets: Dictionary = {}
var include_hidden: bool = true
var before: Dictionary = {}
var after: Dictionary = {}
