# {
#   責務: [CampaignFactory: 新規クラブの入力から、選手・チーム・最初の季のリーグ・キャンペーンの状態を作り、フォルダ一式を一度に保存します（画面とheadlessの両方が使う唯一の作成口）]
#   フィールド: [_saves_dir: キャンペーンの保存先（絶対パス）; _pool: 配布チームの選択データ（空なら配布版を読む）; _bundled_cache: 同梱チームの読込済みの選択データ（静的・一度だけ読む）; SEASON: 最初の季; COMPETITION_STATE_ID: 参照するリーグ状態の名前; ID_MATERIAL: キャンペーンIDの材料の接頭辞; MAX_ID_TRIES: 同じIDを避ける試行の上限]
#   補足: [作成は all-or-nothing です。検査・生成・登録のどこかで失敗したら、保存先には何も残しません。既存のキャンペーンのIDは使わず、別のIDを作ります]
# }
class_name CampaignFactory
extends RefCounted

const SEASON: int = 1
const COMPETITION_STATE_ID: String = "competition"
const ID_MATERIAL: String = "kadocacio-campaign-id|"
const TEAM_MATERIAL: String = "kadocacio-campaign-team|"
const MAX_ID_TRIES: int = 1000
const CLUB_FILE: String = "club.json"
const PLAYERS_FILE: String = "players.json"
const COMPETITION_FILE: String = "competition.json"
const DOCUMENT_VERSION: int = 1

var _saves_dir: String = ""
var _pool: Array = []
# 同梱のチームの選択データを一度だけ読んだもの（プロセス内で使い回す。中身は読むだけで書き換えない）
static var _bundled_cache: Array = []


# {
#   責務: [_init: 保存先と配布チームを受け取ります]
#   処理: [1: 保存先を絶対パスとして保持する; 2: 配布チームの選択データを保持する（空なら create の時に配布版を読む）]
#   引数: [saves_dir: キャンペーンの保存先（絶対パス）; pool: 配布チームの選択データの配列（省略可。試験で差し替える時に使う）]
#   戻り値: [void: 作成口を作ります]
# }
func _init(saves_dir: String, pool: Array = []) -> void:
	_saves_dir = saves_dir.replace("\\", "/").simplify_path()
	_pool = pool.duplicate(true)


# {
#   責務: [create: 入力から新しいキャンペーンを作り、保存先へ一式を置きます]
#   処理: [1: 入力の検査（問題があれば保存せず返す）; 2: 雛形・名前の候補・係数を読む; 3: キャンペーンIDとクラブのIDを作る（既存のIDは避ける）; 4: 配布チームから入れ替えの所属を決める; 5: 選手を生成しチームデータとして検査する; 6: 最初の季のリーグを作り、キャンペーンの状態と第1週の公式戦を作る; 7: 経営と移籍の初期登録をし、選手の潜在能力を生成値にそろえる; 8: 文書を作り、一時フォルダで検査してから置く]
#   引数: [request: 新規クラブの入力（未検査でよい。内部で検査する）]
#   戻り値: [CampaignCreateResult: 成功なら保存先とキャンペーンID、失敗なら理由と入力の問題]
#   副作用: [成功した時だけ saves_dir の直下に新しいフォルダを作ります。既存のフォルダには触れません]
# }
func create(request: CampaignCreateRequest) -> CampaignCreateResult:
	# 前後の空白を除いた値で検査します（全角の空白だけの名前は空として拒否します）。
	var normalized: CampaignCreateRequest = request.copy_normalized()
	var problems: Array[Dictionary] = normalized.validate()
	if not problems.is_empty():
		return CampaignCreateResult.failed("入力に問題があります", problems)
	var env: Dictionary = load_env()
	if not (env["ok"] as bool):
		return CampaignCreateResult.failed(str(env["error"]))
	var template: Dictionary = (env["templates"] as CampaignTemplateCatalog).template(str(normalized.campaign_template_id))
	if template.is_empty():
		return CampaignCreateResult.failed("開始の雛形が見つかりません: " + str(normalized.campaign_template_id), [{"field": "campaign_template_id", "message": "開始の雛形が見つかりません"}])
	var pool_result: Dictionary = _pool_choices()
	if not (pool_result["ok"] as bool):
		return CampaignCreateResult.failed(str(pool_result["error"]))
	var choices_by_id: Dictionary = pool_result["choices"] as Dictionary
	var campaign_id: String = _free_campaign_id(normalized)
	if campaign_id.is_empty():
		return CampaignCreateResult.failed("キャンペーンのIDを作れません（既存の候補が多すぎます）")
	var team_id: String = "team:" + _uuid_from(TEAM_MATERIAL + campaign_id)
	var rules: CampaignCompetitionRules = env["competition"] as CampaignCompetitionRules
	var pool_ids: Array[String] = []
	for key: Variant in choices_by_id:
		pool_ids.append(str(key))
	pool_ids.sort()
	var start_tier: int = template["start_tier"]
	var placement: Dictionary = CampaignLeaguePlacement.plan(rules, pool_ids, team_id, start_tier)
	if not (placement["ok"] as bool):
		return CampaignCreateResult.failed(str(placement["error"]))
	var transfer_rules: TransferRules = env["transfer"] as TransferRules
	var reference: float = _average_overall(placement["bottom_ids"] as Array, choices_by_id, transfer_rules.overall_max)
	if reference <= 0.0:
		return CampaignCreateResult.failed("基準の強さを求められません")
	var roster: GeneratedRoster = PlayerGenerator.generate_roster(template, env["names"] as NamePoolCatalog, normalized.seed, reference, transfer_rules.overall_max)
	if not roster.is_ok():
		return CampaignCreateResult.failed(roster.error)
	var payload: Dictionary = CampaignTeamBuilder.build(normalized, template, (env["templates"] as CampaignTemplateCatalog).team_defaults, roster, team_id)
	var loaded: TeamLoadResult = TeamJsonRepository.new().load_payload(payload, "campaign:" + campaign_id)
	if not loaded.is_valid():
		return CampaignCreateResult.failed("生成したチームがチームデータの検査を通りません: " + _diagnostic_text(loaded))
	var choice: Dictionary = loaded.team.to_choice()
	var team_choices: Array = []
	for kept: String in placement["kept_ids"] as Array:
		team_choices.append(choices_by_id[kept])
	team_choices.append(choice)
	var services: Dictionary = services_for(env)
	var league_result: Dictionary = (services["season"] as SeasonAdvanceService).begin_league_placed(normalized.seed, SEASON, team_choices, placement["memberships"] as Dictionary)
	if not (league_result["ok"] as bool):
		return CampaignCreateResult.failed("最初の季のリーグを作れません: " + str(league_result["error"]))
	var league: LeagueSeasonState = league_result["league"] as LeagueSeasonState
	var transfer: TransferService = services["transfer"] as TransferService
	var economy: ClubEconomyService = services["economy"] as ClubEconomyService
	var campaign: CampaignService = CampaignService.new(CampaignCalendar.new(league), {&"negotiation": TransferWeekPhase.new(transfer)})
	var created: Dictionary = campaign.create_campaign(campaign_id, normalized.seed, SEASON, team_id, COMPETITION_STATE_ID)
	if not (created["ok"] as bool):
		return CampaignCreateResult.failed("キャンペーンを作れません: " + str(created["error"]))
	var state: CampaignState = created["state"] as CampaignState
	var setup: String = _start_club(state, economy, env["club"] as ClubEconomyRules, template)
	if not setup.is_empty():
		return CampaignCreateResult.failed(setup)
	var salary_ratio: float = template["starting_salary_ratio"]
	var registered: Dictionary = transfer.register_team_contracts(state, choice, salary_ratio, _potentials_of(team_id, roster))
	if not (registered["ok"] as bool):
		return CampaignCreateResult.failed("選手を登録できません: " + str(registered["error"]))
	var report: Dictionary = _report(state, economy, choice, roster, placement, reference, transfer_rules.overall_max, choices_by_id)
	var documents: Dictionary = _documents(normalized, template, payload, campaign_id, team_id, placement, roster, league, report)
	var written: Dictionary = CampaignPackageWriter.write(_saves_dir, state, documents, Callable(self, "_verify"))
	if not (written["ok"] as bool):
		return CampaignCreateResult.failed(str(written["error"]))
	return CampaignCreateResult.succeeded(campaign_id, str(written["directory"]), report)


# {
#   責務: [preview: 入力から作る選手の一覧を、保存せずに作ります（確認の画面で見せるため。作成と同じ手順・同じ種なら同じ選手になります）]
#   処理: [1: 入力を検査する; 2: 係数と配布チームから所属と基準を求める; 3: 選手を生成し、チームデータにして検査する; 4: 選手ごとの名前・位置・年齢・総合値を並べる]
#   引数: [request: 新規クラブの入力（未検査でよい）]
#   戻り値: [Dictionary: ok・players（name・position・number・age・starter・overall）・average（総合値の平均）・error・problems]
#   副作用: [無し（保存しません）]
# }
func preview(request: CampaignCreateRequest) -> Dictionary:
	var normalized: CampaignCreateRequest = request.copy_normalized()
	var problems: Array[Dictionary] = normalized.validate()
	if not problems.is_empty():
		return {"ok": false, "players": [], "average": 0.0, "error": "入力に問題があります", "problems": problems}
	var env: Dictionary = load_env()
	if not (env["ok"] as bool):
		return {"ok": false, "players": [], "average": 0.0, "error": str(env["error"]), "problems": []}
	var template: Dictionary = (env["templates"] as CampaignTemplateCatalog).template(str(normalized.campaign_template_id))
	var pool_result: Dictionary = _pool_choices()
	if template.is_empty() or not (pool_result["ok"] as bool):
		return {"ok": false, "players": [], "average": 0.0, "error": "雛形か配布チームを読めません", "problems": []}
	var choices_by_id: Dictionary = pool_result["choices"] as Dictionary
	var pool_ids: Array[String] = []
	for key: Variant in choices_by_id:
		pool_ids.append(str(key))
	pool_ids.sort()
	var team_id: String = "team:" + _uuid_from(TEAM_MATERIAL + "preview|" + str(normalized.seed))
	var start_tier: int = template["start_tier"]
	var placement: Dictionary = CampaignLeaguePlacement.plan(env["competition"] as CampaignCompetitionRules, pool_ids, team_id, start_tier)
	if not (placement["ok"] as bool):
		return {"ok": false, "players": [], "average": 0.0, "error": str(placement["error"]), "problems": []}
	var transfer_rules: TransferRules = env["transfer"] as TransferRules
	var reference: float = _average_overall(placement["bottom_ids"] as Array, choices_by_id, transfer_rules.overall_max)
	var roster: GeneratedRoster = PlayerGenerator.generate_roster(template, env["names"] as NamePoolCatalog, normalized.seed, reference, transfer_rules.overall_max)
	if not roster.is_ok():
		return {"ok": false, "players": [], "average": 0.0, "error": roster.error, "problems": []}
	var payload: Dictionary = CampaignTeamBuilder.build(normalized, template, (env["templates"] as CampaignTemplateCatalog).team_defaults, roster, team_id)
	var loaded: TeamLoadResult = TeamJsonRepository.new().load_payload(payload, "preview")
	if not loaded.is_valid():
		return {"ok": false, "players": [], "average": 0.0, "error": "生成したチームがチームデータの検査を通りません: " + _diagnostic_text(loaded), "problems": []}
	var overalls: Dictionary = {}
	var choice: Dictionary = loaded.team.to_choice()
	for list_key: String in ["starters", "bench"]:
		for record: Variant in choice.get(list_key, []) as Array:
			overalls[TransferPlayerIds.player_id_of(record as Dictionary)] = TransferPricing.overall_of(record as Dictionary, transfer_rules.overall_max)
	var rows: Array[Dictionary] = []
	var total: float = 0.0
	for player: Dictionary in roster.players:
		var overall: float = overalls.get(str(player["player_id"]), 0.0) as float
		total += overall
		rows.append({"name": player["name"], "position": player["position"], "number": player["number"], "age": player["age"], "starter": player["starter"], "overall": roundi(overall)})
	return {"ok": true, "players": rows, "average": total / float(maxi(1, rows.size())), "error": "", "problems": []}


# {
#   責務: [load_env: 作成に必要な雛形・名前の候補・係数を読みます]
#   処理: [1: 雛形と名前の候補を読む; 2: 大会の設定・移籍・経営・疲労・成長・課題を読む; 3: どれか一つでも失敗したら理由を返す]
#   引数: []
#   戻り値: [Dictionary: ok・error と、成功時の templates・names・competition・transfer・club・fatigue・growth・recipes]
# }
static func load_env() -> Dictionary:
	var templates: Dictionary = CampaignTemplateCatalog.load_from_path(CampaignTemplateCatalog.DEFAULT_PATH)
	var names: Dictionary = NamePoolCatalog.load_from_path(NamePoolCatalog.DEFAULT_PATH)
	var competition: Dictionary = CampaignCompetitionRules.load_from_path(CampaignCompetitionRules.DEFAULT_PATH)
	var transfer: Dictionary = TransferRules.load_from_path(TransferRules.DEFAULT_PATH)
	var club: Dictionary = ClubEconomyRules.load_from_path(ClubEconomyRules.DEFAULT_PATH)
	var fatigue: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	var cohesion: Dictionary = CohesionRules.load_from_path(CohesionRules.DEFAULT_PATH)
	var growth: Dictionary = GrowthCurveCatalog.load_from_path(GrowthCurveCatalog.DEFAULT_PATH)
	var tasks: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	var recipes: Dictionary = {"ok": false, "error": "課題のカタログが読めません"}
	if tasks.get("ok", false) as bool:
		recipes = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks["catalog"] as TrainingTaskCatalog)
	for loaded: Dictionary in [templates, names, competition, transfer, club, fatigue, cohesion, growth, tasks, recipes]:
		if not (loaded.get("ok", false) as bool):
			return {"ok": false, "error": "係数の読込に失敗: " + str(loaded.get("error", ""))}
	return {
		"ok": true, "error": "",
		"templates": templates["catalog"], "names": names["catalog"], "competition": competition["rules"],
		"transfer": transfer["rules"], "club": club["rules"], "fatigue": fatigue["rules"],
		"growth": growth["catalog"], "recipes": recipes["catalog"], "cohesion": cohesion["rules"], "tasks": tasks["catalog"],
	}


# {
#   責務: [services_for: 登録と季の窓口を、読んだ係数から組み立てます（試験の通しでも同じ窓口を使う）]
#   処理: [1: 経営・課題・成長・移籍の窓口を作る; 2: 出場停止と季の窓口を作る]
#   引数: [env: load_env の結果]
#   戻り値: [Dictionary: economy・training・growth・transfer・suspension・season]
# }
static func services_for(env: Dictionary) -> Dictionary:
	var economy: ClubEconomyService = ClubEconomyService.new(env["club"] as ClubEconomyRules)
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), env["recipes"] as TrainingRecipeCatalog)
	var transfer: TransferService = TransferService.new(env["transfer"] as TransferRules, economy, training, growth)
	var suspension: SuspensionService = SuspensionService.new(env["fatigue"] as FatigueRules)
	var season: SeasonAdvanceService = SeasonAdvanceService.new(env["competition"] as CampaignCompetitionRules, transfer, suspension, env["fatigue"] as FatigueRules, growth)
	return {"economy": economy, "training": training, "growth": growth, "transfer": transfer, "suspension": suspension, "season": season}


# {
#   責務: [_start_club: 開始時のクラブの経営（支持率・規模・予算）を雛形の値にします]
#   処理: [1: 経営の状態を読む; 2: 支持率・規模・予算（規模と支持率から求める）を入れる; 3: 保存する]
#   引数: [state: キャンペーンの状態（書き換える）; economy: 経営の窓口; rules: 経営の係数; template: 雛形]
#   戻り値: [String: 失敗の理由（成功は空）]
#   副作用: [state の経営の項目を書き換えます]
# }
static func _start_club(state: CampaignState, economy: ClubEconomyService, rules: ClubEconomyRules, template: Dictionary) -> String:
	var read: Dictionary = economy.read_club(state)
	if not (read["ok"] as bool):
		return "クラブの経営を読めません: " + str(read["error"])
	var club: ClubState = read["club"] as ClubState
	var rating: float = template["supporter_rating"]
	var scale: int = template["club_scale"]
	club.supporter_rating = rating
	club.club_scale = scale
	club.annual_budget = ClubEconomyService.budget_for(rules, scale, rating)
	var saved: Error = economy.save_club(state, club)
	if saved != OK:
		return "クラブの経営を書けません: " + error_string(saved)
	return ""


# {
#   責務: [_potentials_of: 生成した選手の潜在能力を、登録で使う選手のIDの辞書にします]
#   処理: [1: 選手ごとに チームID/選手ID（登録の時と同じ形）をキーにする; 2: 潜在能力の値を入れる]
#   引数: [team_id: クラブのID; roster: 生成した選手]
#   戻り値: [Dictionary: 選手のID（チーム付き）から潜在能力]
# }
static func _potentials_of(team_id: String, roster: GeneratedRoster) -> Dictionary:
	var result: Dictionary = {}
	for player: Dictionary in roster.players:
		result[team_id + TransferPlayerIds.SEPARATOR + str(player["player_id"])] = player["potential"]
	return result


# {
#   責務: [_report: 作成したクラブの強さ・予算・人数を数えて、確認用の辞書にします]
#   処理: [1: 生成した選手の総合値の平均を求める; 2: 基準の強さ（下位の大会のクラブの平均）と比べる; 3: 年俸の合計・予算・人数・先発・GKを入れる]
#   引数: [state: 作成した状態; economy: 経営の窓口; choice: 登録したチームの選択データ; roster: 生成した選手; placement: 所属の決まり; reference: 基準の総合値; overall_max: 総合値の上限; choices_by_id: 配布チーム]
#   戻り値: [Dictionary: club_overall・reference_overall・ratio・committed_salary・annual_budget・roster・starters・keepers・replaced_id・weakest_in_tier]
# }
static func _report(state: CampaignState, economy: ClubEconomyService, choice: Dictionary, roster: GeneratedRoster, placement: Dictionary, reference: float, overall_max: float, choices_by_id: Dictionary) -> Dictionary:
	var total: float = 0.0
	var records: Array = []
	records.append_array(choice.get("starters", []) as Array)
	records.append_array(choice.get("bench", []) as Array)
	for record: Variant in records:
		total += TransferPricing.overall_of(record as Dictionary, overall_max)
	var club_overall: float = total / float(maxi(1, records.size()))
	var read: Dictionary = economy.read_club(state)
	var club: ClubState = read["club"] as ClubState
	var keepers: int = 0
	var starters: int = 0
	for player: Dictionary in roster.players:
		if str(player["position"]) == "GK":
			keepers += 1
		var starter: bool = player["starter"]
		if starter:
			starters += 1
	return {
		"club_overall": club_overall,
		"reference_overall": reference,
		"ratio": club_overall / reference,
		"committed_salary": club.committed_salary,
		"annual_budget": club.annual_budget,
		"roster": roster.players.size(),
		"starters": starters,
		"keepers": keepers,
		"replaced_id": placement["replaced_id"],
		"bottom_count": (placement["bottom_ids"] as Array).size(),
		"league_id": placement["league_id"],
		"pool_count": choices_by_id.size(),
	}


# {
#   責務: [_documents: 保存する付随の文書（クラブ・選手・大会）を作ります]
#   処理: [1: クラブの文書（入力の色・名前・配置・チームデータ）を作る; 2: 選手の一覧（キーと能力の要約）を作る; 3: 大会の状態を既存の形式で作る]
#   引数: [request: 正規化した入力; template: 雛形; payload: チームデータ; campaign_id: キャンペーンID; team_id: クラブID; placement: 所属の決まり; roster: 生成した選手; league: 最初の季のリーグ; report: 確認用の数値]
#   戻り値: [Dictionary: ファイル名から文書（club.json・players.json・competition.json）]
# }
static func _documents(request: CampaignCreateRequest, template: Dictionary, payload: Dictionary, campaign_id: String, team_id: String, placement: Dictionary, roster: GeneratedRoster, league: LeagueSeasonState, report: Dictionary) -> Dictionary:
	var players: Array = []
	for player: Dictionary in roster.players:
		players.append({
			"player_id": team_id + TransferPlayerIds.SEPARATOR + str(player["player_id"]),
			"name": player["name"], "position": player["position"], "number": player["number"],
			"starter": player["starter"], "age": player["age"], "potential": player["potential"],
		})
	var profile: Dictionary = {
		"campaign_id": campaign_id, "club_id": team_id,
		"manager_name": request.manager_name, "club_name": request.club_name,
		"club_short_name": request.club_short_name, "home_town": request.home_town,
		"primary_color": "#" + request.primary_color.to_html(false).to_upper(),
		"secondary_color": "#" + request.secondary_color.to_html(false).to_upper(),
		"campaign_template_id": str(request.campaign_template_id), "seed": str(request.seed),
	}
	var placed: Dictionary = {
		"league_id": placement["league_id"], "replaced_id": placement["replaced_id"],
		"rule": "最下位の大会の中でチームIDが最も大きいクラブと入れ替える（クラブの数を保つ）",
	}
	return {
		CLUB_FILE: {"format_version": DOCUMENT_VERSION, "profile": profile, "placement": placed, "report": report, "team": payload},
		PLAYERS_FILE: {"format_version": DOCUMENT_VERSION, "players": players},
		COMPETITION_FILE: LeagueSaveCodec.encode(league, ""),
	}


# {
#   責務: [_verify: 一時フォルダの中身を読み直して、保存と読込が通るかを確かめます]
#   処理: [1: campaign.json を既存の読込で読む; 2: competition.json を大会の読込で読む; 3: club.json のチームデータを既存の検査で読む; 4: 問題があれば理由を返す]
#   引数: [folder: 一時フォルダの絶対パス]
#   戻り値: [String: 問題の理由（問題が無ければ空）]
# }
static func _verify(folder: String) -> String:
	var campaign_id: String = folder.get_file()
	var loaded: Dictionary = CampaignSaveStore.new(folder.get_base_dir()).load(campaign_id)
	if not (loaded["ok"] as bool):
		return "campaign.json を読み直せません: " + str(loaded["error"])
	var competition: Dictionary = LeagueSaveFiles.read_payload(folder.path_join(COMPETITION_FILE))
	if not (competition["ok"] as bool):
		return "competition.json を読めません: " + str(competition["error"])
	var decoded: Dictionary = LeagueSaveCodec.decode(competition["data"] as Dictionary, {}, campaign_id)
	if not (decoded["ok"] as bool):
		return "competition.json を大会として読めません: " + str(decoded.get("error", ""))
	var club: Dictionary = LeagueSaveFiles.read_payload(folder.path_join(CLUB_FILE))
	if not (club["ok"] as bool):
		return "club.json を読めません: " + str(club["error"])
	var team: TeamLoadResult = TeamJsonRepository.new().load_payload(((club["data"] as Dictionary)["team"]) as Dictionary, "campaign:" + campaign_id)
	if not team.is_valid():
		return "club.json のチームデータが検査を通りません: " + _diagnostic_text(team)
	return ""


# {
#   責務: [_bundled_roots: 同梱のチームフォルダだけを返します（利用者が追加したチームに左右されないため）]
#   処理: [1: 同梱のチームフォルダが存在すれば一覧に入れる]
#   引数: []
#   戻り値: [PackedStringArray: 同梱のチームフォルダの絶対パス]
# }
static func _bundled_roots() -> PackedStringArray:
	var roots: PackedStringArray = []
	var bundled: String = MigrationPaths.data_root().path_join("teams")
	if DirAccess.dir_exists_absolute(bundled):
		roots.append(bundled)
	return roots


# {
#   責務: [_pool_choices: 配布チームの選択データを、IDから選択データの辞書として返します]
#   処理: [1: 注入された配布チームがあればそれを使う; 2: 無ければ配布版のチームを読む; 3: IDの重複と空を確かめる]
#   引数: []
#   戻り値: [Dictionary: ok・choices（IDから選択データ）・error]
# }
func _pool_choices() -> Dictionary:
	var source: Array = _pool
	if source.is_empty():
		# 同梱のチームは配布の中で変わらないため、最初の一度だけ読んで以後は複製を使います（作成の待ち時間を減らすため）。
		if _bundled_cache.is_empty():
			var catalog: TeamCatalog = TeamJsonRepository.new().discover(_bundled_roots())
			for team: TeamDefinition in catalog.teams:
				_bundled_cache.append(team.to_choice())
		source = _bundled_cache.duplicate(true)
	var choices: Dictionary = {}
	for raw: Variant in source:
		var choice: Dictionary = raw as Dictionary
		var team_id: String = str(choice.get("id", ""))
		if team_id.is_empty() or choices.has(team_id):
			return {"ok": false, "choices": {}, "error": "配布チームのIDが空か重複しています: " + team_id}
		choices[team_id] = choice
	return {"ok": true, "choices": choices, "error": ""}


# {
#   責務: [_free_campaign_id: 入力から決まるキャンペーンIDのうち、保存先に無いものを選びます]
#   処理: [1: 入力と試行の番号から材料を作る; 2: SHA-256から英数字の候補を作る; 3: 保存先に同じフォルダが無ければ採用する（あれば番号を進める）]
#   引数: [request: 正規化した入力]
#   戻り値: [String: キャンペーンID（見つからなければ空）]
# }
func _free_campaign_id(request: CampaignCreateRequest) -> String:
	var base: String = request.manager_name + "|" + request.club_name + "|" + request.home_town + "|" + str(request.seed)
	for attempt: int in MAX_ID_TRIES:
		var candidate: String = "camp-" + _hex_of(ID_MATERIAL + base + "|" + str(attempt)).substr(0, 16)
		if not DirAccess.dir_exists_absolute(_saves_dir.path_join(candidate)) and not FileAccess.file_exists(_saves_dir.path_join(candidate)):
			return candidate
	return ""


# {
#   責務: [_average_overall: 指定した配布チームの平均の総合値（チームごとの選手の平均の平均）を求めます]
#   処理: [1: 各チームの選手の総合値を平均する; 2: チームの平均を平均する]
#   引数: [team_ids: 対象のチームID; choices_by_id: 配布チーム; overall_max: 総合値の上限]
#   戻り値: [float: 平均の総合値（対象が無い時は0）]
# }
static func _average_overall(team_ids: Array, choices_by_id: Dictionary, overall_max: float) -> float:
	var sum: float = 0.0
	var count: int = 0
	for team_id: Variant in team_ids:
		var choice: Dictionary = choices_by_id[str(team_id)] as Dictionary
		var records: Array = []
		records.append_array(choice.get("starters", []) as Array)
		records.append_array(choice.get("bench", []) as Array)
		if records.is_empty():
			continue
		var team_sum: float = 0.0
		for record: Variant in records:
			team_sum += TransferPricing.overall_of(record as Dictionary, overall_max)
		sum += team_sum / float(records.size())
		count += 1
	if count == 0:
		return 0.0
	return sum / float(count)


# {
#   責務: [_uuid_from: 材料から UUID の形の文字列を作ります]
#   処理: [1: SHA-256の16進を得る; 2: 先頭32桁を8-4-4-4-12の形にする]
#   引数: [material: 材料の文字列]
#   戻り値: [String: 小文字の UUID の形]
# }
static func _uuid_from(material: String) -> String:
	var hex: String = _hex_of(material).substr(0, 32)
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20, 12)]


# {
#   責務: [_hex_of: 文字列の SHA-256 を16進の文字列にします]
#   処理: [1: ハッシュの文脈を開始する; 2: UTF-8の材料を入れる; 3: 16進にする]
#   引数: [material: 材料の文字列]
#   戻り値: [String: 64桁の小文字の16進]
# }
static func _hex_of(material: String) -> String:
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(material.to_utf8_buffer())
	return context.finish().hex_encode()


# {
#   責務: [_diagnostic_text: チームデータの読込の問題を一つの文字列にします]
#   処理: [1: 診断の説明を順に連ねる; 2: 無ければ不明と返す]
#   引数: [loaded: チームデータの読込結果]
#   戻り値: [String: 問題の説明]
# }
static func _diagnostic_text(loaded: TeamLoadResult) -> String:
	var parts: PackedStringArray = []
	for item: TeamDataDiagnostic in loaded.diagnostics:
		parts.append(item.field + ": " + item.message)
	if parts.is_empty():
		return "不明"
	return "; ".join(parts)
