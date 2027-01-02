# {
#   責務: [LeagueThreadWarmup: 裏の計算スレッドを始める前に、試合計算が読む共有の遅延読込みを主スレッドで済ませます]
#   補足: [GDScriptのstatic varは全スレッドで共有されるため、読込みの途中で別スレッドが触ると競合します。この関数で先に作り、以後は読むだけにします]
# }
class_name LeagueThreadWarmup
extends RefCounted


# {
#   責務: [prepare: 試合計算が使う共有の遅延読込みを主スレッドで済ませます（実体は MatchSharedData.prepare）]
#   処理: [1: MatchSharedData.prepare へ委譲する]
#   引数: [なし]
#   戻り値: [void: 返さない。2回目以降は何もしません]
#   副作用: [共有の静的変数を作成します（主スレッドからだけ呼ぶこと）]
# }
static func prepare() -> void:
	MatchSharedData.prepare()
