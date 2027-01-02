# {
#   責務: [MatchResultSummary: 試合の記録から結果画面に出す値（得点と得点者・主な数字・カードと交代・時系列の一覧）を作ります（表示の部品は作りません）]
#   補足: [記録の値だけを読み、試合を計算し直しません。取得した課題（#159）は呼び出し側が別に渡します]
# }
class_name MatchResultSummary
extends RefCounted


# {
#   責務: [build: 記録から結果画面の値を辞書にします]
#   処理: [1: 最終結果の得点を読む; 2: 得点の出来事を得点者の一覧にする; 3: 主な数字（シュート・枠内・支配率・カード・交代）を作る; 4: 時系列の一覧を作る]
#   引数: [record: 読み直した試合の記録; names: 選手IDと略称から表示名の辞書（無ければ記録の名前を使う）]
#   戻り値: [Dictionary: score_home・score_away・scorers（分・選手名・チーム）・stats（項目・ホーム・アウェイの配列）・cards・substitutions・timeline（分・文・種類・出来事ID）]
# }
static func build(record: MatchReplayRecord) -> Dictionary:
	var result: Dictionary = record.final_result
	var scorers: Array = []
	var cards: Array = []
	var substitutions: Array = []
	var timeline: Array = []
	var names: Dictionary = record.player_names.duplicate()
	for key: Variant in record.team_names.keys():
		names[key] = record.team_names[key]
	for event: MatchTimelineEvent in record.timeline:
		var row: Dictionary = {"minute": floori(event.match_time / 60.0), "text": event.text(names), "kind": event.event_type, "event_id": event.event_id, "mark": _mark_of(event.event_type)}
		timeline.append(row)
		if event.event_type == "goal":
			scorers.append({"minute": row["minute"], "player": _scorer_name(event, names), "team": names.get(event.team_id, event.team_id)})
		elif event.event_type == "card":
			cards.append(row)
		elif event.event_type == "substitution":
			substitutions.append(row)
	return {"score_home": roundi(_num(result.get("home_score", 0))), "score_away": roundi(_num(result.get("away_score", 0))),
		"scorers": scorers, "cards": cards, "substitutions": substitutions, "timeline": timeline,
		"stats": [
			{"label": "シュート", "home": roundi(_num(result.get("home_shots", 0))), "away": roundi(_num(result.get("away_shots", 0)))},
			{"label": "支配率（%）", "home": _share(result, "home_possession", "away_possession", 0), "away": _share(result, "home_possession", "away_possession", 1)},
			{"label": "カード", "home": roundi(_num(result.get("home_cards", 0))), "away": roundi(_num(result.get("away_cards", 0)))},
			{"label": "交代", "home": roundi(_num(result.get("home_substitutions", 0))), "away": roundi(_num(result.get("away_substitutions", 0)))},
		]}


# {
#   責務: [_num: 値（整数か実数）を実数にします]
#   処理: [1: 整数なら実数へ変換する; 2: 実数ならそのまま返す]
#   引数: [value: 変換する値]
#   戻り値: [float: 実数]
# }
static func _num(value: Variant) -> float:
	return float(value as int) if value is int else (value as float)


# {
#   責務: [_first: 出来事の主体の選手のIDを返します]
#   処理: [1: 選手の一覧が空なら空; 2: 先頭の選手のIDを返す]
#   引数: [event: 出来事]
#   戻り値: [String: 選手のID（無ければ空）]
# }
static func _first(event: MatchTimelineEvent) -> String:
	return event.player_ids[0] if not event.player_ids.is_empty() else ""


# {
#   責務: [_share: 両チームの支配の累積値から、指定のチームの割合（％）を整数で返します]
#   処理: [1: 両方の値を数にする; 2: 合計が0なら0を返す; 3: 指定のチームの割合を四捨五入して返す]
#   引数: [result: 最終結果の辞書; home_key: ホームの値の鍵; away_key: アウェイの値の鍵; side: 0がホーム、1がアウェイ]
#   戻り値: [int: 割合（％）。合計が0なら0]
# }
static func _share(result: Dictionary, home_key: String, away_key: String, side: int) -> int:
	var home: float = _num(result.get(home_key, 0.0))
	var away: float = _num(result.get(away_key, 0.0))
	var total: float = home + away
	if total <= 0.0:
		return 0
	return roundi((home if side == 0 else away) / total * 100.0)


# {
#   責務: [_mark_of: 出来事の種類から一覧に付ける印（文字）を返します（色と併せて見分けるため）]
#   処理: [1: 得点・カード・交代・その他の4種類に分ける]
#   引数: [kind: 出来事の種類]
#   戻り値: [String: 行の頭に付ける印]
# }
static func _mark_of(kind: String) -> String:
	if kind == "goal":
		return "【得点】"
	if kind == "card":
		return "【カード】"
	if kind == "substitution":
		return "【交代】"
	return ""


# {
#   責務: [_scorer_name: 得点者の表示名を返します（得点者の記録が空なら、守備側の選手が触れた得点としてオウンゴールと書く）]
#   処理: [1: 得点者のIDが空ならオウンゴールを返す; 2: 名前の表に有れば名前を返す; 3: 表に無ければ選手不明を返す]
#   引数: [event: 得点の出来事; names: 選手IDから名前の辞書]
#   戻り値: [String: 得点者の表示名]
# }
static func _scorer_name(event: MatchTimelineEvent, names: Dictionary) -> String:
	var id: String = _first(event)
	if id.is_empty():
		return "オウンゴール"
	return str(names.get(id, "選手不明"))
