# {
#   責務: [FailingTeamFileStore: 保存だけを失敗させ、退避ファイルが残った場合の画面状態を検査するための代役です]
#   フィールド: [partial_path: 作成済みとして返す新しいファイル。空なら何も作れていない失敗]
# }
extends TeamFileStore

# 新しいファイルだけ作れた失敗を再現する時に、そのパスを入れます。
var partial_path: String = ""


# {
#   責務: [save: 引数を書き換えた後に失敗を返します]
#   処理: [1: 本物と同じく引数を変えます; 2: 退避ファイル付きの失敗を返します]
#   引数: [payload: 保存するチーム; source_relative: 元ファイル; folder_name: 保存先]
#   戻り値: [Dictionary: 失敗した保存結果。pathはpartial_path]
# }
func save(payload: Dictionary, _source_relative: String = "", _folder_name: Variant = null) -> Dictionary:
	payload["チームID"] = "changed-by-store"
	return {
		"ok": false, "path": partial_path, "id": "", "error": "書き込めません（検査用）",
		"references": {}, "leftover": ["C:/leftover/team.json.bak"],
	}
