# {
#   責務: [MatchRenderQuality: 描画品質（高・標準・軽量）の保存値を判定し、観戦画面の太陽光の影とアンチエイリアスへ適用します]
#   フィールド: [HIGH・STANDARD・LIGHT: 保存値（high・standard・light）; DEFAULT: 欠けた値や未知の値の扱い（高）; VALUES: 保存値の並び（設定欄の順）; LABELS: 設定欄の表示名（VALUESと同じ順）; TOOLTIPS: 設定欄の説明（VALUESと同じ順）]
#   補足: [足元の丸い影（選手のメッシュ）は品質に関係なく残します。変えるのは太陽光の影とMSAAだけです]
# }
class_name MatchRenderQuality
extends RefCounted
## Render quality tiers. Judging is pure; apply only changes the sun's shadow and the viewport's MSAA.

const HIGH: String = "high"
const STANDARD: String = "standard"
const LIGHT: String = "light"
const DEFAULT: String = HIGH
const VALUES: PackedStringArray = ["high", "standard", "light"]
const LABELS: PackedStringArray = ["高（影あり・アンチエイリアス2倍）", "標準（影あり・アンチエイリアスなし）", "軽量（影なし・アンチエイリアスなし）"]
const TOOLTIPS: PackedStringArray = ["現在と同じ表示。既定", "影は残し、アンチエイリアスを切ります", "影とアンチエイリアスを切ります。GPUが弱い機械向け"]


# {
#   責務: [normalize: 保存値を3段階のいずれかに直します]
#   処理: [1: 文字列でない値や一覧に無い値は既定（高）にします; 2: 一覧にある値はそのまま返します]
#   引数: [value: 保存値（欠けた値を含む任意の値）]
#   戻り値: [String: high・standard・lightのいずれか]
# }
static func normalize(value: Variant) -> String:
	var text: String = (value as String) if value is String else ""
	return text if VALUES.has(text) else DEFAULT


# {
#   責務: [shadows_enabled: 描画品質で太陽光の影を付けるかを返します]
#   処理: [1: 品質を正規化します; 2: 軽量の時だけ影を付けません]
#   引数: [quality: 描画品質の保存値]
#   戻り値: [bool: 影を付けるならtrue]
# }
static func shadows_enabled(quality: String) -> bool:
	return normalize(quality) != LIGHT


# {
#   責務: [msaa_mode: 描画品質に応じたアンチエイリアスの方式を返します]
#   処理: [1: 品質を正規化します; 2: 高の時だけMSAA 2倍にし、それ以外は切ります]
#   引数: [quality: 描画品質の保存値]
#   戻り値: [Viewport.MSAA: 表示面に使うアンチエイリアス]
# }
static func msaa_mode(quality: String) -> Viewport.MSAA:
	return Viewport.MSAA_2X if normalize(quality) == HIGH else Viewport.MSAA_DISABLED


# {
#   責務: [apply: 描画品質を観戦画面の表示面と太陽光へ反映します]
#   処理: [1: 表示面があればアンチエイリアスを設定します; 2: 太陽光があれば影の有無を設定します（選手の足元の丸い影には触れません）]
#   引数: [viewport: 試合場を描く表示面（無ければnull）; sun: 太陽の平行光（無ければnull）; quality: 描画品質の保存値]
#   戻り値: [void]
#   副作用: [表示面と太陽光の設定を書き換えます。次のフレームから反映されます]
# }
static func apply(viewport: SubViewport, sun: DirectionalLight3D, quality: String) -> void:
	if viewport != null:
		viewport.msaa_3d = msaa_mode(quality)
	if sun != null:
		sun.shadow_enabled = shadows_enabled(quality)
