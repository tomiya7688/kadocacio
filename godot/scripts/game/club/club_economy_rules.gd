# {
#   責務: [ClubEconomyRules: クラブの経営（支持率・クラブ規模・予算・収入）の係数を godot/data/game/club_economy_rules.json から読んで検証し、読み取り口を一か所に置きます]
#   フィールド: [FORMAT_VERSION: 対応する版; DEFAULT_PATH: 配布版の係数の場所; supporter_initial・supporter_min・supporter_max: 支持率の初期値と範囲; delta_win・delta_draw・delta_loss: 勝ち分け負けの基本の変化; opponent_ratio_limit: 強さの比の範囲（±この値）; win_bonus_max・loss_penalty_max: 格上に勝つ時と格下に負ける時の最大加算; event_multipliers: 試合の重要度ごとの倍率; scale_min・scale_max・scale_initial: クラブ規模の範囲と初期値; scale_up_rating・scale_down_rating: 規模を上げる・下げる支持率の境目; scale_max_step_per_season: 1季の規模の変化の上限; budget_base_by_scale: 規模ごとの基本予算; budget_multiplier_min・budget_multiplier_max: 支持率による予算の倍率の範囲; income_base_by_scale: 規模ごとの公式戦1試合の収入; income_multiplier_min・income_multiplier_max: 支持率による収入の倍率の範囲; default_target_finish_rank: 目標順位の既定値]
#   補足: [係数は全てデータに置きます。値が不正な時は読込を失敗にし、経営を始めません。お金は全て整数で扱います]
# }
class_name ClubEconomyRules
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/club_economy_rules.json"

var supporter_initial: float = 50.0
var supporter_min: float = 0.0
var supporter_max: float = 100.0
var delta_win: float = 1.0
var delta_draw: float = 0.1
var delta_loss: float = -0.8
var opponent_ratio_limit: float = 0.5
var win_bonus_max: float = 0.8
var loss_penalty_max: float = 0.8
var event_multipliers: Dictionary = {}
var scale_min: int = 1
var scale_max: int = 5
var scale_initial: int = 3
var scale_up_rating: float = 75.0
var scale_down_rating: float = 20.0
var scale_max_step_per_season: int = 1
var budget_base_by_scale: Dictionary = {}
var budget_multiplier_min: float = 0.85
var budget_multiplier_max: float = 1.15
var income_base_by_scale: Dictionary = {}
var income_multiplier_min: float = 0.8
var income_multiplier_max: float = 1.2
var default_target_finish_rank: int = 8


# {
#   責務: [load_from_path: 指定の場所のJSONを読み、検証して係数を作ります]
#   処理: [1: ファイルの存在を確かめる; 2: 文字列として読み、JSONとして解析する; 3: from_payloadで検証して作る]
#   引数: [path: 係数の場所（通常は DEFAULT_PATH）]
#   戻り値: [Dictionary: ok（成功の真偽）・rules（成功時の係数、失敗時はnull）・error（失敗の理由。成功時は空文字）]
#   副作用: [ファイルを読むだけで、書き込みません]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("係数のデータが見つかりません: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		return _failure("係数のJSONが解析できません: " + path)
	return from_payload(parsed)


# {
#   責務: [from_payload: 解析済みの係数のデータを検証し、係数を作ります]
#   処理: [1: 版を確かめる; 2: 支持率・規模・予算・収入の各区分を読んで範囲を確かめる; 3: 規模ごとの予算と収入が範囲の全規模にあるか確かめる; 4: 重要度の倍率に既定の「normal」があるか確かめる]
#   引数: [payload: JSONを解析した値（辞書であること）]
#   戻り値: [Dictionary: ok（成功の真偽）・rules（成功時の係数、失敗時はnull）・error（失敗の理由）]
#   エラー: [版が違う・項目が無い・範囲外・規模ごとの値の欠落・倍率が0以下の時は理由つきで失敗を返す]
# }
static func from_payload(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("係数の一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	if _whole(data.get("format_version")) != FORMAT_VERSION:
		return _failure("係数の版が対応していません")
	var supporter: Variant = data.get("supporter")
	var scale: Variant = data.get("scale")
	var budget: Variant = data.get("budget")
	var income: Variant = data.get("income")
	if not (supporter is Dictionary) or not (scale is Dictionary) or not (budget is Dictionary) or not (income is Dictionary):
		return _failure("supporter・scale・budget・incomeのいずれかがオブジェクトではありません")
	var rules: ClubEconomyRules = ClubEconomyRules.new()
	var error: String = rules._read_supporter(supporter as Dictionary)
	if not error.is_empty():
		return _failure(error)
	error = rules._read_scale(scale as Dictionary)
	if not error.is_empty():
		return _failure(error)
	error = rules._read_budget(budget as Dictionary)
	if not error.is_empty():
		return _failure(error)
	error = rules._read_income(income as Dictionary)
	if not error.is_empty():
		return _failure(error)
	var target: Variant = _whole(data.get("target_finish_rank"))
	if target == null or (target as int) < 1:
		return _failure("target_finish_rankは1以上の整数で指定します")
	rules.default_target_finish_rank = target as int
	return {"ok": true, "rules": rules, "error": ""}


# {
#   責務: [_read_supporter: 支持率の係数を読んで範囲を確かめます]
#   処理: [1: 初期値と範囲を読み、範囲の順と初期値の範囲内を確かめる; 2: 勝ち分け負けの基本の変化を読む; 3: 強さの比の範囲と加算の上限を読み、0以上を確かめる; 4: 重要度の倍率を読み、normalが1以上の正の値であることを確かめる]
#   引数: [data: supporterの辞書]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [成功した時だけ係数を書き込みます]
# }
func _read_supporter(data: Dictionary) -> String:
	var initial: Variant = _number(data.get("initial_rating"))
	var minimum: Variant = _number(data.get("min_rating"))
	var maximum: Variant = _number(data.get("max_rating"))
	if initial == null or minimum == null or maximum == null:
		return "supporterの範囲の値が数値ではありません"
	if (minimum as float) >= (maximum as float) or (initial as float) < (minimum as float) or (initial as float) > (maximum as float):
		return "supporterの初期値と範囲が矛盾しています"
	var base: Variant = data.get("base_delta")
	if not base is Dictionary:
		return "supporter.base_deltaがオブジェクトではありません"
	var win: Variant = _number((base as Dictionary).get("win"))
	var draw: Variant = _number((base as Dictionary).get("draw"))
	var loss: Variant = _number((base as Dictionary).get("loss"))
	if win == null or draw == null or loss == null:
		return "supporter.base_deltaの値が数値ではありません"
	if (win as float) <= 0.0 or (loss as float) >= 0.0:
		return "勝ちは正、負けは負の変化で指定します"
	var limit: Variant = _number(data.get("opponent_ratio_limit"))
	var win_bonus: Variant = _number(data.get("win_bonus_max"))
	var loss_penalty: Variant = _number(data.get("loss_penalty_max"))
	if limit == null or win_bonus == null or loss_penalty == null:
		return "強さの比と加算の上限が数値ではありません"
	if (limit as float) <= 0.0 or (win_bonus as float) < 0.0 or (loss_penalty as float) < 0.0:
		return "強さの比の範囲は正、加算の上限は0以上で指定します"
	var multipliers_value: Variant = data.get("event_multipliers")
	if not multipliers_value is Dictionary or not (multipliers_value as Dictionary).has("normal"):
		return "supporter.event_multipliersにnormalの倍率がありません"
	var multipliers: Dictionary = {}
	for key: Variant in (multipliers_value as Dictionary).keys():
		var multiplier: Variant = _number((multipliers_value as Dictionary)[key])
		if not key is String or multiplier == null or (multiplier as float) <= 0.0:
			return "重要度の倍率は正の数で指定します: " + str(key)
		multipliers[key as String] = multiplier as float
	supporter_initial = initial as float
	supporter_min = minimum as float
	supporter_max = maximum as float
	delta_win = win as float
	delta_draw = draw as float
	delta_loss = loss as float
	opponent_ratio_limit = limit as float
	win_bonus_max = win_bonus as float
	loss_penalty_max = loss_penalty as float
	event_multipliers = multipliers
	return ""


# {
#   責務: [_read_scale: クラブ規模の係数を読んで範囲を確かめます]
#   処理: [1: 規模の範囲と初期値を読み、1以上で範囲内か確かめる; 2: 支持率の境目を読み、下の境目が上より低いか確かめる; 3: 1季の変化の上限を読み、1以上で範囲幅以下か確かめる]
#   引数: [data: scaleの辞書]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [成功した時だけ係数を書き込みます]
# }
func _read_scale(data: Dictionary) -> String:
	var minimum: Variant = _whole(data.get("min"))
	var maximum: Variant = _whole(data.get("max"))
	var initial: Variant = _whole(data.get("initial"))
	if minimum == null or maximum == null or initial == null:
		return "scaleの範囲の値は整数で指定します"
	if (minimum as int) < 1 or (minimum as int) > (maximum as int) or (initial as int) < (minimum as int) or (initial as int) > (maximum as int):
		return "scaleの初期値と範囲が矛盾しています"
	var up: Variant = _number(data.get("up_rating"))
	var down: Variant = _number(data.get("down_rating"))
	if up == null or down == null or (down as float) >= (up as float):
		return "scaleの支持率の境目は下の境目が上より低い数で指定します"
	var step: Variant = _whole(data.get("max_step_per_season"))
	if step == null or (step as int) < 1 or (step as int) > (maximum as int) - (minimum as int):
		return "scale.max_step_per_seasonは1以上で範囲の幅以下の整数で指定します"
	scale_min = minimum as int
	scale_max = maximum as int
	scale_initial = initial as int
	scale_up_rating = up as float
	scale_down_rating = down as float
	scale_max_step_per_season = step as int
	return ""


# {
#   責務: [_read_budget: 予算の係数を読んで、規模ごとの基本予算と倍率の範囲を確かめます]
#   処理: [1: 規模ごとの基本予算を読み、範囲の全規模にあって正の整数か確かめる; 2: 倍率の範囲を読み、0より大きく下限が上限以下か確かめる]
#   引数: [data: budgetの辞書]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [成功した時だけ係数を書き込みます]
# }
func _read_budget(data: Dictionary) -> String:
	var bases: Dictionary = {}
	var error: String = _read_scale_table(data.get("base_by_scale"), "budget.base_by_scale", bases)
	if not error.is_empty():
		return error
	var low: Variant = _number(data.get("multiplier_min"))
	var high: Variant = _number(data.get("multiplier_max"))
	if low == null or high == null or (low as float) <= 0.0 or (low as float) > (high as float):
		return "budgetの倍率は0より大きく、下限が上限以下で指定します"
	budget_base_by_scale = bases
	budget_multiplier_min = low as float
	budget_multiplier_max = high as float
	return ""


# {
#   責務: [_read_income: 収入の係数を読んで、規模ごとの試合の収入と倍率の範囲を確かめます]
#   処理: [1: 規模ごとの公式戦の収入を読み、範囲の全規模にあって0以上の整数か確かめる; 2: 倍率の範囲を読み、0より大きく下限が上限以下か確かめる]
#   引数: [data: incomeの辞書]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [成功した時だけ係数を書き込みます]
# }
func _read_income(data: Dictionary) -> String:
	var bases: Dictionary = {}
	var error: String = _read_scale_table(data.get("per_official_match_by_scale"), "income.per_official_match_by_scale", bases)
	if not error.is_empty():
		return error
	var low: Variant = _number(data.get("multiplier_min"))
	var high: Variant = _number(data.get("multiplier_max"))
	if low == null or high == null or (low as float) <= 0.0 or (low as float) > (high as float):
		return "incomeの倍率は0より大きく、下限が上限以下で指定します"
	income_base_by_scale = bases
	income_multiplier_min = low as float
	income_multiplier_max = high as float
	return ""


# {
#   責務: [_read_scale_table: 規模ごとの整数の表を読み、範囲の全規模があるか確かめます]
#   処理: [1: 値が辞書か確かめる; 2: 範囲の規模ごとに「文字列の規模」の鍵を探す; 3: 値が0以上の整数か確かめて出力の辞書へ入れる]
#   引数: [value: 表の値（規模の文字列の鍵と整数の値）; label: 理由に示す項目名; output: 規模の整数の鍵と値を入れる辞書]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [outputへ規模ごとの値を入れます]
# }
func _read_scale_table(value: Variant, label: String, output: Dictionary) -> String:
	if not value is Dictionary:
		return label + "がオブジェクトではありません"
	var table: Dictionary = value as Dictionary
	for scale_number: int in range(scale_min, scale_max + 1):
		var key: String = str(scale_number)
		if not table.has(key):
			return "%s に規模 %s の値がありません" % [label, key]
		var amount: Variant = _whole(table[key])
		if amount == null or (amount as int) < 0:
			return "%s の値は0以上の整数で指定します: %s" % [label, key]
		output[scale_number] = amount as int
	return ""


# {
#   責務: [_number: JSONの値を有限の実数として読みます]
#   処理: [1: 整数と実数のうち有限のものを実数にする; 2: それ以外はnullを返す]
#   引数: [value: JSONから読んだ値]
#   戻り値: [Variant: 有限の実数（float）。読めない時はnull]
# }
static func _number(value: Variant) -> Variant:
	if value is int:
		return float(value as int)
	if value is float and is_finite(value as float):
		return value as float
	return null


# {
#   責務: [_whole: JSONの値を整数として読みます（小数表記で来た整数も受け付けます）]
#   処理: [1: intならそのまま返す; 2: 有限で整数値のfloatを整数にする; 3: それ以外はnullを返す（boolは数値として扱わない）]
#   引数: [value: JSONから読んだ値]
#   戻り値: [Variant: 整数（int）。整数でない時はnull]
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
#   責務: [_failure: 失敗の結果の辞書を作ります]
#   処理: [1: 成功の真偽を偽にし、係数を空にし、理由を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・rules=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "rules": null, "error": message}
