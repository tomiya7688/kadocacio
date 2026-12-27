# {
#   責務: [MatchOwnerLabel: ボール保持者の頭上に出す名前・行動の文字と、体力バーの色を決める静的な関数の集まりです]
#   フィールド: []
#   補足: [Nodeを持たず、Pythonのdraw_player_labelと同じ優先順と色の境界を再現します。表示名はdata/match_contract.jsonのplayer_commandsから引きます]
# }
class_name MatchOwnerLabel
extends RefCounted


# {
#   責務: [action_label: 保持者の頭上に出す行動の表示名を決めます]
#   処理: [1: 基本は行動の表示名; 2: スキルが待機以外ならスキルの表示名; 3: トラップの技でトラップの型が空でなければその型をそのまま使う]
#   引数: [action_command: 現在の行動の英語名; skill_command: スキルの英語名（待機はIDLE）; technique_command: 技の英語名; last_trap_style: 直近のトラップの型（表示名そのもの、空なら未設定）]
#   戻り値: [String: 画面に出す行動の文字]
# }
static func action_label(action_command: String, skill_command: String, technique_command: String, last_trap_style: String) -> String:
	var label: String = _display_name(action_command)
	if skill_command != "IDLE":
		label = _display_name(skill_command)
	if technique_command == "TRAP" and not last_trap_style.is_empty():
		label = last_trap_style
	return label


# {
#   責務: [text: 選手の名前と行動を、保持者の頭上の1行へ組み立てます]
#   処理: [1: 名前と行動を全角縦棒でつなぐ]
#   引数: [name: 選手の名前; label: action_labelの結果]
#   戻り値: [String: 「名前｜行動」の文字]
# }
static func text(name: String, label: String) -> String:
	return "%s｜%s" % [name, label]


# {
#   責務: [stamina_color: 体力の残量比に応じた体力バーの色を返します]
#   処理: [1: 0.5より大きければ緑; 2: 0.25より大きければ金; 3: それ以外は赤]
#   引数: [ratio: 体力の残量比（0から1）]
#   戻り値: [Color: 体力バーの中身の色]
# }
static func stamina_color(ratio: float) -> Color:
	if ratio > 0.5:
		return Color8(73, 190, 103)
	if ratio > 0.25:
		return Color8(246, 190, 49)
	return Color8(222, 68, 66)


# {
#   責務: [_display_name: 英語名の表示名を契約から引きます]
#   処理: [1: player_commandsに無ければ英語名をそのまま返す; 2: あれば日本語の表示名を返す]
#   引数: [command: 英語名]
#   戻り値: [String: 表示名（見つからなければ英語名）]
# }
static func _display_name(command: String) -> String:
	var names: Dictionary = MatchProtocol.values()["player_commands"] as Dictionary
	if not names.has(command):
		return command
	return str(names[command])
