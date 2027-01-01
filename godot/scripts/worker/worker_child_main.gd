# {
#   責務: [WorkerChildMain: 計算用プロセスの本体です。標準入力から親の指示を読み、仕事の処理を進め、結果を標準出力へ1行ずつ書きます]
#   フィールド: [_inbox: 読み取り済みの指示の待ち行列（読取りの別スレッドが書き、主スレッドが読む）; _input_closed: 入力の終わり（親の終了）を示す印]
#   処理: [1: 読取りの別スレッドで標準入力を行単位に分け、仕事の行だけを受け取る; 2: 主スレッドで指示を処理し、仕事を1回分進める; 3: 送る行を標準出力へ書く; 4: 入力が終わった時か end の後で仕事が無くなったら終わる]
#   補足: [標準出力にはGodotの起動表示も出るため、仕事の行は印（WorkerProtocol.MARKER）で区別します。親が終わると入力が閉じるので、子は自分で終わります。試験用の --crash-once-file と --crash-fixture=識別子 を付けた時だけ、その印の試合で異常終了します。試験用の --stderr-noise=行数 を付けると、準備の前に標準エラーへその行数を書きます]
# }
class_name WorkerChildMain
extends RefCounted

const IDLE_USEC: int = 2000
# 1バイトずつ読みます（要求した大きさが揃うまで待つ読み方だと、行が届いても返らないため）。
const READ_CHUNK: int = 1

var _inbox: Array = []
var _mutex: Mutex = Mutex.new()
var _input_closed: bool = false
var _reader: Thread = null


# {
#   責務: [run: 計算用プロセスとして動きます。終わるまで戻りません]
#   処理: [1: 仕事の処理を種類から作る（未知の種類は終了コード2）; 2: 読取りの別スレッドを始める; 3: ready を送る; 4: 指示を処理し、仕事を進め、送信分を書き、終わりの条件で抜ける]
#   引数: [kind: 仕事の種類]
#   戻り値: [int: 終了コード（0は正常）]
# }
func run(kind: String) -> int:
	var session: WorkerChildSession = WorkerJobRegistry.create_session(kind)
	if session == null:
		return 2
	_reader = Thread.new()
	_reader.start(_read_input)
	_write_stderr_noise(WorkerLaunch.child_option("stderr-noise").to_int())
	_write("ready", {"pid": OS.get_process_id(), "rss_kb": _rss_kb()})
	var crash_file: String = WorkerLaunch.child_option("crash-once-file")
	var crash_fixture: String = WorkerLaunch.child_option("crash-fixture")
	var finishing: bool = false
	while true:
		for message: Dictionary in _take_inbox():
			if message["type"] == "end":
				finishing = true
				continue
			if message["type"] == "jobs" and (_crash_once(crash_file) or _has_fixture(message["payload"], crash_fixture)):
				OS.kill(OS.get_process_id())
			session.accept(message)
		if _is_input_closed():
			session.accept({"type": "cancel", "payload": null})
		var progressed: bool = session.work()
		for item_value: Variant in session.take_outbox():
			var item: Dictionary = item_value as Dictionary
			_write(str(item["type"]), item["payload"])
		if session.is_idle() and (finishing or _is_input_closed()):
			if not _is_input_closed():
				# 親が標準入力を開けたままだと読取りスレッドが終わらず、エンジンの終了が止まるため、自分で終わります。
				OS.kill(OS.get_process_id())
			return 0
		if not progressed:
			OS.delay_usec(IDLE_USEC)
	return 0


# {
#   責務: [_read_input: 標準入力を読み、行ごとに指示へ変えて待ち行列へ入れます（別スレッドで動きます）]
#   処理: [1: バイト列を読む（空なら入力の終わり）; 2: 改行ごとに行を作る（1バイトずつ追加し、改行で区切るため長い行でも時間が増えない）; 3: 仕事の行だけを待ち行列へ入れる; 4: 終わりに入力の終わりの印を立てる]
#   引数: []
#   戻り値: [void]
# }
func _read_input() -> void:
	var buffer: PackedByteArray = PackedByteArray()
	while true:
		var chunk: PackedByteArray = OS.read_buffer_from_stdin(READ_CHUNK)
		if chunk.is_empty():
			break
		# 1バイトずつ届くため、改行が来た時だけ行を作ります（毎回の検索は長い行で時間がかかるため）。
		for byte: int in chunk:
			if byte != 10:
				buffer.append(byte)
				continue
			var message: Dictionary = WorkerProtocol.decode_line(buffer.get_string_from_utf8())
			buffer.clear()
			if not message.is_empty():
				_mutex.lock()
				_inbox.append(message)
				_mutex.unlock()
	_mutex.lock()
	_input_closed = true
	_mutex.unlock()


# {
#   責務: [_take_inbox: 待ち行列に溜まった指示を取り出して空にします]
#   処理: [1: 鍵を取る; 2: 複製を取り出し空にする; 3: 鍵を返す]
#   引数: []
#   戻り値: [Array: 指示の辞書の配列]
# }
func _take_inbox() -> Array:
	_mutex.lock()
	var taken: Array = _inbox.duplicate()
	_inbox.clear()
	_mutex.unlock()
	return taken


# {
#   責務: [_is_input_closed: 親との入力が閉じたか（親の終了）を返します]
#   処理: [1: 鍵を取って印を読む]
#   引数: []
#   戻り値: [bool: 閉じていればtrue]
# }
func _is_input_closed() -> bool:
	_mutex.lock()
	var closed: bool = _input_closed
	_mutex.unlock()
	return closed


# {
#   責務: [_write: 1件を標準出力へ1行で書きます]
#   処理: [1: 行を作る; 2: 末尾の改行を外して print する（print が改行を付けます）]
#   引数: [message_type: 種類; payload: 中身]
#   戻り値: [void]
# }
func _write(message_type: String, payload: Variant) -> void:
	print(WorkerProtocol.encode_line(message_type, payload).trim_suffix("\n"))


# {
#   責務: [_write_stderr_noise: 試験用に標準エラーへ行を大量に書きます（親が標準エラーを読み続けないと、子が書いた時に落ちることを確かめるため）]
#   処理: [1: 要求の行数ぶん printerr で1行ずつ書く（0以下なら何もしない）]
#   引数: [lines: 書く行数（--stderr-noise=の値）]
#   戻り値: [void]
# }
func _write_stderr_noise(lines: int) -> void:
	for index: int in range(lines):
		printerr("標準エラーの試験行 %d: 親が読み捨てるかを確かめます" % index)


# {
#   責務: [_has_fixture: 受け取った仕事の中に、試験で異常終了させる試合の識別子があるかを返します]
#   処理: [1: 識別子が空なら偽; 2: 仕事の配列を順に見て、識別子が一致する仕事があれば真]
#   引数: [payload: 仕事の配列（jobs の中身）; fixture_id: 異常終了させる試合の識別子（空なら無効）]
#   戻り値: [bool: 該当する仕事があればtrue]
# }
func _has_fixture(payload: Variant, fixture_id: String) -> bool:
	if fixture_id.is_empty() or not (payload is Array):
		return false
	for job_value: Variant in payload as Array:
		if job_value is Dictionary and str((job_value as Dictionary).get("fixture_id", "")) == fixture_id:
			return true
	return false


# {
#   責務: [_crash_once: 試験用の印のファイルがあれば消して、この1回だけ異常終了させる判定をします]
#   処理: [1: 印の指定が無ければ何もしない; 2: ファイルがあれば消して true を返す]
#   引数: [path: 印のファイルの場所（空なら無効）]
#   戻り値: [bool: 異常終了させるならtrue]
# }
func _crash_once(path: String) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	DirAccess.remove_absolute(path)
	return true


# {
#   責務: [_rss_kb: このプロセスの常駐メモリ（VmRSS、KB）を /proc から読みます（Linux以外は0）]
#   処理: [1: cat で /proc/自分のpid/status を読む; 2: VmRSS の行の数字を取り出す]
#   引数: []
#   戻り値: [int: KB。読めない時は0]
# }
func _rss_kb() -> int:
	var output: Array = []
	OS.execute("cat", ["/proc/%d/status" % OS.get_process_id()], output, true)
	if output.is_empty():
		return 0
	for line: String in str(output[0]).split("\n"):
		if line.begins_with("VmRSS:"):
			return line.substr(6).strip_edges().split(" ")[0].to_int()
	return 0
