# {
#   責務: [LeagueSimulationMode: 裏試合の計算モード（超精密・精密・通常・軽量）の正規化と、AIの再判断倍率を返します。値はUiContractのmodesから読みます]
#   フィールド: [DEFAULT_MODE: 既定のモード（Pythonのdefault_league_simulation_modeと同じ）]
#   補足: [Pythonのperformance_settings.LEAGUE_SIMULATION_MODESと同じ倍率です。検査は試験のfixtureで照合します]
# }
class_name LeagueSimulationMode
extends RefCounted

const DEFAULT_MODE: String = "PRECISE"


# {
#   責務: [normalize: 保存値をモード名へ正規化します]
#   処理: [1: 文字列にして空白を除き大文字にする; 2: UiContractのモードにあればそのまま、無ければ既定にする]
#   引数: [value: 保存値（文字列以外も可）]
#   戻り値: [String: 既知のモード名]
# }
static func normalize(value: Variant) -> String:
	var mode: String = str(value if value != null else "").strip_edges().to_upper()
	return mode if modes().has(mode) else DEFAULT_MODE


# {
#   責務: [modes: モードの定義（表示名・説明・倍率）の辞書を返します]
#   処理: [1: UiContractのmodesを返す]
#   引数: []
#   戻り値: [Dictionary: モード名から定義への辞書（読取専用として扱います）]
# }
static func modes() -> Dictionary:
	return UiContract.values()["modes"] as Dictionary


# {
#   責務: [ai_rethink_multiplier: モードのAI再判断倍率を返します]
#   処理: [1: モード名を正規化する; 2: 定義の倍率を返す]
#   引数: [mode: モード名（未知なら既定）]
#   戻り値: [float: AIの再判断倍率]
# }
static func ai_rethink_multiplier(mode: Variant) -> float:
	var definition: Dictionary = modes()[normalize(mode)] as Dictionary
	return definition["ai_rethink_multiplier"] as float
