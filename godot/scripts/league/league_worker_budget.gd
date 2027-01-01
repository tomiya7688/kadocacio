# {
#   責務: [LeagueWorkerBudget: 裏試合の並列数と1スレッドあたりのCPU割合を、Pythonのrecommended_worker_count・limited_worker_count・worker_duty_cycleと同じ式で決めます]
#   フィールド: [RESERVE_BYTES: 画面などに残す空きメモリ; ESTIMATED_PER_MATCH_BYTES: 1試合あたりの見積り（Pythonのプロセス値をそのまま使う安全側の値）; MAX_CPU_BUDGET: 物理コアの上限]
#   補足: [CPU数・空きメモリは引数で渡せる純粋関数です。実機の値はdetectで取ります。スレッドの実測メモリは未測定のため、差は設計書に書きます]
# }
class_name LeagueWorkerBudget
extends RefCounted

const RESERVE_BYTES: int = 1536 * 1024 * 1024
const ESTIMATED_PER_MATCH_BYTES: int = 320 * 1024 * 1024
const MAX_CPU_BUDGET: int = 8
const FALLBACK_MEMORY_BYTES: int = 4 * 1024 * 1024 * 1024
const CPU_MIN_PERCENT: int = 10
const CPU_MAX_PERCENT: int = 100
const DUTY_MIN: float = 0.05


# {
#   責務: [normalize_cpu_limit: CPU上限の割合を10〜100の整数へ丸めます]
#   処理: [1: 数値へ変換できなければ100にする; 2: 整数にして10〜100へ収める]
#   引数: [value: 保存値]
#   戻り値: [int: 10〜100の割合]
# }
static func normalize_cpu_limit(value: Variant) -> int:
	var numeric: float = float(CPU_MAX_PERCENT)
	if value is int:
		numeric = float(value as int)
	elif value is float:
		numeric = value as float
	elif value is String and (value as String).is_valid_float():
		numeric = (value as String).to_float()
	if not is_finite(numeric):
		numeric = float(CPU_MAX_PERCENT)
	return clampi(int(numeric), CPU_MIN_PERCENT, CPU_MAX_PERCENT)


# {
#   責務: [limited_worker_count: 安全な並列数を割合で縮め、0にはしません]
#   処理: [1: 基準を1以上にする; 2: 割合を掛けて四捨五入し、基準以下かつ1以上にする]
#   引数: [full_budget: 割合前の並列数; cpu_limit_percent: CPU上限の割合]
#   戻り値: [int: 1以上の並列数]
# }
static func limited_worker_count(full_budget: int, cpu_limit_percent: Variant) -> int:
	var budget: int = maxi(1, full_budget)
	var limit: int = normalize_cpu_limit(cpu_limit_percent)
	return maxi(1, mini(budget, int(float(budget) * float(limit) / 100.0 + 0.5)))


# {
#   責務: [worker_duty_cycle: 選んだ並列数で全体のCPU予算を分け、1スレッドの稼働割合を返します]
#   処理: [1: 全体の予算（コア数×割合）を求める; 2: 並列数で割り、0.05〜1へ収める]
#   引数: [full_budget: 割合前の並列数; cpu_limit_percent: CPU上限の割合; active_workers: 実際の並列数]
#   戻り値: [float: 0.05〜1.0の稼働割合]
# }
static func worker_duty_cycle(full_budget: int, cpu_limit_percent: Variant, active_workers: int) -> float:
	var total_core_budget: float = float(maxi(1, full_budget)) * float(normalize_cpu_limit(cpu_limit_percent)) / 100.0
	return clampf(total_core_budget / float(maxi(1, active_workers)), DUTY_MIN, 1.0)


# {
#   責務: [recommended_worker_count: CPU数・空きメモリ・課題数から安全な並列数を決めます]
#   処理: [1: 論理コアから物理コアを推定し、画面用に1つ残す（物理3以上の時）; 2: 8以下に収めてCPU上限を掛ける; 3: 空きメモリから試合数を決める; 4: 課題数と最小の値を返す]
#   引数: [task_count: 課題数; logical_cores: 論理コア数; available_memory: 空き物理メモリのバイト数; cpu_limit_percent: CPU上限の割合; reserve_for_ui: 画面用に1コアを残すか]
#   戻り値: [int: 1以上の並列数]
# }
static func recommended_worker_count(task_count: int, logical_cores: int, available_memory: int, cpu_limit_percent: Variant, reserve_for_ui: bool) -> int:
	var tasks: int = maxi(1, task_count)
	var logical: int = maxi(1, logical_cores)
	var physical: int = maxi(1, (logical + 1) / 2)
	var cpu_budget: int = physical
	if reserve_for_ui and physical > 2:
		cpu_budget -= 1
	cpu_budget = clampi(cpu_budget, 1, MAX_CPU_BUDGET)
	cpu_budget = limited_worker_count(cpu_budget, cpu_limit_percent)
	var memory_budget: int = maxi(1, int(maxi(0, available_memory - RESERVE_BYTES) / ESTIMATED_PER_MATCH_BYTES))
	return maxi(1, mini(tasks, mini(cpu_budget, memory_budget)))


# {
#   責務: [plan: 裏試合の起動時の並列数とCPU割合を、LeagueSimulationSessionと同じ手順で決めます]
#   処理: [1: 画面用の余力を考えた基準並列数を求める; 2: CPU上限で縮める; 3: 縮めた並列数の稼働割合を求める]
#   引数: [task_count: 今回の試合数; reserve_for_ui: 観戦中か（観戦中は画面用に1コアを残します）; cpu_limit_percent: CPU上限の割合; logical_cores: 論理コア数; available_memory: 空きメモリのバイト数]
#   戻り値: [Dictionary: full_budget（基準）・workers（実際の並列数）・duty_cycle（1スレッドの稼働割合）]
# }
static func plan(task_count: int, reserve_for_ui: bool, cpu_limit_percent: Variant, logical_cores: int, available_memory: int) -> Dictionary:
	# 基準は上限なし（100）で求め、CPU上限は実際の並列数を決める時に1回だけ掛けます（Pythonのsessionと同じ手順）。
	var full_budget: int = recommended_worker_count(task_count, logical_cores, available_memory, CPU_MAX_PERCENT, reserve_for_ui)
	var workers: int = limited_worker_count(full_budget, cpu_limit_percent)
	return {"full_budget": full_budget, "workers": workers, "duty_cycle": worker_duty_cycle(full_budget, cpu_limit_percent, workers)}


# {
#   責務: [detect_logical_cores: この機械の論理コア数を返します]
#   処理: [1: OS.get_processor_countを返す（取れなければ2）]
#   引数: []
#   戻り値: [int: 論理コア数]
# }
static func detect_logical_cores() -> int:
	return maxi(1, OS.get_processor_count())


# {
#   責務: [available_memory_from_info: OSのメモリ情報の辞書から空きメモリのバイト数を選びます（OSに触れない純粋関数）]
#   処理: [1: availableが正ならそれを返す; 2: 無ければfreeが正ならそれを返す; 3: どちらも無ければ既定の4GBを返す]
#   引数: [info: OS.get_memory_infoと同じキーを持つ辞書（値はバイト数）]
#   戻り値: [int: 空きメモリのバイト数]
#   補足: [既定の4GBはPythonのavailable_memory_bytesの既定（sysconfが使えない時の4GB）と同じです。式に入れると上限は(4096-1536)/320=8本でMAX_CPU_BUDGETと同じになり、子プロセスの実測常駐は約148MBです。この既定は実測ではなく安全側の仮定です]
# }
static func available_memory_from_info(info: Dictionary) -> int:
	var available: int = info.get("available", 0) as int
	if available > 0:
		return available
	var free: int = info.get("free", 0) as int
	if free > 0:
		return free
	return FALLBACK_MEMORY_BYTES


# {
#   責務: [detect_available_memory: 空き物理メモリのバイト数を返します]
#   処理: [1: OS.get_memory_infoの辞書をavailable_memory_from_infoへ渡す]
#   引数: []
#   戻り値: [int: 空きメモリのバイト数]
# }
static func detect_available_memory() -> int:
	return available_memory_from_info(OS.get_memory_info())
