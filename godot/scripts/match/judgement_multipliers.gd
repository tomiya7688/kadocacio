# {
#   責務: [JudgementMultipliers: 試合の入力の任意項目（judgement_multipliers）を開始時に検査し、判断の係数の表（JudgementTable）を作り、係数の掛け方を一か所に置きます]
#   フィールド: [INPUT_KEY: チームの入力の中の項目名; KEYS: 係数の名前（パスの受け手・サポートの動き・守備のカバー）; LIMITS: 係数の幅（±の割合）。cohesion_rules.json の judgement.strength はこの値を超えられない（読込で拒否）; PLAYER_IDS_KEY: 先発と控えの選手IDの項目名]
#   補足: [入力の形は、pass_receive が 出し手の選手ID → {受け手の選手ID: 係数}、support_move と defensive_cover が 選手ID → 係数 の辞書です。係数の入力がある時は player_ids（先発と控えの選手ID、記録と同じ順）が必要です。項目が無い入力は表を作らず、全ての係数は1.0です。能力値は書き換えません]
# }
class_name JudgementMultipliers
extends RefCounted

const INPUT_KEY: String = "judgement_multipliers"
const PLAYER_IDS_KEY: String = "player_ids"
const KEYS: Array[String] = ["pass_receive", "support_move", "defensive_cover"]
const LIMITS: Dictionary = {"pass_receive": 0.08, "support_move": 0.1, "defensive_cover": 0.1}
const LIMIT_TOLERANCE: float = 0.0000001


# {
#   責務: [read: チームの入力の係数を検査し、判断の表を作ります（項目が無ければ表は作らず成功）]
#   処理: [1: 項目が無ければ成功（表は空）; 2: 辞書でなければ失敗; 3: 名前・値・幅を検査する; 4: 選手IDの並びを検査する（先発と控えの数が一致すること）; 5: 検査を通った値から表を作る]
#   引数: [choice: チームの入力の辞書（judgement_multipliers と player_ids を任意に持つ）]
#   戻り値: [Dictionary: ok（成功の真偽）・table（JudgementTable。項目が無い時はnull）・error（失敗の理由。成功時は空文字）]
#   エラー: [辞書でない; 未知の名前; 数でない・NaN・無限大; 幅の外の値; 組の形式が不正; 選手IDの並びが無い・数が合わない]
# }
static func read(choice: Dictionary) -> Dictionary:
	if not choice.has(INPUT_KEY):
		return {"ok": true, "table": null, "error": ""}
	var source: Variant = choice[INPUT_KEY]
	if not source is Dictionary:
		return _failure("judgement_multipliersが辞書ではありません")
	var values: Dictionary = source as Dictionary
	for key: Variant in values.keys():
		if not KEYS.has(str(key)):
			return _failure("judgement_multipliersに未知の名前があります: " + str(key))
	var table: JudgementTable = JudgementTable.new()
	for name: String in KEYS:
		if not values.has(name):
			continue
		var group: Variant = values[name]
		if not group is Dictionary:
			return _failure("judgement_multipliersの項目が辞書ではありません: " + name)
		for key: Variant in (group as Dictionary).keys():
			var number: Variant = (group as Dictionary)[key]
			if name == "pass_receive":
				# パスは「出し手 → {受け手: 係数}」の入れ子で、IDに区切りの文字が入っても読み分けられます。
				if not number is Dictionary:
					return _failure("pass_receiveの値は受け手の辞書にしてください: " + str(key))
				var row: Dictionary = {}
				for receiver: Variant in (number as Dictionary).keys():
					var pass_value: Variant = (number as Dictionary)[receiver]
					var pass_error: String = _check_number(name, pass_value)
					if not pass_error.is_empty():
						return _failure(pass_error)
					row[str(receiver)] = pass_value as float
				table.pass_pairs[str(key)] = row
				continue
			var error: String = _check_number(name, number)
			if not error.is_empty():
				return _failure(error)
			if name == "support_move":
				table.support[str(key)] = number as float
			else:
				table.cover[str(key)] = number as float
	var ids_error: String = _check_player_ids(choice)
	if not ids_error.is_empty():
		return _failure(ids_error)
	return {"ok": true, "table": table, "error": ""}


# {
#   責務: [_check_number: 係数が数で、幅の中にあるかを検査します]
#   処理: [1: 数でなければ理由を返す; 2: 有限でなければ理由を返す; 3: 幅の外なら理由を返す]
#   引数: [name: 判断の名前; number: 係数]
#   戻り値: [String: 理由。正常なら空文字]
# }
static func _check_number(name: String, number: Variant) -> String:
	if not (number is int or number is float) or not is_finite(number as float):
		return "judgement_multipliersの値が数ではありません: " + name
	var limit: float = LIMITS[name] as float
	# 浮動小数の丸めで境界がずれないよう、極小の余裕を許します。
	if absf((number as float) - 1.0) > limit + LIMIT_TOLERANCE:
		return "judgement_multipliersの値が幅の外です: " + name
	return ""


# {
#   責務: [_check_player_ids: 係数の入力があるチームの選手IDの並びを検査します]
#   処理: [1: player_ids が辞書で、starters と bench の文字列の配列であることを確かめる; 2: 先発と控えの数が入力の records と一致することを確かめる]
#   引数: [choice: チームの入力の辞書]
#   戻り値: [String: 理由。正常なら空文字]
# }
static func _check_player_ids(choice: Dictionary) -> String:
	var ids: Variant = choice.get(PLAYER_IDS_KEY)
	if not ids is Dictionary:
		return "judgement_multipliersには player_ids（starters と bench の選手IDの並び）が必要です"
	var groups: Dictionary = ids as Dictionary
	for key: String in ["starters", "bench"]:
		var list: Variant = groups.get(key)
		if not list is Array:
			return "player_idsの " + key + " が配列ではありません"
		for item: Variant in list as Array:
			if not item is String or (item as String).is_empty():
				return "player_idsの " + key + " に空の選手IDがあります"
		var records: Variant = choice.get(key, [])
		if not records is Array or (records as Array).size() != (list as Array).size():
			return "player_idsの " + key + " の数が選手の記録と合いません"
	return ""


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: 表を作らず理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok=false・table=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "table": null, "error": message}


# {
#   責務: [apply: 判断の評価へ係数を掛けます（正の評価は掛け、負の評価は割って、係数が大きいほど良く評価されるようにします）]
#   処理: [1: 係数が1.0なら評価をそのまま返す; 2: 評価が0以上なら掛ける; 3: 負なら割る]
#   引数: [score: 判断の評価; multiplier: 係数]
#   戻り値: [float: 係数を掛けた評価]
#   補足: [係数が1.0の時は掛け算を通さず、ビット単位で同じ値を返します]
# }
static func apply(score: float, multiplier: float) -> float:
	if multiplier == 1.0:
		return score
	return score * multiplier if score >= 0.0 else score / multiplier
