# {
#   責務: [LeagueSaveDiagnostics: 一件のセーブの一覧表示の情報と、読み込めない理由をまとめます]
#   フィールド: [LIMIT: 表示する理由の最大件数]
# }
class_name LeagueSaveDiagnostics
extends RefCounted

const LIMIT: int = 6


# {
#   責務: [inspect: 一つのセーブを調べます（書き込みません）]
#   処理: [1: 読込と移行の失敗を理由にします; 2: チームの復元・所属・試合の整合を調べます; 3: 状態への変換ができるか確かめます; 4: 表示用の値を添えます]
#   引数: [absolute: セーブのOS絶対パス; known_ids: 外部の選択肢のIDをキーにした辞書; default_template: 既定のテンプレート]
#   戻り値: [Dictionary: path・file_name・name・year・day・saved_at・template_name・errors・loadable]
# }
static func inspect(absolute: String, known_ids: Dictionary, default_template: Dictionary) -> Dictionary:
	var errors: Array = []
	var state: Dictionary = {}
	var read: Dictionary = LeagueSaveFiles.read_payload(absolute)
	if not read["ok"]:
		errors.append("JSONを読み込めません: %s" % read["error"])
	else:
		var migrated: Dictionary = LeagueSaveFormat.migrate(read["data"])
		if migrated["ok"]:
			state = LeagueSaveCodec.normalize_numbers(migrated["payload"]) as Dictionary
		else:
			errors.append("セーブ形式に互換性がありません: %s" % migrated["error"])
	if not state.is_empty():
		_check_references(state, known_ids, errors)
		var decoded: Dictionary = LeagueSaveCodec.decode(state, default_template, "")
		if not decoded["ok"]:
			errors.append("セーブデータを適用できません: %s" % decoded["error"])
	return _summary(absolute, state, errors)


# {
#   責務: [_check_references: チームの復元と、所属・試合が参照するIDを確かめます]
#   処理: [1: スナップショットを復元できるか確かめます; 2: 所属のチームを確かめます; 3: 試合IDと参加チームを確かめます]
#   引数: [state: 移行済みの辞書; known_ids: 外部のID; errors: 追加先]
#   戻り値: [void: errorsへ理由を加えます]
# }
static func _check_references(state: Dictionary, known_ids: Dictionary, errors: Array) -> void:
	var available: Dictionary = known_ids.duplicate()
	var snapshots: Dictionary = state.get("チームスナップショット", {}) as Dictionary
	for team_id: Variant in snapshots:
		var choice: Dictionary = LeagueTeamSnapshot.to_choice(snapshots[team_id])
		if choice.is_empty() or str(choice["id"]) != str(team_id):
			errors.append("保存チームを復元できません: %s" % str(team_id))
		else:
			available[str(team_id)] = true
	for team_id: Variant in state.get("league_memberships", {}) as Dictionary:
		if not available.is_empty() and not available.has(str(team_id)):
			errors.append("所属情報のチームが見つかりません: %s" % str(team_id))
	var fixture_ids: Dictionary = {}
	for fixture: Variant in state.get("fixtures", []) as Array:
		if not fixture is Dictionary:
			errors.append("試合データに不正な項目があります")
			continue
		var fixture_id: String = str((fixture as Dictionary).get("id", ""))
		if fixture_id.is_empty() or fixture_ids.has(fixture_id):
			errors.append("試合IDが空か重複しています")
		fixture_ids[fixture_id] = true
		for side: Array in [["home_id", "ホーム"], ["away_id", "アウェー"]]:
			var team_id: String = str((fixture as Dictionary).get(side[0], ""))
			if not team_id.is_empty() and not available.is_empty() and not available.has(team_id):
				errors.append("%sチームが見つかりません: %s" % [side[1], team_id])


# {
#   責務: [_summary: 一覧の一行分の辞書を作ります]
#   処理: [1: 年と日は変換できる時だけ使います; 2: 理由の重複を除き上限で切ります]
#   引数: [absolute: パス; state: 移行済みの辞書（読めなければ空）; errors: 理由]
#   戻り値: [Dictionary: 一覧の情報]
# }
static func _summary(absolute: String, state: Dictionary, errors: Array) -> Dictionary:
	var unique: Array = []
	for error: String in errors:
		if not unique.has(error) and unique.size() < LIMIT:
			unique.append(error)
	var year: Variant = state.get("year", 1)
	var day: Variant = state.get("day", 1)
	var template: Variant = state.get("competition_template", {})
	var template_name: Variant = (template as Dictionary).get("テンプレート名", "標準テンプレート") if template is Dictionary else "標準テンプレート"
	return {
		"path": absolute,
		"file_name": absolute.get_file(),
		"name": JsonValue.text(state.get("save_name", absolute.get_file().get_basename())),
		"year": maxi(1, JsonValue.integer(year)) if JsonValue.integer_valid(year) else 1,
		"day": JsonValue.integer(day) if JsonValue.integer_valid(day) else 1,
		"saved_at": JsonValue.text(state.get("saved_at", "")),
		"template_name": JsonValue.text(template_name),
		"errors": unique,
		"loadable": unique.is_empty(),
	}
