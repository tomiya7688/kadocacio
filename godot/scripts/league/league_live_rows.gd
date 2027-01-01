# {
#   責務: [LeagueLiveRows: 他会場速報の表示用の行を、確定結果の反映・スクロール範囲・時計の文として作ります（描画はしません）]
#   フィールド: [COLUMNS: 一覧の列数（PythonのOTHER_MATCH_COLUMNSと同じ3）; VISIBLE_ROWS: 表示する行数（同じ9）; MAX_CLOCK_SECONDS: 時計の上限（5400秒）]
#   補足: [Pythonのscripts/league/league_live_view.pyの規則に合わせます。読取元の辞書は変更しません]
# }
class_name LeagueLiveRows
extends RefCounted

const COLUMNS: int = 3
const VISIBLE_ROWS: int = 9
const MAX_CLOCK_SECONDS: float = 5400.0


# {
#   責務: [merged: 速報の複製へ、同じ試合の確定結果の得点と終了の時計を重ねます]
#   処理: [1: 確定結果を試合IDで索引化; 2: 速報を1件ずつ複製; 3: IDが一致した会場だけ得点・時計・終了状態を上書きする]
#   引数: [statuses: 速報の辞書の配列; results: 確定した試合結果の配列]
#   戻り値: [Array: 表示用の速報の複製の配列]
# }
static func merged(statuses: Array, results: Array) -> Array:
	var by_id: Dictionary = {}
	for result_value: Variant in results:
		var result: Dictionary = result_value as Dictionary
		if str(result.get("fixture_id", "")) != "":
			by_id[str(result["fixture_id"])] = result
	var rows: Array = []
	for status_value: Variant in statuses:
		var row: Dictionary = (status_value as Dictionary).duplicate(true)
		var fixture_id: String = str(row.get("fixture_id", ""))
		if by_id.has(fixture_id):
			var result: Dictionary = by_id[fixture_id] as Dictionary
			row["home_score"] = result.get("home_score", 0)
			row["away_score"] = result.get("away_score", 0)
			row["game_time"] = MAX_CLOCK_SECONDS
			row["minute"] = 90
			row["state"] = "FULLTIME"
		rows.append(row)
	return rows


# {
#   責務: [max_scroll: 一覧の最大の行の位置を返します]
#   処理: [1: 件数を列数で割って行数を求める; 2: 表示行数を引いて0以上にする]
#   引数: [count: 会場数]
#   戻り値: [int: 最大の行の位置]
# }
static func max_scroll(count: int) -> int:
	var rows: int = (maxi(0, count) + COLUMNS - 1) / COLUMNS
	return maxi(0, rows - VISIBLE_ROWS)


# {
#   責務: [clamp_scroll: 行の位置を0から最大までに収めます]
#   処理: [1: 最大を求める; 2: 収める]
#   引数: [row: 行の位置; count: 会場数]
#   戻り値: [int: 収めた行の位置]
# }
static func clamp_scroll(row: int, count: int) -> int:
	return clampi(row, 0, max_scroll(count))


# {
#   責務: [visible: 表示中の会場の範囲を返します]
#   処理: [1: 行の位置を収める; 2: 先頭と末尾（末尾は含まない）を求める; 3: その範囲の速報を複製する]
#   引数: [statuses: 速報の配列; row: 行の位置]
#   戻り値: [Dictionary: items（表示する配列）・first（先頭の番号、0始まり）・last（末尾の番号、含まない）]
# }
static func visible(statuses: Array, row: int) -> Dictionary:
	var start: int = clamp_scroll(row, statuses.size()) * COLUMNS
	var end: int = mini(statuses.size(), start + COLUMNS * VISIBLE_ROWS)
	return {"items": statuses.slice(start, end), "first": start, "last": end}


# {
#   責務: [clock_text: 会場の時計の文を返します]
#   処理: [1: 終了なら「終了」; 2: 時間が無ければ分から求める; 3: 0〜5400秒に収めて分:秒にする]
#   引数: [status: 速報の辞書]
#   戻り値: [String: 表示する時計]
# }
static func clock_text(status: Dictionary) -> String:
	if str(status.get("state", "")) == "FULLTIME":
		return "終了"
	var game_time: float = (status["game_time"] as float) if status.has("game_time") else float(status.get("minute", 0) as int) * 60.0
	game_time = clampf(game_time, 0.0, MAX_CLOCK_SECONDS)
	return "%02d:%02d" % [int(game_time) / 60, int(game_time) % 60]
