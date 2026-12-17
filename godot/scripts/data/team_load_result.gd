# {
#   責務: [TeamLoadResult: 一チームの読込について、利用可能な定義または失敗の診断を保持します]
#   フィールド: [
#     team: 検証に成功して変換したチーム定義。未完了または失敗時はnullです。
#     diagnostics: 問題の診断一覧。成功時は空で、失敗時は部分定義を利用しません。
#   ]
# }
class_name TeamLoadResult
extends RefCounted

var team: TeamDefinition = null
var diagnostics: Array[TeamDataDiagnostic] = []


# {
#   責務: [is_valid: 読込結果をチーム選択や試合初期化へ渡せるか判定します]
#   処理: [1: チーム定義があり、診断が空であることを確認します]
#   引数: []
#   戻り値: [bool: 定義が設定済みで診断がなければtrue。未完了・失敗の結果はfalseです]
# }
func is_valid() -> bool:
	# 診断が空なだけの未設定結果を、読込成功と誤認しないようにします。
	return team != null and diagnostics.is_empty()


# {
#   責務: [failure: 一件の診断を持ち、チームを利用できない読込失敗結果を作ります]
#   処理: [1: teamが未設定の結果を作り、渡された問題を診断一覧へ追加します]
#   引数: [code: 問題の識別コード; source: 入力の出所; field: 問題の項目経路; message: 利用者向け説明; line: 1始まりの解析行。位置不明は0]
#   戻り値: [TeamLoadResult: teamがnullで診断が一件ある新しい失敗結果。is_validはfalseです]
# }
static func failure(code: String, source: String, field: String, message: String, line: int = 0) -> TeamLoadResult:
	# 部分的な定義を公開せず、検出した一件の問題だけを持つ結果として組み立てます。
	var result: TeamLoadResult = TeamLoadResult.new()
	result.diagnostics.append(TeamDataDiagnostic.new(code, source, field, message, line))
	return result
