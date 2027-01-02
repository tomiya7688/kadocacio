# {
#   責務: [MatchHeadMesh: 選手と審判の頭（肌の箱・髪の箱・必要なら目の箱2つ）を1つのメッシュにまとめ、頭の描画呼出しを1回にします]
#   フィールド: [_cache: 色と目の有無の組み合わせごとの共有メッシュと材質（鍵は文字列。全選手で共有する）]
#   補足: [寸法は試合座標で、MatchPitchSpace.UNITを掛けてメートルにします（MatchMeshes.boxと同じ換算）。頭は1つのMeshInstance3Dで、同じ色の組み合わせでは面と材質を共有し、部品だけ毎回作ります]
# }
class_name MatchHeadMesh
extends RefCounted

const HEAD_SIZE: float = 10.0
# 共有のメッシュと材質の辞書（鍵は色と目の有無から作る文字列）。
static var _cache: Dictionary = {}


# {
#   責務: [build: 頭の部品を1つ作ります（同じ色の組み合わせでは面と材質を共有します）]
#   処理: [1: 色と目の有無から鍵を作る; 2: 鍵が無ければ共有のメッシュと材質を作って辞書へ入れる; 3: 共有の面と材質を付けた MeshInstance3D を新しく作る]
#   引数: [skin: 肌の色; hair: 髪の色; eye: 目の色（with_eyes が偽の時は使わない）; with_eyes: 目の箱2つを付けるか]
#   戻り値: [MeshInstance3D: 名前が Head の頭の部品（親へ追加して使う）]
# }
static func build(skin: Color, hair: Color, eye: Color, with_eyes: bool) -> MeshInstance3D:
	var eye_key: String = eye.to_html() if with_eyes else ""
	var key: String = "%s|%s|%s|%s" % [skin.to_html(), hair.to_html(), eye_key, str(with_eyes)]
	if not _cache.has(key):
		_cache[key] = _make_shared(skin, hair, eye, with_eyes)
	var shared: Dictionary = _cache[key]
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = "Head"
	instance.mesh = shared["mesh"] as ArrayMesh
	instance.material_override = shared["material"] as StandardMaterial3D
	return instance


# {
#   責務: [_make_shared: 頭の箱をまとめた共有のメッシュと材質を1組作ります]
#   処理: [1: 肌の箱・髪の箱・必要なら目の箱2つを MatchBoxBatch に追加する; 2: 1メッシュにまとめ、頂点色を使う材質を付ける（頂点色はsRGB、粗さ1.0）; 3: 一時の部品から面と材質を取り出し、部品は解放する]
#   引数: [skin: 肌の色; hair: 髪の色; eye: 目の色; with_eyes: 目の箱2つを付けるか]
#   戻り値: [Dictionary: 鍵 "mesh" にArrayMesh、鍵 "material" にStandardMaterial3D]
# }
static func _make_shared(skin: Color, hair: Color, eye: Color, with_eyes: bool) -> Dictionary:
	var unit: float = MatchPitchSpace.UNIT
	var batch: MatchBoxBatch = MatchBoxBatch.new()
	# 肌の箱は頭の中心に置きます。
	batch.add_box(Vector3.ONE * HEAD_SIZE * unit, Vector3.ZERO, skin)
	# 髪の箱は頭の上に薄くかぶせます。
	batch.add_box(Vector3(HEAD_SIZE + 0.4, 2.4, HEAD_SIZE + 0.4) * unit, Vector3(0.0, 4.0, 0.0) * unit, hair)
	if with_eyes:
		for side: float in [-1.0, 1.0]:
			batch.add_box(Vector3(1.2, 3.6, 0.6) * unit, Vector3(side * 2.2, -0.5, HEAD_SIZE / 2.0 + 0.2) * unit, eye)
	var template: MeshInstance3D = batch.build("Head", false, 1.0)
	var material: StandardMaterial3D = template.material_override as StandardMaterial3D
	material.vertex_color_is_srgb = true
	var mesh: ArrayMesh = template.mesh as ArrayMesh
	# 一時の部品は面と材質を取り出したあと解放します。
	template.free()
	return {"mesh": mesh, "material": material}
