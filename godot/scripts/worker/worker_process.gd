# {
#   責務: [WorkerProcess: 親側から1つの計算用プロセスを扱う部品です。起動・行の受取り（別スレッド）・送信・強制終了を担当します]
#   フィールド: [pid: 子のプロセス番号（起動できなければ -1）; _stdio: 子との双方向のパイプ; _reader: 出力を読む別スレッド; _inbox: 読み取り済みの仕事の行の待ち行列; _ended: 出力の終わり（子の終了）の印]
#   処理: [1: spawn で子を起動し、出力を読む別スレッドを始める; 2: poll で溜まった行を主スレッドが取り出す; 3: send で1行を書く; 4: kill で強制終了する; 5: close で読取りスレッドを待ち合わせる]
#   補足: [読取りだけを別スレッドで行い、計算は子プロセスが行います。主スレッドは読取りの待ちをしません]
# }
class_name WorkerProcess
extends RefCounted

var pid: int = -1
var _stdio: FileAccess = null
var _reader: Thread = null
var _mutex: Mutex = Mutex.new()
var _inbox: Array = []
var _ended: bool = false
var _bad_lines: int = 0
var _exited: bool = false


# {
#   責務: [spawn: 計算用プロセスを起動し、その出力を読む別スレッドを始めます]
#   処理: [1: execute_with_pipe で起動する; 2: 番号と入出力のパイプを保存する; 3: 起動できなければ null を返す; 4: 読取りスレッドを始める]
#   引数: [engine: 実行ファイルの場所; args: 引数]
#   戻り値: [WorkerProcess: 起動したプロセス。起動できない時は null]
# }
static func spawn(engine: String, args: PackedStringArray) -> WorkerProcess:
	if engine.is_empty():
		return null
	var info: Dictionary = OS.execute_with_pipe(engine, args)
	if info.is_empty() or not info.has("pid") or not info.has("stdio"):
		return null
	var process: WorkerProcess = WorkerProcess.new()
	process.pid = info["pid"] as int
	process._stdio = info["stdio"] as FileAccess
	if process.pid <= 0 or process._stdio == null:
		return null
	process._reader = Thread.new()
	if process._reader.start(process._read_output) != OK:
		return null
	return process


# {
#   責務: [_read_output: 子の出力を1行ずつ読み、仕事の行だけを待ち行列へ入れます（別スレッドで動きます）]
#   処理: [1: 1行読む; 2: 出力の終わりなら印を立てて終わる; 3: 仕事の行を解読して待ち行列へ入れる（壊れた行は数えるだけ）]
#   引数: []
#   戻り値: [void]
# }
func _read_output() -> void:
	while true:
		var line: String = _stdio.get_line()
		# execute_with_pipe の読取りは eof_reached が立たないため、終了済みで空行なら終わりと判定します。
		if line.is_empty():
			if not _probe_running():
				break
			OS.delay_msec(1)
			continue
		var message: Dictionary = WorkerProtocol.decode_line(line)
		if message.is_empty():
			if not line.begins_with(WorkerProtocol.MARKER):
				continue
			_mutex.lock()
			_bad_lines += 1
			_mutex.unlock()
			continue
		_mutex.lock()
		_inbox.append(message)
		_mutex.unlock()
	_mutex.lock()
	_ended = true
	_mutex.unlock()


# {
#   責務: [poll: 読み取り済みの仕事の行を主スレッドが取り出します（待ちはしません）]
#   処理: [1: 鍵を取って待ち行列を複製し空にする]
#   引数: []
#   戻り値: [Array: {"type", "payload"} の辞書の配列]
# }
func poll() -> Array:
	_mutex.lock()
	var taken: Array = _inbox.duplicate()
	_inbox.clear()
	_mutex.unlock()
	return taken


# {
#   責務: [is_output_ended: 子の出力が終わった（子が終わった、または読めなくなった）かを返します]
#   処理: [1: 鍵を取って印を読む]
#   引数: []
#   戻り値: [bool: 終わっていればtrue]
# }
func is_output_ended() -> bool:
	_mutex.lock()
	var ended: bool = _ended
	_mutex.unlock()
	return ended


# {
#   責務: [is_alive: 子のプロセスがまだ動いているかを返します]
#   処理: [1: 終了を確認済みなら偽を返す（OS へ問い合わせない）; 2: OS に問い合わせる]
#   引数: []
#   戻り値: [bool: 動いていればtrue]
# }
func is_alive() -> bool:
	return _probe_running()


# {
#   責務: [_probe_running: 子が動いているかを調べます。回収しない方法（Linux は /proc の状態）で見るため、終了した子を回収する時のエラー表示が出ず、一度終了を確かめたら以後は調べません]
#   処理: [1: 鍵を取る; 2: 終了済みか番号が無ければ偽; 3: 状態を調べ、終わっていれば終了済みの印を立てる]
#   引数: []
#   戻り値: [bool: 動いていればtrue]
# }
func _probe_running() -> bool:
	_mutex.lock()
	var running: bool = false
	if pid > 0 and not _exited:
		running = pid_is_alive(pid)
		_exited = not running
	_mutex.unlock()
	return running


# {
#   責務: [pid_is_alive: 番号のプロセスが動いているかを、回収せずに調べます（試験用。Linux は /proc の状態を見ます）]
#   処理: [1: /proc があれば状態を読み、終了済み（Z）・無い番号は偽; 2: /proc が無ければ OS に問い合わせる]
#   引数: [value: プロセス番号]
#   戻り値: [bool: 動いていればtrue]
# }
static func pid_is_alive(value: int) -> bool:
	return pid_is_alive_by(value, DirAccess.dir_exists_absolute("/proc"))


# {
#   責務: [pid_is_alive_by: 確認の方法を指定して、番号の子が生きているかを返します（試験で両方の経路を通すために分けています）]
#   処理: [1: 番号が不正なら偽; 2: /procを使わない時はOS.is_process_runningで調べる（Windowsはこの経路です。Linuxでは終了後に刈り取るため、終了後の再確認はしません）; 3: /procを使う時は状態を読み、ゾンビは終わった扱いにする]
#   引数: [value: 子プロセスの番号; use_proc: /procで調べるか]
#   戻り値: [bool: 生きていればtrue]
# }
static func pid_is_alive_by(value: int, use_proc: bool) -> bool:
	if value <= 0:
		return false
	if not use_proc:
		return OS.is_process_running(value)
	var stat_path: String = "/proc/%d/stat" % value
	if not FileAccess.file_exists(stat_path):
		return false
	# /proc のファイルは長さが 0 と表示されるため、長さで読むと空になります。決まった大きさを読みます。
	var stat_file: FileAccess = FileAccess.open(stat_path, FileAccess.READ)
	if stat_file == null:
		return false
	var text: String = stat_file.get_buffer(512).get_string_from_utf8()
	stat_file.close()
	var after_name: int = text.rfind(")")
	return after_name >= 0 and text.length() > after_name + 2 and text.substr(after_name + 2, 1) != "Z"


# {
#   責務: [send: 子へ1件（種類と中身）を1行で書きます。子が終わっていれば何もしません]
#   処理: [1: 子が動いているか確かめる; 2: 行を作って書く]
#   引数: [message_type: 種類; payload: 中身]
#   戻り値: [bool: 書けた時はtrue]
# }
func send(message_type: String, payload: Variant) -> bool:
	if _stdio == null or not is_alive():
		return false
	_stdio.store_string(WorkerProtocol.encode_line(message_type, payload))
	# パイプは内部で溜めるため、1件ごとに流し出して子へ確実に届けます。
	_stdio.flush()
	return true


# {
#   責務: [bad_line_count: 子から受けた壊れた仕事の行の数を返します（検査と診断に使います）]
#   処理: [1: 鍵を取って数える]
#   引数: []
#   戻り値: [int: 壊れた行の数]
# }
func bad_line_count() -> int:
	_mutex.lock()
	var count: int = _bad_lines
	_mutex.unlock()
	return count


# {
#   責務: [kill: 子を強制終了します（応答しない子を終わらせる最後の手段）]
#   処理: [1: 番号が有効なら OS.kill する]
#   引数: []
#   戻り値: [void]
# }
func kill() -> void:
	if pid > 0 and is_alive():
		OS.kill(pid)


# {
#   責務: [close: 子の出力を読む別スレッドを待ち合わせて、パイプを手放します（子が終わった後に呼びます）]
#   処理: [1: 読取りスレッドが終わるまで待つ; 2: パイプの参照を外す]
#   引数: []
#   戻り値: [void]
# }
func close() -> void:
	if _reader != null:
		_reader.wait_to_finish()
		_reader = null
	_stdio = null
