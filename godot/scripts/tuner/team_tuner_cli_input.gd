# {
#   責務: [TeamTunerCliInput: CLIの入力JSONと、そこから指定されたチームファイルを読んで検証し、実行の設定へ変換します]
#   フィールド: [DEFAULT_TRIALS: 候補数の既定値; DEFAULT_STEP_LIMIT: 刻み上限の既定値; DEFAULT_MATCH_SECONDS: 試合の既定の長さ（秒）]
#   補足: [読むのは入力JSONと指定されたファイルだけです。チームファイルは書き換えません]
# }
class_name TeamTunerCliInput
extends RefCounted

const DEFAULT_TRIALS: int = 8
const DEFAULT_STEP_LIMIT: int = 18000
const DEFAULT_MATCH_SECONDS: float = 5400.0
const SOURCE_NAME: String = "<team-tuner-cli>"


# {
#   責務: [load: 入力JSONを読み、検証して実行の設定を作ります]
#   処理: [1: 入力JSONを厳密に読む; 2: 必須の項目と型を確かめる; 3: 指定されたチームと相手のファイルを読み、チーム検証を通す; 4: 既定値を補って設定の辞書にする]
#   引数: [input_path: 入力JSONのパス]
#   戻り値: [Dictionary: ok（真なら config を持つ）、error（失敗の理由）、config（実行の設定）]
# }
static func load(input_path: String) -> Dictionary:
	var raw_result: Dictionary = StrictJsonReader.read_file(input_path)
	if raw_result.get("data") == null:
		return _error("入力JSONを読めません: " + str(raw_result.get("error", "")))
	var raw: Dictionary = raw_result["data"] as Dictionary
	var team_path: String = str(raw.get("team", ""))
	if team_path.is_empty():
		return _error("team（対象チームのファイル）が必要です")
	var team_result: Dictionary = _read_team(team_path)
	if not team_result.get("ok", false):
		return team_result
	var opponents: Array = []
	var opponent_paths: Array = []
	for path_value: Variant in raw.get("opponents", []) as Array:
		opponent_paths.append(str(path_value))
		var opponent_result: Dictionary = _read_team(str(path_value))
		if not opponent_result.get("ok", false):
			return opponent_result
		opponents.append(TeamTunerMatchRunner.choice_from_payload(opponent_result["payload"] as Dictionary, str(path_value)))
	if opponents.is_empty():
		return _error("対戦相手を1チーム以上指定してください")
	var targets: Dictionary = raw.get("targets", {}) as Dictionary if raw.get("targets", {}) is Dictionary else {}
	var scope: String = str(raw.get("scope", "team"))
	if scope != "team" and scope != "player":
		return _error("scopeが不正です: " + scope)
	var player_index: Variant = raw.get("player_index", null)
	if scope == "player" and (not (player_index is float or player_index is int) or TeamEditorNumber.as_int(player_index) < 0):
		return _error("個人対象には player_index（0以上）が必要です")
	return {"ok": true, "error": "", "config": {
		"payload": team_result["payload"], "opponents": opponents, "scope": scope, "paths": [team_path] + opponent_paths,
		"player_index": TeamEditorNumber.as_int(player_index) if player_index != null else -1,
		"trials": _int_or(raw.get("trials", DEFAULT_TRIALS), DEFAULT_TRIALS),
		"workers": _int_or(raw.get("workers", 1), 1),
		"seed": str(raw.get("seed", "1")),
		"time_limit": raw.get("time_limit", null),
		"mode": "speed" if str(raw.get("mode", "accuracy")) == "speed" else "accuracy",
		"step_limit": _int_or(raw.get("step_limit", DEFAULT_STEP_LIMIT), DEFAULT_STEP_LIMIT),
		"stagnant_limit": _int_or(raw.get("stagnant_limit", 6), 6),
		"match_seconds": TeamTunerField.number(raw.get("match_seconds", DEFAULT_MATCH_SECONDS), DEFAULT_MATCH_SECONDS),
		"targets": targets,
	}}


# {
#   責務: [_read_team: チームのファイルを読み、チームの検証を通します]
#   処理: [1: 読込みの失敗を理由にする; 2: 形式の検証で問題があれば理由にする; 3: 問題がなければ辞書を返す]
#   引数: [path: チームのファイルのパス]
#   戻り値: [Dictionary: ok・error・payload（検証を通したチームのデータ）]
# }
static func _read_team(path: String) -> Dictionary:
	var result: Dictionary = StrictJsonReader.read_file(path)
	if result.get("data") == null or not result["data"] is Dictionary:
		return _error("チームファイルを読めません: " + path)
	var payload: Dictionary = result["data"] as Dictionary
	if not TeamPayloadValidator.validate(payload, SOURCE_NAME).is_empty():
		return _error("チームファイルの形式が不正です: " + path)
	return {"ok": true, "error": "", "payload": payload}


# {
#   責務: [_int_or: 数値を整数にし、数でなければ既定値を返します]
#   処理: [1: 数なら整数へ変換する; 2: 数でなければ既定値]
#   引数: [value: 入力の値; fallback: 既定値]
#   戻り値: [int: 整数]
# }
static func _int_or(value: Variant, fallback: int) -> int:
	return TeamEditorNumber.as_int(value) if value is float or value is int else fallback


# {
#   責務: [_error: 入力の誤りの結果を作ります]
#   処理: [1: ok を偽にして理由を入れる]
#   引数: [reason: 理由]
#   戻り値: [Dictionary: ok・error]
# }
static func _error(reason: String) -> Dictionary:
	return {"ok": false, "error": reason}
