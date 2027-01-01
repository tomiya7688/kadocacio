# {
#   責務: [MatchTeamColors: 両チームの主色・副色と背番号の色を、Pythonの試合と同じ規則で決めます]
#   フィールド: [primaryとsecondary: HOMEとAWAYの色; number: 背番号の文字色; uniform: HOMEとAWAYのユニフォームの辞書（胸の模様を試合の色で解くために使います）]
# }
class_name MatchTeamColors
extends RefCounted

const HOME_RED: Array = [222, 68, 66]
const HOME_DARK: Array = [101, 25, 39]
const AWAY_BLUE: Array = [66, 132, 213]
const AWAY_DARK: Array = [27, 61, 115]
const NUMBER_LIGHT: Color = Color(1.0, 0.98, 0.91)
const NUMBER_DARK: Color = Color(0.11, 0.129, 0.169)

var primary: Dictionary = {}
var secondary: Dictionary = {}
var number: Dictionary = {}
var uniform: Dictionary = {}


# {
#   責務: [from_choices: 2つの選択データから表示色を作ります]
#   処理: [1: ホームは主色と副色（無ければ主色を暗くした色）; 2: アウェイは主色が同じなら青か赤の組へ差し替えます; 3: 明るい主色の背番号は濃い色にします]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ]
#   戻り値: [MatchTeamColors: 表示色]
# }
static func from_choices(home: Dictionary, away: Dictionary) -> MatchTeamColors:
	var result: MatchTeamColors = MatchTeamColors.new()
	var home_primary: Array = home["primary"] as Array
	var away_primary: Array = away["primary"] as Array
	var away_secondary: Array = []
	if _same(home_primary, away_primary):
		var use_red: bool = _same(home_primary, AWAY_BLUE)
		away_primary = HOME_RED if use_red else AWAY_BLUE
		away_secondary = HOME_DARK if use_red else AWAY_DARK
	else:
		away_secondary = away.get("secondary", _darken(away_primary)) as Array
	result._set_side("HOME", home_primary, home.get("secondary", _darken(home_primary)) as Array)
	result._set_side("AWAY", away_primary, away_secondary)
	result.uniform["HOME"] = home.get("uniform_data", {}) as Dictionary
	result.uniform["AWAY"] = away.get("uniform_data", {}) as Dictionary
	return result


# {
#   責務: [_set_side: 片側の主色・副色・背番号色を登録します]
#   処理: [1: 明るい主色なら背番号を濃い色にします]
#   引数: [side: HOMEかAWAY; main: 主色のRGB; sub: 副色のRGB]
#   戻り値: [void]
# }
func _set_side(side: String, main: Array, sub: Array) -> void:
	primary[side] = _color(main)
	secondary[side] = _color(sub)
	number[side] = NUMBER_DARK if (main[0] as float) + (main[1] as float) + (main[2] as float) > 570.0 else NUMBER_LIGHT


# {
#   責務: [_color: RGB配列を色へ変換します]
#   処理: [1: 3成分を読みます]
#   引数: [rgb: 0から255の3要素]
#   戻り値: [Color: 色]
# }
static func _color(rgb: Array) -> Color:
	return Color8(int(rgb[0] as float), int(rgb[1] as float), int(rgb[2] as float))


# {
#   責務: [_darken: 副色が無い場合の暗い色を作ります]
#   処理: [1: 各成分を0.45倍し、Pythonのround同様に.5は偶数側へ丸めます（TeamEditorNumber.py_round）; 2: 18未満にしません]
#   引数: [rgb: 主色]
#   戻り値: [Array: 暗いRGB]
# }
static func _darken(rgb: Array) -> Array:
	var result: Array = []
	for channel: Variant in rgb:
		result.append(maxi(18, TeamEditorNumber.py_round((channel as float) * 0.45)))
	return result


# {
#   責務: [_same: 2つのRGBが同じかを調べます]
#   処理: [1: 3成分を整数で比べます]
#   引数: [left: RGB; right: RGB]
#   戻り値: [bool: 同じならtrue]
# }
static func _same(left: Array, right: Array) -> bool:
	return int(left[0] as float) == int(right[0] as float) and int(left[1] as float) == int(right[1] as float) and int(left[2] as float) == int(right[2] as float)
