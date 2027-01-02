class_name UiPreferences
extends RefCounted
## Desired future simulation settings and currently applied display preferences.

var cpu_limit: int = 100
var simulation_mode: String = "PRECISE"
var gpu_rendering: bool = true
var window_size_index: int = 1
var fullscreen: bool = false
var render_quality: String = MatchRenderQuality.DEFAULT


# {
#   責務: [from_payload: 保存済みの表示設定の辞書から設定を作ります]
#   処理: [1: 既定値で作ります; 2: 各項目を型と範囲で検めて読みます; 3: 描画品質は高・標準・軽量のいずれかに直します（欠けた値や未知の値は高）]
#   引数: [payload: godot_ui_settings.jsonの中身の辞書]
#   戻り値: [UiPreferences: 読み取った設定（壊れた項目は既定値）]
# }
static func from_payload(payload: Dictionary) -> UiPreferences:
	var result: UiPreferences = UiPreferences.new()
	var definition: Dictionary = UiContract.values()
	var cpu: float = JsonValue.number(payload.get("CPU使用率上限"), definition["cpu_default"] as float)
	if not is_finite(cpu):
		cpu = definition["cpu_default"] as float
	result.cpu_limit = int(clampf(cpu, definition["cpu_min"] as float, definition["cpu_max"] as float))
	var mode: String = JsonValue.text(payload.get("リーグ裏試合モード", definition["mode_default"])).to_upper()
	result.simulation_mode = mode if (definition["modes"] as Dictionary).has(mode) else definition["mode_default"] as String
	result.gpu_rendering = payload["GPU描画"] as bool if payload.get("GPU描画") is bool else true
	var index: int = JsonValue.integer(payload.get("ウィンドウサイズ", 1)) if JsonValue.integer_valid(payload.get("ウィンドウサイズ", 1)) else 1
	result.window_size_index = clampi(index, 0, (definition["window_sizes"] as Array).size() - 1)
	result.fullscreen = payload["全画面"] as bool if payload.get("全画面") is bool else false
	result.render_quality = MatchRenderQuality.normalize(payload.get("描画品質"))
	return result


# {
#   責務: [to_payload: 設定をgodot_ui_settings.jsonへ書く辞書にします]
#   処理: [1: 既存の項目を同じ名前で並べます; 2: 描画品質を高・標準・軽量の保存値で足します]
#   引数: []
#   戻り値: [Dictionary: 保存する辞書]
# }
func to_payload() -> Dictionary:
	return {"CPU使用率上限": cpu_limit, "リーグ裏試合モード": simulation_mode,
		"GPU描画": gpu_rendering, "ウィンドウサイズ": window_size_index, "全画面": fullscreen,
		"描画品質": render_quality}
