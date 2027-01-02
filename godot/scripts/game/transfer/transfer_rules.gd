# {
#   責務: [TransferRules: 移籍市場・オファー・25人枠・契約の係数を godot/data/game/transfer_rules.json から読んで検証し、読み取り口を一か所に置きます]
#   フィールド: [FORMAT_VERSION: 対応する版; DEFAULT_PATH: 配布版の係数の場所; max_players: 25人枠の上限; min_starters・max_starters: 先発の人数の範囲; min_goalkeepers・goalkeeper_position_y: GKの最低人数と配置Y; salary_base・salary_overall_weight・salary_potential_weight: 提示年俸の式の係数; performance_min・performance_max: 前季の実績による倍率の範囲; salary_minimum: 年俸の最小値; overall_max: 総合値の上限; free_agent_max・contracted_max: 表示する候補の上限; deadline_week: 移籍期限の週; resolve_min_weeks・resolve_max_weeks: 交渉の返答までの週数の範囲; free_agent_min_ratio: 自由契約の選手が受ける提示額の比の下限; acceptance_*: 既契約選手の受諾率の式の係数; length_seasons: 契約の季数（1のみ）]
#   補足: [係数は全てデータに置きます。値が不正な時は読込を失敗にし、市場を始めません。お金と人数は全て整数で扱います]
# }
class_name TransferRules
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/transfer_rules.json"

var max_players: int = 25
var min_starters: int = 7
var max_starters: int = 11
var min_goalkeepers: int = 1
var goalkeeper_position_y: int = 11
var salary_base: int = 50
var salary_overall_weight: float = 0.18
var salary_potential_weight: float = 60.0
var performance_min: float = 0.85
var performance_max: float = 1.2
var salary_minimum: int = 1
var overall_max: float = 100.0
var free_agent_max: int = 12
var contracted_max: int = 18
var deadline_week: int = 30
var resolve_min_weeks: int = 1
var resolve_max_weeks: int = 3
var free_agent_min_ratio: float = 1.0
# 更改の希望額の上限（今の年俸に対する上げ幅の比。0.10 なら 1.10 倍まで。暫定値で #172 で調整）
var renewal_raise_limit: float = 0.10
var acceptance_base: float = 0.35
var acceptance_salary_ratio_weight: float = 0.3
var acceptance_club_scale_weight: float = 0.1
var acceptance_opportunity_weight: float = 0.25
var acceptance_min: float = 0.05
var acceptance_max: float = 0.95
var length_seasons: int = 1
var performance_full_minutes: int = 900
var performance_full_goals: int = 10
var performance_minutes_weight: float = 0.6
var performance_goal_weight: float = 0.4


# {
#   責務: [load_from_path: 配布版の係数のファイルを読んで検証します]
#   処理: [1: ファイルの有無を確かめる; 2: JSONとして解析する; 3: from_payload で検証する]
#   引数: [path: 係数のファイルのパス]
#   戻り値: [Dictionary: {ok: bool, rules: TransferRules（失敗時は null）, error: String}]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("係数のデータが見つかりません: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		return _failure("係数のJSONが解析できません: " + path)
	return from_payload(parsed)


# {
#   責務: [from_payload: 解析済みの係数を検証して TransferRules を作ります]
#   処理: [1: 版とセクションの型を確かめる; 2: 各セクションの値を読み、範囲と大小関係を検証する; 3: 全て正しい時だけ係数を作る]
#   引数: [payload: JSONを解析した値]
#   戻り値: [Dictionary: {ok: bool, rules: TransferRules（失敗時は null）, error: String}]
# }
static func from_payload(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("係数の一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	if _whole(data.get("format_version")) != FORMAT_VERSION:
		return _failure("係数の版が対応していません")
	var sections: Array[String] = ["roster", "salary", "pool", "window", "negotiation", "contract", "performance"]
	for key: String in sections:
		if not data.get(key) is Dictionary:
			return _failure("係数のセクションがオブジェクトではありません: " + key)
	var rules: TransferRules = TransferRules.new()
	var error: String = rules._read_roster(data["roster"] as Dictionary)
	if error.is_empty():
		error = rules._read_salary(data["salary"] as Dictionary)
	if error.is_empty():
		error = rules._read_pool_window(data["pool"] as Dictionary, data["window"] as Dictionary)
	if error.is_empty():
		error = rules._read_negotiation(data["negotiation"] as Dictionary)
	if error.is_empty():
		error = rules._read_contract(data["contract"] as Dictionary)
	if error.is_empty():
		error = rules._read_performance(data["performance"] as Dictionary)
	if not error.is_empty():
		return _failure(error)
	return {"ok": true, "rules": rules, "error": ""}


# {
#   責務: [_read_roster: 25人枠・先発の人数・GKの係数を読んで検証します]
#   処理: [1: 各値を整数として読む; 2: 範囲と大小関係を確かめる; 3: 値を写す]
#   引数: [section: roster のセクション]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_roster(section: Dictionary) -> String:
	var values: Dictionary = _read_ints(section, ["max_players", "min_starters", "max_starters", "min_goalkeepers", "goalkeeper_position_y"])
	if values.has("error"):
		return "roster: " + str(values["error"])
	if (values["max_players"] as int) < 1 or (values["min_starters"] as int) < 1 or (values["max_starters"] as int) < (values["min_starters"] as int):
		return "roster: 人数の範囲が不正です"
	if (values["min_goalkeepers"] as int) < 0 or (values["goalkeeper_position_y"] as int) < 1 or (values["goalkeeper_position_y"] as int) > 11:
		return "roster: GKの値が不正です"
	max_players = values["max_players"] as int
	min_starters = values["min_starters"] as int
	max_starters = values["max_starters"] as int
	min_goalkeepers = values["min_goalkeepers"] as int
	goalkeeper_position_y = values["goalkeeper_position_y"] as int
	return ""


# {
#   責務: [_read_salary: 提示年俸の式の係数を読んで検証します]
#   処理: [1: 整数と実数を読む; 2: 範囲（倍率の下限が上限以下、最小値は1以上）を確かめる; 3: 値を写す]
#   引数: [section: salary のセクション]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_salary(section: Dictionary) -> String:
	var ints: Dictionary = _read_ints(section, ["base", "minimum"])
	if ints.has("error"):
		return "salary: " + str(ints["error"])
	var reals: Dictionary = _read_reals(section, ["overall_weight", "potential_weight", "performance_min", "performance_max", "overall_max"])
	if reals.has("error"):
		return "salary: " + str(reals["error"])
	if (ints["minimum"] as int) < 1 or (ints["base"] as int) < 0:
		return "salary: 年俸の最小値か基本値が不正です"
	if (reals["performance_min"] as float) <= 0.0 or (reals["performance_min"] as float) > (reals["performance_max"] as float):
		return "salary: 実績の倍率の範囲が不正です"
	if (reals["overall_max"] as float) <= 0.0 or (reals["overall_weight"] as float) < 0.0 or (reals["potential_weight"] as float) < 0.0:
		return "salary: 総合値・係数が不正です"
	salary_base = ints["base"] as int
	salary_minimum = ints["minimum"] as int
	salary_overall_weight = reals["overall_weight"] as float
	salary_potential_weight = reals["potential_weight"] as float
	performance_min = reals["performance_min"] as float
	performance_max = reals["performance_max"] as float
	overall_max = reals["overall_max"] as float
	return ""


# {
#   責務: [_read_pool_window: 候補の上限と移籍期限の係数を読んで検証します]
#   処理: [1: 整数を読む; 2: 上限と期限が0以上かを確かめる; 3: 値を写す]
#   引数: [pool: pool のセクション; window: window のセクション]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_pool_window(pool: Dictionary, window: Dictionary) -> String:
	var pool_values: Dictionary = _read_ints(pool, ["free_agent_max", "contracted_max"])
	if pool_values.has("error"):
		return "pool: " + str(pool_values["error"])
	var window_values: Dictionary = _read_ints(window, ["deadline_week"])
	if window_values.has("error"):
		return "window: " + str(window_values["error"])
	if (pool_values["free_agent_max"] as int) < 0 or (pool_values["contracted_max"] as int) < 0 or (window_values["deadline_week"] as int) < 0:
		return "pool・windowの値が負です"
	free_agent_max = pool_values["free_agent_max"] as int
	contracted_max = pool_values["contracted_max"] as int
	deadline_week = window_values["deadline_week"] as int
	return ""


# {
#   責務: [_read_negotiation: 交渉の返答までの週数・自由契約の比・受諾率の係数を読んで検証します]
#   処理: [1: 週数を整数で読む; 2: 受諾率の係数を実数で読む; 3: 範囲と大小関係（週数・確率は0〜1）を確かめる; 4: 値を写す]
#   引数: [section: negotiation のセクション]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_negotiation(section: Dictionary) -> String:
	var ints: Dictionary = _read_ints(section, ["resolve_min_weeks", "resolve_max_weeks"])
	if ints.has("error"):
		return "negotiation: " + str(ints["error"])
	var reals: Dictionary = _read_reals(section, ["free_agent_min_ratio", "renewal_raise_limit"])
	if reals.has("error"):
		return "negotiation: " + str(reals["error"])
	var acceptance: Variant = section.get("acceptance")
	if not acceptance is Dictionary:
		return "negotiation: acceptanceがオブジェクトではありません"
	var chances: Dictionary = _read_reals(acceptance as Dictionary, ["base", "salary_ratio_weight", "club_scale_weight", "opportunity_weight", "min", "max"])
	if chances.has("error"):
		return "acceptance: " + str(chances["error"])
	if (ints["resolve_min_weeks"] as int) < 1 or (ints["resolve_max_weeks"] as int) < (ints["resolve_min_weeks"] as int):
		return "negotiation: 返答の週数の範囲が不正です"
	if (reals["free_agent_min_ratio"] as float) <= 0.0:
		return "negotiation: 自由契約の比が不正です"
	if (reals["renewal_raise_limit"] as float) < 0.0 or (reals["renewal_raise_limit"] as float) > 1.0:
		return "negotiation: 更改の上限率は0以上1以下です"
	if (chances["min"] as float) < 0.0 or (chances["max"] as float) > 1.0 or (chances["min"] as float) > (chances["max"] as float):
		return "acceptance: 受諾率の範囲が不正です"
	resolve_min_weeks = ints["resolve_min_weeks"] as int
	resolve_max_weeks = ints["resolve_max_weeks"] as int
	free_agent_min_ratio = reals["free_agent_min_ratio"] as float
	renewal_raise_limit = reals["renewal_raise_limit"] as float
	acceptance_base = chances["base"] as float
	acceptance_salary_ratio_weight = chances["salary_ratio_weight"] as float
	acceptance_club_scale_weight = chances["club_scale_weight"] as float
	acceptance_opportunity_weight = chances["opportunity_weight"] as float
	acceptance_min = chances["min"] as float
	acceptance_max = chances["max"] as float
	return ""


# {
#   責務: [_read_contract: 契約の季数と実績の既定値を読んで検証します]
#   処理: [1: 季数を整数で読む; 2: 季数が1（1年契約）であることと実績の既定値の範囲を確かめる; 3: 値を写す]
#   引数: [section: contract のセクション]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_contract(section: Dictionary) -> String:
	var ints: Dictionary = _read_ints(section, ["length_seasons"])
	if ints.has("error"):
		return "contract: " + str(ints["error"])
	if (ints["length_seasons"] as int) != 1:
		return "contract: 契約は1年契約（length_seasons = 1）のみ対応します"
	length_seasons = ints["length_seasons"] as int
	return ""


# {
#   責務: [_read_performance: 前季の実績（出場時間の分数と得点）から年俸の倍率を出すための係数を読んで検証します]
#   処理: [1: 満点の分数と得点を1以上の整数で読む; 2: 重みを0〜1の実数で読み、合計が1であることを確かめる; 3: 値を写す]
#   引数: [section: performance のセクション]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_performance(section: Dictionary) -> String:
	var ints: Dictionary = _read_ints(section, ["full_minutes", "full_goals"])
	if ints.has("error"):
		return "performance: " + str(ints["error"])
	var reals: Dictionary = _read_reals(section, ["minutes_weight", "goal_weight"])
	if reals.has("error"):
		return "performance: " + str(reals["error"])
	if (ints["full_minutes"] as int) < 1 or (ints["full_goals"] as int) < 1:
		return "performance: 満点の分数と得点は1以上です"
	var minutes_weight: float = reals["minutes_weight"] as float
	var goal_weight: float = reals["goal_weight"] as float
	if minutes_weight < 0.0 or goal_weight < 0.0 or absf(minutes_weight + goal_weight - 1.0) > 0.000001:
		return "performance: 重みは0以上で、合計が1です"
	performance_full_minutes = ints["full_minutes"] as int
	performance_full_goals = ints["full_goals"] as int
	performance_minutes_weight = minutes_weight
	performance_goal_weight = goal_weight
	return ""


# {
#   責務: [_read_ints: 指定のキーの整数を読み、欠けていたり整数でなければ理由を返します]
#   処理: [1: 各キーを整数として読む; 2: 失敗したキーの理由を返す; 3: 全て読めたら値の辞書を返す]
#   引数: [section: 読む辞書; keys: 読むキーの一覧]
#   戻り値: [Dictionary: 成功はキーから整数への辞書、失敗は {error: 理由}]
# }
static func _read_ints(section: Dictionary, keys: Array[String]) -> Dictionary:
	var result: Dictionary = {}
	for key: String in keys:
		var value: Variant = _whole(section.get(key))
		if value == null:
			return {"error": key + "は整数で指定します"}
		result[key] = value as int
	return result


# {
#   責務: [_read_reals: 指定のキーの実数を読み、欠けていたり有限でなければ理由を返します]
#   処理: [1: 各キーを実数として読む; 2: 失敗したキーの理由を返す; 3: 全て読めたら値の辞書を返す]
#   引数: [section: 読む辞書; keys: 読むキーの一覧]
#   戻り値: [Dictionary: 成功はキーから実数への辞書、失敗は {error: 理由}]
# }
static func _read_reals(section: Dictionary, keys: Array[String]) -> Dictionary:
	var result: Dictionary = {}
	for key: String in keys:
		var value: Variant = section.get(key)
		if not (value is int or value is float):
			return {"error": key + "は有限の数で指定します"}
		var number: float = _to_float(value)
		if not is_finite(number):
			return {"error": key + "は有限の数で指定します"}
		result[key] = number
	return result


# {
#   責務: [_to_float: 整数か実数の値を実数にします]
#   処理: [1: int なら実数へ変換する; 2: それ以外は実数として返す]
#   引数: [value: 整数か実数の値]
#   戻り値: [float: 実数]
# }
static func _to_float(value: Variant) -> float:
	if value is int:
		return float(value as int)
	return value as float


# {
#   責務: [_whole: 整数として扱える値（整数、または小数点以下が0の有限の実数）を整数にします]
#   処理: [1: int はそのまま返す; 2: float は有限で整数値の時だけ整数にする; 3: それ以外は null]
#   引数: [value: 読む値]
#   戻り値: [Variant: 整数（int）または null]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value as int
	if value is float:
		var number: float = value as float
		if is_finite(number) and absf(number) < 9.0e18 and number == floorf(number):
			return int(number)
	return null


# {
#   責務: [_failure: 読込の失敗の結果を作ります]
#   処理: [1: ok を偽にして理由を入れた辞書を返す]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, rules: null, error: 理由}]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "rules": null, "error": message}
