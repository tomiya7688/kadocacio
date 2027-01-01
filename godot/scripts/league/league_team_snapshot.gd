# {
#   責務: [LeagueTeamSnapshot: 試合用チームの選択肢と、セーブ内のチームスナップショットを相互変換します]
#   フィールド: [HOME_RED: チームカラーが無い時の色]
# }
class_name LeagueTeamSnapshot
extends RefCounted

const HOME_RED: Array[int] = [222, 68, 66]


# {
#   責務: [from_choice: 選択肢からPython参照と同じ形のスナップショットを作ります]
#   処理: [1: IDと元ファイルを写します; 2: チーム情報と全選手を日本語キーの現行能力値で書き出します]
#   引数: [choice: TeamDefinition.to_choice形式の辞書（変更しません）]
#   戻り値: [Dictionary: チームID・元ファイル・データを持つ辞書]
# }
static func from_choice(choice: Dictionary) -> Dictionary:
	var players: Array = []
	for record: Variant in (choice.get("starters", []) as Array) + (choice.get("bench", []) as Array):
		if record is Dictionary:
			players.append(_player(record as Dictionary, players.size() + 1))
	var current: Dictionary = (TeamContract.values()["scale"] as Dictionary)["current"] as Dictionary
	var key: String = (TeamContract.values()["scale"] as Dictionary)["metadata_key"] as String
	return {
		"チームID": JsonValue.text(choice.get("id", "")),
		"元ファイル": JsonValue.text(choice.get("source", "")),
		"データ": {"選手一覧": players, "チーム情報": _info(choice), key: current.duplicate()},
	}


# {
#   責務: [to_choice: スナップショットを試合用の選択肢へ復元します]
#   処理: [1: IDとデータの形を確かめます; 2: チーム入力と同じ検証を通します; 3: 定義へ変換し、保存したID・種類・略称を設定します]
#   引数: [snapshot: チームスナップショットの一件]
#   戻り値: [Dictionary: 選択肢（復元できなければ空）]
# }
static func to_choice(snapshot: Variant) -> Dictionary:
	if not snapshot is Dictionary:
		return {}
	var payload: Variant = (snapshot as Dictionary).get("データ")
	var team_id: String = JsonValue.text((snapshot as Dictionary).get("チームID", "")).strip_edges()
	if team_id.is_empty() or not payload is Dictionary:
		return {}
	var source: String = JsonValue.text((snapshot as Dictionary).get("元ファイル", ""))
	if source.is_empty():
		source = "league_save/" + team_id
	if not TeamPayloadValidator.validate(payload, source).is_empty():
		return {}
	var choice: Dictionary = TeamPayloadDecoder.decode(payload as Dictionary, source).to_choice()
	# Python参照の復元結果にはlegacy_idsがありません。
	choice.erase("legacy_ids")
	choice["id"] = team_id
	choice["kind"] = "LEAGUE_SAVE"
	if str(choice["short"]).is_empty():
		choice["short"] = str(choice["name"]).left(3)
	return choice


# {
#   責務: [_info: 選択肢のチーム項目を日本語キーのチーム情報にします]
#   処理: [1: 色と戦術名を求めます; 2: 能力は現行スケールへ戻し偶数丸めします]
#   引数: [choice: 選択肢]
#   戻り値: [Dictionary: チーム情報]
# }
static func _info(choice: Dictionary) -> Dictionary:
	var scale: Dictionary = TeamContract.values()["scale"] as Dictionary
	var activity: float = StatScale.normalize(scale["manager_activity_default"], 0.0)
	var intelligence: float = StatScale.normalize(scale["manager_intelligence_default"], 0.0)
	var name: String = JsonValue.text(choice.get("name", "チーム"))
	return {
		"チーム名": name,
		"チームの略称": JsonValue.text(choice.get("short", "")),
		"チーム紹介": JsonValue.text(choice.get("description", "")),
		"監督名": JsonValue.text(choice.get("manager", "")),
		"戦術変更への積極性": _denormalize(choice.get("manager_tactic_aggression", activity)),
		"選手交代への積極性": _denormalize(choice.get("manager_substitution_aggression", activity)),
		"インテリジェンス": _denormalize(choice.get("manager_intelligence", intelligence)),
		"チームカラー": _color(choice.get("primary", HOME_RED)),
		"ユニフォーム": UniformDecoder.normalize(choice.get("uniform_data")),
		"戦術": _tactic_label(choice),
		"ゾーン手前": JsonValue.integer(choice.get("zone_near", 3)),
		"ゾーン奥": JsonValue.integer(choice.get("zone_far", 7)),
		"戦術への忠実さ": JsonValue.round_even(JsonValue.number(choice.get("tactical_discipline", 0.5), 0.5) * 100.0),
		"ホームコート": JsonValue.text(choice.get("home_court", name + "ホーム")),
	}


# {
#   責務: [_denormalize: 0..1の能力を現行スケールの整数へ戻します]
#   処理: [1: 0..1へ制限します; 2: 現行の範囲へ写して偶数丸めします]
#   引数: [value: 0..1の能力]
#   戻り値: [int: 現行スケールの能力]
# }
static func _denormalize(value: Variant) -> int:
	var limits: Array[float] = StatScale.current_bounds()
	var unit: float = clampf(JsonValue.number(value, 0.0), 0.0, 1.0)
	return JsonValue.round_even(limits[0] + unit * (limits[1] - limits[0]))


# {
#   責務: [_color: RGBの配列を#RRGGBBにします]
#   処理: [1: 3要素未満は既定の赤を使います; 2: 0..255に制限して16進表記にします]
#   引数: [value: RGBの配列]
#   戻り値: [String: 色の文字列]
# }
static func _color(value: Variant) -> String:
	var rgb: Array = value as Array if value is Array and (value as Array).size() >= 3 else HOME_RED
	var text: String = "#"
	for index: int in 3:
		text += "%02X" % int(clampf(JsonValue.number(rgb[index], 0.0), 0.0, 255.0))
	return text


# {
#   責務: [_tactic_label: 選択肢の戦術名を求めます]
#   処理: [1: 既知の表示名はそのまま使います; 2: 未知なら戦術値が一致する名前、無ければバランスにします]
#   引数: [choice: 選択肢]
#   戻り値: [String: 戦術の表示名]
# }
static func _tactic_label(choice: Dictionary) -> String:
	var tactics: Dictionary = TeamContract.values()["tactics"] as Dictionary
	var label: String = JsonValue.text(choice.get("tactic_label", "バランス"))
	if tactics.has(label):
		return label
	for candidate: String in tactics:
		if tactics[candidate] == choice.get("tactic"):
			return candidate
	return "バランス"


# {
#   責務: [_player: 選手レコードを日本語キーの選手辞書にします]
#   処理: [1: rawを正準キー優先で読み直します; 2: 名前・背番号・配置はレコードの値で上書きします; 3: 各キーの先頭の別名で書きます]
#   引数: [record: 選手レコード; default_number: 背番号が無い時の値]
#   戻り値: [Dictionary: 日本語キーの選手辞書]
# }
static func _player(record: Dictionary, default_number: int) -> Dictionary:
	var source: Dictionary = record.get("raw", {}) as Dictionary if record.get("raw") is Dictionary else {}
	var aliases: Dictionary = TeamContract.values()["player_aliases"] as Dictionary
	var raw: Dictionary = {}
	for canonical: String in aliases:
		for key: String in [canonical] + (aliases[canonical] as Array):
			if source.has(key):
				raw[canonical] = source[key]
				break
	raw["Name"] = record.get("name", raw.get("Name", "PLAYER"))
	raw["JerseyNumber"] = record.get("number", raw.get("JerseyNumber", default_number))
	raw["PositionX"] = record.get("position_x", raw.get("PositionX", 0))
	raw["PositionY"] = record.get("position_y", raw.get("PositionY", 0))
	var player: Dictionary = {}
	for canonical: String in aliases:
		if raw.has(canonical):
			var value: Variant = raw[canonical]
			# 出力は一時的な書き出し用なので、入れ子はそのまま複製して共有を避けます。
			player[(aliases[canonical] as Array)[0]] = LeagueSaveCodec.normalize_numbers(value)
	return player
