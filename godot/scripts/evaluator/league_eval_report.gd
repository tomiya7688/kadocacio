# {
#   責務: [LeagueEvalReport: 試合の行から集計（summary）・チーム別の表・コマンドの表・試合の表とCSVの文字列を作ります。Python版 scripts/tools/league_evaluation_report.py と同じ規則です]
#   補足: [行動・混雑・体力の欄は、試合の行に入った観測（telemetry・remaining_stamina）から作ります。順位の並びは安定して同じ結果になるよう、元の位置で並びの同点を決めます]
# }
class_name LeagueEvalReport
extends RefCounted

const FORMAT_VERSION: int = 1
const TEAM_CSV_KEYS: Array[String] = [
	"team_id", "team_name", "matches", "won", "drawn", "lost", "goals_for", "goals_against",
	"shots_for", "shots_against", "takeaways", "turnovers", "goal_difference",
	"average_possession_share", "average_remaining_stamina", "average_crowded_ratio", "average_team_width",
]
const PERFORMANCE_CSV_KEYS: Array[String] = [
	"fixture_id", "year", "day", "league", "home_name", "away_name", "wall_seconds", "engine_steps",
	"fulltime", "evaluation_failed",
]


# {
#   責務: [mean_of: 数の配列の平均を返します（空なら0.0）。Python版 statistics.mean と同じく、和を誤差の少ない形で求めて商を正しく丸めます]
#   処理: [1: 空なら0.0を返す; 2: 和を二重の浮動小数（上位と下位）で足す; 3: 上位と下位の和を件数で割り、商を正しく丸める]
#   引数: [values: 数の配列]
#   戻り値: [float: 平均]
# }
static func mean_of(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var high: float = 0.0
	var low: float = 0.0
	for value: Variant in values:
		var item: float = JsonValue.number(value, 0.0)
		var total: float = high + item
		var virtual: float = total - high
		# 丸めで失われた差を下位に積みます（二つの和の誤差を正確に求める方法）。
		low += (high - (total - virtual)) + (item - virtual)
		high = total
	var folded: float = high + low
	low = low - (folded - high)
	return _round_quotient(folded, low, float(values.size()))


# {
#   責務: [_round_quotient: 二重の浮動小数の和を件数で割った商を、ほぼ正しく丸めた値にします]
#   処理: [1: 上位を件数で割った商を作る; 2: 商と件数の積の丸め誤差を求め、和との差（残り）を出す; 3: 残りを件数で割って商に足す]
#   引数: [high: 和の上位; low: 和の下位; count: 件数（1以上）]
#   戻り値: [float: 商]
# }
static func _round_quotient(high: float, low: float, count: float) -> float:
	var quotient: float = high / count
	var product: float = quotient * count
	var product_error: float = _product_error(quotient, count, product)
	var remainder: float = ((high - product) - product_error) + low
	return quotient + remainder / count


# {
#   責務: [_product_error: 積の丸めで失われた誤差（積の正確な値と丸めた値の差）を、分割の方法で求めます]
#   処理: [1: 両方の数を上下の半分に分ける; 2: 上下の積の和から丸めた積を引いて誤差を取る]
#   引数: [left: 数; right: 数; product: left と right の丸めた積]
#   戻り値: [float: 誤差]
# }
static func _product_error(left: float, right: float, product: float) -> float:
	var left_high: float = _split_high(left)
	var left_low: float = left - left_high
	var right_high: float = _split_high(right)
	var right_low: float = right - right_high
	return ((left_high * right_high - product) + left_high * right_low + left_low * right_high) + left_low * right_low


# {
#   責務: [_split_high: 浮動小数の上位の半分（26ビット相当）を返します（積の誤差を求めるための分割）]
#   処理: [1: 2の27乗+1を掛けて大きくし、元との差で上位を取り出す]
#   引数: [value: 分ける数]
#   戻り値: [float: 上位の半分]
# }
static func _split_high(value: float) -> float:
	var scaled: float = 134217729.0 * value
	return scaled - (scaled - value)


# {
#   責務: [percentile: 数の配列の順位の値を返します（Python版と同じく四捨五入は偶数丸め）]
#   処理: [1: 空なら0.0; 2: 昇順に並べる; 3: (件数-1)×割合を偶数丸めで位置にして値を取る]
#   引数: [values: 数の配列; ratio: 0から1の割合]
#   戻り値: [float: 順位の値]
# }
static func percentile(values: Array, ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var ordered: Array = values.duplicate()
	ordered.sort()
	var index: int = mini(ordered.size() - 1, JsonValue.round_even(float(ordered.size() - 1) * ratio))
	return JsonValue.number(ordered[index], 0.0)


# {
#   責務: [team_rows: 試合の行からチーム別の集計を作り、勝数・得失点差の順に並べます]
#   処理: [1: ホームとアウェイの両側から、チームごとに試合数・勝分敗・得点・失点・シュート・支配率などを積む; 2: 平均を計算して表の行にする; 3: 勝数・得失点差・チーム名の順に並べ、同点は元の順を保つ]
#   引数: [rows: 試合の行の配列]
#   戻り値: [Array: チーム別の行（TEAM_CSV_KEYSと同じ項目を含む辞書の配列）]
# }
static func team_rows(rows: Array) -> Array:
	var teams: Dictionary = {}
	for row_value: Variant in rows:
		var row: Dictionary = row_value as Dictionary
		for pair: Array in [["home", "away"], ["away", "home"]]:
			var side: String = str(pair[0])
			var other: String = str(pair[1])
			var team_id: String = str(row.get(side + "_id", ""))
			if team_id.is_empty():
				continue
			if not teams.has(team_id):
				teams[team_id] = _new_team(team_id)
			var item: Dictionary = teams[team_id] as Dictionary
			item["team_name"] = str(row.get(side + "_name", team_id))
			item["matches"] = (item["matches"] as int) + 1
			var goals_for: int = JsonValue.integer(row.get(side + "_score", 0))
			var goals_against: int = JsonValue.integer(row.get(other + "_score", 0))
			item["goals_for"] = (item["goals_for"] as int) + goals_for
			item["goals_against"] = (item["goals_against"] as int) + goals_against
			item["shots_for"] = (item["shots_for"] as int) + JsonValue.integer(row.get(side + "_shots", 0))
			item["shots_against"] = (item["shots_against"] as int) + JsonValue.integer(row.get(other + "_shots", 0))
			if goals_for > goals_against:
				item["won"] = (item["won"] as int) + 1
			elif goals_for < goals_against:
				item["lost"] = (item["lost"] as int) + 1
			else:
				item["drawn"] = (item["drawn"] as int) + 1
			var possession_total: float = float(JsonValue.number(row.get("home_possession", 0.0), 0.0)) + float(JsonValue.number(row.get("away_possession", 0.0), 0.0))
			if possession_total > 0.0:
				(item["possession"] as Array).append(float(JsonValue.number(row.get(side + "_possession", 0.0), 0.0)) / possession_total)
			var stamina: Variant = row.get(side + "_remaining_stamina", null)
			if stamina != null:
				(item["remaining_stamina"] as Array).append(float(JsonValue.number(stamina, 0.0)))
			var telemetry: Variant = row.get(side + "_telemetry", {})
			if telemetry is Dictionary:
				var values: Dictionary = telemetry as Dictionary
				(item["crowded_ratio"] as Array).append(float(JsonValue.number(values.get("crowded_player_ratio", 0.0), 0.0)))
				(item["team_width"] as Array).append(float(JsonValue.number(values.get("average_team_width", 0.0), 0.0)))
				item["takeaways"] = (item["takeaways"] as int) + JsonValue.integer(values.get("takeaways", 0))
				item["turnovers"] = (item["turnovers"] as int) + JsonValue.integer(values.get("turnovers", 0))
	var entries: Array = []
	for team_id: Variant in teams.keys():
		entries.append(_finish_team(teams[team_id] as Dictionary, entries.size()))
	entries.sort_custom(_compare_team_entries)
	var output: Array = []
	for entry: Variant in entries:
		output.append((entry as Dictionary)["row"])
	return output


# {
#   責務: [_new_team: チーム1件分の空の集計を作ります]
#   処理: [1: 件数・勝分敗・得失点・シュートの項目を0にする; 2: 平均の元になる配列を空で作る]
#   引数: [team_id: チームID]
#   戻り値: [Dictionary: 集計の作業用の辞書]
# }
static func _new_team(team_id: String) -> Dictionary:
	return {
		"team_id": team_id, "team_name": "", "matches": 0, "won": 0, "drawn": 0, "lost": 0,
		"goals_for": 0, "goals_against": 0, "shots_for": 0, "shots_against": 0, "takeaways": 0, "turnovers": 0,
		"possession": [], "remaining_stamina": [], "crowded_ratio": [], "team_width": [],
	}


# {
#   責務: [_finish_team: 作業用の集計から表の行と並び鍵を作ります]
#   処理: [1: 平均と得失点差を計算する; 2: CSVと同じ順の項目の辞書にする; 3: 並びの鍵として元の位置を添える]
#   引数: [item: 作業用の集計; index: 元の位置]
#   戻り値: [Dictionary: row（表の行）・index（元の位置）]
# }
static func _finish_team(item: Dictionary, index: int) -> Dictionary:
	var row: Dictionary = {}
	for key: String in ["team_id", "team_name", "matches", "won", "drawn", "lost", "goals_for", "goals_against", "shots_for", "shots_against", "takeaways", "turnovers"]:
		row[key] = item[key]
	row["goal_difference"] = (item["goals_for"] as int) - (item["goals_against"] as int)
	row["average_possession_share"] = mean_of(item["possession"] as Array)
	row["average_remaining_stamina"] = mean_of(item["remaining_stamina"] as Array)
	row["average_crowded_ratio"] = mean_of(item["crowded_ratio"] as Array)
	row["average_team_width"] = mean_of(item["team_width"] as Array)
	return {"row": row, "index": index}


# {
#   責務: [_compare_team_entries: チーム行の並び（勝数の多い順、得失点差の多い順、チーム名の順、同点は元の順）を比べます]
#   処理: [1: 勝数を比べる; 2: 得失点差を比べる; 3: チーム名を比べる; 4: 元の位置を比べる]
#   引数: [left: 左の行; right: 右の行]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _compare_team_entries(left: Dictionary, right: Dictionary) -> bool:
	var a: Dictionary = left["row"] as Dictionary
	var b: Dictionary = right["row"] as Dictionary
	if (a["won"] as int) != (b["won"] as int):
		return (a["won"] as int) > (b["won"] as int)
	if (a["goal_difference"] as int) != (b["goal_difference"] as int):
		return (a["goal_difference"] as int) > (b["goal_difference"] as int)
	if str(a["team_name"]) != str(b["team_name"]):
		return str(a["team_name"]) < str(b["team_name"])
	return (left["index"] as int) < (right["index"] as int)


# {
#   責務: [_command_before: コマンドの件数の並びで、件数の多い順・同数は先に現れた順を比べます（Python版 Counter.most_common と同じ）]
#   処理: [1: 件数を比べる; 2: 同数なら現れた順（添字）を比べる]
#   引数: [counts: コマンド名から件数の辞書; order: コマンド名から現れた順の添字; left: 左のコマンド名; right: 右のコマンド名]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _command_before(counts: Dictionary, order: Dictionary, left: Variant, right: Variant) -> bool:
	var a: int = JsonValue.integer(counts[left])
	var b: int = JsonValue.integer(counts[right])
	if a != b:
		return a > b
	return JsonValue.integer(order[left]) < JsonValue.integer(order[right])


# {
#   責務: [command_rows: 行動のコマンド件数の表を作ります（チームごとに件数の多い順、同数は現れた順。Python版と同じ）]
#   処理: [1: 各行のチーム別のcommand_countsを足す; 2: 件数の多い順にチーム・コマンドごとの行にする]
#   引数: [rows: 試合の行の配列]
#   戻り値: [Array: チーム・コマンド・件数の行の配列]
# }
static func command_rows(rows: Array) -> Array:
	var commands: Dictionary = {}
	var names: Dictionary = {}
	for row_value: Variant in rows:
		var row: Dictionary = row_value as Dictionary
		for side: String in ["home", "away"]:
			var team_id: String = str(row.get(side + "_id", ""))
			names[team_id] = str(row.get(side + "_name", team_id))
			var telemetry: Variant = row.get(side + "_telemetry", {})
			if telemetry is Dictionary and (telemetry as Dictionary).get("command_counts") is Dictionary:
				if not commands.has(team_id):
					commands[team_id] = {}
				var counts: Dictionary = commands[team_id] as Dictionary
				for command: Variant in ((telemetry as Dictionary)["command_counts"] as Dictionary).keys():
					counts[command] = JsonValue.integer(counts.get(command, 0)) + JsonValue.integer(((telemetry as Dictionary)["command_counts"] as Dictionary)[command])
	var output: Array = []
	for team_id: Variant in commands.keys():
		var counts: Dictionary = commands[team_id] as Dictionary
		var keys: Array = counts.keys()
		var order: Dictionary = {}
		for index: int in range(keys.size()):
			order[keys[index]] = index
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return _command_before(counts, order, a, b))
		for command: Variant in keys:
			output.append({"team_id": team_id, "team_name": names.get(team_id, team_id), "command": command, "samples": counts[command]})
	return output


# {
#   責務: [build_summary: 試合と年度の行から評価の集計（summary.json の本体）を作ります]
#   処理: [1: 試合の時間・歩数・失敗件数を数える; 2: 平均・順位・最大を計算する; 3: チーム別の表を入れて返す]
#   引数: [rows: 試合の行; season_rows: 年度の行; status: 終了状態; elapsed_seconds: 経過秒]
#   戻り値: [Dictionary: 集計（format_version・status・件数・時間・teams を含む）]
# }
static func build_summary(rows: Array, season_rows: Array, status: String, elapsed_seconds: float) -> Dictionary:
	var runtimes: Array = []
	var steps: Array = []
	var failed: int = 0
	for row_value: Variant in rows:
		var row: Dictionary = row_value as Dictionary
		runtimes.append(float(JsonValue.number(row.get("wall_seconds", 0.0), 0.0)))
		steps.append(int(JsonValue.number(row.get("engine_steps", 0), 0.0)))
		if _truthy(row.get("evaluation_failed", false)) or not _truthy(row.get("fulltime", true)):
			failed += 1
	var maximum: float = 0.0
	for value: Variant in runtimes:
		maximum = maxf(maximum, JsonValue.number(value, 0.0))
	return {
		"format_version": FORMAT_VERSION,
		"status": status,
		"elapsed_seconds": elapsed_seconds,
		"completed_matches": rows.size(),
		"completed_seasons": season_rows.size(),
		"failed_matches": failed,
		"average_match_wall_seconds": mean_of(runtimes),
		"p95_match_wall_seconds": percentile(runtimes, 0.95),
		"maximum_match_wall_seconds": maximum,
		"average_engine_steps": mean_of(steps),
		"teams": team_rows(rows),
	}


# {
#   責務: [performance_rows: 試合ごとの時間と歩数の表を作ります]
#   処理: [1: 行ごとに決まった項目だけを取り出す]
#   引数: [rows: 試合の行]
#   戻り値: [Array: PERFORMANCE_CSV_KEYSの項目を持つ辞書の配列]
# }
static func performance_rows(rows: Array) -> Array:
	var output: Array = []
	for row_value: Variant in rows:
		var row: Dictionary = row_value as Dictionary
		output.append({
			"fixture_id": row.get("fixture_id", ""), "year": JsonValue.integer(row.get("year", 0)), "day": JsonValue.integer(row.get("day", 0)),
			"league": row.get("league", ""), "home_name": row.get("home_name", ""), "away_name": row.get("away_name", ""),
			"wall_seconds": JsonValue.number(row.get("wall_seconds", 0.0), 0.0), "engine_steps": JsonValue.integer(row.get("engine_steps", 0)),
			"fulltime": row.get("fulltime", false), "evaluation_failed": row.get("evaluation_failed", false),
		})
	return output


# {
#   責務: [csv_text: 項目の配列からCSVの文字列を作ります（先頭にBOM、改行はCRLF。Python版の utf-8-sig と csv 書式に合わせます）]
#   処理: [1: 件数が0ならBOMだけを返す; 2: 最初の行の項目名を見出しにする; 3: 各値を書式化して引用符を必要なら付ける]
#   引数: [records: 辞書の配列; keys: 見出しの順（空なら最初の行の項目順）]
#   戻り値: [String: CSVの全文]
# }
static func csv_text(records: Array, keys: Array = []) -> String:
	if records.is_empty():
		return "\ufeff"
	var columns: Array = keys if not keys.is_empty() else (records[0] as Dictionary).keys()
	var lines: PackedStringArray = PackedStringArray()
	var header: PackedStringArray = PackedStringArray()
	for column: Variant in columns:
		header.append(_csv_cell(str(column)))
	lines.append(",".join(header))
	for record_value: Variant in records:
		var record: Dictionary = record_value as Dictionary
		var cells: PackedStringArray = PackedStringArray()
		for column: Variant in columns:
			cells.append(_csv_cell(_csv_value(record.get(column, ""))))
		lines.append(",".join(cells))
	return "\ufeff" + "\r\n".join(lines) + "\r\n"


# {
#   責務: [_csv_value: 値をCSVの文字（Python版の str の形）にします]
#   処理: [1: 真偽は True/False; 2: 小数は桁の形をPython版に寄せる; 3: 文字と整数はそのまま]
#   引数: [value: 値]
#   戻り値: [String: 文字]
# }
static func _csv_value(value: Variant) -> String:
	if value is bool:
		return "True" if value else "False"
	if value is float:
		return py_float(JsonValue.number(value, 0.0))
	return str(value)


# {
#   責務: [py_float: 小数を、元の値に戻る最短の小数表記にします（Python版の repr に近い形。極端に小さい・大きい値は固定小数点になります）]
#   処理: [1: 小数点以下の桁数を1から17まで増やし、戻して元の値と同じになる最初の表記を選ぶ; 2: 見つからなければ既定の表記を返す]
#   引数: [value: 小数]
#   戻り値: [String: 表記（必ず小数点を含みます）]
# }
static func py_float(value: float) -> String:
	for digits: int in range(1, 18):
		var text: String = ("%." + str(digits) + "f") % [value]
		if text.to_float() == value:
			return text
	return str(value)


# {
#   責務: [_csv_cell: CSVの1項目を、カンマ・引用符・改行を含む時だけ引用符で囲みます]
#   処理: [1: 特殊な文字を含むか見る; 2: 含むなら引用符を二重にして囲む]
#   引数: [text: 項目の文字]
#   戻り値: [String: CSVの項目]
# }
static func _csv_cell(text: String) -> String:
	if text.contains(",") or text.contains("\"") or text.contains("\n") or text.contains("\r"):
		return "\"" + text.replace("\"", "\"\"") + "\""
	return text


# {
#   責務: [_truthy: 真偽として読める値を真偽にします（Python版の真偽判定と同じく、0・空・nullは偽）]
#   処理: [1: 真偽ならそのまま; 2: 数値は0以外を真; 3: 文字列は空以外を真; 4: それ以外は偽]
#   引数: [value: 値]
#   戻り値: [bool: 真偽]
# }
static func _truthy(value: Variant) -> bool:
	if value is bool:
		return value
	if value is int or value is float:
		return JsonValue.number(value, 0.0) != 0.0
	if value is String:
		return not (value as String).is_empty()
	return false
