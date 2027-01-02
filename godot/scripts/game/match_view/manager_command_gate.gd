# {
#   責務: [ManagerCommandGate: 監督の命令（メンバー・戦術・交代）の「いつ何が許されるか」を試合の局面から判定して受け付け（予約）、#164 の命令の仕組みへ引き渡す窓口です]
#   フィールド: [_phase_source: 今の局面を返す関数（試合の状態から読む。呼び出し側は局面を渡せない）; _validator: #164 の検証を差し込む関数（無ければ局面の許可だけ）; _accepted: 受け付けた命令（予約）の一覧; _handed: 引き渡し済みの件数; _rejected: 拒否の件数; error: 最後の拒否の理由]
#   補足: [受け付けた命令は試合核へはまだ適用しません（適用と検証の判定は #164 の担当。引き渡しは take_handover で受け取ります）。局面の許可は MatchViewPolicy の表に従います]
# }
class_name ManagerCommandGate
extends RefCounted

var error: String = ""
var _phase_source: Callable = Callable()
var _validator: Callable = Callable()
var _accepted: Array[Dictionary] = []
var _handed: int = 0
var _rejected: int = 0


# {
#   責務: [bind_phase: 局面の取得元を結びます（試合の状態から局面を返す関数。呼び出し側は局面を渡さない）]
#   処理: [1: 関数が有効か確かめる; 2: 有効なら保持する（無効なら外す）]
#   引数: [source: 引数なしで今の局面の文字列を返す関数。空の Callable で外せる]
#   戻り値: [void: 取得元を変えます]
#   副作用: [以後の submit は、この取得元の局面で判定します]
# }
func bind_phase(source: Callable) -> void:
	_phase_source = source if source.is_valid() else Callable()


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
#   責務: [submit: 監督の命令を、試合の今の局面で許されるかを判定して予約として受け付けます]
#   処理: [1: 局面の取得元が無ければ拒否; 2: 命令の種類が既知か確かめる; 3: 今の局面で許されるか確かめる; 4: 差し込みの検証があれば通す; 5: 受け付けて予約に加える]
#   引数: [command: 命令の辞書（kind は LINEUP・TACTIC・SUBSTITUTION、team は HOME か AWAY、payload は内容）]
#   戻り値: [Dictionary: ok（受け付けたか）・error（拒否の理由。受け付けた時は空）・phase（判定に使った局面）]
#   副作用: [受け付けた時は予約の一覧へ加え、拒否の時は件数を増やします。試合核は変えません]
#   エラー: [局面の取得元が無い; 未知の命令; 局面で許されない命令（試合中のメンバー・戦術など）; 差し込みの検証の拒否]
# }
func submit(command: Dictionary) -> Dictionary:
	if not _phase_source.is_valid():
		return _reject("命令の窓が試合に結ばれていません", "")
	var phase: String = str(_phase_source.call())
	var kind: String = str(command.get("kind", ""))
	if not MatchViewPolicy.MANAGER_ACTIONS.has(kind):
		return _reject("未知の監督の命令です: " + kind, phase)
	if not MatchViewPolicy.manager_allowed(phase, kind):
		var reason: String = "試合中はメンバーと戦術を変えられません。交代は予約できます" if phase == MatchViewPolicy.PLAYING else "この時間は%sできません" % _label(kind)
		if phase == MatchViewPolicy.PRE_MATCH and kind == MatchViewPolicy.SUBSTITUTION:
			reason = "試合前はメンバーの変更で選び直してください（交代は試合の中断で行います）"
		return _reject(reason, phase)
	if _validator.is_valid():
		var checked: Dictionary = _validator.call(command, phase) as Dictionary
		if not (checked.get("ok", false) as bool):
			return _reject(str(checked.get("error", "命令が検証で拒否されました")), phase)
	_accepted.append(command.duplicate(true))
	error = ""
	return {"ok": true, "error": "", "phase": phase}


# {
#   責務: [take_handover: まだ引き渡していない予約の命令を、受付順に取り出して引き渡し済みにします（#164 の適用へ渡す入口）]
#   処理: [1: 引き渡し済みの件数より後の予約を複製して返す; 2: 引き渡し済みの件数を予約の数まで進める]
#   引数: []
#   戻り値: [Array[Dictionary]: 今回引き渡す命令（受付順）]
#   副作用: [引き渡し済みの件数を進めます（次の窓で同じ命令を二度渡さない）]
# }
func take_handover() -> Array[Dictionary]:
	var pending: Array[Dictionary] = []
	for index: int in range(_handed, _accepted.size()):
		pending.append(_accepted[index].duplicate(true))
	_handed = _accepted.size()
	return pending


# {
#   責務: [pending_commands: まだ #164 へ引き渡していない予約（取り消せるもの）の一覧の複製を返します]
#   処理: [1: 引き渡し済みの件数より後ろを複製して返す]
#   引数: []
#   戻り値: [Array[Dictionary]: 未引き渡しの予約（受付順。添字は cancel_pending に使う）]
# }
func pending_commands() -> Array[Dictionary]:
	var pending: Array[Dictionary] = []
	for index: int in range(_handed, _accepted.size()):
		pending.append(_accepted[index].duplicate(true))
	return pending


# {
#   責務: [cancel_pending: 未引き渡しの予約を1件取り消します（引き渡し後の命令は取り消せません）]
#   処理: [1: 添字が未引き渡しの範囲か確かめる; 2: その予約を一覧から外す]
#   引数: [index: pending_commands が返した一覧の添字]
#   戻り値: [bool: 取り消せたら真。範囲外や引き渡し済みなら偽]
#   副作用: [予約の一覧を変えます（試合核は変えません）]
# }
func cancel_pending(index: int) -> bool:
	var position: int = _handed + index
	if index < 0 or position >= _accepted.size():
		error = "取り消せる予約がありません"
		return false
	_accepted.remove_at(position)
	error = ""
	return true


# {
#   責務: [accepted_commands: 受け付けた命令（予約）の一覧の複製を返します]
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
#   引数: [message: 利用者へ示す理由; phase: 判定に使った局面]
#   戻り値: [Dictionary: ok=false・error・phase]
#   副作用: [拒否の件数と error を変えます]
# }
func _reject(message: String, phase: String) -> Dictionary:
	_rejected += 1
	error = message
	return {"ok": false, "error": message, "phase": phase}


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
