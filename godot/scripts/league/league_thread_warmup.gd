# {
#   責務: [LeagueThreadWarmup: 裏の計算スレッドを始める前に、試合計算が読む共有の遅延読込みを主スレッドで済ませます]
#   補足: [GDScriptのstatic varは全スレッドで共有されるため、読込みの途中で別スレッドが触ると競合します。この関数で先に作り、以後は読むだけにします]
# }
class_name LeagueThreadWarmup
extends RefCounted


# {
#   責務: [prepare: 試合計算が使う共有の契約値・正規表現・ボール系の共有インスタンスを、主スレッドで一度作ります]
#   処理: [1: 試合の契約値（MatchProtocol・TeamContract・UiContract）を読む; 2: チームの編集契約を読む（JSON読取りの正規表現もここで作られる）; 3: ボールの共有インスタンスを作る]
#   引数: [なし]
#   戻り値: [void: 返さない。2回目以降は何もしません]
#   副作用: [共有の静的変数を作成します（主スレッドからだけ呼ぶこと）]
# }
static func prepare() -> void:
	MatchProtocol.values()
	TeamContract.values()
	UiContract.values()
	TeamEditorContract.values()
	LooseBallSystem.shared()
