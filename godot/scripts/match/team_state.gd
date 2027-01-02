class_name TeamState
extends RefCounted
## One match-local roster and totals; team files/definitions are never mutated.

# {
#   責務: [BASE_TACTICS: 戦術ごとの陣形・守備・判断の係数表を保持します]
#   補足: [Pythonのscripts/core/settings.pyのTACTICSのうち、基本の五戦術と同じ数値です。NO_INSTRUCTIONとRANDOMの表はtactical_settingsから参照されない（基本戦術以外は選手個人の戦術かBALANCEを使う）ため移していません。labelは日本語の表示名です]
# }
# 控えの記録に付ける判断の選手IDの名前（交代で入る選手の係数を引く鍵）。
const BENCH_ID_KEY: String = "judgement_player_id"
const BASE_TACTIC_KEYS: Array[String] = ["ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND"]
const BASE_TACTICS: Dictionary = {
	"ULTRA_ATTACK": {"label": "超攻撃的", "speed": 1.08, "press": 1.38, "width": 1.10, "retreat": 0.70, "push": 1.00, "press_trigger": 1.00,
		"shoot_distance": 245.0, "shot_bias": 1.30, "pass_forward": 0.88, "dribble": 0.38, "bias": 0.035, "freedom": 1.35, "pressers": 3.0, "lateral": 0.62},
	"ATTACK": {"label": "攻撃的", "speed": 1.04, "press": 1.20, "width": 1.05, "retreat": 0.80, "push": 0.90, "press_trigger": 0.86,
		"shoot_distance": 225.0, "shot_bias": 1.15, "pass_forward": 0.74, "dribble": 0.31, "bias": 0.018, "freedom": 1.18, "pressers": 2.0, "lateral": 0.56},
	"BALANCE": {"label": "バランス", "speed": 1.00, "press": 1.00, "width": 1.00, "retreat": 0.90, "push": 0.78, "press_trigger": 0.68,
		"shoot_distance": 205.0, "shot_bias": 1.00, "pass_forward": 0.62, "dribble": 0.25, "bias": 0.0, "freedom": 1.00, "pressers": 2.0, "lateral": 0.50},
	"DEFEND": {"label": "防御的", "speed": 0.97, "press": 0.86, "width": 0.95, "retreat": 1.00, "push": 0.65, "press_trigger": 0.50,
		"shoot_distance": 188.0, "shot_bias": 0.86, "pass_forward": 0.52, "dribble": 0.18, "bias": -0.018, "freedom": 0.84, "pressers": 1.0, "lateral": 0.46},
	"ULTRA_DEFEND": {"label": "超防御的", "speed": 0.94, "press": 0.72, "width": 0.90, "retreat": 1.08, "push": 0.52, "press_trigger": 0.36,
		"shoot_distance": 170.0, "shot_bias": 0.72, "pass_forward": 0.42, "dribble": 0.12, "bias": -0.035, "freedom": 0.70, "pressers": 1.0, "lateral": 0.42},
}

# {
#   責務: [venue_role: チームの会場役割（HOME・AWAY・NEUTRAL）を保持し、所属選手の身体状態へ写します]
#   フィールド: [venue_role: 既定はNEUTRAL。試合開始時にMatchSetup.apply_venue_rolesが会場区分から設定します]
#   補足: [Pythonのteam.venue_roleと同じ値です。交代で入る選手も、退場者ではなくこの値を引き継ぎます]
# }
var venue_role: String = "NEUTRAL"
var choice: Dictionary
var side: String
var direction: int
var players: Array[PlayerState] = []
var bench: Array = []
var definitions: Array[PlayerDefinition] = []
# 陣形を変えた後の席ごとの配置は、メタ情報（SEAT_CELLS_KEY）に置きます（状態の比較の対象にしないため、変数は足しません）。
const SEAT_CELLS_KEY: String = "tactics_seat_cells"
var score: int = 0
var shots: int = 0
var possession: float = 0.0
var tactic: String
var manager_next_review: float = 0.0
# 陣形ゾーンの手前と奥（Pythonのzone_nearとzone_far。0..10の目盛り）と、チーム全体の戦術への忠実さ（0..1）。
var zone_near: float = 3.0
var zone_far: float = 7.0
var tactical_discipline: float = 0.5
# 監督判断が書き込む交代・戦術の待ち（書き込みは#131、適用はSubstitutionSystem）。
var substitutions_used: int = 0
var substituted_out: Array[PlayerState] = []
var pending_tactic: Variant = null
var pending_substitution: Variant = null
var manager_last_change: float = -9999.0
var manager_tactic_changes: int = 0


func _init(source: Dictionary, team_side: String, team_direction: int, rng: ObservedMatchRandom) -> void:
	choice = source.duplicate(true)
	# 標準の戦術（全部0）の入力は状態に残しません（渡さない試合と同じ状態・同じハッシュになります）。
	if MatchTacticsTable.is_standard_input(choice):
		choice.erase(MatchTacticsTable.INPUT_KEY)
	side = team_side
	direction = team_direction
	tactic = choice.get("tactic", "BALANCE") as String
	zone_near = choice.get("zone_near", 3) as float
	zone_far = choice.get("zone_far", 7) as float
	tactical_discipline = maxf(0.0, minf(1.0, choice.get("tactical_discipline", 0.5) as float))
	for record: Dictionary in choice["starters"] as Array:
		definitions.append(TeamPayloadDecoder.decode_record(record, choice.get("tactical_discipline", 0.5) as float))
	# 判断の係数の入力は試合の開始時に一度だけ検査し、表をメタ情報に付けます（入力が無ければ何も付けません）。
	var judgement: Dictionary = JudgementMultipliers.read(choice)
	if (judgement["ok"] as bool) and judgement["table"] != null:
		set_meta(JudgementTable.META_KEY, judgement["table"])
	# 監督の陣形は、選手を作る前に先発の配置へ反映します（空なら初めの配置のまま）。
	_apply_initial_formation()
	reset_roster(rng)
	# 監督の戦術の入力も試合の開始時に一度だけ検査し、表と版をメタ情報に付けます（入力が無ければ何も付けません）。
	_attach_tactics_input()


# {
#   責務: [bind_judgement_id: 交代で入る選手に、控えの記録に付いた選手IDを判断の表の鍵として付けます]
#   処理: [1: 控えの記録に判断の選手IDが無ければ何もしない（判断の表が無いチーム）; 2: 記録の選手IDを選手に付ける。並びの番号は使わない（交代で控えが詰まっても他の選手の係数を引かない）]
#   引数: [player: 入る選手; reserve: 入る控えの記録（reset_roster で選手IDを付けたもの）]
#   戻り値: [void: 返り値はありません]
#   副作用: [選手のメタ情報を書き換えます（試合の保存項目は変わりません）]
# }
static func bind_judgement_id(player: PlayerState, reserve: Dictionary) -> void:
	if reserve.has(BENCH_ID_KEY):
		JudgementTable.bind_player(player, str(reserve[BENCH_ID_KEY]))


# {
#   責務: [_player_id_list: 入力の選手IDの並び（starters か bench）を返します（無ければ空）]
#   処理: [1: player_ids が辞書で、指定の項目が配列なら返す; 2: 無ければ空の配列を返す]
#   引数: [group: "starters" か "bench"]
#   戻り値: [Array: 選手IDの並び]
# }
func _player_id_list(group: String) -> Array:
	var ids: Variant = choice.get("player_ids")
	if not ids is Dictionary:
		return []
	var list: Variant = (ids as Dictionary).get(group)
	return list as Array if list is Array else []


func reset_roster(rng: ObservedMatchRandom) -> void:
	players.clear()
	bench = (choice.get("bench", []) as Array).duplicate(true)
	# 控えの記録に判断の選手IDを付けます（並びの番号ではなく記録自体が持つので、交代で控えが減っても取り違えません）。
	var bench_ids: Array = _player_id_list("bench")
	for index: int in mini(bench_ids.size(), bench.size()):
		(bench[index] as Dictionary)[BENCH_ID_KEY] = str(bench_ids[index])
	for index: int in definitions.size():
		var player: PlayerState = PlayerState.new(definitions[index], side, index, direction, rng, tactic)
		# 生成直後に、所属チームの会場役割を選手の身体状態へ写します（Pythonのplayer.venue_role = team.venue_roleと同じ）。
		player.body.venue_role = venue_role
		var starter_ids: Array = _player_id_list("starters")
		if index < starter_ids.size():
			JudgementTable.bind_player(player, str(starter_ids[index]))
		players.append(player)
	assign_zone_ranks()
	# 開始時に選手を作り直すため、戦術の係数はここで選手へ付け直します（表が無ければ何もしません）。
	var tactics: MatchTacticsTable = MatchTacticsTable.of(self)
	if tactics != null:
		for player: PlayerState in players:
			MatchTacticsTable.attach_player(player, tactics)
		# 外側の守備の押し上げの印は、選手を作った後でなければ付けられません。
		if tactics.outside_back_count > 0:
			MatchTacticsTable.mark_outside_backs(self, tactics)


# {
#   責務: [_attach_tactics_input: 入力の戦術（tactics）を検査して、表と版をチームに付けます]
#   処理: [1: 入力が無い・標準の辞書なら版だけ付ける; 2: 検査に失敗したら何も付けない（呼出し側の検査で拒否済み）; 3: 表を作って付ける]
#   引数: []
#   戻り値: [void]
#   副作用: [チームのメタ情報（表・検査済みの辞書・版）を書き換えます]
# }
func _attach_tactics_input() -> void:
	var read: Dictionary = MatchTacticsTable.read(choice)
	if not (read["ok"] as bool) or (read["payload"] as Dictionary).is_empty():
		return
	var payload: Dictionary = read["payload"] as Dictionary
	var built: Dictionary = MatchTacticsTable.build(payload, starter_roles())
	if not (built["ok"] as bool):
		return
	MatchTacticsTable.attach(self, built["table"] as MatchTacticsTable, payload, read["revision"] as int)


# {
#   責務: [roster_ids: 先発と控えの選手IDの並びを返します（戦術の名簿の照合に使います）]
#   処理: [1: 入力の player_ids から先発の並びを読む; 2: 控えの並びを後ろへ足す]
#   引数: []
#   戻り値: [Array: 選手IDの文字列の並び]
# }
func roster_ids() -> Array:
	var result: Array = []
	for value: Variant in _player_id_list("starters"):
		result.append(str(value))
	for value: Variant in _player_id_list("bench"):
		result.append(str(value))
	return result


# {
#   責務: [starter_roles: 先発の選手IDから、元の守備位置（FW・MF・DF・GK）を返します]
#   処理: [1: 先発の選手IDと定義を先頭から組にする; 2: 定義の陣形の役割（slotの先頭）を入れる]
#   引数: []
#   戻り値: [Dictionary: 選手ID → 元の役割]
# }
func starter_roles() -> Dictionary:
	var roles: Dictionary = {}
	var starter_ids: Array = _player_id_list("starters")
	for index: int in mini(starter_ids.size(), definitions.size()):
		roles[str(starter_ids[index])] = definitions[index].slot[0] as String
	return roles


# {
#   責務: [seat_roles_for_cells: 今ピッチにいる選手（席の順）と、指定の席の配置から、役割の辞書を作ります]
#   処理: [1: 席の順に選手の判断IDと配置を組にする; 2: 配置のYから役割（TeamPayloadDecoder.role）を入れる]
#   引数: [cells: 席の順の配置（Vector2i）の並び]
#   戻り値: [Dictionary: 選手ID → 配置後の役割]
#   補足: [陣形を変える前に役割を確かめるため、定義を書き換えずに使います。交代で入った選手も、その席の役割になります]
# }
func seat_roles_for_cells(cells: Array) -> Dictionary:
	var roles: Dictionary = {}
	for index: int in mini(players.size(), cells.size()):
		var player_id: String = players[index].get_meta(JudgementTable.PLAYER_META_KEY, "") as String
		if not player_id.is_empty():
			roles[player_id] = TeamPayloadDecoder.role((cells[index] as Vector2i).y)
	return roles


# {
#   責務: [live_roster_ids: 今の試合で使える選手ID（ピッチの選手と、まだ控えにいる選手）を返します]
#   処理: [1: 席の順にピッチの選手の判断IDを集める; 2: 控えの記録に残っているIDを足す（退いた選手は含まない）]
#   引数: []
#   戻り値: [Array: 選手IDの文字列の並び]
#   補足: [交代で退いた選手は、役割の指定や重点の相手として選べません]
# }
func live_roster_ids() -> Array:
	var result: Array = on_pitch_ids()
	for record: Variant in bench:
		var bench_id: String = str((record as Dictionary).get(BENCH_ID_KEY, ""))
		if not bench_id.is_empty():
			result.append(bench_id)
	return result


# {
#   責務: [on_pitch_ids: 今ピッチにいる選手（席の順）の判断IDを返します]
#   処理: [1: 席の順に選手のメタ情報の判断IDを集める; 2: 無い選手は飛ばす]
#   引数: []
#   戻り値: [Array: 選手IDの文字列の並び（退場者も席に残るので、席の数と一致します）]
# }
func on_pitch_ids() -> Array:
	var result: Array = []
	for player: PlayerState in players:
		var player_id: String = player.get_meta(JudgementTable.PLAYER_META_KEY, "") as String
		if not player_id.is_empty():
			result.append(player_id)
	return result


# {
#   責務: [formation_cells: 陣形の変更の計画に使う、席の順の配置を返します]
#   処理: [1: 陣形を変えた後の席の配置があればそれを返す; 2: 無ければ定義の配置（席の順）を返す]
#   引数: []
#   戻り値: [Array: 席の順の配置（Vector2i）の並び]
# }
func formation_cells() -> Array:
	var seat_cells: Array = seat_cell_list()
	if not seat_cells.is_empty():
		return seat_cells.duplicate()
	return TacticsFormation.cells_of(definitions)


# {
#   責務: [seat_cell_list: 陣形を変えた後の席ごとの配置を返します（交代で入る選手が受け継ぐ配置）]
#   処理: [1: メタ情報の配置を複製して返す; 2: 無ければ空の配列]
#   引数: []
#   戻り値: [Array: 席の順の配置（Vector2i）の並び。陣形を変えていない時は空]
# }
func seat_cell_list() -> Array:
	return (get_meta(SEAT_CELLS_KEY, []) as Array).duplicate()


# {
#   責務: [apply_formation_cells: 計画した席の配置を、今の選手と定義へ書き込み、ゾーンの順番を作り直します]
#   処理: [1: 席の配置を保持する; 2: 定義と今の選手の定義へ配置・役割を書く; 3: ゾーンの順番を作り直す]
#   引数: [cells: 席の順の配置（Vector2i）の並び]
#   戻り値: [void]
#   副作用: [席の配置（メタ情報）・定義・選手の定義・選手のzone_rankを書き換えます]
# }
func apply_formation_cells(cells: Array) -> void:
	set_meta(SEAT_CELLS_KEY, cells.duplicate())
	TacticsFormation.apply_plan(definitions, cells)
	var seat_definitions: Array = []
	for player: PlayerState in players:
		seat_definitions.append(player.definition)
	TacticsFormation.apply_plan(seat_definitions, cells)
	assign_zone_ranks()


# {
#   責務: [_apply_initial_formation: 入力の陣形（formation_id）があれば、試合の初めの先発の配置へ反映します]
#   処理: [1: 入力の戦術から陣形名を読む; 2: 空なら何もしない; 3: 計画を作り、成功した時だけ定義へ書き込む]
#   引数: []
#   戻り値: [void]
#   副作用: [定義の配置・先発の配置を書き換えます（入力の検査は呼出し側で済んでいる前提です）]
# }
func _apply_initial_formation() -> void:
	var formation_id: String = str((MatchTacticsTable.read(choice)["payload"] as Dictionary).get("formation_id", ""))
	if formation_id.is_empty():
		return
	var planned: Dictionary = TacticsFormation.plan(TacticsFormation.cells_of(definitions), formation_id)
	if not (planned["ok"] as bool):
		return
	TacticsFormation.apply_plan(definitions, planned["cells"] as Array)
	set_meta(SEAT_CELLS_KEY, (planned["cells"] as Array).duplicate())


# {
#   責務: [reset_manager_state: 交代回数・交代待ち・戦術待ち・監督の変更履歴を試合開始時の値へ戻します]
#   処理: [1: 交代回数と退場済み一覧を空にする; 2: 戦術と交代の待ちをnullにする; 3: 最終変更時刻と戦術変更回数を初期化する]
#   引数: []
#   戻り値: [void]
#   副作用: [substitutions_used・substituted_out・pending_tactic・pending_substitution・manager_last_change・manager_tactic_changesを書き換えます]
# }
func reset_manager_state() -> void:
	substitutions_used = 0
	substituted_out.clear()
	pending_tactic = null
	pending_substitution = null
	manager_last_change = -9999.0
	manager_tactic_changes = 0


# {
#   責務: [assign_zone_ranks: 選手ごとの陣形ゾーン内の相対位置（zone_rank）を配置の前後順から決めます]
#   処理: [1: GK以外の配置x（home_x）の最小と最大を求め; 2: 幅は最小0.001で割る; 3: GKは0、他は（home_x-最小）/幅]
#   引数: []
#   戻り値: [void: 各選手のzone_rankを更新します。GK以外が居なければ全員0です。Pythonのassign_zone_ranksと同じです]
#   副作用: [players内の選手のzone_rankを書き換えます]
# }
func assign_zone_ranks() -> void:
	var minimum: float = INF
	var maximum: float = -INF
	var has_outfield: bool = false
	for player: PlayerState in players:
		if (player.definition.slot as Array)[0] != "GK":
			var home_x: float = (player.definition.slot as Array)[1] as float
			minimum = minf(minimum, home_x)
			maximum = maxf(maximum, home_x)
			has_outfield = true
	if not has_outfield:
		for player: PlayerState in players:
			player.zone_rank = 0.0
		return
	var span: float = maxf(0.001, maximum - minimum)
	for player: PlayerState in players:
		var slot: Array = player.definition.slot as Array
		player.zone_rank = 0.0 if slot[0] == "GK" else ((slot[1] as float) - minimum) / span


# {
#   責務: [_round_half_even: 偶数丸め（Pythonのround）で整数に丸めます]
#   処理: [1: 小数部がちょうど0.5なら偶数側へ; 2: それ以外は最も近い整数へ]
#   引数: [value: 丸める値]
#   戻り値: [float: 丸めた整数値]
# }
static func _round_half_even(value: float) -> float:
	var lower: float = floorf(value)
	var fraction: float = value - lower
	if fraction < 0.5:
		return lower
	if fraction > 0.5:
		return lower + 1.0
	return lower if fmod(lower, 2.0) == 0.0 else lower + 1.0


# {
#   責務: [_round_half_even_digits2: 小数2桁へ丸めます。Pythonのround(value, 2)と同じく浮動小数の実値を十進に正確に見て偶数丸めします]
#   処理: [1: "%.2f"書式で文字列にする（実値を正確に丸め、同点は偶数側）; 2: 文字列をfloatに戻す]
#   引数: [value: 丸める値]
#   戻り値: [float: 小数2桁に丸めた値（負の微小値は-0.0になり、Pythonと同じ）]
#   補足: [100倍する方法は二進の半端な値（1.005など）で誤差が出るため使いません]
# }
static func _round_half_even_digits2(value: float) -> float:
	return ("%.2f" % value).to_float()


# {
#   責務: [tactical_settings: チーム戦術と選手個人の忠実さを混ぜた戦術係数の表を、Pythonと同じ選手別キャッシュ付きで返します]
#   処理: [1: チーム戦術が基本戦術ならその表、そうでなければ選手個人の戦術（基本戦術のとき）かBALANCEを選ぶ; 2: 選手が無ければ選んだ表を返す; 3: 丸め前の鍵が前回と一致し値があればその値を返す; 4: 丸め後（小数2桁）の鍵を作り、丸め前の鍵を保存して、一致し値があればその値を返す; 5: 忠実度（0.18..1.0、RANDOMは0.72以上）で数値項目をBALANCEと混ぜ、pressersは偶数丸めで1以上にする; 6: 丸め後の鍵と値を保存]
#   引数: [player: 対象の選手（nullなら選んだ表を返す）]
#   戻り値: [Dictionary: 戦術係数。キャッシュ命中時は同じ辞書を返すので呼び出し側は変更しない]
#   副作用: [playerの_tactical_cache_key・_tactical_raw_*（生の入力の照合値）・_tactical_cache_valueを更新する]
# }
func tactical_settings(player: PlayerState = null) -> Dictionary:
	# 命中時は選んだ表を作らず、選手の生の入力（戦術・個人戦術・規律・忠誠）が前回と同じならキャッシュを返します。
	if player != null and player._tactical_raw_set and player._tactical_raw_tactic == tactic and player._tactical_raw_personal == player.personal_tactic \
			and player._tactical_raw_discipline == tactical_discipline and player._tactical_raw_loyalty == player.tactical_loyalty and player._tactical_cache_value != null:
		return player._tactical_cache_value as Dictionary
	var selected: Dictionary
	if tactic in BASE_TACTIC_KEYS:
		selected = BASE_TACTICS[tactic] as Dictionary
	elif player != null and player.personal_tactic in BASE_TACTIC_KEYS:
		selected = BASE_TACTICS[player.personal_tactic] as Dictionary
	else:
		selected = BASE_TACTICS["BALANCE"] as Dictionary
	if player == null:
		return selected.duplicate()
	var cache_key: Array = [tactic, player.personal_tactic, _round_half_even_digits2(tactical_discipline), _round_half_even_digits2(player.tactical_loyalty)]
	player._tactical_raw_set = true
	player._tactical_raw_tactic = tactic
	player._tactical_raw_personal = player.personal_tactic
	player._tactical_raw_discipline = tactical_discipline
	player._tactical_raw_loyalty = player.tactical_loyalty
	if player._tactical_cache_key != null and player._tactical_cache_key == cache_key and player._tactical_cache_value != null:
		return player._tactical_cache_value as Dictionary
	var balance: Dictionary = BASE_TACTICS["BALANCE"] as Dictionary
	var combined_discipline: float = tactical_discipline * 0.55 + player.tactical_loyalty * 0.45
	var fidelity: float = 0.18 + combined_discipline * 0.82
	if tactic == "RANDOM":
		fidelity = maxf(0.72, fidelity)
	var mixed: Dictionary = {}
	for key: String in selected:
		if key == "label":
			mixed[key] = selected[key]
		else:
			var base_value: float = balance[key] as float
			mixed[key] = base_value + ((selected[key] as float) - base_value) * fidelity
	mixed["pressers"] = maxf(1.0, _round_half_even(mixed["pressers"] as float))
	player._tactical_cache_key = cache_key
	player._tactical_cache_value = mixed
	return mixed
