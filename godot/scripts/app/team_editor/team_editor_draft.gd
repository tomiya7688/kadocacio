# {
#   責務: [TeamEditorDraft: 編集中の1チームの内容と、項目・選手・スキル・陣形・修復の操作を、画面に依存せず保持します]
#   フィールド: [payload: 編集中のチームJSON; folder: 保存先フォルダ欄; source_relative: 書込先内の元ファイル（新規や読み取り専用から開いた時は空）; selected_player: 選択中の選手の添字; load_issues: 読込時の診断; dirty: 未保存ならtrue; _rng: 乱数源]
# }
class_name TeamEditorDraft
extends RefCounted

const TEXT_LIMIT: int = 80
const DESCRIPTION_LIMIT: int = 4000

var payload: Dictionary = {}
var folder: String = ""
var source_relative: String = ""
var selected_player: int = 0
var load_issues: Array = []
var dirty: bool = false
var _rng: PythonRandomStream


# {
#   責務: [_init: 編集対象と保存先の情報を受け取ります]
#   処理: [1: 内容と診断を保持します; 2: 欠けたチーム情報と選手一覧を空の入れ物にします]
#   引数: [team: 正規化済みのチームJSON; issues: 読込時の診断; relative: 元ファイル; folder_name: 保存先フォルダ; rng: 乱数源]
#   戻り値: [void: 未変更の状態で始めます]
# }
func _init(team: Dictionary = {}, issues: Array = [], relative: String = "", folder_name: String = "", rng: PythonRandomStream = null) -> void:
	payload = team
	load_issues = issues
	source_relative = relative
	folder = folder_name
	_rng = rng if rng != null else PythonRandomStream.new(str(randi()))


# {
#   責務: [info: チーム情報の辞書を返します]
#   処理: [1: 辞書でなければ空の辞書へ置き換えます]
#   引数: []
#   戻り値: [Dictionary: payload内のチーム情報そのもの]
# }
func info() -> Dictionary:
	if not payload.get("チーム情報") is Dictionary:
		payload["チーム情報"] = {}
	return payload["チーム情報"] as Dictionary


# {
#   責務: [players: 選手一覧を返します]
#   処理: [1: 配列でなければ空の配列へ置き換えます]
#   引数: []
#   戻り値: [Array: payload内の選手一覧そのもの]
# }
func players() -> Array:
	if not payload.get("選手一覧") is Array:
		payload["選手一覧"] = []
	return payload["選手一覧"] as Array


# {
#   責務: [current_player: 選択中の選手を返します]
#   処理: [1: 添字を一覧の範囲へ収めます; 2: 辞書の選手だけを返します]
#   引数: []
#   戻り値: [Dictionary: 選手。いなければ空の辞書（書き込んでも保存されません）]
# }
func current_player() -> Dictionary:
	var list: Array = players()
	if list.is_empty():
		return {}
	selected_player = clampi(selected_player, 0, list.size() - 1)
	return list[selected_player] as Dictionary if list[selected_player] is Dictionary else {}


# {
#   責務: [issues: 読込時の診断と現在の内容の検証結果を返します]
#   処理: [1: 読込診断の後ろに検証結果を並べます]
#   引数: []
#   戻り値: [PackedStringArray: 「場所: 説明」の文字列]
# }
func issues() -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	for issue: TeamEditorIssue in load_issues:
		result.append(issue.to_text())
	for issue: TeamEditorIssue in TeamEditorValidator.validate_payload(payload):
		result.append(issue.to_text())
	return result


# {
#   責務: [match_errors: 試合側の読込が拒否する理由を返します]
#   処理: [1: 試合側と同じ検証を呼びます]
#   引数: []
#   戻り値: [PackedStringArray: 「場所: 説明」の一覧。空なら読み込めます]
# }
func match_errors() -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	for item: TeamDataDiagnostic in TeamPayloadValidator.validate(payload, source_relative):
		result.append("%s: %s" % [item.field, item.message])
	return result


# {
#   責務: [bounds: 数値項目の増減で使う下限と上限を、Python由来の契約から返します]
#   処理: [1: 契約の表を引き、無い項目はPython版の既定範囲を使います]
#   引数: [key: 項目名]
#   戻り値: [Vector2i: x=下限、y=上限]
# }
static func bounds(key: String) -> Vector2i:
	var table: Dictionary = TeamEditorContract.values()["numeric_bounds"] as Dictionary
	var pair: Array = table.get(key, [0, 9999]) as Array
	return Vector2i(TeamEditorNumber.as_int(pair[0]), TeamEditorNumber.as_int(pair[1]))


# {
#   責務: [is_numeric: 数字だけを入力する項目かを返します]
#   処理: [1: 範囲表にある項目を数値項目とします]
#   引数: [key: 項目名]
#   戻り値: [bool: 数値項目ならtrue]
# }
static func is_numeric(key: String) -> bool:
	return (TeamEditorContract.values()["numeric_bounds"] as Dictionary).has(key)


# {
#   責務: [clean_input: 打鍵で入った文字を、Python版の入力欄と同じ規則で整えます]
#   処理: [1: 数値項目は半角・全角の数字だけを残します; 2: 1行欄は改行を除きます; 3: 上限の文字数で切ります]
#   引数: [key: 項目名; text: 入力欄の文字列]
#   戻り値: [String: 値として保持する文字列。範囲へは丸めません]
# }
static func clean_input(key: String, text: String) -> String:
	if key == "チーム紹介":
		return text.left(DESCRIPTION_LIMIT)
	if not is_numeric(key):
		return text.replace("\r", "").replace("\n", "").left(TEXT_LIMIT)
	var digits: String = ""
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		if (code >= 0x30 and code <= 0x39) or (code >= 0xFF10 and code <= 0xFF19):
			digits += text[index]
	return digits.left(TEXT_LIMIT)


# {
#   責務: [set_team_field: チーム情報の1項目を書き換えます]
#   処理: [1: 値が変わる時だけ書き、未保存にします]
#   引数: [key: 項目名; value: 新しい文字列]
#   戻り値: [bool: 変わればtrue]
# }
func set_team_field(key: String, value: String) -> bool:
	return _assign(info(), key, value)


# {
#   責務: [set_player_field: 選択中の選手の1項目を書き換えます]
#   処理: [1: 値を書きます; 2: 配置Yを変えた時は役割名も合わせます]
#   引数: [key: 項目名; value: 新しい文字列]
#   戻り値: [bool: 変わればtrue]
# }
func set_player_field(key: String, value: String) -> bool:
	var player: Dictionary = current_player()
	if player.is_empty() or not _assign(player, key, value):
		return false
	if key == "ポジションY":
		var number: float = TeamEditorNumber.to_number(value)
		player["ポジション"] = TeamEditorFormation.role_for_position_y(int(number) if is_finite(number) and absf(number) < 100.0 else 0)
	return true


# {
#   責務: [set_folder: 保存先フォルダ欄を書き換えます]
#   処理: [1: 変わる時だけ未保存にします]
#   引数: [value: フォルダ名]
#   戻り値: [bool: 変わればtrue]
# }
func set_folder(value: String) -> bool:
	if value == folder:
		return false
	folder = value
	dirty = true
	return true


# {
#   責務: [step: 数値項目を増減し、範囲内へ収めます]
#   処理: [1: 整数でない現在値は下限とみなします; 2: 増減して範囲へ収め、書き込みます]
#   引数: [of_player: 選手の項目ならtrue; key: 項目名; delta: 増減量]
#   戻り値: [bool: 変わればtrue]
# }
func step(of_player: bool, key: String, delta: int) -> bool:
	var target: Dictionary = current_player() if of_player else info()
	var limit: Vector2i = bounds(key)
	var number: float = TeamEditorNumber.to_number(target.get(key, ""))
	var current: int = limit.x
	if is_finite(number) and floorf(number) == number:
		current = int(clampf(number, -1000000.0, 1000000.0))
	var value: String = str(clampi(current + delta, limit.x, limit.y))
	return set_player_field(key, value) if of_player else set_team_field(key, value)


# {
#   責務: [add_player: 初期値の控え選手を末尾へ追加して選択します]
#   処理: [1: ひな形サービスで追加します; 2: 追加した選手を選び未保存にします]
#   引数: []
#   戻り値: [void: 一覧を書き換えます]
# }
func add_player() -> void:
	players()
	selected_player = TeamEditorTemplate.add_default_player(payload, _rng)
	dirty = true


# {
#   責務: [delete_player: 選択中の選手を削除します]
#   処理: [1: 一覧から除きます; 2: 選択を範囲内へ戻し未保存にします]
#   引数: []
#   戻り値: [String: 削除した選手の名前。いなければ空]
# }
func delete_player() -> String:
	var list: Array = players()
	if list.is_empty():
		return ""
	current_player()
	var removed: Variant = list.pop_at(selected_player)
	selected_player = clampi(selected_player, 0, maxi(0, list.size() - 1))
	dirty = true
	return str((removed as Dictionary).get("名前", "選手")) if removed is Dictionary else "選手"


# {
#   責務: [skill_names: 編集画面で選べるスキルを返します]
#   処理: [1: 契約の編集用一覧を使います]
#   引数: []
#   戻り値: [Array: スキル名]
# }
static func skill_names() -> Array:
	return (TeamEditorContract.values()["editor_options"] as Dictionary)["skills"] as Array


# {
#   責務: [set_skill: 選択中の選手のスキルを1件付け外しします]
#   処理: [1: 現在の一覧を複製します; 2: 状態が変わる時だけ書き戻します]
#   引数: [skill: スキル名; enabled: 付けるならtrue]
#   戻り値: [bool: 変わればtrue]
# }
func set_skill(skill: String, enabled: bool) -> bool:
	var player: Dictionary = current_player()
	if player.is_empty():
		return false
	var held: Array = (player["スキル"] as Array).duplicate() if player.get("スキル") is Array else []
	if held.has(skill) == enabled:
		return false
	if enabled:
		held.append(skill)
	else:
		held.erase(skill)
	player["スキル"] = held
	dirty = true
	return true


# {
#   責務: [set_all_skills: 選択中の選手のスキルを全選択または全解除します]
#   処理: [1: 持っているスキルの組が変わらなければ何もしません; 2: 一覧を作り直して未保存にします]
#   引数: [enabled: 全選択ならtrue]
#   戻り値: [bool: 変わればtrue]
# }
func set_all_skills(enabled: bool) -> bool:
	var player: Dictionary = current_player()
	if player.is_empty():
		return false
	var target: Array = skill_names().duplicate() if enabled else []
	var held: Variant = player.get("スキル", [])
	# 並び順だけの違いは変更とみなしません。
	if held is Array and (held as Array).size() == target.size() and target.all(func(skill: Variant) -> bool: return (held as Array).has(skill)):
		return false
	player["スキル"] = target
	dirty = true
	return true


# {
#   責務: [apply_formation: 陣形のひな形を選手へ割り当てます]
#   処理: [1: 配置サービスを呼びます; 2: 選手の内容が変わった時だけ未保存にします]
#   引数: [name: ひな形の名前]
#   戻り値: [bool: 変わればtrue]
# }
func apply_formation(name: String) -> bool:
	var before: Array = players().duplicate(true)
	TeamEditorFormation.apply_formation(payload, name)
	if players() == before:
		return false
	dirty = true
	return true


# {
#   責務: [repair: 不正な項目を修復サービスで直します]
#   処理: [1: 修復後の内容へ差し替え、読込診断を消します; 2: 選択を範囲内へ戻し未保存にします]
#   引数: []
#   戻り値: [int: 修復後も残る指摘の件数]
# }
func repair() -> int:
	payload = TeamEditorRepair.repair(payload, _rng)
	load_issues = []
	selected_player = clampi(selected_player, 0, maxi(0, players().size() - 1))
	dirty = true
	return TeamEditorValidator.validate_payload(payload).size()


# {
#   責務: [place_player: 選択中の選手を陣形のマスへ配置し、既存の選手と位置を入れ替えます]
#   処理: [1: TeamEditorFormationPlace で配置します; 2: 値が変わった時だけ未保存にします]
#   引数: [x: 配置先のX; y: 配置先のY（11はGK枠）]
#   戻り値: [String: 画面に出す案内文。選手がいなければ空]
# }
func place_player(x: int, y: int) -> String:
	var result: Dictionary = TeamEditorFormationPlace.place(players(), selected_player, x, y)
	if (result["changed"] as bool):
		dirty = true
	return str(result["message"])


# {
#   責務: [uniform: 編集中のユニフォームを正規化して返し、内容に書き戻します（未保存にはしません）]
#   処理: [1: チーム情報を整えます; 2: 正規化した結果を保存内容へ入れます]
#   引数: []
#   戻り値: [Dictionary: 正規化済みのユニフォーム（保存内容と同じ参照）]
# }
func uniform() -> Dictionary:
	var info_values: Dictionary = info()
	var normalized: Dictionary = UniformDecoder.normalize(info_values.get("ユニフォーム"))
	info_values["ユニフォーム"] = normalized
	return normalized


# {
#   責務: [edit_uniform: ユニフォームの描画操作を1つ行い、変わった時だけ未保存にします]
#   処理: [1: 操作名で TeamUniformEdit の処理を選びます; 2: 変わった時だけ未保存にします]
#   引数: [action: paint・fill・mirror・reset のいずれか; part: 部位名; color: 描画色（paintとfillで使う）; x: 横の位置（paintで使う）; y: 縦の位置（paintで使う）]
#   戻り値: [bool: 内容が変わればtrue。未知の操作は何もせずfalse]
# }
func edit_uniform(action: String, part: String, color: String, x: int = 0, y: int = 0) -> bool:
	var target: Dictionary = uniform()
	var changed: bool = false
	match action:
		"paint":
			changed = TeamUniformEdit.paint(target, part, x, y, color)
		"fill":
			changed = TeamUniformEdit.fill(target, part, color)
		"mirror":
			changed = TeamUniformEdit.mirror(target, part)
		"reset":
			changed = TeamUniformEdit.reset_part(target, part)
	if changed:
		dirty = true
	return changed


# {
#   責務: [set_uniform: 読み込んだユニフォームを内容へ入れ、変わった時だけ未保存にします]
#   処理: [1: 読込済みの内容を複製して入れます; 2: 前後の内容が違えば未保存にします]
#   引数: [uniform_value: 検証済みのユニフォーム]
#   戻り値: [bool: 内容が変わればtrue]
# }
func set_uniform(uniform_value: Dictionary) -> bool:
	var info_values: Dictionary = info()
	var before: Variant = info_values.get("ユニフォーム")
	info_values["ユニフォーム"] = uniform_value.duplicate(true)
	var changed: bool = before != info_values["ユニフォーム"]
	if changed:
		dirty = true
	return changed


# {
#   責務: [_assign: 辞書の値が変わる時だけ書き込み、未保存にします]
#   処理: [1: 同じ文字列なら何もしません]
#   引数: [target: 書き込み先; key: 項目名; value: 新しい文字列]
#   戻り値: [bool: 変わればtrue]
# }
func _assign(target: Dictionary, key: String, value: String) -> bool:
	if target.has(key) and target[key] is String and str(target[key]) == value:
		return false
	target[key] = value
	dirty = true
	return true
