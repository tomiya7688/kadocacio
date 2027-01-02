# {
#   責務: [NearestRanking: 距離の二乗の小さい順に、同値は先に入った方を前にして上位人数だけを並べる補助です]
#   補足: [OffBallSystem.stable_sortで全体を並べてから切り出すのと同じ結果を、配列の生成・ラムダ・全体の並べ替え無しで得ます（鍵が同じなら先に入った方が前）]
# }
class_name NearestRanking
extends RefCounted
## 近い順の上位人数だけを、安定した順（鍵、同値は入った順）で保つ補助です。


# {
#   責務: [insert_nearest: 近い順の上位人数の並びへ一人を入れ、人数を超えた末尾を落とします]
#   処理: [1: 末尾から、鍵より大きい要素を飛ばして入る位置を求める（同値の後ろへ入る）; 2: 人数の内側なら入れ、人数を超えたら末尾を落とす]
#   引数: [items: 近い順の選手の並び（書き換える）; keys: 同じ並びの距離の二乗（書き換える）; item: 入れる選手; key: その距離の二乗; count: 残す人数]
#   戻り値: [void]
#   副作用: [itemsとkeysを更新します]
# }
static func insert_nearest(items: Array, keys: Array, item: PlayerState, key: float, count: int) -> void:
	var slot: int = items.size()
	while slot > 0 and (keys[slot - 1] as float) > key:
		slot -= 1
	if slot >= count:
		return
	items.insert(slot, item)
	keys.insert(slot, key)
	if items.size() > count:
		items.resize(count)
		keys.resize(count)
