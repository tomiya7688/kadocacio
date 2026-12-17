# {
#   責務: [TeamCatalog: 複数ファイルから読めたチームと診断をまとめ、無効なファイルがあっても有効チームを利用できるようにします]
#   フィールド: [
#     teams: リポジトリが探索・優先ルート・重複判定を解決した有効チームの一覧。
#     diagnostics: 読めなかったファイルや重複IDなどの診断。有効チーム一覧と併存できます。
#   ]
# }
class_name TeamCatalog
extends RefCounted

var teams: Array[TeamDefinition] = []
var diagnostics: Array[TeamDataDiagnostic] = []
