# {
#   責務: [CampaignCompetitionRules: 遊べる大会（リーグの階層と昇降格の枠、カップの参加資格と回戦）の設定を読み、読込時に検証して保持します]
#   フィールド: [FORMAT_VERSION: 設定の版; DEFAULT_PATH: 配布版の設定ファイル; WEEK_LAST: 大会の週の上限（0開始の週の最後の番号）; leagues: 階層順（tierの小さい順）のリーグ定義の配列; cups: カップ定義の配列; _by_id: IDから定義への辞書]
#   補足: [開発用のK1〜K9（league_templates）とは別の設定です。検証に失敗した設定は使わず、理由を返します]
# }
class_name CampaignCompetitionRules
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/playable_competitions.json"
const WEEK_LAST: int = 44
const MAX_TEAMS: int = 64
const MAX_ROUNDS: int = 8
const MAX_RANK: int = 64
const ID_PATTERN: String = "^[a-z0-9_]{1,48}$"

var leagues: Array[Dictionary] = []
var cups: Array[Dictionary] = []
var _by_id: Dictionary = {}
# 日程のずらしでカップを優先するか（true ならカップの週を先に確保し、リーグの試合を後の週へずらす）。
var cup_priority: bool = true


# {
#   責務: [load_from_path: 配布版などの設定ファイルを読み、検証して CampaignCompetitionRules を作ります]
#   処理: [1: ファイルが無ければ失敗を返す; 2: JSONとして解析する; 3: from_payload で検証する]
#   引数: [path: 設定ファイルのパス（res:// など）]
#   戻り値: [Dictionary: {ok: bool, rules: CampaignCompetitionRules（失敗時は null）, error: String}]
#   副作用: [ファイルを読むだけで書き込みません]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("大会の設定が見つかりません: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		return _failure("大会の設定のJSONが解析できません: " + path)
	return from_payload(parsed)


# {
#   責務: [from_payload: 解析済みの設定を検証して CampaignCompetitionRules を作ります]
#   処理: [1: 版を確かめる; 2: リーグとカップの一覧を型と範囲で検証する; 3: IDの重複を拒否する; 4: 階層の連続と昇降格の対応を確かめる; 5: カップの参加資格の式を確かめる; 6: 全て正しい時だけ作る]
#   引数: [payload: JSONを解析した値]
#   戻り値: [Dictionary: {ok, rules, error}]
#   エラー: [版違い・型違い・範囲外・ID重複・階層の欠け・昇降格の枠の不一致・トップの昇格とボトムの降格（枠が0以外）は拒否]
# }
static func from_payload(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("大会の設定の一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	if _whole(data.get("format_version")) != FORMAT_VERSION:
		return _failure("大会の設定のformat_versionが対応していません")
	var league_list: Variant = data.get("leagues")
	if not league_list is Array or (league_list as Array).is_empty():
		return _failure("leaguesは1件以上の配列で指定します")
	var cup_list: Variant = data.get("cups", [])
	if not cup_list is Array:
		return _failure("cupsは配列で指定します")
	var rules: CampaignCompetitionRules = CampaignCompetitionRules.new()
	var schedule: Variant = data.get("schedule", {})
	if not schedule is Dictionary or not (schedule as Dictionary).get("cup_priority", true) is bool:
		return _failure("scheduleはオブジェクトで、cup_priorityは真偽値で指定します")
	rules.cup_priority = (schedule as Dictionary).get("cup_priority", true) as bool
	var known: Dictionary = {"league": {}, "cup": {}}
	for raw: Variant in league_list as Array:
		if not raw is Dictionary:
			return _failure("リーグの定義がオブジェクトではありません")
		var error: String = _league_error(raw as Dictionary)
		if not error.is_empty():
			return _failure(error)
		var league_id: String = str((raw as Dictionary)["id"])
		if rules._by_id.has(league_id):
			return _failure("大会のIDが重複しています: " + league_id)
		rules._by_id[league_id] = raw
		(known["league"] as Dictionary)[league_id] = true
		rules.leagues.append((raw as Dictionary).duplicate(true))
	for raw: Variant in cup_list as Array:
		if not raw is Dictionary:
			return _failure("カップの定義がオブジェクトではありません")
		var cup_id: String = str((raw as Dictionary).get("id", ""))
		if not _valid_id(cup_id):
			return _failure("カップのIDが不正です: " + cup_id)
		if rules._by_id.has(cup_id):
			return _failure("大会のIDが重複しています: " + cup_id)
		(known["cup"] as Dictionary)[cup_id] = true
		rules._by_id[cup_id] = raw
		rules.cups.append((raw as Dictionary).duplicate(true))
	# 階層順に並べ、1から連続していることを確かめます。
	rules.leagues.sort_custom(func(left: Dictionary, right: Dictionary) -> bool: return JsonValue.integer(left["tier"]) < JsonValue.integer(right["tier"]))
	for index: int in rules.leagues.size():
		if JsonValue.integer(rules.leagues[index]["tier"]) != index + 1:
			return _failure("リーグの階層は1から連続している必要があります")
	var error_text: String = _cross_error(rules)
	if not error_text.is_empty():
		return _failure(error_text)
	for cup: Dictionary in rules.cups:
		var rule_error: String = _rule_error(cup.get("qualification"), known, 0)
		if not rule_error.is_empty():
			return _failure("カップ %s の参加資格: %s" % [str(cup["id"]), rule_error])
		var cup_error: String = _cup_error(cup)
		if not cup_error.is_empty():
			return _failure(cup_error)
	return {"ok": true, "rules": rules, "error": ""}


# {
#   責務: [league_ids: 階層順のリーグIDの一覧を返します]
#   処理: [1: 階層順の定義からIDを集める]
#   引数: []
#   戻り値: [Array[String]: 上の階層から順のリーグID]
# }
func league_ids() -> Array[String]:
	var result: Array[String] = []
	for league: Dictionary in leagues:
		result.append(str(league["id"]))
	return result


# {
#   責務: [cup_ids: カップのIDの一覧を定義順で返します]
#   処理: [1: カップ定義からIDを集める]
#   引数: []
#   戻り値: [Array[String]: カップのID]
# }
func cup_ids() -> Array[String]:
	var result: Array[String] = []
	for cup: Dictionary in cups:
		result.append(str(cup["id"]))
	return result


# {
#   責務: [definition: IDの大会定義（複製）を返します]
#   処理: [1: IDで辞書から探す; 2: 無ければ空の辞書を返す]
#   引数: [competition_id: 大会ID]
#   戻り値: [Dictionary: 大会定義（無ければ空）]
# }
func definition(competition_id: String) -> Dictionary:
	if not _by_id.has(competition_id):
		return {}
	return (_by_id[competition_id] as Dictionary).duplicate(true)


# {
#   責務: [tier_of: リーグの階層を返します]
#   処理: [1: リーグ定義の tier を読む; 2: リーグで無ければ0を返す]
#   引数: [league_id: リーグID]
#   戻り値: [int: 階層（1が最上位）。リーグで無ければ0]
# }
func tier_of(league_id: String) -> int:
	for league: Dictionary in leagues:
		if str(league["id"]) == league_id:
			return JsonValue.integer(league["tier"])
	return 0


# {
#   責務: [upper_id: 一つ上の階層のリーグIDを返します]
#   処理: [1: 階層が2以上なら一つ上の定義のIDを返す; 2: 最上位や無い大会は空を返す]
#   引数: [league_id: リーグID]
#   戻り値: [String: 上の階層のリーグID（無ければ空）]
# }
func upper_id(league_id: String) -> String:
	var tier: int = tier_of(league_id)
	if tier <= 1:
		return ""
	return str(leagues[tier - 2]["id"])


# {
#   責務: [lower_id: 一つ下の階層のリーグIDを返します]
#   処理: [1: 最下位でなければ一つ下の定義のIDを返す; 2: 最下位や無い大会は空を返す]
#   引数: [league_id: リーグID]
#   戻り値: [String: 下の階層のリーグID（無ければ空）]
# }
func lower_id(league_id: String) -> String:
	var tier: int = tier_of(league_id)
	if tier == 0 or tier >= leagues.size():
		return ""
	return str(leagues[tier]["id"])


# {
#   責務: [total_teams: 全リーグの所属チーム数の合計を返します]
#   処理: [1: 各リーグの teams を足す]
#   引数: []
#   戻り値: [int: 全リーグのチーム数の合計]
# }
func total_teams() -> int:
	var total: int = 0
	for league: Dictionary in leagues:
		total += JsonValue.integer(league["teams"])
	return total


# {
#   責務: [_league_error: リーグ定義の一件の型と範囲を検証します]
#   処理: [1: IDと種別を確かめる; 2: 階層・チーム数・週の範囲を確かめる; 3: 昇降格の枠と目標IDを確かめる; 4: 枠の合計がチーム数を超えないか確かめる]
#   引数: [entry: リーグ定義の辞書]
#   戻り値: [String: 問題の説明（問題が無ければ空文字）]
# }
static func _league_error(entry: Dictionary) -> String:
	var league_id: String = str(entry.get("id", ""))
	if not _valid_id(league_id):
		return "リーグのIDが不正です: " + league_id
	if entry.get("type") != "league":
		return "リーグの種別はleagueで指定します: " + league_id
	var tier: Variant = _whole(entry.get("tier"))
	if tier == null or (tier as int) < 1:
		return "階層（tier）は1以上の整数です: " + league_id
	var teams: Variant = _whole(entry.get("teams"))
	if teams == null or (teams as int) < 2 or (teams as int) > MAX_TEAMS:
		return "チーム数は2〜%d の整数です: %s" % [MAX_TEAMS, league_id]
	if entry.get("rounds") != "home_away":
		return "リーグの節の形式はhome_awayで指定します: " + league_id
	var promotion_value: Variant = entry.get("promotion")
	var relegation_value: Variant = entry.get("relegation")
	if not promotion_value is Dictionary or not relegation_value is Dictionary:
		return "promotionとrelegationはオブジェクトで指定します: " + league_id
	var promotion_error: String = _slot_error(promotion_value as Dictionary, teams as int)
	if not promotion_error.is_empty():
		return "%s の promotion: %s" % [league_id, promotion_error]
	var relegation_error: String = _slot_error(relegation_value as Dictionary, teams as int)
	if not relegation_error.is_empty():
		return "%s の relegation: %s" % [league_id, relegation_error]
	var slots: int = JsonValue.integer((promotion_value as Dictionary)["direct"]) + JsonValue.integer((promotion_value as Dictionary)["playoff"]) + JsonValue.integer((relegation_value as Dictionary)["direct"]) + JsonValue.integer((relegation_value as Dictionary)["playoff"])
	if slots > (teams as int):
		return "昇降格の枠の合計がチーム数を超えています: " + league_id
	var weeks: Variant = entry.get("calendar_weeks")
	if not weeks is Array or (weeks as Array).size() != 2:
		return "calendar_weeksは [最初の週, 最後の週] で指定します: " + league_id
	var first: Variant = _whole((weeks as Array)[0])
	var last: Variant = _whole((weeks as Array)[1])
	if first == null or last == null or (first as int) < 0 or (first as int) > (last as int) or (last as int) > WEEK_LAST:
		return "calendar_weeksの範囲が不正です: " + league_id
	var threshold: Variant = _whole(entry.get("yellow_card_threshold"))
	if threshold == null or (threshold as int) < 1:
		return "yellow_card_thresholdは1以上の整数です: " + league_id
	var multiplier: Variant = entry.get("supporter_multiplier")
	if not (multiplier is int or multiplier is float) or not is_finite(JsonValue.number(multiplier, 0.0)) or JsonValue.number(multiplier, 0.0) <= 0.0:
		return "supporter_multiplierは0より大きい数です: " + league_id
	return ""


# {
#   責務: [_slot_error: 昇降格の枠（direct・playoff・target_competition_id）を検証します]
#   処理: [1: 直接と入替戦の枠が0以上の整数か確かめる; 2: 枠の合計がチーム数を超えないか確かめる; 3: 目標IDが文字列か確かめる]
#   引数: [slot: 枠の辞書; teams: チーム数]
#   戻り値: [String: 問題の説明（無ければ空文字）]
# }
static func _slot_error(slot: Dictionary, teams: int) -> String:
	var direct: Variant = _whole(slot.get("direct"))
	var playoff: Variant = _whole(slot.get("playoff"))
	if direct == null or playoff == null or (direct as int) < 0 or (playoff as int) < 0:
		return "direct と playoff は0以上の整数です"
	if (direct as int) + (playoff as int) > teams:
		return "枠がチーム数を超えています"
	if not slot.get("target_competition_id") is String:
		return "target_competition_idは文字列です"
	return ""


# {
#   責務: [_cross_error: 階層どうしの昇降格の対応（目標・枠の一致・両端の0）を検証します]
#   処理: [1: 最上位は昇格の枠と目標を0・空にする; 2: 最下位は降格の枠と目標を0・空にする; 3: 下の階層の昇格の枠と目標が、上の階層の降格の枠と目標に一致するか確かめる]
#   引数: [rules: 階層順に並んだ設定]
#   戻り値: [String: 問題の説明（無ければ空文字）]
# }
static func _cross_error(rules: CampaignCompetitionRules) -> String:
	var count: int = rules.leagues.size()
	for index: int in count:
		var league: Dictionary = rules.leagues[index]
		var league_id: String = str(league["id"])
		var promotion: Dictionary = league["promotion"] as Dictionary
		var relegation: Dictionary = league["relegation"] as Dictionary
		if index == 0:
			if JsonValue.integer(promotion["direct"]) != 0 or JsonValue.integer(promotion["playoff"]) != 0 or str(promotion["target_competition_id"]) != "":
				return "最上位のリーグには昇格の枠を置けません: " + league_id
		else:
			var upper: Dictionary = rules.leagues[index - 1]
			if str(promotion["target_competition_id"]) != str(upper["id"]):
				return "昇格の目標は一つ上の階層にしてください: " + league_id
			var upper_relegation: Dictionary = upper["relegation"] as Dictionary
			if JsonValue.integer(promotion["direct"]) != JsonValue.integer(upper_relegation["direct"]) or JsonValue.integer(promotion["playoff"]) != JsonValue.integer(upper_relegation["playoff"]):
				return "昇格と降格の枠が一致しません: %s と %s" % [league_id, str(upper["id"])]
		if index == count - 1:
			if JsonValue.integer(relegation["direct"]) != 0 or JsonValue.integer(relegation["playoff"]) != 0 or str(relegation["target_competition_id"]) != "":
				return "最下位のリーグには降格の枠を置けません: " + league_id
		else:
			if str(relegation["target_competition_id"]) != str(rules.leagues[index + 1]["id"]):
				return "降格の目標は一つ下の階層にしてください: " + league_id
	return ""


# {
#   責務: [_cup_error: カップ定義（型・回戦数・週・試合の決まり）を検証します]
#   処理: [1: 種別がknockoutか確かめる; 2: 回戦数の範囲を確かめる; 3: 週の配列が回戦数と同じ長さで増えるか確かめる; 4: 試合の決まりがsingle_matchか確かめる]
#   引数: [cup: カップ定義]
#   戻り値: [String: 問題の説明（無ければ空文字）]
# }
static func _cup_error(cup: Dictionary) -> String:
	var cup_id: String = str(cup.get("id", ""))
	if cup.get("type") != "knockout":
		return "カップの種別はknockoutで指定します: " + cup_id
	var rounds: Variant = _whole(cup.get("rounds"))
	if rounds == null or (rounds as int) < 1 or (rounds as int) > MAX_ROUNDS:
		return "カップの回戦数が不正です: " + cup_id
	var weeks: Variant = cup.get("calendar_weeks")
	if not weeks is Array or (weeks as Array).size() != (rounds as int):
		return "カップの週は回戦数と同じ数で指定します: " + cup_id
	var previous: int = -1
	for raw: Variant in weeks as Array:
		var week: Variant = _whole(raw)
		if week == null or (week as int) <= previous or (week as int) > WEEK_LAST:
			return "カップの週は増える順の0〜%d で指定します: %s" % [WEEK_LAST, cup_id]
		previous = week as int
	if cup.get("tie_rule") != "single_match":
		return "カップの試合の決まりはsingle_matchだけ対応します: " + cup_id
	# 参加数は全ての回戦で相手が組めるように、回戦ごとに偶数のまま半分ずつ減って1になる数にします。
	var teams: Variant = _whole(cup.get("teams"))
	if teams == null or (teams as int) < 2 or (teams as int) > MAX_TEAMS:
		return "カップの参加数は2〜%d の整数で指定します: %s" % [MAX_TEAMS, cup_id]
	var remaining: int = teams as int
	for round_index: int in rounds as int:
		if remaining % 2 != 0:
			return "カップの参加数と回戦数が合いません（回戦 %d で %d チームは組めません）: %s" % [round_index + 1, remaining, cup_id]
		remaining /= 2
	if remaining != 1:
		return "カップの参加数は 2 の回戦数乗にしてください: " + cup_id
	return ""


# {
#   責務: [_rule_error: 参加資格の式（all・any・league_rank_at_most・previous_cup_winner・tier_at_most）を再帰的に検証します]
#   処理: [1: 式が一つのキーだけを持つか確かめる; 2: 複数条件は空でない配列で再帰する; 3: 順位・大会ID・階層の型と範囲を確かめる]
#   引数: [rule: 参加資格の式; known: 既知のリーグIDとカップIDの集合; depth: 再帰の深さ（10を超えると拒否）]
#   戻り値: [String: 問題の説明（無ければ空文字）]
# }
static func _rule_error(rule: Variant, known: Dictionary, depth: int) -> String:
	if depth > 10:
		return "式が深すぎます"
	if not rule is Dictionary or (rule as Dictionary).size() != 1:
		return "式はキーを1つだけ持つオブジェクトで書きます"
	var key: String = str((rule as Dictionary).keys()[0])
	var value: Variant = (rule as Dictionary)[key]
	match key:
		"all", "any":
			if not value is Array or (value as Array).is_empty():
				return "%s は1件以上の式の配列で書きます" % key
			for child: Variant in value as Array:
				var child_error: String = _rule_error(child, known, depth + 1)
				if not child_error.is_empty():
					return child_error
			return ""
		"league_rank_at_most":
			if not value is Dictionary:
				return "league_rank_at_mostはオブジェクトで書きます"
			var competition: String = str((value as Dictionary).get("competition_id", ""))
			var rank: Variant = _whole((value as Dictionary).get("rank"))
			if not (known["league"] as Dictionary).has(competition):
				return "順位の対象のリーグが存在しません: " + competition
			if rank == null or (rank as int) < 1 or (rank as int) > MAX_RANK:
				return "順位は1〜%d の整数です" % MAX_RANK
			return ""
		"previous_cup_winner":
			if not value is Dictionary:
				return "previous_cup_winnerはオブジェクトで書きます"
			var cup: String = str((value as Dictionary).get("competition_id", ""))
			if not (known["cup"] as Dictionary).has(cup):
				return "前回優勝の対象のカップが存在しません: " + cup
			return ""
		"tier_at_most":
			var tier: Variant = _whole(value)
			if tier == null or (tier as int) < 1:
				return "tier_at_mostは1以上の整数です"
			return ""
		_:
			return "未知の参加資格の式です: " + key


# {
#   責務: [_valid_id: 大会IDが規則（英小文字・数字・_、1〜48文字）に合うかを返します]
#   処理: [1: 正規表現で確かめる]
#   引数: [text: 検査する文字列]
#   戻り値: [bool: 合えばtrue]
# }
static func _valid_id(text: String) -> bool:
	var pattern: RegEx = RegEx.create_from_string(ID_PATTERN)
	return pattern.search(text) != null


# {
#   責務: [_whole: 整数として読める値を int で返し、そうでなければ null を返します]
#   処理: [1: JsonValue で整数か確かめる; 2: 整数なら int に変換する; 3: それ以外は null]
#   引数: [value: 検査する値]
#   戻り値: [Variant: int（整数の時）または null]
# }
static func _whole(value: Variant) -> Variant:
	if not JsonValue.integer_valid(value):
		return null
	return JsonValue.integer(value)


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽、rules を null にして理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, rules: null, error: 理由}]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "rules": null, "error": message}
