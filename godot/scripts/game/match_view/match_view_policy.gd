# {
#   責務: [MatchViewPolicy: キャンペーンの観戦で許す操作（入力の一覧・監督の命令の局面ごとの可否・既定の速度・一時停止の扱い）を決めます]
#   フィールド: [PHASES: 局面の名前（試合前・試合中・中断・ハーフタイム・試合終了）; MANAGER_ACTIONS: 監督の命令の種類（LINEUP・TACTIC・SUBSTITUTION）; ALLOWED: 局面ごとに許す監督の命令; INPUT_ACTIONS: キャンペーンの観戦の入力の一覧（選手の直接操作は含まない）]
#   補足: [選手を直接動かす入力は登録しません。試合の演算は変えず、ここは許可の表だけを持ちます。試合中（PLAYING）は交代の予約だけ許し、監督の命令は受け付けません]
# }
class_name MatchViewPolicy
extends RefCounted

const PRE_MATCH: String = "PRE_MATCH"
const PLAYING: String = "PLAYING"
const STOPPAGE: String = "STOPPAGE"
const HALF_TIME: String = "HALF_TIME"
const FULL_TIME: String = "FULL_TIME"
const LINEUP: String = "LINEUP"
const TACTIC: String = "TACTIC"
const SUBSTITUTION: String = "SUBSTITUTION"
const MANAGER_ACTIONS: Array[String] = [LINEUP, TACTIC, SUBSTITUTION]
# 局面ごとに許す監督の命令です（表に無い局面は何も許しません）。
const ALLOWED: Dictionary = {
	PRE_MATCH: [LINEUP, TACTIC, SUBSTITUTION],
	HALF_TIME: [TACTIC, SUBSTITUTION],
	STOPPAGE: [TACTIC, SUBSTITUTION],
	PLAYING: [SUBSTITUTION],
	FULL_TIME: [],
}
# キャンペーンの観戦で使う入力の一覧です（選手の直接操作は無い）。
const INPUT_ACTIONS: Array[String] = ["PAUSE", "SPEED", "PLAYER_LIST", "ZOOM", "LEAVE", "INSPECT"]
# 既定の速度（1倍）です。
const DEFAULT_SPEED: int = 1


# {
#   責務: [phase_for: 試合の状態から観戦の局面を決めます]
#   処理: [1: 試合が始まっていなければ試合前; 2: 試合終了なら試合終了; 3: 再開の待ちがあれば中断; 4: ハーフタイムの案内が出ていればハーフタイム; 5: それ以外は試合中]
#   引数: [started: 試合が始まったか; fulltime: 試合が終わったか; stoppage: 再開の待ち（セットプレー等）の最中か; halftime_banner: ハーフタイムの案内の最中か]
#   戻り値: [String: PRE_MATCH・PLAYING・STOPPAGE・HALF_TIME・FULL_TIME のいずれか]
# }
static func phase_for(started: bool, fulltime: bool, stoppage: bool, halftime_banner: bool) -> String:
	if not started:
		return PRE_MATCH
	if fulltime:
		return FULL_TIME
	if stoppage:
		return STOPPAGE
	if halftime_banner:
		return HALF_TIME
	return PLAYING


# {
#   責務: [manager_allowed: 局面で監督の命令を許すかを返します]
#   処理: [1: 局面の許可の表を引く; 2: 命令が表にあれば真]
#   引数: [phase: 局面; action: 監督の命令（LINEUP・TACTIC・SUBSTITUTION）]
#   戻り値: [bool: 許すならtrue]
# }
static func manager_allowed(phase: String, action: String) -> bool:
	return (ALLOWED.get(phase, []) as Array).has(action)


# {
#   責務: [direct_control_allowed: 選手の直接操作を許すかを返します（キャンペーンでは常に偽）]
#   処理: [1: 偽を返す]
#   引数: []
#   戻り値: [bool: 常に false]
# }
static func direct_control_allowed() -> bool:
	return false


# {
#   責務: [list_stops_simulation: 選手一覧を開いた時に試合を止めるかを返します（止めるのは一時停止を選んだ時だけ）]
#   処理: [1: 偽を返す]
#   引数: []
#   戻り値: [bool: 常に false]
# }
static func list_stops_simulation() -> bool:
	return false
