# {
#   責務: [MatchState: 一試合の変更可能な進行状態を演算核の内部で保持します]
#   フィールド: [
#     homeとaway: 両チーム; ball: ボール; clock: 試合時計と演算経過; events: 発生順の通知;
#     stepとmax_steps: 固定更新回数と上限; pausedとspeed_multiplier: 停止と再生倍率;
#     venue_modeとai_rethink_multiplier: 会場区分と判断周期倍率; restartとthrow_in: 再開準備; pending_kick: 予約キック; decision_timer: 次の判断までの待ち秒; possession_stagnation: 保持が前進しない秒数の蓄積（0〜12、保持者の判断が参照）; pass_outcome_countsとshot_outcome_countsとcounterattack_timerとcatenaccio_timer: パス・シュート結果の集計とカウンター・カテナチオの残り秒; keeper_response_counts: GK応答（CATCH・PUNCH・TRAP）の集計;
#     goal_scorers: 得点者の履歴（末尾8件）;
#     ball_boundaryとball_contact: 成否処理を待つ検出; foul_countとcard_countとrestart_counts: 反則・カード・再開種別の集計;
#     knockback_contactsとknockback_pair_cooldownsとphysical_collision_count: 選手同士の弾き飛ばしの再発防止と集計
#   ]
# }
class_name MatchState
extends RefCounted
## Mutable engine-owned state; callers obtain MatchSnapshot copies instead.

var home: TeamState
var away: TeamState
var ball: BallState = BallState.new()
var clock: MatchClock = MatchClock.new()
var events: MatchEventLog = MatchEventLog.new()
var step: int = 0
var paused: bool = false
var speed_multiplier: int = 1
var max_steps: int
var venue_mode: String
var ai_rethink_multiplier: float
var restart: Dictionary = {}
var throw_in: Dictionary = {}
var pending_kick: Dictionary = {}
var ball_boundary: BallBoundaryEvent = null
var ball_contact: BallContactCandidate = null
var foul_count: int = 0
# スライディングを始めた回数（Pythonのslide_attempts）。タックルの照合で数えます。
var slide_attempts: int = 0
# 得点者の履歴（Pythonのgoal_scorers）。要素は[分(int), 名前(String)]で、末尾8件に切り詰めます。
var goal_scorers: Array = []
# 種別ごとの集計と、チーム別のカウンター残り秒（キーはHOMEとAWAY）。
var pass_outcome_counts: Dictionary = {"CLEAN": 0, "WRONG_DIRECTION": 0, "DANGEROUS_LANE": 0, "OVERHIT": 0, "UNDERHIT": 0}
var shot_outcome_counts: Dictionary = {"ON_TARGET": 0, "WIDE": 0, "POST": 0, "KEEPER_FRIENDLY": 0, "OVER": 0}
# スキルの試行・失敗・発動の集計（キーはスキル名）。
var skill_attempt_counts: Dictionary = {}
var skill_failure_counts: Dictionary = {}
var skill_activation_counts: Dictionary = {}
var counterattack_timer: Dictionary = {"HOME": 0.0, "AWAY": 0.0}
# カテナチオ（守備固め）の残り秒（キーはHOMEとAWAY）。Pythonのcatenaccio_timerと同じ初期値です。
var catenaccio_timer: Dictionary = {"HOME": 0.0, "AWAY": 0.0}
# {
#   フィールド: [catenaccio_cooldown: カテナチオ（城塞ブロック）を再び検討できるまでの残り秒（キーはHOMEとAWAY）; dynamic_state_timer: 動的状態（自信・忠実さ・積極性・警戒度）の次の更新までの残り秒; possession_anchor: 保持の停滞を測る基準位置（初期値は競技場の中央）; possession_anchor_owner: 基準位置を決めた保持者]
#   補足: [初期値はPythonのMatch.start_newと同じです]
# }
var catenaccio_cooldown: Dictionary = {"HOME": 0.0, "AWAY": 0.0}
var dynamic_state_timer: float = 0.0
var possession_anchor: SimulationCoordinate = _coordinate(1134.0, 782.0)
var possession_anchor_owner: PlayerState = null
# {
#   フィールド: [shape_position_cache: 陣形の基準位置の共有キャッシュ（キーは「識別名|保持」）。nullはPythonで属性が無い状態; support_context_cache: 攻撃サポートの順位と混雑のキャッシュ（キーは「側|保持者の識別名」）; pressure_context_cache: チームごとのプレス順と距離順位のキャッシュ（キーは側）; shared_movement_context_expiry: 共有キャッシュの有効期限（演算経過秒）; shared_movement_context_owner: 共有キャッシュを作った時の保持者]
#   補足: [Pythonのupdate_player_movementの0.10秒共有スナップショットと同じです。交代でも空にします]
# }
var shape_position_cache: Variant = null
var support_context_cache: Variant = null
var pressure_context_cache: Variant = null
var shared_movement_context_expiry: float = -1.0
var shared_movement_context_owner: PlayerState = null
# GKの応答種別ごとの集計（Pythonのkeeper_response_countsと同じキー）。
var keeper_response_counts: Dictionary = {"CATCH": 0, "PUNCH": 0, "TRAP": 0}
# 次の判断までの待ち秒（キック開始や接触後に設定される）。
var decision_timer: float = 0.0
var possession_stagnation: float = 0.0
# 選手同士の弾き飛ばし済み接触と再接触禁止の残り秒（キーは並べ替えた二人のID）。
var knockback_contacts: Dictionary = {}
var knockback_pair_cooldowns: Dictionary = {}
var physical_collision_count: int = 0
var card_count: int = 0
# レフェリーの状態（Pythonのreferee_*と同じ初期値。位置は(中央x, 中央y+100)、目標は中央）。
var referee_position: SimulationCoordinate = _coordinate(1134.0, 882.0)
var referee_target: SimulationCoordinate = _coordinate(1134.0, 782.0)
var referee_active: bool = false
var referee_timer: float = 0.0
var referee_card: String = ""
var referee_player: PlayerState = null
# コーナー局面の状態（Pythonのcorner_*）。キーはattacking・defending・attackers・defenders・counter_players・phase_timer。
var corner: Dictionary = {"attacking": null, "defending": null, "attackers": [] as Array[PlayerState],
	"defenders": [] as Array[PlayerState], "counter_players": [] as Array[PlayerState], "phase_timer": 0.0}
# セットプレーの目標位置（Pythonのset_piece_targets）。キーはPlayerState.identity、値はSimulationCoordinate。
var set_piece_targets: Dictionary = {}
# 空中ジャンプの状態（Pythonのheader_claim_serial・header_intercept_cooldown・header_attempts・header_attempt_counts）。キーはチームのside（HOMEとAWAY）。
var header_claim_serial: Dictionary = {"HOME": -1, "AWAY": -1}
var header_intercept_cooldown: Dictionary = {"HOME": 0.0, "AWAY": 0.0}
var header_attempts: int = 0
var header_attempt_counts: Dictionary = {"SHOOT": 0, "INTERCEPT": 0, "BLOCK": 0}
var restart_counts: Dictionary = {"THROW_IN": 0, "FREE_KICK": 0, "PENALTY_KICK": 0, "GOAL_KICK": 0, "CORNER_KICK": 0}


# {
#   責務: [_coordinate: 初期値付きの座標オブジェクトを作ります]
#   処理: [1: 座標を生成してx・yを設定する]
#   引数: [x: x座標; y: y座標]
#   戻り値: [SimulationCoordinate: 新しい座標]
# }
static func _coordinate(x: float, y: float) -> SimulationCoordinate:
	var result: SimulationCoordinate = SimulationCoordinate.new()
	result.set_values(x, y)
	return result
