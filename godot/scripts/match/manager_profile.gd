# {
#   責務: [ManagerProfile: 監督の名前と判断用の三つの能力を保持します]
#   フィールド: [name: 監督名; tactic_aggression: 戦術変更への積極性（0..1）; substitution_aggression: 交代への積極性（0..1）; intelligence: 判断の正確さ（0..1）]
#   補足: [Pythonのscripts/match/manager_system.pyのManagerProfileと、match_engineのmanager_profileと同じです。積極性は常に有利な能力ではありません]
# }
class_name ManagerProfile
extends RefCounted

var name: String = ""
var tactic_aggression: float = 0.375
var substitution_aggression: float = 0.375
var intelligence: float = 0.542


# {
#   責務: [make: 値から監督プロファイルを作ります]
#   処理: [1: 四つの値をそのまま保持する]
#   引数: [manager_name: 監督名; tactic: 戦術変更への積極性; substitution: 交代への積極性; smartness: インテリジェンス]
#   戻り値: [ManagerProfile: 新しいプロファイル]
# }
static func make(manager_name: String, tactic: float, substitution: float, smartness: float) -> ManagerProfile:
	var profile: ManagerProfile = ManagerProfile.new()
	profile.name = manager_name
	profile.tactic_aggression = tactic
	profile.substitution_aggression = substitution
	profile.intelligence = smartness
	return profile


# {
#   責務: [from_team: チームの選択記録から監督プロファイルを作ります]
#   処理: [1: 監督名と三つの能力を記録から読む（無ければ名前は空、能力は0.375・0.375・0.542）; 2: 能力を0..1へ制限する（Pythonのチーム生成と同じ）]
#   引数: [team: 対象のチーム]
#   戻り値: [ManagerProfile: 新しいプロファイル]
# }
static func from_team(team: TeamState) -> ManagerProfile:
	var choice: Dictionary = team.choice
	return make(
		str(choice.get("manager", "")),
		clampf(choice.get("manager_tactic_aggression", 0.375) as float, 0.0, 1.0),
		clampf(choice.get("manager_substitution_aggression", 0.375) as float, 0.0, 1.0),
		clampf(choice.get("manager_intelligence", 0.542) as float, 0.0, 1.0))


# {
#   責務: [is_active: 監督が居るか（名前が空白だけでないか）を返します]
#   処理: [1: 名前にPythonのstr.strip()が空白と見なさない文字が一つでもあればtrue]
#   引数: []
#   戻り値: [bool: 居るならtrue。Pythonのactiveと同じ（NBSPや全角空白も空白として扱う）]
# }
func is_active() -> bool:
	for index: int in name.length():
		if not _is_python_space(name.unicode_at(index)):
			return true
	return false


# {
#   責務: [_is_python_space: 文字がPythonのstr.isspace()で空白になる文字かを返します]
#   処理: [1: 制御の空白（9-13・28-31）・半角空白・NEL・NBSP・Unicodeの空白類を判定]
#   引数: [code: 文字コード]
#   戻り値: [bool: 空白ならtrue]
# }
static func _is_python_space(code: int) -> bool:
	return (code >= 9 and code <= 13) or (code >= 28 and code <= 32) or code == 0x85 or code == 0xa0 or code == 0x1680 \
		or (code >= 0x2000 and code <= 0x200a) or code == 0x2028 or code == 0x2029 or code == 0x202f or code == 0x205f or code == 0x3000
