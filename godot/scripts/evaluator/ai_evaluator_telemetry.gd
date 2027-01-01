# {
#   責務: [AiEvaluatorTelemetry: 試合を動かしながら、両チームの行動・間隔・支配の変化を読み取り専用で集めます]
#   フィールド: [_teams: ホームとアウェイの試合状態; _data: チームごとの集計（添字はホーム0、アウェイ1）; _last_control: 直前にボールを持っていたチームの添字（無ければ-1）]
#   補足: [Python版 scripts/core/match_telemetry.py と team_telemetry.py の定義に合わせます。試合の判断や物理の状態は変えません]
# }
class_name AiEvaluatorTelemetry
extends RefCounted

const CROWD_RADIUS: float = 92.0
const IDLE_COMMANDS: Array[String] = ["IDLE", "RETURN_POSITION", "HOLD_POSITION"]

var _teams: Array[TeamState] = []
var _data: Array[Dictionary] = []
var _last_control: int = -1


# {
#   責務: [_init: 二つのチームを受け取り、チームごとの空の集計を作ります]
#   処理: [1: チームを添字順に入れる; 2: 各チームの集計（行動の数・サンプル数・距離・支配の変化）を0で作る]
#   引数: [home: ホームのチーム状態; away: アウェイのチーム状態]
#   戻り値: [void: 初期化のみ]
# }
func _init(home: TeamState, away: TeamState) -> void:
	_teams = [home, away]
	for _index: int in 2:
		_data.append({"counts": {}, "player_samples": 0, "active_samples": 0, "nearest_total": 0.0, "nearest_samples": 0,
			"crowded_samples": 0, "width_total": 0.0, "shape_samples": 0, "ball_total": 0.0, "ball_samples": 0,
			"takeaways": 0, "turnovers": 0})


# {
#   責務: [_team_index: チーム状態の添字を返します（無ければ-1）]
#   処理: [1: 二つのチームと同一かを比べる]
#   引数: [team: 調べるチーム状態]
#   戻り値: [int: 0がホーム、1がアウェイ、無ければ-1]
# }
func _team_index(team: TeamState) -> int:
	for index: int in _teams.size():
		if _teams[index] == team:
			return index
	return -1


# {
#   責務: [observe_control: ボールの持ち主のチームが変わったら、奪取と失った回数を数えます]
#   処理: [1: 持ち主がいなければ何もしない; 2: 持ち主のチームの添字を求める; 3: 直前と違えば新しいチームの奪取と前のチームの失いを1増やす; 4: 直前の添字を更新する]
#   引数: [state: 試合状態（読み取りのみ）]
#   戻り値: [void: 集計を更新する]
#   副作用: [集計のみを書き換えます。試合の状態は変えません]
# }
func observe_control(state: MatchState) -> void:
	var owner: PlayerState = state.ball.owner
	if owner == null:
		return
	var current: int = _owner_index(state, owner)
	if current < 0:
		return
	if _last_control >= 0 and current != _last_control:
		(_data[current] as Dictionary)["takeaways"] = TeamEditorNumber.as_int((_data[current] as Dictionary)["takeaways"]) + 1
		(_data[_last_control] as Dictionary)["turnovers"] = TeamEditorNumber.as_int((_data[_last_control] as Dictionary)["turnovers"]) + 1
	_last_control = current


# {
#   責務: [_owner_index: ボールの持ち主がどちらのチームの選手かの添字を返します]
#   処理: [1: ホームの選手一覧に含まれるかを見る; 2: 含まれなければアウェイの一覧を見る; 3: どちらにも無ければ-1]
#   引数: [state: 試合状態; owner: ボールの持ち主]
#   戻り値: [int: 0がホーム、1がアウェイ、無ければ-1]
# }
func _owner_index(state: MatchState, owner: PlayerState) -> int:
	if state.home.players.has(owner):
		return 0
	if state.away.players.has(owner):
		return 1
	return -1


# {
#   責務: [sample: 両チームの選手の行動・間隔・横幅・ボールまでの距離を一回分集めます]
#   処理: [1: チームごとに横幅（Y座標の最大と最小の差）を集める; 2: 選手ごとに行動を数え、動いている行動を数える; 3: 最も近い味方との距離と混雑（半径内の味方がいる）を集める; 4: ボールまでの距離を集める]
#   引数: [state: 試合状態（読み取りのみ）]
#   戻り値: [void: 集計を更新する]
# }
func sample(state: MatchState) -> void:
	var ball: Vector2 = Vector2(state.ball.position.x, state.ball.position.y)
	for team_index: int in _teams.size():
		var data: Dictionary = _data[team_index]
		var players: Array[PlayerState] = _teams[team_index].players
		if not players.is_empty():
			var low: float = INF
			var high: float = -INF
			for player: PlayerState in players:
				low = minf(low, player.position.y)
				high = maxf(high, player.position.y)
			data["width_total"] = TeamEditorNumber.as_float(data["width_total"]) + (high - low)
			data["shape_samples"] = TeamEditorNumber.as_int(data["shape_samples"]) + 1
		for player: PlayerState in players:
			var command: String = str(player.body.action_command)
			var counts: Dictionary = data["counts"] as Dictionary
			counts[command] = TeamEditorNumber.as_int(counts.get(command, 0)) + 1
			data["player_samples"] = TeamEditorNumber.as_int(data["player_samples"]) + 1
			if not IDLE_COMMANDS.has(command):
				data["active_samples"] = TeamEditorNumber.as_int(data["active_samples"]) + 1
			var here: Vector2 = Vector2(player.position.x, player.position.y)
			var nearest: float = _nearest_teammate(players, player, here)
			data["nearest_total"] = TeamEditorNumber.as_float(data["nearest_total"]) + nearest
			data["nearest_samples"] = TeamEditorNumber.as_int(data["nearest_samples"]) + 1
			if nearest < CROWD_RADIUS:
				data["crowded_samples"] = TeamEditorNumber.as_int(data["crowded_samples"]) + 1
			data["ball_total"] = TeamEditorNumber.as_float(data["ball_total"]) + here.distance_to(ball)
			data["ball_samples"] = TeamEditorNumber.as_int(data["ball_samples"]) + 1


# {
#   責務: [_nearest_teammate: 同じチームの他の選手のうち最も近い距離を返します]
#   処理: [1: 自分以外の選手の距離を測る; 2: 一人もいなければ0、いれば最小を返す]
#   引数: [players: チームの選手一覧; me: 自分; here: 自分の位置]
#   戻り値: [float: 最も近い味方までの距離（いなければ0）]
# }
func _nearest_teammate(players: Array[PlayerState], me: PlayerState, here: Vector2) -> float:
	var nearest: float = INF
	for other: PlayerState in players:
		if other == me:
			continue
		nearest = minf(nearest, here.distance_to(Vector2(other.position.x, other.position.y)))
	return 0.0 if nearest == INF else nearest


# {
#   責務: [insertion_counts: 指定のチームの行動の回数を、最初に現れた順のまま（並べ替えずに）返します]
#   処理: [1: 添字を求める; 2: 無ければ空を返す; 3: 集計の複製を返す]
#   引数: [team: 対象のチーム状態]
#   戻り値: [Dictionary: 行動名から回数（現れた順）。チームが無ければ空]
#   副作用: [なし。集計を書き換えません]
#   補足: [Python版 Counter の出現順と同じです。同数の並びを決める時に使います]
# }
func insertion_counts(team: TeamState) -> Dictionary:
	var index: int = _team_index(team)
	if index < 0:
		return {}
	return (_data[index]["counts"] as Dictionary).duplicate()


# {
#   責務: [metrics_for: 指定のチームの集計を、Python版 TeamTelemetry.as_dict と同じ項目の辞書にします]
#   処理: [1: 行動の回数を多い順（同数は名前順）に並べる; 2: 割合と平均を0での割り算を避けて作る; 3: 奪取と失いを入れる]
#   引数: [team: 対象のチーム状態]
#   戻り値: [Dictionary: command_counts・action_diversity・active_ratio・average_nearest_teammate_distance・crowded_player_ratio・average_team_width・average_distance_to_ball・takeaways・turnovers]
# }
func metrics_for(team: TeamState) -> Dictionary:
	var index: int = _team_index(team)
	if index < 0:
		return {}
	var data: Dictionary = _data[index]
	var counts: Dictionary = data["counts"] as Dictionary
	var player_samples: int = maxi(1, TeamEditorNumber.as_int(data["player_samples"]))
	var shape_samples: int = maxi(1, TeamEditorNumber.as_int(data["shape_samples"]))
	return {
		"command_counts": _sorted_counts(counts),
		"action_diversity": counts.size(),
		"active_ratio": TeamEditorNumber.as_float(data["active_samples"]) / TeamEditorNumber.as_float(player_samples),
		"average_nearest_teammate_distance": TeamEditorNumber.as_float(data["nearest_total"]) / TeamEditorNumber.as_float(maxi(1, TeamEditorNumber.as_int(data["nearest_samples"]))),
		"crowded_player_ratio": TeamEditorNumber.as_float(data["crowded_samples"]) / TeamEditorNumber.as_float(player_samples),
		"average_team_width": TeamEditorNumber.as_float(data["width_total"]) / TeamEditorNumber.as_float(shape_samples),
		"average_distance_to_ball": TeamEditorNumber.as_float(data["ball_total"]) / TeamEditorNumber.as_float(maxi(1, TeamEditorNumber.as_int(data["ball_samples"]))),
		"takeaways": TeamEditorNumber.as_int(data["takeaways"]),
		"turnovers": TeamEditorNumber.as_int(data["turnovers"]),
	}


# {
#   責務: [_sorted_counts: 行動の回数を多い順（同数は名前順）に並べた辞書にします]
#   処理: [1: 名前の一覧を作る; 2: 回数の多い順、同数なら名前の昇順に並べる; 3: 並んだ順に辞書へ入れる]
#   引数: [counts: 行動名から回数の辞書]
#   戻り値: [Dictionary: 並べ直した回数の辞書]
# }
static func _sorted_counts(counts: Dictionary) -> Dictionary:
	var names: Array = counts.keys()
	names.sort_custom(func(left: Variant, right: Variant) -> bool:
		var left_count: int = TeamEditorNumber.as_int(counts[left])
		var right_count: int = TeamEditorNumber.as_int(counts[right])
		if left_count != right_count:
			return left_count > right_count
		return str(left) < str(right))
	var sorted: Dictionary = {}
	for name: Variant in names:
		sorted[name] = TeamEditorNumber.as_int(counts[name])
	return sorted
