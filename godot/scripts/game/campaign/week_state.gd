# {
#   責務: [WeekState: キャンペーンの1週の進行状態（公式戦・練習試合・完了の有無・特訓と休養の選手・通知）を保持します。更新はCampaignServiceを通します]
#   フィールド: [official_fixture_id: この週の公式戦ID（無ければ空）; practice_fixture_id: この週の練習試合ID（無ければ空）; practice_offer: 今週選んだ練習試合の候補の辞書（無ければ空。#168）; match_completed: この週の試合が完了したか; trained_player_ids: 今週特訓した選手IDの一覧; rested_player_ids: 今週休養した選手IDの一覧; pending_notifications: 利用者へ示す未読の通知の辞書の配列]
# }
class_name WeekState
extends RefCounted

var official_fixture_id: String = ""
var practice_fixture_id: String = ""
# 今週選んだ練習試合の候補（辞書。無ければ空）。練習試合の反映で使います。
var practice_offer: Dictionary = {}
var match_completed: bool = false
# 今週、自クラブの公式戦を消化した大会IDの一覧（週の終わりの出場停止の消化に使う）
var played_competition_ids: Array[String] = []
var trained_player_ids: Array[String] = []
var rested_player_ids: Array[String] = []
var pending_notifications: Array[Dictionary] = []


# {
#   責務: [copy: 週の状態の独立した複製を作ります（配列と辞書の中身も複製します）]
#   処理: [1: 単純な値を写す; 2: 選手の一覧を一件ずつ写す; 3: 通知の辞書を深く複製する]
#   引数: []
#   戻り値: [WeekState: 元と共有しない新しい週の状態]
# }
func copy() -> WeekState:
	var result: WeekState = WeekState.new()
	result.official_fixture_id = official_fixture_id
	result.practice_fixture_id = practice_fixture_id
	result.practice_offer = practice_offer.duplicate(true)
	result.match_completed = match_completed
	# 配列は型付きのまま一件ずつ写し、元の配列と参照を共有しないようにします。
	for competition_id: String in played_competition_ids:
		result.played_competition_ids.append(competition_id)
	for player_id: String in trained_player_ids:
		result.trained_player_ids.append(player_id)
	for player_id: String in rested_player_ids:
		result.rested_player_ids.append(player_id)
	# 通知は中身の辞書も深く複製し、変更が元へ漏れないようにします。
	for notification: Dictionary in pending_notifications:
		result.pending_notifications.append(notification.duplicate(true))
	return result
