# {
#   責務: [TrainingHooks: 後続Issueが差し込む小さな窓口（伸びしろの倍率・疲労の記録）を持ちます。既定は倍率1と疲労の値の記録だけです]
#   補足: [#161（伸びしろの倍率）と #162（疲労・怪我）は、この型を継承して差し替えます。既定の実装は状態を変えるのに必要な最小限だけを行います]
# }
class_name TrainingHooks
extends RefCounted


# {
#   責務: [growth_multiplier: 能力の上がり幅に掛ける倍率を返します（#161の差し込み口）]
#   処理: [1: 既定では倍率1.0を返す]
#   引数: [player_id: 対象選手ID; stat_key: 能力キー]
#   戻り値: [float: 上がり幅に掛ける倍率（既定は1.0）]
# }
func growth_multiplier(_player_id: String, _stat_key: String) -> float:
	return 1.0


# {
#   責務: [apply_fatigue: 選手の状態へ疲労の加算を記録します（#162の差し込み口）]
#   処理: [1: 疲労の値が無ければ0とみなす; 2: 加算した値を疲労として書き込む]
#   引数: [player_state: 選手の状態の辞書（作業用の複製。直接書き換える）; delta: 疲労の加算]
#   戻り値: [Error: 成功はOK。失敗を返すと呼び出し側は確定を取り消します]
#   副作用: [player_state の fatigue を書き換えます]
# }
func apply_fatigue(player_state: Dictionary, delta: int) -> Error:
	var current: int = TrainingService.whole_value(player_state.get("fatigue", 0))
	player_state["fatigue"] = current + delta
	return OK


# {
#   責務: [training_blocked: 選手に特訓させられない理由を返します（#162の怪我中の拒否の差し込み口）]
#   処理: [1: 既定では理由が無いとして空文字を返す]
#   引数: [_state: 検査するキャンペーンの状態; _player_id: 対象選手ID]
#   戻り値: [String: 特訓できない理由（空なら特訓できる）]
# }
func training_blocked(_state: CampaignState, _player_id: String) -> String:
	return ""


# {
#   責務: [after_training: 特訓の確定の後に一回だけ行う処理（怪我の判定など）の差し込み口です]
#   処理: [1: 既定では何もせず成功を返す]
#   引数: [_work: 作業用の複製の状態（書き換えてよい。失敗すれば元の状態は変わらない）; _player_id: 対象選手ID]
#   戻り値: [Error: OKなら成功。それ以外は特訓の確定を取り消す]
# }
func after_training(_work: CampaignState, _player_id: String) -> Error:
	return OK

