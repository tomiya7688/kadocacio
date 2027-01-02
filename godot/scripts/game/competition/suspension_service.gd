# {
#   責務: [SuspensionService: 大会ごとのカード（黄色の累積・赤）を集計して出場停止を付け、週ごとに消化します]
#   フィールド: [_rules: 係数（大会ごとのカードの規則）]
#   補足: [カードは試合の記録（card の出来事）から来ます。出場停止は大会ごとに、付いた週を持ちます。その大会の自クラブの公式戦が今週消化された時だけ、週の終わりに残り試合数を1減らします（付いた週には減らしません）]
# }
class_name SuspensionService
extends RefCounted

var _rules: FatigueRules = null


# {
#   責務: [_init: 係数を受け取って保持します]
#   処理: [1: 係数を保持する]
#   引数: [rules: 検証済みの疲労の係数（カードの規則を含む）]
#   戻り値: [void: 集計の窓口を作ります]
# }
func _init(rules: FatigueRules) -> void:
	_rules = rules


# {
#   責務: [apply_card: 一件のカードを大会の集計へ加え、閾値に達した時は出場停止を付けます]
#   処理: [1: 大会の規則を読む; 2: 黄色なら累積を1増やし、閾値に達したら出場停止を付けて累積を0へ戻す; 3: 赤なら出場停止を付ける; 4: 出場停止を付けた時は、その週を記録する]
#   引数: [availability: 稼働の状態（書き換える）; competition_id: 大会ID; card: カードの種類（YELLOW か RED。それ以外は無視）; week_index: カードが出た週; yellow_threshold: 大会ごとの黄色カードの基準（1以上なら規則の値より優先し、-1なら規則の値）]
#   戻り値: [void: 稼働の状態を書き換えます]
#   副作用: [黄色の累積・出場停止の残り試合数・出場停止の付いた週を書き換えます]
# }
func apply_card(availability: PlayerAvailabilityState, competition_id: String, card: String, week_index: int, yellow_threshold: int = -1) -> void:
	var rule: Dictionary = _rules.card_rule(competition_id)
	if card == "YELLOW":
		var count: int = availability.yellow_in(competition_id) + 1
		var added: int = 0
		var threshold: int = yellow_threshold if yellow_threshold >= 1 else (rule["yellow_threshold"] as int)
		if count >= threshold:
			added = rule["yellow_threshold_suspension_matches"] as int
			count = 0
		_set_count(availability.yellow_cards_by_competition, competition_id, count)
		if added > 0:
			_add_suspension(availability, competition_id, added, week_index)
	elif card == "RED":
		var red_added: int = rule["red_suspension_matches"] as int
		if red_added > 0:
			_add_suspension(availability, competition_id, red_added, week_index)


# {
#   責務: [tick_week: 今週その大会の公式戦が消化された時だけ、出場停止の残り試合数を1つ消化します]
#   処理: [1: 今週消化していない大会は飛ばす; 2: 出場停止の付いた週以下の大会は飛ばす（その試合で受けた停止は減らさない）; 3: 残りを1減らし、0になった大会は週の記録も外す]
#   引数: [availability: 稼働の状態（書き換える）; week_index: 今週の番号; played_competition_ids: 今週自クラブの公式戦を消化した大会IDの一覧]
#   戻り値: [void: 稼働の状態を書き換えます]
# }
func tick_week(availability: PlayerAvailabilityState, week_index: int, played_competition_ids: Array[String]) -> void:
	for competition_id: Variant in availability.suspended_matches_by_competition.keys():
		var key: String = str(competition_id)
		if not played_competition_ids.has(key):
			continue
		if week_index <= availability.suspension_week_in(key):
			continue
		_set_count(availability.suspended_matches_by_competition, key, availability.suspended_in(key) - 1)
		if availability.suspended_in(key) == 0:
			availability.suspension_weeks_by_competition.erase(key)


# {
#   責務: [reset_for_season_end: 季の終わりに、規則で消す大会の黄色カードの累積を消します]
#   処理: [1: 累積のある大会ごとに規則を読む; 2: 季の終わりで消す規則の大会だけ累積を外す]
#   引数: [availability: 稼働の状態（書き換える）]
#   戻り値: [void: 稼働の状態を書き換えます]
#   補足: [出場停止の残りは季をまたいで持ち越します（規則に無いため）]
# }
func reset_for_season_end(availability: PlayerAvailabilityState) -> void:
	for competition_id: Variant in availability.yellow_cards_by_competition.keys():
		var key: String = str(competition_id)
		if _rules.card_rule(key)["reset_yellow_at_season_end"] as bool:
			availability.yellow_cards_by_competition.erase(key)


# {
#   責務: [_add_suspension: 大会の出場停止の残りを加え、その大会で付いた週を記録します]
#   処理: [1: 残りに加算する; 2: 大会の出場停止が付いた週を今週にする]
#   引数: [availability: 稼働の状態（書き換える）; competition_id: 大会ID; added: 加える試合数; week_index: 付いた週]
#   戻り値: [void: 稼働の状態を書き換えます]
# }
func _add_suspension(availability: PlayerAvailabilityState, competition_id: String, added: int, week_index: int) -> void:
	_set_count(availability.suspended_matches_by_competition, competition_id, availability.suspended_in(competition_id) + added)
	availability.suspension_weeks_by_competition[competition_id] = week_index


# {
#   責務: [_set_count: 大会の数を辞書へ入れます（0以下の時は項目を外します）]
#   処理: [1: 1以上なら値を入れる; 2: 0以下なら鍵を消す]
#   引数: [counts: 大会IDから数の辞書（書き換える）; competition_id: 大会ID; value: 入れる数]
#   戻り値: [void: 辞書を書き換えます]
# }
func _set_count(counts: Dictionary, competition_id: String, value: int) -> void:
	if value > 0:
		counts[competition_id] = value
	else:
		counts.erase(competition_id)
