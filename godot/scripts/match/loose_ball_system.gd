# {
#   責務: [LooseBallSystem: Pythonのupdate_loose_ballを、飛行・セーブ・境界・接触の接続済みの一段階として毎刻み呼べる形にします]
#   フィールド: [_simulation: 飛行→セーブ候補→境界→接触の順に更新するBallSimulationSystem; _contacts: 接触の解決器（接続先の寿命を保持します）]
#   補足: [Pythonのupdate_loose_ballは、場外・得点の再開をその場で始めてからconsider_aerial_jumpsへ進みます。このためupdateは境界の検出後に同じ呼出しの中で再開の開始まで変換します]
# }
class_name LooseBallSystem
extends RefCounted

static var _shared: LooseBallSystem = null

var _simulation: BallSimulationSystem = BallSimulationSystem.new()
var _contacts: BallContactSystem = BallContactSystem.new()


# {
#   責務: [shared: 毎刻みの呼出しが共有する一つの対象を返します]
#   処理: [1: 未作成なら作る; 2: Callableは参照を保持しないため、静的な欄に生存を任せる]
#   引数: []
#   戻り値: [LooseBallSystem: 試合状態を持たない共有の対象]
# }
static func shared() -> LooseBallSystem:
	if _shared == null:
		_shared = LooseBallSystem.new()
	return _shared


# {
#   責務: [_init: 接触の解決器をボール更新へ接続します]
#   処理: [1: BallContactSystemのセーブと通常接触の解決をBallSimulationSystemへ接続]
#   引数: []
#   戻り値: [void]
# }
func _init() -> void:
	_contacts.connect_to(_simulation)


# {
#   責務: [update: Pythonのupdate_loose_ballと同じ順で自由ボールを一刻み進めます]
#   処理: [1: 飛行・セーブ・境界・接触をBallSimulationSystemで解決; 2: 検出した境界（場外・得点）を同じ呼出しで再開の開始へ変換]
#   引数: [state: 試合状態; dt: 固定更新秒; rng: 試合専用乱数（ObservedMatchRandom）]
#   戻り値: [void]
#   副作用: [ボール・選手・イベント・再開状態・得点・乱数を更新します]
# }
func update(state: MatchState, dt: float, rng: Object) -> void:
	var observed: ObservedMatchRandom = rng as ObservedMatchRandom
	_simulation.update(state, dt, observed)
	BoundaryRestartSystem.resolve(state, observed)
