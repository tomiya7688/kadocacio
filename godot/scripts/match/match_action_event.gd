# {
#   責務: [MatchActionEvent: 試合中の一つの構造化された出来事（誰が・どのチームで・何をしたか）を保持します。表示用の文章は持ちません]
#   フィールド: [event_type: 出来事の種類（shot・goalなど。StringName）; match_time: 試合時計の秒（game_time）; team_id: 主体チームの安定したID（配布データのチームID。無ければ側の名前HOME・AWAY）; player_id: 主体の選手の安定したID（配布データの選手ID。無ければ背番号）; secondary_player_id: 相手・受け手など副次の選手のID（無ければ空）; metadata: 品質などの補足（数値・文字列・真偽値だけ）]
#   補足: [試合の結果には影響しません。試合状態を読んで作るだけで、乱数や状態の書換えは行いません]
# }
class_name MatchActionEvent
extends RefCounted

var event_type: StringName = &""
var match_time: float = 0.0
var team_id: String = ""
var player_id: String = ""
var secondary_player_id: String = ""
var metadata: Dictionary = {}


# {
#   責務: [_init: 出来事の各項目を受け取って保持します]
#   処理: [1: 種類・時刻・チーム・選手・副次の選手を写す; 2: metadataは複製して保持する]
#   引数: [kind: 出来事の種類; time: 試合時計の秒; team: 主体チームのID; player: 主体の選手のID（無ければ空）; secondary: 副次の選手のID（無ければ空）; data: 補足の辞書]
#   戻り値: [void: 出来事を作ります]
# }
func _init(kind: StringName, time: float, team: String, player: String, secondary: String, data: Dictionary) -> void:
	event_type = kind
	match_time = time
	team_id = team
	player_id = player
	secondary_player_id = secondary
	metadata = data.duplicate(true)


# {
#   責務: [to_dict: 出来事を、JSONと課題報酬へ渡せる辞書にします]
#   処理: [1: 種類をStringにする; 2: 各項目を詰める; 3: metadataを複製して入れる]
#   引数: []
#   戻り値: [Dictionary: event_type・match_time・team_id・player_id・secondary_player_id・metadataを持つ辞書]
#   補足: [課題報酬（MatchTaskRewardService）が読む形と同じキーです]
# }
func to_dict() -> Dictionary:
	return {"event_type": String(event_type), "match_time": match_time, "team_id": team_id,
		"player_id": player_id, "secondary_player_id": secondary_player_id, "metadata": metadata.duplicate(true)}
