# {
#   責務: [TeamEditorTemplate: 新規チームのひな形（初期・ランダム・目標値）と選手の追加を、Python参照のcreate_team_templateとadd_default_playerと同じ乱数の消費順で作ります]
#   フィールド: []
# }
class_name TeamEditorTemplate
extends RefCounted

const MODE_INITIAL: String = "initial"
const MODE_RANDOM: String = "random"
const MODE_TARGET: String = "target"
const BALANCE_TOLERANCE: float = 0.6
const BALANCE_MAX_ROUNDS: int = 64


# {
#   責務: [create: 新規チームのひな形を、モードに応じた選手・チーム情報・フォーメーションで作ります]
#   処理: [1: 目標値と選択肢を整えます; 2: チームIDと11人の選手を作ります; 3: 目標モードは平均を目標へ寄せます; 4: ランダムモードは名前・色・戦術を引きます; 5: 4-4-2を適用します]
#   引数: [mode: initial・random・target（それ以外はrandomとして扱います）; target: 目標値（目標モードのみ使用）; spread: ばらつき（小・中・大）; rng: 乱数源（nullなら新しく作ります）; options: 編集用の選択肢（空なら契約の既定）; profile_id: 生成プロファイルID]
#   戻り値: [Dictionary: 新しいチームJSON。入力の辞書は変えません]
# }
static func create(mode: String, target: Variant, spread: String, rng: PythonRandomStream, options: Dictionary, profile_id: String) -> Dictionary:
	# 乱数源が無い場合は、Python参照の random.Random() と同じく毎回変わる種にします。
	var stream: PythonRandomStream = rng if rng != null else PythonRandomStream.new(str(randi()))
	var source: Dictionary = options if not options.is_empty() else TeamEditorContract.values()["editor_options"] as Dictionary
	var contract: Dictionary = TeamEditorContract.values()
	var stat: Dictionary = contract["stat"] as Dictionary
	var player_types: Array = _player_types(source, contract)
	var team_defaults: Dictionary = (source.get("team_defaults", contract["team_defaults"]) as Dictionary).duplicate(true)
	var formations: Dictionary = source.get("formation_templates", contract["formation_templates"]) as Dictionary
	var goal: int = goal_value(target, stat)
	var field_targets: Dictionary = TeamEditorProfile.generation_field_targets(float(goal), profile_id, source, contract["stat_fields"] as Array)
	var payload: Dictionary = {}
	payload[TeamIdentity.ID_KEY] = TeamIdentity.new_team_id()
	var players: Array = []
	for index: int in range(1, 12):
		players.append(default_player(index, stream, mode, goal, spread, player_types, field_targets))
	payload["選手一覧"] = players
	payload["チーム情報"] = team_defaults
	payload[TeamEditorNormalizer.metadata_key()] = TeamEditorNormalizer.current_metadata()
	team_defaults["ユニフォーム"] = UniformDecoder.normalize({})
	if mode == MODE_TARGET:
		_balance_toward(players, goal, contract["stat_fields"] as Array)
	if mode == MODE_RANDOM:
		_randomize_team_info(team_defaults, stream, source, contract)
	elif mode == MODE_TARGET:
		team_defaults["チーム名"] = "基準%d%sチーム" % [goal, TeamEditorProfile.profile_label(source, profile_id)]
		team_defaults["チームの略称"] = "BASE"
	TeamEditorFormation.apply_formation(payload, "4-4-2", formations)
	return payload


# {
#   責務: [add_default_player: 空いている選手IDと背番号で初期値の選手を一覧の末尾へ追加します]
#   処理: [1: 既存の選手IDを集めて空きを探します; 2: 初期モードの選手を作ります; 3: 空いている背番号を割り当てて末尾に追加します]
#   引数: [payload: 追加先のチームJSON（選手一覧を書き換えます）; rng: 乱数源（初期モードでは引きません）]
#   戻り値: [int: 追加した選手の添字]
# }
static func add_default_player(payload: Dictionary, rng: PythonRandomStream) -> int:
	if not payload.has("選手一覧"):
		payload["選手一覧"] = []
	var players: Array = payload["選手一覧"] as Array
	var existing_ids: Dictionary = {}
	for player: Variant in players:
		if player is Dictionary:
			existing_ids[TeamEditorNumber.py_text((player as Dictionary).get("選手ID", ""))] = true
	var index: int = 1
	while existing_ids.has(str(index)):
		index += 1
	var player: Dictionary = default_player(index, rng, MODE_INITIAL, 0, "中", TeamEditorContract.values()["player_types"] as Array, {})
	var used_numbers: Dictionary = _used_numbers(players)
	var number: int = 1
	while used_numbers.has(number):
		number += 1
	player["背番号"] = str(number)
	players.append(player)
	return players.size() - 1


# {
#   責務: [goal_value: 目標値を尺度の範囲内の整数にします]
#   処理: [1: 目標値を尺度の範囲へ収めます; 2: 範囲内の値を整数へ切り捨てます; 3: 偶数丸めの整数にします]
#   引数: [target: 目標値（欠けていれば既定値）; stat: 契約の尺度]
#   戻り値: [int: 目標値]
# }
static func goal_value(target: Variant, stat: Dictionary) -> int:
	var value: float = TeamEditorNumber.as_float(stat["default_target"]) if target == null else TeamEditorNumber.to_number(target)
	# 範囲制限を先に行うため、1e20のような範囲外の値も上限・下限へ収まってから整数にします。
	var bounded: float = maxf(TeamEditorNumber.as_float(stat["min"]), minf(TeamEditorNumber.as_float(stat["max"]), value))
	return TeamEditorNumber.py_round(float(int(bounded)))


# {
#   責務: [_player_types: 選択肢の中で有効な選手タイプだけを残します]
#   処理: [1: 選択肢を読みます; 2: 契約の選手タイプに含まれるものを残します; 3: 空なら契約の全件を返します]
#   引数: [source: 編集用の選択肢; contract: 契約]
#   戻り値: [Array: 選手タイプの一覧]
# }
static func _player_types(source: Dictionary, contract: Dictionary) -> Array:
	var all_types: Array = contract["player_types"] as Array
	var result: Array = []
	for value: Variant in source.get("player_types", all_types) as Array:
		if all_types.has(value):
			result.append(value)
	return result if not result.is_empty() else all_types


# {
#   責務: [default_player: 指定モードの選手を、Python参照と同じ項目順と乱数の消費順で作ります]
#   処理: [1: 初期モードは定数の値を入れ、乱数を引きません; 2: それ以外は選手タイプ・性別・年齢・忠実さを引きます; 3: 能力を項目順に引きます]
#   引数: [index: 選手の番号; rng: 乱数源; mode: モード; target: 目標値; spread: ばらつき; player_types: 選手タイプの候補; field_targets: 項目ごとの目標値]
#   戻り値: [Dictionary: 文字列表記の能力を持つ新しい選手]
# }
static func default_player(index: int, rng: PythonRandomStream, mode: String, target: int, spread: String, player_types: Array, field_targets: Dictionary) -> Dictionary:
	var stat: Dictionary = TeamEditorContract.values()["stat"] as Dictionary
	var player: Dictionary = {}
	player["選手ID"] = str(index)
	player["名前"] = "選手%d" % index
	player["ポジション"] = "控え"
	player["背番号"] = str(index)
	player["プレイヤータイプ"] = rng.choice(player_types) if mode != MODE_INITIAL else "オールラウンド"
	player["ポジションX"] = "0"
	player["ポジションY"] = "0"
	player["性別"] = rng.choice(["男", "女"]) if mode != MODE_INITIAL else "未設定"
	player["年齢"] = str(rng.randint(15, 38)) if mode != MODE_INITIAL else "18"
	player["スキル"] = []
	player["戦術への忠実さ"] = str(rng.randint(0, 100)) if mode == MODE_RANDOM else "50"
	for key: Variant in TeamEditorContract.values()["stat_fields"] as Array:
		var field: String = str(key)
		player[field] = str(_stat_value(field, mode, rng, stat, target, spread, field_targets))
	return player


# {
#   責務: [_stat_value: 能力1項目の初期値・目標値・ランダム値を、モードに応じて決めます]
#   処理: [1: 初期モードは定数を返します; 2: 目標モードは項目の目標（無ければ全体の目標）から引きます; 3: それ以外は全範囲から引きます]
#   引数: [field: 能力の項目名; mode: モード; rng: 乱数源; stat: 契約の尺度; target: 全体の目標値; spread: ばらつき; field_targets: 項目ごとの目標値]
#   戻り値: [int: 能力値]
# }
static func _stat_value(field: String, mode: String, rng: PythonRandomStream, stat: Dictionary, target: int, spread: String, field_targets: Dictionary) -> int:
	if mode == MODE_INITIAL:
		return TeamEditorNumber.as_int(stat["initial"])
	if mode == MODE_TARGET:
		return _random_stat(rng, TeamEditorNumber.as_int(field_targets.get(field, target)), spread, stat)
	return _random_stat(rng, null, spread, stat)


# {
#   責務: [_random_stat: 能力値を目標の周りのばらつき、または全範囲の一様な整数で引きます]
#   処理: [1: 目標がなければ全範囲の整数を引きます; 2: ばらつきの幅を選びます; 3: 正規乱数を尺度の範囲へ収め偶数丸めします]
#   引数: [rng: 乱数源; target: 目標値またはnull; spread: ばらつき（不明なら中）; stat: 契約の尺度]
#   戻り値: [int: 能力値]
# }
static func _random_stat(rng: PythonRandomStream, target: Variant, spread: String, stat: Dictionary) -> int:
	var low: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["min"]))
	var high: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["max"]))
	if target == null:
		return rng.randint(low, high)
	var deltas: Dictionary = stat["spread_delta"] as Dictionary
	var sigma: float = TeamEditorNumber.as_float(deltas.get(spread, deltas["中"]))
	var value: float = rng.gauss(TeamEditorNumber.as_float(target), sigma)
	return TeamEditorNumber.py_round(maxf(TeamEditorNumber.as_float(stat["min"]), minf(TeamEditorNumber.as_float(stat["max"]), value)))


# {
#   責務: [_balance_toward: 全能力の平均を目標へ寄せ、範囲内に収めます]
#   処理: [1: 平均と目標の差を求めます; 2: 差が許容内なら止めます; 3: 全項目へ差を加えて範囲へ収めます; 4: 上限回数まで繰り返します]
#   引数: [players: 選手一覧（書き換えます）; goal: 目標値; stat_fields: 能力の項目名]
#   戻り値: [void: 選手の能力を直接書き換えます]
# }
static func _balance_toward(players: Array, goal: int, stat_fields: Array) -> void:
	var stat: Dictionary = TeamEditorContract.values()["stat"] as Dictionary
	for _round: int in range(BALANCE_MAX_ROUNDS):
		var total: float = 0.0
		var count: int = 0
		for player: Variant in players:
			for key: Variant in stat_fields:
				total += float(int(str((player as Dictionary)[key])))
				count += 1
		var offset: float = float(goal) - total / float(count)
		if absf(offset) < BALANCE_TOLERANCE:
			break
		for player: Variant in players:
			for key: Variant in stat_fields:
				var current: float = float(int(str((player as Dictionary)[key])))
				var moved: float = maxf(TeamEditorNumber.as_float(stat["min"]), minf(TeamEditorNumber.as_float(stat["max"]), current + offset))
				(player as Dictionary)[key] = str(TeamEditorNumber.py_round(moved))


# {
#   責務: [_randomize_team_info: ランダムモードのチーム名・色・戦術・各種の値を引きます]
#   処理: [1: 名前と略称を入れます; 2: 色を引きます; 3: 戦術と忠実さを引きます; 4: 積極性と知性を引きます]
#   引数: [info: チーム情報（書き換えます）; stream: 乱数源; source: 編集用の選択肢; contract: 契約]
#   戻り値: [void: チーム情報を直接書き換えます]
# }
static func _randomize_team_info(info: Dictionary, stream: PythonRandomStream, source: Dictionary, contract: Dictionary) -> void:
	var stat: Dictionary = contract["stat"] as Dictionary
	var low: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["min"]))
	var high: int = TeamEditorNumber.py_round(TeamEditorNumber.as_float(stat["max"]))
	info["チーム名"] = "ランダムチーム"
	info["チームの略称"] = "RND"
	info["チームカラー"] = "#%06X" % stream.randrange(0x1000000)
	var tactics: Array = []
	for value: Variant in source.get("tactics", contract["tactic_names"]) as Array:
		if (contract["tactic_names"] as Array).has(value):
			tactics.append(value)
	info["戦術"] = stream.choice(tactics if not tactics.is_empty() else contract["tactic_names"] as Array)
	info["戦術への忠実さ"] = str(stream.randint(0, 100))
	info["戦術変更への積極性"] = str(stream.randint(low, high))
	info["選手交代への積極性"] = str(stream.randint(low, high))
	info["インテリジェンス"] = str(stream.randint(low, high))


# {
#   責務: [_used_numbers: 一覧で使われている背番号の整数集合を返します]
#   処理: [1: 辞書の選手だけを見ます; 2: 数値で、整数に等しいものだけを集めます]
#   引数: [players: 選手一覧]
#   戻り値: [Dictionary: 使用中の背番号を持つ集合]
# }
static func _used_numbers(players: Array) -> Dictionary:
	var used: Dictionary = {}
	for player: Variant in players:
		if not player is Dictionary:
			continue
		var value: float = TeamEditorNumber.to_number((player as Dictionary).get("背番号"))
		if is_finite(value) and float(int(value)) == value:
			used[int(value)] = true
	return used
