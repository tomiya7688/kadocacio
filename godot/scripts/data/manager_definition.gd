# {
#   責務: [ManagerDefinition: 読込済み監督の名前と判断用能力を保持します。試合中の監督AIや選手交代は実行しません]
#   フィールド: [
#     name: 監督の表示名。
#     tactic_aggression: 戦術変更への積極性を0..1へ正規化した値。高いほど常に有利な能力ではありません。
#     substitution_aggression: 選手交代への積極性を0..1へ正規化した値。
#     intelligence: 判断の賢さを0..1へ正規化した値。
#   ]
# }
class_name ManagerDefinition
extends RefCounted

var name: String
var tactic_aggression: float
var substitution_aggression: float
var intelligence: float
