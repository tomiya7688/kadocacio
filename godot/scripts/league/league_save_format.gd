# {
#   責務: [LeagueSaveFormat: リーグセーブの形式版の判定・検証・旧形式の移行を、ファイルに触れずに行います]
#   フィールド: [CURRENT_VERSION: 現行の形式版; LEGACY_VERSION: format_versionが無い旧形式の版; LIST_KEYS: 配列でなければならないキー; DICTIONARY_KEYS: 辞書でなければならないキー]
# }
class_name LeagueSaveFormat
extends RefCounted

const CURRENT_VERSION: int = 1
const LEGACY_VERSION: int = 0
const LIST_KEYS: Array[String] = ["fixtures", "last_results", "history"]
const DICTIONARY_KEYS: Array[String] = ["league_memberships", "league_participations", "team_signature", "チームスナップショット"]


# {
#   責務: [detect_version: セーブの形式版を読み取ります]
#   処理: [1: キーが無ければ旧形式の0とします; 2: 0以上の整数値だけを受け付けます（真偽値は拒否）]
#   引数: [payload: セーブの辞書]
#   戻り値: [int: 形式版。不正なら-1]
# }
static func detect_version(payload: Dictionary) -> int:
	var value: Variant = payload.get("format_version", LEGACY_VERSION)
	# GodotのJSONは整数も実数で読むため、整数値の実数は整数として扱います。
	if value is int:
		return value if value >= 0 else -1
	if value is float and is_finite(value as float) and value == floorf(value as float) and value >= 0.0:
		return int(value as float)
	return -1


# {
#   責務: [migrate: 入力を変えずに複製し、現行形式へ移行して検証します]
#   処理: [1: 一番外側の型と形式版を確かめ、未来の版は拒否します; 2: 複製して旧形式へformat_versionを加えます; 3: 配列・辞書であるべきキーを検証します]
#   引数: [payload: 読み込んだJSONの値]
#   戻り値: [Dictionary: ok・payload（移行後の複製）・source_version・error]
# }
static func migrate(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("JSONの一番外側がオブジェクトではありません")
	var source_version: int = detect_version(payload as Dictionary)
	if source_version < 0:
		return _failure("format_versionが不正です")
	if source_version > CURRENT_VERSION:
		return _failure("未対応の未来format_versionです: %d > %d" % [source_version, CURRENT_VERSION])
	var migrated: Dictionary = (payload as Dictionary).duplicate(true)
	migrated["format_version"] = CURRENT_VERSION
	for key: String in LIST_KEYS:
		if migrated.has(key) and not migrated[key] is Array:
			return _failure("%sが配列ではありません" % key)
	for key: String in DICTIONARY_KEYS:
		if migrated.has(key) and not migrated[key] is Dictionary:
			return _failure("%sがオブジェクトではありません" % key)
	return {"ok": true, "payload": migrated, "source_version": source_version, "error": ""}


# {
#   責務: [_failure: 移行の失敗結果を作ります]
#   処理: [1: 失敗の鍵と説明を返します]
#   引数: [error: 失敗の説明]
#   戻り値: [Dictionary: ok=false・空のpayload・source_version=-1・error]
# }
static func _failure(error: String) -> Dictionary:
	return {"ok": false, "payload": {}, "source_version": -1, "error": error}
