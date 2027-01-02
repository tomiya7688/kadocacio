# {
#   責務: [MatchReplayRecord: 一試合の記録（試合ID・種・チーム・最終結果・出来事の一覧・出来事ごとの場面の列）を保持し、版つきの保存形へ変換して読み直します]
#   フィールド: [match_id: 試合ID; seed_text: 試合の種（再現の手掛かり。再実行には使いません）; teams: 両チームの名前と略称の辞書の配列; player_names: 選手IDから表示名の辞書; team_names: チームIDから略称の辞書; final_result: 最終結果の辞書（得点・シュート・支配率・カード・交代の数）; timeline: 出来事の配列（MatchTimelineEvent）; key_snapshots: 出来事ごとの場面の列（各場面は MatchReplayFrame の形の数値の配列）; dropped: 上限を超えて捨てた出来事の件数]
#   補足: [FORMAT_VERSION は保存形の版です。版が違うか形が壊れていれば読めない理由を返します。場面は試合を計算し直すための材料ではなく、表示用に記録した値だけです]
# }
class_name MatchReplayRecord
extends RefCounted

const FORMAT_VERSION: int = 2
# 一試合で残す出来事の上限件数です（超えた分は捨てて dropped に数えます）。
const MAX_EVENTS: int = 300
# 一場面の数値の個数です（時刻・球のx・y・得点2つ・選手22人のx・y・選手22人の背番号）。
const FRAME_VALUES: int = 71
# 保存の形で必須の項目名です。
const REQUIRED_KEYS: Array[String] = ["format_version", "match_id", "seed", "teams", "player_names", "team_names", "final_result", "timeline", "key_snapshots", "dropped", "player_numbers"]

var match_id: String = ""
var seed_text: String = ""
var teams: Array[Dictionary] = []
var player_names: Dictionary = {}
var team_names: Dictionary = {}
# 選手IDから背番号への表です（得点者の背番号を場面の中で探すために使います）。
var player_numbers: Dictionary = {}
var final_result: Dictionary = {}
var timeline: Array[MatchTimelineEvent] = []
var key_snapshots: Array = []
var dropped: int = 0


# {
#   責務: [to_dict: 記録を版つきの保存用の辞書にします]
#   処理: [1: 版と必須の項目を詰める; 2: 出来事を辞書にして詰める; 3: 場面の数値の列を配列にして詰める]
#   引数: []
#   戻り値: [Dictionary: format_version を含む保存用の辞書（JSONへそのまま渡せる値だけ）]
# }
func to_dict() -> Dictionary:
	var events: Array = []
	for event: MatchTimelineEvent in timeline:
		events.append(event.to_dict())
	var frames: Array = []
	for scene: Variant in key_snapshots:
		var rows: Array = []
		for frame: Variant in scene as Array:
			# 保存は小数第1位に丸めます（読み直しても同じ値になるように）。
			var row: Array = []
			for value: float in frame as PackedFloat32Array:
				row.append(roundf(value * 10.0) / 10.0)
			rows.append(row)
		frames.append(rows)
	return {"format_version": FORMAT_VERSION, "match_id": match_id, "seed": seed_text, "teams": teams.duplicate(true),
		"player_names": player_names.duplicate(true), "team_names": team_names.duplicate(true),
		"final_result": final_result.duplicate(true), "timeline": events, "key_snapshots": frames, "dropped": dropped,
		"player_numbers": player_numbers.duplicate(true)}


# {
#   責務: [from_dict: 保存用の辞書から記録を読み直します（版の違いや壊れた項目は分かる理由で拒否します）]
#   処理: [1: 辞書であることと版が FORMAT_VERSION であることを確かめる; 2: 必須の項目の有無と型を確かめる; 3: 出来事を一件ずつ読み、場面の添字が範囲内か確かめる; 4: 場面の数値の個数と型を確かめる; 5: 読めた値で記録を作る]
#   引数: [data: 保存用の辞書（任意の値）]
#   戻り値: [Dictionary: ok（成功の真偽）・record（成功時の記録、失敗時はnull）・error（失敗の理由。成功時は空）]
#   エラー: [版が違う; 必須の項目が無い・型が違う; 出来事や場面が壊れている; 場面の添字が範囲外]
# }
static func from_dict(data: Variant) -> Dictionary:
	if not data is Dictionary:
		return _failure("記録が辞書ではありません（壊れた記録です）")
	var raw: Dictionary = data as Dictionary
	if not raw.has("format_version") or not _is_integer(raw["format_version"]):
		return _failure("記録の版が書かれていません（壊れた記録です）")
	var version: int = int(raw["format_version"] as float)
	if version != FORMAT_VERSION:
		return _failure("未対応の記録の版です: %d（対応は %d）" % [version, FORMAT_VERSION])
	for key: String in REQUIRED_KEYS:
		if not raw.has(key):
			return _failure("記録に項目がありません: " + key)
	if not raw["match_id"] is String or not raw["seed"] is String or not raw["teams"] is Array or not raw["player_names"] is Dictionary or not raw["team_names"] is Dictionary or not raw["final_result"] is Dictionary or not raw["timeline"] is Array or not raw["key_snapshots"] is Array:
		return _failure("記録の項目の型が違います（壊れた記録です）")
	var record: MatchReplayRecord = MatchReplayRecord.new()
	record.match_id = raw["match_id"] as String
	record.seed_text = raw["seed"] as String
	for team: Variant in raw["teams"] as Array:
		if not team is Dictionary:
			return _failure("teams に辞書以外があります（壊れた記録です）")
		record.teams.append((team as Dictionary).duplicate(true))
	record.player_names = (raw["player_names"] as Dictionary).duplicate(true)
	record.team_names = (raw["team_names"] as Dictionary).duplicate(true)
	if not raw["player_numbers"] is Dictionary:
		return _failure("player_numbers の型が違います（壊れた記録です）")
	record.player_numbers = (raw["player_numbers"] as Dictionary).duplicate(true)
	record.final_result = (raw["final_result"] as Dictionary).duplicate(true)
	record.dropped = int(raw["dropped"] as float) if _is_integer(raw["dropped"]) else 0
	# 場面を先に読み、出来事の添字が範囲内かを後で確かめます。
	for scene: Variant in raw["key_snapshots"] as Array:
		var frames: Array = []
		if not scene is Array:
			return _failure("場面の列が配列ではありません（壊れた記録です）")
		for frame: Variant in scene as Array:
			var values: PackedFloat32Array = _frame_values(frame)
			if values.is_empty():
				return _failure("場面の数値が%d個ではありません（壊れた記録です）" % FRAME_VALUES)
			frames.append(values)
		record.key_snapshots.append(frames)
	for index: int in (raw["timeline"] as Array).size():
		var item: Variant = (raw["timeline"] as Array)[index]
		var read: Dictionary = MatchTimelineEvent.from_dict(item)
		if not (read["ok"] as bool):
			return _failure("出来事 %d が壊れています: %s" % [index, str(read["error"])])
		var event: MatchTimelineEvent = read["event"] as MatchTimelineEvent
		if event.snapshot_ref >= record.key_snapshots.size():
			return _failure("出来事 %d の場面の添字が範囲外です（壊れた記録です）" % index)
		record.timeline.append(event)
	if record.timeline.size() > MAX_EVENTS:
		return _failure("出来事の件数が上限 %d を超えています（壊れた記録です）" % MAX_EVENTS)
	return {"ok": true, "record": record, "error": ""}


# {
#   責務: [frames_for: 出来事の場面の列を返します（場面が無ければ空）]
#   処理: [1: 場面の添字が範囲内か確かめる; 2: 範囲内なら場面の列を返す]
#   引数: [event: 出来事]
#   戻り値: [Array: PackedFloat32Array の場面の列（時刻の昇順）。無ければ空の配列]
# }
func frames_for(event: MatchTimelineEvent) -> Array:
	if event.snapshot_ref < 0 or event.snapshot_ref >= key_snapshots.size():
		return []
	return key_snapshots[event.snapshot_ref] as Array


# {
#   責務: [size_bytes: 保存用のJSON文字列の大きさ（バイト）を返します（記録の大きさを示すため）]
#   処理: [1: to_dict を JSON にする; 2: UTF-8 のバイト数を返す]
#   引数: []
#   戻り値: [int: JSON 文字列のバイト数]
# }
func size_bytes() -> int:
	return JSON.stringify(to_dict()).to_utf8_buffer().size()


# {
#   責務: [_frame_values: 保存形の一場面を数値の配列にします（形が違えば空を返します）]
#   処理: [1: 配列であることを確かめる; 2: 個数が FRAME_VALUES か確かめる; 3: 全て有限の数か確かめて PackedFloat32Array にする]
#   引数: [frame: 保存形の一場面]
#   戻り値: [PackedFloat32Array: 読めた場面の数値（失敗時は空）]
# }
static func _frame_values(frame: Variant) -> PackedFloat32Array:
	var values: PackedFloat32Array = PackedFloat32Array()
	if not frame is Array or (frame as Array).size() != FRAME_VALUES:
		return values
	for value: Variant in frame as Array:
		if not (value is int or value is float) or (value is float and not is_finite(value as float)):
			return PackedFloat32Array()
		values.append(float(value as int) if value is int else (value as float))
	return values


# {
#   責務: [_is_integer: 値が整数の数（JSONの数値を含む）かを確かめます]
#   処理: [1: int なら真; 2: float なら有限で小数部が0なら真]
#   引数: [value: 確かめる値]
#   戻り値: [bool: 整数ならtrue]
# }
static func _is_integer(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value as float) and is_equal_approx(value as float, roundf(value as float))


# {
#   責務: [_failure: 失敗の結果の辞書を作ります]
#   処理: [1: 成功の真偽を偽にし、記録を空にし、理由を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・record=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "record": null, "error": message}
