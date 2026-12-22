# {
#   責務: [PendingKickApplySystem: 接触時点に達した予約キックを、コマンドごとの解放処理へ振り分けて適用します]
#   補足: [Pythonのupdate_pending_kickの後半（パス・パント・シュート・クリアの分岐）とstart_offside_free_kickに対応します。予約の進行はPendingKickSystemが担当し、弾道の解放は既存の各解放系を変更せずに呼びます]
# }
class_name PendingKickApplySystem
extends RefCounted
## Applies a due pending kick to the matching release system (#128, #129).


# {
#   責務: [update: 予約キックを一刻み進め、接触時点に達したら解放またはオフサイド再開まで適用します]
#   処理: [1: 選手IDの対応を作る; 2: PendingKickSystem.updateで予約を進めオフサイド判定を差し込む; 3: 解放すべき予約があればapplyで適用する]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [予約・モーション・ボール・選手・集計・通知・再開状態・乱数を更新します]
# }
static func update(state: MatchState, dt: float, rng: ObservedMatchRandom) -> void:
	var players: Dictionary = {}
	for side: TeamState in [state.home, state.away]:
		for player: PlayerState in side.players:
			players[player.identity] = player
	var released: Dictionary = PendingKickSystem.update(state, players, dt, _is_offside.bind(state))
	if released.is_empty():
		return
	apply(state, players, released, rng)


# {
#   責務: [_is_offside: PendingKickSystem.updateへ渡すオフサイド判定です]
#   処理: [1: PassDecisionSystem.is_offside_passへ委ねる（束縛した試合状態は末尾の引数で受ける）]
#   引数: [owner: 蹴る選手; target: 受け手; state: 試合状態]
#   戻り値: [bool: オフサイドならtrue]
#   補足: [ラムダでstateを捕まえると参照が残り終了時に解放されないため、束縛した静的関数にしています]
# }
static func _is_offside(owner: PlayerState, target: PlayerState, state: MatchState) -> bool:
	return PassDecisionSystem.is_offside_pass(state, owner, target)


# {
#   責務: [apply: 接触時点に達した予約を、コマンドごとの解放処理へ振り分けます]
#   処理: [1: パス系は受け手がいればオフサイドなら再開を始めて終了、そうでなければパスを解放; 2: GKパントは受け手がいればパントを解放; 3: シュートはシュートを解放; 4: クリアはクリアを解放]
#   引数: [state: 試合状態; players: 選手IDから選手への対応; released: PendingKickSystem.updateが返した予約; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [各解放処理の副作用、またはオフサイド再開の副作用を起こします]
# }
static func apply(state: MatchState, players: Dictionary, released: Dictionary, rng: ObservedMatchRandom) -> void:
	var command: String = released["command"] as String
	var owner: PlayerState = players[released["player"]] as PlayerState
	var target: PlayerState = null
	if released["target_player"] != null:
		target = players[released["target_player"]] as PlayerState
	var skill: float = released["set_piece_skill"] as float
	if command in PendingKickSystem.PASS_COMMANDS:
		if target == null:
			return
		if released["offside"] as bool:
			start_offside_free_kick(state, owner, target, rng)
			return
		PassReleaseSystem.release(state, owner, target, skill, released["target_point"], PassDecisionSystem.evaluate_pass_route(state, owner, target), rng)
	elif command == "KEEPER_PUNT":
		if target != null:
			KeeperDistributionSystem.release_punt(state, owner, target, rng)
	elif command == "SHOOT":
		ShotReleaseSystem.release(state, owner, skill, rng)
	elif command == "CLEAR":
		ClearReleaseSystem.release(state, owner, target, rng)


# {
#   責務: [start_offside_free_kick: パスのオフサイドで、守備側の間接フリーキックを受け手の位置から始めます]
#   処理: [1: 守備側チームを決め; 2: 受け手の位置でFREE_KICKを開始; 3: 「(受け手名)のオフサイド」を記録; 4: 案内FREE KICKを0.72秒表示]
#   引数: [state: 試合状態; owner: 蹴った選手; target: 受け手; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [start_set_pieceの副作用に加え、イベント記録と案内表示を更新します]
# }
static func start_offside_free_kick(state: MatchState, owner: PlayerState, target: PlayerState, rng: ObservedMatchRandom) -> void:
	var defending: TeamState = state.away if PassDecisionSystem.team_of(state, owner) == state.home else state.home
	var spot: SimulationCoordinate = SimulationCoordinate.new()
	spot.set_values(target.position.x, target.position.y)
	SetPieceSystem.start_set_piece(state, "FREE_KICK", defending, spot, rng)
	state.events.append("%sのオフサイド" % target.definition.name, state.clock)
	state.clock.banner = "FREE KICK"
	state.clock.banner_timer = 0.72
