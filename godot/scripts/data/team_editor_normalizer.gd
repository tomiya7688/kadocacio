# {
#   責務: [TeamEditorNormalizer: 編集画面に読み込んだチームJSONを、Python参照のnormalize_editor_payloadと同じ規則で整えます。入力は書き換えません]
#   フィールド: []
# }
class_name TeamEditorNormalizer
extends RefCounted


# {
#   責務: [normalize_payload: 別名・旧尺度・旧スキル名・ユニフォームを現行の表記へ整えた新しいチームJSONを返します]
#   処理: [1: 入力がオブジェクトでなければ空の既定形を返します; 2: 元の能力尺度を判定し入力を複製します; 3: 情報・選手・監督・チューナーの能力を現行尺度へ換算します; 4: 尺度メタデータを付けます]
#   引数: [payload: 読み込んだチームJSON。辞書以外や未知のキーも含めて受け取り、変更しません]
#   戻り値: [Dictionary: 整えた新しい辞書。未知のキーは残し、元の入力と内部を共有しません]
# }
static func normalize_payload(payload: Variant) -> Dictionary:
	# 非辞書の入力は、Python参照と同じ空の既定形で返します。
	if not payload is Dictionary:
		return {"選手一覧": [], "チーム情報": {}}
	var source: Dictionary = payload as Dictionary
	var bounds: Array[float] = _source_bounds(source)
	var normalized: Dictionary = source.duplicate(true)
	var info_value: Variant = normalized.get("チーム情報")
	normalized["チーム情報"] = info_value if info_value is Dictionary else {}
	var info: Dictionary = normalized["チーム情報"] as Dictionary
	if info.has("ユニフォーム"):
		# 寸法と色の規則は既存のユニフォーム正規化を使い、同じ規則を二重に持ちません。
		info["ユニフォーム"] = UniformDecoder.normalize(info["ユニフォーム"])
	if not info.has("チーム紹介"):
		for alias: String in ["チーム説明", "description", "teamDescription"]:
			if info.has(alias):
				info["チーム紹介"] = TeamEditorNumber.py_text(info.get(alias, ""))
				break
	_normalize_players(normalized, bounds)
	_normalize_manager(info, bounds)
	var tuner_value: Variant = normalized.get("チームチューナー")
	if tuner_value is Dictionary:
		var targets_value: Variant = (tuner_value as Dictionary).get("基準値ステータス")
		if targets_value is Dictionary:
			var targets: Dictionary = targets_value as Dictionary
			var default_stat: float = TeamEditorNumber.as_float((TeamContract.values()["scale"] as Dictionary)["player_default"])
			for key: Variant in targets.keys():
				targets[key] = str(_remap_stat(targets[key], bounds, default_stat))
	normalized[_metadata_key()] = _current_metadata()
	return normalized


# {
#   責務: [_normalize_players: 選手一覧を別名解決・スキル整列・能力換算して、正規化済みの一覧へ置き換えます]
#   処理: [1: 各選手をキー別名の規則で複製します; 2: スキル名を整え重複を除きます; 3: 能力キーを現行尺度の文字列へ換算します]
#   引数: [normalized: 複製済みのチーム辞書（書き換え対象）; bounds: 元の能力尺度の最小値と最大値]
#   戻り値: [void: normalizedの選手一覧を直接置き換えます]
# }
static func _normalize_players(normalized: Dictionary, bounds: Array[float]) -> void:
	# 一覧でない値は空の一覧として扱い、欠落や型違いで例外を出しません。
	var players_value: Variant = normalized.get("選手一覧")
	var players: Array = []
	if players_value is Array:
		for player: Variant in players_value as Array:
			players.append(_canonicalize_player(player))
	normalized["選手一覧"] = players
	var stat_fields: Array = TeamEditorContract.values()["stat_fields"] as Array
	for player_value: Variant in players:
		var player: Dictionary = player_value as Dictionary
		var skills: Variant = player.get("スキル")
		if skills is Array:
			player["スキル"] = _unique_skills(skills as Array)
		for field: String in stat_fields:
			if player.has(field):
				player[field] = str(_remap_stat(player[field], bounds, null))


# {
#   責務: [_normalize_manager: 監督の三つの能力を、現行尺度の既定値を使って文字列の整数へ換算します]
#   処理: [1: 戦術変更・選手交代・インテリジェンスの順に存在するキーを換算します]
#   引数: [info: チーム情報の辞書（書き換え対象）; bounds: 元の能力尺度の最小値と最大値]
#   戻り値: [void: infoの該当キーを直接置き換えます]
# }
static func _normalize_manager(info: Dictionary, bounds: Array[float]) -> void:
	# 既定値は契約の監督既定値を使い、Pythonの定数をGDScriptへ書き写しません。
	var scale: Dictionary = (TeamContract.values()["scale"] as Dictionary)
	var activity: float = TeamEditorNumber.as_float(scale["manager_activity_default"])
	var intelligence: float = TeamEditorNumber.as_float(scale["manager_intelligence_default"])
	for pair: Array in [["戦術変更への積極性", activity], ["選手交代への積極性", activity], ["インテリジェンス", intelligence]]:
		var key: String = pair[0]
		if info.has(key):
			info[key] = str(_remap_stat(info[key], bounds, pair[1]))


# {
#   責務: [_canonicalize_player: 選手の日本語キーを別名表から補い、元のキーも残した複製を返します]
#   処理: [1: 非辞書は空辞書にします; 2: 各正準キーについて、日本語キーがなければ正準キーか別名の値を複製して入れます]
#   引数: [raw: 読み込んだ選手の値]
#   戻り値: [Dictionary: 入力と内部を共有しない選手辞書]
# }
static func _canonicalize_player(raw: Variant) -> Dictionary:
	# 日本語キーを優先し、既存の正準キーと未知のキーは削除しません。
	if not raw is Dictionary:
		return {}
	var player: Dictionary = (raw as Dictionary).duplicate(true)
	var aliases: Dictionary = TeamContract.values()["player_aliases"] as Dictionary
	for canonical: String in aliases:
		var names: Array = aliases[canonical] as Array
		var japanese: String = names[0]
		if player.has(japanese):
			continue
		if player.has(canonical):
			player[japanese] = _copy_value(player[canonical])
			continue
		for index: int in range(1, names.size()):
			var alias: String = names[index]
			if player.has(alias):
				player[japanese] = _copy_value(player[alias])
				break
	return player


# {
#   責務: [_unique_skills: スキル名の別名を解決し、出現順のまま重複を除いた一覧を作ります]
#   処理: [1: 各項目を文字列化して前後の空白を除きます; 2: 旧スキル名の別名を解決します; 3: まだ無い名前だけを順に追加します]
#   引数: [skills: 元のスキル配列]
#   戻り値: [Array[String]: 新しい配列。未登録の名前も残します]
# }
static func _unique_skills(skills: Array) -> Array[String]:
	# 並べ替えはせず、入力の順序を保ったまま重複だけを除きます。
	var aliases: Dictionary = TeamContract.values()["skill_aliases"] as Dictionary
	var result: Array[String] = []
	for skill: Variant in skills:
		var name: String = TeamEditorNumber.py_strip(TeamEditorNumber.py_text(skill))
		name = str(aliases.get(name, name))
		if not result.has(name):
			result.append(name)
	return result


# {
#   責務: [_source_bounds: 元のチームJSONが持つ能力尺度を読み、無効な場合は旧尺度を返します]
#   処理: [1: 尺度メタデータが辞書かを確認します; 2: 最小と最大を実数として読みます; 3: 非有限か逆転なら旧尺度に戻します]
#   引数: [payload: 元のチームJSON]
#   戻り値: [Array[float]: 最小値と最大値の二要素配列]
# }
static func _source_bounds(payload: Dictionary) -> Array[float]:
	# 尺度の既定値は契約から読み、旧チームの互換範囲も契約の値を使います。
	var scale: Dictionary = TeamContract.values()["scale"] as Dictionary
	var legacy: Array[float] = [TeamEditorNumber.as_float(scale["legacy_min"]), TeamEditorNumber.as_float(scale["legacy_max"])]
	var metadata: Variant = payload.get(str(scale["metadata_key"]))
	if not metadata is Dictionary:
		return legacy
	var current: Dictionary = scale["current"] as Dictionary
	var meta: Dictionary = metadata as Dictionary
	# 文字列や下線入りの数値はPythonのfloat()と同じ規則でTeamEditorNumberが解釈し、検証はStatScaleに任せます。
	var minimum: float = TeamEditorNumber.to_number(meta.get("最小", current["最小"]))
	var maximum: float = TeamEditorNumber.to_number(meta.get("最大", current["最大"]))
	return StatScale.bounds_from_numbers(minimum, maximum)


# {
#   責務: [_remap_stat: 元の尺度での能力値を、同じ強さを保って現行尺度の整数へ換算します]
#   処理: [1: 数値でない値や非有限値は既定値（なければ元の最小値）にします; 2: 元の範囲で0..1の比率を求めます; 3: 現行尺度へ写して偶数丸めします]
#   引数: [value: 換算前の能力値; bounds: 元の尺度の最小値と最大値; default_value: 不正値の既定値。nullなら元の最小値]
#   戻り値: [int: 現行尺度の整数。Python参照のround()と同じ偶数丸め]
# }
static func _remap_stat(value: Variant, bounds: Array[float], default_value: Variant) -> int:
	# 既定値が範囲外でも、Python参照と同じく先に範囲内へ制限してから比率を求めます。
	var fallback: float = bounds[0] if default_value == null else TeamEditorNumber.as_float(default_value)
	# 換算式は StatScale.remap_number に一本化し、ここでは既定値の選択と数値化だけを行います。
	return StatScale.remap_number(TeamEditorNumber.to_number(value), bounds, fallback)


# {
#   責務: [_current_metadata: 現行の能力尺度メタデータを、出力用の新しい辞書として返します]
#   処理: [1: 契約の現行尺度を複製します]
#   引数: []
#   戻り値: [Dictionary: バージョン・最小・最大を持つ新しい辞書]
# }
# {
#   責務: [current_metadata: 現行の能力尺度のメタデータを、保存用の複製として返します]
#   処理: [1: 内部の尺度メタデータを複製します]
#   引数: []
#   戻り値: [Dictionary: 現行尺度の最小・最大などを持つ新しい辞書]
# }
static func current_metadata() -> Dictionary:
	return _current_metadata()


# {
#   責務: [metadata_key: チームJSONで尺度メタデータを置くキー名を返します]
#   処理: [1: 契約のキー名を返します]
#   引数: []
#   戻り値: [String: 尺度メタデータのキー名]
# }
static func metadata_key() -> String:
	return _metadata_key()


# {
#   責務: [_current_metadata: 現行の能力尺度のメタデータを、保存用の複製として返します]
#   処理: [1: 契約の現行尺度を複製します]
#   引数: []
#   戻り値: [Dictionary: 現行尺度の辞書]
# }
static func _current_metadata() -> Dictionary:
	# 契約内の共有辞書を出力へ渡さないよう、複製して返します。
	return ((TeamContract.values()["scale"] as Dictionary)["current"] as Dictionary).duplicate(true)


# {
#   責務: [_metadata_key: 能力尺度メタデータのキー名を契約から返します]
#   処理: [1: 契約の metadata_key を文字列で読みます]
#   引数: []
#   戻り値: [String: 能力値スケールのキー名]
# }
static func _metadata_key() -> String:
	# キー名を文字列の直書きにせず、契約の値を使います。
	return str((TeamContract.values()["scale"] as Dictionary)["metadata_key"])


# {
#   責務: [_copy_value: 別名から補う値を、コンテナなら複製して共有を断ちます]
#   処理: [1: 辞書と配列は深く複製します; 2: それ以外はそのまま返します]
#   引数: [value: 複製する値]
#   戻り値: [Variant: 独立した値]
# }
static func _copy_value(value: Variant) -> Variant:
	# 元の入力の内部配列を編集結果と共有しないための最小限の処理です。
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value
