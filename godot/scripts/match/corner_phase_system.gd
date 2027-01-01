# {
#   責務: [CornerPhaseSystem: コーナー局面の攻守の人数決定・選手の選抜・目標位置の割当て・残り秒の進行・反撃先の選択を行います]
#   補足: [Pythonのclear_corner_context・centered_offsets・arrange_corner_players・choose_corner_counter_target・updateのコーナー残り秒の減算と同じ式と乱数消費順です。configure_set_piece_positions・move_set_piece_players・start_set_piece・コーナーキックの実行は未移行です（#129）]
# }
class_name CornerPhaseSystem
extends RefCounted
## Corner phase generation ported from Match (#128).

const ATTACK_NUMBERS: Dictionary = {"ULTRA_ATTACK": 6, "ATTACK": 5, "BALANCE": 4, "DEFEND": 3, "ULTRA_DEFEND": 2}
const DEFEND_NUMBERS: Dictionary = {"ULTRA_ATTACK": 5, "ATTACK": 6, "BALANCE": 7, "DEFEND": 8, "ULTRA_DEFEND": 9}
const ATTACK_ROLE_RANK: Dictionary = {"FW": 0, "MF": 1, "DF": 2}
const DEFEND_ROLE_RANK: Dictionary = {"DF": 0, "MF": 1, "FW": 2}


# {
#   責務: [clear_corner_context: コーナー状態を空に戻します]
#   処理: [1: 攻守のチーム・選手群・残り秒を初期値にする]
#   引数: [state: 試合状態]
#   戻り値: [void]
#   副作用: [state.cornerを置き換えます。目標位置の表（set_piece_targets）は変更しません]
# }
static func clear_corner_context(state: MatchState) -> void:
	state.corner = {"attacking": null, "defending": null, "attackers": [] as Array[PlayerState],
		"defenders": [] as Array[PlayerState], "counter_players": [] as Array[PlayerState], "phase_timer": 0.0}


# {
#   責務: [centered_offsets: 中央を0として等間隔に並べた位置のずれを返します]
#   処理: [1: (番号 - (人数-1)/2) * 間隔 を人数分作る]
#   引数: [amount: 人数; spacing: 間隔]
#   戻り値: [Array[float]: 中央揃えのずれ]
# }
static func centered_offsets(amount: int, spacing: float) -> Array[float]:
	var result: Array[float] = []
	for index: int in amount:
		result.append((float(index) - float(amount - 1) / 2.0) * spacing)
	return result


# {
#   責務: [_sorted_stable: 複数項目の鍵の昇順で選手を安定に並べ替えます]
#   処理: [1: 鍵を辞書順に比較する挿入ソートで、同順位は元の順序を保つ（Pythonのsortと同じ）]
#   引数: [players: 並べ替える選手; keys: 選手ごとの鍵（identityから鍵の配列）]
#   戻り値: [Array[PlayerState]: 新しい並び]
# }
static func _sorted_stable(players: Array[PlayerState], keys: Dictionary) -> Array[PlayerState]:
	var result: Array[PlayerState] = []
	for player: PlayerState in players:
		var position: int = result.size()
		# 同順位は後ろへ置くため、厳密に小さい間だけ前へ進める。
		while position > 0 and _key_less(keys[player.identity] as Array, keys[result[position - 1].identity] as Array):
			position -= 1
		result.insert(position, player)
	return result


# {
#   責務: [_key_less: 二つの鍵が辞書順で厳密に小さいかを返します]
#   処理: [1: 先頭から比べ最初に異なる項目で判定する]
#   引数: [left: 左の鍵; right: 右の鍵]
#   戻り値: [bool: leftがrightより小さければtrue]
# }
static func _key_less(left: Array, right: Array) -> bool:
	for index: int in left.size():
		var a: float = left[index] as float
		var b: float = right[index] as float
		if a < b:
			return true
		if a > b:
			return false
	return false


# {
#   責務: [_assign: 選手の目標位置を表へ設定します]
#   処理: [1: 識別名をキーに座標を置き換える]
#   引数: [state: 試合状態; player: 選手; x: 目標x; y: 目標y]
#   戻り値: [void]
# }
static func _assign(state: MatchState, player: PlayerState, x: float, y: float) -> void:
	var point: SimulationCoordinate = SimulationCoordinate.new()
	point.set_values(x, y)
	state.set_piece_targets[player.identity] = point


# {
#   責務: [arrange_corner_players: コーナーの攻守の人数を決め、選手を選んで目標位置を割り当てます]
#   処理: [1: 戦術から攻守の人数を決める（RANDOMは乱数）; 2: 攻撃はFW・MF・DFの順と空中戦能力で、守備はDF・MF・FWの順と守備能力で並べる; 3: 守備は一人を箱の外の反撃要員に残す; 4: 攻撃・守備・GK・反撃要員・攻撃側の残りの目標位置を設定]
#   引数: [state: 試合状態; attacking: 攻撃側; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [state.cornerとstate.set_piece_targetsを更新し、RANDOM戦術ごとに乱数を1回（攻撃、守備の順）消費します。キッカー（restart["taker"]）は攻撃候補から外します]
# }
static func arrange_corner_players(state: MatchState, attacking: TeamState, rng: Object) -> void:
	var defending: TeamState = state.away if attacking == state.home else state.home
	var attack_amount: int = (rng.call("randint", 2, 6) as int) if attacking.tactic == "RANDOM" else (ATTACK_NUMBERS.get(attacking.tactic, 4) as int)
	var defend_amount: int = (rng.call("randint", 5, 9) as int) if defending.tactic == "RANDOM" else (DEFEND_NUMBERS.get(defending.tactic, 7) as int)
	var taker: Variant = state.restart.get("taker")
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	var right: float = left + (field[2] as float)
	var bottom: float = top + (field[3] as float)
	var center_x: float = left + floorf((field[2] as float) / 2.0)
	var center_y: float = top + floorf((field[3] as float) / 2.0)

	var attack_pool: Array[PlayerState] = []
	for player: PlayerState in attacking.players:
		if player != taker and not PassDecisionSystem.is_keeper(player) and not player.sent_off:
			attack_pool.append(player)
	var attack_keys: Dictionary = {}
	for player: PlayerState in attack_pool:
		var heading: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["HeadingJudgment"] as float))
		var jump: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["JumpHeight"] as float))
		attack_keys[player.identity] = [float(ATTACK_ROLE_RANK.get((player.definition.slot as Array)[0], 3) as int), -(heading + jump),
			-PlayerBodySystem.behavior(player, "goal_poaching")]
	var attack_candidates: Array[PlayerState] = _sorted_stable(attack_pool, attack_keys)
	attack_amount = mini(attack_amount, attack_candidates.size())
	var attackers: Array[PlayerState] = []
	attackers.assign(attack_candidates.slice(0, attack_amount))

	var defend_pool: Array[PlayerState] = []
	for player: PlayerState in defending.players:
		if not PassDecisionSystem.is_keeper(player) and not player.sent_off:
			defend_pool.append(player)
	var defend_keys: Dictionary = {}
	for player: PlayerState in defend_pool:
		var heading: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["HeadingJudgment"] as float))
		defend_keys[player.identity] = [float(DEFEND_ROLE_RANK.get((player.definition.slot as Array)[0], 3) as int),
			-(PlayerBodySystem.behavior(player, "shot_blocking") + heading), -PlayerBodySystem.behavior(player, "interception")]
	var defend_candidates: Array[PlayerState] = _sorted_stable(defend_pool, defend_keys)
	# 二人以上いれば一人は箱の外へ残し、反撃の出口にする。
	var maximum_box_defenders: int = maxi(0, defend_candidates.size() - (1 if defend_candidates.size() > 1 else 0))
	defend_amount = mini(defend_amount, maximum_box_defenders)
	var defenders: Array[PlayerState] = []
	defenders.assign(defend_candidates.slice(0, defend_amount))
	var counter_players: Array[PlayerState] = []
	counter_players.assign(defend_candidates.slice(defend_amount))
	state.corner = {"attacking": attacking, "defending": defending, "attackers": attackers, "defenders": defenders,
		"counter_players": counter_players, "phase_timer": 0.0}

	var goal_x: float = right if attacking.direction == 1 else left
	var attack_offsets: Array[float] = centered_offsets(attackers.size(), 43.0)
	for index: int in attackers.size():
		_assign(state, attackers[index], goal_x - attacking.direction * (58.0 + float(index % 3) * 38.0),
			clampf(center_y + attack_offsets[index], top + 36.0, bottom - 36.0))
	var defend_offsets: Array[float] = centered_offsets(defenders.size(), 34.0)
	for index: int in defenders.size():
		_assign(state, defenders[index], goal_x - attacking.direction * (34.0 + float(index % 3) * 42.0),
			clampf(center_y + defend_offsets[index], top + 34.0, bottom - 34.0))
	for keeper: PlayerState in defending.players:
		if PassDecisionSystem.is_keeper(keeper):
			if not keeper.sent_off:
				_assign(state, keeper, goal_x - attacking.direction * 18.0, center_y)
			break
	# 速攻役とパスの出口は中盤に残し、左右へ広げる。
	var counter_offsets: Array[float] = centered_offsets(counter_players.size(), 126.0)
	for index: int in counter_players.size():
		_assign(state, counter_players[index], center_x + defending.direction * (72.0 + float(index % 2) * 54.0),
			clampf(center_y + counter_offsets[index], top + 100.0, bottom - 100.0))
	# 攻撃側の選ばれなかった選手も中盤に残し、箱に全員が入らないようにする。
	var attacking_safety: Array[PlayerState] = []
	for player: PlayerState in attack_candidates:
		if not attackers.has(player):
			attacking_safety.append(player)
	var safety_offsets: Array[float] = centered_offsets(attacking_safety.size(), 112.0)
	for index: int in attacking_safety.size():
		_assign(state, attacking_safety[index], center_x - attacking.direction * (82.0 + float(index % 2) * 48.0),
			clampf(center_y + safety_offsets[index], top + 90.0, bottom - 90.0))


# {
#   責務: [choose_corner_counter_target: コーナー状態から守備側のクリアの反撃先を選びます]
#   処理: [1: state.cornerの反撃要員・残り秒・守備側を取り出す; 2: 既存のPassDecisionSystem.choose_corner_counter_targetへ渡す（式と乱数順はPythonと同じ）]
#   引数: [state: 試合状態; owner: 蹴る選手; rng: 試合専用乱数]
#   戻り値: [PlayerState: 受け手。なければnull]
#   副作用: [乱数を判定で1回、候補ごとに1回消費します]
# }
static func choose_corner_counter_target(state: MatchState, owner: PlayerState, rng: Object) -> PlayerState:
	var corner: Dictionary = state.corner
	var defending: TeamState = corner["defending"] as TeamState
	var counter_players: Array[PlayerState] = []
	counter_players.assign(corner["counter_players"] as Array)
	return PassDecisionSystem.choose_corner_counter_target(state, owner, counter_players, corner["phase_timer"] as float,
		defending.side if defending != null else "", rng)


# {
#   責務: [tick_corner_phase: コーナー局面の残り秒を刻みごとに減らし、尽きたら状態を空にします]
#   処理: [1: 残り秒が正なら dt を引いて0未満にしない; 2: 0以下になれば clear_corner_context を呼ぶ]
#   引数: [state: 試合状態; dt: 経過秒]
#   戻り値: [void]
#   副作用: [state.corner.phase_timerを更新し、尽きるとstate.cornerを空にします]
# }
static func tick_corner_phase(state: MatchState, dt: float) -> void:
	var timer: float = state.corner["phase_timer"] as float
	if timer > 0.0:
		timer = maxf(0.0, timer - dt)
		state.corner["phase_timer"] = timer
		if timer <= 0.0:
			clear_corner_context(state)
