# {
#   責務: [LeagueSaveCodec: 移行済みのセーブ辞書とLeagueSeasonStateを、Python参照と同じ既定値・丸め・型の選別で相互変換します。ファイルには触れません]
#   フィールド: [SAVE_VERSION: 書き出すsave_version; KNOWN_KEYS: このクラスが扱う最上位キー。これ以外は持ち越します]
# }
class_name LeagueSaveCodec
extends RefCounted

const SAVE_VERSION: int = 3
const KNOWN_KEYS: Array[String] = [
	"format_version", "save_version", "save_name", "saved_at", "competition_template", "year", "day",
	"selected_leagues", "selected_tournaments", "fixtures", "watch_fixture_id", "last_results", "history",
	"league_memberships", "league_participations", "season_standings_snapshot", "promotion_events",
	"tournament_progress", "team_signature", "チームスナップショット", "schedule_version",
]


# {
#   責務: [normalize_numbers: JSONの整数値の実数を整数へ戻し、生成直後の状態と同じ型にします]
#   処理: [1: 辞書と配列は再帰して新しく作ります; 2: 整数値の実数は整数にします; 3: それ以外はそのまま返します]
#   引数: [value: 読み込んだJSONの値]
#   戻り値: [Variant: 元を共有しない同じ構造の値]
# }
static func normalize_numbers(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value as Dictionary:
			result[key] = normalize_numbers((value as Dictionary)[key])
		return result
	if value is Array:
		var items: Array = []
		for item: Variant in value as Array:
			items.append(normalize_numbers(item))
		return items
	# 2の53乗までは、実数と整数の往復で値が変わりません。
	if value is float and is_finite(value as float) and value == floorf(value as float) and absf(value as float) <= 9007199254740992.0:
		return int(value as float)
	return value


# {
#   責務: [decode: 移行済みのセーブ辞書から、新しい状態を組み立てます]
#   処理: [1: テンプレートを選びます（セーブに無ければ呼出し元の既定値）; 2: 年・日・版を検証して変換します; 3: 各一覧と辞書をPython参照と同じ規則で取り込みます; 4: 進行処理が落ちる形は失敗にします; 5: 未知の最上位キーを持ち越します]
#   引数: [payload: LeagueSaveFormat.migrateの結果; default_template: 既定のテンプレート辞書; fallback_save_name: save_nameが無い時の名前]
#   戻り値: [Dictionary: ok・state（失敗時null）・error]
# }
static func decode(payload: Dictionary, default_template: Dictionary, fallback_save_name: String) -> Dictionary:
	var data: Dictionary = normalize_numbers(payload) as Dictionary
	var state: LeagueSeasonState = LeagueSeasonState.new()
	apply_template(state, default_template)
	var competition: Variant = data.get("competition_template", {})
	if competition is Dictionary and (competition as Dictionary).get("リーグ一覧") is Array and not ((competition as Dictionary)["リーグ一覧"] as Array).is_empty():
		apply_template(state, competition as Dictionary)
	state.save_name = JsonValue.text(data.get("save_name", fallback_save_name))
	var year: Variant = data.get("year", 1)
	var day: Variant = data.get("day", 1)
	var version: Variant = data.get("schedule_version", 0)
	if not JsonValue.integer_valid(year) or not JsonValue.integer_valid(version) or not _number_valid(day):
		return _failure("year・day・schedule_versionを数値に変換できません")
	state.year = maxi(1, JsonValue.integer(year))
	state.day = int(JsonValue.python_clamp(JsonValue.number(day, 1.0), 1.0, float(LeagueSeasonProgress.YEAR_DAYS)))
	state.schedule_version = JsonValue.integer(version)
	for key: String in ["selected_leagues", "selected_tournaments"]:
		var names: Variant = data.get(key, [])
		if not (names is Array or names is Dictionary or names is String):
			return _failure("%sを一覧として読めません" % key)
		state.set(key, _name_set(names))
	state.fixtures = _dictionaries(data.get("fixtures", []))
	state.watch_fixture_id = JsonValue.text(data.get("watch_fixture_id", ""))
	state.last_results = _dictionaries(data.get("last_results", []))
	state.history = _dictionaries(data.get("history", []))
	state.league_memberships = _dictionary(data.get("league_memberships", {}))
	state.league_participations = _dictionary(data.get("league_participations", {}))
	state.season_standings_snapshot = _dictionary(data.get("season_standings_snapshot", {}))
	state.promotion_events = _dictionaries(data.get("promotion_events", []))
	state.tournament_progress = _dictionary(data.get("tournament_progress", {}))
	state.team_signature = _dictionary(data.get("team_signature", {}))
	state.team_snapshots = _dictionary(data.get("チームスナップショット", {}))
	var shape: String = _shape_error(state)
	if not shape.is_empty():
		return _failure(shape)
	# Python参照は未知のキーを捨てますが、情報を失わないよう持ち越して書き戻します。
	for key: Variant in data:
		if not KNOWN_KEYS.has(str(key)):
			state.extra_keys[key] = data[key]
	return {"ok": true, "state": state, "error": ""}


# {
#   責務: [apply_template: テンプレートの名前とリーグ・トーナメント定義を状態へ複製します]
#   処理: [1: IDと名前を文字列にします（無ければ標準の値）; 2: 定義を深く複製します]
#   引数: [state: 書き込む状態; template: competition_template形式の辞書]
#   戻り値: [void: 状態を更新します]
# }
static func apply_template(state: LeagueSeasonState, template: Dictionary) -> void:
	state.template_id = JsonValue.text(template.get("テンプレートID", "default"))
	state.template_name = JsonValue.text(template.get("テンプレート名", "標準テンプレート"))
	var leagues: Variant = template.get("リーグ一覧", [])
	var tournaments: Variant = template.get("トーナメント一覧", [])
	state.definitions = normalize_numbers(leagues if leagues is Array else []) as Array
	state.tournaments = normalize_numbers(tournaments if tournaments is Array else []) as Array


# {
#   責務: [encode: 状態を、Python参照と同じキー順のセーブ辞書へ変換します]
#   処理: [1: 現行形式の各キーを並べます; 2: 持ち越した未知のキーを末尾に加えます]
#   引数: [state: リーグ進行の状態; saved_at: 保存日時の文字列]
#   戻り値: [Dictionary: 書き出すセーブ辞書（状態の一覧と辞書は共有します）]
# }
static func encode(state: LeagueSeasonState, saved_at: String) -> Dictionary:
	var leagues: Array = state.selected_leagues.keys()
	var tournaments: Array = state.selected_tournaments.keys()
	leagues.sort()
	tournaments.sort()
	var payload: Dictionary = {
		"format_version": LeagueSaveFormat.CURRENT_VERSION,
		"save_version": SAVE_VERSION,
		"save_name": state.save_name,
		"saved_at": saved_at,
		"competition_template": {
			"テンプレートID": state.template_id, "テンプレート名": state.template_name,
			"リーグ一覧": state.definitions, "トーナメント一覧": state.tournaments,
		},
		"year": state.year,
		"day": state.day,
		"selected_leagues": leagues,
		"selected_tournaments": tournaments,
		"fixtures": state.fixtures,
		"watch_fixture_id": state.watch_fixture_id,
		"last_results": state.last_results,
		"history": state.history,
		"league_memberships": state.league_memberships,
		"league_participations": state.league_participations,
		"season_standings_snapshot": state.season_standings_snapshot,
		"promotion_events": state.promotion_events,
		"tournament_progress": state.tournament_progress,
		"team_signature": state.team_signature,
		"チームスナップショット": state.team_snapshots,
		"schedule_version": state.schedule_version,
	}
	payload.merge(state.extra_keys)
	return payload


# {
#   責務: [_number_valid: Pythonのfloat変換が受け付ける値かを判定します]
#   処理: [1: 真偽値と数値は受け付けます; 2: 文字列は数値表記か非有限値の表記だけを受け付けます]
#   引数: [value: 変換する値]
#   戻り値: [bool: 変換できるならtrue]
# }
static func _number_valid(value: Variant) -> bool:
	if value is bool or value is int or value is float:
		return true
	if not value is String:
		return false
	var text: String = (value as String).strip_edges().to_lower()
	return text.is_valid_float() or text.trim_prefix("+").trim_prefix("-") in ["nan", "inf", "infinity"]


# {
#   責務: [_name_set: 選択名の一覧を、名前から真への集合にします]
#   処理: [1: 文字列は1文字ずつ、辞書はキー、配列は要素を使います（Pythonの反復と同じ）]
#   引数: [value: 配列・辞書・文字列]
#   戻り値: [Dictionary: 名前からtrueへの辞書]
# }
static func _name_set(value: Variant) -> Dictionary:
	var items: Array = []
	if value is Dictionary:
		items = (value as Dictionary).keys()
	elif value is String:
		items = Array((value as String).split("", false))
	else:
		items = value as Array
	var result: Dictionary = {}
	for item: Variant in items:
		result[JsonValue.text(item)] = true
	return result


# {
#   責務: [_dictionaries: 一覧から辞書の要素だけを取り出します]
#   処理: [1: 配列でなければ空にします; 2: 辞書の要素を順に集めます]
#   引数: [value: 読み込んだ値]
#   戻り値: [Array: 辞書だけの配列]
# }
static func _dictionaries(value: Variant) -> Array:
	var result: Array = []
	if value is Array:
		for item: Variant in value as Array:
			if item is Dictionary:
				result.append(item)
	return result


# {
#   責務: [_dictionary: 辞書でない値を空の辞書にします]
#   処理: [1: 型を確かめて返します]
#   引数: [value: 読み込んだ値]
#   戻り値: [Dictionary: 辞書または空の辞書]
# }
static func _dictionary(value: Variant) -> Dictionary:
	return value as Dictionary if value is Dictionary else {}


# {
#   責務: [_shape_error: 進行処理が型付きで読む場所の形を確かめ、壊れたセーブを読込前に拒否します]
#   処理: [1: 定義が辞書で所属チームが配列か確かめます; 2: 参加・署名・順位表の値が配列、進行の値が辞書か確かめます]
#   引数: [state: 組み立てた状態]
#   戻り値: [String: 不正の説明（問題なければ空）]
# }
static func _shape_error(state: LeagueSeasonState) -> String:
	for entry: Variant in state.definitions:
		if not entry is Dictionary or not (entry as Dictionary).get("所属チーム", []) is Array:
			return "リーグ定義の形が不正です"
	for entry: Variant in state.tournaments:
		if not entry is Dictionary:
			return "トーナメント定義の形が不正です"
	for values: Dictionary in [state.league_participations, state.team_signature, state.season_standings_snapshot]:
		for value: Variant in values.values():
			if not value is Array:
				return "所属・署名・順位表の値が配列ではありません"
	for table: Array in state.season_standings_snapshot.values():
		for row: Variant in table:
			if not row is Dictionary:
				return "順位表の行がオブジェクトではありません"
	for value: Variant in state.tournament_progress.values():
		if not value is Dictionary:
			return "tournament_progressの値がオブジェクトではありません"
	return ""


# {
#   責務: [_failure: 変換の失敗結果を作ります]
#   処理: [1: 状態なしの結果を返します]
#   引数: [error: 失敗の説明]
#   戻り値: [Dictionary: ok=false・state=null・error]
# }
static func _failure(error: String) -> Dictionary:
	return {"ok": false, "state": null, "error": error}
