# {
#   責務: [TeamDefinition: 読込済みの一チームの入力定義を保持し、チーム選択用の独立したデータを出力します。描画・AI・ファイル保存は行いません]
#   フィールド: [
#     team_id: 正式なチームID。明示IDがなければsource由来の互換IDを使います。
#     legacy_ids: 過去の参照から同じチームを見つけるためのID別名。
#     source: 読込ルートからの相対パス、またはメモリ入力の出所名。
#     name: チームの正式な表示名。
#     short_name: 一覧や試合表示に使う略称。
#     description: 長文のチーム紹介。表示用マークアップではなく本文です。
#     manager: 名前と0..1の判断用能力を持つ監督定義。読込成功時に設定されます。
#     primary: チームカラーのRGB値。各要素は0..255です。
#     uniform_data: パーツと画素を正規化したユニフォーム辞書。
#     tactic: AI入力に使う戦術値。
#     tactic_label: 戦術を利用者へ表示する名前。
#     zone_near: 自陣側のゾーン下限。1..10です。
#     zone_far: 敵陣側のゾーン上限。zone_near以上かつ10以下です。
#     tactical_discipline: チーム全体の戦術への忠実さを0..1へ正規化した値。
#     home_court: ホーム・アウェー・中立の判定に使う会場名。
#     starters: 読込時の先発定義を元の順序で保持します。
#     bench: 読込時の控え定義を元の順序で保持します。
#     original_payload: 未知項目を含む変換前JSONの深いコピー。能力換算済みのrawとは別に残します。
#   ]
# }
class_name TeamDefinition
extends RefCounted

var team_id: String
var legacy_ids: PackedStringArray = []
var source: String
var name: String
var short_name: String
var description: String
var manager: ManagerDefinition
var primary: Array[int] = []
var uniform_data: Dictionary = {}
var tactic: String
var tactic_label: String
var zone_near: int
var zone_far: int
var tactical_discipline: float
var home_court: String
var starters: Array[PlayerDefinition] = []
var bench: Array[PlayerDefinition] = []
var original_payload: Dictionary = {}


# {
#   責務: [to_choice: 読込済みチームを、Python参照の選択データと同じキーを持つ独立した辞書へ変換します]
#   処理: [1: 先発と控えを順序を保って選手レコードへ変換します; 2: 監督の値とチーム情報を、可変データのコピーとともに出力します]
#   引数: []
#   戻り値: [Dictionary: 選択・試合初期化に使う新しいチームデータ。managerと各選手が設定された読込成功後の定義を前提とします]
# }
func to_choice() -> Dictionary:
	# 先発と控えの区分・順序を維持し、それぞれ元定義を共有しないレコードにします。
	var starting_records: Array[Dictionary] = []
	var bench_records: Array[Dictionary] = []
	for player: PlayerDefinition in starters:
		starting_records.append(player.to_record())
	for player: PlayerDefinition in bench:
		bench_records.append(player.to_record())
	# 監督はスカラー値として出力し、色・ID別名・入れ子のユニフォームは複製します。
	return {"id": team_id, "legacy_ids": Array(legacy_ids), "source": source,
		"name": name, "short": short_name, "description": description, "manager": manager.name,
		"manager_tactic_aggression": manager.tactic_aggression,
		"manager_substitution_aggression": manager.substitution_aggression,
		"manager_intelligence": manager.intelligence, "primary": primary.duplicate(),
		"uniform_data": uniform_data.duplicate(true), "tactic": tactic, "tactic_label": tactic_label,
		"zone_near": zone_near, "zone_far": zone_far, "tactical_discipline": tactical_discipline,
		"home_court": home_court, "starters": starting_records, "bench": bench_records}
