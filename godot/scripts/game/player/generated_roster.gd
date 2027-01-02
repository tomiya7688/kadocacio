# {
#   責務: [GeneratedRoster: 生成した選手の一覧（選手ごとの番号・ID・名前・位置・先発の印・能力・潜在能力・年齢）を保持します]
#   フィールド: [players: 選手の辞書の配列（生成の順）; error: 生成に失敗した理由（成功時は空）]
#   補足: [能力は正準の名前（ShotPower など）の整数の辞書です。チームデータの日本語の名前への変換は CampaignTeamBuilder が行います]
# }
class_name GeneratedRoster
extends RefCounted

var players: Array[Dictionary] = []
var error: String = ""


# {
#   責務: [of: 生成された選手の一覧から成功の結果を作ります]
#   処理: [1: 一覧を保持する; 2: 失敗の理由は空にする]
#   引数: [players: 選手の辞書の配列]
#   戻り値: [GeneratedRoster: 成功の結果]
# }
static func of(players_value: Array[Dictionary]) -> GeneratedRoster:
	var result: GeneratedRoster = GeneratedRoster.new()
	result.players = players_value
	return result


# {
#   責務: [failure: 生成に失敗した結果を作ります]
#   処理: [1: 選手の一覧を空にする; 2: 理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [GeneratedRoster: 失敗の結果（players は空）]
# }
static func failure(message: String) -> GeneratedRoster:
	var result: GeneratedRoster = GeneratedRoster.new()
	result.error = message
	return result


# {
#   責務: [is_ok: 生成が成功したかを返します]
#   処理: [1: 理由が空か見る]
#   引数: []
#   戻り値: [bool: 成功なら真]
# }
func is_ok() -> bool:
	return error.is_empty()
