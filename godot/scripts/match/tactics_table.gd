# {
#   責務: [MatchTacticsTable: 監督の戦術（入力の任意項目 tactics）を検査して、試合が引く係数の表を作ります]
#   フィールド: [META_KEY: チームのメタ情報の表の名前; PAYLOAD_KEY: 検査済みの戦術の辞書（変更の基になる）; REVISION_KEY: 戦術の版; PLAYER_*_KEY: 選手のメタ情報の係数の名前; shot_factor: シュートの効用の掛け率; risk_factor: パス・ドリブルの危険の掛け率; press_bonus: プレスの効用の加算; drain_factor: プレスの疲労の掛け率; rethink_factor: 判断の間隔の掛け率; line_shift: 守備ラインの進行度の加算; width_factor: 横の間隔の掛け率; key_opponent_id: 重点的に見る相手の選手ID; key_mark_bonus: マークの効用の加算; role_shifts: 選手IDから役割による進行度の加算]
#   補足: [表は試合の開始時と戦術の変更が有効になった時だけ作ります。試合中は数値を読むだけです。戦術が標準（全部0）の時は表を作らず、渡さない試合と同じ計算になります]
# }
class_name MatchTacticsTable
extends RefCounted

const INPUT_KEY: String = "tactics"
const META_KEY: String = "tactics_table"
const PAYLOAD_KEY: String = "tactics_payload"
const REVISION_KEY: String = "tactics_revision"
const SUBSTITUTION_KEY: String = "tactics_substitution_window"
const PLAYER_DRAIN_KEY: String = "tactics_press_drain"
const PLAYER_RETHINK_KEY: String = "tactics_rethink"
const PLAYER_ROLE_KEY: String = "tactics_role_shift"
const PLAYER_OUTSIDE_KEY: String = "tactics_outside_back"
const INHERITED_ROLE_KEY: String = "tactics_inherited_roles"
const DEFAULT_FORMATION: String = ""  # 空は「試合の初めの配置のまま」（陣形を変えない）
const LEVEL_KEYS: Array[String] = ["attack_mentality", "defensive_line", "width", "pressing", "tempo"]
const PAYLOAD_KEYS: Array[String] = ["formation_id", "attack_mentality", "defensive_line", "width", "pressing", "tempo",
	"key_opponent_player_id", "marking_mode", "role_overrides"]
const INPUT_KEYS: Array[String] = ["formation_id", "attack_mentality", "defensive_line", "width", "pressing", "tempo",
	"key_opponent_player_id", "marking_mode", "role_overrides", "revision"]

var shot_factor: float = 1.0
# 前へのパスの効用に足す量（攻撃の姿勢 × forward_pass_per_level。0なら変えません）。
var forward_pass_bonus: float = 0.0
var risk_factor: float = 1.0
var press_bonus: float = 0.0
var drain_factor: float = 1.0
var rethink_factor: float = 1.0
var line_shift: float = 0.0
# 保持中の中盤・前線の目標の前後のずれ（攻撃の姿勢 × attack.progress_per_level。0なら変えません）。
var attack_shift: float = 0.0
# 相手の保持中の中盤・前線の戻り位置のずれ（攻撃の姿勢 × attack.recover_per_level。正は前、0なら変えません）。
var recover_shift: float = 0.0
# 保持中に押し上げる外側の守備の人数（攻撃の姿勢が+2の時だけ2。0なら変えません）。
var outside_back_count: int = 0
# 外側の守備の押し上げの加算（攻撃の姿勢が+2の時は正、-2の時は負。それ以外は0）。
var outside_push: float = 0.0
# 守備ラインと攻撃の姿勢を足した加算の上限（limits.zone_total_max）。守備ラインの最大（±2 × 0.02）の2倍の0.08を超えない幅です。
var total_shift_max: float = 0.08
var width_factor: float = 1.0
var key_opponent_id: String = ""
var key_mark_bonus: float = 0.0
# 重点の相手に寄る味方の人数（近い順に、この人数までが寄ります）。
var key_marker_count: int = 2
var role_shifts: Dictionary = {}


# {
#   責務: [posture_shift: 選手の攻撃の姿勢によるずれ（進行度）を返します。中盤・前線は保持中なら保持の加算、相手の保持中なら戻りの加算。押し上げの印の外側の守備は、両方の局面で押し上げ（-2なら引き下げ）]
#   処理: [1: 中盤・前線なら局面に応じた加算を返す; 2: 押し上げの印があれば押し上げの加算を返す; 3: それ以外は0]
#   引数: [player: 選手; has_possession: 自チームが保持しているか]
#   戻り値: [float: 進行度のずれ（標準の戦術では0）]
# }
func posture_shift(player: PlayerState, has_possession: bool) -> float:
	var slot: String = str(player.definition.slot[0])
	if slot == "MF" or slot == "FW":
		return attack_shift if has_possession else recover_shift
	if player.has_meta(PLAYER_OUTSIDE_KEY):
		return outside_push
	return 0.0


# {
#   責務: [of: チームに付いた戦術の表を返します（標準か入力が無い時はnull）]
#   処理: [1: チームのメタ情報に表が無ければnullを返す; 2: あれば表を返す]
#   引数: [team: 試合のチーム]
#   戻り値: [MatchTacticsTable: 表。無い時はnull]
# }
static func of(team: TeamState) -> MatchTacticsTable:
	if team == null or not team.has_meta(META_KEY):
		return null
	return team.get_meta(META_KEY) as MatchTacticsTable


# {
#   責務: [read: 試合の入力のチームの tactics 項目を検査し、検査済みの戦術の辞書を返します（無い時は空の辞書）]
#   処理: [1: 項目が無ければ ok で空を返す; 2: 辞書でなければ拒否; 3: 未知の名前・範囲外・型の違いを拒否; 4: 既定値を埋めた辞書を返す]
#   引数: [choice: チームの入力の辞書]
#   戻り値: [Dictionary: ok（成功の真偽）・payload（検査済みの戦術。無い時は空）・revision（入力の版。無い時は0）・error（失敗の理由）]
#   エラー: [辞書でない; 未知の名前; 数でない・範囲外; 陣形が既存にない; 役割・マークの値が不正]
# }
static func read(choice: Dictionary) -> Dictionary:
	if not choice.has(INPUT_KEY):
		return {"ok": true, "payload": {}, "revision": 0, "error": ""}
	var source: Variant = choice[INPUT_KEY]
	if not source is Dictionary:
		return _failure("tacticsが辞書ではありません")
	var values: Dictionary = source as Dictionary
	for key: Variant in values.keys():
		if not INPUT_KEYS.has(str(key)):
			return _failure("tacticsに未知の名前があります: " + str(key))
	var revision: Variant = values.get("revision", 0)
	if not _is_count(revision):
		return _failure("tactics.revisionは0以上の整数にしてください")
	var checked: Dictionary = normalize(_without_revision(values))
	if not (checked["ok"] as bool):
		return checked
	return {"ok": true, "payload": checked["payload"], "revision": int(revision as float), "error": ""}


# {
#   責務: [normalize: 変更後の戦術の辞書を検査します（変更の入口と入力の両方で使う）]
#   処理: [1: 未知の名前・範囲外を拒否; 2: 既定値を埋めた辞書を返す]
#   引数: [payload: 戦術の辞書（部分的でもよい）]
#   戻り値: [Dictionary: ok・payload（既定値を埋めた辞書）・error]
# }
static func normalize(payload: Dictionary) -> Dictionary:
	var result: Dictionary = _default_payload()
	for key: Variant in payload.keys():
		if not PAYLOAD_KEYS.has(str(key)):
			return _failure("tacticsに未知の名前があります: " + str(key))
		var error: String = _check_field(str(key), payload[key])
		if not error.is_empty():
			return _failure(error)
		if str(key) in LEVEL_KEYS:
			result[str(key)] = int(payload[key] as float)
		elif str(key) == "role_overrides":
			result[str(key)] = (payload[key] as Dictionary).duplicate(true)
		else:
			result[str(key)] = payload[key]
	return {"ok": true, "payload": result, "revision": 0, "error": ""}


# {
#   責務: [_without_revision: 入力の辞書から版の項目を外した複製を返します]
#   引数: [values: 入力の辞書]
#   戻り値: [Dictionary: 版以外の項目の複製]
# }
static func _without_revision(values: Dictionary) -> Dictionary:
	var copy: Dictionary = values.duplicate(true)
	copy.erase("revision")
	return copy


# {
#   責務: [check_roster: 選手IDと役割の参照先（自チーム・相手チーム）が名簿の内にあるかを確かめます]
#   処理: [1: 相手の選手の指定が相手の名簿の内か確かめる; 2: 役割を変える選手が自チームの先発か確かめ、GKでないかを確かめる; 3: 役割を変える先発の役割の名前が既存か確かめる]
#   引数: [payload: 検査済みの戦術; own_ids: 自チームの名簿（先発と控え）; opponent_ids: 相手の名簿; starter_roles: 自チーム先発の選手ID→元の役割]
#   戻り値: [String: 問題の説明。無ければ空文字]
# }
static func check_roster(payload: Dictionary, own_ids: Array, opponent_ids: Array, starter_roles: Dictionary) -> String:
	var key_id: String = str(payload.get("key_opponent_player_id", ""))
	if not key_id.is_empty() and not opponent_ids.has(key_id):
		return "key_opponent_player_idは相手の名簿にありません: " + key_id
	var overrides: Dictionary = payload.get("role_overrides", {}) as Dictionary
	for player_id: Variant in overrides.keys():
		if not starter_roles.has(str(player_id)):
			return "role_overridesの選手は自チームの先発にいません: " + str(player_id)
		var natural: String = str(starter_roles[str(player_id)])
		if not TacticsCoefficients.ROLES.has(natural):
			return "GKの役割は変更できません: " + str(player_id)
	return ""


# {
#   責務: [build: 検査済みの戦術の辞書から係数の表を作ります（標準の時はnull）]
#   処理: [1: 係数を読み、読めなければ失敗する; 2: 水準を掛け率と加算へ変える; 3: 役割の変更を進行度の加算へ変える; 4: 全部が標準なら表を作らない]
#   引数: [payload: 検査済みの戦術の辞書; starter_roles: 自チーム先発の選手ID→元の役割]
#   戻り値: [Dictionary: ok・table（表。標準の時はnull）・error]
# }
static func build(payload: Dictionary, starter_roles: Dictionary) -> Dictionary:
	var loaded: Dictionary = TacticsCoefficients.load_rules()
	if not (loaded["ok"] as bool):
		return _failure(str(loaded["error"]))
	var rules: Dictionary = loaded["rules"] as Dictionary
	var table: MatchTacticsTable = MatchTacticsTable.new()
	var mentality: int = int(payload.get("attack_mentality", 0) as float)
	var line: int = int(payload.get("defensive_line", 0) as float)
	var width: int = int(payload.get("width", 0) as float)
	var pressing: int = int(payload.get("pressing", 0) as float)
	var tempo: int = int(payload.get("tempo", 0) as float)
	table.shot_factor = 1.0 + mentality * (rules["mentality"]["shot_per_level"] as float)
	table.forward_pass_bonus = mentality * (rules["mentality"]["forward_pass_per_level"] as float)
	table.risk_factor = 1.0 - mentality * (rules["mentality"]["risk_per_level"] as float)
	table.press_bonus = pressing * (rules["pressing"]["press_utility_per_level"] as float)
	# 疲労の掛け率: 上げる時と下げる時で別の係数を使います（標準の0では1.0のまま）。
	var drain_rate: float = rules["pressing"]["drain_up_per_level"] as float if pressing > 0 else rules["pressing"]["drain_down_per_level"] as float
	table.drain_factor = 1.0 + pressing * drain_rate
	table.rethink_factor = 1.0 - tempo * (rules["tempo"]["redecision_per_level"] as float)
	table.line_shift = line * (rules["defensive_line"]["progress_per_level"] as float)
	var attack_rules: Dictionary = rules["attack"] as Dictionary
	table.attack_shift = mentality * (attack_rules["progress_per_level"] as float)
	table.recover_shift = mentality * (attack_rules["recover_per_level"] as float)
	# 外側の守備の押し上げは攻撃の姿勢が+2の時だけ（人数は定数の上限まで）。
	# 外側の守備の押し上げ・引き下げは攻撃の姿勢が±2の時だけ（+2は押し上げ、-2は引き下げ。両方の局面で効きます）。
	table.outside_back_count = int(attack_rules["outside_back_count"] as float) if absi(mentality) == 2 else 0
	table.outside_push = (attack_rules["outside_back_push"] as float) * (1.0 if mentality > 0 else -1.0) if absi(mentality) == 2 else 0.0
	table.total_shift_max = rules["limits"]["zone_total_max"] as float
	table.width_factor = 1.0 + width * (rules["width"]["spacing_per_level"] as float)
	var mode: String = str(payload.get("marking_mode", "none"))
	var key_id: String = str(payload.get("key_opponent_player_id", ""))
	table.key_opponent_id = key_id
	var marking_rules: Dictionary = rules["marking"]["key_utility"] as Dictionary
	table.key_mark_bonus = (marking_rules.get(mode, 0.0) as float) if not key_id.is_empty() else 0.0
	table.key_marker_count = int(rules["marking"]["max_markers"] as float)
	var role_rules: Dictionary = rules["role"]["progress_per_role"] as Dictionary
	var overrides: Dictionary = payload.get("role_overrides", {}) as Dictionary
	for player_id: Variant in overrides.keys():
		var natural: String = str(starter_roles.get(str(player_id), ""))
		var shift: float = (role_rules.get(str(overrides[player_id]), 0.0) as float) - (role_rules.get(natural, 0.0) as float)
		if shift != 0.0:
			table.role_shifts[str(player_id)] = shift
	if table.is_neutral():
		return {"ok": true, "table": null, "error": ""}
	return {"ok": true, "table": table, "error": ""}


# {
#   責務: [is_neutral: 表の全ての係数が標準（渡さない試合と同じ計算）かを返します]
#   処理: [1: 掛け率が1、加算が0かを確かめる; 2: 役割の加算が無いか確かめる]
#   引数: []
#   戻り値: [bool: 全部標準ならtrue]
# }
func is_neutral() -> bool:
	return shot_factor == 1.0 and risk_factor == 1.0 and press_bonus == 0.0 and drain_factor == 1.0 \
		and forward_pass_bonus == 0.0 and rethink_factor == 1.0 and line_shift == 0.0 and attack_shift == 0.0 and recover_shift == 0.0 and outside_back_count == 0 and outside_push == 0.0 and width_factor == 1.0 and key_mark_bonus == 0.0 and role_shifts.is_empty()


# {
#   責務: [attach: チームと選手に表を付け直します（変更が有効になった時だけ呼びます）]
#   処理: [1: 旧い表と選手の係数を外す; 2: 検査済みの辞書と版をチームに付ける; 3: 表があれば、チームに表を付けて選手ごとの係数（プレス・判断・役割）を付ける]
#   引数: [team: 試合のチーム; table: 表（標準の時はnull）; payload: 検査済みの戦術の辞書; revision: 戦術の版]
#   戻り値: [void]
#   副作用: [チームと選手のメタ情報を書き換えます（試合の保存項目は変えません）。形状のキャッシュは呼出し側が空にします]
# }
static func attach(team: TeamState, table: MatchTacticsTable, payload: Dictionary, revision: int) -> void:
	# 交代で引き継いだ役割は、表を作り直しても残します（引き継ぎがあるのに表が無い時は、加算だけの表を作ります）。
	var inherited: Dictionary = team.get_meta(INHERITED_ROLE_KEY, {}) as Dictionary
	if table == null and not inherited.is_empty():
		table = MatchTacticsTable.new()
	if table != null:
		for player_id: Variant in inherited.keys():
			table.role_shifts[str(player_id)] = inherited[player_id] as float
	team.set_meta(PAYLOAD_KEY, payload.duplicate(true))
	team.set_meta(REVISION_KEY, revision)
	if team.has_meta(META_KEY):
		team.remove_meta(META_KEY)
	for player: PlayerState in team.players:
		_clear_player(player)
	if table != null:
		team.set_meta(META_KEY, table)
		for player: PlayerState in team.players:
			attach_player(player, table)
		# 押し上げの印は、選手が既に居る時（戦術の変更の時）だけ付きます（作成時は空なので何もしません）。
		if table.outside_back_count > 0:
			mark_outside_backs(team, table)


# {
#   責務: [inherit_role: 交代で入る選手が、退く選手の役割の加算を引き継ぎます]
#   処理: [1: 表が無いか、退く選手に役割の加算が無ければ何もしない; 2: 入る選手の加算として同じ値を表とチームの引き継ぎの記録へ入れる]
#   引数: [team: 試合のチーム; outgoing: 退く選手; incoming: 入る選手（判断の選手IDを付けた後に呼びます）]
#   戻り値: [void]
#   副作用: [表の役割の加算とチームの引き継ぎの記録を書き換えます]
#   補足: [陣形の役割は席（記録の配置）で決まるため、入る選手は退く選手と同じ役割になります。指定の役割は先発だけに効きます。]
# }
static func inherit_role(team: TeamState, outgoing: PlayerState, incoming: PlayerState) -> void:
	var table: MatchTacticsTable = of(team)
	if table == null:
		return
	var outgoing_id: String = outgoing.get_meta(JudgementTable.PLAYER_META_KEY, "") as String
	var incoming_id: String = incoming.get_meta(JudgementTable.PLAYER_META_KEY, "") as String
	if not table.role_shifts.has(outgoing_id) or incoming_id.is_empty():
		return
	var inherited: Dictionary = (team.get_meta(INHERITED_ROLE_KEY, {}) as Dictionary).duplicate()
	inherited[incoming_id] = table.role_shifts[outgoing_id] as float
	team.set_meta(INHERITED_ROLE_KEY, inherited)
	table.role_shifts[incoming_id] = inherited[incoming_id] as float


# {
#   責務: [attach_player: 選手に係数を付けます（交代で入る選手も同じ係数を受けます）]
#   処理: [1: 表が無ければ何もしない; 2: プレスの疲労・判断の間隔の掛け率を付ける; 3: 選手IDに役割の加算があれば付ける]
#   引数: [player: 試合の選手; table: チームの表]
#   戻り値: [void]
#   副作用: [選手のメタ情報を書き換えます]
# }
static func attach_player(player: PlayerState, table: MatchTacticsTable) -> void:
	if table == null:
		return
	player.set_meta(PLAYER_DRAIN_KEY, table.drain_factor)
	player.set_meta(PLAYER_RETHINK_KEY, table.rethink_factor)
	var player_id: String = player.get_meta(JudgementTable.PLAYER_META_KEY, "") as String
	if table.role_shifts.has(player_id):
		player.set_meta(PLAYER_ROLE_KEY, table.role_shifts[player_id] as float)


# {
#   責務: [mark_outside_backs: 外側の守備の選手に押し上げの印を付けます（攻撃の姿勢が±2の時だけ）]
#   処理: [1: 退いていない守備の選手を集める; 2: 中央（slot[2]の0.5）からの横の離れが大きい順、同じなら選手IDの順に並べる; 3: 先頭から外側の人数ぶんに印を付ける（中央の二人は外れる）]
#   引数: [team: 試合のチーム; table: チームの表（押し上げの人数が1以上）]
#   戻り値: [void]
#   副作用: [選手のメタ情報へ押し上げの印を書き込みます]
#   補足: [slot[2]は0から1で中央が0.5のため、左右の外側を同じ強さで選びます。印の付け直しは refresh_outside_backs が行います。]
# }
static func mark_outside_backs(team: TeamState, table: MatchTacticsTable) -> void:
	var backs: Array[PlayerState] = []
	for player: PlayerState in team.players:
		if player.definition.slot[0] == "DF" and not player.sent_off:
			backs.append(player)
	backs.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		var wa: float = absf((a.definition.slot[2] as float) - 0.5)
		var wb: float = absf((b.definition.slot[2] as float) - 0.5)
		return wa > wb or (wa == wb and a.identity < b.identity))
	for index: int in mini(table.outside_back_count, backs.size()):
		backs[index].set_meta(PLAYER_OUTSIDE_KEY, true)


# {
#   責務: [refresh_outside_backs: 退場や交代の後に、出場中の守備だけで外側の押し上げの印を付け直します]
#   処理: [1: 表が無いか押し上げの人数が0なら何もしない; 2: 全選手から押し上げの印を外す（退場した選手に残さない）; 3: mark_outside_backs で出場中の守備に印を付ける（交代で入った選手も対象）]
#   引数: [team: 試合のチーム]
#   戻り値: [void]
#   副作用: [選手のメタ情報の押し上げの印を書き換えます]
#   補足: [印が無い時（標準の戦術・押し上げ0）は何も書かないため、1ビットも変わりません。]
# }
static func refresh_outside_backs(team: TeamState) -> void:
	var table: MatchTacticsTable = of(team)
	if table == null or table.outside_back_count <= 0:
		return
	for player: PlayerState in team.players:
		if player.has_meta(PLAYER_OUTSIDE_KEY):
			player.remove_meta(PLAYER_OUTSIDE_KEY)
	mark_outside_backs(team, table)


# {
#   責務: [_clear_player: 選手から戦術の係数を外します]
#   引数: [player: 試合の選手]
#   戻り値: [void]
#   副作用: [選手のメタ情報から戦術の係数を消します]
# }
static func _clear_player(player: PlayerState) -> void:
	for key: String in [PLAYER_DRAIN_KEY, PLAYER_RETHINK_KEY, PLAYER_ROLE_KEY, PLAYER_OUTSIDE_KEY]:
		if player.has_meta(key):
			player.remove_meta(key)


# {
#   責務: [_check_field: 一つの項目の型と幅を検査します]
#   処理: [1: 水準は整数で-2..2; 2: 陣形は既存の名前; 3: マークの型は既知; 4: 重点の相手は文字列; 5: 役割の辞書は既存の役割名]
#   引数: [name: 項目名; value: 値]
#   戻り値: [String: 問題の説明。無ければ空文字]
# }
static func _check_field(name: String, value: Variant) -> String:
	if name in LEVEL_KEYS:
		if not _is_integer(value) or int(value as float) < -2 or int(value as float) > 2:
			return "tacticsの水準は-2..2の整数にしてください: " + name
		return ""
	if name == "formation_id":
		if not value is String or ((value as String) != "" and not TacticsCoefficients.formation_names().has(value as String)):
			return "陣形が既存の名前にありません: " + str(value)
		return ""
	if name == "marking_mode":
		if not value is String or not TacticsCoefficients.MARKING_MODES.has(value as String):
			return "marking_modeが不正です: " + str(value)
		return ""
	if name == "key_opponent_player_id":
		if not value is String:
			return "key_opponent_player_idは文字列にしてください"
		return ""
	if name == "role_overrides":
		if not value is Dictionary:
			return "role_overridesは辞書にしてください"
		for player_id: Variant in (value as Dictionary).keys():
			if str((value as Dictionary)[player_id]) not in TacticsCoefficients.ROLES:
				return "role_overridesの役割が既存の名前ではありません: " + str(player_id)
		return ""
	return "tacticsに未知の名前があります: " + name


# {
#   責務: [is_standard_input: 試合の入力の戦術が標準（全部0・陣形は変えない）かを返します]
#   処理: [1: 入力に戦術の項目が無ければ偽; 2: 検査済みの辞書が既定値と一致すれば真]
#   引数: [choice: 一チームの試合の入力]
#   戻り値: [bool: 戦術の項目があり、標準と同じ値なら真]
#   補足: [真の入力は試合の状態に残さないため、戦術を渡さない試合と同じ状態（ハッシュ）になります]
# }
static func is_standard_input(choice: Dictionary) -> bool:
	if not choice.has(INPUT_KEY):
		return false
	var read_result: Dictionary = read(choice)
	return (read_result["ok"] as bool) and (read_result["payload"] as Dictionary) == _default_payload()


# {
#   責務: [_default_payload: 既定値（標準の戦術）の辞書を返します]
#   戻り値: [Dictionary: 既定値を埋めた戦術の辞書]
# }
static func _default_payload() -> Dictionary:
	return {"formation_id": DEFAULT_FORMATION, "attack_mentality": 0, "defensive_line": 0, "width": 0, "pressing": 0,
		"tempo": 0, "key_opponent_player_id": "", "marking_mode": "none", "role_overrides": {}}


# {
#   責務: [_failure: 失敗の戻り値を作ります]
#   引数: [message: 理由]
#   戻り値: [Dictionary: ok=false・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "payload": {}, "revision": 0, "table": null, "error": message}


# {
#   責務: [_is_integer: 整数として扱える数（intかfloatの整数値）かを返します]
#   引数: [value: 判定する値]
#   戻り値: [bool: 整数ならtrue]
# }
static func _is_integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value as float) and (value as float) == floorf(value as float)


# {
#   責務: [_is_count: 0以上の整数かを返します]
#   引数: [value: 判定する値]
#   戻り値: [bool: 0以上の整数ならtrue]
# }
static func _is_count(value: Variant) -> bool:
	return _is_integer(value) and (value as float) >= 0.0
