# {
#   責務: [CampaignState: キャンペーン1件の進行状態（形式版・ID・乱数の種・年と週・クラブ・現在の週・在庫・選手の状態・クラブの状態）を保持します。更新はCampaignServiceを通します]
#   フィールド: [format_version: 保存形式の版; campaign_id: キャンペーンのID（保存フォルダ名と同じ）; seed: 乱数の基になる64ビットの値; season: 季（1開始）; week_index: 季の中の週（0開始）; club_id: 利用者のクラブのチームID; competition_state_id: 参照するリーグ状態のID; week: 現在の週の状態; training_inventory: 課題の在庫（名前から個数）; training_tokens: 取得した課題tokenの一覧（由来つき。在庫の個数はここから集計する）; rewarded_match_ids: 課題の報酬を受け取った試合IDの一覧（同じ試合の報酬を二度足さないために使う）; player_campaign_states: 選手IDから後続Issueの状態への辞書; club_state: クラブの状態（辞書。経営の項目は ClubState.SECTION_KEY の鍵の中に置き、他の項目は触らない。無い時はnull）; transfer_market: 移籍市場の状態（TransferMarketState.to_section の辞書。無い時は空の辞書）; progress: 利用者のクラブの長期の記録（CampaignProgress。昇降格・最高順位・カップの回戦など。保存では空の時は書かない）]
# }
class_name CampaignState
extends RefCounted

var format_version: int = CampaignSaveCodec.CURRENT_VERSION
var campaign_id: String = ""
var seed: int = 0
var season: int = 1
var week_index: int = 0
var club_id: String = ""
var competition_state_id: String = ""
var week: WeekState = WeekState.new()
var training_inventory: Dictionary[StringName, int] = {}
var training_tokens: Array[TrainingTaskToken] = []
# 課題の報酬を受け取った試合ID（保存して読み直しても残ります）。
var rewarded_match_ids: Array[String] = []
var player_campaign_states: Dictionary[String, Variant] = {}
var club_state: Variant = null
var transfer_market: Dictionary = {}
# 利用者のクラブの長期の記録（昇降格・最高順位・カップの回戦など）。保存では項目が空の時は書きません。
var progress: CampaignProgress = CampaignProgress.new()
# 練習試合の履歴（季・週・相手・試合ID）。窓の外の古い件は反映の時に捨てるため、件数は限られます。
var practice_history: Array[Dictionary] = []


# {
#   責務: [copy: 状態の独立した複製を作ります（週・在庫・課題の由来・選手の状態も複製します）]
#   処理: [1: 単純な値を写す; 2: 週の状態を複製する; 3: 在庫の辞書を一件ずつ写す; 4: 課題tokenを一件ずつ複製する; 5: 報酬を受け取った試合IDを一件ずつ写す; 6: 選手の状態の辞書を深く複製する]
#   引数: []
#   戻り値: [CampaignState: 元と共有しない新しい状態]
# }
func copy() -> CampaignState:
	var result: CampaignState = CampaignState.new()
	result.format_version = format_version
	result.campaign_id = campaign_id
	result.seed = seed
	result.season = season
	result.week_index = week_index
	result.club_id = club_id
	result.competition_state_id = competition_state_id
	result.week = week.copy()
	# 在庫は型付きの辞書のまま一件ずつ写し、元と参照を共有しないようにします。
	for item_name: StringName in training_inventory:
		result.training_inventory[item_name] = training_inventory[item_name]
	# 課題tokenは由来を含むので、一件ずつ複製して元と共有しないようにします。
	for token: TrainingTaskToken in training_tokens:
		result.training_tokens.append(token.copy())
	# 報酬を受け取った試合IDは文字列なので、一件ずつ写して元と共有しないようにします。
	for match_id: String in rewarded_match_ids:
		result.rewarded_match_ids.append(match_id)
	# 選手の状態は型付きの辞書へ一件ずつ深く複製して写します（非型の辞書は直接代入できないため）。
	var states_copy: Dictionary = player_campaign_states.duplicate(true)
	for player_key: Variant in states_copy:
		result.player_campaign_states[player_key as String] = states_copy[player_key]
	result.club_state = _copy_variant(club_state)
	result.transfer_market = transfer_market.duplicate(true)
	result.progress = progress.copy()
	# 練習試合の履歴は一件ずつ複製して元と共有しないようにします。
	for entry: Dictionary in practice_history:
		result.practice_history.append(entry.duplicate(true))
	return result


# {
#   責務: [assign_from: 別の状態の内容を、この状態へ写します（advance_weekの成功時だけ使います）]
#   処理: [1: copyで作られた独立した状態の値を、この状態の各フィールドへ移す]
#   引数: [other: 写す元の状態（呼び出し元が複製を渡し、共有しないこと）]
#   戻り値: [void: この状態の内容を書き換えます]
#   副作用: [この状態の全フィールドを置き換えます]
# }
func assign_from(other: CampaignState) -> void:
	format_version = other.format_version
	campaign_id = other.campaign_id
	seed = other.seed
	season = other.season
	week_index = other.week_index
	club_id = other.club_id
	competition_state_id = other.competition_state_id
	week = other.week
	training_inventory = other.training_inventory
	training_tokens = other.training_tokens
	rewarded_match_ids = other.rewarded_match_ids
	player_campaign_states = other.player_campaign_states
	club_state = other.club_state
	transfer_market = other.transfer_market
	progress = other.progress
	practice_history = other.practice_history


# {
#   責務: [_copy_variant: 任意の値のうち辞書と配列を深く複製します]
#   処理: [1: 辞書なら深い複製; 2: 配列なら深い複製; 3: それ以外はそのまま返す]
#   引数: [value: 複製する値]
#   戻り値: [Variant: 複製した値]
# }
static func _copy_variant(value: Variant) -> Variant:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value
