# {
#   責務: [CohesionWeekPhase: advance_weekの固定順の cohesion_decay の段階として、週の終わりの連携の低下を一回行います]
#   フィールド: [_service: 連携の計算（週の低下を行う）; _rules: 係数（初期値の読込に使う）]
#   補足: [段階は週に一回だけ呼ばれます（CampaignServiceの固定順）。作業用の複製に対して呼ばれるため、失敗すれば元の状態は変わりません]
# }
class_name CohesionWeekPhase
extends CampaignWeekPhase

const PHASE_NAME: StringName = &"cohesion_decay"

var _service: CohesionService = null
var _rules: CohesionRules = null


# {
#   責務: [_init: 連携の計算と係数を受け取り、段階の名前を決めます]
#   処理: [1: 段階の名前を cohesion_decay にする; 2: 係数と連携の計算を保持する]
#   引数: [rules: 検証済みの連携の係数]
#   戻り値: [void: 段階を作ります]
# }
func _init(rules: CohesionRules) -> void:
	super._init(PHASE_NAME)
	_rules = rules
	_service = CohesionService.new(rules)


# {
#   責務: [apply: 週の終わりの連携の低下を作業用の状態へ一回行います]
#   処理: [1: クラブの連携を読む（項目が無ければ初期値、壊れていれば失敗）; 2: 登録選手の慣れを名前の昇順に読む（壊れていれば失敗）; 3: 連携の計算で週の低下を行う; 4: クラブの連携と選手の慣れを状態へ書き戻す]
#   引数: [_state: 作業用の複製のキャンペーンの状態（書き換える）]
#   戻り値: [Error: OKなら次の段階へ進む。保存の値が壊れていれば ERR_INVALID_DATA]
#   副作用: [作業用の状態の club_state と登録選手の tactical_familiarity を書き換えます]
# }
func apply(state: CampaignState) -> Error:
	var club_read: Dictionary = TeamCohesionState.read(state.club_state, state.club_id, _rules)
	if not (club_read["ok"] as bool):
		return ERR_INVALID_DATA
	var club: TeamCohesionState = club_read["state"] as TeamCohesionState
	var ids: Array = state.player_campaign_states.keys()
	ids.sort()
	var fams: Dictionary = {}
	for player_id: Variant in ids:
		var entry: Variant = state.player_campaign_states[player_id as String]
		if not entry is Dictionary:
			return ERR_INVALID_DATA
		var family: Dictionary = PlayerTacticalFamiliarity.read(entry, player_id as String)
		if not (family["ok"] as bool):
			return ERR_INVALID_DATA
		fams[player_id as String] = family["record"]
	_service.weekly_decay(club, fams)
	state.club_state = club.write_to(state.club_state)
	for player_id: String in fams.keys():
		(fams[player_id] as PlayerTacticalFamiliarity).write(state.player_campaign_states[player_id] as Dictionary)
	return OK
