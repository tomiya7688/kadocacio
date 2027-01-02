class_name TacticsFormation
extends RefCounted

# {
#   責務: [TacticsFormation: 監督の陣形（formation_id）を、先発の配置（PositionX・PositionY）へ変換して適用します]
#   フィールド: [GK_ROW: GKの配置Y（11）; OUTFIELD_COUNT: GKを除く先発の人数（10）]
#   補足: [陣形の雛形と割り当ては既存のエディタの仕組み（TeamEditorFormation.apply_formation）を使い、作り直さないです。配置から役割と先発の配置（slot）は TeamPayloadDecoder の式で作ります。]
# }
const GK_ROW: int = 11
const OUTFIELD_COUNT: int = 10


# {
#   責務: [plan: 現在の先発の配置から、指定の陣形の配置を計算します（適用はしません）]
#   処理: [1: 空の陣形名は変えない; 2: 既存の陣形名か確かめる; 3: GKを一人だけ確かめる; 4: 既存の割り当てで配置を求め、GKは元の配置のままにする; 5: 配置が足りなければ失敗にする]
#   引数: [cells: 先発の現在の配置（Vector2i）の並び（先発の順番）; formation_id: 陣形名（空なら変えない）]
#   戻り値: [Dictionary: {ok: bool, error: String, cells: 先発の新しい配置（Vector2i）の並び}]
#   副作用: [無し（引数の配列と辞書は変えません）]
#   エラー: [既存にない陣形・GKが一人でない・雛形の枠が足りない時は ok=false]
# }
static func plan(cells: Array, formation_id: String) -> Dictionary:
	if formation_id.is_empty():
		return {"ok": true, "error": "", "cells": cells.duplicate()}
	if not TacticsCoefficients.formation_names().has(formation_id):
		return {"ok": false, "error": "既存にない陣形です: " + formation_id, "cells": []}
	var keepers: int = 0
	var players: Array = []
	for value: Variant in cells:
		var cell: Vector2i = value as Vector2i
		if cell.y == GK_ROW:
			keepers += 1
		players.append({"ポジションX": str(cell.x), "ポジションY": str(cell.y), "ポジション": TeamPayloadDecoder.role(cell.y)})
	if keepers != 1:
		return {"ok": false, "error": "GKは先発に一人だけ必要です", "cells": []}
	# 既存の割り当て（エディタと同じ最小距離の組）で、GK以外の配置を雛形のマスへ置きます。
	var payload: Dictionary = {"選手一覧": players}
	TeamEditorFormation.apply_formation(payload, formation_id)
	var result: Array = []
	var outfield: int = 0
	for index: int in cells.size():
		var original: Vector2i = cells[index] as Vector2i
		var player: Dictionary = players[index] as Dictionary
		if original.y == GK_ROW:
			result.append(original)
			continue
		var x: int = str(player["ポジションX"]).to_int()
		var y: int = str(player["ポジションY"]).to_int()
		if y < 1 or y > 10:
			return {"ok": false, "error": "陣形の雛形の枠が先発の人数に足りません: " + formation_id, "cells": []}
		outfield += 1
		result.append(Vector2i(x, y))
	if outfield != OUTFIELD_COUNT:
		return {"ok": false, "error": "陣形の対象の先発は%d人にしてください" % OUTFIELD_COUNT, "cells": []}
	return {"ok": true, "error": "", "cells": result}


# {
#   責務: [apply_plan: 計算した配置を先発の定義へ書き込みます（配置・役割の式・元の項目の配置）]
#   処理: [1: 各定義の配置（position_x・position_y）を書き換える; 2: 控えでない定義は先発の配置（slot）を作り直す; 3: 元の記録の配置も同じ値にする]
#   引数: [definitions: 先発の試合用定義（PlayerDefinition）の並び; cells: plan が返した配置（Vector2i）の並び]
#   戻り値: [void]
#   副作用: [定義の配置・先発の配置・記録の配置を書き換えます（試合の選手は定義を参照するため、同じ値を受けます）]
# }
static func apply_plan(definitions: Array, cells: Array) -> void:
	for index: int in mini(definitions.size(), cells.size()):
		var definition: PlayerDefinition = definitions[index] as PlayerDefinition
		var cell: Vector2i = cells[index] as Vector2i
		definition.position_x = cell.x
		definition.position_y = cell.y
		definition.raw = definition.raw.duplicate(true)
		definition.raw["PositionX"] = cell.x
		definition.raw["PositionY"] = cell.y
		if definition.slot != null:
			definition.slot = TeamPayloadDecoder.slot_for_position(cell.x, cell.y)


# {
#   責務: [cells_of: 先発の定義から、現在の配置（Vector2i）の並びを返します]
#   引数: [definitions: 先発の試合用定義（PlayerDefinition）の並び]
#   戻り値: [Array: 先発の順番の Vector2i の新しい並び]
# }
static func cells_of(definitions: Array) -> Array:
	var result: Array = []
	for value: Variant in definitions:
		var definition: PlayerDefinition = value as PlayerDefinition
		result.append(Vector2i(definition.position_x, definition.position_y))
	return result


# {
#   責務: [roles_of: 配置の並びから、各先発の役割（FW・MF・DF・GK）の並びを返します]
#   引数: [cells: 配置（Vector2i）の並び]
#   戻り値: [Array: 役割の文字列の新しい並び]
# }
static func roles_of(cells: Array) -> Array:
	var result: Array = []
	for value: Variant in cells:
		result.append(TeamPayloadDecoder.role((value as Vector2i).y))
	return result
