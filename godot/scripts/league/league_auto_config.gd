# {
#   責務: [LeagueAutoConfig: リーグのオート進行の設定値です。Python版のLeagueAutoProgressConfigに対応し、セーブには書きません]
#   フィールド: [WATCH_RANDOM・WATCH_NONE・WATCH_FOCUS: 観戦の方法; WATCH_MODES: 有効な方法の一覧（画面の並び順）; WATCH_MODE_LABELS: 画面の文言; watch_mode: 観戦の方法; speed_multiplier: 観戦の再生速度; focus_team_id: 指定チームだけ観戦する時のチームID]
# }
class_name LeagueAutoConfig
extends RefCounted

const WATCH_RANDOM: String = "RANDOM"
const WATCH_NONE: String = "NONE"
const WATCH_FOCUS: String = "FOCUS"
const WATCH_MODES: Array[String] = [WATCH_RANDOM, WATCH_NONE, WATCH_FOCUS]
const WATCH_MODE_LABELS: Dictionary = {WATCH_RANDOM: "ランダム観戦", WATCH_NONE: "観戦なし", WATCH_FOCUS: "指定チームだけ"}

var watch_mode: String = WATCH_RANDOM
var speed_multiplier: int = 1
var focus_team_id: String = ""


# {
#   責務: [speeds: 選べる再生速度を返します]
#   処理: [1: 試合の操作の契約にある速度を整数の一覧にします]
#   引数: []
#   戻り値: [Array[int]: 速度の一覧]
# }
static func speeds() -> Array[int]:
	var result: Array[int] = []
	for value: Variant in MatchProtocol.values()["speeds"] as Array:
		result.append(int(value as float))
	return result


# {
#   責務: [normalize: 範囲外の値を既定値へ戻します]
#   処理: [1: 未知の観戦の方法はランダム観戦にします; 2: 一覧に無い速度は1倍にします]
#   引数: []
#   戻り値: [void]
# }
func normalize() -> void:
	if not WATCH_MODES.has(watch_mode):
		watch_mode = WATCH_RANDOM
	if not speeds().has(speed_multiplier):
		speed_multiplier = 1
