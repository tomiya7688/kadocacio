# {
#   責務: [WorkerProtocol: 計算用プロセスと親の間で1行1件のJSONを作り、読み取ります（Godotの起動表示などの行は印で区別します）]
#   フィールド: [MARKER: 計算用の行の先頭の印（この印で始まる行だけを仕事の行として読みます）; MESSAGE_KEY: 種類のキー; PAYLOAD_KEY: 中身のキー]
#   処理: [1: 種類と中身を1行にまとめる（中身は Marshalls.variant_to_base64 で書くので小数の最後の1ビットまで保ちます）; 2: 行を読み、印が無い・JSONが壊れた行は空の辞書にして捨てる]
#   補足: [標準入出力はテキストの行として扱い、改行は含まれません（JSONが改行をエスケープします）。中身は base64 の文字列なので、JSON の中で改行も引用符も入りません。第2引数 false によりオブジェクトは受け渡しません（小数は往復で完全に一致することを実測済み）。利用者の端末には待ち受けを開きません]
# }
class_name WorkerProtocol
extends RefCounted

const MARKER: String = "KDCW1 "
const MESSAGE_KEY: String = "t"
const PAYLOAD_KEY: String = "v"


# {
#   責務: [encode_line: 種類と中身を1行の文字列（印・JSON・改行）にします]
#   処理: [1: 中身を Marshalls.variant_to_base64（オブジェクトは含めない）で文字列にする; 2: 種類と中身をJSONにし、印を付けて改行で終える]
#   引数: [message_type: 種類（例 start・jobs・status・result）; payload: 中身（任意の値）]
#   戻り値: [String: 改行を含む1行。そのまま標準入出力へ書けます]
# }
static func encode_line(message_type: String, payload: Variant) -> String:
	var body: Dictionary = {MESSAGE_KEY: message_type, PAYLOAD_KEY: Marshalls.variant_to_base64(payload, false)}
	return MARKER + JSON.stringify(body) + "\n"


# {
#   責務: [decode_line: 受け取った1行を種類と中身の辞書にします。仕事の行でなければ空の辞書を返します]
#   処理: [1: 印で始まるか調べる; 2: 印の後ろを JSON として読む（壊れていれば表示せず空にする）; 3: 種類と中身を取り出し、中身は Marshalls.base64_to_variant で戻す]
#   引数: [line: 1行の文字列（改行は除く）]
#   戻り値: [Dictionary: {"type": 種類, "payload": 中身}。壊れた行や印の無い行は空の辞書]
# }
static func decode_line(line: String) -> Dictionary:
	if not line.begins_with(MARKER):
		return {}
	var json: JSON = JSON.new()
	# JSON.new().parse は壊れた行でも誤りを表示せず、戻り値だけで判定します。
	if json.parse(line.substr(MARKER.length())) != OK or not (json.data is Dictionary):
		return {}
	var body: Dictionary = json.data as Dictionary
	if not body.has(MESSAGE_KEY) or not body.has(PAYLOAD_KEY) or not (body[MESSAGE_KEY] is String) or not (body[PAYLOAD_KEY] is String):
		return {}
	return {"type": str(body[MESSAGE_KEY]), "payload": Marshalls.base64_to_variant(str(body[PAYLOAD_KEY]), false)}
