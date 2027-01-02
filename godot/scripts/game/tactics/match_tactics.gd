# {
#   責務: [MatchTactics: 監督の戦術の型付きの値（陣形・攻撃の姿勢・守備ライン・横幅・プレス・テンポ・重点の相手・マーク・役割）を持ちます]
#   フィールド: [formation_id: 陣形名（既存の名前。空は試合の初めの配置のまま）; attack_mentality: 攻撃の姿勢（-2..2）; defensive_line: 守備ライン（-2..2）; width: 横幅（-2..2）; pressing: プレス（-2..2）; tempo: テンポ（-2..2）; key_opponent_player_id: 重点の相手の選手ID（空は無し）; marking_mode: マークの仕方（none・close・deny_space）; role_overrides: 選手ID→役割（FW・MF・DF）]
#   補足: [試合の入力の辞書（MatchTacticsTable.PAYLOAD_KEYと同じ項目）へ変換します。検査は試合側の検査をそのまま使い、同じ検査を二重に作りません]
# }
class_name MatchTactics
extends RefCounted

var formation_id: StringName = &""
var attack_mentality: int = 0
var defensive_line: int = 0
var width: int = 0
var pressing: int = 0
var tempo: int = 0
var key_opponent_player_id: String = ""
var marking_mode: StringName = &"none"
var role_overrides: Dictionary = {}


# {
#   責務: [from_payload: 検査済みの戦術の辞書から型付きの値を作ります]
#   処理: [1: 試合側の検査（未知の名前・範囲・陣形）で正規化する; 2: 失敗なら理由を返す; 3: 型付きの項目へ写す]
#   引数: [payload: 戦術の辞書（部分的でもよい。既定値を埋める）]
#   戻り値: [Dictionary: ok・tactics（MatchTactics。失敗時はnull）・error]
# }
static func from_payload(payload: Dictionary) -> Dictionary:
	var normalized: Dictionary = MatchTacticsTable.normalize(payload)
	if not (normalized["ok"] as bool):
		return {"ok": false, "tactics": null, "error": str(normalized["error"])}
	var data: Dictionary = normalized["payload"] as Dictionary
	var tactics: MatchTactics = MatchTactics.new()
	tactics.formation_id = StringName(str(data["formation_id"]))
	tactics.attack_mentality = int(data["attack_mentality"] as float)
	tactics.defensive_line = int(data["defensive_line"] as float)
	tactics.width = int(data["width"] as float)
	tactics.pressing = int(data["pressing"] as float)
	tactics.tempo = int(data["tempo"] as float)
	tactics.key_opponent_player_id = str(data["key_opponent_player_id"])
	tactics.marking_mode = StringName(str(data["marking_mode"]))
	tactics.role_overrides = (data["role_overrides"] as Dictionary).duplicate(true)
	return {"ok": true, "tactics": tactics, "error": ""}


# {
#   責務: [to_payload: 試合の入力と保存に使う戦術の辞書を返します]
#   処理: [1: 型付きの項目を辞書へ写す; 2: 役割の辞書は複製する]
#   引数: []
#   戻り値: [Dictionary: 戦術の辞書（複製。変更しても値は変わりません）]
# }
func to_payload() -> Dictionary:
	return {"formation_id": str(formation_id), "attack_mentality": attack_mentality, "defensive_line": defensive_line,
		"width": width, "pressing": pressing, "tempo": tempo, "key_opponent_player_id": key_opponent_player_id,
		"marking_mode": str(marking_mode), "role_overrides": role_overrides.duplicate(true)}


# {
#   責務: [is_standard: 全部が標準（渡さない試合と同じ）かを返します]
#   処理: [1: 水準が0・重点とマークが無し・役割の変更が無いかを確かめる; 2: 陣形は空（試合の初めの配置のまま）かを確かめる]
#   引数: []
#   戻り値: [bool: 標準ならtrue]
# }
func is_standard() -> bool:
	return attack_mentality == 0 and defensive_line == 0 and width == 0 and pressing == 0 and tempo == 0 \
		and key_opponent_player_id.is_empty() and marking_mode == &"none" and role_overrides.is_empty() and formation_id == &""
