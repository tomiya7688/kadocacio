# {
#   責務: [LeagueEvalOptions: リーグ評価CLIの引数から数値・設定・再開の内容を決め、誤りを分類名つきで返します。Python版 developer_league_evaluator.py の _new_config・_resume_config・_check_processes に当たります]
#   補足: [既定値と正規化は Python 版と同じです。保存先と試合の刻み上限だけ、Godot版の検査用の指定を持ちます]
# }
class_name LeagueEvalOptions
extends RefCounted

const COMMAND: String = "league-evaluator"
const CHECKPOINT_NAME: String = "checkpoint.json"
const DEFAULT_TEMPLATE: String = "default"
const DEFAULT_QUALITY: String = "PRECISE"
const DEFAULT_HOURS: float = 8.0
const DEFAULT_CPU_LIMIT: int = 100
const DEFAULT_MAX_PROCESSES: int = 8
const DEFAULT_SAMPLE_EVERY_STEPS: int = 18
const FLAGS: PackedStringArray = ["json", "dry-run", "overwrite", "debug", "list-templates", "stop-on-error", "no-stop-on-error"]
const OPTIONS: PackedStringArray = [
	"template", "leagues", "hours", "seasons", "quality", "cpu-limit", "processes", "max-processes",
	"sample-every-steps", "max-matchdays", "output-name", "output", "resume", "output-dir", "step-limit",
]


# {
#   責務: [parse_numbers: 数値の引数を読み、誤りは理由つきで返します（未指定は null）]
#   処理: [1: 整数の引数を整数として読む; 2: 小数の引数を小数として読む; 3: 誤りは ok=false と理由にする]
#   引数: [parsed: 解釈済みの引数（CliOptions）]
#   戻り値: [Dictionary: ok・message と hours・seasons・cpu_limit・max_processes・sample_every_steps・max_matchdays・step_limit（未指定は null）]
# }
static func parse_numbers(parsed: CliOptions) -> Dictionary:
	var result: Dictionary = {"ok": true, "message": ""}
	for key: String in ["seasons", "cpu-limit", "max-processes", "sample-every-steps", "max-matchdays", "step-limit"]:
		var read: Dictionary = _integer_or_null(parsed, key)
		if not read["ok"]:
			return {"ok": false, "message": "--%s は整数で指定してください: %s" % [key, parsed.text(key, "")]}
		result[key] = read["value"]
	var hours: Dictionary = _decimal_or_null(parsed, "hours")
	if not hours["ok"]:
		return {"ok": false, "message": "--hours は数字で指定してください: %s" % parsed.text("hours", "")}
	result["hours"] = hours["value"]
	return result


# {
#   責務: [_integer_or_null: 整数の引数を読みます（未指定は value が null、誤りは ok が偽）]
#   処理: [1: 無ければ value を null にする; 2: 整数の表記なら値を入れる; 3: それ以外は ok を偽にする]
#   引数: [parsed: 解釈済みの引数; key: 引数の名前]
#   戻り値: [Dictionary: ok（真偽）と value（整数またはnull）]
# }
static func _integer_or_null(parsed: CliOptions, key: String) -> Dictionary:
	if not parsed.has(key):
		return {"ok": true, "value": null}
	var text: String = parsed.text(key, "").strip_edges()
	if not text.is_valid_int():
		return {"ok": false, "value": null}
	return {"ok": true, "value": text.to_int()}


# {
#   責務: [_decimal_or_null: 小数の引数を読みます（未指定は value が null、誤りは ok が偽）]
#   処理: [1: 無ければ value を null にする; 2: 数値の表記なら値を入れる; 3: それ以外は ok を偽にする]
#   引数: [parsed: 解釈済みの引数; key: 引数の名前]
#   戻り値: [Dictionary: ok（真偽）と value（小数またはnull）]
# }
static func _decimal_or_null(parsed: CliOptions, key: String) -> Dictionary:
	if not parsed.has(key):
		return {"ok": true, "value": null}
	var text: String = parsed.text(key, "").strip_edges()
	if not text.is_valid_float():
		return {"ok": false, "value": null}
	return {"ok": true, "value": text.to_float()}


# {
#   責務: [check_processes: --processesが auto か1以上の整数かを確かめます]
#   処理: [1: 未指定か auto なら通す; 2: 整数で1以上なら通す; 3: それ以外は誤り]
#   引数: [value: --processesの値（未指定は空）]
#   戻り値: [String: 誤りの理由（正しければ空文字）]
# }
static func check_processes(value: String) -> String:
	if value.is_empty() or value == "auto":
		return ""
	if value.strip_edges().is_valid_int() and value.strip_edges().to_int() >= 1:
		return ""
	return "--processesは auto か1以上の整数で指定してください: " + value


# {
#   責務: [new_config: 新規の評価の設定を、既定値と正規化つきで作ります]
#   処理: [1: 品質・CPU・並列・試合日の上限を既定値つきで決める; 2: 負の値を0へ、0の最大並列は8へ直す; 3: 辞書にまとめる]
#   引数: [parsed: 解釈済みの引数; numbers: parse_numbersの結果; template_id: テンプレートID; leagues: 指定のリーグ名（all を含む）]
#   戻り値: [Dictionary: 評価の設定]
# }
static func new_config(parsed: CliOptions, numbers: Dictionary, template_id: String, leagues: Array) -> Dictionary:
	var hours: Variant = numbers["hours"]
	var seasons: Variant = numbers["seasons"]
	var cpu: Variant = numbers["cpu-limit"]
	return {
		"template_id": template_id,
		"leagues": leagues,
		"hours": DEFAULT_HOURS if hours == null else maxf(0.0, JsonValue.number(hours, DEFAULT_HOURS)),
		"seasons": 0 if seasons == null else maxi(0, JsonValue.integer(seasons)),
		"quality": normalize_quality(parsed.text("quality", DEFAULT_QUALITY)),
		"cpu_limit": LeagueWorkerBudget.normalize_cpu_limit(DEFAULT_CPU_LIMIT if cpu == null else JsonValue.integer(cpu)),
		"processes": parsed.text("processes", "auto"),
		"max_processes": _at_least(numbers["max-processes"], DEFAULT_MAX_PROCESSES, 1),
		"sample_every_steps": _at_least(numbers["sample-every-steps"], DEFAULT_SAMPLE_EVERY_STEPS, 1),
		"max_matchdays": _at_least(numbers["max-matchdays"], 0, 0),
		"stop_on_error": parsed.has("stop-on-error") and not parsed.has("no-stop-on-error"),
		"step_limit": _at_least(numbers["step-limit"], LeagueMatchSimulator.DEFAULT_STEP_LIMIT, 1),
	}


# {
#   責務: [resume_config: 保存された設定に、今回の引数の指定だけを上書きします]
#   処理: [1: 保存された設定を複製する; 2: 指定のあった項目だけ new_config と同じ正規化で上書きする（--step-limit は null でなければ 1 以上に直して上書きする）]
#   引数: [saved: 保存された設定; parsed: 解釈済みの引数; numbers: parse_numbersの結果]
#   戻り値: [Dictionary: 再開に使う設定]
# }
static func resume_config(saved: Dictionary, parsed: CliOptions, numbers: Dictionary) -> Dictionary:
	var config: Dictionary = saved.duplicate(true)
	if numbers["step-limit"] != null:
		config["step_limit"] = maxi(1, JsonValue.integer(numbers["step-limit"]))
	if numbers["hours"] != null:
		config["hours"] = maxf(0.0, JsonValue.number(numbers["hours"], 0.0))
	if numbers["seasons"] != null:
		config["seasons"] = maxi(0, JsonValue.integer(numbers["seasons"]))
	if parsed.has("quality"):
		config["quality"] = normalize_quality(parsed.text("quality", DEFAULT_QUALITY))
	if numbers["cpu-limit"] != null:
		config["cpu_limit"] = LeagueWorkerBudget.normalize_cpu_limit(JsonValue.integer(numbers["cpu-limit"]))
	if parsed.has("processes"):
		config["processes"] = parsed.text("processes", "auto")
	if numbers["max-processes"] != null:
		config["max_processes"] = maxi(1, JsonValue.integer(numbers["max-processes"]))
	if numbers["sample-every-steps"] != null:
		config["sample_every_steps"] = maxi(1, JsonValue.integer(numbers["sample-every-steps"]))
	if numbers["max-matchdays"] != null:
		config["max_matchdays"] = maxi(0, JsonValue.integer(numbers["max-matchdays"]))
	if parsed.has("stop-on-error") or parsed.has("no-stop-on-error"):
		config["stop_on_error"] = parsed.has("stop-on-error") and not parsed.has("no-stop-on-error")
	return config


# {
#   責務: [normalize_quality: 品質の名前を大文字にし、既知の品質でなければ既定にします]
#   処理: [1: 前後の空白を除いて大文字にする; 2: 既知の品質ならそれを、無ければ既定を返す]
#   引数: [value: 品質の名前]
#   戻り値: [String: 品質の名前]
# }
static func normalize_quality(value: String) -> String:
	var mode: String = value.strip_edges().to_upper()
	return mode if LeagueSimulationMode.modes().has(mode) else DEFAULT_QUALITY


# {
#   責務: [is_known_quality: 品質の名前が選べるものかを返します（引数の選択肢の検査）]
#   処理: [1: 大文字にして既知の品質か調べる]
#   引数: [value: 品質の名前]
#   戻り値: [bool: 選べればtrue]
# }
static func is_known_quality(value: String) -> bool:
	return LeagueSimulationMode.modes().has(value.strip_edges().to_upper())


# {
#   責務: [_at_least: 値が無ければ既定、あれば下限未満を下限へ直します]
#   処理: [1: nullなら既定; 2: 下限と比べて大きい方を返す]
#   引数: [value: 引数の値（null可）; fallback: 既定; minimum: 下限]
#   戻り値: [int: 整数]
# }
static func _at_least(value: Variant, fallback: int, minimum: int) -> int:
	if value == null:
		return fallback
	return maxi(minimum, JsonValue.integer(value))


# {
#   責務: [leagues_from: --leagues の文字列をリーグ名の配列にします（カンマ区切り、空は除く）]
#   処理: [1: カンマで分ける; 2: 前後の空白を除いて空でないものだけ残す]
#   引数: [text: --leagues の値]
#   戻り値: [Array: リーグ名の配列]
# }
static func leagues_from(text: String) -> Array:
	var names: Array = []
	for part: String in text.split(","):
		var name: String = part.strip_edges()
		if not name.is_empty():
			names.append(name)
	return names
