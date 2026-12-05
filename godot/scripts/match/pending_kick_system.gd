# {
#   責務: [PendingKickSystem: キックのモーション開始から接触時点までの予約を管理します]
#   補足: [Pythonのbegin_kick・cancel_pending_kick・update_pending_kickと同じ順序です。接触時点に達した予約は呼出側へ返し、弾道の解放（パス・シュート・クリア・GKパント）は後続の単位が担当します。オフサイド判定は差し込み口で受けます]
# }
class_name PendingKickSystem
extends RefCounted
## Deferred ball contact created by a kick animation (#127).

const PASS_COMMANDS: Array = ["PASS", "THROUGH_PASS", "CROSS"]


# {
#   責務: [begin: キックの予約を開始します]
#   処理: [1: 予約済みか、保持者でなければ拒否; 2: 目標点を決め; 3: 行動を強制発行して移動を止め; 4: スタミナを消費してモーションを開始; 5: 予約を記録し; 6: ボール速度を止めて判断待ちを接触時間にする]
#   引数: [state: 試合状態; owner: 蹴る選手; command: キックのコマンド名; target_player: 目標の選手（なければnull）; target_point: 目標点[x,y]（nullなら目標選手か自分の位置）; set_piece_skill: セットプレー技術; display_command: 表示用の行動名（空なら同じ）]
#   戻り値: [bool: 開始したらtrue]
#   副作用: [選手の行動・スタミナ・モーションと、試合状態のpending_kickとボール速度と判断待ちを更新します]
# }
static func begin(state: MatchState, owner: PlayerState, command: String, target_player: PlayerState = null, target_point: Variant = null,
		set_piece_skill: float = 0.0, display_command: String = "") -> bool:
	if not state.pending_kick.is_empty() or state.ball.owner != owner:
		return false
	var point: Array
	if target_point != null:
		point = target_point as Array
	elif target_player != null:
		point = [target_player.position.x, target_player.position.y]
	else:
		point = [owner.position.x, owner.position.y]
	PlayerBodySystem.issue_action(owner, command if display_command.is_empty() else display_command, point, -1.0, true)
	PlayerBodySystem.set_movement(owner, "IDLE")
	PlayerBodySystem.spend_stamina(owner, command)
	PlayerBodySystem.start_kick_motion(owner)
	state.pending_kick = {"player": owner.identity, "command": command, "target_player": null if target_player == null else target_player.identity,
		"set_piece_skill": set_piece_skill, "target_point": point.duplicate()}
	state.ball.velocity.set_values(0, 0, state.ball.velocity.z)
	state.decision_timer = PlayerBodySystem.kick_contact_time(owner)
	return true


# {
#   責務: [cancel: 予約を取り消して蹴る選手のモーションを中断します]
#   処理: [1: 予約があれば選手のモーションを中断し; 2: 予約を消す]
#   引数: [state: 試合状態; players: 選手IDから選手への対応]
#   戻り値: [void]
# }
static func cancel(state: MatchState, players: Dictionary) -> void:
	if state.pending_kick.is_empty():
		return
	PlayerBodySystem.cancel_kick_motion(players[state.pending_kick["player"]] as PlayerState)
	state.pending_kick.clear()


# {
#   責務: [update: 予約を一刻み進め、接触時点に達したら予約を返します]
#   処理: [1: 予約がなければ空; 2: 保持者が変わっていたら取り消して空; 3: モーションを進め; 4: 接触前なら空; 5: 予約を消してモーションを終え; 6: パスでオフサイドなら再開のみ記録して空; 7: それ以外は予約の内容を返す]
#   引数: [state: 試合状態; players: 選手IDから選手への対応; dt: 経過秒; is_offside: パスのオフサイドを判定する呼出（蹴る選手・受け手を受ける。無効なら反則なし）]
#   戻り値: [Dictionary: 空なら何も解放しない。それ以外は{"command","player","target_player","set_piece_skill","target_point","offside"}。offsideがtrueならオフサイド再開を開始する側が処理する]
# }
static func update(state: MatchState, players: Dictionary, dt: float, is_offside: Callable = Callable()) -> Dictionary:
	if state.pending_kick.is_empty():
		return {}
	var pending: Dictionary = state.pending_kick
	var owner: PlayerState = players[pending["player"]] as PlayerState
	if state.ball.owner != owner:
		cancel(state, players)
		return {}
	if not PlayerBodySystem.advance_kick_motion(owner, dt):
		return {}
	var done: Dictionary = pending.duplicate(true)
	state.pending_kick = {}
	PlayerBodySystem.finish_kick_motion(owner)
	done["offside"] = false
	if (done["command"] as String) in PASS_COMMANDS and done["target_player"] != null and is_offside.is_valid():
		done["offside"] = is_offside.call(owner, players[done["target_player"]]) as bool
	return done
