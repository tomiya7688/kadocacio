# {
#   責務: [TeamAdjustRequest: チームの能力値の自動調整の依頼条件を値として表します（画面とCLIで共有します）]
#   フィールド: [scope: "team"（チーム全体）か"player"（選手1人）; player_index: scopeがplayerの時の選手の位置（0始まり、無ければnull）; targets: 基準値の上書き（分野IDから値、nullなら上書きしない）; include_hidden: 裏能力を含むか（nullなら設定に従う）]
# }
class_name TeamAdjustRequest
extends RefCounted

var scope: String = "team"
var player_index: Variant = null
var targets: Variant = null
var include_hidden: Variant = null
