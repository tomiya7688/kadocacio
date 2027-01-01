# {
#   責務: [TeamAdjustService: 能力値の自動調整を画面に依存せず行い、チームの調整設定を読み書きします]
#   フィールド: []
#   補足: [Python正本の team_adjust_service.py と同じ手順です。保存は行わず、渡された辞書を書き換えます。計算はTeamTunerAdjustに任せます]
# }
class_name TeamAdjustService
extends RefCounted


# {
#   責務: [tuner_categories: 設定から分野の定義だけを取り出します]
#   処理: [1: categoriesの辞書だけを残す]
#   引数: [options: チューナーの既定設定（契約のtunerの写し）]
#   戻り値: [Array: 分野の定義の配列]
# }
static func tuner_categories(options: Dictionary) -> Array:
	var result: Array = []
	for category: Variant in options.get("categories", []) as Array:
		if category is Dictionary:
			result.append(category)
	return result


# {
#   責務: [ensure_tuner_settings: チームのチューナー設定に既定値を補い、その辞書を返します]
#   処理: [1: 設定が無い・辞書でなければ作る; 2: 基準値の欠けた分野を既定値で埋める; 3: 他の既定値（裏能力・時間・終了条件・評価モード）を補う]
#   引数: [payload: チームデータ（書き換える）; options: チューナーの既定設定]
#   戻り値: [Dictionary: チームの「チームチューナー」設定（payloadの中の同じ辞書）]
# }
static func ensure_tuner_settings(payload: Dictionary, options: Dictionary) -> Dictionary:
	if not payload.get("チームチューナー") is Dictionary:
		payload["チームチューナー"] = {}
	var settings: Dictionary = payload["チームチューナー"] as Dictionary
	if not settings.get("基準値ステータス") is Dictionary:
		settings["基準値ステータス"] = {}
	var targets: Dictionary = settings["基準値ステータス"] as Dictionary
	var default_target: int = TeamEditorNumber.as_int(options.get("default_target", TeamEditorNumber.py_round(TeamTunerAdjust.default_stat())))
	for category: Dictionary in _category_dicts(options):
		var category_id: String = str(category.get("id"))
		if not targets.has(category_id):
			targets[category_id] = str(default_target)
	if not settings.has("裏パラメータ自動調整"):
		settings["裏パラメータ自動調整"] = TeamEditorNumber.truthy(options.get("hidden_parameters_default", true))
	if not settings.has("時間上限秒"):
		settings["時間上限秒"] = str(TeamEditorNumber.as_int(options.get("default_time_limit_seconds", 15)))
	if not settings.has("終了条件"):
		settings["終了条件"] = "時間上限"
	if not settings.has("評価モード"):
		settings["評価モード"] = str(options.get("default_evaluation_mode", "精度重視"))
	return settings


# {
#   責務: [tuner_targets: 分野ごとの基準値を整数の範囲内に直し、設定へ書き戻して返します]
#   処理: [1: 設定を補う; 2: 各分野の値を整数にし、能力値の範囲へ丸める（解釈できなければ既定値）; 3: 直した値を設定へ文字列で書き戻す]
#   引数: [payload: チームデータ（設定を書き換える）; options: チューナーの既定設定]
#   戻り値: [Dictionary: 分野IDから基準値（整数）]
# }
static func tuner_targets(payload: Dictionary, options: Dictionary) -> Dictionary:
	var settings: Dictionary = ensure_tuner_settings(payload, options)
	var values: Dictionary = settings["基準値ステータス"] as Dictionary
	var default_target: int = TeamEditorNumber.as_int(options.get("default_target", TeamEditorNumber.py_round(TeamTunerAdjust.default_stat())))
	var bounds: Array[float] = StatScale.current_bounds()
	var result: Dictionary = {}
	for category: Dictionary in _category_dicts(options):
		var category_id: String = str(category.get("id"))
		var value: int = _python_int(values.get(category_id, default_target), default_target)
		result[category_id] = TeamEditorNumber.py_round(clampf(float(value), bounds[0], bounds[1]))
		values[category_id] = str(result[category_id])
	return result


# {
#   責務: [category_summaries: チームの分野別の平均とランクを返します]
#   処理: [1: 分野の定義を取り出す; 2: TeamTunerAdjustの要約へ渡す]
#   引数: [payload: チームデータ（読むだけ）; options: チューナーの既定設定]
#   戻り値: [Dictionary: 分野IDから [平均, 順位]]
# }
static func category_summaries(payload: Dictionary, options: Dictionary) -> Dictionary:
	return TeamTunerAdjust.payload_category_summary(payload, tuner_categories(options))


# {
#   責務: [count_changed_items: 調整前後で値が変わった選手×項目の数を数えます]
#   処理: [1: 選手の位置ごとに両側の辞書を比べる; 2: 片側だけにあるキーや値の違うキーを数える; 3: 合計を返す]
#   引数: [before_players: 調整前の選手一覧（読むだけ）; after_players: 調整後の選手一覧（読むだけ）]
#   戻り値: [int: 値が変わった選手×項目の数]
# }
static func count_changed_items(before_players: Array, after_players: Array) -> int:
	var total: int = 0
	for index: int in mini(before_players.size(), after_players.size()):
		var old: Variant = before_players[index]
		var new: Variant = after_players[index]
		if not old is Dictionary or not new is Dictionary:
			if old != new:
				total += 1
			continue
		var old_dict: Dictionary = old as Dictionary
		var new_dict: Dictionary = new as Dictionary
		var keys: Dictionary = {}
		for key: Variant in old_dict.keys():
			keys[key] = true
		for key: Variant in new_dict.keys():
			keys[key] = true
		for key: Variant in keys.keys():
			if old_dict.get(key) != new_dict.get(key):
				total += 1
	return total


# {
#   責務: [adjust_team_payload: チューナーと同じ条件で能力値を自動調整し、結果を返します]
#   処理: [1: 依頼の範囲（チーム・選手）を検証する; 2: 依頼の基準値・裏能力を設定へ反映する; 3: 基準値と設定を読み、選手の範囲を決めて自動調整を呼ぶ; 4: 調整前後の要約と変わった選手・項目を数える]
#   引数: [payload: チームデータ（能力値を書き換える）; request: 調整の条件（TeamAdjustRequest）; options: チューナーの既定設定; rng: 乱数源（PythonRandomStream）]
#   戻り値: [Dictionary: error（空なら成功）と outcome（TeamAdjustOutcome、失敗時はnull）]
#   副作用: [payloadの能力値・チームチューナー設定を書き換えます。保存はしません]
# }
static func adjust_team_payload(payload: Dictionary, request: TeamAdjustRequest, options: Dictionary, rng: PythonRandomStream) -> Dictionary:
	var players_value: Variant = payload.get("選手一覧", [])
	if request.scope not in ["team", "player"]:
		return {"error": "scopeが不正です: " + request.scope, "outcome": null}
	var indices: Variant = null
	if request.scope == "player":
		var players_list: Array = players_value as Array if players_value is Array else []
		if request.player_index == null or not players_value is Array or not _in_range(request.player_index, players_list.size()):
			return {"error": "選手の位置が範囲外です: %s" % str(request.player_index), "outcome": null}
		indices = [TeamEditorNumber.as_int(TeamEditorNumber.to_number(request.player_index))]
	var settings: Dictionary = ensure_tuner_settings(payload, options)
	if request.targets is Dictionary:
		for category_id: Variant in (request.targets as Dictionary).keys():
			(settings["基準値ステータス"] as Dictionary)[str(category_id)] = str(TeamEditorNumber.as_int(TeamEditorNumber.to_number((request.targets as Dictionary)[category_id])))
	if request.include_hidden != null:
		settings["裏パラメータ自動調整"] = TeamEditorNumber.truthy(request.include_hidden)
	var targets: Dictionary = tuner_targets(payload, options)
	var include_hidden: bool = TeamEditorNumber.truthy(settings.get("裏パラメータ自動調整", true))
	var before_players: Array = (players_value as Array).duplicate(true) if players_value is Array else []
	var before: Dictionary = category_summaries(payload, options)
	TeamTunerAdjust.auto_adjust_payload(payload, targets, tuner_categories(options), indices, include_hidden, rng)
	var after_players: Array = payload.get("選手一覧", []) as Array if payload.get("選手一覧") is Array else []
	var changed_players: int = 0
	for index: int in mini(before_players.size(), after_players.size()):
		if before_players[index] != after_players[index]:
			changed_players += 1
	var outcome: TeamAdjustOutcome = TeamAdjustOutcome.new()
	outcome.changes = count_changed_items(before_players, after_players)
	outcome.changed_players = changed_players
	outcome.targets = targets
	outcome.include_hidden = include_hidden
	outcome.before = before
	outcome.after = category_summaries(payload, options)
	return {"error": "", "outcome": outcome}


# {
#   責務: [_category_dicts: 分野の定義を辞書の配列として取り出します]
#   処理: [1: tuner_categoriesを呼ぶ]
#   引数: [options: チューナーの既定設定]
#   戻り値: [Array: 分野の辞書の配列]
# }
static func _category_dicts(options: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for category: Variant in tuner_categories(options):
		result.append(category as Dictionary)
	return result


# {
#   責務: [_python_int: 設定の値をPythonのint()と同じ規則で整数にし、解釈できなければ既定値を返します]
#   処理: [1: 文字列は整数の表記だけを受け付ける; 2: 数値は0方向へ切り捨てる; 3: それ以外は既定値]
#   引数: [value: 設定の値; fallback: 解釈できない時の整数]
#   戻り値: [int: 整数]
# }
static func _python_int(value: Variant, fallback: int) -> int:
	if value is String and not TeamTunerField.is_integer_text(value as String):
		return fallback
	var parsed: float = TeamEditorNumber.to_number(value)
	return fallback if is_nan(parsed) else TeamEditorNumber.as_int(parsed)


# {
#   責務: [_in_range: 選手の位置が0以上件数未満かを確かめます]
#   処理: [1: 整数に変換できるか確かめる; 2: 範囲内か比べる]
#   引数: [index: 選手の位置; count: 選手数]
#   戻り値: [bool: 範囲内ならtrue]
# }
static func _in_range(index: Variant, count: int) -> bool:
	var parsed: float = TeamEditorNumber.to_number(index)
	return not is_nan(parsed) and parsed >= 0.0 and parsed < float(count)
