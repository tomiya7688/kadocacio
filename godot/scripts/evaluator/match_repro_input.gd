# {
#   責務: [MatchReproInput: 再現確認の入力記録（kadocalcio.match-repro-input）を作り、読み戻して検査します]
#   処理: [1: 2チームと設定から記録の辞書を作る; 2: 記録の形式・版・設定・チームの項目を検査する; 3: 試合に使う値（種・刻み上限・会場・AI倍率・チーム）を取り出す]
#   補足: [Python版 scripts/tools/match_repro_input.py と同じ形式です（同じ JSON を両方で読めます）。コマンド入力は未対応で、commands は空の配列だけを受けます]
# }
class_name MatchReproInput
extends RefCounted

const INPUT_FORMAT: String = "kadocalcio.match-repro-input"
const INPUT_VERSION: int = 1
const FIXED_PHYSICS_DT: float = 0.05
const VENUES: Array[String] = ["HOME", "AWAY", "NEUTRAL"]


# {
#   責務: [create: 2チームと設定から入力記録の辞書を作ります]
#   処理: [1: 形式・版・設定（刻みの長さを含む）・チーム・空のコマンドを並べる; 2: 作った記録を検査して返す]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ; settings: seed・max_steps・venue_mode・ai_rethink_multiplier]
#   戻り値: [Dictionary: 入力記録（検査に通らない時は空）]
# }
static func create(home: Dictionary, away: Dictionary, settings: Dictionary) -> Dictionary:
	var record: Dictionary = {
		"format": INPUT_FORMAT, "version": INPUT_VERSION,
		"settings": {"fixed_physics_dt": FIXED_PHYSICS_DT, "seed": settings["seed"], "max_steps": settings["max_steps"],
			"venue_mode": settings["venue_mode"], "ai_rethink_multiplier": settings["ai_rethink_multiplier"]},
		"teams": {"home": home.duplicate(true), "away": away.duplicate(true)}, "commands": [],
	}
	return record if restore(record)["ok"] else {}


# {
#   責務: [restore: 入力記録を検査し、試合に使う値を取り出します]
#   処理: [1: 形式と版を調べる; 2: コマンドが空かを調べる; 3: 設定（seed・max_steps・venue_mode・ai_rethink_multiplier）を調べる; 4: 両チームの必須項目を調べる; 5: 合格なら取り出した値を返す]
#   引数: [record: 読み込んだ記録（任意の値）]
#   戻り値: [Dictionary: ok（真偽）・message・home・away・seed・max_steps・venue_mode・ai_rethink_multiplier]
# }
static func restore(record: Variant) -> Dictionary:
	if not record is Dictionary or str((record as Dictionary).get("format", "")) != INPUT_FORMAT:
		return _fail("これは再現確認の入力記録ではありません")
	var data: Dictionary = record as Dictionary
	if not _is_integer(data.get("version")) or TeamEditorNumber.as_int(data["version"]) != INPUT_VERSION:
		return _fail("対応していない入力記録の版です")
	if not data.get("commands") is Array or not (data["commands"] as Array).is_empty():
		return _fail("この入力の版は外部コマンドのない自律試合だけに対応します")
	var settings_check: Dictionary = _check_settings(data.get("settings"))
	if not settings_check["ok"]:
		return settings_check
	var teams: Variant = data.get("teams")
	if not teams is Dictionary:
		return _fail("入力のteamsはオブジェクトである必要があります")
	var team_map: Dictionary = teams as Dictionary
	var home_check: Dictionary = _check_team(team_map.get("home"), "home")
	if not home_check["ok"]:
		return home_check
	var away_check: Dictionary = _check_team(team_map.get("away"), "away")
	if not away_check["ok"]:
		return away_check
	var settings: Dictionary = data["settings"] as Dictionary
	return {"ok": true, "message": "", "home": team_map["home"], "away": team_map["away"],
		"seed": TeamEditorNumber.as_int(settings["seed"]), "max_steps": TeamEditorNumber.as_int(settings["max_steps"]),
		"venue_mode": str(settings["venue_mode"]), "ai_rethink_multiplier": TeamEditorNumber.as_float(settings["ai_rethink_multiplier"])}


# {
#   責務: [_check_settings: 設定の項目（整数・刻みの長さ・会場・AI倍率）を検査します]
#   処理: [1: 設定が辞書か調べる; 2: seedとmax_stepsが整数か、max_stepsが1以上か調べる; 3: 刻みの長さ・会場・AI倍率の範囲を調べる]
#   引数: [settings: 設定の辞書（任意の値）]
#   戻り値: [Dictionary: ok・message の辞書]
# }
static func _check_settings(settings: Variant) -> Dictionary:
	if not settings is Dictionary:
		return _fail("入力の設定はオブジェクトである必要があります")
	var data: Dictionary = settings as Dictionary
	for key: String in ["seed", "max_steps"]:
		if not _is_integer(data.get(key)):
			return _fail("入力の%sは整数である必要があります" % key)
	if TeamEditorNumber.as_int(data["max_steps"]) < 1:
		return _fail("入力のmax_stepsは1以上である必要があります")
	if not is_equal_approx(TeamEditorNumber.as_float(data.get("fixed_physics_dt", -1.0)), FIXED_PHYSICS_DT):
		return _fail("入力のfixed_physics_dtはこのエンジンと合いません")
	if not VENUES.has(str(data.get("venue_mode", ""))):
		return _fail("入力のvenue_modeはHOME・AWAY・NEUTRALのいずれかです")
	var multiplier: Variant = data.get("ai_rethink_multiplier")
	if not (multiplier is float or multiplier is int) or TeamEditorNumber.as_float(multiplier) < 0.5 or TeamEditorNumber.as_float(multiplier) > 3.0:
		return _fail("入力のai_rethink_multiplierは0.5～3.0である必要があります")
	return {"ok": true, "message": ""}


# {
#   責務: [_check_team: 一方のチームの必須項目（id・name・short・starters・色）を検査します]
#   処理: [1: チームが辞書か調べる; 2: id・name・shortが空でない文字列か調べる; 3: startersが空でない配列か調べる; 4: primaryのRGB（0～255の整数3つ）を調べる]
#   引数: [team: チームの値（任意）; side: home または away]
#   戻り値: [Dictionary: ok・message の辞書]
# }
static func _check_team(team: Variant, side: String) -> Dictionary:
	if not team is Dictionary:
		return _fail("入力の%sチームはオブジェクトである必要があります" % side)
	var data: Dictionary = team as Dictionary
	for key: String in ["id", "name", "short"]:
		if not data.get(key) is String or str(data[key]).is_empty():
			return _fail("入力の%sチームには%sが必要です" % [side, key])
	if not data.get("starters") is Array or (data["starters"] as Array).is_empty():
		return _fail("入力の%sチームにはstartersが必要です" % side)
	var color: Variant = data.get("primary")
	if not color is Array or (color as Array).size() != 3:
		return _fail("入力の%sチームにはRGBのprimaryが必要です" % side)
	for channel: Variant in color as Array:
		if not _is_integer(channel) or TeamEditorNumber.as_int(channel) < 0 or TeamEditorNumber.as_int(channel) > 255:
			return _fail("入力の%sチームのprimaryの色が不正です" % side)
	return {"ok": true, "message": ""}


# {
#   責務: [_is_integer: 値が整数（JSONで読んだ整数の値の小数を含む）かを返します]
#   処理: [1: int ならtrue; 2: float で整数の値ならtrue; 3: それ以外はfalse]
#   引数: [value: 調べる値]
#   戻り値: [bool: 整数ならtrue]
# }
static func _is_integer(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(TeamEditorNumber.as_float(value)) and is_equal_approx(TeamEditorNumber.as_float(value), roundf(TeamEditorNumber.as_float(value)))


# {
#   責務: [_fail: 検査の失敗の辞書を作ります]
#   処理: [1: ok=false と理由を入れる]
#   引数: [message: 人向けの理由]
#   戻り値: [Dictionary: ok・message の辞書]
# }
static func _fail(message: String) -> Dictionary:
	return {"ok": false, "message": message}
