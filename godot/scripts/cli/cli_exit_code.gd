# {
#   責務: [CliExitCode: 開発者CLIの終了コードを失敗の分類ごとに固定します（Python版 scripts/tools/cli_exit_code.py と同じ値）]
#   フィールド: [SUCCESS: 成功; VALIDATION: 入力データの検証失敗; USAGE: 引数や出力指定の誤り; EXECUTION: 入出力などの実行失敗; PARTIAL: 一部を書いた後の失敗]
# }
class_name CliExitCode
extends RefCounted

const SUCCESS: int = 0
const VALIDATION: int = 1
const USAGE: int = 2
const EXECUTION: int = 3
const PARTIAL: int = 4
