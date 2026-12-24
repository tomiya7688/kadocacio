# {
#   責務: [TeamReferenceUpdater: 呼び出し元が渡したJSONファイルの一覧に限って、旧IDを新IDへ置き換えます。対象ファイルは自分では探しません]
#   フィールド: []
# }
class_name TeamReferenceUpdater
extends RefCounted


# {
#   責務: [replace_in_files: 渡された各JSONの中の旧IDを新IDへ置き換え、更新したファイルと飛ばしたファイルを報告します]
#   処理: [1: 旧IDが空か同じなら何もしません; 2: 存在しないファイルは対象外として無言で飛ばします; 3: 読めないファイルは理由を付けて報告します; 4: 内容が変わるファイルだけを一時ファイル経由で書き換えます; 5: 書けないファイルは理由を付けて報告します]
#   引数: [files: 置換を試すJSONの絶対パス一覧; old_id: 旧ID（旧パスID）; new_id: 新しい永続ID; rename: 書込み時の改名の実装（空なら既定）。試験で書込み失敗を起こすために差し替えます]
#   戻り値: [Dictionary: updated（更新したパスの配列）・skipped（path・reasonを持つ辞書の配列）。Python参照は失敗を無言で飛ばしますが、ここでは理由を返します]
# }
static func replace_in_files(files: PackedStringArray, old_id: String, new_id: String, rename: Callable = Callable()) -> Dictionary:
	# 処理は呼び出し元の一覧に限り、ほかのファイルを探しに行きません。
	var updated: PackedStringArray = []
	var skipped: Array = []
	if old_id.is_empty() or old_id == new_id:
		return {"updated": updated, "skipped": skipped}
	for path: String in files:
		# Python参照と同じく、存在しない候補は失敗ではなく対象外として扱います。
		if not FileAccess.file_exists(path):
			continue
		var document: Dictionary = StrictJsonReader.read_file(path)
		if not (document["error"] as String).is_empty():
			skipped.append({"path": path, "reason": "読めません: " + (document["error"] as String)})
			continue
		var replaced: Dictionary = _replace_value(document["data"], old_id, new_id)
		if not replaced["changed"]:
			continue
		var written: Dictionary = TeamFileStore.write_json_atomic(path, replaced["value"], rename)
		if not written["ok"]:
			skipped.append({"path": path, "reason": "書けません: " + (written["error"] as String)})
			continue
		updated.append(path)
	return {"updated": updated, "skipped": skipped}


# {
#   責務: [_replace_value: JSON値の中の旧IDを、キーと値の両方で新IDへ置き換えた新しい値を作ります]
#   処理: [1: 辞書は各キーを置き換え、同じキーに当たったら後の値を採用します（Python参照と同じ）; 2: 配列は要素ごとに置き換えます; 3: 文字列が旧IDと一致すれば新IDにします]
#   引数: [value: 置き換える元の値; old_id: 旧ID; new_id: 新ID]
#   戻り値: [Dictionary: value（置き換え後の新しい値）・changed（一箇所でも変わればtrue）]
# }
static func _replace_value(value: Variant, old_id: String, new_id: String) -> Dictionary:
	# 元の値は書き換えず、変わった場合だけ新しい構造を返します。
	if value is Dictionary:
		var source: Dictionary = value as Dictionary
		var result: Dictionary = {}
		var changed: bool = false
		for key: Variant in source.keys():
			var new_key: Variant = key
			if str(key) == old_id:
				new_key = new_id
				changed = true
			var item: Dictionary = _replace_value(source[key], old_id, new_id)
			changed = changed or item["changed"]
			result[new_key] = item["value"]
		return {"value": result, "changed": changed}
	if value is Array:
		var items: Array = []
		var any_changed: bool = false
		for item_value: Variant in value as Array:
			var item: Dictionary = _replace_value(item_value, old_id, new_id)
			any_changed = any_changed or item["changed"]
			items.append(item["value"])
		return {"value": items, "changed": any_changed}
	if value is String and (value as String) == old_id:
		return {"value": new_id, "changed": true}
	return {"value": value, "changed": false}
