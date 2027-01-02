# {
#   責務: [TeamCohesionState: クラブ全体の連携（チームの値・二人の組の値・戦術の慣れ・直近の先発の並び）を保持し、club_stateの辞書へ読み書きします]
#   フィールド: [KEY: club_state の中で連携の状態を入れる名前; team_id: クラブのチームID; team_value: チームの連携（0〜100）; pair_values: 二人の組の値（キーは pair_key の形、保存された組だけ）; tactic_values: 戦術の慣れ（戦術IDから値、保存された戦術だけ）; last_lineup_signature: 直近の試合の先発の並び（選手IDを並べた文字列）; weeks_since_match: 試合の無い週の数]
#   補足: [保存する値は CohesionRules の丸めた値だけです（読み直しても同じ値になるように、書き込みの時に丸めます）。古い保存（項目の無い物）は初期値で読みます]
# }
class_name TeamCohesionState
extends RefCounted

const KEY: String = "team_cohesion"
const QUANTUM: float = 1000.0
const PAIR_SEPARATOR: String = ":"

var team_id: String = ""
var team_value: float = 0.0
var pair_values: Dictionary = {}
var tactic_values: Dictionary = {}
var last_lineup_signature: String = ""
var weeks_since_match: int = 0


# {
#   責務: [pair_key: 二人の選手IDから、順序によらない組のキーを作ります]
#   処理: [1: 二つのIDを文字列の昇順に並べる; 2: 「小さい方の長さ:小さい方の文字列大きい方の文字列」の形で返す（長さを先頭に置くため、IDに区切りの文字が入っても読み分けられる）]
#   引数: [a: 選手ID; b: 選手ID]
#   戻り値: [String: 組のキー（同じ二人なら常に同じ文字列）]
#   補足: [同じIDの組は空の組として扱うため、呼び出し側で確かめます。pair_ids で二人に戻せます]
# }
static func pair_key(a: String, b: String) -> String:
	var first: String = a if a <= b else b
	var second: String = b if a <= b else a
	return str(first.length()) + PAIR_SEPARATOR + first + second


# {
#   責務: [pair_ids: 組のキーから二人の選手IDを取り出します]
#   処理: [1: 先頭の区切りまでを長さとして読む; 2: 長さの分を一人目、残りを二人目にする; 3: 形が合わなければ空を返す]
#   引数: [key: 組のキー（pair_key の戻り値）]
#   戻り値: [PackedStringArray: 二人の選手ID（不正なら空）]
# }
static func pair_ids(key: String) -> PackedStringArray:
	var colon: int = key.find(PAIR_SEPARATOR)
	if colon <= 0 or not key.substr(0, colon).is_valid_int():
		return PackedStringArray()
	var length: int = key.substr(0, colon).to_int()
	var rest: String = key.substr(colon + 1)
	if length <= 0 or length >= rest.length():
		return PackedStringArray()
	return PackedStringArray([rest.substr(0, length), rest.substr(length)])


# {
#   責務: [default_state: 初期値のチーム連携の状態を作ります]
#   処理: [1: チームIDを入れる; 2: チームの値を初期値にする; 3: 空の組・戦術・並びを作る]
#   引数: [id: クラブのチームID; rules: 初期値を持つ係数]
#   戻り値: [TeamCohesionState: 初期値の状態]
# }
static func default_state(id: String, rules: CohesionRules) -> TeamCohesionState:
	var state: TeamCohesionState = TeamCohesionState.new()
	state.team_id = id
	state.team_value = rules.number("team_value")
	return state


# {
#   責務: [read: club_stateの値からチーム連携の状態を読みます（項目が無ければ初期値）]
#   処理: [1: 値が空か辞書でなければ初期値を返す; 2: KEYの項目が無ければ初期値を返す; 3: 項目の型と範囲を確かめて状態を作る]
#   引数: [club_state: キャンペーンのclub_state（null・辞書・その他）; id: クラブのチームID; rules: 初期値と上下限を持つ係数]
#   戻り値: [Dictionary: ok（成功の真偽）・state（成功時の状態）・error（失敗の理由）]
#   エラー: [KEYの項目が辞書でない・数値が範囲外・組のキーや戦術の値が不正な時は失敗]
# }
static func read(club_state: Variant, id: String, rules: CohesionRules) -> Dictionary:
	if not club_state is Dictionary or not (club_state as Dictionary).has(KEY):
		return {"ok": true, "state": default_state(id, rules), "error": ""}
	var data: Variant = (club_state as Dictionary)[KEY]
	if not data is Dictionary:
		return _failure("club_state.team_cohesionが辞書ではありません")
	var source: Dictionary = data as Dictionary
	var state: TeamCohesionState = default_state(id, rules)
	var value: Variant = _number_or_null(source.get("team_value", state.team_value), 0.0, 100.0)
	if value == null:
		return _failure("team_valueが範囲外または不正です")
	state.team_value = quantize(value as float)
	var pairs: Variant = _value_map(source.get("pair_values", {}), true)
	if pairs == null:
		return _failure("pair_valuesが不正です")
	state.pair_values = pairs as Dictionary
	var tactics: Variant = _value_map(source.get("tactic_values", {}), false)
	if tactics == null:
		return _failure("tactic_valuesが不正です")
	state.tactic_values = tactics as Dictionary
	var signature: Variant = source.get("last_lineup_signature", "")
	if not signature is String:
		return _failure("last_lineup_signatureが文字列ではありません")
	state.last_lineup_signature = signature as String
	var weeks: Variant = source.get("weeks_since_match", 0)
	if not (weeks is int or weeks is float) or not is_finite(weeks as float) or (weeks as float) < 0.0 or (weeks as float) != floorf(weeks as float):
		return _failure("weeks_since_matchが不正です")
	state.weeks_since_match = int(weeks as float)
	return {"ok": true, "state": state, "error": ""}


# {
#   責務: [to_dictionary: チーム連携の状態をclub_stateへ入れる辞書にします]
#   処理: [1: チームの値と組・戦術の値を丸めて写す; 2: 並びと週の数を写す]
#   引数: []
#   戻り値: [Dictionary: KEYの中身の辞書（{KEY: {...}} の内側）]
# }
func to_dictionary() -> Dictionary:
	var pairs: Dictionary = {}
	for key: String in pair_values.keys():
		pairs[key] = quantize(pair_values[key] as float)
	var tactics: Dictionary = {}
	for key: String in tactic_values.keys():
		tactics[key] = quantize(tactic_values[key] as float)
	return {
		"team_value": quantize(team_value),
		"pair_values": pairs,
		"tactic_values": tactics,
		"last_lineup_signature": last_lineup_signature,
		"weeks_since_match": float(weeks_since_match),
	}


# {
#   責務: [write_to: club_stateの辞書へ、チーム連携の項目を書き込みます]
#   処理: [1: 現在の辞書を複製する（辞書でなければ空から作る）; 2: KEYの項目へ to_dictionary の値を入れる]
#   引数: [club_state: 書き込む前のclub_state]
#   戻り値: [Dictionary: 書き込んだ後のclub_state（元の辞書は変えません）]
# }
func write_to(club_state: Variant) -> Dictionary:
	var result: Dictionary = {}
	if club_state is Dictionary:
		result = (club_state as Dictionary).duplicate(true)
	result[KEY] = to_dictionary()
	return result


# {
#   責務: [copy: 独立した複製を作ります]
#   処理: [1: 値を写し、辞書を複製する]
#   引数: []
#   戻り値: [TeamCohesionState: 元と共有しない状態]
# }
func copy() -> TeamCohesionState:
	var result: TeamCohesionState = TeamCohesionState.new()
	result.team_id = team_id
	result.team_value = team_value
	result.pair_values = pair_values.duplicate(true)
	result.tactic_values = tactic_values.duplicate(true)
	result.last_lineup_signature = last_lineup_signature
	result.weeks_since_match = weeks_since_match
	return result


# {
#   責務: [quantize: 保存する値を小数第3位に丸めます（読み直しても同じ値になるように）]
#   処理: [1: 1000倍して四捨五入し、1000で割る]
#   引数: [value: 丸める実数]
#   戻り値: [float: 丸めた値]
# }
static func quantize(value: float) -> float:
	return roundf(value * QUANTUM) / QUANTUM


# {
#   責務: [_value_map: 組または戦術の値の辞書を読みます]
#   処理: [1: 辞書かを確かめる; 2: 各項目の値を0〜100の実数として読み、組のキーの形式も確かめる; 3: 丸めた値で新しい辞書にする]
#   引数: [value: 読む値; is_pair: 組のキーとして形式を確かめるか]
#   戻り値: [Variant: 読めた辞書（不正ならnull）]
# }
static func _value_map(value: Variant, is_pair: bool) -> Variant:
	if not value is Dictionary:
		return null
	var result: Dictionary = {}
	for key: Variant in (value as Dictionary).keys():
		if not key is String:
			return null
		if is_pair and pair_ids(key as String).size() != 2:
			return null
		var number: Variant = _number_or_null((value as Dictionary)[key], 0.0, 100.0)
		if number == null:
			return null
		result[key as String] = quantize(number as float)
	return result


# {
#   責務: [_number_or_null: 有限な実数を範囲の中で読みます]
#   処理: [1: 数か確かめる; 2: 有限か・範囲の中か確かめる; 3: 実数で返す]
#   引数: [value: 読む値; low: 下限; high: 上限]
#   戻り値: [Variant: 実数（不正ならnull）]
# }
static func _number_or_null(value: Variant, low: float, high: float) -> Variant:
	if not (value is int or value is float) or not is_finite(value as float):
		return null
	var number: float = value as float
	return number if number >= low and number <= high else null


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok=false・state=null・理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: 失敗の結果]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "state": null, "error": message}
