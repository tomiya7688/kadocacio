# {
#   責務: [TacticsCommandAdapter: 画面を使わない命令の辞書（SET_TACTICS・SET_MARK_TARGET・SET_ROLE）を、試合の窓口へ渡す要求の形に直します]
#   補足: [要求の形は {team_side・command・expected_revision・fields}。命令ごとの項目は試合側の表（TacticsCommandGate.COMMAND_FIELDS）に合わせます。画面は試合の内部の変数へ触れず、この入口だけを使います]
# }
class_name TacticsCommandAdapter
extends RefCounted


# {
#   責務: [to_request: 命令の辞書を検査し、試合の窓口へ渡す要求の辞書を作ります]
#   処理: [1: 命令名と版の形を確かめる; 2: 側（team_sideか、team_idと側の対応）を決める; 3: tactics の辞書の項目を命令の許す項目に絞る; 4: 要求の辞書を作る]
#   引数: [command: {command・expected_revision・tactics（または fields）・team_side か team_id}; sides: 任意。{team_id: side} の対応]
#   戻り値: [Dictionary: ok（成功の真偽）・request（要求。失敗時は空）・error（理由）]
#   副作用: [引数の辞書を変えません]
# }
static func to_request(command: Dictionary, sides: Dictionary = {}) -> Dictionary:
	var name: String = str(command.get("command", ""))
	if not TacticsCommandGate.COMMAND_FIELDS.has(name):
		return _failure("未知の命令です: " + name)
	var expected: Variant = command.get("expected_revision")
	if not (expected is int or expected is float) or (expected as float) < 0.0 or (expected as float) != floorf(expected as float):
		return _failure("expected_revisionは0以上の整数にしてください")
	var side: String = str(command.get("team_side", ""))
	if side.is_empty() and command.has("team_id"):
		side = str(sides.get(str(command["team_id"]), ""))
	if not TacticsCommandGate.SIDES.has(side):
		return _failure("チームを特定できません（team_sideかteam_idを指定します）")
	var source: Variant = command.get("tactics", command.get("fields", {}))
	if not source is Dictionary:
		return _failure("tacticsは辞書にしてください")
	var fields: Dictionary = {}
	for key: Variant in (source as Dictionary).keys():
		if not (TacticsCommandGate.COMMAND_FIELDS[name] as Array).has(str(key)):
			return _failure("この命令では変えられない項目です: " + str(key))
		fields[str(key)] = (source as Dictionary)[key]
	if fields.is_empty():
		return _failure("変える項目がありません")
	var request: Dictionary = {"team_side": side, "command": name, "expected_revision": int(expected as float), "fields": fields}
	return {"ok": true, "request": request, "error": ""}


# {
#   責務: [_failure: 失敗の戻り値を作ります]
#   引数: [message: 理由]
#   戻り値: [Dictionary: ok=false・request空・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "request": {}, "error": message}
