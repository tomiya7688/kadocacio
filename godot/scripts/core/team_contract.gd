# {
#   責務: [TeamContract: Pythonから導出したチーム読込契約を読み込み、Godot側で共有します]
#   フィールド: [_data: 読込済みの契約。空なら未読込または読込失敗。利用側は変更しません]
# }
class_name TeamContract
extends RefCounted

static var _data: Dictionary = {}


# {
#   責務: [values: 契約を初回だけ読み込み、能力換算やキー互換で同じ定義を利用できるようにします]
#   処理: [1: キャッシュが空なら同梱JSONを読み込みます; 2: 解析と最上位の型を確認して保存します; 3: 共有キャッシュを返します]
#   引数: []
#   戻り値: [Dictionary: 変更禁止の共有契約。解析失敗または非辞書ならエラーを出力し、空辞書を返します]
# }
static func values() -> Dictionary:
	# 毎回のファイルI/Oを避けます。失敗時は空のままなので、次の要求で再試行します。
	if _data.is_empty():
		var parser: JSON = JSON.new()
		var status: Error = parser.parse(FileAccess.get_file_as_string("res://data/team_contract.json"))
		# 不正な契約は保存せず、利用側へ正常な定義があるように見せません。
		if status != OK or not parser.data is Dictionary:
			push_error("Godot team contract is missing or invalid")
			return {}
		_data = parser.data as Dictionary
	# ホットパスで複製を増やさないため、呼び出し元は返却した辞書を読み取り専用で使います。
	return _data
