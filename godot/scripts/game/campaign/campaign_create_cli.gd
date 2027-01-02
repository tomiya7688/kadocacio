# {
#   責務: [CampaignCreateCli: 新規クラブの作成を画面なしで行う入口です（既存の evaluator の CLI と同じく Godot の --script で起動します）]
#   フィールド: [DEFAULT_TEMPLATE: 既定の雛形のID; REQUIRED_KEYS: 必須の引数の名前; HEX_PATTERN: 色の形（#RRGGBB）]
#   補足: [起動: godot --headless --path godot --script res://scripts/game/campaign/campaign_create_cli.gd -- --manager 名 --club 名 --short 略称 --town 町 --primary #RRGGBB --secondary #RRGGBB --seed 整数 [--saves-dir 保存先] [--template ID]。成功は終了コード0、失敗は1、引数の誤りは2。結果は1行のJSONを表示します]
# }
extends SceneTree

const DEFAULT_TEMPLATE: String = "local_start"
const REQUIRED_KEYS: Array[String] = ["--manager", "--club", "--short", "--town", "--primary", "--secondary", "--seed"]
const HEX_PATTERN: String = "^#[0-9A-Fa-f]{6}$"
const OPTIONAL_KEYS: Array[String] = ["--saves-dir", "--template"]


# {
#   責務: [_init: 引数を読んで作成し、結果を表示して終了します]
#   処理: [1: ユーザー引数を取り出す; 2: run で作成する; 3: 結果の文字列を表示し、終了コードで終える]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _init() -> void:
	var outcome: Dictionary = run(OS.get_cmdline_user_args())
	print(str(outcome["text"]))
	var exit_code: int = JsonValue.integer(outcome["exit"])
	quit(exit_code)


# {
#   責務: [run: 引数から入力を作り、キャンペーンを作って結果を返します（試験からも直接呼べます）]
#   処理: [1: 引数を検査して入力にする（誤りは終了コード2）; 2: 工場で作る; 3: 成功・失敗を1行のJSONにする]
#   引数: [args: --で始まる名前と値の並び（Godotの引数の後の部分）]
#   戻り値: [Dictionary: exit（終了コード）・text（表示する1行のJSON）]
#   副作用: [成功した時だけ保存先に新しいキャンペーンのフォルダを作ります]
# }
static func run(args: PackedStringArray) -> Dictionary:
	var parsed: Dictionary = parse_args(args)
	if not (parsed["ok"] as bool):
		return {"exit": 2, "text": _json({"ok": false, "error": parsed["error"]})}
	var values: Dictionary = parsed["values"] as Dictionary
	var request: CampaignCreateRequest = CampaignCreateRequest.new()
	request.manager_name = str(values["--manager"])
	request.club_name = str(values["--club"])
	request.club_short_name = str(values["--short"])
	request.home_town = str(values["--town"])
	request.primary_color = Color.html(str(values["--primary"]))
	request.secondary_color = Color.html(str(values["--secondary"]))
	var template_id: String = str(values.get("--template", DEFAULT_TEMPLATE))
	var env: Dictionary = CampaignFactory.load_env()
	if not (env["ok"] as bool):
		return {"exit": 1, "text": _json({"ok": false, "error": str(env.get("error", ""))})}
	# 知らない雛形は引数の誤りとして終了コード2を返します（作成の前に確かめます）。
	if (env["templates"] as CampaignTemplateCatalog).template(template_id).is_empty():
		return {"exit": 2, "text": _json({"ok": false, "error": "知らない開始の雛形です: " + template_id})}
	request.campaign_template_id = StringName(template_id)
	request.seed = int(str(values["--seed"]))
	var saves_dir: String = str(values.get("--saves-dir", CampaignSaveStore.default_saves_dir()))
	var result: CampaignCreateResult = CampaignFactory.new(saves_dir).create(request)
	if not result.ok:
		return {"exit": 1, "text": _json({"ok": false, "error": result.error, "problems": result.problems})}
	return {"exit": 0, "text": _json({"ok": true, "campaign_id": result.campaign_id, "directory": result.directory, "report": result.report})}


# {
#   責務: [parse_args: 引数の名前と値の組を検査して辞書にします]
#   処理: [1: 名前と値を一組ずつ読む（値が無い・知らない名前は誤り）; 2: 必須の名前が揃っているか確かめる; 3: 色の形と整数の種を確かめる]
#   引数: [args: 引数の並び]
#   戻り値: [Dictionary: ok（成功の真偽）・values（名前から値の辞書）・error（誤りの理由）]
# }
static func parse_args(args: PackedStringArray) -> Dictionary:
	var values: Dictionary = {}
	var index: int = 0
	while index < args.size():
		var key: String = args[index]
		if not (REQUIRED_KEYS.has(key) or OPTIONAL_KEYS.has(key)):
			return {"ok": false, "values": {}, "error": "知らない引数です: " + key}
		if index + 1 >= args.size():
			return {"ok": false, "values": {}, "error": "値がありません: " + key}
		values[key] = args[index + 1]
		index += 2
	for key: String in REQUIRED_KEYS:
		if not values.has(key):
			return {"ok": false, "values": {}, "error": "引数が足りません: " + key}
	var color_pattern: RegEx = RegEx.new()
	color_pattern.compile(HEX_PATTERN)
	for key: String in ["--primary", "--secondary"]:
		if color_pattern.search(str(values[key])) == null:
			return {"ok": false, "values": {}, "error": key + " は #RRGGBB の形で指定します"}
	if not str(values["--seed"]).is_valid_int():
		return {"ok": false, "values": {}, "error": "--seed は整数で指定します"}
	if values.has("--saves-dir") and str(values["--saves-dir"]).strip_edges().is_empty():
		return {"ok": false, "values": {}, "error": "--saves-dir は空にできません"}
	return {"ok": true, "values": values, "error": ""}


# {
#   責務: [_json: 辞書を1行のJSON文字列にします]
#   処理: [1: キーの順を固定して JSON にする]
#   引数: [value: 辞書]
#   戻り値: [String: JSON の文字列]
# }
static func _json(value: Dictionary) -> String:
	return JSON.stringify(value)
