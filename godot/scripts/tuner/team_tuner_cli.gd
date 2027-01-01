# {
#   責務: [TeamTunerCli: コマンドラインの引数を読み、チューナーを実行して出力JSONを書き、終了コードでプロセスを終えます]
#   処理: [1: --input・--output・--cancelを読む; 2: 入力を読んで検証する; 3: 実行して出力JSONを書く; 4: 終了コードを返す]
#   補足: [使い方: godot --headless --path godot --script res://scripts/tuner/team_tuner_cli.gd -- --input 入力.json --output 出力.json [--cancel 合図ファイル]。終了コード: 0=成功、2=入力誤り、3=途中中止、4=完走した試合が0。出力先以外には書きません]
# }
extends SceneTree


# {
#   責務: [_init: 引数を読み、実行して終了コードでプロセスを終えます]
#   処理: [1: 引数からパスを取り出す; 2: 入力を読む（誤りは2）; 3: 出力先が入力・チーム・相手のどれかと同じなら何も書かず2; 4: 実行して出力を書く（書けなければ2）; 5: 終了コードで終える]
#   引数: []
#   戻り値: [void]
#   副作用: [出力JSONを書きます。プロセスを終了します]
# }
func _init() -> void:
	var args: Dictionary = _parse_args(OS.get_cmdline_user_args())
	var input_path: String = str(args.get("input", ""))
	var output_path: String = str(args.get("output", ""))
	if input_path.is_empty() or output_path.is_empty():
		push_error("使い方: --input 入力.json --output 出力.json")
		quit(2)
		return
	var loaded: Dictionary = TeamTunerCliInput.load(input_path)
	if not loaded.get("ok", false):
		push_error(str(loaded.get("error", "入力誤り")))
		quit(2)
		return
	var guarded: Array = [input_path]
	guarded.append_array((loaded["config"] as Dictionary)["paths"] as Array)
	if _is_guarded(output_path, guarded):
		push_error("出力先が入力・チーム・相手のファイルと同じなので書きません（元のファイルは書き換えません）: " + output_path)
		quit(2)
		return
	var result: Dictionary = TeamTunerCliRun.execute(loaded["config"] as Dictionary, str(args.get("cancel", "")))
	if not _write_output(output_path, result["output"] as Dictionary):
		push_error("出力先を書けません: " + output_path)
		quit(2)
		return
	print("KADOCALCIO_TEAM_TUNER_CLI: exit=%d" % TeamEditorNumber.as_int(result["exit_code"]))
	quit(TeamEditorNumber.as_int(result["exit_code"]))


# {
#   責務: [_is_guarded: 出力先が、守るファイルのどれかと同じかを返します（正規化した絶対パスで比べ、Windowsでは大文字小文字を無視します）]
#   処理: [1: 出力先を正規化する; 2: 守るファイルを一つずつ正規化して比べる]
#   引数: [output_path: 出力先のパス; guarded: 守るファイルのパスの配列（入力・チーム・相手）]
#   戻り値: [bool: どれかと同じファイルならtrue]
# }
static func _is_guarded(output_path: String, guarded: Array) -> bool:
	var target: String = _normalized(output_path)
	for path_value: Variant in guarded:
		if _normalized(str(path_value)) == target:
			return true
	return false


# {
#   責務: [_normalized: パスを正規化した絶対パスにします（区切り・「.」「..」・相対パスを整え、Windowsでは小文字にします）]
#   処理: [1: 区切りを/にする; 2: 相対パスなら今のフォルダを前に付ける; 3: 余分な区切りや「.」「..」を整える; 4: Windowsなら小文字にする]
#   引数: [path: 元のパス]
#   戻り値: [String: 正規化したパス]
# }
static func _normalized(path: String) -> String:
	var text: String = path.replace("\\", "/")
	if not text.is_absolute_path():
		var folder: DirAccess = DirAccess.open(".")
		if folder != null:
			text = folder.get_current_dir().path_join(text)
	text = text.simplify_path()
	if OS.get_name() == "Windows":
		text = text.to_lower()
	return text


# {
#   責務: [_parse_args: --名前 値 の組を辞書にします]
#   処理: [1: 先頭から二つずつ読む; 2: 名前の「--」を外して辞書に入れる; 3: 値が無い名前は無視する]
#   引数: [args: 引数の配列]
#   戻り値: [Dictionary: 名前から値]
# }
static func _parse_args(args: PackedStringArray) -> Dictionary:
	var parsed: Dictionary = {}
	var index: int = 0
	while index + 1 < args.size():
		if args[index].begins_with("--"):
			parsed[args[index].trim_prefix("--")] = args[index + 1]
		index += 2
	return parsed


# {
#   責務: [_write_output: 出力の辞書をJSONとして書きます]
#   処理: [1: 書き込み用に開く（失敗ならfalse）; 2: 整形したJSONを書く]
#   引数: [path: 出力先; output: 出力の辞書]
#   戻り値: [bool: 書けたならtrue]
#   副作用: [ファイルを上書きします]
# }
func _write_output(path: String, output: Dictionary) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(output, "\t"))
	return true
