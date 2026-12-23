# {
#   責務: [TeamEditorFormation: 編集画面のフォーメーション雛形を選手へ割り当て、配置Yから役割名を決めます]
#   フィールド: []
# }
class_name TeamEditorFormation
extends RefCounted


# {
#   責務: [role_for_position_y: 配置Yから編集画面の役割名を決めます]
#   処理: [1: Y=11をGK、1〜3をFW、4〜7をMF、8〜10をDFとします; 2: それ以外は控えとします]
#   引数: [position_y: 配置Y]
#   戻り値: [String: GK・FW・MF・DF・控えのいずれか]
# }
static func role_for_position_y(position_y: int) -> String:
	# 試合用のSUBではなく、編集画面の表示名「控え」を返します。
	if position_y == 11:
		return "GK"
	if position_y >= 1 and position_y <= 3:
		return "FW"
	if position_y >= 4 and position_y <= 7:
		return "MF"
	if position_y >= 8 and position_y <= 10:
		return "DF"
	return "控え"


# {
#   責務: [apply_formation: 選手をフォーメーション雛形のマスへ近い順に割り当て、余りを控えにします]
#   処理: [1: 選手一覧から非辞書を除き、既存のGKを選びます; 2: GKを固定し、残り選手を最も近い未使用マスへ順に割り当てます; 3: 割り当てなしの選手を控えへ置きます]
#   引数: [payload: 更新するチームJSON（選手一覧を直接書き換えます）; formation: 雛形の名前; templates: 雛形の辞書。空なら契約の雛形を使います]
#   戻り値: [void: payloadの選手の配置・役割を直接設定します。選手がなければ何もしません]
# }
static func apply_formation(payload: Dictionary, formation: String, templates: Dictionary = {}) -> void:
	# Python参照の「templates or 既定」と同じく、空の雛形は契約の既定を使います。
	var table: Dictionary = templates if not templates.is_empty() else _contract_templates()
	var fallback: Array = table.get("4-4-2", []) as Array
	if fallback.is_empty() and not table.is_empty():
		fallback = table.values()[0] as Array
	var target_points: Array = table.get(formation, fallback) as Array
	if not payload.has("選手一覧"):
		payload["選手一覧"] = []
	var raw_players: Variant = payload["選手一覧"]
	if not raw_players is Array:
		return
	var players: Array[Dictionary] = []
	for value: Variant in raw_players as Array:
		if value is Dictionary:
			players.append(value as Dictionary)
	if players.is_empty():
		return
	var keeper: Dictionary = _find_keeper(players)
	keeper["ポジションX"] = "8"
	keeper["ポジションY"] = "11"
	keeper["ポジション"] = "GK"
	var available: Array[Dictionary] = []
	for player: Dictionary in players:
		if not is_same(player, keeper):
			available.append(player)
	var assigned: Array = _assign_targets(available, target_points)
	for index: int in available.size():
		var player: Dictionary = available[index]
		var point: Variant = assigned[index]
		if point == null:
			player["ポジションX"] = "0"
			player["ポジションY"] = "0"
			player["ポジション"] = "控え"
		else:
			var cell: Vector2i = point as Vector2i
			player["ポジションX"] = str(cell.x)
			player["ポジションY"] = str(cell.y)
			player["ポジション"] = role_for_position_y(cell.y)


# {
#   責務: [_find_keeper: 配置Y=11の選手を優先し、なければ「GK」の役割、それもなければ最後の選手をGKとして選びます]
#   処理: [1: 配置Yの文字列が「11」の選手を探します; 2: 次に役割が「GK」の選手を探します; 3: どちらもなければ最後の選手を返します]
#   引数: [players: 空でない選手辞書の一覧]
#   戻り値: [Dictionary: GKとして扱う選手の参照]
# }
static func _find_keeper(players: Array[Dictionary]) -> Dictionary:
	# 文字列化はpy_textで行います。JSONの11と11.0はGodotで区別できないため、どちらも「11」と一致します（既知の差）。
	for player: Dictionary in players:
		if TeamEditorNumber.py_text(player.get("ポジションY")) == "11":
			return player
	for player: Dictionary in players:
		if TeamEditorNumber.py_text(player.get("ポジション")) == "GK":
			return player
	return players[players.size() - 1]


# {
#   責務: [_assign_targets: 選手と雛形マスを、距離が最小の組から順に一対一で割り当てます]
#   処理: [1: 残りの選手とマスを作ります; 2: 全組み合わせから最初に現れる最小距離の組を選びます; 3: 選んだ組を取り除き、残りが無くなるまで繰り返します]
#   引数: [available: GKを除いた選手一覧; target_points: 雛形のマス一覧（[x, y]の配列）]
#   戻り値: [Array: 選手の順番に並んだVector2iまたはnull。null は控えです]
# }
static func _assign_targets(available: Array[Dictionary], target_points: Array) -> Array:
	# 同距離は選手の順、次にマスの順で最初の組を選び、Python参照のmin()と一致させます。
	var assigned: Array = []
	assigned.resize(available.size())
	var remaining_players: Array[int] = []
	for index: int in available.size():
		remaining_players.append(index)
	var remaining_targets: Array[Vector2i] = []
	for point: Variant in target_points:
		var point_array: Array = point as Array
		remaining_targets.append(Vector2i(TeamEditorNumber.as_int(point_array[0]), TeamEditorNumber.as_int(point_array[1])))
	while not remaining_targets.is_empty() and not remaining_players.is_empty():
		var best_player: int = -1
		var best_target: int = -1
		var best_distance: float = INF
		for player_position: int in remaining_players.size():
			var player_index: int = remaining_players[player_position]
			for target_position: int in remaining_targets.size():
				var distance: float = _position_distance(available[player_index], remaining_targets[target_position])
				if distance < best_distance:
					best_distance = distance
					best_player = player_position
					best_target = target_position
		var chosen_player: int = remaining_players[best_player]
		assigned[chosen_player] = remaining_targets[best_target]
		remaining_players.remove_at(best_player)
		remaining_targets.remove_at(best_target)
	return assigned


# {
#   責務: [_position_distance: 選手の現在配置と雛形マスの近さを、Python参照と同じ重み付きの二乗和で求めます]
#   処理: [1: 座標を数値化し、欠落や非有限なら大きな固定値にします; 2: Y=0の控えも大きな固定値にします; 3: Xの差の二乗とYの差の二乗×2.2を足します]
#   引数: [player: 選手辞書; target: 雛形のマス]
#   戻り値: [float: 小さいほど近い距離。判定できない場合は1000.0です]
# }
static func _position_distance(player: Dictionary, target: Vector2i) -> float:
	# 欠落を含む座標は割り当て候補として不利になるよう、固定の大きな値にします。
	var x: Variant = TeamEditorNumber.optional_number(player.get("ポジションX"))
	var y: Variant = TeamEditorNumber.optional_number(player.get("ポジションY"))
	if x == null or y == null or TeamEditorNumber.as_int(y) == 0:
		return 1000.0
	var dx: float = TeamEditorNumber.as_float(x) - TeamEditorNumber.as_float(target.x)
	var dy: float = TeamEditorNumber.as_float(y) - TeamEditorNumber.as_float(target.y)
	return dx * dx + dy * dy * 2.2


# {
#   責務: [_contract_templates: 契約のフォーメーション雛形を、マスの配列の辞書として返します]
#   処理: [1: 契約の formation_templates を読みます; 2: 各座標を[x, y]の配列にして返します]
#   引数: []
#   戻り値: [Dictionary: 雛形名から[x, y]配列への新しい辞書]
# }
static func _contract_templates() -> Dictionary:
	# 雛形の値は Python 側の editor_options から導出した契約だけを読みます。
	var source: Dictionary = TeamEditorContract.values()["formation_templates"] as Dictionary
	var result: Dictionary = {}
	for name: String in source:
		result[name] = (source[name] as Array).duplicate(true)
	return result
