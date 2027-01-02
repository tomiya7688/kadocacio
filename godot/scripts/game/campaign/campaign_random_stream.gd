# {
#   責務: [CampaignRandomStream: キャンペーンの週ごとの乱数の流れを、seed・季・週・サブシステムIDから一か所で決めます]
#   フィールド: [MATERIAL_PREFIX: 流れを作る材料の接頭辞（版を示し、変えると全ての流れが変わるため変更しない）]
#   補足: [Godotの hash() は版によって値が変わるため使いません。SHA-256の先頭8バイトを64ビット整数として読みます（リトルエンディアン、符号付き）]
# }
class_name CampaignRandomStream
extends RefCounted

const MATERIAL_PREFIX: String = "kadocacio-campaign-random-v1"


# {
#   責務: [stream_seed: キャンペーンの週とサブシステムに対応する64ビットの乱数の種を返します]
#   処理: [1: 接頭辞・seed・季・週・サブシステムIDを区切り記号つきの文字列にする; 2: そのUTF-8をSHA-256で要約する; 3: 先頭8バイトを符号付き64ビット整数として読む]
#   引数: [campaign_seed: キャンペーンの乱数の基になる値; season: 季（1開始）; week_index: 季の中の週（0開始）; subsystem_id: 処理を区別するID（空にしない）]
#   戻り値: [int: 乱数の種。同じ入力なら常に同じ値]
# }
static func stream_seed(campaign_seed: int, season: int, week_index: int, subsystem_id: StringName) -> int:
	var material: String = "%s|%d|%d|%d|%s" % [MATERIAL_PREFIX, campaign_seed, season, week_index, String(subsystem_id)]
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(material.to_utf8_buffer())
	var digest: PackedByteArray = context.finish()
	# 先頭8バイトだけを使います（要約の残りは使いません）。
	return digest.decode_s64(0)


# {
#   責務: [create: 週とサブシステムに対応する乱数の流れを作ります]
#   処理: [1: stream_seedで種を決める; 2: その種で新しい乱数生成器を作る]
#   引数: [campaign_seed: キャンペーンの乱数の基になる値; season: 季; week_index: 週; subsystem_id: 処理を区別するID]
#   戻り値: [RandomNumberGenerator: 種を設定済みの新しい乱数生成器（呼び出しごとに別のインスタンス）]
# }
static func create(campaign_seed: int, season: int, week_index: int, subsystem_id: StringName) -> RandomNumberGenerator:
	var generator: RandomNumberGenerator = RandomNumberGenerator.new()
	generator.seed = stream_seed(campaign_seed, season, week_index, subsystem_id)
	return generator
