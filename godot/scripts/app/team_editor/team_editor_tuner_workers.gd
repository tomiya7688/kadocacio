# {
#   責務: [TeamEditorTunerWorkers: ヘッドレス試合を同時に動かす数を、Python版（TeamTunerSessionの並列数）と同じ式で決めます]
#   フィールド: []
#   補足: [静的な関数だけを持ちます。CPU上限は設定（UiPreferences.cpu_limit）の値を、10から100の範囲へ丸めてから使います]
# }
class_name TeamEditorTunerWorkers
extends RefCounted

const CPU_LIMIT_MIN: int = 10
const CPU_LIMIT_MAX: int = 100


# {
#   責務: [parallel_count: 同時に動かす試合の数を返します（Python版の limited_worker_count と同じ式です）]
#   処理: [1: 論理コア数から1つ残した数を作る; 2: 要求数（0なら自動）を上限と合わせて予算にする; 3: CPU上限の割合を掛けて四捨五入し、1以上にする]
#   引数: [requested: 設定の多コア数（0以下なら自動）; max_workers: 多コアの上限; cpu_limit_percent: CPU上限（%）]
#   戻り値: [int: 同時に動かす数（1以上）]
# }
static func parallel_count(requested: int, max_workers: int, cpu_limit_percent: int) -> int:
	var processors: int = OS.get_processor_count()
	var cpu_workers: int = maxi(1, (processors if processors > 0 else 2) - 1)
	var wanted: int = requested if requested > 0 else cpu_workers
	var budget: int = maxi(1, mini(wanted, mini(max_workers, cpu_workers)))
	var limit: int = clampi(cpu_limit_percent, CPU_LIMIT_MIN, CPU_LIMIT_MAX)
	return maxi(1, mini(budget, int(float(budget) * float(limit) / 100.0 + 0.5)))
