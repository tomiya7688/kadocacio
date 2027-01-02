# {
#   責務: [ManagerCommandGate: 監督の命令（メンバー・戦術・交代）を局面の許可で受け付け、#164 の命令の検証へ渡す差し込み口を1か所に持ちます]
#   フィールド: [_validator: 命令の検証（#164）を差し込む関数。無い時は局面の許可だけで受け付ける; _accepted: 受け付けた命令の一覧; _rejected: 拒否した件数; error: 直近の拒否の理由]
#   補足: [受け付けた命令は試合核へはまだ適用しません（適用は #164 の命令の仕組みを差し込んだ後）。局面の許可は MatchViewPolicy の表に従います]
# }
class_name ManagerCommandGate
extends RefCounted

var error: String = ""
var _validator: Callable = Callable()
var _accepted: Array[Dictionary] = []
var _rejected: int = 0


# {
#   責務: [set_validator: #164 の命令の検証を差し込みます（1か所だけで差し替える）]
#   処理: [1: 関数が有効か確かめる; 2: 有効なら差し込む（無効なら外す）]
#   引数: [validator: 引数 (命令の辞書, 局面) を受け取り {ok, error} を返す関数。空の Callable で外せる]
#   戻り値: [void: 差し込み先を変えます]
#   副作用: [以後の submit の検証に使われます]
# }
func set_validator(validator: Callable) -> void:
	_validator = validator if validator.is_valid() else Callable()


# {
#   責務: [submit: 監督の命令を局面の許可と検証で受け付けるか決めます]
#   処理: [1: 命令の種類が既知か確かめる; 2: 局面で許されるか確かめる（許されなければ理由を作る）; 3: 差し込みの検証があれば通す; 4: 受け付けた一覧へ入れる]
#   引数: [command: 命令の辞書（kind は LINEUP・TACTIC・SUBSTITUTION、team は HOME か AWAY、payload は内容）; phase: 今の局面]
#   戻り値: [Dictionary: ok（受け付けたか）・error（拒否の理由。受け付けた時は空）]
#   副作用: [受け付けた時は一覧へ加え、拒否の時は件数を増やします。試合核は変えません]
#   エラー: [未知の命令; 局面で許されない命令（試合中は見るだけ）; 差し込みの検証の拒否]
# }
func submit(command: Dictionary, phase: String) -> Dictionary:
	var kind: String = str(command.get("kind", ""))
	if not MatchViewPolicy.MANAGER_ACTIONS.has(kind):
		return _reject("未知の監督の命令です: " + kind)
	if not MatchViewPolicy.manager_allowed(phase, kind):
		return _reject("この時間は%sできません（試合中は見るだけです）" % _label(kind) if phase == MatchViewPolicy.PLAYING else "この時間は%sできません" % _label(kind))
	if _validator.is_valid():
		var checked: Dictionary = _validator.call(command, phase) as Dictionary
		if not (checked.get("ok", false) as bool):
			return _reject(str(checked.get("error", "命令が検証で拒否されました")))
	_accepted.append(command.duplicate(true))
	error = ""
	return {"ok": true, "error": ""}


# {
#   責務: [accepted_commands: 受け付けた命令の一覧の複製を返します]
#   処理: [1: 一覧を複製して返す]
#   引数: []
#   戻り値: [Array[Dictionary]: 受け付けた命令（受付順）]
# }
func accepted_commands() -> Array[Dictionary]:
	return _accepted.duplicate(true)


# {
#   責務: [rejected_count: 拒否した命令の件数を返します]
#   処理: [1: 件数を返す]
#   引数: []
#   戻り値: [int: 拒否の件数]
# }
func rejected_count() -> int:
	return _rejected


# {
#   責務: [_reject: 拒否の理由を残して失敗の結果を返します]
#   処理: [1: 拒否の件数を増やす; 2: 理由を残す; 3: ok=false の辞書を返す]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・error]
#   副作用: [拒否の件数と error を変えます]
# }
func _reject(message: String) -> Dictionary:
	_rejected += 1
	error = message
	return {"ok": false, "error": message}


# {
#   責務: [_label: 命令の種類の日本語の名前を返します]
#   処理: [1: 種類ごとに名前を返す]
#   引数: [kind: 命令の種類]
#   戻り値: [String: 日本語の名前]
# }
static func _label(kind: String) -> String:
	match kind:
		MatchViewPolicy.LINEUP:
			return "メンバーを変えること"
		MatchViewPolicy.TACTIC:
			return "戦術を変えること"
		MatchViewPolicy.SUBSTITUTION:
			return "交代すること"
	return kind
