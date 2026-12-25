class_name LeagueTemplateFiles
extends RefCounted

# {
#   責務: [LeagueTemplateFiles: リーグのテンプレートの一覧・読込み・保存・作成・改名・削除を、Python参照のleague_templates.pyと同じ結果で行います。画面には依存しません]
#   フィールド: [DEFAULT_ID: 標準テンプレートのID; DEFAULT_NAME: 標準テンプレートの名前; MAX_NAME_LENGTH: 名前の上限（字）]
#   補足: [標準テンプレートはdefault_path（leagues.json相当）に保存し、個別テンプレートはtemplate_dirの「ID.json」に保存します]
# }
const DEFAULT_ID: String = "default"
const DEFAULT_NAME: String = "標準テンプレート"
const MAX_NAME_LENGTH: int = 40
const ID_CHARACTERS: String = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-"
const DEFAULT_COLORS: Array = ["#E35D5B", "#4C83D1", "#50A56C", "#B17AD4", "#D99B39"]


# {
#   責務: [py_strip: 文字列の両端からPythonのstripと同じ空白を取り除きます]
#   処理: [1: 先頭と末尾からLeagueSaveFiles.PYTHON_SPACESに含まれる符号位置を外します]
#   引数: [text: 整える文字列]
#   戻り値: [String: 両端の空白を除いた文字列]
# }
static func py_strip(text: String) -> String:
	var start: int = 0
	var end: int = text.length()
	while start < end and LeagueSaveFiles.PYTHON_SPACES.has(text.unicode_at(start)):
		start += 1
	while end > start and LeagueSaveFiles.PYTHON_SPACES.has(text.unicode_at(end - 1)):
		end -= 1
	return text.substr(start, end - start)


# {
#   責務: [clean_id: テンプレートIDから英数字・_・-以外を取り除きます]
#   処理: [1: 1字ずつ許可文字かを確かめ、許可文字だけを残します]
#   引数: [template_id: 指定されたID]
#   戻り値: [String: 許可文字だけのID（空の場合もある）]
# }
static func clean_id(template_id: String) -> String:
	var cleaned: String = ""
	for index: int in template_id.length():
		var character: String = template_id[index]
		if ID_CHARACTERS.contains(character):
			cleaned += character
	return cleaned


# {
#   責務: [template_path: テンプレートIDから個別テンプレートの保存先を決めます]
#   処理: [1: 許可文字だけに整えます; 2: 空か標準IDなら失敗にします; 3: template_dirの直下の「ID.json」を返します]
#   引数: [template_id: 指定されたID; template_dir: 個別テンプレートのフォルダ]
#   戻り値: [Dictionary: ok・path（成功時のOS絶対パス）・error（失敗時の説明）]
# }
static func template_path(template_id: String, template_dir: String) -> Dictionary:
	var cleaned: String = clean_id(template_id)
	if cleaned.is_empty() or cleaned == DEFAULT_ID:
		return {"ok": false, "path": "", "error": "テンプレートIDが不正です"}
	return {"ok": true, "path": template_dir.path_join(cleaned + ".json"), "error": ""}


# {
#   責務: [target_path: 標準IDならdefault_path、それ以外はtemplate_pathの結果を返します]
#   処理: [1: 空のIDは標準として扱います; 2: 標準なら既定の保存先を返します; 3: それ以外は個別の保存先を決めます]
#   引数: [template_id: 指定されたID; default_path: 標準テンプレートの保存先; template_dir: 個別テンプレートのフォルダ]
#   戻り値: [Dictionary: ok・path・error（template_pathと同じ形）]
# }
static func target_path(template_id: String, default_path: String, template_dir: String) -> Dictionary:
	var resolved: String = template_id if not template_id.is_empty() else DEFAULT_ID
	if resolved == DEFAULT_ID:
		return {"ok": true, "path": default_path, "error": ""}
	return template_path(resolved, template_dir)


# {
#   責務: [read_template_file: テンプレートJSONを読み、一番外側がオブジェクトかを確かめます]
#   処理: [1: 厳密なUTF-8のJSONとして読みます; 2: 一番外側がオブジェクトでなければ失敗にします]
#   引数: [path: OS絶対パス]
#   戻り値: [Dictionary: ok・data（オブジェクト）・error]
# }
static func read_template_file(path: String) -> Dictionary:
	# 無いファイルは読込の詳細ではなく「見つからない」として返し、Python参照の失敗の分類と揃えます。
	if not FileAccess.file_exists(path):
		return {"ok": false, "data": {}, "error": "テンプレートが見つかりません"}
	var read: Dictionary = LeagueSaveFiles.read_payload(path)
	if not read["ok"]:
		return {"ok": false, "data": {}, "error": str(read["error"])}
	if not read["data"] is Dictionary:
		return {"ok": false, "data": {}, "error": "テンプレートJSONの一番外側はオブジェクトにしてください"}
	return {"ok": true, "data": read["data"], "error": ""}


# {
#   責務: [load_template: テンプレートIDを指定して、名前・定義・大会を読みます]
#   処理: [1: 保存先を決めます; 2: 読込と形式を確かめます; 3: 名前の既定値を補い、定義を複製します]
#   引数: [template_id: 指定されたID（空は標準）; default_path: 標準の保存先; template_dir: 個別のフォルダ]
#   戻り値: [Dictionary: ok・template（テンプレートID・テンプレート名・リーグ一覧・トーナメント一覧）・error]
# }
static func load_template(template_id: String, default_path: String, template_dir: String) -> Dictionary:
	var resolved: String = template_id if not template_id.is_empty() else DEFAULT_ID
	var target: Dictionary = target_path(resolved, default_path, template_dir)
	if not target["ok"]:
		return {"ok": false, "template": {}, "error": target["error"]}
	var read: Dictionary = read_template_file(str(target["path"]))
	if not read["ok"]:
		return {"ok": false, "template": {}, "error": read["error"]}
	var payload: Dictionary = read["data"]
	var fallback_name: String = DEFAULT_NAME if resolved == DEFAULT_ID else str(target["path"]).get_file().get_basename()
	return {
		"ok": true,
		"template": {
			"テンプレートID": resolved,
			"テンプレート名": _text_or(payload.get("テンプレート名", fallback_name)),
			"リーグ一覧": _array_or_empty(payload.get("リーグ一覧", [])),
			"トーナメント一覧": _array_or_empty(payload.get("トーナメント一覧", [])),
		},
		"error": "",
	}


# {
#   責務: [load_competition: 読込に失敗した時の既定値と、不正な項目の除外を含めて、画面が使う形のテンプレートを返します]
#   処理: [1: load_templateを試し、失敗なら既定のテンプレートにします; 2: 名前が空の定義を除きます; 3: 定義が空なら既定のリーグを使います]
#   引数: [template_id: 指定されたID; default_path: 標準の保存先; template_dir: 個別のフォルダ]
#   戻り値: [Dictionary: テンプレートID・テンプレート名・リーグ一覧・トーナメント一覧]
# }
static func load_competition(template_id: String, default_path: String, template_dir: String) -> Dictionary:
	var loaded: Dictionary = load_template(template_id, default_path, template_dir)
	var payload: Dictionary = loaded["template"] if loaded["ok"] else {
		"テンプレートID": DEFAULT_ID,
		"テンプレート名": DEFAULT_NAME,
		"リーグ一覧": default_leagues(),
		"トーナメント一覧": [],
	}
	var leagues: Array = []
	for entry: Variant in _array_or_empty(payload.get("リーグ一覧", [])):
		if entry is Dictionary and _truthy((entry as Dictionary).get("リーグ名")):
			leagues.append(entry)
	var tournaments: Array = []
	for entry: Variant in _array_or_empty(payload.get("トーナメント一覧", [])):
		if entry is Dictionary and _truthy((entry as Dictionary).get("トーナメント名")):
			tournaments.append(entry)
	return {
		"テンプレートID": _text_or(payload.get("テンプレートID", DEFAULT_ID)),
		"テンプレート名": _text_or(payload.get("テンプレート名", DEFAULT_NAME)),
		"リーグ一覧": leagues if not leagues.is_empty() else default_leagues(),
		"トーナメント一覧": tournaments,
	}


# {
#   責務: [default_leagues: 標準テンプレートが無い時の5リーグ（AリーグからEリーグ）を返します]
#   処理: [1: 名前・表示色・開幕日・最終節日・上位リーグを順に作ります]
#   引数: []
#   戻り値: [Array: リーグ定義の配列]
# }
static func default_leagues() -> Array:
	var leagues: Array = []
	var previous: String = ""
	for index: int in DEFAULT_COLORS.size():
		var name: String = "%sリーグ" % char("A".unicode_at(0) + index)
		leagues.append({
			"リーグ名": name, "表示色": DEFAULT_COLORS[index], "開幕日": 14,
			"最終節日": 330, "上位リーグ": previous, "所属チーム": [],
		})
		previous = name
	return leagues


# {
#   責務: [list_templates: 標準と、有効な個別テンプレートの一覧を名前順で返します]
#   処理: [1: 標準を先頭に置き名前を既定値で決めます; 2: フォルダの*.jsonを小文字の名前順に並べます; 3: 読めない・IDや名前が不正なファイルは飛ばします]
#   引数: [default_path: 標準の保存先; template_dir: 個別のフォルダ]
#   戻り値: [Array: id・name・path・is_defaultを持つ辞書の配列]
# }
static func list_templates(default_path: String, template_dir: String) -> Array:
	var default_loaded: Dictionary = load_template(DEFAULT_ID, default_path, template_dir)
	var default_name: String = DEFAULT_NAME
	if default_loaded["ok"]:
		default_name = str(default_loaded["template"]["テンプレート名"])
	var entries: Array = [{"id": DEFAULT_ID, "name": default_name, "path": default_path, "is_default": true}]
	for path: String in _json_files(template_dir):
		var read: Dictionary = read_template_file(path)
		if not read["ok"]:
			continue
		var payload: Dictionary = read["data"]
		var template_id: String = _text_or(payload.get("テンプレートID", path.get_file().get_basename()))
		var expected: Dictionary = template_path(template_id, template_dir)
		if template_id == DEFAULT_ID or not expected["ok"] or expected["path"] != path:
			continue
		var name: String = py_strip(_text_or(payload.get("テンプレート名", path.get_file().get_basename())))
		var leagues: Variant = payload.get("リーグ一覧", [])
		var tournaments: Variant = payload.get("トーナメント一覧", [])
		if name.is_empty() or not leagues is Array or not tournaments is Array:
			continue
		entries.append({"id": template_id, "name": name, "path": path, "is_default": false})
	return entries


# {
#   責務: [save_template: テンプレートの名前と定義を保存先へ書きます。個別テンプレートはIDを先頭に書きます]
#   処理: [1: 名前を整えて40字に切り、空なら失敗にします; 2: 保存先を決めフォルダを作ります; 3: Pythonのjson.dumps（indent=2）と同じ書式にし、Windowsの改行で原子的に置き換えます]
#   引数: [template_id: 指定されたID; template_name: 表示名; definitions: リーグ定義; tournaments: トーナメント定義; default_path: 標準の保存先; template_dir: 個別のフォルダ]
#   戻り値: [Dictionary: ok・error]
# }
static func save_template(template_id: String, template_name: String, definitions: Array, tournaments: Array, default_path: String, template_dir: String) -> Dictionary:
	var resolved: String = template_id if not template_id.is_empty() else DEFAULT_ID
	var name: String = py_strip(template_name).substr(0, MAX_NAME_LENGTH)
	if name.is_empty():
		return {"ok": false, "error": "テンプレート名が空です"}
	var target: Dictionary = target_path(resolved, default_path, template_dir)
	if not target["ok"]:
		return {"ok": false, "error": target["error"]}
	var payload: Dictionary = {"テンプレート名": name, "リーグ一覧": definitions, "トーナメント一覧": tournaments}
	if resolved != DEFAULT_ID:
		payload = {"テンプレートID": resolved, "テンプレート名": name, "リーグ一覧": definitions, "トーナメント一覧": tournaments}
	DirAccess.make_dir_recursive_absolute(str(target["path"]).get_base_dir())
	var text: String = TeamFileStore.to_json_text(payload)
	# Pythonのテキスト書込みはWindowsで改行を\r\nにするため、同じ改行にそろえます。末尾の改行は付けません。
	if OS.get_name() == "Windows":
		text = text.replace("\n", "\r\n")
	var written: Dictionary = TeamFileStore.write_text_atomic(str(target["path"]), text)
	return {"ok": written["ok"], "error": written["error"]}


# {
#   責務: [create_template: 同じ名前が無いことを確かめ、新しいIDの個別テンプレートを保存します]
#   処理: [1: 名前を整え空なら失敗にします; 2: 一覧に同名が無いか確かめます; 3: IDを作って定義を複製し保存します]
#   引数: [name: 新しい名前; source_payload: 複製元のリーグ・トーナメント定義を持つ辞書; default_path: 標準の保存先; template_dir: 個別のフォルダ; id_source: 32字の16進IDを返す関数（空なら乱数）]
#   戻り値: [Dictionary: ok・id・error]
# }
static func create_template(name: String, source_payload: Dictionary, default_path: String, template_dir: String, id_source: Callable = Callable()) -> Dictionary:
	var clean_name: String = py_strip(name).substr(0, MAX_NAME_LENGTH)
	if clean_name.is_empty():
		return {"ok": false, "id": "", "error": "テンプレート名が空です"}
	for entry: Dictionary in list_templates(default_path, template_dir):
		if entry["name"] == clean_name:
			return {"ok": false, "id": "", "error": "同じ名前のテンプレートが既にあります"}
	var template_id: String = id_source.call() if id_source.is_valid() else _random_hex_id()
	var saved: Dictionary = save_template(
		template_id,
		clean_name,
		(source_payload.get("リーグ一覧", []) as Array).duplicate(true),
		(source_payload.get("トーナメント一覧", []) as Array).duplicate(true),
		default_path,
		template_dir,
	)
	return {"ok": saved["ok"], "id": template_id if saved["ok"] else "", "error": saved["error"]}


# {
#   責務: [rename_template: 個別または標準テンプレートの名前を変えて保存します。リーグ一覧・トーナメント一覧が配列でない時は、中身を失わないよう何も書かずに失敗にします]
#   処理: [1: 名前を整え空なら失敗にします; 2: 他のテンプレートと同名でないか確かめます; 3: 保存先の生のJSONで両キーの型を確かめ、キーがあるのに配列でなければ失敗にします; 4: 今の定義を読み、新しい名前で保存します]
#   引数: [template_id: 対象のID; name: 新しい名前; default_path: 標準の保存先; template_dir: 個別のフォルダ]
#   戻り値: [String: 失敗の説明（成功は空）]
#   補足: [Python参照のrename_league_templateは非配列の値をそのまま保存し失敗しません。Godot側は配列以外の一覧を[]に変えて失われるため、改名の前に拒否します]
# }
static func rename_template(template_id: String, name: String, default_path: String, template_dir: String) -> String:
	var clean_name: String = py_strip(name).substr(0, MAX_NAME_LENGTH)
	if clean_name.is_empty():
		return "テンプレート名が空です"
	for entry: Dictionary in list_templates(default_path, template_dir):
		if entry["id"] != template_id and entry["name"] == clean_name:
			return "同じ名前のテンプレートが既にあります"
	var target: Dictionary = target_path(template_id, default_path, template_dir)
	if not target["ok"]:
		return str(target["error"])
	var raw: Dictionary = read_template_file(str(target["path"]))
	if not raw["ok"]:
		return str(raw["error"])
	var raw_payload: Dictionary = raw["data"]
	for key: String in ["リーグ一覧", "トーナメント一覧"]:
		if raw_payload.has(key) and not raw_payload[key] is Array:
			return "テンプレートの「%s」は配列にしてください" % key
	var loaded: Dictionary = load_template(template_id, default_path, template_dir)
	if not loaded["ok"]:
		return str(loaded["error"])
	var template: Dictionary = loaded["template"]
	var saved: Dictionary = save_template(template_id, clean_name, template["リーグ一覧"] as Array, template["トーナメント一覧"] as Array, default_path, template_dir)
	return "" if saved["ok"] else str(saved["error"])


# {
#   責務: [delete_template: 個別テンプレートのファイルを削除します。標準テンプレートは削除できません]
#   処理: [1: 標準IDを拒否します; 2: 個別の保存先を決めます; 3: ファイルが無ければ失敗、有れば削除します]
#   引数: [template_id: 対象のID; template_dir: 個別のフォルダ]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
static func delete_template(template_id: String, template_dir: String) -> String:
	if template_id == DEFAULT_ID:
		return "標準テンプレートは削除できません"
	var target: Dictionary = template_path(template_id, template_dir)
	if not target["ok"]:
		return str(target["error"])
	if not FileAccess.file_exists(str(target["path"])):
		return "テンプレートが見つかりません"
	var removed: Error = DirAccess.remove_absolute(str(target["path"]))
	return "" if removed == OK else error_string(removed)


# {
#   責務: [_json_files: フォルダ直下の*.jsonを小文字化した名前の順で返します]
#   処理: [1: フォルダを開けなければ空を返します; 2: .jsonで終わるファイルを集めます; 3: 名前の小文字で並べ、同じなら元の名前で並べます]
#   引数: [folder: 対象フォルダのOS絶対パス]
#   戻り値: [Array: OS絶対パスの配列]
# }
static func _json_files(folder: String) -> Array:
	var names: Array = []
	var directory: DirAccess = DirAccess.open(folder)
	if directory == null:
		return []
	for name: String in directory.get_files():
		if name.ends_with(".json"):
			names.append(name)
	names.sort_custom(_by_lower_name)
	var paths: Array = []
	for name: Variant in names:
		paths.append(folder.path_join(str(name)))
	return paths


# {
#   責務: [_by_lower_name: 2つのファイル名を小文字で比べます]
#   処理: [1: 小文字の名前を比べます; 2: 同じなら元の名前を比べます]
#   引数: [left: 左の名前; right: 右の名前]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _by_lower_name(left: Variant, right: Variant) -> bool:
	var left_lower: String = str(left).to_lower()
	var right_lower: String = str(right).to_lower()
	if left_lower != right_lower:
		return left_lower < right_lower
	return str(left) < str(right)


# {
#   責務: [_random_hex_id: 32字の16進数のIDを乱数で作ります]
#   処理: [1: 32ビットの乱数を4つ、符号を外して8字ずつ連ねます]
#   引数: []
#   戻り値: [String: 小文字の32字]
# }
static func _random_hex_id() -> String:
	return "%08x%08x%08x%08x" % [randi() & 0xFFFFFFFF, randi() & 0xFFFFFFFF, randi() & 0xFFFFFFFF, randi() & 0xFFFFFFFF]


# {
#   責務: [_text_or: 文字列の値を返し、文字列以外はPythonのstr相当にします]
#   処理: [1: JsonValue.textで文字列にします]
#   引数: [value: 読み込んだ値]
#   戻り値: [String: 文字列]
# }
static func _text_or(value: Variant) -> String:
	return JsonValue.text(value)


# {
#   責務: [_array_or_empty: 配列なら複製し、それ以外は空の配列を返します]
#   処理: [1: 配列なら深い複製を返します; 2: それ以外は空にします]
#   引数: [value: 読み込んだ値]
#   戻り値: [Array: 配列]
# }
static func _array_or_empty(value: Variant) -> Array:
	if value is Array:
		return (value as Array).duplicate(true)
	return []


# {
#   責務: [_truthy: Pythonの真偽判定に近い方法で値が有効かを返します]
#   処理: [1: nullは偽、文字列・配列・辞書は空でなければ真、数値は0でなければ真とします]
#   引数: [value: 判定する値]
#   戻り値: [bool: 真ならtrue]
# }
static func _truthy(value: Variant) -> bool:
	if value == null:
		return false
	if value is String:
		return not (value as String).is_empty()
	if value is Array:
		return not (value as Array).is_empty()
	if value is Dictionary:
		return not (value as Dictionary).is_empty()
	if value is bool:
		return value as bool
	if value is int or value is float:
		return (value as float) != 0.0 if value is float else (value as int) != 0
	return true
