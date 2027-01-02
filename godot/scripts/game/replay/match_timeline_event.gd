# {
#   責務: [MatchTimelineEvent: 試合の記録の一つの出来事（時刻・種類・チーム・選手・得点・文）を保持し、辞書との相互変換と文だけの表示を担います]
#   フィールド: [event_id: 記録内で一意な出来事のID（e0001の形）; match_time: 試合時計の秒; event_type: 出来事の種類（KINDSのいずれか）; team_id: 主体チームの安定したID（無ければ空）; player_ids: 関係する選手のIDの配列（主体が先）; score_home・score_away: その時点の得点; metadata: 種類ごとの補足（文 text・カードの色など。数値・文字列・真偽値だけ）; snapshot_ref: key_snapshots の添字（画像用の場面が無い時は-1）]
#   補足: [試合の結果には影響しません。表示は画像（snapshot_ref）が無くても metadata.text か種類の名前と選手名から文を作れます]
# }
class_name MatchTimelineEvent
extends RefCounted

# 記録に載せる出来事の種類です。injury は試合核に出来事の元が無いため、今は作られません（予約のみ）。
const KINDS: Array[String] = ["kickoff", "shot_on_target", "goal", "card", "injury", "substitution", "halftime", "major_save", "final_whistle"]
# 種類ごとの日本語の名前です。
const LABELS: Dictionary = {
	"kickoff": "キックオフ", "shot_on_target": "枠内シュート", "goal": "ゴール", "card": "カード",
	"injury": "負傷", "substitution": "交代", "halftime": "ハーフタイム", "major_save": "好セーブ", "final_whistle": "試合終了",
}

var event_id: String = ""
var match_time: float = 0.0
var event_type: String = ""
var team_id: String = ""
var player_ids: Array[String] = []
var score_home: int = 0
var score_away: int = 0
var metadata: Dictionary = {}
var snapshot_ref: int = -1


# {
#   責務: [_init: 出来事の各項目を受け取って保持します]
#   処理: [1: 各項目を写す; 2: 選手のIDの配列と補足は複製して保持する]
#   引数: [id: 記録内のID; time: 試合時計の秒; kind: 出来事の種類; team: 主体チームのID（無ければ空）; players: 関係する選手のIDの配列; home: ホームの得点; away: アウェイの得点; data: 補足の辞書; ref: 画像の添字（無ければ-1）]
#   戻り値: [void: 出来事を作ります]
# }
func _init(id: String = "", time: float = 0.0, kind: String = "", team: String = "", players: Array[String] = [], home: int = 0, away: int = 0, data: Dictionary = {}, ref: int = -1) -> void:
	event_id = id
	match_time = time
	event_type = kind
	team_id = team
	player_ids = players.duplicate()
	score_home = home
	score_away = away
	metadata = data.duplicate(true)
	snapshot_ref = ref


# {
#   責務: [label_of: 出来事の種類の日本語の名前を返します]
#   処理: [1: 表に種類があればその名前を返す; 2: 無ければ種類の文字列をそのまま返す]
#   引数: [kind: 出来事の種類]
#   戻り値: [String: 日本語の名前（無い種類は種類の文字列）]
# }
static func label_of(kind: String) -> String:
	return LABELS.get(kind, kind) as String


# {
#   責務: [text: 出来事を文にして返します（画像が無くても表示できます）]
#   処理: [1: metadata.text があればそれを返す（試合の文章をそのまま使う）; 2: 無ければ分・種類・選手名から作る; 3: 選手名が無ければIDを使う]
#   引数: [names: 選手IDから名前・チームIDから略称への辞書（無い項目はIDを使う）]
#   戻り値: [String: 日本語の一行の文]
# }
func text(names: Dictionary) -> String:
	var minute: String = "%d分" % floori(match_time / 60.0)
	var original: String = str(metadata.get("text", ""))
	if not original.is_empty():
		# 文の記録には分が無いので、必ず分を前に付けます。
		return "%s %s" % [minute, original]
	var player: String = _name_of(player_ids[0] if not player_ids.is_empty() else "", names)
	var team: String = str(names.get(team_id, team_id))
	match event_type:
		"goal":
			if player.is_empty():
				return "%s ゴール！ オウンゴール（%s）" % [minute, team]
			return "%s ゴール！ %s（%s）" % [minute, player, team]
		"shot_on_target":
			return "%s 枠内シュート %s（%s）" % [minute, player, team]
		"card":
			var color: String = "赤" if str(metadata.get("card", "")) == "RED" else "黄"
			return "%s %s（%s）%sカード" % [minute, player, team, color]
		"major_save":
			return "%s %s（%s）のセーブ" % [minute, player, team]
		"kickoff":
			return "キックオフ"
		"halftime":
			return "ハーフタイム"
		"final_whistle":
			return "試合終了"
	return "%s %s %s" % [minute, label_of(event_type), player]


# {
#   責務: [_name_of: 選手のIDから表示名を返します]
#   処理: [1: IDが空なら空文字; 2: 名前の辞書にあればその名前; 3: 無ければIDを返す]
#   引数: [id: 選手のID; names: 名前の辞書]
#   戻り値: [String: 表示名]
# }
static func _name_of(id: String, names: Dictionary) -> String:
	if id.is_empty():
		return ""
	return str(names.get(id, id))


# {
#   責務: [to_dict: 出来事を保存用の辞書にします]
#   処理: [1: 各項目を詰める; 2: 選手のIDと補足は複製する]
#   引数: []
#   戻り値: [Dictionary: event_id・match_time・event_type・team_id・player_ids・score_home・score_away・metadata・snapshot_ref を持つ辞書]
# }
func to_dict() -> Dictionary:
	return {"event_id": event_id, "match_time": match_time, "event_type": event_type, "team_id": team_id,
		"player_ids": player_ids.duplicate(), "score_home": score_home, "score_away": score_away,
		"metadata": metadata.duplicate(true), "snapshot_ref": snapshot_ref}


# {
#   責務: [from_dict: 保存用の辞書から出来事を読み直します（壊れていれば理由を返します）]
#   処理: [1: 辞書であることと各項目の型・範囲を確かめる; 2: 種類が既知か確かめる; 3: 読めた項目で出来事を作る]
#   引数: [data: 保存用の辞書（任意の値）]
#   戻り値: [Dictionary: ok（成功の真偽）・event（成功時の出来事、失敗時はnull）・error（失敗の理由。成功時は空）]
# }
static func from_dict(data: Variant) -> Dictionary:
	if not data is Dictionary:
		return _failure("出来事が辞書ではありません")
	var raw: Dictionary = data as Dictionary
	if not raw.get("event_id") is String or (raw["event_id"] as String).is_empty():
		return _failure("event_id が空か文字列ではありません")
	if not _is_number(raw.get("match_time")) or (raw["match_time"] as float) < 0.0:
		return _failure("match_time が負か数ではありません")
	if not raw.get("event_type") is String or not KINDS.has(raw["event_type"] as String):
		return _failure("未知の event_type です: " + str(raw.get("event_type")))
	if not raw.get("team_id") is String:
		return _failure("team_id が文字列ではありません")
	if not raw.get("player_ids") is Array:
		return _failure("player_ids が配列ではありません")
	var players: Array[String] = []
	for item: Variant in raw["player_ids"] as Array:
		if not item is String:
			return _failure("player_ids に文字列以外があります")
		players.append(item as String)
	if not _is_number(raw.get("score_home")) or not _is_number(raw.get("score_away")):
		return _failure("得点が数ではありません")
	if not raw.get("metadata") is Dictionary:
		return _failure("metadata が辞書ではありません")
	if not _is_number(raw.get("snapshot_ref")) or (raw["snapshot_ref"] as float) < -1.0:
		return _failure("snapshot_ref が-1未満か数ではありません")
	var event: MatchTimelineEvent = MatchTimelineEvent.new(raw["event_id"] as String, raw["match_time"] as float,
		raw["event_type"] as String, raw["team_id"] as String, players, int(raw["score_home"] as float),
		int(raw["score_away"] as float), raw["metadata"] as Dictionary, int(raw["snapshot_ref"] as float))
	return {"ok": true, "event": event, "error": ""}


# {
#   責務: [_is_number: 値が有限の数（整数か実数）かを確かめます]
#   処理: [1: int か float か; 2: floatなら有限かを確かめる]
#   引数: [value: 確かめる値]
#   戻り値: [bool: 有限の数ならtrue]
# }
static func _is_number(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value as float)


# {
#   責務: [_failure: 失敗の結果の辞書を作ります]
#   処理: [1: 成功の真偽を偽にし、出来事を空にし、理由を入れる]
#   引数: [message: 理由]
#   戻り値: [Dictionary: ok=false・event=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "event": null, "error": message}
