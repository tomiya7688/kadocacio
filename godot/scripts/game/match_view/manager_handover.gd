# {
#   責務: [ManagerHandover: #169 の予約（ManagerCommandGate が受け付けた監督の命令）を、試合核の操作（交代・戦術・陣形）へ変換して適用し、結果を返します]
#   補足: [変換は次の通りです。SUBSTITUTION は SUBSTITUTE（payload の out_player_id・in_player_id）。TACTIC は SET_TACTICS・SET_MARK_TARGET・SET_ROLE の命令（payload の command・fields・任意の expected_revision）。LINEUP は陣形の変更（SET_TACTICS の formation_id）。交代は先に、そのあと戦術と陣形の順に渡します（交代の停止の窓は交代の成立の後に戦術を受け付けるため）。乱数は使いません]
# }
class_name ManagerHandover
extends RefCounted

const KIND_SUBSTITUTION: String = "SUBSTITUTION"
const KIND_TACTIC: String = "TACTIC"
const KIND_LINEUP: String = "LINEUP"


# {
#   責務: [apply: 予約の命令の一覧を試合核へ順に適用し、一件ごとの結果（成功か・理由）を返します]
#   処理: [1: 交代の予約を受付順に適用する; 2: 戦術と陣形の予約を受付順に適用する; 3: 一件ごとの結果（kind・team・accepted・reason）を集める]
#   引数: [kernel: 試合核（開始前でも開始後でもよい）; commands: ManagerCommandGate が引き渡した命令の一覧]
#   戻り値: [Array[Dictionary]: 一件ごとに kind・team・accepted・reason（拒否の理由。受理時は空）を持つ結果の一覧]
#   副作用: [受理された命令だけ試合核の状態と記録を変えます。拒否の命令は何も変えません]
# }
static func apply(kernel: MatchKernel, commands: Array[Dictionary]) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for command: Dictionary in commands:
		if str(command.get("kind", "")) == KIND_SUBSTITUTION:
			results.append(_apply_one(kernel, command))
	for command: Dictionary in commands:
		if str(command.get("kind", "")) != KIND_SUBSTITUTION:
			results.append(_apply_one(kernel, command))
	return results


# {
#   責務: [substitution_request: 交代の予約の命令を、試合核の交代の要求の形に直します]
#   処理: [1: 側（HOME・AWAY を home・away にする）を決める; 2: payload の退く選手・入る選手のIDを文字列にする]
#   引数: [command: 交代の予約の命令（team・payload）]
#   戻り値: [Dictionary: {team_side・out_player_id・in_player_id}（側が不明なら team_side は空）]
# }
static func substitution_request(command: Dictionary) -> Dictionary:
	var payload: Dictionary = command.get("payload", {}) as Dictionary
	return {"team_side": _side_of(command), "out_player_id": str(payload.get("out_player_id", "")), "in_player_id": str(payload.get("in_player_id", ""))}


# {
#   責務: [_apply_one: 予約の命令を一件だけ試合核へ適用します]
#   処理: [1: 命令の種類で要求を作る（交代・戦術・陣形）; 2: 試合核へ渡す; 3: 結果を共通の形にする]
#   引数: [kernel: 試合核; command: 予約の命令]
#   戻り値: [Dictionary: kind・team・accepted・reason]
# }
static func _apply_one(kernel: MatchKernel, command: Dictionary) -> Dictionary:
	var kind: String = str(command.get("kind", ""))
	var side: String = _side_of(command)
	var payload: Dictionary = command.get("payload", {}) as Dictionary
	if kind == KIND_SUBSTITUTION:
		var request: Dictionary = substitution_request(command)
		return _outcome(kind, command, kernel.apply_substitution(request))
	if side.is_empty():
		return _outcome(kind, command, {"accepted": false, "reason": "チームを特定できません"})
	if kind == KIND_LINEUP:
		var formation: String = str(payload.get("formation_id", ""))
		if formation.is_empty():
			return _outcome(kind, command, {"accepted": false, "reason": "変える項目がありません（陣形の指定がありません）"})
		return _outcome(kind, command, kernel.apply_tactics(_tactics_request(kernel, side, "SET_TACTICS", payload, {"formation_id": formation})))
	if kind == KIND_TACTIC:
		var tactic_command: String = str(payload.get("command", ""))
		var fields: Variant = payload.get("fields", {})
		if not fields is Dictionary or (fields as Dictionary).is_empty():
			return _outcome(kind, command, {"accepted": false, "reason": "変える項目がありません"})
		return _outcome(kind, command, kernel.apply_tactics(_tactics_request(kernel, side, tactic_command, payload, fields as Dictionary)))
	return _outcome(kind, command, {"accepted": false, "reason": "未知の監督の命令です: " + kind})


# {
#   責務: [_tactics_request: 戦術の予約を試合核の戦術の要求の形に直します（版は予約が書いた版、無ければ今の版）]
#   処理: [1: 版を決める（payload の expected_revision、無ければ今の版）; 2: 要求の辞書を作る]
#   引数: [kernel: 試合核; side: home か away; command_name: 命令名（SET_TACTICS等）; payload: 予約の内容; fields: 変える項目]
#   戻り値: [Dictionary: {team_side・command・expected_revision・fields}]
# }
static func _tactics_request(kernel: MatchKernel, side: String, command_name: String, payload: Dictionary, fields: Dictionary) -> Dictionary:
	var expected: Variant = payload.get("expected_revision", kernel.tactics_revision(side))
	return {"team_side": side, "command": command_name, "expected_revision": int(expected as float), "fields": fields.duplicate(true)}


# {
#   責務: [_side_of: 命令のチーム（HOME・AWAY）を試合核の側（home・away）に直します]
#   処理: [1: 大文字・小文字を区別せず HOME・AWAY を見る; 2: 他は空文字]
#   引数: [command: 予約の命令]
#   戻り値: [String: home・away のいずれか（不明なら空文字）]
# }
static func _side_of(command: Dictionary) -> String:
	var team: String = str(command.get("team", "")).to_lower()
	return team if team == "home" or team == "away" else ""


# {
#   責務: [_outcome: 試合核の結果を、予約の結果の共通の形にします]
#   処理: [1: 予約の番号（命令の id）・種類・チーム・受理の真偽・理由を入れる; 2: 表示の名前（交代・戦術・陣形）を入れる]
#   引数: [kind: 命令の種類; command: 予約の命令; result: 試合核の結果（accepted・reason を含む）]
#   戻り値: [Dictionary: id・kind・label・team・accepted・reason]
# }
static func _outcome(kind: String, command: Dictionary, result: Dictionary) -> Dictionary:
	return {"id": (command.get("id", 0) as int), "kind": kind, "label": _label_of(kind), "team": str(command.get("team", "")), "accepted": result.get("accepted", false) as bool, "reason": str(result.get("reason", ""))}


# {
#   責務: [rejected: 試合核へ渡さずに予約を拒否した結果を作ります（試合が中断なく終わった予約など）]
#   処理: [1: 命令の種類・番号・チームを入れる; 2: 受理されなかった結果として理由を入れる]
#   引数: [command: 予約の命令; reason: 拒否の理由]
#   戻り値: [Dictionary: id・kind・label・team・accepted（false）・reason]
# }
static func rejected(command: Dictionary, reason: String) -> Dictionary:
	return _outcome(str(command.get("kind", "")), command, {"accepted": false, "reason": reason})


# {
#   責務: [_label_of: 命令の種類の画面の名前を返します]
#   処理: [1: 交代は「交代」、戦術は「戦術」、陣形は「陣形」、それ以外は空]
#   引数: [kind: 命令の種類]
#   戻り値: [String: 表示の名前]
# }
static func _label_of(kind: String) -> String:
	match kind:
		KIND_SUBSTITUTION:
			return "交代"
		KIND_TACTIC:
			return "戦術"
		KIND_LINEUP:
			return "陣形"
	return ""
