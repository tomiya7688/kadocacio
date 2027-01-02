# {
#   責務: [PracticeMatchHistory: 練習試合の履歴（季・週・相手・試合ID）を、季をまたいで正しく数え、保存の形へ変えます]
#   フィールド: [ENTRY_KEYS: 一件の履歴の必須キー]
#   補足: [週の番号は季の締めで0へ戻るため、季と週から通し番号（絶対の週）を作って差を数えます。履歴は窓の外の週を捨てて増やしすぎません（一週に一試合のため、窓の長さ+1件まで）]
# }
class_name PracticeMatchHistory
extends RefCounted

const ENTRY_KEYS: Array[String] = ["season", "week_index", "opponent_id", "fixture_id"]


# {
#   責務: [absolute_week: 季と週から、季をまたいでも増える通し番号の週を作ります]
#   処理: [1: 季の週数を暦から読む; 2: (季-1)×週数 に週の番号を足す]
#   引数: [season: 季（1以上）; week_index: 季の中の週（0開始）]
#   戻り値: [int: 通し番号の週]
# }
static func absolute_week(season: int, week_index: int) -> int:
	return (maxi(season, 1) - 1) * CampaignCalendar.weeks_per_season() + week_index


# {
#   責務: [repeat_count: 窓の中（今週より前で、窓の週数以内）に同じ相手と行った回数を数えます]
#   処理: [1: 今週の通し番号を作る; 2: 各履歴の差が1以上窓以内で相手IDが同じものを数える]
#   引数: [entries: 履歴の一覧; season・week_index: 今週; opponent_id: 相手のチームID; window_weeks: 数える週数]
#   戻り値: [int: 回数（0以上）]
# }
static func repeat_count(entries: Array, season: int, week_index: int, opponent_id: String, window_weeks: int) -> int:
	var now: int = absolute_week(season, week_index)
	var count: int = 0
	for entry_value: Variant in entries:
		var entry: Dictionary = entry_value as Dictionary
		if str(entry.get("opponent_id", "")) != opponent_id:
			continue
		var gap: int = now - absolute_week(PracticeMatchRules.whole_of(entry.get("season", 1)), PracticeMatchRules.whole_of(entry.get("week_index", 0)))
		if gap >= 1 and gap <= window_weeks:
			count += 1
	return count


# {
#   責務: [with_new_entry: 窓の外の履歴を捨て、今週の一件を加えた新しい履歴の一覧を作ります]
#   処理: [1: 今週の通し番号を作る; 2: 今週より未来の履歴と、窓より古い履歴を捨てる; 3: 残りを複製して今週の一件を末尾へ加える]
#   引数: [entries: 現在の履歴の一覧; season・week_index: 今週; opponent_id: 相手のチームID; fixture_id: 練習試合のID; window_weeks: 残す週数]
#   戻り値: [Array[Dictionary]: 新しい履歴の一覧（元の一覧は変えない）]
# }
static func with_new_entry(entries: Array, season: int, week_index: int, opponent_id: String, fixture_id: String, window_weeks: int) -> Array[Dictionary]:
	var now: int = absolute_week(season, week_index)
	var result: Array[Dictionary] = []
	for entry_value: Variant in entries:
		var entry: Dictionary = entry_value as Dictionary
		var gap: int = now - absolute_week(PracticeMatchRules.whole_of(entry.get("season", 1)), PracticeMatchRules.whole_of(entry.get("week_index", 0)))
		if gap >= 0 and gap <= window_weeks:
			result.append(entry.duplicate(true))
	result.append({"season": season, "week_index": week_index, "opponent_id": opponent_id, "fixture_id": fixture_id})
	return result


# {
#   責務: [encode: 履歴の一覧を保存の配列へ変えます]
#   処理: [1: 各一件を複製して配列へ入れる]
#   引数: [entries: 履歴の一覧]
#   戻り値: [Array: JSONへ書ける配列]
# }
static func encode(entries: Array[Dictionary]) -> Array:
	var result: Array = []
	for entry: Dictionary in entries:
		result.append(entry.duplicate(true))
	return result


# {
#   責務: [decode: 保存の配列を検証して履歴の一覧へ戻します]
#   処理: [1: 配列であることを確かめる; 2: 各一件が必須キーを持ち、季・週は整数、IDは空でない文字列か確かめる; 3: 一覧を作る]
#   引数: [value: 保存から読んだ値]
#   戻り値: [Dictionary: ok・entries（成功時の一覧）・error（失敗の理由）]
#   エラー: [配列でない・必須キーが無い・型や値が不正な一件がある時は失敗を返す]
# }
static func decode(value: Variant) -> Dictionary:
	if not value is Array:
		return {"ok": false, "entries": [], "error": "practice_historyが配列ではありません"}
	var entries: Array[Dictionary] = []
	for item: Variant in value as Array:
		if not item is Dictionary:
			return {"ok": false, "entries": [], "error": "practice_historyの要素がオブジェクトではありません"}
		var data: Dictionary = item as Dictionary
		for key: String in ENTRY_KEYS:
			if not data.has(key):
				return {"ok": false, "entries": [], "error": "practice_historyの必須キーがありません: " + key}
		if not _is_whole(data["season"]) or (PracticeMatchRules.whole_of(data["season"]) < 1) or not _is_whole(data["week_index"]) or PracticeMatchRules.whole_of(data["week_index"]) < 0:
			return {"ok": false, "entries": [], "error": "practice_historyの季・週が不正です"}
		if not data["opponent_id"] is String or (data["opponent_id"] as String).is_empty() or not data["fixture_id"] is String or (data["fixture_id"] as String).is_empty():
			return {"ok": false, "entries": [], "error": "practice_historyのIDが不正です"}
		entries.append({"season": PracticeMatchRules.whole_of(data["season"]), "week_index": PracticeMatchRules.whole_of(data["week_index"]), "opponent_id": data["opponent_id"] as String, "fixture_id": data["fixture_id"] as String})
	return {"ok": true, "entries": entries, "error": ""}


# {
#   責務: [_is_whole: 値が小数部の無い数かを確かめます]
#   処理: [1: int なら真; 2: 有限の実数で小数部が無ければ真]
#   引数: [value: JSONの値]
#   戻り値: [bool: 整数として扱えればtrue]
# }
static func _is_whole(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value as float) and (value as float) == floorf(value as float)
