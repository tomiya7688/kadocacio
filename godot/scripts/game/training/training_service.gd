# {
#   責務: [TrainingService: キャンペーンの選手への特訓（課題1〜3個の選択・レシピの適用・能力の上がり幅・疲労・技と型の抽選）を行う窓口です。結果は選手の状態へ保存し、元のチームデータは書き換えません]
#   フィールド: [_campaign: 1選手1週1回の記録を行う週の進行サービス; _recipes: 検証済みのレシピのカタログ; _hooks: #161・#162の差し込み口（既定は倍率1と疲労の記録）]
#   補足: [preview で計算し、commit で全部の処理を作業用の複製で行います。成功した時だけ元の状態へ写します。試合の入力は build_match_team で作り、元のチームデータは複製して使います]
# }
class_name TrainingService
extends RefCounted

const ROLL_PREFIX: String = "training/"
const MAX_TASK_COUNT: int = 3

var _campaign: CampaignService = null
var _recipes: TrainingRecipeCatalog = null
var _hooks: TrainingHooks = null


# {
#   責務: [_init: 週の進行サービス・レシピのカタログ・差し込み口を受け取って保持します]
#   処理: [1: 各部品を保持する; 2: 差し込み口が無ければ既定の部品を使う]
#   引数: [campaign: 1選手1週1回の記録を行う週の進行サービス; recipes: 検証済みのレシピのカタログ; hooks: 差し込み口（省略可）]
#   戻り値: [void: 窓口を作ります]
# }
func _init(campaign: CampaignService, recipes: TrainingRecipeCatalog, hooks: TrainingHooks = null) -> void:
	_campaign = campaign
	_recipes = recipes
	_hooks = hooks if hooks != null else TrainingHooks.new()


# {
#   責務: [register_team: チームの選手を、キャンペーンの選手の状態へ初期値として登録します（登録済みの選手は変えません）。全員を検査してから、まとめて登録します]
#   処理: [1: 先発と控えの選手の定義を読み、選手IDと登録の要否を集める（ここで失敗したら何も書かない）; 2: 集めた未登録の選手だけを初期値で登録する]
#   引数: [state: キャンペーンの状態; team_choice: チームの選択データ（TeamDefinition.to_choice と同じ形）]
#   戻り値: [Error: 成功はOK。選手IDが空の選手があれば ERR_INVALID_DATA（1人も登録しません）]
#   副作用: [成功した時だけ state.player_campaign_states へ未登録の選手を追加します。元のチームデータは変えません]
# }
func register_team(state: CampaignState, team_choice: Dictionary) -> Error:
	if state == null:
		return ERR_INVALID_PARAMETER
	var loyalty: float = team_choice.get("tactical_discipline", 0.5) as float
	var pending: Array[Dictionary] = []
	var seen: Dictionary = {}
	for list_key: String in ["starters", "bench"]:
		var records: Variant = team_choice.get(list_key, [])
		if not records is Array:
			return ERR_INVALID_DATA
		for record: Variant in records as Array:
			if not record is Dictionary:
				return ERR_INVALID_DATA
			var definition: PlayerDefinition = TeamPayloadDecoder.decode_record(record as Dictionary, loyalty)
			var player_id: String = str(definition.raw.get("ID", ""))
			if player_id.is_empty():
				return ERR_INVALID_DATA
			if state.player_campaign_states.has(player_id) or seen.has(player_id):
				continue
			seen[player_id] = true
			pending.append({"id": player_id, "definition": definition})
	for item: Dictionary in pending:
		state.player_campaign_states[item["id"] as String] = _initial_player_state(item["definition"] as PlayerDefinition)
	return OK


# {
#   責務: [build_match_team: キャンペーンの選手の状態と元のチームデータから、試合へ渡すチームデータの複製を作ります（試合の入力を作る時に使う唯一の反映関数）]
#   処理: [1: チームデータを深く複製する; 2: 先発と控えの各選手について、選手IDで状態を探す; 3: 状態の形が不正な選手は元の値のまま残し、選手IDを警告する; 4: 状態が正しい選手の能力・型・技を複製の生の値へ書き込む]
#   引数: [state: キャンペーンの状態; team_choice: 元のチームデータ（書き換えない）]
#   戻り値: [Dictionary: 特訓の結果を反映したチームデータの複製（試合核の TeamState へそのまま渡せる形）]
#   補足: [能力キーは正準名だけを書きます（別名は同じ値へ揃えます）。状態が無い選手と形が不正な選手は元の値のままです（0を渡しません）]
# }
func build_match_team(state: CampaignState, team_choice: Dictionary) -> Dictionary:
	var result: Dictionary = team_choice.duplicate(true)
	if state == null:
		return result
	for list_key: String in ["starters", "bench"]:
		var records: Variant = result.get(list_key, [])
		if not records is Array:
			continue
		for record: Variant in records as Array:
			if not record is Dictionary:
				continue
			var raw: Variant = (record as Dictionary).get("raw")
			if not raw is Dictionary:
				continue
			var canonical: Dictionary = TeamPayloadDecoder.canonical_keys(raw as Dictionary, true)
			var player_id: String = str(canonical.get("ID", ""))
			if player_id.is_empty() or not state.player_campaign_states.has(player_id):
				continue
			var player: Dictionary = state.player_campaign_states[player_id] as Dictionary
			# 形が不正な選手は 0 で上書きせず、元のチームデータの値のまま試合へ渡します。
			if not _player_shape_ok(player):
				push_warning("選手の状態の形が不正なため、元のチームデータの値で試合へ渡します: " + player_id)
				continue
			_write_player_state(raw as Dictionary, player)
	return result


# {
#   責務: [preview: 選んだ課題での特訓の結果を、状態を変えずに計算して予告を返します]
#   処理: [1: 状態の照合用ハッシュを作る; 2: 検証の失敗理由を集める; 3: 選手の状態があればレシピを選び、倍率つきの上がり幅と0〜5500に収めた後の値を計算する; 4: 技と型の候補を写す]
#   引数: [state: キャンペーンの状態; player_id: 対象選手ID; task_ids: 選んだ課題IDの一覧（1〜3個）]
#   戻り値: [TrainingPreview: 予告（検証に失敗すると validation_errors が空でない）]
#   副作用: [無し（状態は変えません）]
# }
func preview(state: CampaignState, player_id: String, task_ids: Array[StringName]) -> TrainingPreview:
	var result: TrainingPreview = TrainingPreview.new()
	result.player_id = player_id
	result.task_ids = task_ids.duplicate()
	if state == null:
		result.validation_errors = _validate(state, player_id, task_ids)
		return result
	result.state_hash = state_fingerprint(state)
	result.validation_errors = _validate(state, player_id, task_ids)
	if not state.player_campaign_states.has(player_id) or not state.player_campaign_states[player_id] is Dictionary:
		return result
	var player: Dictionary = state.player_campaign_states[player_id] as Dictionary
	if not _player_shape_ok(player):
		return result
	result.before_stats = _stats_of(player)
	result.after_stats = result.before_stats.duplicate(true)
	var recipe: TrainingRecipe = _recipes.recipe_for(task_ids)
	if recipe == null:
		return result
	result.recipe_id = recipe.id
	result.deterministic_roll_key = "%s|%s|%s" % [player_id, recipe.id, TrainingRecipe.key_of(task_ids)]
	result.fatigue_delta = recipe.fatigue_delta
	var bounds: Array[float] = StatScale.current_bounds()
	var low: int = roundi(bounds[0])
	var high: int = roundi(bounds[1])
	for key: String in recipe.stat_deltas:
		var base_delta: float = float(recipe.stat_deltas[key] as int)
		var delta: int = roundi(base_delta * _hooks.growth_multiplier(player_id, key))
		var before: int = whole_value(result.before_stats.get(key, 0))
		var after: int = clampi(before + delta, low, high)
		result.after_stats[key] = after
		# 表示の増減は、上限・下限で切った後の実際の増減（after_stats - before_stats）と同じにします。
		result.stat_deltas[key] = after - before
	for chance: Dictionary in recipe.skill_chances:
		result.possible_skills.append(chance.duplicate(true))
	result.possible_type_shift = recipe.type_shifts.duplicate(true)
	return result


# {
#   責務: [commit: 予告と現在の状態が一致する時だけ、特訓を確定して選手の状態へ保存します]
#   処理: [1: 予告の検証を確かめる（選手・課題・在庫・未特訓）; 2: 状態の照合用ハッシュを比べる; 3: 予告を作り直して内容が一致するか比べる; 4: 作業用の複製で消費・能力・技と型・疲労・特訓の記録を行う; 5: 全て成功した時だけ元の状態へ写す]
#   引数: [state: キャンペーンの状態; preview_value: preview が返した予告]
#   戻り値: [TrainingCommitResult: 成否・理由・適用した内容]
#   副作用: [成功した時だけ state を書き換えます（課題の消費・選手の能力・技・型・疲労・今週の特訓済みの記録）。失敗した時は何も変えません]
#   エラー: [予告の検証の失敗; 状態が予告の後に変わった（古い予告）; 予告の内容が現在の計算と違う; 差し込み口の失敗]
# }
func commit(state: CampaignState, preview_value: TrainingPreview) -> TrainingCommitResult:
	if state == null or preview_value == null:
		return TrainingCommitResult.failed("状態か予告がありません")
	var errors: Array[String] = _validate(state, preview_value.player_id, preview_value.task_ids)
	if not errors.is_empty():
		return TrainingCommitResult.failed(errors[0])
	if state_fingerprint(state) != preview_value.state_hash:
		return TrainingCommitResult.failed("予告が古いため確定できません（予告の後に状態が変わりました）")
	var fresh: TrainingPreview = preview(state, preview_value.player_id, preview_value.task_ids)
	if canonical_text(fresh.to_dictionary()) != canonical_text(preview_value.to_dictionary()):
		return TrainingCommitResult.failed("予告の内容が現在の計算と一致しません")
	var recipe: TrainingRecipe = _recipes.recipe_for(fresh.task_ids)
	if recipe == null:
		return TrainingCommitResult.failed("レシピが見つかりません")
	# 途中で失敗しても元の状態を変えないよう、作業用の複製で全ての処理を行います。
	var work: CampaignState = state.copy()
	var result: TrainingCommitResult = _apply(work, fresh, recipe)
	if not result.ok:
		return result
	state.assign_from(work)
	return result


# {
#   責務: [state_fingerprint: 特訓の結果に関わる状態を一つの文字列（ハッシュ）にまとめます]
#   処理: [1: 在庫と課題の由来・週・選手の状態などを辞書へ写す; 2: 整数と同じ値の実数を同じ文字列にして並べる; 3: SHA-256で固定長の文字列にする]
#   引数: [state: キャンペーンの状態]
#   戻り値: [String: 状態のハッシュ（16進の文字列）]
#   補足: [保存して読み直した後も同じ値になるよう、数値の型の違いは無視します]
# }
static func state_fingerprint(state: CampaignState) -> String:
	var inventory: Dictionary = {}
	for item_name: StringName in state.training_inventory:
		inventory[String(item_name)] = state.training_inventory[item_name]
	var tokens: Array = []
	for token: TrainingTaskToken in state.training_tokens:
		tokens.append({"task_id": String(token.task_id), "category": String(token.category),
			"source_player_id": token.source_player_id, "source_event_type": String(token.source_event_type),
			"source_match_id": token.source_match_id, "rarity": token.rarity, "earned_week": token.earned_week})
	var week: Dictionary = {
		"official_fixture_id": state.week.official_fixture_id,
		"practice_fixture_id": state.week.practice_fixture_id,
		"match_completed": state.week.match_completed,
		"trained": _string_list(state.week.trained_player_ids),
		"rested": _string_list(state.week.rested_player_ids),
		"notifications": state.week.pending_notifications,
	}
	var snapshot: Dictionary = {
		"campaign_id": state.campaign_id,
		"club_id": state.club_id,
		"competition_state_id": state.competition_state_id,
		"seed": str(state.seed),
		"season": state.season,
		"week_index": state.week_index,
		"week": week,
		"inventory": inventory,
		"tokens": tokens,
		"rewarded_match_ids": _string_list(state.rewarded_match_ids),
		"players": state.player_campaign_states,
		"club_state": state.club_state,
	}
	return canonical_text(snapshot).sha256_text()


# {
#   責務: [canonical_text: 値を、整数と同じ値の実数を同じ文字列にした順序の決まった文字列へ直します]
#   処理: [1: 辞書はキーの文字列順に並べる; 2: 配列は順に並べる; 3: 整数と同じ値の実数は整数の表記にする; 4: 文字列は引用符で囲む]
#   引数: [value: 変換する値（辞書・配列・数値・文字列・真偽・null）]
#   戻り値: [String: 順序の決まった文字列]
#   補足: [JSONで保存すると整数が実数に戻るため、型の違いを無視するためにこの表記を使います]
# }
static func canonical_text(value: Variant) -> String:
	if value is Dictionary:
		var pairs: Array = []
		for key: Variant in value as Dictionary:
			pairs.append([str(key), (value as Dictionary)[key]])
		pairs.sort_custom(func(a: Array, b: Array) -> bool: return str(a[0]) < str(b[0]))
		var parts: Array[String] = []
		for pair: Array in pairs:
			parts.append(JSON.stringify(str(pair[0])) + ":" + canonical_text(pair[1]))
		return "{" + ",".join(parts) + "}"
	if value is Array:
		var items: Array[String] = []
		for item: Variant in value as Array:
			items.append(canonical_text(item))
		return "[" + ",".join(items) + "]"
	if value is float:
		var number: float = value as float
		if is_finite(number) and floorf(number) == number and absf(number) < 1.0e15:
			return str(int(number))
		return str(number)
	if value is int:
		return str(value)
	if value is bool:
		return "true" if (value as bool) else "false"
	if value == null:
		return "null"
	if value is String or value is StringName:
		return JSON.stringify(str(value))
	return str(value)


# {
#   責務: [pick_type_shift: 型の抽選の一回の乱数から、候補を一つ選びます（候補は型名の昇順に並べ、確率の累積で選ぶ）]
#   処理: [1: 型名を昇順に並べる; 2: 確率を順に足し、乱数が累積未満になった最初の型を返す; 3: どれにも当たらなければ空を返す]
#   引数: [shifts: 型名から確率の辞書（確率の合計は1以下）; roll: 0以上1未満の乱数]
#   戻り値: [String: 選ばれた型名（当たらなければ空）]
# }
static func pick_type_shift(shifts: Dictionary, roll: float) -> String:
	var names: Array = shifts.keys()
	names.sort()
	var running: float = 0.0
	for type_name: Variant in names:
		running += shifts[type_name] as float
		if roll < running:
			return str(type_name)
	return ""


# {
#   責務: [whole_value: 保存の読み直しで実数になった能力値などを整数へ戻します]
#   処理: [1: 整数ならそのまま返す; 2: 有限な実数は四捨五入する; 3: 整数表記の文字列は数に直す; 4: それ以外は0]
#   引数: [value: 値]
#   戻り値: [int: 整数の値（変換できない時は0）]
# }
static func whole_value(value: Variant) -> int:
	if value is int:
		return value as int
	if value is float and is_finite(value as float):
		return roundi(value as float)
	if value is String and (value as String).is_valid_int():
		return (value as String).to_int()
	return 0


# {
#   責務: [_validate: 特訓の前提（選手・課題の個数・在庫・未特訓）を、この順に確かめて失敗理由の一覧を返します]
#   処理: [1: 状態・今週の状態・選手の状態の存在と形式を確かめる; 2: 課題が1〜3個か確かめる; 3: 課題が全て存在し、在庫が必要な個数以上か確かめる; 4: 今週まだ特訓していないか確かめる; 5: 差し込み口の特訓の可否（怪我中など）を確かめる]
#   引数: [state: キャンペーンの状態; player_id: 対象選手ID; task_ids: 選んだ課題ID]
#   戻り値: [Array[String]: 失敗理由の一覧（空なら実行できる）]
# }
func _validate(state: CampaignState, player_id: String, task_ids: Array[StringName]) -> Array[String]:
	var errors: Array[String] = []
	if state == null:
		errors.append("キャンペーンの状態がありません")
		return errors
	if player_id.is_empty() or not state.player_campaign_states.has(player_id):
		errors.append("選手の状態がありません: " + player_id)
		return errors
	if not state.player_campaign_states[player_id] is Dictionary or not _player_shape_ok(state.player_campaign_states[player_id] as Dictionary):
		errors.append("選手の状態の形式が不正です: " + player_id)
		return errors
	var count: int = task_ids.size()
	if count < 1 or count > MAX_TASK_COUNT:
		errors.append("課題は1〜3個で選んでください: %d個" % count)
		return errors
	var needed: Dictionary = {}
	for task_id: StringName in task_ids:
		if not _recipes.has_task(String(task_id)):
			errors.append("存在しない課題です: " + String(task_id))
			return errors
		needed[task_id] = (needed.get(task_id, 0) as int) + 1
	for task_id: StringName in needed:
		var available: int = state.training_inventory.get(task_id, 0) as int
		var required: int = needed[task_id] as int
		if available < required:
			errors.append("在庫が足りません: %s（必要 %d・在庫 %d）" % [String(task_id), required, available])
			return errors
	if not _campaign.can_train_player(state, player_id):
		errors.append("この選手は今週既に特訓済みです: " + player_id)
	var blocked: String = _hooks.training_blocked(state, player_id)
	if not blocked.is_empty():
		errors.append(blocked)
	return errors


# {
#   責務: [_apply: 作業用の複製へ特訓の全処理を順に行い、結果を返します（失敗時は呼び出し側が複製を捨てます）]
#   処理: [1: 課題を消費する; 2: 能力の値を保存済みの計算結果へ写す; 3: 技と型の抽選を行う; 4: 疲労の記録を行う; 5: 特訓の後の判定（怪我など）を行う; 6: 今週の特訓済みを記録する; 7: 結果を作る]
#   引数: [work: 作業用の複製の状態; fresh: 作り直した予告; recipe: 適用するレシピ]
#   戻り値: [TrainingCommitResult: 成功の結果、または差し込み口の失敗の結果]
#   副作用: [work を書き換えます（呼び出し側の元の状態には触れません）]
# }
func _apply(work: CampaignState, fresh: TrainingPreview, recipe: TrainingRecipe) -> TrainingCommitResult:
	var player_id: String = fresh.player_id
	var player: Dictionary = work.player_campaign_states[player_id] as Dictionary
	var stats_before: Dictionary = _stats_of(player)
	var type_before: String = str(player.get("player_type", ""))
	var consumed: Array[String] = []
	if recipe.consume:
		for task_id: StringName in fresh.task_ids:
			if not _consume_one(work, task_id):
				return TrainingCommitResult.failed("由来の課題が足りないため確定できません: " + String(task_id))
			consumed.append(String(task_id))
	var stats: Dictionary = player["stats"] as Dictionary
	for key: String in fresh.after_stats:
		stats[key] = whole_value(fresh.after_stats[key])
	var rng: RandomNumberGenerator = CampaignRandomStream.create(work.seed, work.season, work.week_index, StringName(ROLL_PREFIX + fresh.deterministic_roll_key))
	var skills: Array = player["skills"] as Array
	var applied: Array[String] = []
	for chance: Dictionary in recipe.skill_chances:
		# 同じ状態で同じ結果になるよう、当たりでも外れでも毎回一回ずつ抽選します。
		var roll: float = rng.randf()
		var skill_name: String = chance["skill"] as String
		if roll < (chance["chance"] as float) and not skills.has(skill_name):
			skills.append(skill_name)
			applied.append(skill_name)
	# 型の抽選は乱数を一回だけ引き、候補の確率の累積で一つを選びます（後ろの候補が前の当たりを上書きしないため）。
	var shift_roll: float = rng.randf()
	var chosen_type: String = pick_type_shift(recipe.type_shifts, shift_roll)
	var type_after: String = chosen_type if not chosen_type.is_empty() else type_before
	player["player_type"] = type_after
	var fatigue_error: Error = _hooks.apply_fatigue(player, fresh.fatigue_delta)
	if fatigue_error != OK:
		return TrainingCommitResult.failed("疲労の記録に失敗したため確定できません: " + error_string(fatigue_error))
	var after_error: Error = _hooks.after_training(work, player_id)
	if after_error != OK:
		return TrainingCommitResult.failed("特訓の後の判定に失敗したため確定できません: " + error_string(after_error))
	var marked: Error = _campaign.mark_player_trained(work, player_id)
	if marked != OK:
		return TrainingCommitResult.failed("特訓の記録に失敗したため確定できません: " + error_string(marked))
	return TrainingCommitResult.succeeded(player_id, recipe.id, consumed, stats_before, _stats_of(player), applied, type_before, type_after, whole_value(player.get("fatigue", 0)))


# {
#   責務: [_consume_one: 在庫から課題を1個消費し、由来のtokenを1件外します]
#   処理: [1: 同じIDのtokenを先頭から探す; 2: 見つかれば外す; 3: 在庫を1減らす]
#   引数: [work: 作業用の複製の状態; task_id: 消費する課題ID]
#   戻り値: [bool: 消費できた時は真]
#   副作用: [work の training_tokens と training_inventory を書き換えます]
# }
func _consume_one(work: CampaignState, task_id: StringName) -> bool:
	var index: int = -1
	for position: int in work.training_tokens.size():
		if work.training_tokens[position].task_id == task_id:
			index = position
			break
	if index < 0:
		return false
	var remaining: int = (work.training_inventory.get(task_id, 0) as int) - 1
	if remaining < 0:
		return false
	work.training_tokens.remove_at(index)
	work.training_inventory[task_id] = remaining
	return true


# {
#   責務: [_initial_player_state: 定義から選手の状態の初期値を作ります]
#   処理: [1: 全ての能力キーを元の生の値から整数にする; 2: 型と技を写す; 3: 疲労を0にする]
#   引数: [definition: 読み込み済みの選手定義]
#   戻り値: [Dictionary: stats・player_type・skills・fatigue を持つ辞書（JSONで保存できる値だけ）]
# }
func _initial_player_state(definition: PlayerDefinition) -> Dictionary:
	var stats: Dictionary = {}
	var contract: Dictionary = TeamContract.values()
	var defaults: float = (contract["scale"] as Dictionary)["player_default"] as float
	var fallback_keys: Dictionary = contract["stat_fallbacks"] as Dictionary
	var bounds: Array[float] = StatScale.current_bounds()
	for key: Variant in contract["stat_keys"] as Array:
		var name: String = str(key)
		var value: Variant = definition.raw.get(name, definition.raw.get(fallback_keys.get(name, ""), defaults))
		stats[name] = roundi(JsonValue.python_clamp(JsonValue.number(value, defaults), bounds[0], bounds[1]))
	return {"stats": stats, "player_type": definition.player_type, "skills": _string_list(definition.skills), "fatigue": 0}


# {
#   責務: [_write_player_state: 選手の状態の能力・型・技を、チームデータの生の値へ書き込みます]
#   処理: [1: 能力キーの正準名へ整数を書く（別名があれば同じ値へ揃える）; 2: 型の正準名を書く; 3: 技の正準名を書く]
#   引数: [raw: 複製したチームデータの生の値（書き換える）; player: キャンペーンの選手の状態]
#   戻り値: [void]
#   副作用: [raw の能力・PlayerType・Skills を書き換えます]
# }
func _write_player_state(raw: Dictionary, player: Dictionary) -> void:
	var stats: Dictionary = _stats_of(player)
	for key: String in stats:
		_write_raw(raw, key, stats[key])
	_write_raw(raw, "PlayerType", str(player.get("player_type", "")))
	_write_raw(raw, "Skills", _string_list(player.get("skills", [])))


# {
#   責務: [_write_raw: 正準名と、その別名の項目へ同じ値を書きます]
#   処理: [1: 正準名へ複製した値を書く; 2: 別名の項目が既にあれば同じ値へ揃える]
#   引数: [raw: 生の値の辞書; key: 正準名; value: 書く値]
#   戻り値: [void]
#   副作用: [raw を書き換えます]
# }
func _write_raw(raw: Dictionary, key: String, value: Variant) -> void:
	var aliases: Dictionary = TeamContract.values()["player_aliases"] as Dictionary
	raw[key] = (value as Array).duplicate(true) if value is Array else value
	for alias: Variant in aliases.get(key, []) as Array:
		if raw.has(alias):
			raw[alias] = (value as Array).duplicate(true) if value is Array else value


# {
#   責務: [_stats_of: 選手の状態から能力値の辞書（キーから整数）を複製して取り出します]
#   処理: [1: stats が辞書なら各値を整数にして写す; 2: 無ければ空を返す]
#   引数: [player: 選手の状態]
#   戻り値: [Dictionary: 能力キーから整数の辞書（新しい辞書）]
# }
func _stats_of(player: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var stats: Variant = player.get("stats", {})
	if stats is Dictionary:
		for key: Variant in stats as Dictionary:
			result[str(key)] = whole_value((stats as Dictionary)[key])
	return result


# {
#   責務: [_player_shape_ok: 選手の状態が特訓で使える形（stats・player_type・skills・fatigue）かを確かめます]
#   処理: [1: 各項目の型を確かめる; 2: 能力キーが全て揃っているか確かめる]
#   引数: [player: 選手の状態]
#   戻り値: [bool: 使える形なら真]
# }
func _player_shape_ok(player: Dictionary) -> bool:
	if not player.get("stats") is Dictionary or not player.get("player_type") is String:
		return false
	if not player.get("skills") is Array or not (player.get("fatigue") is int or player.get("fatigue") is float):
		return false
	var stats: Dictionary = player["stats"] as Dictionary
	for key: Variant in TeamContract.values()["stat_keys"] as Array:
		if not stats.has(str(key)):
			return false
		# 能力値は整数か有限の実数でなければ不正です（文字列や欠けた値を0として扱わない）。
		var value: Variant = stats[str(key)]
		if not (value is int or value is float):
			return false
		if value is float and not is_finite(JsonValue.number(value, NAN)):
			return false
	return true


# {
#   責務: [_string_list: 文字列の一覧（StringName・PackedStringArray を含む）を、新しい文字列の配列にします]
#   処理: [1: 各要素を文字列にして順に詰める]
#   引数: [values: 任意の一覧]
#   戻り値: [Array: 文字列だけの新しい配列（一覧でなければ空）]
# }
static func _string_list(values: Variant) -> Array:
	var result: Array = []
	if values is Array or values is PackedStringArray:
		for item: Variant in values:
			result.append(str(item))
	return result
