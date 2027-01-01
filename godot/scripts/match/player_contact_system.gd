# {
#   責務: [PlayerContactSystem: 選手同士の接触を解決します。重なりは必ず離し、タックルを実行している接触だけを弾き飛ばしにします]
#   フィールド: [CONTACT_COOLDOWN_SECONDS: 同じ二人の再弾き飛ばし禁止秒]
#   補足: [Pythonのresolve_player_collisionsと同じ順序・乱数消費です。敗者が待機中なら不動の体幹で耐える判定を行い、呼出側が別の判定を渡さない限り既定で行います]
# }
class_name PlayerContactSystem
extends RefCounted
## Player contact resolution ported from Match.resolve_player_collisions (#126).

const CONTACT_COOLDOWN_SECONDS: float = 1.6
const TACKLES: Array = ["TACKLE", "SLIDE_TACKLE"]


# {
#   責務: [pair_key: 二人の選手から順序に依らない接触キーを作ります]
#   処理: [1: IDを並べ替え; 2: 区切って連結]
#   引数: [first: 一人目; second: 二人目]
#   戻り値: [String: 並べ替えた二人のID]
# }
static func pair_key(first: PlayerState, second: PlayerState) -> String:
	return first.identity + "|" + second.identity if first.identity < second.identity else second.identity + "|" + first.identity


# {
#   責務: [is_tackling: 選手がタックルを実行中かを返します]
#   処理: [1: 行動か技のコマンドがタックル系か判定]
#   引数: [player: 選手]
#   戻り値: [bool: タックル中ならtrue]
# }
static func is_tackling(player: PlayerState) -> bool:
	return player.body.action_command in TACKLES or player.body.technique_command in TACKLES


# {
#   責務: [tick_cooldowns: 再接触禁止の残り秒を一刻み減らします]
#   処理: [1: 全キーを減算; 2: 尽きたキーを削除]
#   引数: [state: 試合状態; dt: 経過秒]
#   戻り値: [void]
#   副作用: [knockback_pair_cooldownsを更新します]
# }
static func tick_cooldowns(state: MatchState, dt: float) -> void:
	for key: String in state.knockback_pair_cooldowns.keys():
		var remaining: float = (state.knockback_pair_cooldowns[key] as float) - dt
		if remaining <= 0.0:
			state.knockback_pair_cooldowns.erase(key)
		else:
			state.knockback_pair_cooldowns[key] = remaining


# {
#   責務: [_team_of: 選手の所属チームを返します]
#   処理: [1: IDの接頭辞でHOMEかAWAYを選ぶ]
#   引数: [state: 試合状態; player: 選手]
#   戻り値: [TeamState: 所属チーム]
# }
static func _team_of(state: MatchState, player: PlayerState) -> TeamState:
	return state.home if player.identity.begins_with("HOME:") else state.away


# {
#   責務: [_normalize: 長さが十分でなければ零ベクトルを返す正規化を行います]
#   処理: [1: 二乗長が0.0001未満なら零; 2: それ以外は単位化]
#   引数: [x: 横成分; y: 縦成分]
#   戻り値: [Array: [x, y]]
# }
static func _normalize(x: float, y: float) -> Array:
	var squared: float = x * x + y * y
	if squared < 0.0001:
		return [0.0, 0.0]
	var length: float = sqrt(squared)
	return [x / length, y / length]


# {
#   責務: [_score: 一人の競り合い点を乱数込みで求めます]
#   処理: [1: 保持者だけドリブル身体能力を使い; 2: 実効能力から接触強度を求め; 3: 0.90〜1.10の乱数を掛ける]
#   引数: [state: 試合状態; player: 選手; rng: 試合専用乱数]
#   戻り値: [float: 競り合い点]
#   副作用: [乱数を1回(uniform)消費します]
# }
static func _score(state: MatchState, player: PlayerState, rng: Object) -> float:
	var dribble: float = (player.definition.normalized_stats["DribblePhysical"] as float) if state.ball.owner == player else 0.0
	var speed: float = sqrt(player.velocity.x * player.velocity.x + player.velocity.y * player.velocity.y)
	var base: float = PhysicalRules.collision_strength(
		PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["CollisionPhysical"] as float)),
		PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PhysicalPlayQuality"] as float)),
		speed, PlayerBodySystem.effective_stat(player, dribble))
	return base * (rng.call("uniform", 0.90, 1.10) as float)


# {
#   責務: [resolve: 全選手組の接触を順に解決します]
#   処理: [1: 退場者を除く選手を両チーム順に並べる; 2: 各組を粗判定してから距離判定; 3: 必ず重なりを半分ずつ離す; 4: 同一チームは離すだけ; 5: タックル接触で相対速度18以上かつ未実施なら競り合い点で勝敗を決め、敗者が不動の体幹で耐えなければ弾き飛ばしてボールを解放; 6: 離れた組の実施済み記録を消す]
#   引数: [state: 試合状態; rng: 試合専用乱数; resist_skill: 敗者が技能で耐えるかを返す呼出（敗者・相対速度・乱数を受ける。省略時は不動の体幹の判定を使う）]
#   戻り値: [void]
#   副作用: [選手位置・身体状態・ボール・接触記録・衝突数と乱数を更新します]
# }
static func resolve(state: MatchState, rng: Object, resist_skill: Callable = Callable()) -> void:
	var resist: Callable = resist_skill if resist_skill.is_valid() else Callable(PlayerContactSystem, "resist_with_stable_core").bind(state)
	var rules: Dictionary = MatchProtocol.values()
	var contact_distance: float = (rules["ball_rules"] as Dictionary)["player_contact_distance"] as float
	var field: Array = (rules["kernel"] as Dictionary)["field"] as Array
	var players: Array[PlayerState] = []
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			if not player.sent_off:
				players.append(player)
	var touching: Dictionary = {}
	var count: int = players.size()
	# 選手の位置を倍精度の配列に写し、組の距離の判定は配列から読む（_resolve_pair が動かした後は写し直す）
	var xs: PackedFloat64Array = PackedFloat64Array()
	var ys: PackedFloat64Array = PackedFloat64Array()
	xs.resize(count)
	ys.resize(count)
	for index: int in count:
		xs[index] = players[index].position.x
		ys[index] = players[index].position.y
	for index: int in count:
		for other_index: int in range(index + 1, count):
			var dx: float = xs[other_index] - xs[index]
			var dy: float = ys[other_index] - ys[index]
			if absf(dx) >= contact_distance or absf(dy) >= contact_distance:
				continue
			_resolve_pair(state, rng, resist, players[index], players[other_index], contact_distance, field, touching)
			for k: int in count:
				xs[k] = players[k].position.x
				ys[k] = players[k].position.y
	for key: String in state.knockback_contacts.keys():
		if not touching.has(key):
			state.knockback_contacts.erase(key)


# {
#   責務: [_resolve_pair: 一組の接触を解決します]
#   処理: [1: 距離で判定; 2: 重なりを離す; 3: 敵同士のタックル接触なら弾き飛ばしを判定]
#   引数: [state: 試合状態; rng: 乱数; resist_skill: 耐える技能の呼出; first: 一人目; second: 二人目; contact_distance: 接触距離; field: 競技場の矩形; touching: 現在接触中の組の記録]
#   戻り値: [void]
# }
static func _resolve_pair(state: MatchState, rng: Object, resist_skill: Callable, first: PlayerState, second: PlayerState,
		contact_distance: float, field: Array, touching: Dictionary) -> void:
	var dx: float = second.position.x - first.position.x
	var dy: float = second.position.y - first.position.y
	if absf(dx) >= contact_distance or absf(dy) >= contact_distance:
		return
	var distance: float = sqrt(dx * dx + dy * dy)
	if distance >= contact_distance:
		return
	var key: String = pair_key(first, second)
	touching[key] = true
	var normal: Array = _normalize(dx, dy) if distance > 0.01 else [0.0, 1.0]
	var overlap: float = contact_distance - distance
	first.position.set_values(first.position.x - (normal[0] as float) * overlap * 0.50, first.position.y - (normal[1] as float) * overlap * 0.50, first.position.z)
	second.position.set_values(second.position.x + (normal[0] as float) * overlap * 0.50, second.position.y + (normal[1] as float) * overlap * 0.50, second.position.z)
	if _team_of(state, first) == _team_of(state, second):
		return
	if not (is_tackling(first) or is_tackling(second)) or state.knockback_contacts.has(key) or state.knockback_pair_cooldowns.has(key):
		return
	var relative_x: float = first.velocity.x - second.velocity.x
	var relative_y: float = first.velocity.y - second.velocity.y
	var relative_speed: float = sqrt(relative_x * relative_x + relative_y * relative_y)
	if relative_speed < 18.0:
		return
	var first_score: float = _score(state, first, rng)
	var second_score: float = _score(state, second, rng)
	var first_wins: bool = first_score >= second_score
	var winner: PlayerState = first if first_wins else second
	var loser: PlayerState = second if first_wins else first
	var winner_score: float = first_score if first_wins else second_score
	var loser_score: float = second_score if first_wins else first_score
	if loser.body.skill_command == "IDLE" and resist_skill.is_valid() and (resist_skill.call(loser, relative_speed, rng) as bool):
		state.knockback_contacts[key] = true
		state.knockback_pair_cooldowns[key] = CONTACT_COOLDOWN_SECONDS
		return
	_knock_back(state, key, winner, loser, winner_score, loser_score, relative_speed, field)


# {
#   責務: [resist_with_stable_core: 敗者が待機中なら不動の体幹で弾き飛ばしを耐えるかを決めます]
#   処理: [1: 体の実行力を身体と知性の混合判断で求める; 2: 状況を相対速度から求める; 3: 技能の発動を試み、成功したら耐えたとして返す]
#   引数: [loser: 敗者; relative_speed: 相対速度; rng: 試合専用乱数; state: 試合状態（Callable.bindで末尾に渡すため最後の引数）]
#   戻り値: [bool: 耐えたらtrue]
#   副作用: [技能の状態・スタミナ・集計・乱数を更新します]
# }
static func resist_with_stable_core(loser: PlayerState, relative_speed: float, rng: Object, state: MatchState) -> bool:
	var body_execution: float = IntelligenceRules.blended_judgment(
		PlayerBodySystem.effective_stat(loser, (loser.definition.normalized_stats["CollisionPhysical"] as float)) * 0.65
		+ PlayerBodySystem.effective_stat(loser, (loser.definition.normalized_stats["PhysicalPlayQuality"] as float)) * 0.35,
		PlayerBodySystem.effective_intelligence(loser), 0.72)
	var situation: float = clampf(0.42 + relative_speed / 520.0, 0.42, 0.88)
	return SkillSystem.try_activate(state, loser, "不動の体幹", situation, body_execution, rng, 0.46)


# {
#   責務: [_knock_back: 敗者を弾き飛ばし、ボールを解放して再発防止を記録します]
#   処理: [1: ボールから離れる向きを決め; 2: 弾き飛ばしと位置移動; 3: タックル側なら回収優先を付けて解放; 4: 記録と競技場内への丸め; 5: 衝突数加算]
#   引数: [state: 試合状態; key: 組のキー; winner: 勝者; loser: 敗者; winner_score: 勝者点; loser_score: 敗者点; relative_speed: 相対速度; field: 競技場の矩形]
#   戻り値: [void]
# }
static func _knock_back(state: MatchState, key: String, winner: PlayerState, loser: PlayerState, winner_score: float,
		loser_score: float, relative_speed: float, field: Array) -> void:
	var away_x: float = loser.position.x - state.ball.position.x
	var away_y: float = loser.position.y - state.ball.position.y
	if away_x * away_x + away_y * away_y < 0.01:
		away_x = loser.position.x - winner.position.x
		away_y = loser.position.y - winner.position.y
	var push: Array = _normalize(away_x, away_y)
	var knockback: float = PhysicalRules.collision_knockback(winner_score, loser_score, relative_speed)
	PlayerBodySystem.start_knockback(loser, push[0] as float, push[1] as float, 78.0 + knockback * 3.2)
	var shift: float = minf(13.0, knockback * 0.42)
	loser.position.set_values(loser.position.x + (push[0] as float) * shift, loser.position.y + (push[1] as float) * shift, loser.position.z)
	var recovery: TeamState = _team_of(state, winner) if is_tackling(winner) else null
	BallPossessionSystem.release_knockback(state, loser, push[0] as float, push[1] as float, recovery)
	state.knockback_contacts[key] = true
	state.knockback_pair_cooldowns[key] = CONTACT_COOLDOWN_SECONDS
	for player: PlayerState in [winner, loser]:
		player.position.set_values(clampf(player.position.x, (field[0] as float) + 10.0, (field[0] as float) + (field[2] as float) - 10.0),
			clampf(player.position.y, (field[1] as float) + 10.0, (field[1] as float) + (field[3] as float) - 10.0), player.position.z)
	state.physical_collision_count += 1
