# {
#   責務: [ProcessMemory: 自分のプロセスの常駐メモリ（VmRSS）を /proc から読みます]
#   補足: [/proc のファイルは長さが0と表示されるため、get_file_as_string では空になります。そのため get_buffer で実際の中身を読みます]
# }
class_name ProcessMemory
extends RefCounted

const STATUS_PATH: String = "/proc/self/status"
const READ_BYTES: int = 4096


# {
#   責務: [rss_kb: このプロセスの常駐メモリ（VmRSS、KB）を返します（Linux以外や読めない時は0）]
#   処理: [1: Linux以外は0を返す; 2: /proc/self/status を開けなければ0を返す; 3: 先頭の4096バイトを読み、VmRSS の行の数字を取り出す; 4: 見つからなければ0を返す]
#   引数: []
#   戻り値: [int: 常駐メモリのKB（測れなければ0）]
# }
static func rss_kb() -> int:
	if OS.get_name() != "Linux":
		return 0
	var file: FileAccess = FileAccess.open(STATUS_PATH, FileAccess.READ)
	if file == null:
		return 0
	var text: String = file.get_buffer(READ_BYTES).get_string_from_utf8()
	file.close()
	for line: String in text.split("\n"):
		if line.begins_with("VmRSS:"):
			var parts: PackedStringArray = line.substr(6).strip_edges().split(" ", false)
			if not parts.is_empty() and parts[0].is_valid_int():
				return parts[0].to_int()
	return 0
