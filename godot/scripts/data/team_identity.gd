# {
#   責務: [TeamIdentity: チームの永続IDと、パス由来の旧IDの別名を、Python参照の team_identity と同じ規則で扱います]
#   フィールド: [ID_KEY: 永続IDのキー; ALIASES_KEY: 旧IDの別名一覧のキー; ID_PREFIX: 永続IDの接頭辞; _id_generator: 新規IDの生成関数。未設定なら乱数のUUID4を使います]
# }
class_name TeamIdentity
extends RefCounted

const ID_KEY: String = "チームID"
const ALIASES_KEY: String = "チームID別名"
const ID_PREFIX: String = "team:"
const _ID_PATTERN: String = "^team:[A-Za-z0-9._:-]+$"

# 試験で新規IDを固定するための差し替え先です。空の Callable のときは乱数を使います。
static var _id_generator: Callable = Callable()


# {
#   責務: [set_id_generator: 新規チームIDの生成関数を差し替えます]
#   処理: [1: 生成関数を保持します。以後の new_team_id はこの関数の戻り値を使います]
#   引数: [generator: 引数なしで team: 形式の文字列を返す Callable。空の Callable を渡すと既定の乱数へ戻ります]
#   戻り値: [void: 差し替えた状態は、次の差し替えまで続きます]
# }
static func set_id_generator(generator: Callable) -> void:
	# 試験の終わりに空へ戻し、他の検査へ固定IDが漏れないようにします。
	_id_generator = generator


# {
#   責務: [new_team_id: 新しい永続チームIDを作ります]
#   処理: [1: 差し替えの生成関数があれば、その結果を返します; 2: なければ乱数から UUID4 の書式で team: 付きの文字列を作ります]
#   引数: []
#   戻り値: [String: team: で始まるID。Python参照と同じ 8-4-4-4-12 の書式です]
# }
static func new_team_id() -> String:
	# 差し替えを優先し、未設定時だけ暗号学的乱数の16バイトを使います。
	if _id_generator.is_valid():
		return str(_id_generator.call())
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(16)
	# UUID4の版番号(4)と変種(10xx)のビットを立てます。
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	var hex: String = ""
	for index: int in bytes.size():
		hex += "%02x" % bytes[index]
		if index == 3 or index == 5 or index == 7 or index == 9:
			hex += "-"
	return ID_PREFIX + hex


# {
#   責務: [legacy_team_id: ファイルの相対パスから、移行用の旧パスIDを作ります]
#   処理: [1: 区切りを / に揃えます; 2: 空と . の部分を除きます; 3: json: を付けます]
#   引数: [relative_path: teamsフォルダからの相対パス]
#   戻り値: [String: json:で始まる旧ID。空の入力は Python の PurePosixPath と同じく json:. になります]
# }
static func legacy_team_id(relative_path: String) -> String:
	# 空の部分を落とすと、Python の PurePosixPath.as_posix と同じ正規化になります。
	var parts: PackedStringArray = []
	for part: String in relative_path.replace("\\", "/").split("/"):
		if part != "" and part != ".":
			parts.append(part)
	var normalized: String = "/".join(parts)
	return "json:" + (normalized if not normalized.is_empty() else ".")


# {
#   責務: [normalize_team_id: 入力のIDを検証し、前後の空白を除いた値を返します]
#   処理: [1: 偽値は空として扱います; 2: 空なら空文字を返します; 3: team: 形式の正規表現に合わなければ拒否します]
#   引数: [value: 保存済みのID、または入力値]
#   戻り値: [Dictionary: ok=true・id=正規化後のID・error=空。失敗時は ok=false・id=空・error=説明文]
# }
static func normalize_team_id(value: Variant) -> Dictionary:
	# Python参照の str(value or "").strip() と同じ手順で文字列を作ります。
	var text: String = TeamEditorNumber.py_text(value) if TeamEditorNumber.truthy(value) else ""
	text = TeamEditorNumber.py_strip(text)
	if text.is_empty():
		return _result(true, "", "")
	var pattern: RegEx = RegEx.create_from_string(_ID_PATTERN)
	if pattern.search(text) == null:
		return _result(false, "", "チームIDは team: で始まる英数字IDにしてください")
	return _result(true, text, "")


# {
#   責務: [team_id_aliases: 支払いデータから旧IDの別名一覧を、重複なしの文字列配列として取り出します]
#   処理: [1: 配列でなければ空を返します; 2: 各値を文字列にして前後の空白を除きます; 3: 空と重複を除きます]
#   引数: [payload: チームのJSON値]
#   戻り値: [Array[String]: 出現順を保った別名一覧]
# }
static func team_id_aliases(payload: Variant) -> Array[String]:
	# 元の辞書は書き換えず、取り出した値だけを新しい配列へ入れます。
	var result: Array[String] = []
	if not (payload is Dictionary):
		return result
	var raw: Variant = (payload as Dictionary).get(ALIASES_KEY, [])
	if not raw is Array:
		return result
	for alias: Variant in raw as Array:
		var value: String = TeamEditorNumber.py_text(alias) if TeamEditorNumber.truthy(alias) else ""
		value = TeamEditorNumber.py_strip(value)
		if not value.is_empty() and not result.has(value):
			result.append(value)
	return result


# {
#   責務: [ensure_team_identity: 保存するチームが永続IDを持つようにし、旧IDを別名として残します]
#   処理: [1: 既存IDを検証し、無ければ新規IDを payload に入れます; 2: 旧IDが新IDと違い未登録なら別名へ追加します; 3: 別名がある時だけ別名キーを書きます]
#   引数: [payload: 書き換え対象のチーム辞書。この関数の中で ID と別名を書き込みます; legacy_id: 旧パスID。空なら追加しません]
#   戻り値: [Dictionary: ok=true・id=永続ID・error=空。IDが不正なら ok=false・id=空・error=説明文で、payload は変更しません]
# }
static func ensure_team_identity(payload: Dictionary, legacy_id: String = "") -> Dictionary:
	# 不正IDは例外の代わりに結果で返し、保存前に失敗させます。
	var checked: Dictionary = normalize_team_id(payload.get(ID_KEY, ""))
	if not checked["ok"]:
		return checked
	var team_id: String = checked["id"]
	if team_id.is_empty():
		team_id = new_team_id()
		payload[ID_KEY] = team_id
	var aliases: Array[String] = team_id_aliases(payload)
	var legacy: String = TeamEditorNumber.py_strip(legacy_id)
	if not legacy.is_empty() and legacy != team_id and not aliases.has(legacy):
		aliases.append(legacy)
	if not aliases.is_empty():
		payload[ALIASES_KEY] = aliases
	return _result(true, team_id, "")


# {
#   責務: [_result: 検証結果を ok・id・error の同じ鍵の辞書にまとめます]
#   処理: [1: 三項目を新しい辞書へ入れます]
#   引数: [is_ok: 成功か; id: 結果のID; error: 失敗時の説明]
#   戻り値: [Dictionary: ok・id・errorを持つ新しい辞書]
# }
static func _result(is_ok: bool, id: String, error: String) -> Dictionary:
	# 成功と失敗で同じ鍵を持たせ、呼び出し側が分岐だけで判定できるようにします。
	return {"ok": is_ok, "id": id, "error": error}
