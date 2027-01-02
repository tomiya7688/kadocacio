# {
#   責務: [MatchSharedData: 裏のスレッドで試合を計算する前に、試合計算が読む共有の遅延読込みを主スレッドで一度だけ済ませます]
#   補足: [GDScriptのstatic varは全スレッドで共有されます。初回の読込み（空なら作る）を複数のスレッドが同時に行うと、辞書や正規表現の差し替えと参照が競合するため、スレッドを起動する前に必ずこの関数を通します。用意した後のスレッド側は読むだけになり、毎回の排他は入れません]
# }
class_name MatchSharedData
extends RefCounted


# {
#   責務: [prepare: 試合計算が使う共有の契約値・正規表現・ボールの共有対象を、主スレッドで一度作ります]
#   処理: [1: 試合の契約値（MatchProtocol・TeamContract・UiContract・TeamEditorContract）を読む; 2: 能力の換算範囲を読む（TeamContract を使う）; 3: 厳密JSON解析の入口を一度通し、読取り用の正規表現を作る; 4: ボールの共有対象を作る; 5: 全てが空でなく用意済みかを確かめる]
#   引数: []
#   戻り値: [bool: 全ての共有データが用意済みならtrue。読込みに失敗した時は false（呼び出し側はスレッドを起動しません）]
#   副作用: [静的な共有データを作成します。主スレッドからだけ呼ぶこと。2回目以降は既に作られた値を確かめるだけです]
#   エラー: [契約の読込みに失敗した時は、各契約の読込み側が push_error を出します。この関数は false を返します]
# }
static func prepare() -> bool:
	MatchProtocol.values()
	TeamContract.values()
	UiContract.values()
	TeamEditorContract.values()
	StatScale.current_bounds()
	# 空のJSON解析は、読込み結果が空の時にだけ正規表現を作るため、ここで一度通します。
	StrictJsonReader.parse("{}")
	LooseBallSystem.shared()
	return is_ready()


# {
#   責務: [is_ready: 共有データが全て用意済みで、スレッドから読めるかを返します]
#   処理: [1: 各契約が空でないことを確かめる; 2: ボールの共有対象が作られていることを確かめる]
#   引数: []
#   戻り値: [bool: 全て用意済みならtrue]
#   副作用: [なし（読むだけで、何も作らない）]
# }
static func is_ready() -> bool:
	return not MatchProtocol.values().is_empty() and not TeamContract.values().is_empty() and not UiContract.values().is_empty() and not TeamEditorContract.values().is_empty() and LooseBallSystem.shared() != null
