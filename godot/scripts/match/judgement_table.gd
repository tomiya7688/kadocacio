# {
#   責務: [JudgementTable: 試合の開始時に検査を終えた判断の係数の表を持ち、パスの受け手・サポートの動き・守備のカバーの係数を引きます]
#   フィールド: [META_KEY: チーム（TeamState）のメタ情報の名前（表を入れる）; PLAYER_META_KEY: 選手（PlayerState）のメタ情報の名前（選手IDを入れる）; pass_pairs: 出し手の選手ID → {受け手の選手ID: 係数}; support: 選手IDから係数（サポートの動き）; cover: 選手IDから係数（守備のカバー）]
#   補足: [表は試合の開始時に一度だけ作ります。試合中は型付きの辞書を引くだけで、入力を読み直しません。選手IDは試合の状態の保存項目ではなくメタ情報に置くため、ハッシュの対象は増えません]
# }
class_name JudgementTable
extends RefCounted

const META_KEY: String = "judgement_table"
const PLAYER_META_KEY: String = "judgement_player_id"

var pass_pairs: Dictionary = {}  # 出し手の選手ID → {受け手の選手ID: 係数}
var support: Dictionary = {}
var cover: Dictionary = {}


# {
#   責務: [of: チームに付いた判断の表を返します（入力が無い試合は無い）]
#   処理: [1: チームにメタ情報が無ければnullを返す; 2: あれば表を返す]
#   引数: [team: 試合のチーム]
#   戻り値: [JudgementTable: 表。入力が無い時はnull]
# }
static func of(team: TeamState) -> JudgementTable:
	if team == null or not team.has_meta(META_KEY):
		return null
	return team.get_meta(META_KEY) as JudgementTable


# {
#   責務: [bind_player: 選手に選手IDを付けます（判断の表を引く鍵）]
#   処理: [1: 選手のメタ情報に選手IDを入れる]
#   引数: [player: 試合の選手; player_id: 選手ID]
#   戻り値: [void: 返り値はありません]
#   副作用: [選手のメタ情報を書き換えます（試合の保存項目は変わりません）]
# }
static func bind_player(player: PlayerState, player_id: String) -> void:
	player.set_meta(PLAYER_META_KEY, player_id)


# {
#   責務: [pass_factor_of: 出し手から受け手へのパスの候補の係数を返します]
#   処理: [1: 両方の選手IDを読む（無ければ1.0）; 2: 組の表から係数を引く（無い組は1.0）]
#   引数: [passer: 出し手; receiver: 候補の受け手]
#   戻り値: [float: 係数]
# }
func pass_factor_of(passer: PlayerState, receiver: PlayerState) -> float:
	var from_id: String = passer.get_meta(PLAYER_META_KEY, "") as String
	var to_id: String = receiver.get_meta(PLAYER_META_KEY, "") as String
	if from_id.is_empty() or to_id.is_empty():
		return 1.0
	var row: Variant = pass_pairs.get(from_id)
	if not row is Dictionary:
		return 1.0
	return (row as Dictionary).get(to_id, 1.0) as float


# {
#   責務: [support_factor_of: 動く選手のサポートの係数を返します]
#   処理: [1: 選手IDを読む（無ければ1.0）; 2: サポートの表から係数を引く（無い選手は1.0）]
#   引数: [player: 動く選手]
#   戻り値: [float: 係数]
# }
func support_factor_of(player: PlayerState) -> float:
	var player_id: String = player.get_meta(PLAYER_META_KEY, "") as String
	if player_id.is_empty():
		return 1.0
	return support.get(player_id, 1.0) as float


# {
#   責務: [cover_factor_of: 守る選手のカバーの係数を返します]
#   処理: [1: 選手IDを読む（無ければ1.0）; 2: カバーの表から係数を引く（無い選手は1.0）]
#   引数: [player: 守る選手]
#   戻り値: [float: 係数]
# }
func cover_factor_of(player: PlayerState) -> float:
	var player_id: String = player.get_meta(PLAYER_META_KEY, "") as String
	if player_id.is_empty():
		return 1.0
	return cover.get(player_id, 1.0) as float
