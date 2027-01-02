# {
#   責務: [CampaignAdvanceResult: 週を進めた結果（成否・理由・前後の週・次の公式戦・保存できる複製）を呼び出し元へ返す結果の型です]
#   フィールド: [ok: 進行できたか; error: 失敗の種類（成功はOK）; reason: 利用者へ示す理由の文（成功は空）; week_index_before: 進行前の週; week_index_after: 進行後の週; season: 進行後の季; official_fixture_id: 進行後の週の公式戦ID（無ければ空）; snapshot: 進行後の状態を保存形式へ変えた辞書（失敗時は空）]
# }
class_name CampaignAdvanceResult
extends RefCounted

var ok: bool = false
var error: Error = OK
var reason: String = ""
var week_index_before: int = 0
var week_index_after: int = 0
var season: int = 0
var official_fixture_id: String = ""
var snapshot: Dictionary = {}


# {
#   責務: [succeeded: 週の進行に成功した結果を作ります]
#   処理: [1: 進行前後の週と季・次の公式戦・保存用の辞書を詰める]
#   引数: [before: 進行前の週; after: 進行後の週; season_value: 進行後の季; fixture_id: 進行後の週の公式戦ID; saved: 保存形式の辞書]
#   戻り値: [CampaignAdvanceResult: ok=trueの結果]
# }
static func succeeded(before: int, after: int, season_value: int, fixture_id: String, saved: Dictionary) -> CampaignAdvanceResult:
	var result: CampaignAdvanceResult = CampaignAdvanceResult.new()
	result.ok = true
	result.error = OK
	result.week_index_before = before
	result.week_index_after = after
	result.season = season_value
	result.official_fixture_id = fixture_id
	result.snapshot = saved
	return result


# {
#   責務: [failed: 週の進行を拒否した・失敗した結果を作ります]
#   処理: [1: 失敗の種類と理由を詰める; 2: 状態の複製は入れない]
#   引数: [error_code: 失敗の種類; message: 利用者へ示す理由]
#   戻り値: [CampaignAdvanceResult: ok=falseの結果]
# }
static func failed(error_code: Error, message: String) -> CampaignAdvanceResult:
	var result: CampaignAdvanceResult = CampaignAdvanceResult.new()
	result.ok = false
	result.error = error_code
	result.reason = message
	return result
