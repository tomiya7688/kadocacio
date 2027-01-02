# {
#   責務: [PlayerGenerator: 雛形と種から新規クラブの選手の一覧を作ります（選手ごとに能力・名前・年齢・潜在能力の乱数の流れを分けます）]
#   フィールド: [SUBSYSTEM_PREFIX: 乱数の流れの名前の接頭辞; ID_MATERIAL: 選手IDの材料の接頭辞; UUID_LENGTH: 選手IDの16進の桁数]
#   補足: [同じ種と同じ入力では同じ選手になります。選手を一人増やしても、前の選手の結果は変わりません（選手の番号ごとに流れを分けるため）。辞書の並びや時刻・OSの乱数は使いません]
# }
class_name PlayerGenerator
extends RefCounted

const SUBSYSTEM_PREFIX: String = "campaign/generate/player/"
const ID_MATERIAL: String = "kadocacio-campaign-player|"
const UUID_HEX_LENGTH: int = 32
const STAT_LOW: float = 0.0
const STAT_HIGH: float = 5500.0


# {
#   責務: [generate_roster: 雛形の先発の配置に従って、選手の一覧を作ります]
#   処理: [1: 契約の能力の一覧から、グループの既定値（fallback の先）を除いた個別の能力を求める; 2: 選手ごとに、目標の総合値（基準値×割合）を乱数で決める; 3: 能力の平均を目標に合わせ、位置の偏りと散らばりを加えて整数にする; 4: 潜在能力・年齢・名前を選手ごとの流れから決める; 5: 選手IDを種と番号から作る]
#   引数: [template: 雛形の辞書（CampaignTemplateCatalog の検査済み）; names: 名前の候補（検査済み）; campaign_seed: 乱数の基になる整数; reference_overall: 基準の総合値（下位リーグのクラブの平均。0〜overall_max）; overall_max: 総合値の上限（移籍の係数の overall_max と同じ）]
#   戻り値: [GeneratedRoster: 選手の一覧（失敗時は理由つき）]
#   副作用: [無し]
# }
static func generate_roster(template: Dictionary, names: NamePoolCatalog, campaign_seed: int, reference_overall: float, overall_max: float) -> GeneratedRoster:
	if reference_overall <= 0.0 or overall_max <= 0.0:
		return GeneratedRoster.failure("基準の総合値が正しくありません")
	var contract: Dictionary = TeamContract.values()
	if contract.is_empty():
		return GeneratedRoster.failure("チームデータの契約が読めません")
	var stat_keys: Array = contract["stat_keys"] as Array
	var group_keys: Dictionary = _group_keys(contract)
	var generated_keys: Array[String] = []
	for key: Variant in stat_keys:
		if not group_keys.has(str(key)):
			generated_keys.append(str(key))
	var default_value: float = ((contract["scale"] as Dictionary)["player_default"]) as float
	var players: Array[Dictionary] = []
	var slots: Array = template.get("slots", []) as Array
	for index: int in slots.size():
		var slot: Dictionary = slots[index] as Dictionary
		var player: Dictionary = _generate_player(index, slot, template, names, campaign_seed, reference_overall, overall_max, generated_keys, stat_keys.size(), group_keys.size(), default_value)
		players.append(player)
	return GeneratedRoster.of(players)


# {
#   責務: [_generate_player: 一人分の選手を作ります]
#   処理: [1: 選手ごとの流れを作る（能力・名前・年齢・潜在能力）; 2: 目標の総合値を割合から決める; 3: 能力の平均を目標に合わせる値を求める; 4: 位置の偏りと散らばりを加えて整数の能力にする; 5: 潜在能力・年齢・名前・IDを決める]
#   引数: [index: 選手の番号（0始まり。流れと IDを分ける鍵）; slot: 先発の配置（position・starter・number・x・y・type）; template: 雛形; names: 名前の候補; campaign_seed: 種; reference_overall: 基準の総合値; overall_max: 総合値の上限; generated_keys: 生成する能力の名前; total_keys: 契約の能力の数（グループを含む）; group_count: グループの数（既定値で数える）; default_value: 能力の既定値]
#   戻り値: [Dictionary: 選手の辞書]
# }
static func _generate_player(index: int, slot: Dictionary, template: Dictionary, names: NamePoolCatalog, campaign_seed: int, reference_overall: float, overall_max: float, generated_keys: Array[String], total_keys: int, group_count: int, default_value: float) -> Dictionary:
	var prefix: String = SUBSYSTEM_PREFIX + str(index) + "/"
	var attribute_rng: RandomNumberGenerator = CampaignRandomStream.create(campaign_seed, 0, 0, StringName(prefix + "attributes"))
	var potential_rng: RandomNumberGenerator = CampaignRandomStream.create(campaign_seed, 0, 0, StringName(prefix + "potential"))
	var age_rng: RandomNumberGenerator = CampaignRandomStream.create(campaign_seed, 0, 0, StringName(prefix + "age"))
	var name_rng: RandomNumberGenerator = CampaignRandomStream.create(campaign_seed, 0, 0, StringName(prefix + "name"))
	var position: String = str(slot["position"])
	var overall_range: Dictionary = template["overall"] as Dictionary
	var ratio: float = lerpf(overall_range["min_ratio"] as float, overall_range["max_ratio"] as float, attribute_rng.randf())
	var target: float = reference_overall * ratio
	var stats: Dictionary = _stats(attribute_rng, template, position, target, overall_max, generated_keys, total_keys, group_count, default_value)
	var potential_range: Dictionary = template["potential"] as Dictionary
	var potential: float = snappedf(lerpf(potential_range["min"] as float, potential_range["max"] as float, potential_rng.randf()), 0.000001)
	var age: int = _age(age_rng, template["age"] as Array)
	return {
		"index": index,
		"player_id": _player_id(campaign_seed, index),
		"name": _name(name_rng, names),
		"position": position,
		"number": JsonValue.integer(slot["number"]),
		"starter": (slot["starter"] as bool),
		"x": JsonValue.integer(slot["x"]),
		"y": JsonValue.integer(slot["y"]),
		"player_type": str(slot["type"]),
		"age": age,
		"potential": potential,
		"target_overall": target,
		"stats": stats,
	}


# {
#   責務: [_stats: 目標の総合値に合うように、位置の偏りと散らばりを加えた能力の整数の辞書を作ります]
#   処理: [1: 生成する能力の平均が目標になる値を求める（グループの既定値の分を差し引く）; 2: 能力ごとに偏り（位置の強調は正、他は負で合計0）と乱数の散らばり（合計0）を加える; 3: 0〜5500に収めて整数にする]
#   引数: [rng: 能力の乱数の流れ; template: 雛形（偏りと散らばり）; position: 位置; target: 目標の総合値（0〜overall_max）; overall_max: 総合値の上限; generated_keys: 生成する能力の名前; total_keys: 契約の能力の数; group_count: グループの数; default_value: 既定値]
#   戻り値: [Dictionary: 能力の名前から整数]
# }
static func _stats(rng: RandomNumberGenerator, template: Dictionary, position: String, target: float, overall_max: float, generated_keys: Array[String], total_keys: int, group_count: int, default_value: float) -> Dictionary:
	var scale_to_stats: float = STAT_HIGH / overall_max
	var total_mean: float = target * scale_to_stats
	var generated_count: int = generated_keys.size()
	# 総合値は契約の能力の全体（グループは既定値）の平均なので、生成する能力の平均をそこから求めます。
	var mean: float = (total_mean * float(total_keys) - default_value * float(group_count)) / float(generated_count)
	var profile: Dictionary = (template["position_profiles"] as Dictionary)[position] as Dictionary
	var favored: Dictionary = {}
	for name: Variant in profile["stats"] as Array:
		favored[str(name)] = true
	var favored_count: int = 0
	for key: String in generated_keys:
		if favored.has(key):
			favored_count += 1
	var bonus: float = profile["bonus"] as float
	var spread: float = template["spread"] as float
	var noises: Array[float] = []
	var noise_sum: float = 0.0
	for key: String in generated_keys:
		var noise: float = (rng.randf() * 2.0 - 1.0) * spread
		noises.append(noise)
		noise_sum += noise
	var noise_mean: float = noise_sum / float(generated_count)
	var result: Dictionary = {}
	for index: int in generated_keys.size():
		var key: String = generated_keys[index]
		var tilt: float = bonus if favored.has(key) else -bonus * float(favored_count) / float(generated_count - favored_count)
		var value: float = mean + tilt + noises[index] - noise_mean
		result[key] = int(roundf(clampf(value, STAT_LOW, STAT_HIGH)))
	return result


# {
#   責務: [_age: 年齢の区分の重みに従って年齢を一つ決めます]
#   処理: [1: 重みの合計を求める; 2: 乱数で区分を選ぶ; 3: 区分の範囲から年齢を選ぶ]
#   引数: [rng: 年齢の乱数の流れ; bands: 年齢の区分（min・max・weight）]
#   戻り値: [int: 年齢（年）]
# }
static func _age(rng: RandomNumberGenerator, bands: Array) -> int:
	var total: float = 0.0
	for band: Variant in bands:
		total += JsonValue.number((band as Dictionary)["weight"], 0.0)
	var pick: float = rng.randf() * total
	var cumulative: float = 0.0
	for band: Variant in bands:
		var item: Dictionary = band as Dictionary
		cumulative += JsonValue.number(item["weight"], 0.0)
		if pick < cumulative:
			return rng.randi_range(JsonValue.integer(item["min"]), JsonValue.integer(item["max"]))
	var last: Dictionary = bands[bands.size() - 1] as Dictionary
	return rng.randi_range(JsonValue.integer(last["min"]), JsonValue.integer(last["max"]))


# {
#   責務: [_name: 姓と名の候補から架空の名前を一つ作ります]
#   処理: [1: 姓を一つ選ぶ; 2: 名を一つ選ぶ; 3: 続けて一つの文字列にする]
#   引数: [rng: 名前の乱数の流れ; names: 名前の候補]
#   戻り値: [String: 姓と名の続き]
# }
static func _name(rng: RandomNumberGenerator, names: NamePoolCatalog) -> String:
	var family: String = names.family_names[rng.randi_range(0, names.family_names.size() - 1)]
	var given: String = names.given_names[rng.randi_range(0, names.given_names.size() - 1)]
	return family + given


# {
#   責務: [_player_id: 種と選手の番号から、UUIDの形の安定した選手IDを作ります]
#   処理: [1: 材料の文字列を作る; 2: SHA-256の16進を得る; 3: 先頭32桁を8-4-4-4-12の形にする]
#   引数: [campaign_seed: 種; index: 選手の番号]
#   戻り値: [String: 選手ID（小文字の16進）]
# }
static func _player_id(campaign_seed: int, index: int) -> String:
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update((ID_MATERIAL + str(campaign_seed) + "|" + str(index)).to_utf8_buffer())
	var hex: String = context.finish().hex_encode().substr(0, UUID_HEX_LENGTH)
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20, 12)]


# {
#   責務: [_group_keys: 契約の能力のうち、グループの既定値（fallback の先）の名前を集めます]
#   処理: [1: stat_fallbacks の値を集める; 2: 名前の辞書にする]
#   引数: [contract: チームデータの契約]
#   戻り値: [Dictionary: グループの名前の集合]
# }
static func _group_keys(contract: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var fallbacks: Dictionary = contract.get("stat_fallbacks", {}) as Dictionary
	for key: Variant in fallbacks:
		result[str(fallbacks[key])] = true
	return result
