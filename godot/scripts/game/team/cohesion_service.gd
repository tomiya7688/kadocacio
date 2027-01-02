# {
#   責務: [CohesionService: 連携・戦術理解の式（試合後の更新・週の低下・判断の係数・確認用の要約）を行う純粋な計算の窓口です。保存や試合の入出力は行いません]
#   フィールド: [_rules: 係数（CohesionRules）]
#   補足: [引数の状態（TeamCohesionState と 選手ID→PlayerTacticalFamiliarity の辞書）を直接書き換えます。呼び出し側が作業用の複製を渡し、失敗時は捨てます]
# }
class_name CohesionService
extends RefCounted

const ROLE_KEY_FALLBACK: String = "MF"

var _rules: CohesionRules = null


# {
#   責務: [_init: 係数を受け取って保持します]
#   処理: [1: 係数を保持する]
#   引数: [rules: 検証済みの係数]
#   戻り値: [void: 計算の窓口を作ります]
# }
func _init(rules: CohesionRules) -> void:
	_rules = rules


# {
#   責務: [rules: 保持している係数を返します]
#   処理: [1: 係数を返す]
#   引数: []
#   戻り値: [CohesionRules: 係数]
# }
func rules() -> CohesionRules:
	return _rules


# {
#   責務: [factor: 連携の値（0〜100）から、判断の評価へ掛ける係数を作ります（50で1、0で1−強さ、100で1+強さ）]
#   処理: [1: 値を0〜100に収める; 2: 1 + 強さ × (値−50)/50 を作る; 3: 1−強さ〜1+強さに収める]
#   引数: [value: 連携の値（0〜100）; strength: 判断の強さ（±の幅の割合）]
#   戻り値: [float: 係数（値が50なら厳密に1.0）]
# }
static func factor(value: float, strength: float) -> float:
	if value == 50.0:
		return 1.0
	var clamped: float = clampf(value, 0.0, 100.0)
	return clampf(1.0 + strength * (clamped - 50.0) / 50.0, 1.0 - strength, 1.0 + strength)


# {
#   責務: [minutes_of: 出場の区間（秒）から分数を返します]
#   処理: [1: 終わり−始まりを60で割る; 2: 負なら0]
#   引数: [entry: 入った時刻（秒）; exit: 出た時刻（秒）]
#   戻り値: [float: 分数（0以上）]
# }
static func minutes_of(entry: float, exit: float) -> float:
	return maxf(0.0, exit - entry) / 60.0


# {
#   責務: [pair_value: 二人の組の連携を返します（保存が無ければ、両方が既存なら初期値、新加入が混じるなら新加入の初期値）]
#   処理: [1: 組のキーで保存値を探す; 2: 無ければ両方の既存かで初期値を選ぶ]
#   引数: [club: チーム連携の状態; fams: 選手IDから慣れの記録; a・b: 選手ID]
#   戻り値: [float: 組の値（0〜100）]
# }
func pair_value(club: TeamCohesionState, fams: Dictionary, a: String, b: String) -> float:
	var key: String = TeamCohesionState.pair_key(a, b)
	if club.pair_values.has(key):
		return club.pair_values[key] as float
	var both: bool = _peek(fams, a).established and _peek(fams, b).established
	return _rules.number("pair_value") if both else _rules.number("new_member_pair_value")


# {
#   責務: [tactic_value: 戦術の慣れを返します（保存が無ければ初期値）]
#   処理: [1: 戦術IDで保存値を探す; 2: 無ければ戦術の初期値]
#   引数: [club: チーム連携の状態; tactic_id: 戦術ID（チームデータの tactic の名前）]
#   戻り値: [float: 戦術の慣れ（0〜100）]
# }
func tactic_value(club: TeamCohesionState, tactic_id: String) -> float:
	if club.tactic_values.has(tactic_id):
		return club.tactic_values[tactic_id] as float
	return _rules.number("tactic_value")


# {
#   責務: [record_match: 一試合の出場の区間から、組の値・チームの値・役割とゾーンの慣れ・戦術の慣れを増やします]
#   処理: [1: 出場の一覧を選手IDの昇順に並べる; 2: 先発（入った時刻0）の並びと直近の並びから連携の増分を作る; 3: 同時に出た分数で組の値を増やす; 4: 出た分数で役割・ゾーンの慣れを増やす; 5: 戦術の慣れを一回増やす; 6: 出た選手の週の数を0にし、クラブの試合の無い週を0にする; 7: 全て0〜100に収めて丸める]
#   引数: [club: チーム連携の状態（書き換える）; fams: 選手IDから慣れの記録（書き換える。無い選手は新加入として作る）; appearances: 出場の一覧（player_id・role・zone・entry・exit（秒）を持つ辞書）; tactic_id: 使った戦術ID]
#   戻り値: [Dictionary: team_before・team_after（チームの値）・pairs（増やした組の数）・continuity（先発の継続の割合0〜1）]
#   副作用: [club と fams を書き換えます。乱数は使いません]
#   補足: [同じ出場の一覧なら、渡す順に関係なく同じ結果になります]
# }
func record_match(club: TeamCohesionState, fams: Dictionary, appearances: Array, tactic_id: String) -> Dictionary:
	var list: Array = _sorted_by_id(appearances)
	var full: float = _rules.number("full_match_minutes")
	var before: float = club.team_value
	# 先発（入った時刻が0の選手）の並びを作り、直近の並びと比べます。
	var starters: Array[String] = []
	for item: Variant in list:
		var row: Dictionary = item as Dictionary
		# 入った時刻が0以下で、出場の区間があれば先発として数えます。
		if (row["entry"] as float) <= 0.0 and (row["exit"] as float) > (row["entry"] as float):
			starters.append(str(row["player_id"]))
	var signature: String = ",".join(starters)
	var continuity: float = 0.0
	if not starters.is_empty() and not club.last_lineup_signature.is_empty():
		var previous: Array = club.last_lineup_signature.split(",")
		var shared: int = 0
		for player_id: String in starters:
			shared += 1 if previous.has(player_id) else 0
		continuity = float(shared) / float(maxi(1, starters.size()))
	var team_gain: float = _rules.number("team_gain_per_match") * continuity
	if not starters.is_empty() and signature == club.last_lineup_signature:
		team_gain += _rules.number("continuity_bonus")
	club.team_value = TeamCohesionState.quantize(clampf(club.team_value + team_gain, _min(), _max()))
	# 同時に出た分数で、組の値を増やします（二人とも出た時間の分だけ）。
	var pairs_changed: int = 0
	for index: int in list.size():
		for other: int in range(index + 1, list.size()):
			var first: Dictionary = list[index] as Dictionary
			var second: Dictionary = list[other] as Dictionary
			var overlap: float = maxf(0.0, minf(second["exit"] as float, first["exit"] as float) - maxf(second["entry"] as float, first["entry"] as float)) / 60.0
			if overlap <= 0.0:
				continue
			var key: String = TeamCohesionState.pair_key(str(first["player_id"]), str(second["player_id"]))
			var current: float = pair_value(club, fams, str(first["player_id"]), str(second["player_id"]))
			club.pair_values[key] = TeamCohesionState.quantize(clampf(current + _rules.number("pair_gain_per_match") * overlap / full, _min(), _max()))
			pairs_changed += 1
	# 出た選手の役割・ゾーンの慣れを、出た分数で増やし、出場の週を0にします。
	var gain: float = _rules.number("familiarity_gain_per_match")
	for item: Variant in list:
		var row: Dictionary = item as Dictionary
		var minutes: float = minutes_of(row["entry"] as float, row["exit"] as float)
		if minutes <= 0.0:
			continue
		var record: PlayerTacticalFamiliarity = _record_of(fams, str(row["player_id"]))
		var role: String = str(row.get("role", ROLE_KEY_FALLBACK))
		var zone: String = str(row.get("zone", "zone_near"))
		record.role_values[role] = TeamCohesionState.quantize(clampf(record.role_value(role, _rules) + gain * minutes / full, _min(), _max()))
		record.zone_values[zone] = TeamCohesionState.quantize(clampf(record.zone_value(zone, _rules) + gain * minutes / full, _min(), _max()))
		record.weeks_since_played = 0
	# 戦術の慣れは、その試合で一回だけ増やします（守備や攻撃の方針を変えても他の戦術の値は消しません）。
	club.tactic_values[tactic_id] = TeamCohesionState.quantize(clampf(tactic_value(club, tactic_id) + gain, _min(), _max()))
	club.last_lineup_signature = signature
	club.weeks_since_match = 0
	return {"team_before": before, "team_after": club.team_value, "pairs": pairs_changed, "continuity": continuity}


# {
#   責務: [weekly_decay: 週の終わりの低下を一回行います（出ていない週数を進め、四週以上出ていない組とクラブの値を少し下げます）]
#   処理: [1: 全ての慣れの週の数（在籍・出場からの週）を1増やす; 2: 組の値を順に見て、両方が出ていない週数が閾値以上なら減らす; 3: クラブの試合の無い週を1増やし、閾値以上なら減らす]
#   引数: [club: チーム連携の状態（書き換える）; fams: 選手IDから慣れの記録（書き換える）]
#   戻り値: [void: 状態を書き換えます]
#   副作用: [club と fams を書き換えます。低下は週に一回だけ呼ぶこと（CohesionWeekPhaseが呼ぶ）]
# }
func weekly_decay(club: TeamCohesionState, fams: Dictionary) -> void:
	for player_id: Variant in fams.keys():
		var record: PlayerTacticalFamiliarity = fams[player_id] as PlayerTacticalFamiliarity
		record.weeks_at_club += 1
		record.weeks_since_played += 1
	var idle: int = int(_rules.number("idle_weeks"))
	var rate: float = _rules.number("weekly_rate")
	var keys: Array = club.pair_values.keys()
	keys.sort()
	for key: Variant in keys:
		var ids: PackedStringArray = (key as String).split(TeamCohesionState.PAIR_SEPARATOR)
		if ids.size() != 2:
			continue
		var first: PlayerTacticalFamiliarity = _peek(fams, ids[0])
		var second: PlayerTacticalFamiliarity = _peek(fams, ids[1])
		if first.weeks_since_played >= idle and second.weeks_since_played >= idle:
			club.pair_values[key] = TeamCohesionState.quantize((club.pair_values[key] as float) * (1.0 - rate))
	club.weeks_since_match += 1
	if club.weeks_since_match >= idle:
		club.team_value = TeamCohesionState.quantize(club.team_value * (1.0 - rate))


# {
#   責務: [judgement_multipliers: 先発と戦術から、試合へ渡す三つの判断の係数（パスの受け手・サポートの動き・守備のカバー）を作ります]
#   処理: [1: 先発の組の平均・役割の平均・戦術の値・チームの値を作る; 2: 判断ごとに重みつきの平均を作る; 3: 強さと平均から係数（factor）を作る]
#   引数: [club: チーム連携の状態; fams: 選手IDから慣れの記録; starters: 先発の一覧（player_id と role を持つ辞書）; tactic_id: 使う戦術ID]
#   戻り値: [Dictionary: pass_receive・support_move・defensive_cover（各係数。強さと値が無ければ1.0）]
#   補足: [ペアは先発の全ての組の平均に畳みます（選手別の係数は後続の対象）。係数は試合の入力（teams の judgement_multipliers）へそのまま渡します]
# }
func judgement_multipliers(club: TeamCohesionState, fams: Dictionary, starters: Array, tactic_id: String) -> Dictionary:
	var components: Dictionary = _components(club, fams, starters, tactic_id)
	var result: Dictionary = {}
	for judgement: String in CohesionRules.JUDGEMENT_KEYS:
		result[judgement] = _judgement_factor(components, judgement)
	return result


# {
#   責務: [snapshot: 確認用の要約（チームの値・判断の係数・先発の組ごとの値と係数）を作ります]
#   処理: [1: 判断の係数を求める; 2: 先発の組を順に選んで値と係数を並べる; 3: チームの値と一緒に返す]
#   引数: [club: チーム連携の状態; fams: 選手IDから慣れの記録; starters: 先発の一覧（player_id と role を持つ辞書）; tactic_id: 使う戦術ID]
#   戻り値: [Dictionary: team_value・judgement・pair_effects（組の辞書の一覧。キーは pair・value・factor）]
#   補足: [読むだけで状態は変えません。pair_effects は組のキーの昇順です]
# }
func snapshot(club: TeamCohesionState, fams: Dictionary, starters: Array, tactic_id: String) -> Dictionary:
	var effects: Array[Dictionary] = []
	var ids: Array[String] = []
	for item: Variant in starters:
		ids.append(str((item as Dictionary).get("player_id", "")))
	var strength: float = _rules.strength("pass_receive")
	var pairs: Array[String] = []
	for index: int in ids.size():
		for other: int in range(index + 1, ids.size()):
			pairs.append(TeamCohesionState.pair_key(ids[index], ids[other]))
	pairs.sort()
	for key: String in pairs:
		var parts: PackedStringArray = key.split(TeamCohesionState.PAIR_SEPARATOR)
		var value: float = pair_value(club, fams, parts[0], parts[1])
		effects.append({"pair": key, "value": value, "factor": factor(value, strength)})
	return {"team_value": club.team_value, "judgement": judgement_multipliers(club, fams, starters, tactic_id), "pair_effects": effects}


# {
#   責務: [_components: 先発と戦術から、判断の材料（組・役割・戦術・チーム）の平均を作ります]
#   処理: [1: 先発の組の値の平均を作る（二人未満なら初期値）; 2: 先発の役割の値の平均を作る; 3: 戦術とチームの値を読む]
#   引数: [club・fams・starters・tactic_id: 同じ引数]
#   戻り値: [Dictionary: pair・role・tactic・team（各0〜100）]
# }
func _components(club: TeamCohesionState, fams: Dictionary, starters: Array, tactic_id: String) -> Dictionary:
	var ids: Array[String] = []
	var role_total: float = 0.0
	for item: Variant in starters:
		var row: Dictionary = item as Dictionary
		var player_id: String = str(row.get("player_id", ""))
		ids.append(player_id)
		role_total += _peek(fams, player_id).role_value(str(row.get("role", ROLE_KEY_FALLBACK)), _rules)
	var role_average: float = role_total / float(maxi(1, starters.size()))
	var pair_total: float = 0.0
	var pair_count: int = 0
	for index: int in ids.size():
		for other: int in range(index + 1, ids.size()):
			pair_total += pair_value(club, fams, ids[index], ids[other])
			pair_count += 1
	var pair_average: float = pair_total / float(pair_count) if pair_count > 0 else _rules.number("pair_value")
	return {"pair": pair_average, "role": role_average, "tactic": tactic_value(club, tactic_id), "team": club.team_value}


# {
#   責務: [_judgement_factor: 判断の材料の重みつきの平均から、その判断の係数を作ります]
#   処理: [1: 判断の重みを読む; 2: 成分の値を重みで平均する; 3: 強さから係数を作る]
#   引数: [components: 材料の値; judgement: 判断の名前]
#   戻り値: [float: 係数]
# }
func _judgement_factor(components: Dictionary, judgement: String) -> float:
	var weights: Dictionary = _rules.weights_of(judgement)
	var total: float = 0.0
	var weight_sum: float = 0.0
	for component: String in weights.keys():
		total += (components[component] as float) * (weights[component] as float)
		weight_sum += weights[component] as float
	if weight_sum <= 0.0:
		return 1.0
	return factor(total / weight_sum, _rules.strength(judgement))


# {
#   責務: [_peek: 選手IDの慣れの記録を読みます（無ければ新加入の記録を作りますが、辞書へは入れません）]
#   処理: [1: 辞書にあればそれを返す; 2: 無ければ新加入の記録を作って返す（辞書は変えない）]
#   引数: [fams: 選手IDから慣れの記録; player_id: 選手ID]
#   戻り値: [PlayerTacticalFamiliarity: 記録（辞書の中身は共有する）]
# }
static func _peek(fams: Dictionary, player_id: String) -> PlayerTacticalFamiliarity:
	if fams.has(player_id):
		return fams[player_id] as PlayerTacticalFamiliarity
	return PlayerTacticalFamiliarity.default_record(player_id, false)


# {
#   責務: [_record_of: 選手IDの慣れの記録を返します（無ければ新加入の記録を作って辞書へ入れます。書き込みの時だけ使います）]
#   処理: [1: 辞書にあればそれを返す; 2: 無ければ新加入の記録を作り入れて返す]
#   引数: [fams: 選手IDから慣れの記録; player_id: 選手ID]
#   戻り値: [PlayerTacticalFamiliarity: 記録]
#   副作用: [無い記録の時は fams へ新加入の記録を一件加えます]
# }
func _record_of(fams: Dictionary, player_id: String) -> PlayerTacticalFamiliarity:
	if not fams.has(player_id):
		fams[player_id] = PlayerTacticalFamiliarity.default_record(player_id, false)
	return fams[player_id] as PlayerTacticalFamiliarity


# {
#   責務: [_sorted_by_id: 出場の一覧を選手IDの昇順に並べた複製にします（渡す順によらない結果のため）]
#   処理: [1: 辞書の一覧を複製する; 2: 選手IDで並べる]
#   引数: [appearances: 出場の一覧]
#   戻り値: [Array: 並んだ複製]
# }
static func _sorted_by_id(appearances: Array) -> Array:
	var list: Array = []
	for item: Variant in appearances:
		if item is Dictionary:
			list.append((item as Dictionary).duplicate(true))
	list.sort_custom(func(a: Variant, b: Variant) -> bool: return str((a as Dictionary)["player_id"]) < str((b as Dictionary)["player_id"]))
	return list


# {
#   責務: [_min: 連携の値の下限を返します]
#   処理: [1: 係数の下限を返す]
#   引数: []
#   戻り値: [float: 下限（既定0）]
# }
func _min() -> float:
	return _rules.number("min")


# {
#   責務: [_max: 連携の値の上限を返します]
#   処理: [1: 係数の上限を返す]
#   引数: []
#   戻り値: [float: 上限（既定100）]
# }
func _max() -> float:
	return _rules.number("max")
