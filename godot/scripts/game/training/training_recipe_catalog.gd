# {
#   責務: [TrainingRecipeCatalog: 特訓のレシピの一覧を読み、全ての項目を検証して保持します。存在しない能力・技・型・課題を含むレシピは起動時に拒否します]
#   フィールド: [DEFAULT_PATH: 配布版のレシピの場所; _tasks: 存在する課題IDの集合; _exact: 課題の多重集合の一意の文字列からレシピへの辞書; _generic: 課題の個数（1〜3）から汎用のレシピへの辞書]
#   補足: [能力キー・技・型は data/team_contract.json の正準名だけを許します。汎用の1・2・3個は必ず定義させ、個数だけで必ず1件に決まるようにします]
# }
class_name TrainingRecipeCatalog
extends RefCounted

const DEFAULT_PATH: String = "res://data/game/training_recipes.json"
const FORMAT_VERSION: int = 1
const TASK_COUNT_MIN: int = 1
const TASK_COUNT_MAX: int = 3
const GENERIC_PREFIX: String = "generic_"
const FATIGUE_LIMIT: int = 100
const TOP_KEYS: Array[String] = ["format_version", "note", "generic", "recipes"]
const RECIPE_KEYS: Array[String] = ["id", "requires", "consume", "stat_deltas", "fatigue_delta", "skill_chance", "type_shift"]
const GENERIC_KEYS: Array[String] = ["consume", "stat_deltas", "fatigue_delta", "skill_chance", "type_shift"]
const SKILL_KEYS: Array[String] = ["skill", "chance"]

var _tasks: Dictionary = {}
var _recipes: Array[TrainingRecipe] = []
var _exact: Dictionary = {}
var _generic: Dictionary = {}


# {
#   責務: [load_from_path: 指定の場所のJSONを読み、レシピの一覧を検証して作ります]
#   処理: [1: ファイルの有無を確かめる; 2: 文字列として読み parse へ渡す]
#   引数: [path: 読むJSONの場所（res://で始まる）; tasks: 検証に使う課題カタログ]
#   戻り値: [Dictionary: ok（成功の真偽）・catalog（成功時のカタログ、失敗時はnull）・error（失敗の理由）]
#   エラー: [ファイルが無い: 読み込みの理由; 中身が不正: parseの理由]
# }
static func load_from_path(path: String, tasks: TrainingTaskCatalog) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("レシピのファイルが見つかりません: " + path)
	return parse(FileAccess.get_file_as_string(path), tasks)


# {
#   責務: [parse: JSON文字列からレシピのカタログを作り、課題・能力・技・型・数値の範囲を全て検証します]
#   処理: [1: 形式版と未知の項目を確かめる; 2: 汎用の1・2・3個を読む; 3: 特別なレシピを一件ずつ読み、ID・課題の組み合わせの重複を確かめる; 4: 検証済みの項目だけでカタログを作る]
#   引数: [text: レシピのJSON文字列; tasks: 課題カタログ（存在する課題IDの集合として使う）]
#   戻り値: [Dictionary: ok・catalog（失敗時null）・error（失敗の理由）]
#   エラー: [JSONが不正; 形式版が違う; 未知の項目; 汎用の1・2・3個の欠落; 存在しない課題・能力キー・技・型; 数値の範囲外; 同じ課題の組み合わせの重複]
# }
static func parse(text: String, tasks: TrainingTaskCatalog) -> Dictionary:
	var payload: Variant = JSON.parse_string(text)
	if not payload is Dictionary:
		return _failure("レシピのJSONがオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	for key: Variant in data:
		if not TOP_KEYS.has(str(key)):
			return _failure("レシピに未知の項目があります: " + str(key))
	if _whole(data.get("format_version")) != FORMAT_VERSION:
		return _failure("レシピの形式版が対応していません")
	var catalog: TrainingRecipeCatalog = TrainingRecipeCatalog.new()
	for entry: TrainingTaskEntry in tasks.entries():
		catalog._tasks[String(entry.id)] = true
	var generic_result: Dictionary = catalog._read_generic(data.get("generic"))
	if not generic_result["ok"]:
		return generic_result
	var recipes_value: Variant = data.get("recipes")
	if not recipes_value is Array:
		return _failure("レシピにrecipesの配列がありません")
	var seen_ids: Dictionary = {}
	for item: Variant in recipes_value as Array:
		var recipe_result: Dictionary = catalog._read_recipe(item)
		if not recipe_result["ok"]:
			return recipe_result
		var recipe: TrainingRecipe = recipe_result["recipe"] as TrainingRecipe
		if seen_ids.has(recipe.id):
			return _failure("レシピのIDが重複しています: " + recipe.id)
		seen_ids[recipe.id] = true
		var key: String = TrainingRecipe.key_of(recipe.requires)
		if catalog._exact.has(key):
			return _failure("同じ課題の組み合わせのレシピが重複しています: " + recipe.id)
		catalog._exact[key] = recipe
		catalog._recipes.append(recipe)
	return {"ok": true, "catalog": catalog, "error": ""}


# {
#   責務: [has_task: 課題IDが課題カタログに存在するかを返します]
#   処理: [1: 課題の集合を引く]
#   引数: [task_id: 課題ID]
#   戻り値: [bool: 存在すれば真]
# }
func has_task(task_id: String) -> bool:
	return _tasks.has(task_id)


# {
#   責務: [recipe_for: 選んだ課題に対応するレシピを、並びに依らず一件返します（特別な組み合わせを優先し、無ければ個数の汎用）]
#   処理: [1: 個数が1〜3の外なら null; 2: 多重集合の文字列で特別なレシピを探す; 3: 無ければ個数の汎用を使う; 4: 複製を返す]
#   引数: [task_ids: 選んだ課題IDの一覧（並びは問わない）]
#   戻り値: [TrainingRecipe: 対応するレシピの複製（個数が範囲外なら null）]
# }
func recipe_for(task_ids: Array[StringName]) -> TrainingRecipe:
	var count: int = task_ids.size()
	if count < TASK_COUNT_MIN or count > TASK_COUNT_MAX:
		return null
	var key: String = TrainingRecipe.key_of(task_ids)
	if _exact.has(key):
		return (_exact[key] as TrainingRecipe).copy()
	return (_generic[count] as TrainingRecipe).copy()


# {
#   責務: [recipes: 特別なレシピの一覧を複製で返します（汎用は含みません）]
#   処理: [1: 保持順に複製を詰める]
#   引数: []
#   戻り値: [Array[TrainingRecipe]: 特別なレシピの複製の一覧]
# }
func recipes() -> Array[TrainingRecipe]:
	var result: Array[TrainingRecipe] = []
	for recipe: TrainingRecipe in _recipes:
		result.append(recipe.copy())
	return result


# {
#   責務: [_read_generic: 汎用の1・2・3個のレシピを読み、個数ごとに保持します]
#   処理: [1: 辞書であることと未知の項目を確かめる; 2: 1・2・3の全てがあるか確かめる; 3: 各個数の項目を検証して汎用として保持する]
#   引数: [value: JSONの generic の値]
#   戻り値: [Dictionary: ok・error（失敗時の理由）]
#   副作用: [成功時は _generic を満たします]
# }
func _read_generic(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("レシピにgenericの辞書がありません")
	var generic_dict: Dictionary = value as Dictionary
	for key: Variant in generic_dict:
		if not ["1", "2", "3"].has(str(key)):
			return _failure("汎用のレシピは1・2・3個だけです: " + str(key))
	for count: int in range(TASK_COUNT_MIN, TASK_COUNT_MAX + 1):
		var key: String = str(count)
		if not generic_dict.get(key) is Dictionary:
			return _failure("汎用の" + key + "個のレシピがありません")
		var body_result: Dictionary = _read_body(generic_dict[key] as Dictionary, GENERIC_KEYS, "generic." + key)
		if not body_result["ok"]:
			return body_result
		var recipe: TrainingRecipe = body_result["recipe"] as TrainingRecipe
		recipe.id = GENERIC_PREFIX + key
		recipe.generic = true
		_generic[count] = recipe
	return {"ok": true, "error": ""}


# {
#   責務: [_read_recipe: 特別なレシピの1件を読み、課題の組み合わせとIDを検証します]
#   処理: [1: 辞書であることを確かめる; 2: IDが空でなく汎用の接頭辞を持たないか確かめる; 3: requiresが1〜3件で、全て存在する課題か確かめる; 4: 残りの項目を _read_body で検証する]
#   引数: [item: JSONの1件]
#   戻り値: [Dictionary: ok・recipe（成功時）・error（失敗時）]
# }
func _read_recipe(item: Variant) -> Dictionary:
	if not item is Dictionary:
		return _failure("レシピの項目が辞書ではありません")
	var source: Dictionary = item as Dictionary
	var id_value: Variant = source.get("id")
	if not id_value is String or (id_value as String).is_empty():
		return _failure("レシピのidが空の文字列ではありません")
	var id: String = id_value as String
	if id.begins_with(GENERIC_PREFIX):
		return _failure("レシピのidに汎用の接頭辞は使えません: " + id)
	var requires_value: Variant = source.get("requires")
	if not requires_value is Array or (requires_value as Array).is_empty() or (requires_value as Array).size() > TASK_COUNT_MAX:
		return _failure("レシピの課題は1〜3個の配列で書いてください: " + id)
	var requires: Array[String] = []
	for task_value: Variant in requires_value as Array:
		if not task_value is String:
			return _failure("レシピの課題IDが文字列ではありません: " + id)
		if not _tasks.has(task_value as String):
			return _failure("存在しない課題です（レシピ " + id + "）: " + str(task_value))
		requires.append(task_value as String)
	var body_result: Dictionary = _read_body(source, RECIPE_KEYS, id)
	if not body_result["ok"]:
		return body_result
	var recipe: TrainingRecipe = body_result["recipe"] as TrainingRecipe
	recipe.id = id
	requires.sort()
	recipe.requires = requires
	return {"ok": true, "recipe": recipe, "error": ""}


# {
#   責務: [_read_body: レシピの効果の部分（消費・能力の上がり幅・疲労・技・型）を検証して作ります]
#   処理: [1: 未知の項目を拒否する; 2: 消費は真偽値（省略時は真）; 3: 能力キーが正準名で整数の範囲内か確かめる; 4: 疲労の整数を確かめる; 5: 技の抽選を技名・確率で確かめる; 6: 型の抽選を型名・確率で確かめる]
#   引数: [source: 検証するレシピの辞書; allowed: 許す項目名の一覧; path: エラー表示用の場所]
#   戻り値: [Dictionary: ok・recipe（成功時。IDと課題は呼び出し側が入れる）・error（失敗時の理由）]
# }
func _read_body(source: Dictionary, allowed: Array[String], path: String) -> Dictionary:
	for key: Variant in source:
		if not allowed.has(str(key)):
			return _failure(path + " に未知の項目があります: " + str(key))
	var recipe: TrainingRecipe = TrainingRecipe.new()
	if source.has("consume"):
		if not source["consume"] is bool:
			return _failure(path + ".consume は真偽値で書いてください")
		recipe.consume = source["consume"] as bool
	var deltas_value: Variant = source.get("stat_deltas")
	if not deltas_value is Dictionary:
		return _failure(path + ".stat_deltas が辞書ではありません")
	var stat_keys: Array = TeamContract.values()["stat_keys"] as Array
	var bounds: Array[float] = StatScale.current_bounds()
	var limit: int = int(bounds[1] - bounds[0])
	for stat_key: Variant in deltas_value as Dictionary:
		var name: String = str(stat_key)
		if not stat_keys.has(name):
			return _failure(path + " に存在しない能力キーがあります: " + name)
		var delta: Variant = _whole((deltas_value as Dictionary)[stat_key])
		if delta == null or absi(delta as int) > limit:
			return _failure(path + "." + name + " は範囲内の整数で書いてください")
		recipe.stat_deltas[name] = delta
	if source.has("fatigue_delta"):
		var fatigue: Variant = _whole(source["fatigue_delta"])
		if fatigue == null or absi(fatigue as int) > FATIGUE_LIMIT:
			return _failure(path + ".fatigue_delta は -100〜100 の整数で書いてください")
		recipe.fatigue_delta = fatigue as int
	var skill_result: Dictionary = _read_skill_chances(source.get("skill_chance", []), path)
	if not skill_result["ok"]:
		return skill_result
	recipe.skill_chances = skill_result["chances"] as Array[Dictionary]
	var type_result: Dictionary = _read_type_shifts(source.get("type_shift", {}), path)
	if not type_result["ok"]:
		return type_result
	recipe.type_shifts = type_result["shifts"] as Dictionary
	return {"ok": true, "recipe": recipe, "error": ""}


# {
#   責務: [_read_skill_chances: 技の抽選の配列を検証します]
#   処理: [1: 配列であることを確かめる; 2: 各項目の項目名を確かめる; 3: 技名が契約の技一覧にあり重複しないか確かめる; 4: 確率が0〜1の数かを確かめる]
#   引数: [value: JSONの skill_chance の値; path: エラー表示用の場所]
#   戻り値: [Dictionary: ok・chances（成功時の技の抽選の配列）・error]
# }
func _read_skill_chances(value: Variant, path: String) -> Dictionary:
	var chances: Array[Dictionary] = []
	if not value is Array:
		return _failure(path + ".skill_chance は配列で書いてください")
	var skills: Array = TeamContract.values()["skills"] as Array
	var seen: Dictionary = {}
	for item: Variant in value as Array:
		if not item is Dictionary:
			return _failure(path + ".skill_chance の項目が辞書ではありません")
		var entry: Dictionary = item as Dictionary
		for key: Variant in entry:
			if not SKILL_KEYS.has(str(key)):
				return _failure(path + ".skill_chance に未知の項目があります: " + str(key))
		var skill_name: Variant = entry.get("skill")
		if not skill_name is String or not skills.has(skill_name as String):
			return _failure(path + " に存在しない技があります: " + str(skill_name))
		if seen.has(skill_name as String):
			return _failure(path + " の技が重複しています: " + (skill_name as String))
		seen[skill_name as String] = true
		var chance: Variant = _unit_number(entry.get("chance"))
		if chance == null:
			return _failure(path + ".skill_chance の確率は0〜1の数で書いてください")
		chances.append({"skill": skill_name as String, "chance": chance as float})
	return {"ok": true, "chances": chances, "error": ""}


# {
#   責務: [_read_type_shifts: 型の抽選の辞書を検証します]
#   処理: [1: 辞書であることを確かめる; 2: 型名が契約の型一覧にあるか確かめる; 3: 確率が0〜1の数かを確かめる; 4: 確率の合計が1以下か確かめる]
#   引数: [value: JSONの type_shift の値; path: エラー表示用の場所]
#   戻り値: [Dictionary: ok・shifts（成功時の型名から確率の辞書）・error]
# }
func _read_type_shifts(value: Variant, path: String) -> Dictionary:
	if not value is Dictionary:
		return _failure(path + ".type_shift は辞書で書いてください")
	var types: Array = TeamContract.values()["player_types"] as Array
	var shifts: Dictionary = {}
	var total: float = 0.0
	for type_name: Variant in value as Dictionary:
		var name: String = str(type_name)
		if not types.has(name):
			return _failure(path + " に存在しない型があります: " + name)
		var chance: Variant = _unit_number((value as Dictionary)[type_name])
		if chance == null:
			return _failure(path + ".type_shift の確率は0〜1の数で書いてください")
		shifts[name] = chance as float
		total += chance as float
	# 型の抽選は一回の乱数で選ぶため、確率の合計は1以下でなければなりません。
	if total > 1.0 + 0.000001:
		return _failure(path + ".type_shift の確率の合計は1以下で書いてください")
	return {"ok": true, "shifts": shifts, "error": ""}


# {
#   責務: [_whole: JSONの数値を整数へ戻します（1.0 は 1、小数部のある値は拒否）]
#   処理: [1: 整数ならそのまま返す; 2: 有限な実数で小数部が無ければ整数へ変える; 3: それ以外は null]
#   引数: [value: JSONの値]
#   戻り値: [Variant: 整数（変換できない時は null）]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float:
		var number: float = value as float
		if is_finite(number) and floorf(number) == number and absf(number) < 1.0e15:
			return int(number)
	return null


# {
#   責務: [_unit_number: 0以上1以下の有限な数を、実数として取り出します]
#   処理: [1: 整数か実数かを確かめる; 2: 有限で0〜1の範囲かを確かめる]
#   引数: [value: JSONの値]
#   戻り値: [Variant: 0〜1の実数（範囲外や数でない時は null）]
# }
static func _unit_number(value: Variant) -> Variant:
	if not (value is int or value is float):
		return null
	var number: float = value as float
	if not is_finite(number) or number < 0.0 or number > 1.0:
		return null
	return number


# {
#   責務: [_failure: 失敗の結果の辞書を作ります]
#   処理: [1: 成功の真偽を偽にし、カタログを無しにして理由を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・catalog=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "catalog": null, "error": message}
