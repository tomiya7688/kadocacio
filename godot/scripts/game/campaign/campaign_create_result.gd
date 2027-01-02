# {
#   責務: [CampaignCreateResult: 新規クラブの作成の結果（成否・キャンペーンID・保存先・入力の問題・失敗の理由・確認用の数値）を保持します]
#   フィールド: [ok: 作成できたか; campaign_id: 作ったキャンペーンのID（失敗時は空）; directory: 保存先のフォルダ（失敗時は空）; problems: 入力の問題の一覧（field と message）; error: 失敗の理由（成功時は空）; report: 確認用の数値（クラブの総合値・基準の総合値・年俸の合計・年間予算・人数）]
#   補足: [失敗の時は保存先を作りません。画面は problems を項目ごとに、error を全体に出します]
# }
class_name CampaignCreateResult
extends RefCounted

var ok: bool = false
var campaign_id: String = ""
var directory: String = ""
var problems: Array[Dictionary] = []
var error: String = ""
var report: Dictionary = {}


# {
#   責務: [succeeded: 成功の結果を作ります]
#   処理: [1: キャンペーンIDと保存先を入れる; 2: 確認用の数値を入れる]
#   引数: [campaign_id_value: キャンペーンID; directory_value: 保存先のフォルダ; report_value: 確認用の数値]
#   戻り値: [CampaignCreateResult: 成功の結果]
# }
static func succeeded(campaign_id_value: String, directory_value: String, report_value: Dictionary) -> CampaignCreateResult:
	var result: CampaignCreateResult = CampaignCreateResult.new()
	result.ok = true
	result.campaign_id = campaign_id_value
	result.directory = directory_value
	result.report = report_value
	return result


# {
#   責務: [failed: 失敗の結果を作ります（保存先は作っていません）]
#   処理: [1: 理由と入力の問題を入れる; 2: 保存先は空のままにする]
#   引数: [message: 失敗の理由; found: 入力の問題の一覧（無ければ空）]
#   戻り値: [CampaignCreateResult: 失敗の結果]
# }
static func failed(message: String, found: Array[Dictionary] = []) -> CampaignCreateResult:
	var result: CampaignCreateResult = CampaignCreateResult.new()
	result.error = message
	result.problems = found
	return result
