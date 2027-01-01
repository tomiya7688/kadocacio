# {
#   責務: [MatchReproCli: 同じ入力の試合を画面なし・画面ありの経路で動かして一致を調べ、最初の違いを示し、終了コードでプロセスを終えます]
#   処理: [1: 引数を解釈する（誤りは2）; 2: 入力記録を読むか、配布データのチームから作って検査する（誤りは2）; 3: 保存指定があれば新しいファイルへ書く（既存は2）; 4: 画面なし2回と画面ありを動かして比べる; 5: 報告を保存し要約を表示する; 6: 一致と完走で終了コードを返す]
#   補足: [使い方: godot --headless --path godot --script res://scripts/evaluator/match_repro_cli.gd -- [--home 名前] [--away 名前] [--seed 12345] [--max-steps 18000] [--venue HOME] [--ai-rethink-multiplier 1.0] [--save-input 入力.json] [--load-input 入力.json] [--save-report 報告.json] [--render-every 60] [--allow-partial]。終了コード: 0=一致（完走、または --allow-partial）、1=違いあり、2=入力の誤り、3=実行の失敗]
# }
class_name MatchReproCli
extends SceneTree

const FLAGS: PackedStringArray = ["allow-partial"]
const OPTIONS: PackedStringArray = [
	"home", "away", "seed", "max-steps", "venue", "ai-rethink-multiplier",
	"save-input", "load-input", "save-report", "render-every",
]
const DEFAULT_SEED: int = 12345
const DEFAULT_MAX_STEPS: int = 18000
const DEFAULT_RENDER_EVERY: int = 60


# {
#   責務: [_init: 引数から再現確認を行い、終了コードでプロセスを終えます]
#   処理: [1: run を呼ぶ; 2: 返った終了コードでプロセスを終える]
#   引数: []
#   戻り値: [void: 終了コードでプロセスを終えます]
#   副作用: [保存指定があれば新しいファイルを作ります（既存は上書きしません）]
# }
func _init() -> void:
	quit(run(OS.get_cmdline_user_args()))


# {
#   責務: [run: 引数の配列から再現確認を行い、終了コードを返します]
#   処理: [1: 引数を解釈する; 2: 入力を決めて検査する; 3: 保存先が新規かを確かめる; 4: 試合を3回動かして比べる; 5: 報告を保存して要約を表示する]
#   引数: [args: CLI引数（「--」より後ろ）]
#   戻り値: [int: 終了コード（0・1・2・3）]
# }
static func run(args: PackedStringArray) -> int:
	var parsed: CliOptions = CliOptions.parse(args, FLAGS, OPTIONS)
	if not parsed.error.is_empty():
		return _usage(parsed.error)
	var resolved: Dictionary = _resolve_input(parsed)
	if not resolved["ok"]:
		return _usage(str(resolved["message"]))
	var record: Dictionary = resolved["record"] as Dictionary
	var restored: Dictionary = MatchReproInput.restore(record)
	if not restored["ok"]:
		return _usage(str(restored["message"]))
	if parsed.has("save-input"):
		var saved: Error = CliOutputFiles.write_new(parsed.text("save-input", ""), JSON.stringify(record, "  "))
		if saved != OK:
			return _usage("入力記録を書けません（既存の同名ファイルは上書きしません）: " + error_string(saved))
	var max_steps: int = TeamEditorNumber.as_int(restored["max_steps"])
	var render_text: String = parsed.text("render-every", str(DEFAULT_RENDER_EVERY)).strip_edges()
	if not render_text.is_valid_int() or render_text.to_int() < 1:
		return _usage("--render-every は1以上の整数で指定してください: " + render_text)
	var render_every: int = render_text.to_int()
	var comparison: Dictionary = _compare(restored, max_steps, render_every)
	if not str(comparison.get("error", "")).is_empty():
		printerr("実行に失敗しました: " + str(comparison["error"]))
		return CliExitCode.EXECUTION
	var report: Dictionary = comparison["report"] as Dictionary
	if parsed.has("save-report"):
		var report_text: String = JSON.stringify({"format": "kadocalcio.match-repro-report", "version": 1,
			"input": record, "comparison": report}, "  ")
		var report_error: Error = CliOutputFiles.write_new(parsed.text("save-report", ""), report_text)
		if report_error != OK:
			return _usage("報告を書けません（既存の同名ファイルは上書きしません）: " + error_string(report_error))
	print(JSON.stringify(_summary(report), "  "))
	var passed: bool = TeamEditorNumber.truthy(report["same_state"]) and TeamEditorNumber.truthy(report["headless_repeat_same"]) \
		and (TeamEditorNumber.truthy(report["fulltime"]) or parsed.has("allow-partial"))
	return CliExitCode.SUCCESS if passed else 1


# {
#   責務: [_compare: 画面なし2回と画面ありの試合を動かし、比べた報告を作ります]
#   処理: [1: 画面なしを2回動かす; 2: 画面ありを動かす; 3: 画面なし同士と画面なし・画面あり同士を比べる; 4: 報告を作る]
#   引数: [restored: 入力の検査結果; max_steps: 刻み上限; render_every: 描画用の読み取りの間隔]
#   戻り値: [Dictionary: 成功時は report（報告）、失敗時は error]
# }
static func _compare(restored: Dictionary, max_steps: int, render_every: int) -> Dictionary:
	var first: Dictionary = MatchReproRunner.headless(restored, max_steps)
	var second: Dictionary = MatchReproRunner.headless(restored, max_steps)
	var rendered: Dictionary = MatchReproRunner.rendered(restored, max_steps, render_every)
	for run_result: Dictionary in [first, second, rendered]:
		if not str(run_result["error"]).is_empty():
			return {"error": run_result["error"]}
	var comparison: Dictionary = MatchReproCompare.compare(first["state"] as Dictionary, rendered["state"] as Dictionary,
		TeamEditorNumber.as_int(first["steps"]), TeamEditorNumber.as_int(rendered["steps"]))
	var repeat: Dictionary = MatchReproCompare.compare(first["state"] as Dictionary, second["state"] as Dictionary,
		TeamEditorNumber.as_int(first["steps"]), TeamEditorNumber.as_int(second["steps"]))
	var left_state: Dictionary = first["state"] as Dictionary
	var report: Dictionary = {
		"home_id": (restored["home"] as Dictionary)["id"], "away_id": (restored["away"] as Dictionary)["id"],
		"seed": restored["seed"], "venue_mode": restored["venue_mode"], "ai_rethink_multiplier": restored["ai_rethink_multiplier"],
		"headless_steps": first["steps"], "rendered_steps": rendered["steps"], "rendered_frames": rendered["frames"],
		"game_time": (rendered["state"] as Dictionary)["game_time"],
		"fulltime": left_state["state"] == "FULLTIME" and (rendered["state"] as Dictionary)["state"] == "FULLTIME",
		"same_state": comparison["same_state"], "different_fields": comparison["different_fields"],
		"headless_event_count": comparison["left_event_count"], "rendered_event_count": comparison["right_event_count"],
		"headless_event_digest": comparison["left_event_digest"], "rendered_event_digest": comparison["right_event_digest"],
		"first_event_difference": comparison["first_event_difference"],
		"headless_repeat_same": repeat["same_state"], "headless_repeat_different_fields": repeat["different_fields"],
		"headless_repeat_first_event_difference": repeat["first_event_difference"],
		"event_history": {"headless": left_state["events"], "rendered": (rendered["state"] as Dictionary)["events"]},
	}
	return {"error": "", "report": report}


# {
#   責務: [_summary: 報告から標準出力へ出す要約（出来事の全件を除く）を作ります]
#   処理: [1: 報告の全項目を入れる; 2: 出来事の全件（event_history）だけ外す]
#   引数: [report: 報告]
#   戻り値: [Dictionary: 要約]
# }
static func _summary(report: Dictionary) -> Dictionary:
	var summary: Dictionary = report.duplicate()
	summary.erase("event_history")
	return summary


# {
#   責務: [_resolve_input: 入力記録を読むか、配布データのチームから入力記録を作ります]
#   処理: [1: --load-inputがあれば、他の入力の指定と併用していないか調べて読む; 2: 無ければチームを探して設定（既定値つき）から作る; 3: 記録の作成に失敗したら理由を返す]
#   引数: [parsed: 解釈済みの引数]
#   戻り値: [Dictionary: ok・message・record（入力記録）]
# }
static func _resolve_input(parsed: CliOptions) -> Dictionary:
	if parsed.has("load-input"):
		for name: String in ["home", "away", "seed", "max-steps", "venue", "ai-rethink-multiplier"]:
			if parsed.has(name):
				return {"ok": false, "message": "--load-input は他の入力（チーム・試合設定）と併用できません"}
		var text: String = FileAccess.get_file_as_string(parsed.text("load-input", ""))
		var data: Variant = JSON.parse_string(text)
		if not data is Dictionary:
			return {"ok": false, "message": "入力記録のJSONを読めません"}
		return {"ok": true, "message": "", "record": data}
	var choices: Array = AiEvaluatorTeams.team_choices()
	if choices.size() < 2:
		return {"ok": false, "message": "有効なチームが2つ以上必要です"}
	var home: Dictionary = _choose_team(choices, parsed.text("home", ""), 0)
	var away: Dictionary = _choose_team(choices, parsed.text("away", ""), 1)
	if home.is_empty() or away.is_empty():
		return {"ok": false, "message": "チームが見つかりません"}
	var integer_texts: Dictionary = {"seed": parsed.text("seed", str(DEFAULT_SEED)), "max-steps": parsed.text("max-steps", str(DEFAULT_MAX_STEPS))}
	for name: String in integer_texts:
		if not str(integer_texts[name]).strip_edges().is_valid_int():
			return {"ok": false, "message": "--%s は整数で指定してください: %s" % [name, integer_texts[name]]}
	var multiplier_text: String = parsed.text("ai-rethink-multiplier", "1.0").strip_edges()
	if not multiplier_text.is_valid_float():
		return {"ok": false, "message": "--ai-rethink-multiplier は数字で指定してください: " + multiplier_text}
	var settings: Dictionary = {"seed": str(integer_texts["seed"]).strip_edges().to_int(),
		"max_steps": str(integer_texts["max-steps"]).strip_edges().to_int(),
		"venue_mode": parsed.text("venue", "HOME"), "ai_rethink_multiplier": multiplier_text.to_float()}
	var record: Dictionary = MatchReproInput.create(home, away, settings)
	if record.is_empty():
		return {"ok": false, "message": "入力の設定が範囲外です（会場・刻み上限・AI倍率を確かめてください）"}
	return {"ok": true, "message": "", "record": record}


# {
#   責務: [_choose_team: IDか名前で一致するチームを選び、空欄なら指定の位置を使います]
#   処理: [1: 空欄なら位置のチームを返す; 2: IDか名前が一致するものを返す; 3: 無ければ空の辞書を返す]
#   引数: [choices: チームの選択データ; query: 指定（IDか名前）; fallback_index: 空欄の時の位置]
#   戻り値: [Dictionary: 選んだチーム（無ければ空）]
# }
static func _choose_team(choices: Array, query: String, fallback_index: int) -> Dictionary:
	if query.is_empty():
		return choices[mini(fallback_index, choices.size() - 1)] as Dictionary
	for choice_value: Variant in choices:
		var choice: Dictionary = choice_value as Dictionary
		if str(choice.get("id", "")) == query or str(choice.get("name", "")) == query:
			return choice
	return {}


# {
#   責務: [_usage: 入力の誤りを標準エラーに書き、終了コード2を返します]
#   処理: [1: 理由を標準エラーへ書く; 2: 2を返す]
#   引数: [message: 理由]
#   戻り値: [int: 2]
# }
static func _usage(message: String) -> int:
	printerr("エラー: " + message)
	return CliExitCode.USAGE
