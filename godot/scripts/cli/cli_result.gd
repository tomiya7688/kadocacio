# {
#   責務: [CliResult: 一回の実行結果を、Python版の開発者CLI（scripts/tools/cli_result.py）と同じ6項目の形にまとめます]
#   フィールド: [exit_code: 終了コード; payload: status・command・summary・warnings・errors・artifactsの辞書]
#   補足: [JSONの形を両方のCLIで揃えるため、項目名と状態語（pass・partial・fail）を変えません]
# }
class_name CliResult
extends RefCounted


# {
#   責務: [make: 終了コードと内容から、結果の辞書（終了コードつき）を作ります]
#   処理: [1: 状態語を終了コードから決める; 2: 6項目の辞書にまとめる; 3: 終了コードと一緒に返す]
#   引数: [command: コマンド名; code: 終了コード; summary: 件数などの要約; warnings: 警告の配列; errors: エラーの配列; artifacts: 変更・生成した対象の配列]
#   戻り値: [Dictionary: exit_code（整数）と payload（6項目の辞書）]
# }
static func make(command: String, code: int, summary: Dictionary, warnings: Array = [], errors: Array = [], artifacts: Array = []) -> Dictionary:
	return {
		"exit_code": code,
		"payload": {
			"status": status_of(code), "command": command, "summary": summary,
			"warnings": warnings, "errors": errors, "artifacts": artifacts,
		},
	}


# {
#   責務: [status_of: 終了コードから状態語を導きます]
#   処理: [1: 成功はpass; 2: 部分成功はpartial; 3: それ以外はfail]
#   引数: [code: 終了コード]
#   戻り値: [String: pass・partial・failのいずれか]
# }
static func status_of(code: int) -> String:
	if code == CliExitCode.SUCCESS:
		return "pass"
	return "partial" if code == CliExitCode.PARTIAL else "fail"


# {
#   責務: [issue: 警告またはエラー一件の辞書を作ります]
#   処理: [1: 修正対象・パス・分類名・理由を同じ項目名で入れる]
#   引数: [target: 修正対象の種類; path: 対象のパスや引数（不明なら空）; rule: 安定した分類名; reason: 理由]
#   戻り値: [Dictionary: target・path・rule・reason]
# }
static func issue(target: String, path: String, rule: String, reason: String) -> Dictionary:
	return {"target": target, "path": path, "rule": rule, "reason": reason}
