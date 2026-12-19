# {
#   責務: [PlayerDefinition: 読込済み選手の配置・能力・元項目を保持し、参照実装と同じ入力形式へ出力します。試合中の動作状態は保持しません]
#   フィールド: [
#     name: 選手の表示名。
#     number: 背番号。試合内の一意な選手IDとは別の値です。
#     position_x: JSON配置の左右位置。フィールド選手は1..15、GKと控えの扱いは配置検証に従います。
#     position_y: JSON配置の前後位置。0は控え、1..10はフィールド選手、11はGKです。
#     slot: 先発の役割・自陣ゴールからの長手方向比率・横方向比率を持つ配列。控えはnullです。
#     raw: 元の項目を残して互換キーを補った辞書。能力の正準キーは現行スケールへ換算済みです。
#     normalized_stats: 試合計算用の能力名と0..1の数値。既定値やタイプの行動傾向も適用済みです。
#     player_type: 別名や既定値を解決したプレイヤータイプ名。
#     skills: 認識済みスキル名の重複を除き、並べ替えた一覧。未知の元項目はrawに残ります。
#     tactical_discipline: 個人の戦術への忠実さを0..1へ正規化した値。低いほど柔軟です。
#   ]
# }
class_name PlayerDefinition
extends RefCounted

var name: String
var number: int
var position_x: int
var position_y: int
var slot: Variant = null
var raw: Dictionary = {}
var normalized_stats: Dictionary = {}
var player_type: String
var skills: PackedStringArray = []
var tactical_discipline: float


# {
#   責務: [to_record: チーム選択や試合初期化へ渡す選手レコードを、定義とは独立した辞書として作ります]
#   処理: [1: 配置配列を複製します; 2: 基本情報と元項目の深いコピーをまとめます]
#   引数: []
#   戻り値: [Dictionary: name・number・position_x/y・slot・rawを持つ新しいレコード。控えのslotはnullです]
# }
func to_record() -> Dictionary:
	# slotは役割と数値だけの配列なので、外側のコピーで配置の書換えを隔離できます。
	var exported_slot: Variant = (slot as Array).duplicate() if slot is Array else slot
	# rawには未知の入れ子項目もあるため、出力先の編集が元定義へ戻らないよう深く複製します。
	return {"name": name, "number": number, "position_x": position_x,
		"position_y": position_y, "slot": exported_slot, "raw": raw.duplicate(true)}


# {
#   責務: [to_parameters: 選手の試合計算用パラメータを、読込定義から独立した辞書へ出力します]
#   処理: [1: 正規化済み能力の辞書とスキル一覧を複製し、タイプと忠実さを添えます]
#   引数: []
#   戻り値: [Dictionary: stats・player_type・skills・tactical_disciplineを持つ新しい辞書。能力と忠実さは0..1です]
# }
func to_parameters() -> Dictionary:
	# 能力は数値だけなので浅いコピーで隔離でき、スキルも新しいArrayへ変換します。
	return {"stats": normalized_stats.duplicate(), "player_type": player_type,
		"skills": Array(skills), "tactical_discipline": tactical_discipline}
