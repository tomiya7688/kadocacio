# {
#   責務: [TeamPayloadValidator: チームJSONの構造・配置・戦術・IDを検証し、入力を変更せず順序付きの診断を作ります。モデル変換やI/Oは行いません]
#   フィールド: []
# }
class_name TeamPayloadValidator
extends RefCounted


# {
#   責務: [validate: 安全に扱える入力の範囲で、各検証を既存の診断順に実行します]
#   処理: [1: 最上位と選手一覧の型を確認します; 2: 選手と編成を検査します; 3: チーム情報が辞書なら戦術・ゾーン・IDを検査します]
#   引数: [payload: 未検証のJSON値; source: 診断に付ける入力の出所名]
#   戻り値: [Array[TeamDataDiagnostic]: 新しい診断一覧。空なら変換可能。上位型の不正時は後続検証を行いません]
# }
static func validate(payload: Variant, source: String) -> Array[TeamDataDiagnostic]:
	# 型不正時の早期終了を保ち、検証前の型変換や後続の診断を避けます。
	var diagnostics: Array[TeamDataDiagnostic] = []
	if not _validate_payload_shape(payload, source, diagnostics):
		return diagnostics
	var data: Dictionary = payload as Dictionary
	_validate_roster(data.get("選手一覧", []) as Array, source, diagnostics)
	if not _validate_team_info(data.get("チーム情報", {}), source, diagnostics):
		return diagnostics
	_validate_team_id(data, source, diagnostics)
	return diagnostics


# {
#   責務: [_validate_payload_shape: 最上位と選手一覧を、下位の検査に渡せる形か確認します]
#   処理: [1: 最上位が辞書か確認します; 2: 選手一覧が配列か確認します]
#   引数: [payload: 未検証の入力; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [bool: 下位の配列走査を行えるならtrue。型不正は一件の診断を追加してfalse]
# }
static func _validate_payload_shape(payload: Variant, source: String, diagnostics: Array[TeamDataDiagnostic]) -> bool:
	# 最上位が不正なら、キーの参照自体を行いません。
	if not payload is Dictionary:
		diagnostics.append(TeamDataDiagnostic.new("payload_type", source, "$", "チームJSONはオブジェクトが必要です"))
		return false
	# 一覧が欠けた場合は空配列として編成検査へ進み、型不正とは区別します。
	if not (payload as Dictionary).get("選手一覧", []) is Array:
		diagnostics.append(TeamDataDiagnostic.new("players_type", source, "選手一覧", "配列が必要です"))
		return false
	return true


# {
#   責務: [_validate_roster: 選手一覧を一度だけ走査し、編成検査に必要な人数を集計します]
#   処理: [1: 元の順序で各選手を検査して先発・GKを集計します; 2: 編成条件の検査を呼びます]
#   引数: [rows: 配列であることを確認済みの選手一覧; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [void: 選手ごとの診断、先発人数、GK人数の順に問題を追加します]
# }
static func _validate_roster(rows: Array, source: String, diagnostics: Array[TeamDataDiagnostic]) -> void:
	# 項目の型不正では集計せず、解釈できた配置は範囲エラーがあっても既存どおり集計します。
	var starter_count: int = 0
	var keeper_count: int = 0
	for index: int in rows.size():
		var position_y: int = _validate_player_entry(rows[index], index, source, diagnostics)
		if position_y != 0:
			starter_count += 1
		if position_y == 11:
			keeper_count += 1
	_validate_formation(starter_count, keeper_count, source, diagnostics)


# {
#   責務: [_validate_player_entry: 一選手の型・配置・背番号を検査し、編成集計に使う配置値を返します]
#   処理: [1: 辞書と座標の整数形式を確認します; 2: 背番号と配置範囲を検査します; 3: 集計用のYを返します]
#   引数: [entry: 一選手の未検証値; index: 元一覧の0始まり位置; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [int: 形式を解釈できたPositionY。辞書・座標の型不正は0で集計を除外。範囲不正では元Yを返します]
# }
static func _validate_player_entry(entry: Variant, index: int, source: String, diagnostics: Array[TeamDataDiagnostic]) -> int:
	# 配置の整数変換が安全になるまで、背番号や範囲の検査へ進みません。
	var field: String = "選手一覧[%d]" % index
	if not entry is Dictionary:
		diagnostics.append(TeamDataDiagnostic.new("player_type", source, field, "選手はオブジェクトが必要です"))
		return 0
	var raw: Dictionary = TeamPayloadDecoder.canonical_keys(entry as Dictionary)
	if not JsonValue.integer_valid(raw.get("PositionX", 0)) or not JsonValue.integer_valid(raw.get("PositionY", 0)):
		diagnostics.append(TeamDataDiagnostic.new("position_type", source, field + ".ポジションX/Y", "整数が必要です"))
		return 0
	# 背番号不正は配置の集計を止めず、元の診断順を維持します。
	if not JsonValue.integer_valid(raw.get("JerseyNumber", index + 1)):
		diagnostics.append(TeamDataDiagnostic.new("number_type", source, field + ".背番号", "整数が必要です"))
	var position_y: int = JsonValue.integer(raw.get("PositionY", 0))
	var position_x: int = JsonValue.integer(raw.get("PositionX", 0))
	# GK・控えにはフィールド選手のX制限を適用しません。
	if position_y < 0 or position_y > 11 or (position_y >= 1 and position_y <= 10 and (position_x < 1 or position_x > 15)):
		diagnostics.append(TeamDataDiagnostic.new("position_range", source, field + ".ポジションX/Y", "控えY=0、GK Y=11、それ以外X=1..15/Y=1..10"))
	return position_y


# {
#   責務: [_validate_formation: 先発人数とGK必須の編成条件を確認します]
#   処理: [1: 先発が7〜11人か確認します; 2: GKが一人以上か確認します]
#   引数: [starter_count: 集計済み先発人数; keeper_count: 集計済みGK人数; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [void: 条件不成立の診断を追加します。FW/MF/DFそれぞれの最低人数は要求しません]
# }
static func _validate_formation(starter_count: int, keeper_count: int, source: String, diagnostics: Array[TeamDataDiagnostic]) -> void:
	# 人数を優先して診断し、偏った編成を役割別人数で拒否しません。
	if starter_count < 7 or starter_count > 11:
		diagnostics.append(TeamDataDiagnostic.new("starter_count", source, "フォーメーション", "先発は7〜11人必要です: %d" % starter_count))
	if keeper_count < 1:
		diagnostics.append(TeamDataDiagnostic.new("goalkeeper_required", source, "フォーメーション", "GKは1人以上必要です"))


# {
#   責務: [_validate_team_info: チーム情報の型を確認し、戦術とゾーンの検査を順に呼びます]
#   処理: [1: 情報が辞書でなければ診断を追加します; 2: 辞書なら戦術とゾーンを検査します]
#   引数: [value: チーム情報の未検証値; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [bool: 情報の型が正しければtrue。型不正はfalseで、呼び出し元のID検査も停止します]
# }
static func _validate_team_info(value: Variant, source: String, diagnostics: Array[TeamDataDiagnostic]) -> bool:
	# 情報の型不正で終了する契約を保ち、後続で辞書のキーを参照しません。
	if not value is Dictionary:
		diagnostics.append(TeamDataDiagnostic.new("info_type", source, "チーム情報", "オブジェクトが必要です"))
		return false
	_validate_tactic(value as Dictionary, source, diagnostics)
	_validate_zone(value as Dictionary, source, diagnostics)
	return true


# {
#   責務: [_validate_tactic: 指定された戦術が導出契約に登録されているか確認します]
#   処理: [1: 戦術名を解釈します; 2: 契約にない戦術の診断を追加します]
#   引数: [info: 型確認済みのチーム情報; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [void: 戦術が未知なら診断を追加します。未指定はバランスです]
# }
static func _validate_tactic(info: Dictionary, source: String, diagnostics: Array[TeamDataDiagnostic]) -> void:
	# 対応戦術を複製せず、Pythonから導出した契約を参照します。
	var tactic: String = JsonValue.text(info.get("戦術", "バランス")).strip_edges()
	if not (TeamContract.values()["tactics"] as Dictionary).has(tactic):
		diagnostics.append(TeamDataDiagnostic.new("tactic_unknown", source, "チーム情報.戦術", "不明な戦術: " + tactic))


# {
#   責務: [_validate_zone: ゾーンの整数形式と、手前・奥の範囲関係を確認します]
#   処理: [1: 整数形式でなければ診断を追加して止めます; 2: 1 <= 手前 <= 奥 <= 10を検査します]
#   引数: [info: 型確認済みのチーム情報; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [void: 型または範囲の診断を追加します。未指定は手前3・奥7です]
# }
static func _validate_zone(info: Dictionary, source: String, diagnostics: Array[TeamDataDiagnostic]) -> void:
	# 型不正では範囲の診断を重ねず、整数変換もしません。
	if not JsonValue.integer_valid(info.get("ゾーン手前", 3)) or not JsonValue.integer_valid(info.get("ゾーン奥", 7)):
		diagnostics.append(TeamDataDiagnostic.new("zone_type", source, "チーム情報.ゾーン", "整数が必要です"))
		return
	# 自陣から敵陣へ増えるゾーンの順序を保ちます。
	var zone_near: int = JsonValue.integer(info.get("ゾーン手前", 3))
	var zone_far: int = JsonValue.integer(info.get("ゾーン奥", 7))
	if not (1 <= zone_near and zone_near <= zone_far and zone_far <= 10):
		diagnostics.append(TeamDataDiagnostic.new("zone_range", source, "チーム情報.ゾーン", "1 <= 手前 <= 奥 <= 10が必要です"))


# {
#   責務: [_validate_team_id: 明示された正式チームIDの書式を確認します]
#   処理: [1: IDを解釈します; 2: 空でないIDの接頭辞と許可文字を検査します]
#   引数: [data: 型確認済みのチーム入力; source: 出所名; diagnostics: 問題を追加する診断一覧]
#   戻り値: [void: 書式不正の診断を追加します。未指定の互換ID生成は変換側が担当します]
# }
static func _validate_team_id(data: Dictionary, source: String, diagnostics: Array[TeamDataDiagnostic]) -> void:
	# IDを持たない旧JSONはここで拒否せず、従来のsource由来IDを使えるようにします。
	var team_id: String = JsonValue.text(data.get("チームID", "")).strip_edges() if data.get("チームID") else ""
	if not team_id.is_empty() and RegEx.create_from_string("^team:[A-Za-z0-9._:-]+$").search(team_id) == null:
		diagnostics.append(TeamDataDiagnostic.new("team_id_invalid", source, "チームID", "team:で始まる英数字IDが必要です"))
