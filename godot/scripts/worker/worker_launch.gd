# {
#   責務: [WorkerLaunch: 計算用プロセスの起動方法と、自分が計算用として起動されたかの判定を1箇所にまとめます]
#   フィールド: [WORKER_FLAG: 利用者引数の印（--の後ろに置く）; KIND_PREFIX: 仕事の種類を渡す利用者引数の接頭辞]
#   処理: [1: 利用者引数に印があれば計算用と判定する; 2: 起動用の引数を組み立てる（編集用の実行ファイルだけ --path を付ける）]
#   補足: [配布版の実行ファイルでは --script や --path が使えない場合があるため、--path は編集用の実行時だけ付けます]
# }
class_name WorkerLaunch
extends RefCounted

const WORKER_FLAG: String = "--kadocalcio-worker"
const KIND_PREFIX: String = "--kind="


# {
#   責務: [is_child: このプロセスが計算用として起動されたかを返します]
#   処理: [1: 利用者引数に WORKER_FLAG があるか調べる]
#   引数: []
#   戻り値: [bool: 計算用ならtrue]
# }
static func is_child() -> bool:
	return OS.get_cmdline_user_args().has(WORKER_FLAG)


# {
#   責務: [child_kind: 計算用プロセスが担当する仕事の種類を返します]
#   処理: [1: 利用者引数から KIND_PREFIX の値を探す; 2: 無ければ空文字]
#   引数: []
#   戻り値: [String: 仕事の種類（例 league_match）。無い時は空文字]
# }
static func child_kind() -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(KIND_PREFIX):
			return arg.substr(KIND_PREFIX.length())
	return ""


# {
#   責務: [child_option: 計算用プロセスの利用者引数から --名前=値 の値を取り出します（試験用の印などに使います）]
#   処理: [1: 利用者引数を順に調べる; 2: 接頭辞が一致する引数の後ろを返す]
#   引数: [name: 名前（例 crash-once-file）]
#   戻り値: [String: 値。無い時は空文字]
# }
static func child_option(name: String) -> String:
	var prefix: String = "--%s=" % name
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.substr(prefix.length())
	return ""


# {
#   責務: [child_arguments: 計算用プロセスを起動する引数の配列を作ります]
#   処理: [1: --headless を付ける; 2: 編集用の実行時だけ --path にプロジェクトの場所を付ける; 3: -- の後ろに印と仕事の種類と追加の引数を置く]
#   引数: [kind: 仕事の種類; extra: 追加の利用者引数（例 --crash-once-file=...）]
#   戻り値: [PackedStringArray: 実行ファイルに渡す引数]
# }
static func child_arguments(kind: String, extra: PackedStringArray) -> PackedStringArray:
	var args: PackedStringArray = PackedStringArray(["--headless"])
	if not OS.has_feature("standalone"):
		args.append("--path")
		args.append(ProjectSettings.globalize_path("res://").simplify_path())
	args.append("--")
	args.append(WORKER_FLAG)
	args.append(KIND_PREFIX + kind)
	args.append_array(extra)
	return args
