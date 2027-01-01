# {
#   責務: [MatchViewSession: 観戦する1試合の入力を組み立て、開始済みの試合核を用意します]
#   フィールド: [error: 開始できない理由（正常なら空）; kernel: 開始済みの試合核（失敗時はnull）; home_choiceとaway_choice: 試合入力へ渡した選択データ; venue_mode: 会場区分（再戦で同じ会場を使うため保持します）]
#   補足: [試合入力の形は LeagueMatchSimulator と doc/試合境界契約.md に合わせます。演算は変更しません]
# }
class_name MatchViewSession
extends RefCounted

const AI_RETHINK_MULTIPLIER: float = 1.0
const VENUE_MODES: Array[String] = ["HOME", "NEUTRAL", "AWAY"]

var error: String = ""
var kernel: MatchKernel = null
var home_choice: Dictionary = {}
var away_choice: Dictionary = {}
var venue_mode: String = ""


# {
#   責務: [create: 2チームと会場区分から観戦用の試合を開始します]
#   処理: [1: 各チームを略称を補った選択データへ変換します; 2: 種が空なら乱数で決めます; 3: 試合入力を作って開始します]
#   引数: [home: ホームのチーム定義; away: アウェイのチーム定義; venue_mode: HOME・NEUTRAL・AWAYのいずれか; seed_text: 10進文字列の種（空なら毎回変わる種）]
#   戻り値: [MatchViewSession: 成功ならkernelを持ち、失敗ならerrorに理由を持ちます]
# }
static func create(home: TeamDefinition, away: TeamDefinition, venue_mode: String, seed_text: String = "") -> MatchViewSession:
	var chosen_seed: String = seed_text
	if chosen_seed.is_empty():
		var random: RandomNumberGenerator = RandomNumberGenerator.new()
		random.randomize()
		chosen_seed = str(random.randi())
	return from_payload(payload_for(_choice_of(home), _choice_of(away), venue_mode, chosen_seed))


# {
#   責務: [_choice_of: 略称が空のチームにPythonのチーム一覧と同じ略称を補った選択データを作ります]
#   処理: [1: 選択データへ変換します; 2: 略称が空なら、名前にkadokaを含む場合はKAD、それ以外は名前の先頭3文字にします]
#   引数: [team: チーム定義]
#   戻り値: [Dictionary: 試合入力へ渡す選択データ]
# }
static func _choice_of(team: TeamDefinition) -> Dictionary:
	var choice: Dictionary = team.to_choice()
	if (choice["short"] as String).is_empty():
		var team_name: String = choice["name"] as String
		choice["short"] = "KAD" if team_name.to_lower().contains("kadoka") else team_name.left(3)
	return choice


# {
#   責務: [rematch: 直前の試合と同じ2チーム・同じ会場で、新しい種の試合を始めます]
#   処理: [1: 直前の選択データと会場区分を使います; 2: 種は毎回乱数で決めます; 3: 試合を開始します]
#   引数: [previous: 直前に観戦していた試合]
#   戻り値: [MatchViewSession: 成功ならkernelを持ち、失敗ならerrorに理由を持ちます]
# }
static func rematch(previous: MatchViewSession) -> MatchViewSession:
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.randomize()
	return from_payload(payload_for(previous.home_choice, previous.away_choice, previous.venue_mode, str(random.randi())))


# {
#   責務: [payload_for: STARTだけを含む試合入力を組み立てます]
#   処理: [1: 契約の形式・版・固定刻みを使います; 2: 会場区分・刻み上限・種を設定します]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ; venue_mode: 会場区分; seed_text: 10進文字列の種; ai_multiplier: AIの再判断倍率（裏の計算モードと同じ値を渡します）]
#   戻り値: [Dictionary: MatchKernel.from_inputに渡す試合入力]
# }
static func payload_for(home: Dictionary, away: Dictionary, venue_mode: String, seed_text: String, ai_multiplier: float = AI_RETHINK_MULTIPLIER) -> Dictionary:
	var values: Dictionary = MatchProtocol.values()
	return {"format": values["input_format"], "version": values["version"],
		"repro_input": {"format": "kadocalcio.match-repro-input", "version": 1,
			"settings": {"fixed_physics_dt": values["max_dt"], "seed": seed_text,
				"max_steps": LeagueMatchSimulator.DEFAULT_STEP_LIMIT, "venue_mode": venue_mode,
				"ai_rethink_multiplier": ai_multiplier},
			"teams": {"home": home, "away": away}, "commands": []},
		"operations": [{"kind": "START"}]}


# {
#   責務: [from_payload: 試合入力から試合核を作り、開始と処理の登録まで行います]
#   処理: [1: 入力を検証して試合核を作ります; 2: STARTと刻み表の登録を行います; 3: 拒否されたら理由を残します]
#   引数: [payload: 試合入力]
#   戻り値: [MatchViewSession: 成功ならkernelを持ち、失敗ならerrorに理由を持ちます]
# }
static func from_payload(payload: Dictionary) -> MatchViewSession:
	var session: MatchViewSession = MatchViewSession.new()
	var created: MatchKernel = MatchKernel.from_input(payload)
	if not created.error.is_empty():
		session.error = created.error
	elif not created.apply({"kind": "START"}):
		session.error = created.error
	elif not MatchTickSchedule.register(created):
		session.error = created.error
	else:
		session.kernel = created
		var teams: Dictionary = (payload["repro_input"] as Dictionary)["teams"] as Dictionary
		session.home_choice = teams["home"] as Dictionary
		session.away_choice = teams["away"] as Dictionary
		session.venue_mode = ((payload["repro_input"] as Dictionary)["settings"] as Dictionary)["venue_mode"] as String
	return session
