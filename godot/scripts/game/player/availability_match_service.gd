# {
#   責務: [AvailabilityMatchService: 消化した公式戦の試合の記録（stamina と card の出来事）から、選手の疲労・怪我・カードと出場停止・直近の出場を一度だけ反映します]
#   フィールド: [_rules: 係数; _fatigue: 疲労の計算; _injury: 怪我の判定; _suspension: カードと出場停止の集計]
#   補足: [キャンペーンの選手（player_campaign_states）に登録された選手だけを扱います（相手チームの選手は対象外）。二重に数えない仕組みは呼び出し側（CampaignMatchService）が受け取り済みの試合IDで行います]
# }
class_name AvailabilityMatchService
extends RefCounted

const STAMINA_EVENT: String = "stamina"
const CARD_EVENT: String = "card"

var _rules: FatigueRules = null
var _fatigue: FatigueService = null
var _injury: InjuryService = null
var _suspension: SuspensionService = null


# {
#   責務: [_init: 係数を受け取り、疲労・怪我・出場停止の部品を作ります]
#   処理: [1: 係数を保持する; 2: 各部品を作る]
#   引数: [rules: 検証済みの疲労の係数]
#   戻り値: [void: 反映の窓口を作ります]
# }
func _init(rules: FatigueRules) -> void:
	_rules = rules
	_fatigue = FatigueService.new(rules)
	_injury = InjuryService.new(rules)
	_suspension = SuspensionService.new(rules)


# {
#   責務: [apply_match: 一試合の出来事を、作業用の状態の選手へ反映します]
#   処理: [1: 出来事を登録選手かつ自クラブの出来事だけに絞って、カードの一覧と選手ごとの体力の記録を集める; 2: カードを発生順に出場停止へ反映する; 3: 体力の記録がある選手を選手IDの昇順に、出場の反映（疲労・直近の出場・怪我の判定・活動の空白）を行う]
#   引数: [work: 作業用の複製のキャンペーンの状態（書き換える）; competition_id: 大会ID（カードの規則と出場停止に使う）; events: 試合の記録の出来事（match_actions の辞書）; yellow_threshold: 大会の黄色カードの基準（1以上なら規則の値より優先、-1なら規則の値）]
#   戻り値: [Error: 全て成功ならOK。選手の状態が壊れていれば ERR_INVALID_DATA]
#   副作用: [work の選手の辞書（availability・fatigue・career）を書き換えます。失敗時は呼び出し側が複製を捨てます]
# }
func apply_match(work: CampaignState, competition_id: String, events: Array[Dictionary], yellow_threshold: int = -1, load_multiplier: float = 1.0) -> Error:
	if not is_finite(load_multiplier) or load_multiplier < 0.0:
		return ERR_INVALID_PARAMETER
	var stamina: Dictionary = {}
	var cards: Array[Dictionary] = []
	for event: Dictionary in events:
		var player_id: String = str(event.get("player_id", ""))
		if player_id.is_empty() or not work.player_campaign_states.has(player_id):
			continue
		# 自クラブの出来事だけを使います（相手チームが同じ選手IDを持っていても数えない）。
		if str(event.get("team_id", "")) != work.club_id:
			continue
		var metadata: Variant = event.get("metadata", {})
		if not metadata is Dictionary:
			continue
		var kind: String = str(event.get("event_type", ""))
		if kind == STAMINA_EVENT:
			stamina[player_id] = metadata
		elif kind == CARD_EVENT:
			cards.append({"player_id": player_id, "card": str((metadata as Dictionary).get("card", ""))})
	for card_record: Dictionary in cards:
		var error: Error = _apply_card(work, competition_id, card_record, yellow_threshold)
		if error != OK:
			return error
	var ids: Array[String] = []
	for key: Variant in stamina:
		ids.append(str(key))
	ids.sort()
	for player_id: String in ids:
		var error_value: Error = _apply_appearance(work, player_id, stamina[player_id] as Dictionary, load_multiplier)
		if error_value != OK:
			return error_value
	return OK


# {
#   責務: [_apply_card: 一件のカードを選手の出場停止へ反映します]
#   処理: [1: 選手の稼働の状態を読む（壊れていれば失敗）; 2: カードを大会の集計へ加える; 3: 選手の辞書へ書き戻す]
#   引数: [work: 作業用の状態; competition_id: 大会ID; card_record: player_id と card を持つ辞書; yellow_threshold: 大会の黄色カードの基準（-1なら規則の値）]
#   戻り値: [Error: 成功はOK、壊れた選手の状態は ERR_INVALID_DATA]
# }
func _apply_card(work: CampaignState, competition_id: String, card_record: Dictionary, yellow_threshold: int = -1) -> Error:
	var entry: Dictionary = work.player_campaign_states[card_record["player_id"] as String] as Dictionary
	var parsed: Dictionary = PlayerAvailabilityState.read(entry)
	if not (parsed["ok"] as bool):
		return ERR_INVALID_DATA
	var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
	_suspension.apply_card(availability, competition_id, card_record["card"] as String, work.week_index, yellow_threshold)
	availability.write(entry)
	return OK


# {
#   責務: [_apply_appearance: 一人の選手の出場を反映します（走行距離が無い選手は出場していないので何もしない）]
#   処理: [1: 稼働の状態を読む; 2: 走行距離か分数が0より大きければ疲労を加え（分数があれば分数で）、直近の出場の週を今週にする; 3: 怪我の判定を一回行う; 4: キャリアの活動の空白を0にする; 5: 選手の辞書へ書き戻す]
#   引数: [work: 作業用の状態; player_id: 選手ID; metadata: 体力の記録の metadata（distance・stamina_ratio を持つ）]
#   戻り値: [Error: 成功はOK、壊れた選手の状態は ERR_INVALID_DATA]
# }
func _apply_appearance(work: CampaignState, player_id: String, metadata: Dictionary, load_multiplier: float = 1.0) -> Error:
	var entry: Dictionary = work.player_campaign_states[player_id] as Dictionary
	var parsed: Dictionary = PlayerAvailabilityState.read(entry)
	if not (parsed["ok"] as bool):
		return ERR_INVALID_DATA
	var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
	var distance: float = JsonValue.number(metadata.get("distance", 0.0), 0.0)
	# 出場の分数が記録にあれば分数で出場量を測り、無ければ従来どおり走行距離で測ります（負は無し）。
	# 分数の項目がある記録は分数だけで判断します（0分なら出場していない）。項目が無い古い形の記録だけ、走行距離で代用します。
	var has_minutes: bool = metadata.has("minutes") and (metadata["minutes"] is int or metadata["minutes"] is float)
	var minutes: float = JsonValue.number(metadata.get("minutes", -1.0), -1.0) if has_minutes else -1.0
	var appeared: bool = (has_minutes and minutes > 0.0) or (not has_minutes and distance > 0.0)
	if appeared:
		var ratio: float = JsonValue.number(metadata.get("stamina_ratio", 1.0), 1.0)
		_fatigue.apply_match_load(availability, distance, ratio, minutes, load_multiplier)
		availability.last_match_week = work.week_index
		var load_ratio: float = clampf(distance / _rules.number("full_match_distance"), 0.0, _rules.number("max_distance_ratio"))
		if has_minutes:
			load_ratio = clampf(minutes / _rules.number("full_match_minutes"), 0.0, _rules.number("max_distance_ratio"))
		# 怪我の負荷にも、疲労と同じ倍率を一回だけ掛けます。
		load_ratio = clampf(load_ratio * maxf(0.0, load_multiplier), 0.0, _rules.number("max_distance_ratio"))
		_injury.roll(work, player_id, availability, "match", _rules.number("match_base_probability"), load_ratio, AvailabilityService.resistance_of(entry))
		var career_error: Error = _reset_career(entry, player_id)
		if career_error != OK:
			return career_error
	availability.write(entry)
	return OK


# {
#   责務: [_reset_career: 出場した選手のキャリアの活動の空白を0にします（キャリアが無い古い保存は何もしない）]
#   処理: [1: career の項目が無ければ成功を返す; 2: キャリアを読む（壊れていれば失敗）; 3: 活動の空白を0にして辞書へ書き戻す]
#   引数: [entry: 選手の辞書（書き換える）; player_id: 選手ID]
#   戻り値: [Error: 成功はOK、壊れたキャリアは ERR_INVALID_DATA]
# }
func _reset_career(entry: Dictionary, player_id: String) -> Error:
	if not entry.has(PlayerCareerState.DICTIONARY_KEY):
		return OK
	var parsed: Dictionary = PlayerCareerState.from_dictionary(player_id, entry[PlayerCareerState.DICTIONARY_KEY])
	if not (parsed["ok"] as bool):
		return ERR_INVALID_DATA
	var career: PlayerCareerState = parsed["career"] as PlayerCareerState
	career.weeks_since_last_match = 0
	entry[PlayerCareerState.DICTIONARY_KEY] = career.to_dictionary()
	return OK
