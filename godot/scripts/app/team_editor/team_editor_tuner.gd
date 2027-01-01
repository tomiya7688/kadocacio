# {
#   責務: [TeamEditorTuner: チューナー画面の状態と設定・選択の操作を、Nodeを使わずに持ちます。表示は持たず、案内文と状態だけを渡します]
#   フィールド: [draft: 編集中の下書き（変更はここへ入ります）; session: 画面の状態（変更の通知と乱数に使います）; options: チューナーの既定設定; categories: 分野の定義; choices: 対戦相手の候補（id・name・sourceの辞書）; selected: 選ばれた相手のid集合; scope_player: 選手単体の表示・調整か; run: 探索の実行（TeamEditorTunerRun）; evaluator: 仕事1件を評価するCallable（未接続は無効）; message・is_error: 画面の案内; changed_items: 直近の変更数（-1は未実施）; start_payload: 探索を始めた時点のチームデータ; pending_best: 編集があって自動反映しなかった最良案; applied_changes: 直近の適用で入れた選手ごとの項目の変更（index・key・before・after。取消し用）; has_apply: 取消しできる適用があるか; handled: 終了の処理を済ませたか]
#   補足: [保存はしません。探索の結果と自動調整は下書きへの変更として扱い、適用前へ戻せます。探索の開始・中止・適用はTeamEditorTunerFlowが行います]
# }
class_name TeamEditorTuner
extends RefCounted

# 1フレームで計算に使ってよい時間（ミリ秒）です。Python版の既定の予算と同じ値です。
const DEFAULT_BUDGET_MS: float = 9.0

var draft: TeamEditorDraft = null
var session: TeamEditorSession = null
var options: Dictionary = {}
var categories: Array = []
var choices: Array = []
var selected: Dictionary = {}
var scope_player: bool = true
var run: TeamEditorTunerRun = TeamEditorTunerRun.new()
var evaluator: Callable = Callable()
var message: String = ""
var is_error: bool = false
var changed_items: int = -1
var start_payload: Dictionary = {}
var pending_best: Dictionary = {}
var applied_changes: Array = []
var has_apply: bool = false
var handled: bool = true
var _seen: Dictionary = {}


# {
#   責務: [_init: 画面の状態と既定設定を受け取り、分野の定義を用意します]
#   処理: [1: 画面の状態と既定設定を保存する; 2: 既定設定から分野の定義を作る; 3: 評価関数は未接続（空）のままにする]
#   引数: [editor_session: 画面の状態（変更の通知と乱数）; tuning_options: チューナーの既定設定（契約のtunerの写し）]
#   戻り値: [void: 状態を作ります]
# }
func _init(editor_session: TeamEditorSession = null, tuning_options: Dictionary = {}) -> void:
	session = editor_session
	options = tuning_options
	categories = TeamAdjustService.tuner_categories(options)


# {
#   責務: [attach: 編集中の下書きに合わせて選択と表示の状態を作り直します]
#   処理: [1: 計算中なら何もしない; 2: 下書きと対戦相手の候補を保存する; 3: 候補に無い相手の選択を外し、初めて見た候補は選択数が3件未満の時だけ選ぶ; 4: 選手単体の表示から始め、案内と探索の記録を空にする（CPU上限は画面の設定のため引き継ぐ）; 5: 基準値の欠けを既定値で補う]
#   引数: [next: 編集中の下書き; choice_list: 対戦相手の候補（id・name・sourceの辞書の配列）]
#   戻り値: [void: 状態を作り直します]
#   副作用: [下書きのチームチューナー設定に既定値を補います（未保存の印は付けません）]
# }
func attach(next: TeamEditorDraft, choice_list: Array) -> void:
	if is_busy():
		return
	draft = next
	choices = choice_list.duplicate()
	var available: Dictionary = {}
	for choice: Variant in choices:
		available[_choice_id(choice as Dictionary)] = true
	for key: Variant in selected.keys():
		if not available.has(key):
			selected.erase(key)
	for choice: Variant in choices:
		var choice_id: String = _choice_id(choice as Dictionary)
		if _seen.has(choice_id):
			continue
		_seen[choice_id] = true
		if selected.size() < 3:
			selected[choice_id] = true
	scope_player = true
	message = ""
	is_error = false
	changed_items = -1
	pending_best = {}
	applied_changes = []
	has_apply = false
	handled = true
	# 画面のCPU上限は設定なので、探索の記録を作り直しても残します。
	var limit: int = run.cpu_limit_percent
	run = TeamEditorTunerRun.new()
	run.cpu_limit_percent = limit
	if draft != null:
		TeamAdjustService.ensure_tuner_settings(draft.payload, options)
		TeamAdjustService.tuner_targets(draft.payload, options)


# {
#   責務: [detach: 下書きを外し、探索が無い時の状態へ戻します]
#   処理: [1: 計算中なら何もしない; 2: 下書きと候補を空にする]
#   引数: []
#   戻り値: [void: 状態を空にします]
# }
func detach() -> void:
	if is_busy():
		return
	draft = null
	choices = []
	pending_best = {}
	has_apply = false


# {
#   責務: [is_busy: 探索が計算中かを返します（離れる・閉じる・設定の変更を止める判定に使います）]
#   処理: [1: 探索の実行に問い合わせる]
#   引数: []
#   戻り値: [bool: 計算中ならtrue]
# }
func is_busy() -> bool:
	return run.is_busy()


# {
#   責務: [settings: 下書きのチームチューナー設定を返します]
#   処理: [1: 下書きが無ければ空を返す; 2: 既定値を補った設定の辞書を返す]
#   引数: []
#   戻り値: [Dictionary: 下書きの中の設定そのもの（書き換えると下書きに入ります）]
# }
func settings() -> Dictionary:
	if draft == null:
		return {}
	return TeamAdjustService.ensure_tuner_settings(draft.payload, options)


# {
#   責務: [has_player: 選手が1人以上いるかを返します]
#   処理: [1: 下書きが無ければ偽; 2: 選手一覧の件数を見る]
#   引数: []
#   戻り値: [bool: 選手がいればtrue]
# }
func has_player() -> bool:
	return draft != null and not draft.players().is_empty()


# {
#   責務: [scope_is_player: 今の表示・調整の対象が選手単体かを返します]
#   処理: [1: 選手単体が選ばれていて選手がいるかを見る]
#   引数: []
#   戻り値: [bool: 選手単体ならtrue]
# }
func scope_is_player() -> bool:
	return scope_player and has_player()


# {
#   責務: [player_name: 選ばれている選手の名前を返します]
#   処理: [1: 選手がいなければ「選手なし」; 2: 名前の項目を返す]
#   引数: []
#   戻り値: [String: 選手の名前]
# }
func player_name() -> String:
	if not has_player():
		return "選手なし"
	return str(draft.current_player().get("名前", "選手なし"))


# {
#   責務: [scope_label: 表示・調整の対象の名前を返します]
#   処理: [1: 選手単体なら選手の名前; 2: それ以外はチーム全体]
#   引数: []
#   戻り値: [String: 対象の名前]
# }
func scope_label() -> String:
	return player_name() if scope_is_player() else "チーム全体"


# {
#   責務: [set_scope: 表示・調整の対象を選手単体かチーム全体かに切り替えます（能力値は変えません）]
#   処理: [1: 選手がいなければ単体にしない; 2: 対象を切り替える; 3: 切替の案内を出す]
#   引数: [player: 選手単体ならtrue]
#   戻り値: [void: 案内を更新します]
# }
func set_scope(player: bool) -> void:
	scope_player = player and has_player()
	_tell("表示・調整対象を「%s」に切り替えました（能力値は変更していません）" % scope_label())


# {
#   責務: [step_player: 単体調整の選手を前後へ送ります（末尾から先頭へ回ります）]
#   処理: [1: 選手がいなければ何もしない; 2: 選手の番号を送る; 3: 単体の表示にする]
#   引数: [delta: 送る数（-1は前、1は次）]
#   戻り値: [void: 選手の選択を更新します]
#   副作用: [下書きの選択中の選手を書き換えます（未保存の印は付けません）]
# }
func step_player(delta: int) -> void:
	if not has_player():
		return
	draft.selected_player = posmod(draft.selected_player + delta, draft.players().size())
	scope_player = true
	session.edited(false)


# {
#   責務: [set_target: 分野の基準値を入力の文字で書き換えます（整数の文字だけを受け付けます）]
#   処理: [1: 計算中は拒否する; 2: 整数でなければ書かない; 3: 値が変わる時だけ書き、未保存にする]
#   引数: [category_id: 分野のID; text: 入力の文字]
#   戻り値: [bool: 書き換えたらtrue]
#   エラー: [計算中は案内を出して偽を返す]
#   副作用: [下書きの基準値を書き換えます]
# }
func set_target(category_id: String, text: String) -> bool:
	if is_busy():
		return _refuse()
	var cleaned: String = text.strip_edges()
	if draft == null or not TeamTunerField.is_integer_text(cleaned):
		return false
	var targets: Dictionary = settings()["基準値ステータス"] as Dictionary
	if str(targets.get(category_id, "")) == cleaned:
		return false
	targets[category_id] = cleaned
	_changed("基準値を更新しました（開始時に能力の範囲へ直します）")
	return true


# {
#   責務: [set_target_rank: 分野の基準値をランクで指定します]
#   処理: [1: ランクの目標値を求める; 2: 基準値へ入れる]
#   引数: [category_id: 分野のID; rank: 目標ランクの表示名]
#   戻り値: [bool: 書き換えたらtrue]
# }
func set_target_rank(category_id: String, rank: String) -> bool:
	return set_target(category_id, str(TeamRank.target_for_rank(rank)))


# {
#   責務: [commit_targets: 基準値を能力の範囲へ直して書き戻します（入力を離れた時に使います）]
#   処理: [1: 計算中や下書きが無ければ何もしない; 2: 直す前後を比べる; 3: 変わった時だけ未保存にする]
#   引数: []
#   戻り値: [void: 下書きを整えます]
#   副作用: [下書きの基準値を書き換えることがあります]
# }
func commit_targets() -> void:
	if is_busy() or draft == null:
		return
	var before: Dictionary = (settings()["基準値ステータス"] as Dictionary).duplicate()
	TeamAdjustService.tuner_targets(draft.payload, options)
	if before != (settings()["基準値ステータス"] as Dictionary):
		_changed("基準値を能力の範囲へ直しました")


# {
#   責務: [target_text: 分野の基準値の文字を返します]
#   処理: [1: 設定の基準値を読む; 2: 無ければ既定の目標値を返す]
#   引数: [category_id: 分野のID]
#   戻り値: [String: 基準値の文字]
# }
func target_text(category_id: String) -> String:
	var targets: Dictionary = settings()["基準値ステータス"] as Dictionary
	return str(targets.get(category_id, options.get("default_target", 0)))


# {
#   責務: [set_time_limit: 時間上限の秒を入力の文字で書き換えます]
#   処理: [1: 計算中は拒否する; 2: 整数でなければ書かない; 3: 書き込んで未保存にする]
#   引数: [text: 入力の文字]
#   戻り値: [bool: 書き換えたらtrue]
#   副作用: [下書きの時間上限を書き換えます]
# }
func set_time_limit(text: String) -> bool:
	if is_busy():
		return _refuse()
	var cleaned: String = text.strip_edges()
	if draft == null or not TeamTunerField.is_integer_text(cleaned):
		return false
	settings()["時間上限秒"] = cleaned
	_changed("時間上限を%s秒にしました" % cleaned)
	return true


# {
#   責務: [toggle_hidden: 裏能力の自動調整の有無を切り替えます]
#   処理: [1: 計算中は拒否する; 2: 設定を反転する; 3: 未保存にして案内を出す]
#   引数: []
#   戻り値: [bool: 切り替えたらtrue]
#   副作用: [下書きの設定を書き換えます]
# }
func toggle_hidden() -> bool:
	if is_busy():
		return _refuse()
	var config: Dictionary = settings()
	config["裏パラメータ自動調整"] = not TeamEditorNumber.truthy(config.get("裏パラメータ自動調整", true))
	_changed("裏能力の自動調整を%sにしました" % ("ON" if TeamEditorNumber.truthy(config["裏パラメータ自動調整"]) else "OFF"))
	return true


# {
#   責務: [toggle_end_mode: 終了条件を「時間上限」と「収束まで」で切り替えます]
#   処理: [1: 計算中は拒否する; 2: 終了条件を反転する; 3: 未保存にして案内を出す]
#   引数: []
#   戻り値: [bool: 切り替えたらtrue]
#   副作用: [下書きの設定を書き換えます]
# }
func toggle_end_mode() -> bool:
	if is_busy():
		return _refuse()
	var config: Dictionary = settings()
	config["終了条件"] = "時間上限" if str(config.get("終了条件", "")) == "収束まで" else "収束まで"
	_changed("チューナーの終了条件を「%s」に切り替えました" % config["終了条件"])
	return true


# {
#   責務: [toggle_evaluation: 評価の方式を「精度重視」と「速度重視」で切り替えます]
#   処理: [1: 計算中は拒否する; 2: 方式を反転する; 3: 未保存にして案内を出す]
#   引数: []
#   戻り値: [bool: 切り替えたらtrue]
#   副作用: [下書きの設定を書き換えます]
# }
func toggle_evaluation() -> bool:
	if is_busy():
		return _refuse()
	var config: Dictionary = settings()
	config["評価モード"] = "速度重視" if str(config.get("評価モード", "精度重視")) != "速度重視" else "精度重視"
	_changed("チューナーを「%s」に切り替えました" % config["評価モード"])
	return true


# {
#   責務: [toggle_opponent: 対戦相手の選択を反転します（下書きへは書きません）]
#   処理: [1: 選ばれていれば外す; 2: 外れていれば選ぶ; 3: 表示を更新する]
#   引数: [choice_id: 相手のID]
#   戻り値: [void: 選択を更新します]
# }
func toggle_opponent(choice_id: String) -> void:
	if selected.has(choice_id):
		selected.erase(choice_id)
	else:
		selected[choice_id] = true
	session.edited(false)


# {
#   責務: [selected_choices: 選ばれた相手を候補の順のまま返します]
#   処理: [1: 候補を順に見る; 2: 選ばれたものだけを集める]
#   引数: []
#   戻り値: [Array: 選ばれた相手の辞書の配列]
# }
func selected_choices() -> Array:
	var result: Array = []
	for choice: Variant in choices:
		if selected.has(_choice_id(choice as Dictionary)):
			result.append(choice)
	return result


# {
#   責務: [selected_player_index: 今の対象の自動調整に渡す選手の位置を返します]
#   処理: [1: 選手単体なら選手の位置を入れる; 2: チーム全体なら空にする]
#   引数: []
#   戻り値: [Variant: 選手の位置（整数）。チーム全体ならnull]
# }
func selected_player_index() -> Variant:
	if scope_is_player():
		return draft.selected_player
	return null


# {
#   責務: [_choice_id: 相手の候補からIDを取り出します]
#   処理: [1: 候補のidを文字にする]
#   引数: [choice: 相手の候補]
#   戻り値: [String: 相手のID]
# }
func _choice_id(choice: Dictionary) -> String:
	return str(choice.get("id", ""))


# {
#   責務: [_changed: 下書きを変えた時の案内と未保存の印を付けます]
#   処理: [1: 未保存にする; 2: 案内を出す; 3: 画面へ通知する]
#   引数: [text: 案内文]
#   戻り値: [void: 状態を更新します]
#   副作用: [下書きを未保存にします]
# }
func _changed(text: String) -> void:
	if draft != null:
		draft.dirty = true
	_tell(text)
	session.edited(true)


# {
#   責務: [_refuse: 計算中に設定を変えようとした時の案内を出します]
#   処理: [1: 誤りの案内を出す; 2: 偽を返す]
#   引数: []
#   戻り値: [bool: 常に偽]
# }
func _refuse() -> bool:
	_tell("シミュレーション中は基準値や設定を変更できません。中止してから変更してください", true)
	return false


# {
#   責務: [_tell: 画面の案内を置き、画面へ知らせます]
#   処理: [1: 案内と誤りの有無を置く; 2: 画面へ通知する]
#   引数: [text: 案内文; error: 誤りならtrue]
#   戻り値: [void: 案内を更新します]
# }
func _tell(text: String, error: bool = false) -> void:
	message = text
	is_error = error
	if session != null:
		session.edited(false)
