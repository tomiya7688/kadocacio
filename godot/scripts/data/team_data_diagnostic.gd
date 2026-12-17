# {
#   責務: [TeamDataDiagnostic: チーム読込の一件の問題について、機械判定用コードと利用者向け説明・位置を保持します]
#   フィールド: [
#     code: エラーの種類を識別するコード。
#     source: 問題があったファイルやメモリ入力の出所名。
#     field: 対象のJSONキーまたは項目経路。最上位は$です。
#     message: 利用者が問題の内容を理解するための説明。
#     line: 解析エラーの1始まりの行番号。位置を特定しない場合は0です。
#   ]
# }
class_name TeamDataDiagnostic
extends RefCounted

var code: String
var source: String
var field: String
var message: String
var line: int


# {
#   責務: [_init: 読込処理が検出した問題を、一件の診断として保持します]
#   処理: [1: 識別コード・出所・項目・説明・行番号を対応するフィールドへ保存します]
#   引数: [error_code: 問題の識別コード; file: 入力の出所; key: 問題のJSON項目経路; detail: 利用者向け説明; error_line: 1始まりの解析行。位置不明は0]
#   戻り値: [void: 新しい診断の内容を設定します。ファイル読込や追加の検証は行いません]
# }
func _init(error_code: String, file: String, key: String, detail: String, error_line: int = 0) -> void:
	# 検出側の位置と説明を変換せず保持し、後の表示や集計から元の問題を追えるようにします。
	code = error_code
	source = file
	field = key
	message = detail
	line = error_line


# {
#   責務: [to_dictionary: UIやログへ渡す診断を、共通のキーを持つ新しい辞書へ変換します]
#   処理: [1: コード・出所・項目・説明・行番号を出力用辞書へまとめます]
#   引数: []
#   戻り値: [Dictionary: code・source・field・message・lineのスカラー値を持つ独立した辞書]
# }
func to_dictionary() -> Dictionary:
	# 出力先がキーを書き換えても診断オブジェクトへ影響しないよう、新しい辞書を作ります。
	return {"code": code, "source": source, "field": field, "message": message, "line": line}
