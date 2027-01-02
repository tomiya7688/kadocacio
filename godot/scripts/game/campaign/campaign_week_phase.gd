# {
#   責務: [CampaignWeekPhase: advance_weekの固定順の一つの差し込み口を表します。既定では何もしません。後続Issueは派生クラスでapplyを置き換えます]
#   フィールド: [_phase_id: この差し込み口の名前（CampaignServiceの固定順の鍵と一致させます）]
#   補足: [差し込み口の内部で乱数が必要な時は、CampaignRandomStreamから同じ流れを作ります]
# }
class_name CampaignWeekPhase
extends RefCounted

var _phase_id: StringName = &""


# {
#   責務: [_init: 差し込み口の名前を決めます]
#   処理: [1: 名前を保持する]
#   引数: [phase_id: 差し込み口の名前（固定順の鍵）]
#   戻り値: [void: 状態だけを作ります]
# }
func _init(phase_id: StringName = &"") -> void:
	_phase_id = phase_id


# {
#   責務: [phase_id: この差し込み口の名前を返します]
#   処理: [1: 保持している名前を返す]
#   引数: []
#   戻り値: [StringName: 差し込み口の名前]
# }
func phase_id() -> StringName:
	return _phase_id


# {
#   責務: [apply: 週の処理を一つ行います。既定では何もしません（後続Issueの派生クラスが置き換えます）]
#   処理: [1: 既定では状態を変えず成功を返す]
#   引数: [_state: advance_weekが作る作業用の複製。直接書き換えても、失敗すれば元の状態は変わりません]
#   戻り値: [Error: OKなら次の差し込み口へ進む。それ以外は週の進行全体を拒否し、元の状態を変えない]
# }
func apply(_state: CampaignState) -> Error:
	return OK
