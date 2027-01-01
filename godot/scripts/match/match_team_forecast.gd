class_name MatchTeamForecast
extends RefCounted
# {
#   責務: [MatchTeamForecast: 試合開始前のチーム評価（攻撃・守備・GK・支配・持久・知性・監督・控え）を、Pythonのprediction_systemのevaluate_teamと同じ式で求めます]
#   補足: [能力は疲労と会場の補正を掛けた実効値を使います。乱数を使わず、選手やチームの状態を書き換えません。GKが居ないチームは評価できないため、valid=falseで返します（Pythonは例外になる）]
# }

const ATTACK_WEIGHTS: Dictionary = {"FW": 1.45, "MF": 1.00, "DF": 0.42, "GK": 0.05}
const DEFENSE_WEIGHTS: Dictionary = {"FW": 0.24, "MF": 0.76, "DF": 1.38, "GK": 0.05}
const CONTROL_WEIGHTS: Dictionary = {"FW": 0.72, "MF": 1.34, "DF": 0.82, "GK": 0.20}
const BENCH_KEYS: Array[String] = ["ShotAccuracy", "PassingTechnique", "PassInterception", "DashSpeed", "MaxStamina", "MistakeAvoidance", "Intelligence"]


# {
#   責務: [evaluate: チームの試合前評価を辞書で返します]
#   処理: [1: 退場していない選手とGKを分ける; 2: 攻撃・守備・支配を役割の重みで平均する; 3: GKと持久・知性を求める; 4: 欠けた線の補正と監督・控えを足す]
#   引数: [team: 試合開始後のチーム状態]
#   戻り値: [Dictionary: valid（評価できたか）・attack・defense・keeper・control・endurance・intelligence・manager・bench]
# }
static func evaluate(team: TeamState) -> Dictionary:
	var keeper: PlayerState = _keeper_of(team)
	if keeper == null:
		return {"valid": false}
	var active: Array[PlayerState] = []
	var outfield: Array[PlayerState] = []
	for player: PlayerState in team.players:
		if player.sent_off:
			continue
		active.append(player)
		if role_of(player) != "GK":
			outfield.append(player)
	var attack: float = _weighted(outfield, ATTACK_WEIGHTS, "attack")
	var defense: float = _weighted(outfield, DEFENSE_WEIGHTS, "defense")
	var control: float = _weighted(outfield, CONTROL_WEIGHTS, "control")
	var keeper_strength: float = _keeper_strength(keeper)
	var endurance: float = _endurance_mean(active)
	var intelligence: float = _intelligence_mean(active)
	var counts: Dictionary = {"FW": 0, "MF": 0, "DF": 0}
	for player: PlayerState in outfield:
		var role: String = role_of(player)
		if counts.has(role):
			counts[role] = (counts[role] as int) + 1
	# 線が丸ごと欠けた場合の補正（Pythonの同じ式と同じ順）。
	if (counts["MF"] as int) == 0:
		control *= 0.87
		attack *= 0.94
	if (counts["DF"] as int) == 0:
		defense *= 0.76
	if (counts["FW"] as int) == 0:
		attack *= 0.84
	var manager: float = _manager_value(team)
	return {
		"valid": true,
		"attack": clampf(attack, 0.0, 1.0), "defense": clampf(defense, 0.0, 1.0),
		"keeper": clampf(keeper_strength, 0.0, 1.0), "control": clampf(control, 0.0, 1.0),
		"endurance": clampf(endurance, 0.0, 1.0), "intelligence": clampf(intelligence, 0.0, 1.0),
		"manager": manager, "bench": _bench_strength(team),
	}


# {
#   責務: [role_of: 選手の守備位置（GK・DF・MF・FW）を返します]
#   処理: [1: 配置の先頭の記号を読む]
#   引数: [player: 選手状態]
#   戻り値: [String: 役割の記号]
# }
static func role_of(player: PlayerState) -> String:
	return str((player.definition.slot as Array)[0])


# {
#   責務: [_keeper_of: チームで最初のGK（退場者を含む）を返します]
#   処理: [1: 選手を順に調べ、最初のGKを返す; 2: 無ければnull]
#   引数: [team: チーム状態]
#   戻り値: [PlayerState: GK。無ければnull]
# }
static func _keeper_of(team: TeamState) -> PlayerState:
	for player: PlayerState in team.players:
		if role_of(player) == "GK":
			return player
	return null


# {
#   責務: [_weighted: 役割の重みつき平均を、Pythonの_weightedと同じく既定値0.5で返します]
#   処理: [1: 各選手の値と役割の重み（未知は0.7か0.8）を掛けて足す; 2: 重みの合計が0なら0.5]
#   引数: [players: 対象の選手; weights: 役割の重み; kind: 評価の種類]
#   戻り値: [float: 重みつき平均]
# }
static func _weighted(players: Array[PlayerState], weights: Dictionary, kind: String) -> float:
	var total_weight: float = 0.0
	var total: float = 0.0
	for player: PlayerState in players:
		var weight: float = weights.get(role_of(player), 0.8 if kind == "control" else 0.7) as float
		total_weight += weight
		total += _player_value(player, kind) * weight
	return total / total_weight if total_weight > 0.0 else 0.5


# {
#   責務: [_player_value: 選手一人の攻撃・守備・支配の値を、Pythonの式と同じ重みで求めます]
#   処理: [1: 種類に応じた能力の重みつき和を返す]
#   引数: [player: 選手状態; kind: attack・defense・control]
#   戻り値: [float: 実効能力の重みつき和]
# }
static func _player_value(player: PlayerState, kind: String) -> float:
	if kind == "attack":
		return (_e(player, "ShootingTechnique") * 0.25 + _e(player, "ShotAccuracy") * 0.20
			+ _e(player, "ShotPower") * 0.13 + _e(player, "DribbleTechnique") * 0.15
			+ _eb(player, "goal_poaching") * 0.15 + _e(player, "DashSpeed") * 0.12)
	if kind == "defense":
		return (_e(player, "StealTechnique") * 0.23 + _e(player, "PassInterception") * 0.20
			+ _eb(player, "shot_blocking") * 0.17 + _eb(player, "man_marking") * 0.12
			+ _eb(player, "zone_marking") * 0.10 + _e(player, "CollisionPhysical") * 0.10
			+ _e(player, "SafePlay") * 0.08)
	return (_e(player, "PassingTechnique") * 0.27 + _e(player, "PassAccuracy") * 0.24
		+ _e(player, "PassPower") * 0.10 + _e(player, "TrapTechnique") * 0.15
		+ _e(player, "MistakeAvoidance") * 0.14 + _eb(player, "support") * 0.10)


# {
#   責務: [_keeper_strength: GKの強さを、Pythonの式と同じ重みで求めます]
#   処理: [1: 能力の重みつき和と、知性の実効値の和を返す]
#   引数: [keeper: GKの選手状態]
#   戻り値: [float: GKの強さ]
# }
static func _keeper_strength(keeper: PlayerState) -> float:
	return (_e(keeper, "GoalStopping") * 0.38 + _e(keeper, "JumpJudgment") * 0.17
		+ _e(keeper, "JumpAccuracy") * 0.13 + _e(keeper, "JumpHeight") * 0.10
		+ _e(keeper, "MistakeAvoidance") * 0.12 + PlayerBodySystem.effective_intelligence(keeper) * 0.10)


# {
#   責務: [_endurance_mean: 退場していない選手の持久の平均を返します]
#   処理: [1: 最大スタミナ・スタミナ管理・疲労耐性の重みつき和を選手ごとに求める; 2: 平均する（0は0.5）]
#   引数: [active: 退場していない選手]
#   戻り値: [float: 平均]
# }
static func _endurance_mean(active: Array[PlayerState]) -> float:
	var values: Array[float] = []
	for player: PlayerState in active:
		values.append(_e(player, "MaxStamina") * 0.52 + _e(player, "StaminaManagement") * 0.28 + _e(player, "FatigueResistance") * 0.20)
	return _mean(values, 0.5)


# {
#   責務: [_intelligence_mean: 退場していない選手の実効知性の平均を返します]
#   処理: [1: 選手ごとに会場補正だけ掛けた知性を集める; 2: 平均する（0は0.5）]
#   引数: [active: 退場していない選手]
#   戻り値: [float: 平均]
# }
static func _intelligence_mean(active: Array[PlayerState]) -> float:
	var values: Array[float] = []
	for player: PlayerState in active:
		values.append(PlayerBodySystem.effective_intelligence(player))
	return _mean(values, 0.5)


# {
#   責務: [_manager_value: 監督の寄与を、名前がある時だけ求めます]
#   処理: [1: 名前が空白だけなら0; 2: 知性と戦術の積極性のずれを引く; 3: 控えがあれば交代の積極性を足す]
#   引数: [team: チーム状態]
#   戻り値: [float: 監督の寄与]
# }
static func _manager_value(team: TeamState) -> float:
	var profile: ManagerProfile = ManagerProfile.from_team(team)
	if not profile.is_active():
		return 0.0
	var overreaction: float = absf(profile.tactic_aggression - 0.43) * 0.035
	var value: float = 0.018 + profile.intelligence * 0.072 - overreaction
	if not team.bench.is_empty():
		value += profile.substitution_aggression * 0.018
	return value


# {
#   責務: [_bench_strength: 控えの上位3人の平均能力を返します]
#   処理: [1: 控えごとに記録の能力の平均を求める; 2: 大きい順に上位3件の平均を取る（控えなしは0）]
#   引数: [team: チーム状態]
#   戻り値: [float: 控えの強さ]
# }
static func _bench_strength(team: TeamState) -> float:
	if team.bench.is_empty():
		return 0.0
	var fallback: float = (TeamContract.values()["scale"] as Dictionary)["player_default"] as float
	var ratings: Array[float] = []
	for record: Variant in team.bench:
		var raw: Dictionary = (record as Dictionary).get("raw", {}) as Dictionary
		var values: Array[float] = []
		for key: String in BENCH_KEYS:
			values.append(StatScale.normalize(raw.get(key, raw.get("Kick", fallback)), fallback))
		ratings.append(_mean(values, 0.5))
	ratings.sort()
	ratings.reverse()
	var top: Array[float] = []
	for index: int in mini(3, ratings.size()):
		top.append(ratings[index])
	return _mean(top, 0.0)


# {
#   責務: [_mean: 平均を返します]
#   処理: [1: 空なら既定値を返す; 2: 合計を個数で割る]
#   引数: [values: 値の一覧; fallback: 空の時の値]
#   戻り値: [float: 平均]
# }
static func _mean(values: Array[float], fallback: float) -> float:
	if values.is_empty():
		return fallback
	var total: float = 0.0
	for value: float in values:
		total += value
	return total / float(values.size())


# {
#   責務: [_e: 能力を疲労と会場の補正を掛けた実効値にします]
#   処理: [1: 選手の正規化能力を読む; 2: 実効能力へ変換する]
#   引数: [player: 選手状態; key: 能力名]
#   戻り値: [float: 実効能力]
# }
static func _e(player: PlayerState, key: String) -> float:
	return PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats[key] as float))  # 展開: stat


# {
#   責務: [_eb: 行動傾向を実効値にします]
#   処理: [1: 行動傾向を求める; 2: 疲労と会場の補正を掛ける]
#   引数: [player: 選手状態; behavior_name: 行動傾向名]
#   戻り値: [float: 実効の行動傾向]
# }
static func _eb(player: PlayerState, behavior_name: String) -> float:
	return PlayerBodySystem.effective_stat(player, PlayerBodySystem.behavior(player, behavior_name))
