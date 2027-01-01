# {
#   責務: [run_match_repro_checks: 再現確認の入力検査・出来事の最初の違い・画面なしと画面ありの一致を、Python参照fixtureと実試合で照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
#   補足: [--oracle にPython参照fixtureのパスを渡します。試合は刻みを絞った短い一試合だけを動かします]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_MATCH_REPRO_TESTS"
const SHORT_STEPS: int = 300
const RENDER_EVERY: int = 25

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: fixtureを読み、各検査を順に行って完了マーカーを出します]
#   処理: [1: --oracle を読む; 2: 入力記録の検査を照合する; 3: 出来事の最初の違いを照合する; 4: 短い試合で画面なし・画面ありの一致を確かめる; 5: 件数を出して終了する]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	var oracle_path: String = str(_arguments().get("oracle", ""))
	var loaded: Dictionary = StrictJsonReader.read_file(oracle_path)
	if not loaded.get("data") is Dictionary:
		_expect(false, "fixtureの読込み")
		_finish()
		return
	var oracle: Dictionary = loaded["data"] as Dictionary
	_check_records(oracle["records"] as Dictionary)
	_check_differences(oracle["differences"] as Array)
	_check_runs((oracle["records"] as Dictionary)["正常"] as Dictionary)
	_finish()


# {
#   責務: [_arguments: 引数の名前と値の組を辞書にします]
#   処理: [1: 先頭から二つずつ読む; 2: 名前の「--」を外して入れる]
#   引数: []
#   戻り値: [Dictionary: 名前から値]
# }
func _arguments() -> Dictionary:
	var parsed: Dictionary = {}
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = 0
	while index + 1 < args.size():
		parsed[args[index].trim_prefix("--")] = args[index + 1]
		index += 2
	return parsed


# {
#   責務: [_check_records: 入力記録の検査の成否をPython版と照合します]
#   処理: [1: 各例の記録を restore に通す; 2: 成否を照合する]
#   引数: [cases: 名前から成否と記録の辞書]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_records(cases: Dictionary) -> void:
	for name: Variant in cases.keys():
		var expected: Dictionary = cases[name] as Dictionary
		var actual: Dictionary = MatchReproInput.restore(expected["record"])
		_expect(TeamEditorNumber.truthy(actual["ok"]) == TeamEditorNumber.truthy(expected["ok"]), "入力記録 %s の成否" % str(name))


# {
#   責務: [_check_differences: 出来事の最初の違いをPython版と照合します]
#   処理: [1: 各組を first_event_difference に通す; 2: 違いの位置（無ければnull）を照合する]
#   引数: [cases: 左・右・位置の配列]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_differences(cases: Array) -> void:
	for case_value: Variant in cases:
		var case: Dictionary = case_value as Dictionary
		var difference: Variant = MatchReproCompare.first_event_difference(case["left"] as Array, case["right"] as Array)
		var actual: Variant = null if difference == null else TeamEditorNumber.as_int((difference as Dictionary)["index"])
		var expected: Variant = null if case["index"] == null else TeamEditorNumber.as_int(case["index"])
		_expect(str(actual) == str(expected), "出来事の最初の違い（期待 %s）" % str(expected))


# {
#   責務: [_check_runs: 短い試合を画面なし2回と画面ありで動かし、一致と刻み数を確かめます]
#   処理: [1: 入力を restore し、画面なし・画面あり・画面なしの再実行を動かす; 2: 状態の一致・刻み数・描画用の読み取りの回数を確かめる]
#   引数: [base: 正常な入力の例（record を持つ）]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_runs(base: Dictionary) -> void:
	var restored: Dictionary = MatchReproInput.restore(base["record"])
	_expect(TeamEditorNumber.truthy(restored["ok"]), "正常な入力の検査")
	if not TeamEditorNumber.truthy(restored["ok"]):
		return
	var first: Dictionary = MatchReproRunner.headless(restored, SHORT_STEPS)
	var second: Dictionary = MatchReproRunner.headless(restored, SHORT_STEPS)
	var rendered: Dictionary = MatchReproRunner.rendered(restored, SHORT_STEPS, RENDER_EVERY)
	_expect(str(first["error"]).is_empty() and str(second["error"]).is_empty() and str(rendered["error"]).is_empty(), "実行の失敗がないこと（%s / %s / %s）" % [str(first["error"]), str(second["error"]), str(rendered["error"])])
	if not str(rendered["error"]).is_empty():
		return
	var compared: Dictionary = MatchReproCompare.compare(first["state"] as Dictionary, rendered["state"] as Dictionary,
		TeamEditorNumber.as_int(first["steps"]), TeamEditorNumber.as_int(rendered["steps"]))
	_expect(TeamEditorNumber.truthy(compared["same_state"]), "画面なしと画面ありの状態の一致（違う項目 %s）" % str(compared["different_fields"]))
	_expect(TeamEditorNumber.as_int(first["steps"]) == SHORT_STEPS, "画面なしの刻み数が上限と一致すること")
	_expect(TeamEditorNumber.as_int(rendered["frames"]) >= SHORT_STEPS / RENDER_EVERY, "画面ありの描画用の読み取りが行われること")
	var repeat: Dictionary = MatchReproCompare.compare(first["state"] as Dictionary, second["state"] as Dictionary,
		TeamEditorNumber.as_int(first["steps"]), TeamEditorNumber.as_int(second["steps"]))
	_expect(TeamEditorNumber.truthy(repeat["same_state"]), "画面なし2回の一致")


# {
#   責務: [_expect: 条件を数え、満たされなければ失敗を表示します]
#   処理: [1: 件数を増やす; 2: 満たされなければ失敗の件数を増やして表示する]
#   引数: [condition: 満たすべき条件; detail: 表示する名前]
#   戻り値: [void: 件数を更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("%s_FAILURE: %s" % [MARKER, detail])


# {
#   責務: [_finish: 件数を表示して終了コードを設定します]
#   処理: [1: 件数と失敗の数を表示する; 2: 失敗が無ければ0、あれば1で終える]
#   引数: []
#   戻り値: [void: 終了します]
# }
func _finish() -> void:
	print("%s: %d assertions, %d failures" % [MARKER, _assertions, _failures])
	quit(0 if _failures == 0 else 1)
