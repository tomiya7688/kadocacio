# {
#   責務: [TeamEditorContract: Pythonから導出したチーム編集用の項目一覧とフォーメーション雛形を読み込みます]
#   フィールド: [_data: 読込済みの編集契約。空なら未読込または読込失敗。利用側は変更しません]
# }
class_name TeamEditorContract
extends RefCounted

static var _data: Dictionary = {}


# {
#   責務: [values: 編集契約を初回だけ読み込み、項目検証と雛形適用で共有します]
#   処理: [1: キャッシュが空なら同梱JSONを読み込みます; 2: 解析と最上位の型を確認して保存します; 3: 共有契約を返します]
#   引数: []
#   戻り値: [Dictionary: 変更禁止の共有契約。解析失敗または非辞書ならエラーを出力し、空辞書を返します]
# }
static func values() -> Dictionary:
	# 失敗時は保存しないので、次の要求で読み込みを再試行します。
	if _data.is_empty():
		var parser: JSON = JSON.new()
		var status: Error = parser.parse(FileAccess.get_file_as_string("res://data/team_editor_contract.json"))
		if status != OK or not parser.data is Dictionary:
			push_error("Godot team editor contract is missing or invalid")
			return {}
		_data = parser.data as Dictionary
	return _data
