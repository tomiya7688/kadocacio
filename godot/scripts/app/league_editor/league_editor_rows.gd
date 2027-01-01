# {
#   責務: [LeagueEditorRows: チーム配置の一覧を、フォルダ別の固定高さの行へ組み立てます。表示は作らず、画面の窓の範囲だけを計算します]
#   フィールド: [ALL_FOLDERS: フォルダの絞込で全件を表す文字; ROOT_FOLDER: teams直下のチームの表示名; ROW_HEIGHT: 表示行の高さ（px）; TEAMS_PER_ROW: 1行に並べるチーム数]
#   補足: [Python参照のbuild_team_folder_rowsと同じ並びです。999件でも行の数だけを計算し、画面は窓の中の行だけを作ります]
# }
class_name LeagueEditorRows
extends RefCounted

const ALL_FOLDERS: String = "すべてのフォルダ"
const ROOT_FOLDER: String = "teams直下"
const ROW_HEIGHT: int = 44
const TEAMS_PER_ROW: int = 2


# {
#   責務: [folder_of: チームのsourceから、表示するフォルダ名を返します]
#   処理: [1: 区切りを/にそろえ、前後の/を外します; 2: 区切りが無ければteams直下にします; 3: 最後の区切りより前をフォルダ名にします]
#   引数: [team: チームの選択肢（sourceを持つ辞書）]
#   戻り値: [String: フォルダ名]
# }
static func folder_of(team: Dictionary) -> String:
	var source: String = str(team.get("source", "")).replace("\\", "/")
	while source.begins_with("/"):
		source = source.substr(1)
	while source.ends_with("/"):
		source = source.substr(0, source.length() - 1)
	if not source.contains("/"):
		return ROOT_FOLDER
	return source.substr(0, source.rfind("/"))


# {
#   責務: [folder_names: チームが属するフォルダ名を、teams直下を最後にして並べて返します]
#   処理: [1: 全チームのフォルダ名を重複なく集めます; 2: teams直下を最後に、残りを小文字の名前順に並べます]
#   引数: [choices: チームの選択肢の配列]
#   戻り値: [Array: フォルダ名の配列（絞込の「すべて」は含みません）]
# }
static func folder_names(choices: Array) -> Array:
	var seen: Dictionary = {}
	for choice: Variant in choices:
		if choice is Dictionary:
			seen[folder_of(choice as Dictionary)] = true
	var names: Array = seen.keys()
	names.sort_custom(_folder_before)
	return names


# {
#   責務: [build_rows: フォルダの絞込と名前の絞込を通したチームを、フォルダ見出しと2人ずつの行にします]
#   処理: [1: 絞込に合うチームを集めます; 2: フォルダごとにまとめ、名前の小文字順に並べます; 3: 見出しの後に、TEAMS_PER_ROWずつの行を続けます]
#   引数: [choices: チームの選択肢の配列; folder: 絞込のフォルダ名（ALL_FOLDERSなら全件）; name_filter: 名前・IDの部分一致（空なら全件）]
#   戻り値: [Array: 行の辞書の配列（kindがfolderかteams・folder・teams・totalを持つ）]
# }
static func build_rows(choices: Array, folder: String, name_filter: String) -> Array:
	var wanted: String = name_filter.strip_edges().to_lower()
	var grouped: Dictionary = {}
	for choice: Variant in choices:
		if not choice is Dictionary:
			continue
		var team: Dictionary = choice as Dictionary
		var team_folder: String = folder_of(team)
		if folder != ALL_FOLDERS and folder != "" and team_folder != folder:
			continue
		if not wanted.is_empty() and not str(team.get("name", "")).to_lower().contains(wanted) and not str(team.get("id", "")).to_lower().contains(wanted):
			continue
		if not grouped.has(team_folder):
			grouped[team_folder] = []
		(grouped[team_folder] as Array).append(team)
	var rows: Array = []
	var names: Array = grouped.keys()
	names.sort_custom(_folder_before)
	for team_folder: String in names:
		var teams: Array = grouped[team_folder] as Array
		teams.sort_custom(_name_before)
		rows.append({"kind": "folder", "folder": team_folder, "teams": [], "total": teams.size()})
		var index: int = 0
		while index < teams.size():
			var pair: Array = teams.slice(index, index + TEAMS_PER_ROW)
			rows.append({"kind": "teams", "folder": team_folder, "teams": pair, "total": teams.size()})
			index += TEAMS_PER_ROW
	return rows


# {
#   責務: [window: 行の全体と表示の位置から、画面に作る行の範囲を返します]
#   処理: [1: 先頭は表示位置の上の行から1行余分に取ります; 2: 末尾は表示範囲の下へ1行余分に足します; 3: 行の数の範囲に収めます]
#   引数: [row_count: 行の総数; scroll_y: 縦の表示位置（px）; viewport_h: 表示領域の高さ（px）]
#   戻り値: [Vector2i: x=最初の行の番号、y=最後の行の次の番号（両方とも行数の範囲内）]
# }
static func window(row_count: int, scroll_y: float, viewport_h: float) -> Vector2i:
	var first: int = clampi(floori(scroll_y / ROW_HEIGHT) - 1, 0, row_count)
	var last: int = clampi(ceili((scroll_y + viewport_h) / ROW_HEIGHT) + 1, 0, row_count)
	return Vector2i(first, maxi(first, last))


# {
#   責務: [shorten: 長い文字を指定の字数で切り、省略の印を付けます]
#   処理: [1: 字数以内ならそのまま返します; 2: 超える時は字数で切って…を付けます]
#   引数: [text: 元の文字; limit: 残す字数]
#   戻り値: [String: 表示用の文字]
# }
static func shorten(text: String, limit: int) -> String:
	if text.length() <= limit:
		return text
	return text.left(maxi(0, limit)) + "…"


# {
#   責務: [_folder_before: フォルダ名の並び順を決めます（teams直下を最後にします）]
#   処理: [1: 片方だけがteams直下なら、そうでない方を先にします; 2: それ以外は小文字で比べます]
#   引数: [left: 左のフォルダ名; right: 右のフォルダ名]
#   戻り値: [bool: leftを先に並べるならtrue]
# }
static func _folder_before(left: Variant, right: Variant) -> bool:
	var left_text: String = str(left)
	var right_text: String = str(right)
	if (left_text == ROOT_FOLDER) != (right_text == ROOT_FOLDER):
		return right_text == ROOT_FOLDER
	return left_text.to_lower() < right_text.to_lower()


# {
#   責務: [_name_before: チームの並び順を、名前の小文字順で決めます]
#   処理: [1: 名前を小文字にして比べます; 2: 同じなら IDで比べます]
#   引数: [left: 左のチーム; right: 右のチーム]
#   戻り値: [bool: leftを先に並べるならtrue]
# }
static func _name_before(left: Variant, right: Variant) -> bool:
	var left_dict: Dictionary = left as Dictionary
	var right_dict: Dictionary = right as Dictionary
	var left_name: String = str(left_dict.get("name", "")).to_lower()
	var right_name: String = str(right_dict.get("name", "")).to_lower()
	if left_name == right_name:
		return str(left_dict.get("id", "")) < str(right_dict.get("id", ""))
	return left_name < right_name
