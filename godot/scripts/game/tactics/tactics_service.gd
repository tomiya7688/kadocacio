# {
#   責務: [TacticsService: 監督の保存された基本の戦術と版を持ち、試合前の変更を受け付け、試合の入力と保存の形を作ります]
#   フィールド: [_base: 保存された基本の戦術（検査済みの辞書）; _revision: 基本の戦術の版; _override: 試合中の変更の記録（試合の開始で作り直す）]
#   補足: [基本の戦術と試合中の変更は分けて持ちます。試合中の変更は試合の窓口（MatchKernel.apply_tactics）が受け付け、このサービスは記録を残すだけです。保存はclub_stateの自分の項目（{base, revision}）へ入れる形だけを用意し、画面への接続は別の作業です]
# }
class_name TacticsService
extends RefCounted

var _base: Dictionary = {}
var _revision: int = 0
var _override: TacticsOverride = TacticsOverride.new()


# {
#   責務: [load: 保存された基本の戦術（club_stateの自分の項目）を検査して読み込みます]
#   処理: [1: 辞書の形（base・revision）を確かめる; 2: 基本の戦術を試合側の検査で正規化する; 3: 成功時だけ内部の値を置き換える]
#   引数: [saved: {base: 戦術の辞書, revision: 版}。空の辞書なら既定値]
#   戻り値: [Dictionary: ok・error]
#   副作用: [成功した時だけ基本の戦術と版を置き換えます。失敗した時は変えません]
# }
func load(saved: Dictionary) -> Dictionary:
	if saved.is_empty():
		_base = {}
		_revision = 0
		return {"ok": true, "error": ""}
	var revision: Variant = saved.get("revision", 0)
	if not (revision is int or revision is float) or (revision as float) < 0.0 or (revision as float) != floorf(revision as float):
		return {"ok": false, "error": "保存の版が0以上の整数ではありません"}
	var base: Variant = saved.get("base", {})
	if not base is Dictionary:
		return {"ok": false, "error": "保存の基本の戦術が辞書ではありません"}
	var normalized: Dictionary = MatchTacticsTable.normalize(base as Dictionary)
	if not (normalized["ok"] as bool):
		return {"ok": false, "error": str(normalized["error"])}
	_base = normalized["payload"] as Dictionary
	_revision = int(revision as float)
	return {"ok": true, "error": ""}


# {
#   責務: [save: 保存する基本の戦術と版を返します（試合中の変更は含みません）]
#   処理: [1: 基本の戦術を複製する; 2: 版を足す]
#   引数: []
#   戻り値: [Dictionary: {base・revision}]
# }
func save() -> Dictionary:
	return {"base": _effective_base(), "revision": _revision}


# {
#   責務: [base_tactics: 基本の戦術を型付きの値で返します]
#   処理: [1: 基本の戦術を型付きの値へ写す]
#   引数: []
#   戻り値: [MatchTactics: 基本の戦術（検査済み）]
# }
func base_tactics() -> MatchTactics:
	return (MatchTactics.from_payload(_effective_base())["tactics"] as MatchTactics)


# {
#   責務: [revision: 基本の戦術の版を返します]
#   引数: []
#   戻り値: [int: 版]
# }
func revision() -> int:
	return _revision


# {
#   責務: [apply_pre_match: 試合前の変更を一件、版と名簿の検査を通して基本の戦術へ反映します]
#   処理: [1: 版が一致するか確かめる; 2: 命令と項目を重ねた辞書を作る; 3: 試合側の検査と名簿の照合を行う; 4: 通った時だけ基本の戦術と版を置き換える]
#   引数: [request: {team_side・command・expected_revision・fields}（TacticsCommandAdapterで検査済み）; roster: {own_ids・opponent_ids・starter_roles・starter_ids・cells（任意。あれば陣形の計画で役割を求める）}]
#   戻り値: [Dictionary: accepted・reason・new_revision・effective_phase（PRE_MATCH）]
#   副作用: [受理された時だけ基本の戦術と版を書き換えます。拒否の時は何も変えません]
# }
func apply_pre_match(request: Dictionary, roster: Dictionary) -> Dictionary:
	var command: String = str(request.get("command", ""))
	var fields: Variant = request.get("fields", {})
	if not TacticsCommandGate.COMMAND_FIELDS.has(command) or not fields is Dictionary:
		return {"accepted": false, "reason": "未知の命令か、項目が辞書ではありません", "new_revision": _revision, "effective_phase": "PRE_MATCH"}
	# 試合中と同じ窓の規則（命令名と項目の組）で、試合前の項目を確かめます。
	var window_error: String = TacticsCommandGate._window_error("PRE_MATCH", command, fields as Dictionary)
	if not window_error.is_empty():
		return {"accepted": false, "reason": window_error, "new_revision": _revision, "effective_phase": "PRE_MATCH"}
	var expected: Variant = request.get("expected_revision")
	if not (expected is int or expected is float) or int(expected as float) != _revision:
		return {"accepted": false, "reason": "版が一致しません（古い更新）", "new_revision": _revision, "effective_phase": "PRE_MATCH"}
	var merged: Dictionary = TacticsCommandGate.merge(_effective_base(), command, fields as Dictionary)
	if merged.is_empty():
		return {"accepted": false, "reason": "項目の値が不正です", "new_revision": _revision, "effective_phase": "PRE_MATCH"}
	var normalized: Dictionary = MatchTacticsTable.normalize(merged)
	if not (normalized["ok"] as bool):
		return {"accepted": false, "reason": str(normalized["error"]), "new_revision": _revision, "effective_phase": "PRE_MATCH"}
	var payload: Dictionary = normalized["payload"] as Dictionary
	# 陣形が変わる時は、試合と同じ計画（TacticsFormation.plan）で先発の配置を確かめ、役割はその配置から取ります。
	var starter_roles: Dictionary = roster.get("starter_roles", {}) as Dictionary
	var cells: Array = roster.get("cells", []) as Array
	if not cells.is_empty():
		var formation_changed: bool = str(payload.get("formation_id", "")) != str(_effective_base().get("formation_id", ""))
		var planned: Dictionary = TacticsFormation.plan(cells, str(payload.get("formation_id", "")) if formation_changed else "")
		if not (planned["ok"] as bool):
			return {"accepted": false, "reason": str(planned["error"]), "new_revision": _revision, "effective_phase": "PRE_MATCH"}
		starter_roles = {}
		var starter_ids: Array = roster.get("starter_ids", []) as Array
		var planned_cells: Array = planned["cells"] as Array
		for index: int in mini(starter_ids.size(), planned_cells.size()):
			starter_roles[str(starter_ids[index])] = TeamPayloadDecoder.role((planned_cells[index] as Vector2i).y)
	var roster_error: String = MatchTacticsTable.check_roster(payload, roster.get("own_ids", []) as Array,
		roster.get("opponent_ids", []) as Array, starter_roles)
	if not roster_error.is_empty():
		return {"accepted": false, "reason": roster_error, "new_revision": _revision, "effective_phase": "PRE_MATCH"}
	if payload != _effective_base():
		_base = payload
		_revision += 1
	return {"accepted": true, "reason": "", "new_revision": _revision, "effective_phase": "PRE_MATCH"}


# {
#   責務: [input_payload: 試合の入力の tactics 項目（基本の戦術と版）を返します]
#   処理: [1: 基本の戦術の辞書を複製する; 2: 版を足す]
#   引数: []
#   戻り値: [Dictionary: 試合の入力の戦術の辞書（revision を含む）]
# }
func input_payload() -> Dictionary:
	var payload: Dictionary = _effective_base()
	payload["revision"] = _revision
	return payload


# {
#   責務: [begin_match: 試合の開始時に、試合中の変更の記録を空にして基になる版を残します]
#   処理: [1: 新しい記録を作る; 2: 記録の基になる版を今の版にする]
#   引数: []
#   戻り値: [void]
#   副作用: [試合中の記録を作り直します（基本の戦術は変えません）]
# }
func begin_match() -> void:
	_override = TacticsOverride.new()
	_override.base_revision = _revision


# {
#   責務: [record_response: 試合中の命令の結果を記録に残します（受理の時だけ）]
#   処理: [1: 受理でない・中身が変わらない時は何もしない; 2: 命令と項目を記録へ足す]
#   引数: [request: 受け付けた命令（TacticsCommandAdapterで検査済み）; response: 試合の窓口の結果]
#   戻り値: [void]
#   副作用: [試合中の記録を書き換えます（基本の戦術は変えません）]
# }
func record_response(request: Dictionary, response: Dictionary) -> void:
	if not (response.get("accepted", false) as bool) or not (response.get("changed", false) as bool):
		return
	_override.record(str(request.get("command", "")), request.get("fields", {}) as Dictionary,
		int(response.get("new_revision", 0) as float) - 1, int(response.get("event_id", 0) as float))


# {
#   責務: [effective_payload: 基本の戦術に試合中の変更を順に重ねた、いま有効な戦術の辞書を返します]
#   処理: [1: 基本の戦術から始める; 2: 記録の命令を順に重ねる; 3: 検査して返す（失敗の時は基本の戦術）]
#   引数: []
#   戻り値: [Dictionary: 有効な戦術の辞書]
# }
func effective_payload() -> Dictionary:
	var current: Dictionary = _effective_base()
	for entry: Dictionary in _override.entries:
		current = TacticsCommandGate.merge(current, str(entry["command"]), entry["fields"] as Dictionary)
	var normalized: Dictionary = MatchTacticsTable.normalize(current)
	return normalized["payload"] as Dictionary if (normalized["ok"] as bool) else _effective_base()


# {
#   責務: [override: 試合中の変更の記録を返します（読むだけに使います）]
#   引数: []
#   戻り値: [TacticsOverride: 記録]
# }
func override() -> TacticsOverride:
	return _override


# {
#   責務: [_effective_base: 基本の戦術の辞書を返します（未保存の時は既定値）]
#   処理: [1: 保存が空なら既定値を作る; 2: あれば複製する]
#   引数: []
#   戻り値: [Dictionary: 基本の戦術の辞書]
# }
func _effective_base() -> Dictionary:
	if _base.is_empty():
		return (MatchTacticsTable.normalize({})["payload"] as Dictionary)
	return _base.duplicate(true)
