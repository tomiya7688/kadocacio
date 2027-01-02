# {
#   責務: [CohesionMatchService: 消化した公式戦の試合の記録（stamina の出場の区間）から、クラブの連携と登録選手の戦術の慣れを一度だけ反映します]
#   フィールド: [STAMINA_EVENT: 出場の記録の出来事名; _rules: 係数; _service: 連携の計算]
#   補足: [クラブの選手（player_campaign_statesに登録された選手）だけを扱います。二重に数えない仕組みは呼び出し側（CampaignMatchService）が受け取り済みの試合IDで行います]
# }
class_name CohesionMatchService
extends RefCounted

const STAMINA_EVENT: String = "stamina"

var _rules: CohesionRules = null
var _service: CohesionService = null


# {
#   責務: [_init: 係数を受け取り、連携の計算を作ります]
#   処理: [1: 係数を保持する; 2: 連携の計算の窓口を作る]
#   引数: [rules: 検証済みの連携の係数]
#   戻り値: [void: 反映の窓口を作ります]
# }
func _init(rules: CohesionRules) -> void:
	_rules = rules
	_service = CohesionService.new(rules)


# {
#   責務: [rules: 係数を返します]
#   処理: [1: 保持している係数を返す]
#   引数: []
#   戻り値: [CohesionRules: 係数]
# }
func rules() -> CohesionRules:
	return _rules


# {
#   責務: [service: 連携の計算の窓口を返します（週の低下・判断の係数の作成に使います）]
#   処理: [1: 保持している窓口を返す]
#   引数: []
#   戻り値: [CohesionService: 連携の計算]
# }
func service() -> CohesionService:
	return _service


# {
#   責務: [apply_match: 一試合の出場の記録を、作業用の状態のクラブの連携と登録選手の戦術の慣れへ反映します]
#   処理: [1: 出場の区間（stamina の出来事・自クラブの登録選手だけ）を集める; 2: 出場が無ければ何もしない; 3: クラブの連携と関係する選手の慣れを読む（壊れていれば失敗）; 4: 連携の計算で更新する; 5: 状態の辞書へ書き戻す]
#   引数: [work: 作業用の複製のキャンペーンの状態（書き換える）; events: 試合の記録の出来事（match_actions の辞書）]
#   戻り値: [Error: 全て成功ならOK。保存の値が壊れていれば ERR_INVALID_DATA]
#   副作用: [work の club_state と登録選手の tactical_familiarity を書き換えます。失敗時は呼び出し側が複製を捨てます]
# }
func apply_match(work: CampaignState, events: Array[Dictionary]) -> Error:
	var appearances: Array[Dictionary] = []
	var tactic_id: String = ""
	for event: Dictionary in events:
		if str(event.get("event_type", "")) != STAMINA_EVENT or str(event.get("team_id", "")) != work.club_id:
			continue
		var player_id: String = str(event.get("player_id", ""))
		var metadata: Variant = event.get("metadata", {})
		if player_id.is_empty() or not work.player_campaign_states.has(player_id) or not metadata is Dictionary:
			continue
		var data: Dictionary = metadata as Dictionary
		if not data.has("entry") or not data.has("exit"):
			continue
		tactic_id = str(data.get("tactic", tactic_id))
		appearances.append({"player_id": player_id, "role": str(data.get("role", "MF")), "zone": str(data.get("zone", "zone_near")),
			"entry": data["entry"] as float, "exit": data["exit"] as float})
	if appearances.is_empty():
		return OK
	# 戦術の記録が無い古い記録は、既定の戦術（BALANCE）として扱います。
	if tactic_id.is_empty():
		tactic_id = "BALANCE"
	var club_read: Dictionary = TeamCohesionState.read(work.club_state, work.club_id, _rules)
	if not (club_read["ok"] as bool):
		return ERR_INVALID_DATA
	var club: TeamCohesionState = club_read["state"] as TeamCohesionState
	var fams: Dictionary = {}
	for row: Dictionary in appearances:
		var player_id: String = str(row["player_id"])
		var entry: Variant = work.player_campaign_states[player_id]
		if not entry is Dictionary:
			return ERR_INVALID_DATA
		var family: Dictionary = PlayerTacticalFamiliarity.read(entry, player_id)
		if not (family["ok"] as bool):
			return ERR_INVALID_DATA
		fams[player_id] = family["record"]
	_service.record_match(club, fams, appearances, tactic_id)
	work.club_state = club.write_to(work.club_state)
	for player_id: String in fams.keys():
		(fams[player_id] as PlayerTacticalFamiliarity).write(work.player_campaign_states[player_id] as Dictionary)
	return OK
