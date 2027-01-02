# {
#   責務: [TeamPayloadDecoder: 検証済みチームJSONと換算済み選手レコードを、入力から独立した定義へ変換します。検証・I/O・AIは実行しません]
#   フィールド: []
# }
class_name TeamPayloadDecoder
extends RefCounted


# {
#   責務: [canonical_keys: 未知項目を残し、入力の種類に合った優先順で互換キーを解決します]
#   処理: [1: 入力を深く複製します; 2: 優先する正準キーまたは別名の値を、共有しないコピーで補います]
#   引数: [source: 一選手のJSON値; prefer_canonical: trueなら換算済みレコードの正準キーを優先。通常JSONではfalseで日本語優先]
#   戻り値: [Dictionary: 元入力の可変データを共有しない新しい辞書。元の別名や未知項目も保持します]
# }
static func canonical_keys(source: Dictionary, prefer_canonical: bool = false) -> Dictionary:
	# rawの編集が読み込み元のJSONへ戻らないよう、最初に未知項目も複製します。
	var result: Dictionary = source.duplicate(true)
	var aliases: Dictionary = TeamContract.values()["player_aliases"] as Dictionary
	for key: String in aliases:
		# 試合用レコードは既に換算済みなので、古い日本語別名で上書きしません。
		if prefer_canonical and source.has(key):
			continue
		for alias: String in aliases[key] as Array:
			if source.has(alias):
				# 深いコピーの後に元入力の参照を再び代入しないようにします。
				if alias != key:
					result[key] = _copy_json_value(source[alias])
				break
	return result


# {
#   責務: [_copy_json_value: 別名で補うJSON値の可変部分を独立させます]
#   処理: [1: 辞書と配列を深く複製します; 2: 不変のスカラー値はそのまま返します]
#   引数: [value: 別名に対応するJSON値]
#   戻り値: [Variant: 元入力を共有しない辞書・配列、または同じスカラー値]
# }
static func _copy_json_value(value: Variant) -> Variant:
	# 名前・能力の数値などには不要な複製を増やさず、入れ子のJSONだけを隔離します。
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value


# {
#   責務: [decode: 検証済みのチームJSONから一チームの独立した入力定義を組み立てます]
#   処理: [1: 元JSONを保持しID・情報を変換します; 2: 元の能力スケールで監督と選手を変換します]
#   引数: [payload: TeamPayloadValidatorで問題なしの辞書; source: 相対ファイルパスまたはメモリ入力の出所名]
#   戻り値: [TeamDefinition: 未知項目を含む原本コピーと、現行能力・正規化値を持つ新しい定義]
# }
static func decode(payload: Dictionary, source: String) -> TeamDefinition:
	# 検証と保存は行わず、原本・ID・情報・選手変換の順だけを組み立てます。
	var team: TeamDefinition = TeamDefinition.new()
	team.source = source
	team.original_payload = payload.duplicate(true)
	_decode_identity(payload, source, team)
	var info: Dictionary = payload.get("チーム情報", {}) as Dictionary
	_decode_team_info(info, team)
	var bounds: Array[float] = StatScale.bounds(payload)
	team.manager = _decode_manager(info, bounds)
	_append_roster(payload.get("選手一覧", []) as Array, bounds, team)
	return team


# {
#   責務: [_decode_identity: 正式IDと旧参照の別名を、変換中のチームへ設定します]
#   処理: [1: 明示IDがなければsource由来のIDを使います; 2: 既存別名とsource由来IDを重複なく保持します]
#   引数: [payload: 検証済み入力; source: 相対出所名; team: 組立中の新しい定義]
#   戻り値: [void: 定義のIDと別名のみを設定します]
# }
static func _decode_identity(payload: Dictionary, source: String, team: TeamDefinition) -> void:
	# 読込で新しいIDを発行せず、元のパス参照との互換性を残します。
	var path_id: String = "json:" + source.replace("\\", "/")
	team.team_id = JsonValue.text(payload.get("チームID", "")).strip_edges() if payload.get("チームID") else ""
	if team.team_id.is_empty():
		team.team_id = path_id
	if payload.get("チームID別名") is Array:
		for alias: Variant in payload["チームID別名"] as Array:
			var label: String = JsonValue.text(alias).strip_edges() if alias else ""
			if not label.is_empty() and not label in team.legacy_ids:
				team.legacy_ids.append(label)
	if path_id != team.team_id and not path_id in team.legacy_ids:
		team.legacy_ids.append(path_id)


# {
#   責務: [_decode_team_info: チーム名・紹介・戦術・会場・外観の入力値を定義へ変換します]
#   処理: [1: 名前と優先順の紹介を解釈します; 2: 戦術・ゾーン・忠実さ・会場を変換します; 3: 色とユニフォームを正規化します]
#   引数: [info: 型と戦術・ゾーンを検証済みの情報; team: 組立中の新しい定義]
#   戻り値: [void: チーム情報のみを設定します。忠実さは能力値とは別の0..1です]
# }
static func _decode_team_info(info: Dictionary, team: TeamDefinition) -> void:
	# 説明はマークアップへ変換せず、最初に存在する紹介キーの本文を保持します。
	team.name = JsonValue.text(info.get("チーム名", team.source.get_file().get_basename()))
	team.short_name = JsonValue.text(info.get("チームの略称", "")).strip_edges()
	for key: String in ["チーム紹介", "チーム説明", "description", "teamDescription"]:
		if info.has(key):
			team.description = JsonValue.text(info[key])
			break
	team.tactic_label = JsonValue.text(info.get("戦術", "バランス")).strip_edges()
	# 選択肢は導出契約へ接続し、忠実さの0..100を能力換算へ混ぜません。
	team.tactic = (TeamContract.values()["tactics"] as Dictionary)[team.tactic_label] as String
	team.zone_near = JsonValue.integer(info.get("ゾーン手前", 3))
	team.zone_far = JsonValue.integer(info.get("ゾーン奥", 7))
	team.tactical_discipline = StatScale.percentage(info.get("戦術への忠実さ", 50.0))
	team.home_court = JsonValue.text(info.get("ホームコート", team.name + "ホーム")).strip_edges()
	team.primary = _normalize_color(info.get("チームカラー", ""))
	team.uniform_data = UniformDecoder.normalize(info.get("ユニフォーム"))


# {
#   責務: [_append_roster: 元一覧の順に選手を変換し、先発と控えへ振り分けます]
#   処理: [1: 元スケールとチーム忠実さを使って選手を変換します; 2: Y=0を控え、それ以外を先発へ追加します]
#   引数: [values: 辞書要素を検証済みの選手一覧; bounds: 元スケールの上下限; team: 組立中の新しい定義]
#   戻り値: [void: 先発と控えへ定義を追加します。欠けた背番号は元一覧の順で補います]
# }
static func _append_roster(values: Array, bounds: Array[float], team: TeamDefinition) -> void:
	# 先発・控えの区分があっても、既定の背番号は全選手を通した入力順になります。
	for value: Variant in values:
		var player: PlayerDefinition = _decode_player(value as Dictionary, bounds, team.tactical_discipline, team.starters.size() + team.bench.size() + 1)
		if player.position_y == 0:
			team.bench.append(player)
		else:
			team.starters.append(player)


# {
#   責務: [_decode_manager: 監督名と判断用能力を独立した定義へ変換します]
#   処理: [1: 名前と導出契約の既定値を読みます; 2: 各能力を元スケールから0..1へ変換します]
#   引数: [info: チーム情報; bounds: 元スケールの上下限]
#   戻り値: [ManagerDefinition: 新しい監督定義。積極性を常に有利な能力とは扱いません]
# }
static func _decode_manager(info: Dictionary, bounds: Array[float]) -> ManagerDefinition:
	# 未指定の監督能力には現行スケールの既定値を使います。
	var manager: ManagerDefinition = ManagerDefinition.new()
	manager.name = JsonValue.text(info.get("監督名", ""))
	var scale: Dictionary = TeamContract.values()["scale"] as Dictionary
	var activity: float = scale["manager_activity_default"] as float
	var intelligence: float = scale["manager_intelligence_default"] as float
	manager.tactic_aggression = _normalize_manager_stat(info, "戦術変更への積極性", activity, bounds)
	manager.substitution_aggression = _normalize_manager_stat(info, "選手交代への積極性", activity, bounds)
	manager.intelligence = _normalize_manager_stat(info, "インテリジェンス", intelligence, bounds)
	return manager


# {
#   責務: [_normalize_manager_stat: 監督能力を、Python参照と同じ丸めなしの0..1へ換算します]
#   処理: [1: 未指定なら現行既定値を正規化します; 2: 指定値は元スケールで制限して比率を求めます]
#   引数: [info: チーム情報; key: 能力の日本語キー; fallback: 現行スケールの既定値; bounds: 元スケールの上下限]
#   戻り値: [float: 0..1の監督能力。不正・非有限の指定値は元範囲の最小値です]
# }
static func _normalize_manager_stat(info: Dictionary, key: String, fallback: float, bounds: Array[float]) -> float:
	# 監督の換算では選手用の整数丸めを行わず、小数の比率を維持します。
	if not info.has(key):
		return StatScale.normalize(fallback, fallback)
	var numeric: float = JsonValue.number(info[key], bounds[0])
	if not is_finite(numeric):
		numeric = bounds[0]
	var unit: float = (clampf(numeric, bounds[0], bounds[1]) - bounds[0]) / maxf(1.0, bounds[1] - bounds[0])
	return clampf(unit, 0.0, 1.0)


# {
#   責務: [decode_record: 換算済みの選択レコードを、元JSONの別名へ巻き戻さず試合用定義へ復元します]
#   処理: [1: 正準キー優先でrawを複製します; 2: 正規化能力を組み立てます; 3: レコードの名前・背番号・配置を独立して復元します]
#   引数: [record: name・number・rawと配列またはnullのslotを持つ検証済みレコード; team_loyalty: チーム忠実さの0..1]
#   戻り値: [PlayerDefinition: 入力を共有しない新しい定義。控えのslotはnullのままです]
# }
static func decode_record(record: Dictionary, team_loyalty: float) -> PlayerDefinition:
	# rawの正準値は換算・編集済みなので、旧日本語キーで再度上書きしません。
	var raw: Dictionary = canonical_keys(record["raw"] as Dictionary, true)
	var player: PlayerDefinition = _build_player(raw, team_loyalty, record["number"] as int)
	player.name = record["name"] as String
	player.number = record["number"] as int
	# 先発の配置は複製し、控えのnullをArrayへキャストしません。
	var slot: Variant = record["slot"]
	player.slot = (slot as Array).duplicate() if slot is Array else slot
	return player


# {
#   責務: [_decode_player: 一選手のJSONを日本語優先で読み、明示能力を現行スケールへ換算します]
#   処理: [1: 互換キーを独立したrawへ変換します; 2: 元範囲が現行と異なれば明示能力を換算します; 3: 共通の定義組立へ渡します]
#   引数: [source: 検証済み選手入力; bounds: 元スケールの上下限; team_loyalty: チーム忠実さ; default_number: 未指定時の背番号]
#   戻り値: [PlayerDefinition: 現行rawと正規化能力を持つ新しい選手定義]
# }
static func _decode_player(source: Dictionary, bounds: Array[float], team_loyalty: float, default_number: int) -> PlayerDefinition:
	# JSON編集では日本語キーを優先し、換算前の元項目もrawへ残します。
	var raw: Dictionary = canonical_keys(source)
	var keys: Array = TeamContract.values()["stat_keys"] as Array
	if bounds != StatScale.current_bounds():
		for key: String in keys:
			if raw.has(key):
				raw[key] = StatScale.remap(raw[key], bounds)
	return _build_player(raw, team_loyalty, default_number)


# {
#   責務: [_build_player: 所有済みの現行rawから、配置・タイプ・技能・正規化能力の定義を組み立てます]
#   処理: [1: 名前・背番号・配置を設定します; 2: タイプとスキル、個人忠実さを解決します; 3: 能力を0..1へ正規化します]
#   引数: [raw: 入力から独立した現行スケールの正準辞書; team_loyalty: 個人忠実さ未指定時のチーム割合; default_number: 未指定時の背番号]
#   戻り値: [PlayerDefinition: 新しい定義。rawの所有を引き継ぎ、以降は定義だけが編集します]
# }
static func _build_player(raw: Dictionary, team_loyalty: float, default_number: int) -> PlayerDefinition:
	# JSON読込と試合レコード復元で、能力や配置の組立式を二重に実装しません。
	var player: PlayerDefinition = PlayerDefinition.new()
	player.raw = raw
	player.name = JsonValue.text(player.raw.get("Name", "PLAYER"))
	player.number = JsonValue.integer(player.raw.get("JerseyNumber", default_number))
	player.position_x = JsonValue.integer(player.raw.get("PositionX", 0))
	player.position_y = JsonValue.integer(player.raw.get("PositionY", 0))
	if player.position_y != 0:
		player.slot = slot_for_position(player.position_x, player.position_y)
	player.player_type = _resolve_player_type(player.raw.get("PlayerType", ""), role(player.position_y))
	player.skills = _normalize_skills(player.raw.get("Skills", []))
	player.tactical_discipline = StatScale.percentage(player.raw.get("TacticalDiscipline", team_loyalty * 100.0), team_loyalty * 100.0)
	player.normalized_stats = _normalize_player_stats(player.raw, player.player_type)
	return player



# {
#   責務: [slot_for_position: 配置（JSONのX・Y）から試合の先発の配置（役割・縦の比率・横の比率）を作ります]
#   処理: [1: Y=11はGKの固定の配置にする; 2: それ以外は役割と縦（自陣からの比率）と横（0..1）を計算する]
#   引数: [position_x: 左右の配置（1..15）; position_y: 前後の配置（1..11）]
#   戻り値: [Array: [役割, 縦の比率, 横の比率]の新しい配列]
#   補足: [試合の読込と陣形の変更で同じ式を使うため、ここに一つだけ置きます]
# }
static func slot_for_position(position_x: int, position_y: int) -> Array:
	if position_y == 11:
		return [role(position_y), 0.055, 0.5]
	return [role(position_y), 0.10 + (10 - position_y + 0.5) / 10.0 * 0.40, (position_x - 0.5) / 15.0]


# {
#   責務: [role: JSONの前後配置から役割を分類します]
#   処理: [1: FW・MF・DFの帯を判定します; 2: GKまたは控えを返します]
#   引数: [position_y: 検証済みの0..11の配置Y]
#   戻り値: [String: FW・MF・DF・GK・SUBのいずれか]
# }
static func role(position_y: int) -> String:
	# この分類は配置の役割だけで、役割別の最低人数を要求しません。
	if position_y >= 1 and position_y <= 3: return "FW"
	if position_y >= 4 and position_y <= 7: return "MF"
	if position_y >= 8 and position_y <= 10: return "DF"
	return "GK" if position_y == 11 else "SUB"


# {
#   責務: [_normalize_player_stats: 正準能力値とタイプ既定値を、試合用の0..1の辞書へ変換します]
#   処理: [1: 基本既定値とタイプ補正を読みます; 2: 明示値・旧キー・既定値の順で能力を正規化します]
#   引数: [raw: 現行スケールの正準値; player_type: 解決済みのタイプ名]
#   戻り値: [Dictionary: 全能力キーと0..1の数値。明示値をタイプ既定値で上書きしません]
# }
static func _normalize_player_stats(raw: Dictionary, player_type: String) -> Dictionary:
	# 能力ごとに全行動項目を探し直さず、タイプの既定値を一度だけ組み立てます。
	var contract: Dictionary = TeamContract.values()
	var defaults: float = (contract["scale"] as Dictionary)["player_default"] as float
	var fallback_keys: Dictionary = contract["stat_fallbacks"] as Dictionary
	var style_defaults: Dictionary = _style_fallbacks(player_type)
	var result: Dictionary = {}
	for key: String in contract["stat_keys"] as Array:
		var fallback: float = style_defaults.get(key, defaults) as float
		result[key] = StatScale.normalize(raw.get(key, raw.get(fallback_keys[key], fallback)), fallback)
	return result


# {
#   責務: [_style_fallbacks: タイプの行動傾向を現行スケールの能力既定値へ写します]
#   処理: [1: 行動名と対応能力・タイプ比率を読みます; 2: 比率を現行範囲へ換算します]
#   引数: [player_type: 導出契約に存在するタイプ名]
#   戻り値: [Dictionary: 行動系能力ごとの既定値。同じ能力への複数対応は従来どおり最後を使います]
# }
static func _style_fallbacks(player_type: String) -> Dictionary:
	# 契約や能力範囲を恒久キャッシュせず、同じ正本の現在値で毎回計算します。
	var contract: Dictionary = TeamContract.values()
	var style: Dictionary = contract["style_fields"] as Dictionary
	var preferences: Dictionary = (contract["type_preferences"] as Dictionary)[player_type] as Dictionary
	var limits: Array[float] = StatScale.current_bounds()
	var result: Dictionary = {}
	for behavior: String in style:
		result[style[behavior]] = limits[0] + (preferences[behavior] as float) * (limits[1] - limits[0])
	return result


# {
#   責務: [_resolve_player_type: 別名と配置の既定値から、認識済みプレイヤータイプを決めます]
#   処理: [1: 指定値を別名表で解決します; 2: 未指定・不明なら配置に合う既定タイプを使います]
#   引数: [value: タイプの入力値; position_role: 配置から得た役割]
#   戻り値: [String: 導出契約にあるタイプ名。控えなどの既定はオールラウンドです]
# }
static func _resolve_player_type(value: Variant, position_role: String) -> String:
	# タイプの認識と別名解決だけを行い、行動AIや発動率は扱いません。
	var contract: Dictionary = TeamContract.values()
	var label: String = JsonValue.text(value).strip_edges() if value else ""
	label = (contract["type_aliases"] as Dictionary).get(label, label) as String
	if label in (contract["player_types"] as Array):
		return label
	return {"GK": "バックアップ", "DF": "スイーパー", "MF": "オールラウンド", "FW": "ストライカー"}.get(position_role, "オールラウンド") as String


# {
#   責務: [_normalize_skills: 認識済みスキル名を重複なく整列します]
#   処理: [1: 配列以外は空にします; 2: 別名を解決し認識済みだけを追加します; 3: 並べ替えて返します]
#   引数: [value: スキル一覧の入力値]
#   戻り値: [PackedStringArray: 新しい認識済み一覧。未知項目はraw側に保持されます]
# }
static func _normalize_skills(value: Variant) -> PackedStringArray:
	# 元のスキル配列は編集せず、AIに渡す一覧だけを別に作ります。
	var result: PackedStringArray = []
	if not value is Array:
		return result
	var aliases: Dictionary = TeamContract.values()["skill_aliases"] as Dictionary
	for item: Variant in value as Array:
		var label: String = JsonValue.text(item).strip_edges()
		label = aliases.get(label, label) as String
		if label in (TeamContract.values()["skills"] as Array) and not label in result:
			result.append(label)
	result.sort()
	return result


# {
#   責務: [_normalize_color: 6桁の色表記をRGBの整数列へ変換します]
#   処理: [1: 前後空白と先頭#を除きます; 2: 16進数ならRGBへ変換し、それ以外は契約の既定色を使います]
#   引数: [value: チームカラーの入力値]
#   戻り値: [Array[int]: 新しいRGB値。各要素は0..255です]
# }
static func _normalize_color(value: Variant) -> Array[int]:
	# 色の判定や既定色は読込境界で揃え、描画側へ不正な表記を渡しません。
	var result: Array[int] = []
	var text: String = (value as String).strip_edges() if value is String else ""
	while text.begins_with("#"):
		text = text.substr(1)
	if RegEx.create_from_string("^[0-9a-fA-F]{6}$").search(text) != null:
		for offset: int in [0, 2, 4]:
			result.append(text.substr(offset, 2).hex_to_int())
	else:
		for channel: Variant in TeamContract.values()["default_color"] as Array:
			result.append(channel as int)
	return result
