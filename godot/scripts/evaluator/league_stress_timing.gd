# {
#   責務: [LeagueStressTiming: 負荷試験の計測の時間の列（秒）を、Python版 NinetyMatchStressGame._timing_summary と同じ式で要約します]
#   補足: [百分位は順序付き配列の位置 int((件数-1)*割合) で選びます。平均は補正つきの和で求め、ミリ秒の小数3桁に丸めます。閾値は Python 版と同じ33.334ミリ秒超と50ミリ秒超です]
# }
class_name LeagueStressTiming
extends RefCounted

const OVER_33_SECONDS: float = 0.033334
const OVER_50_SECONDS: float = 0.050


# {
#   責務: [summary: 秒の標本から、件数・平均・50/95/99パーセンタイル・最大（ミリ秒）と閾値超えの件数をまとめます]
#   処理: [1: 空なら全て0の要約を返す; 2: 昇順に並べて位置で百分位を選ぶ; 3: 平均を補正つきの和で求める; 4: ミリ秒の小数3桁にする; 5: 33msと50msを超えた件数を数える]
#   引数: [samples: 秒単位の時間の列]
#   戻り値: [Dictionary: samples・average_ms・p50_ms・p95_ms・p99_ms・max_ms（小数3桁）と over_33ms・over_50ms（件数）]
# }
static func summary(samples: PackedFloat64Array) -> Dictionary:
	if samples.is_empty():
		return {
			"samples": 0, "average_ms": 0.0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0,
			"max_ms": 0.0, "over_33ms": 0, "over_50ms": 0,
		}
	var ordered: PackedFloat64Array = samples.duplicate()
	ordered.sort()
	var last: int = ordered.size() - 1
	var over_33: int = 0
	var over_50: int = 0
	for value: float in samples:
		if value > OVER_33_SECONDS:
			over_33 += 1
		if value > OVER_50_SECONDS:
			over_50 += 1
	return {
		"samples": samples.size(),
		"average_ms": _round_ms(_mean(samples)),
		"p50_ms": _round_ms(ordered[_position(last, 0.5)]),
		"p95_ms": _round_ms(ordered[_position(last, 0.95)]),
		"p99_ms": _round_ms(ordered[_position(last, 0.99)]),
		"max_ms": _round_ms(ordered[last]),
		"over_33ms": over_33,
		"over_50ms": over_50,
	}


# {
#   責務: [_position: 順序付き配列の末尾の位置から、割合に当たる位置を選びます]
#   処理: [1: 末尾の位置と割合の積を整数にする; 2: 末尾を超えないように丸める]
#   引数: [last: 末尾の位置（件数-1）; ratio: 割合（0から1）]
#   戻り値: [int: 配列の位置]
# }
static func _position(last: int, ratio: float) -> int:
	return mini(last, int(last * ratio))


# {
#   責務: [_mean: 標本の平均を、丸めの誤差が入りにくい補正つきの和で求めます]
#   処理: [1: 和と補正を一つずつ足す（Neumaier法）; 2: 補正を足して件数で割る]
#   引数: [samples: 標本（空でないこと）]
#   戻り値: [float: 平均（秒）]
# }
static func _mean(samples: PackedFloat64Array) -> float:
	var total: float = 0.0
	var compensation: float = 0.0
	for value: float in samples:
		var next: float = total + value
		if absf(total) >= absf(value):
			compensation += (total - next) + value
		else:
			compensation += (value - next) + total
		total = next
	return (total + compensation) / float(samples.size())


# {
#   責務: [_round_ms: 秒の値をミリ秒にして小数3桁に丸めます]
#   処理: [1: 百万倍して小数3桁のミリ秒を整数の位に移す; 2: 四捨五入して千で割り戻す]
#   引数: [seconds: 秒]
#   戻り値: [float: ミリ秒（小数3桁）]
# }
static func _round_ms(seconds: float) -> float:
	return round(seconds * 1000000.0) / 1000.0
