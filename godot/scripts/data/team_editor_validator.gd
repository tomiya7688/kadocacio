# {
#   責務: [TeamEditorValidator: 編集画面のチームJSONを、Python参照のvalidate_payloadと同じ順序・文言で検査します。試合用の読込検証とは別規則です]
#   フィールド: []
# }
class_name TeamEditorValidator
extends RefCounted


# {
#   責務: [validate_payload: 編集中のチーム全体を検査し、問題の一覧を返します]
#   処理: [1: 最上位・チーム情報・選手一覧の型を確認します; 2: 項目・数値範囲・重複・配置・スキルを選手順に検査します; 3: 先発人数とGKの有無を最後に検査します]
#   引数: [payload: 正規化済みまたは未正規化のチームJSON。読み取り専用で、変更しません]
#   戻り値: [Array[TeamEditorIssue]: Python参照と同じ順序の問題一覧。問題がなければ空配列です]
# }
static func validate_payload(payload: Variant) -> Array[TeamEditorIssue]:
	# 検査は入力を書き換えず、問題の発生順だけで結果の順序を決めます。
	var issues: Array[TeamEditorIssue] = []
	if not payload is Dictionary:
		issues.append(TeamEditorIssue.new("JSON", "最上位がオブジェクトではありません"))
		return issues
	var data: Dictionary = payload as Dictionary
	var contract: Dictionary = TeamEditorContract.values()
	var scale: Dictionary = (TeamContract.values()["scale"] as Dictionary)["current"] as Dictionary
	var minimum: float = TeamEditorNumber.as_float(scale["最小"])
	var maximum: float = TeamEditorNumber.as_float(scale["最大"])
	var info: Dictionary = {}
	var info_value: Variant = data.get("チーム情報")
	if not info_value is Dictionary:
		issues.append(TeamEditorIssue.new("チーム情報", "オブジェクトが必要です"))
	else:
		info = info_value as Dictionary
	_validate_team_info(info, issues, minimum, maximum)
	var players_value: Variant = data.get("選手一覧")
	if not players_value is Array:
		issues.append(TeamEditorIssue.new("選手一覧", "配列が必要です"))
		return issues
	_validate_players(players_value as Array, contract, issues, minimum, maximum)
	return issues


# {
#   責務: [_validate_team_info: チーム情報の必須項目と値の範囲を、Python参照の順序で検査します]
#   処理: [1: 必須項目を並べて欠落を調べます; 2: 名前・戦術・色・ユニフォーム・ゾーン・忠実さ・監督能力を順に検査します]
#   引数: [info: チーム情報（欠落時は空辞書）; issues: 追加先の問題一覧; minimum: 能力の最小値; maximum: 能力の最大値]
#   戻り値: [void: issuesへ問題を追加します]
# }
static func _validate_team_info(info: Dictionary, issues: Array[TeamEditorIssue], minimum: float, maximum: float) -> void:
	# 必須項目の順序は契約の team_fields（Python側の TEAM_FIELDS）に従います。
	var contract: Dictionary = TeamEditorContract.values()
	for key: String in contract["team_fields"] as Array:
		if not info.has(key):
			issues.append(TeamEditorIssue.new("チーム情報." + key, "必要なキーがありません"))
	if info.has("チーム名") and TeamEditorNumber.py_strip(TeamEditorNumber.py_text(info["チーム名"])).is_empty():
		issues.append(TeamEditorIssue.new("チーム情報.チーム名", "空欄にはできません"))
	if info.has("戦術") and not (TeamContract.values()["tactics"] as Dictionary).has(TeamEditorNumber.py_text(info["戦術"])):
		issues.append(TeamEditorIssue.new("チーム情報.戦術", "7種類の戦術から選んでください"))
	if info.has("チームカラー") and not _is_hex_color(info["チームカラー"]):
		issues.append(TeamEditorIssue.new("チーム情報.チームカラー", "#RRGGBB形式が必要です"))
	if info.has("ユニフォーム"):
		for message: String in validate_uniform(info["ユニフォーム"]):
			# Python参照と同じく、最初の「は」より前を場所名として使います。
			issues.append(TeamEditorIssue.new("チーム情報.ユニフォーム." + message.get_slice("は", 0), message))
	var near: Variant = TeamEditorNumber.optional_number(info.get("ゾーン手前"))
	var far: Variant = TeamEditorNumber.optional_number(info.get("ゾーン奥"))
	if info.has("ゾーン手前") and (near == null or not (1.0 <= TeamEditorNumber.as_float(near) and TeamEditorNumber.as_float(near) <= 10.0)):
		issues.append(TeamEditorIssue.new("チーム情報.ゾーン手前", "1〜10で指定してください"))
	if info.has("ゾーン奥") and (far == null or not (1.0 <= TeamEditorNumber.as_float(far) and TeamEditorNumber.as_float(far) <= 10.0)):
		issues.append(TeamEditorIssue.new("チーム情報.ゾーン奥", "1〜10で指定してください"))
	if near != null and far != null and TeamEditorNumber.as_float(near) > TeamEditorNumber.as_float(far):
		issues.append(TeamEditorIssue.new("チーム情報.ゾーン", "手前は奥以下にしてください"))
	var discipline: Variant = TeamEditorNumber.optional_number(info.get("戦術への忠実さ"))
	if info.has("戦術への忠実さ") and (discipline == null or not (0.0 <= TeamEditorNumber.as_float(discipline) and TeamEditorNumber.as_float(discipline) <= 100.0)):
		issues.append(TeamEditorIssue.new("チーム情報.戦術への忠実さ", "0〜100で指定してください"))
	var range_message: String = _range_message(minimum, maximum)
	for key: String in ["戦術変更への積極性", "選手交代への積極性", "インテリジェンス"]:
		var value: Variant = TeamEditorNumber.optional_number(info.get(key))
		if info.has(key) and (value == null or not (minimum <= TeamEditorNumber.as_float(value) and TeamEditorNumber.as_float(value) <= maximum)):
			issues.append(TeamEditorIssue.new("チーム情報." + key, range_message))


# {
#   責務: [_validate_players: 選手一覧を先頭から順に検査し、先発人数とGKの有無で締めます]
#   処理: [1: 選手ごとに必須項目・ID・背番号・タイプ・能力・配置・スキルを検査します; 2: 全体の先発数とGKを検査します]
#   引数: [players: 選手一覧; contract: 編集契約; issues: 追加先の問題一覧; minimum: 能力の最小値; maximum: 能力の最大値]
#   戻り値: [void: issuesへ問題を追加します]
# }
static func _validate_players(players: Array, contract: Dictionary, issues: Array[TeamEditorIssue], minimum: float, maximum: float) -> void:
	# 重複判定の集合は、Python参照と同じく検査した値だけを登録します。
	var ids: Dictionary = {}
	var numbers: Dictionary = {}
	var active_cells: Dictionary = {}
	var starters: int = 0
	var keepers: int = 0
	var range_message: String = _range_message(minimum, maximum)
	var skills_catalog: Array = TeamContract.values()["skills"] as Array
	for index: int in players.size():
		var prefix: String = "選手%d" % (index + 1)
		var player_value: Variant = players[index]
		if not player_value is Dictionary:
			issues.append(TeamEditorIssue.new(prefix, "オブジェクトが必要です"))
			continue
		var player: Dictionary = player_value as Dictionary
		for key: String in contract["player_required_fields"] as Array:
			if not player.has(key):
				issues.append(TeamEditorIssue.new(prefix + "." + key, "必要なキーがありません"))
		var player_id: String = TeamEditorNumber.py_strip(TeamEditorNumber.py_text(player.get("選手ID", "")))
		if player.has("選手ID"):
			if player_id.is_empty():
				issues.append(TeamEditorIssue.new(prefix + ".選手ID", "空欄にはできません"))
			elif ids.has(player_id):
				issues.append(TeamEditorIssue.new(prefix + ".選手ID", "重複しています"))
			ids[player_id] = true
		if player.has("名前") and TeamEditorNumber.py_strip(TeamEditorNumber.py_text(player["名前"])).is_empty():
			issues.append(TeamEditorIssue.new(prefix + ".名前", "空欄にはできません"))
		var jersey: Variant = TeamEditorNumber.optional_number(player.get("背番号"))
		if player.has("背番号"):
			if jersey == null or not (1.0 <= TeamEditorNumber.as_float(jersey) and TeamEditorNumber.as_float(jersey) <= 999.0) or TeamEditorNumber.as_int(jersey) != TeamEditorNumber.as_float(jersey):
				issues.append(TeamEditorIssue.new(prefix + ".背番号", "1〜999の整数が必要です"))
			elif numbers.has(TeamEditorNumber.as_int(jersey)):
				issues.append(TeamEditorIssue.new(prefix + ".背番号", "重複しています"))
			else:
				numbers[TeamEditorNumber.as_int(jersey)] = true
		if player.has("プレイヤータイプ") and not (contract_player_types()).has(player["プレイヤータイプ"]):
			issues.append(TeamEditorIssue.new(prefix + ".プレイヤータイプ", "一覧から選んでください"))
		for key: String in contract["stat_fields"] as Array:
			if not player.has(key):
				continue
			var stat: Variant = TeamEditorNumber.optional_number(player[key])
			if stat == null or not (minimum <= TeamEditorNumber.as_float(stat) and TeamEditorNumber.as_float(stat) <= maximum):
				issues.append(TeamEditorIssue.new(prefix + "." + key, range_message))
		var discipline: Variant = TeamEditorNumber.optional_number(player.get("戦術への忠実さ"))
		if player.has("戦術への忠実さ") and (discipline == null or not (0.0 <= TeamEditorNumber.as_float(discipline) and TeamEditorNumber.as_float(discipline) <= 100.0)):
			issues.append(TeamEditorIssue.new(prefix + ".戦術への忠実さ", "0〜100で指定してください"))
		var x: Variant = TeamEditorNumber.optional_number(player.get("ポジションX"))
		var y: Variant = TeamEditorNumber.optional_number(player.get("ポジションY"))
		var has_x: bool = player.has("ポジションX")
		var has_y: bool = player.has("ポジションY")
		var valid_x: bool = _is_grid_value(x, 0, 15)
		var valid_y: bool = _is_grid_value(y, 0, 11)
		if has_x and not valid_x:
			issues.append(TeamEditorIssue.new(prefix + ".ポジションX", "0〜15の整数が必要です"))
		if has_y and not valid_y:
			issues.append(TeamEditorIssue.new(prefix + ".ポジションY", "0〜11の整数が必要です"))
		if valid_y and TeamEditorNumber.as_int(y) != 0:
			starters += 1
			if TeamEditorNumber.as_int(y) == 11:
				keepers += 1
			elif valid_x and not (1 <= TeamEditorNumber.as_int(x) and TeamEditorNumber.as_int(x) <= 15):
				issues.append(TeamEditorIssue.new(prefix + ".ポジションX", "先発は1〜15が必要です"))
			if valid_x:
				var cell: Vector2i = Vector2i(TeamEditorNumber.as_int(x), TeamEditorNumber.as_int(y))
				if TeamEditorNumber.as_int(y) != 11 and active_cells.has(cell):
					issues.append(TeamEditorIssue.new(prefix + ".配置", "同じマスに別の選手がいます"))
				active_cells[cell] = true
		var skills: Variant = player.get("スキル")
		if player.has("スキル") and not skills is Array:
			issues.append(TeamEditorIssue.new(prefix + ".スキル", "配列が必要です"))
		elif skills is Array:
			var unknown: Array[String] = []
			for skill: Variant in skills as Array:
				if not skills_catalog.has(skill):
					unknown.append(TeamEditorNumber.py_text(skill))
			if not unknown.is_empty():
				var shown: PackedStringArray = PackedStringArray(unknown.slice(0, 3))
				issues.append(TeamEditorIssue.new(prefix + ".スキル", "未登録: " + ", ".join(shown)))
	if not (7 <= starters and starters <= 11):
		issues.append(TeamEditorIssue.new("フォーメーション", "先発は7〜11人必要です（現在" + str(starters) + "人）"))
	if keepers < 1:
		issues.append(TeamEditorIssue.new("フォーメーション", "GKは1人以上必要です"))


# {
#   責務: [validate_uniform: ユニフォームのパーツ形状と画素の有効性を、Python参照と同じ文言で検査します]
#   処理: [1: 形式とパーツの型を確認します; 2: 契約のパーツ順に行数・列数を検査します; 3: 画素の色トークンと16進色を検査します]
#   引数: [value: ユニフォーム全体または未正規化の入力。読み取り専用で、変更しません]
#   戻り値: [Array[String]: 問題の説明を発生順に並べた配列。問題がなければ空配列です]
# }
static func validate_uniform(value: Variant) -> Array[String]:
	# 形状の不正は同じ文言で一度だけ報告し、そのパーツの画素検査は行いません。
	var messages: Array[String] = []
	if not value is Dictionary:
		messages.append("オブジェクトが必要です")
		return messages
	var parts_value: Variant = (value as Dictionary).get("パーツ")
	if not parts_value is Dictionary:
		messages.append("パーツが必要です")
		return messages
	var parts: Dictionary = parts_value as Dictionary
	var sizes: Dictionary = (TeamContract.values()["uniform"] as Dictionary)["parts"] as Dictionary
	for part: String in sizes:
		var size: Array = sizes[part] as Array
		var width: int = TeamEditorNumber.as_int(size[0])
		var height: int = TeamEditorNumber.as_int(size[1])
		var shape_message: String = part + "は" + str(width) + "×" + str(height) + "で指定してください"
		var rows: Variant = parts.get(part)
		if not rows is Array or (rows as Array).size() != height:
			messages.append(shape_message)
			continue
		var shape_ok: bool = true
		for row: Variant in rows as Array:
			if not row is Array or (row as Array).size() != width:
				shape_ok = false
		if not shape_ok:
			messages.append(shape_message)
			continue
		var invalid: bool = false
		for row: Variant in rows as Array:
			for cell: Variant in row as Array:
				if not _is_uniform_cell(cell):
					invalid = true
		if invalid:
			messages.append(part + "に無効な色があります")
	return messages


# {
#   責務: [_range_message: 能力の範囲を示す文言を、Python参照の整数表記で作ります]
#   処理: [1: 最小値と最大値を整数へ切り捨てます; 2: 「〜」と「で指定してください」で結びます]
#   引数: [minimum: 能力の最小値; maximum: 能力の最大値]
#   戻り値: [String: 例「0〜5500で指定してください」]
# }
static func _range_message(minimum: float, maximum: float) -> String:
	# 範囲文言は整数の表記だけを使い、小数の範囲は想定しません。
	return str(TeamEditorNumber.as_int(minimum)) + "〜" + str(TeamEditorNumber.as_int(maximum)) + "で指定してください"


# {
#   責務: [contract_player_types: 契約に登録されたプレイヤータイプ一覧を取り出します]
#   処理: [1: 試合用契約の player_types を読みます]
#   引数: []
#   戻り値: [Array: 読み取り専用の契約配列]
# }
static func contract_player_types() -> Array:
	# 試合用の契約を正本として、編集画面だけの一覧を作りません。
	return TeamContract.values()["player_types"] as Array


# {
#   責務: [is_hex_color: チームカラーの表記が#RRGGBBの完全一致かを、外部の整形・修復から判定します]
#   処理: [1: 判定を内部の正規表現へ委ねます]
#   引数: [value: チームカラーの入力値]
#   戻り値: [bool: 完全一致ならtrue]
# }
static func is_hex_color(value: Variant) -> bool:
	return _is_hex_color(value)


# {
#   責務: [_is_hex_color: 値がPython参照と同じく#RRGGBBの完全一致かを判定します]
#   処理: [1: 偽値は空文字として扱います; 2: 文字列表記を末尾改行を含まない正規表現で照合します]
#   引数: [value: チームカラーの入力値]
#   戻り値: [bool: 完全一致ならtrue]
# }
static func _is_hex_color(value: Variant) -> bool:
	# 末尾の改行をPCREの$で許さないよう、\z の完全一致を使います。
	var text: String = TeamEditorNumber.py_text(value) if TeamEditorNumber.truthy(value) else ""
	return RegEx.create_from_string("\\A#[0-9A-Fa-f]{6}\\z").search(text) != null


# {
#   責務: [_is_grid_value: 配置座標が指定範囲の整数かを、Python参照と同じ順で判定します]
#   処理: [1: null・非有限を除外します; 2: 範囲を先に確認して整数化の溢れを避けます; 3: 整数であることを確かめます]
#   引数: [value: optional_numberで得た値またはnull; lowest: 下限; highest: 上限]
#   戻り値: [bool: 範囲内の整数ならtrue]
# }
static func _is_grid_value(value: Variant, lowest: int, highest: int) -> bool:
	# 範囲外の大きな実数を整数へ変換しないため、先に範囲を確かめます。
	if value == null:
		return false
	var number: float = TeamEditorNumber.as_float(value)
	return lowest <= number and number <= highest and TeamEditorNumber.as_int(number) == number


# {
#   責務: [_is_uniform_cell: ユニフォーム画素が色トークンまたは#RRGGBBかを判定します]
#   処理: [1: 値を文字列にします; 2: 大文字のP・Sか、16進色の完全一致かを確かめます]
#   引数: [cell: 画素の値]
#   戻り値: [bool: 有効な画素ならtrue]
# }
static func _is_uniform_cell(cell: Variant) -> bool:
	# 色トークンは大文字化して判定し、16進色は元の文字列で完全一致させます。
	var text: String = TeamEditorNumber.py_text(cell)
	if text.to_upper() == "P" or text.to_upper() == "S":
		return true
	return RegEx.create_from_string("\\A#[0-9A-Fa-f]{6}\\z").search(text) != null
