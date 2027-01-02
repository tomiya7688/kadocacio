# {
#   責務: [MatchTaskRewardService: 試合の自クラブのイベントから、決定論的に育成用の課題tokenを作り、キャンペーンの在庫へ加えます]
#   フィールド: [BASE_COUNT: 同格で取得する基準の数; MIN_COUNT・MAX_COUNT: 取得数の下限と上限; RATIO_MIN・RATIO_MAX: 強さの比を収める範囲; PRACTICE_FACTOR: 練習試合の取得数の係数; _catalog: 課題カタログ]
#   補足: [試合エンジンには手を入れません。入力は自クラブのイベントの辞書（event_type・team_id・player_id・metadataを持つ）と試合の辞書（match_id・own_team_id）です]
# }
class_name MatchTaskRewardService
extends RefCounted

const BASE_COUNT: int = 3
const MIN_COUNT: int = 1
const MAX_COUNT: int = 6
const RATIO_MIN: float = 0.75
const RATIO_MAX: float = 1.75
const PRACTICE_FACTOR: float = 0.8
const SUBSYSTEM_PREFIX: String = "match_task_reward:"

var _catalog: TrainingTaskCatalog = null


# {
#   責務: [_init: 課題カタログを受け取って保持します]
#   処理: [1: カタログを保持する]
#   引数: [catalog: 課題カタログ（データから読んだもの）]
#   戻り値: [void: 報酬を作る準備をします]
# }
func _init(catalog: TrainingTaskCatalog) -> void:
	_catalog = catalog


# {
#   責務: [build_rewards: 試合の結果とイベントから、自クラブの課題tokenを決定論的に作ります]
#   処理: [1: match_idかown_team_idが空なら空を返す; 2: 自クラブの選手が関わったイベントだけを入力の順に抜き出す; 3: イベントから候補を集計し、一致したイベントが無ければ空を返す; 4: 相手の強さの比を0.75〜1.75に収める; 5: 基準の数に比と公式戦か練習試合かの係数と報酬の倍率（公式戦は1.0。#168）を掛けた数を作る（公式戦は1〜6に収める。練習試合は端数を試合IDの抽選で丸め、下限を置かない）。どちらも一致したイベント数で上限を抑える; 6: 候補の重みに、レア度の段階だけ強さの比を掛ける（重みが0以下か有限でない候補は除き、残りが無ければ空を返す）; 7: 試合と週に対応する乱数の流れで、重みに応じて候補を選ぶ; 8: 選んだ候補からtokenを作る]
#   引数: [result: 試合の辞書（match_id・own_team_id）; events: 試合のイベントの辞書の配列（発生順。team_id・player_id・event_type・metadataを持つ）; context: 報酬の条件]
#   戻り値: [Array[TrainingTaskToken]: 取得したtokenの一覧（取得が無ければ空）]
#   補足: [相手だけのイベントや選手の無いイベントからは、自クラブのtokenを作りません。表示用の文章は読みません]
# }
func build_rewards(result: Dictionary, events: Array[Dictionary], context: RewardContext) -> Array[TrainingTaskToken]:
	var tokens: Array[TrainingTaskToken] = []
	var match_id: String = str(result.get("match_id", ""))
	var own_team_id: String = str(result.get("own_team_id", ""))
	if match_id.is_empty() or own_team_id.is_empty():
		return tokens
	var own_events: Array[Dictionary] = _own_events(events, own_team_id)
	var candidates: Array[TrainingRewardCandidate] = TrainingRewardCandidates.build(_catalog, own_events)
	var matched: int = TrainingRewardCandidates.matched_event_count(_catalog, own_events)
	if candidates.is_empty() or matched == 0:
		return tokens
	var ratio: float = _strength_ratio(context)
	var type_factor: float = 1.0 if context.is_official else PRACTICE_FACTOR
	# 強い相手ほど、練習試合ほど取得数が変わります。一致したイベントより多くは取れません。
	var count: int = _count_for(context, match_id, matched, ratio, type_factor)
	var usable: Array[TrainingRewardCandidate] = []
	var weights: Array[float] = []
	var total: float = 0.0
	for candidate: TrainingRewardCandidate in candidates:
		# レア度が上がるほど、強さの比の効きが強くなります（レア度1は比の影響を受けません）。
		var weight: float = candidate.weight * pow(ratio, float(candidate.entry.rarity - 1))
		# 重みが0以下、または品質が有限でないため重みが有限でない候補は、抽選から除きます。
		if not is_finite(weight) or weight <= 0.0:
			continue
		usable.append(candidate)
		weights.append(weight)
		total += weight
	# 使える候補が無い、または合計が有限でなければ、課題は0個です。
	if usable.is_empty() or not is_finite(total):
		return tokens
	var rng: RandomNumberGenerator = CampaignRandomStream.create(context.campaign_seed, context.season, context.week_index, StringName(SUBSYSTEM_PREFIX + match_id))
	for draw_number: int in range(count):
		var index: int = _pick_index(weights, total, rng.randf() * total)
		tokens.append(_token_for(usable[index], match_id, context.week_index))
	return tokens


# {
#   責務: [apply_rewards: 取得したtokenを、キャンペーンの由来の一覧と在庫の個数へ加えます]
#   処理: [1: 各tokenの複製を由来の一覧へ追加する; 2: 同じ課題の在庫の個数を1増やす]
#   引数: [state: 加える対象のキャンペーンの状態; rewards: build_rewardsが作ったtokenの一覧]
#   戻り値: [void: 状態を書き換えます]
#   副作用: [state.training_tokens と state.training_inventory だけを変えます（公式順位や支持率には触れません）]
# }
func apply_rewards(state: CampaignState, rewards: Array[TrainingTaskToken]) -> void:
	for token: TrainingTaskToken in rewards:
		state.training_tokens.append(token.copy())
		var current: int = state.training_inventory.get(token.task_id, 0) as int
		state.training_inventory[token.task_id] = current + 1


# {
#   責務: [_own_events: 自クラブの選手が関わったイベントだけを、入力の順のまま抜き出します]
#   処理: [1: team_idが自クラブか確かめる; 2: player_idとevent_typeが空でないか確かめる; 3: 条件を満たすものを複製して追加する]
#   引数: [events: 試合のイベントの辞書の配列; own_team_id: 自クラブのチームID]
#   戻り値: [Array[Dictionary]: 自クラブのイベントの複製]
# }
func _own_events(events: Array[Dictionary], own_team_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event: Dictionary in events:
		if str(event.get("team_id", "")) != own_team_id:
			continue
		# 選手が特定できないイベントは、由来の無いtokenになるため使いません。
		if str(event.get("player_id", "")).is_empty() or str(event.get("event_type", "")).is_empty():
			continue
		result.append(event.duplicate(true))
	return result


# {
#   責務: [_strength_ratio: 相手の強さと自クラブの強さの比を、報酬用の範囲に収めます]
#   処理: [1: 自クラブの強さが0以下なら同格の1.0を返す; 2: 相手÷自クラブの比を0.75〜1.75に収める]
#   引数: [context: 報酬の条件]
#   戻り値: [float: 強さの比（0.75〜1.75）]
# }
# {
#   責務: [_count_for: 取得する課題の数を決めます。公式戦は従来どおり四捨五入して下限と上限に収め、練習試合は端数を試合IDから決まる抽選で切り上げ・切り捨てします（平均が倍率どおりになるように、下限は置きません）]
#   処理: [1: 基準の数に比・係数・報酬の倍率を掛けた実数を作る; 2: 公式戦なら四捨五入して下限と上限に収める; 3: 練習試合なら整数部分を取り、端数の分だけ抽選で一つ増やす（種・季・週・試合IDから決まる乱数）; 4: 上限に収め、一致したイベント数より多くしない]
#   引数: [context: 報酬の条件; match_id: 試合ID（抽選の名前に使う）; matched: 一致したイベントの数; ratio: 強さの比（0.75〜1.75）; type_factor: 公式戦と練習試合の係数]
#   戻り値: [int: 取得する課題の数（0以上、上限以下）]
#   補足: [練習試合の抽選は課題の種類の抽選とは別の乱数の流れを使うため、種類の選び方は変わりません]
# }
func _count_for(context: RewardContext, match_id: String, matched: int, ratio: float, type_factor: float) -> int:
	var raw: float = maxf(0.0, float(BASE_COUNT) * ratio * type_factor * context.reward_multiplier)
	if context.is_official:
		return mini(clampi(roundi(raw), MIN_COUNT, MAX_COUNT), matched)
	var whole: int = floori(raw)
	var rng: RandomNumberGenerator = CampaignRandomStream.create(context.campaign_seed, context.season, context.week_index, StringName(SUBSYSTEM_PREFIX + "count:" + match_id))
	if rng.randf() < raw - float(whole):
		whole += 1
	return mini(clampi(whole, 0, MAX_COUNT), matched)


func _strength_ratio(context: RewardContext) -> float:
	if context.own_team_strength <= 0.0:
		return 1.0
	return clampf(context.opponent_strength / context.own_team_strength, RATIO_MIN, RATIO_MAX)


# {
#   責務: [_pick_index: 重みの累積から、指定の点に当たる候補の番号を返します]
#   処理: [1: 先頭から重みを足していく; 2: 点が累積より小さい最初の番号を返す; 3: 丸め誤差で見つからなければ最後の番号を返す]
#   引数: [weights: 候補ごとの重み（候補と同じ順）; total: 重みの合計; point: 0以上total未満の点]
#   戻り値: [int: 選んだ候補の番号]
# }
func _pick_index(weights: Array[float], total: float, point: float) -> int:
	var running: float = 0.0
	for index: int in weights.size():
		running += weights[index]
		if point < running:
			return index
	return weights.size() - 1


# {
#   責務: [_token_for: 選んだ候補からtokenを作ります]
#   処理: [1: 課題のIDとカテゴリ・レア度を写す; 2: 由来の選手・イベント・試合と取得した週を入れる]
#   引数: [candidate: 選んだ候補; match_id: 由来の試合ID; week_index: 取得した週（0開始）]
#   戻り値: [TrainingTaskToken: 由来つきのtoken]
# }
func _token_for(candidate: TrainingRewardCandidate, match_id: String, week_index: int) -> TrainingTaskToken:
	var token: TrainingTaskToken = TrainingTaskToken.new()
	token.task_id = candidate.entry.id
	token.category = candidate.entry.category
	token.source_player_id = candidate.source_player_id
	token.source_event_type = candidate.source_event_type
	token.source_match_id = match_id
	token.rarity = candidate.entry.rarity
	token.earned_week = week_index
	return token
