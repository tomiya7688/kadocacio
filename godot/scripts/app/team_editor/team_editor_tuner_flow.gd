# {
#   責務: [TeamEditorTunerFlow: チューナーの開始・中止・毎フレームの進行・結果の適用と取消し・基準値への自動調整を、Python版の手順と同じ順に行います]
#   フィールド: []
#   補足: [静的な関数だけを持ちます。状態はTeamEditorTunerが持ち、下書きへの書き込みは未保存の印を付けるだけで、保存はしません]
# }
class_name TeamEditorTunerFlow
extends RefCounted


# {
#   責務: [start: 選ばれた相手と設定で探索を始めます（Python版のチューナー開始と同じ手順です）]
#   処理: [1: 計算中・評価関数の未接続・下書きの問題・相手の未選択を順に確かめる; 2: 時間上限を範囲へ直し、精度重視の最小時間を当てる; 3: 基準値を能力の範囲へ直す; 4: 探索の設定を作って探索を作る; 5: 探索の開始時点を覚えて評価を始める]
#   引数: [tuner: チューナーの状態]
#   戻り値: [bool: 始めたらtrue]
#   エラー: [評価関数の未接続・下書きの問題・相手の未選択は案内を出して偽を返す]
#   副作用: [下書きの時間上限・基準値を整えます（未保存の印は付けません）。探索の状態を作ります]
# }
static func start(tuner: TeamEditorTuner) -> bool:
	if tuner.draft == null or tuner.is_busy():
		return false
	if not tuner.draft.issues().is_empty():
		tell(tuner, "先にエラータブの問題を修正してください。試合可能なチームだけチューニングできます", true)
		return false
	var opponents: Array = _match_opponents(tuner.selected_choices())
	if opponents.is_empty():
		tell(tuner, "対戦相手を1チーム以上選択してください", true)
		return false
	var options: Dictionary = tuner.options
	var config: Dictionary = tuner.settings()
	var minimum: int = _option_int(options, "minimum_time_limit_seconds", 1)
	var maximum: int = _option_int(options, "maximum_time_limit_seconds", 3600)
	var limit: int = _text_int(str(config.get("時間上限秒", "")), _option_int(options, "default_time_limit_seconds", 600))
	limit = clampi(limit, minimum, maximum)
	var convergence_only: bool = str(config.get("終了条件", "")) == "収束まで"
	var accuracy: bool = str(config.get("評価モード", "精度重視")) != "速度重視"
	# 精度重視で時間上限を使う時は、評価に足りる最小の時間を下回らないようにします。
	if accuracy and not convergence_only:
		var accuracy_minimum: int = _option_int(options, "accuracy_minimum_time_limit_seconds", 600)
		if limit < accuracy_minimum:
			limit = mini(maximum, accuracy_minimum)
	config["時間上限秒"] = str(limit)
	var targets: Dictionary = TeamAdjustService.tuner_targets(tuner.draft.payload, options)
	var session_options: Dictionary = {
		"time_limit": null if convergence_only else float(limit),
		"include_hidden": TeamEditorNumber.truthy(config.get("裏パラメータ自動調整", true)),
		"stagnant_limit": _option_int(options, "convergence_stagnant_trials", 6),
		"clock_acceleration": _option_float(options, "headless_clock_acceleration", 1.0),
		"worker_match_time_limit": _option_float(options, "worker_match_time_limit_seconds", 8.0),
		"adaptive_opponent_limit": _option_int(options, "adaptive_opponent_limit", 5),
		"evaluation_mode": "accuracy" if accuracy else "speed",
		"speed_evaluation_minutes": _option_float(options, "speed_evaluation_minutes", 10.0),
		"minimum_score_improvement": _option_float(options, "minimum_score_improvement", 0.10),
		"speed_max_trials": _option_int(options, "speed_max_trials", 16),
		"match_seconds": _option_float(options, "match_seconds", 5400.0),
		"step_limit": _option_int(options, "step_limit", LeagueMatchSimulator.DEFAULT_STEP_LIMIT),
	}
	var search: TeamTunerSession = TeamTunerSession.new(tuner.draft.payload, opponents, targets, tuner.categories, session_options, tuner.session.rng)
	tuner.start_payload = tuner.draft.payload.duplicate(true)
	tuner.pending_best = {}
	tuner.changed_items = -1
	tuner.handled = false
	var end_text: String = "収束するまで" if convergence_only else "最大%d秒" % limit
	var mode_text: String = "精度重視" if accuracy else "速度重視"
	# 試験の差込み口が無ければ、裏のプールで実試合を評価します（Python版と同じ同時実行数の式）。
	if tuner.evaluator.is_valid():
		tuner.run.start(search, tuner.evaluator)
		tell(tuner, "%sで%dチームを相手に%s、試合の評価を始めました" % [mode_text, opponents.size(), end_text])
		return true
	var requested: int = _option_int(options, "multicore_workers", 0)
	var max_workers: int = _option_int(options, "multicore_max_workers", 4)
	var cores: int = TeamEditorTunerWorkers.parallel_count(requested, max_workers, tuner.run.cpu_limit_percent)
	tuner.run.start_pool(search, TeamTunerWorkerPool.new(cores))
	tell(tuner, "%sで%dチームを相手に%s、CPU上限%d%%・%dコアでヘッドレス試合を開始しました" % [
		mode_text, opponents.size(), end_text, tuner.run.cpu_limit_percent, cores,
	])
	return true


# {
#   責務: [_match_opponents: 候補（id・name・source・payload）を試合の相手の選択データへ変換します]
#   処理: [1: 候補のチームデータを試合用の選択データへ直す; 2: 候補のidと名前を残す]
#   引数: [choices: 選ばれた候補の配列]
#   戻り値: [Array: 試合の相手の選択データ]
# }
static func _match_opponents(choices: Array) -> Array:
	var opponents: Array = []
	for value: Variant in choices:
		var choice: Dictionary = value as Dictionary
		var opponent: Dictionary = TeamTunerMatchRunner.choice_from_payload(choice["payload"] as Dictionary, str(choice["source"]))
		opponent["id"] = choice["id"]
		opponent["name"] = choice["name"]
		opponents.append(opponent)
	return opponents


# {
#   責務: [cancel: 計算を止めるよう依頼します（待ち合わせは呼び出し側が update で行います）]
#   処理: [1: 計算中なら探索の中止を依頼する]
#   引数: [tuner: チューナーの状態]
#   戻り値: [void: 探索を中止します]
#   副作用: [探索の終了フラグを立てます。結果は適用しません]
# }
static func cancel(tuner: TeamEditorTuner) -> void:
	if tuner.is_busy():
		tuner.run.cancel()


# {
#   責務: [update: 計算を予算の時間の内で進め、終わったら結果の処理を一度だけ行います]
#   処理: [1: 計算中なら予算の内で進める; 2: まだ計算中なら真を返す; 3: 終わっていて未処理なら結果を処理する]
#   引数: [tuner: チューナーの状態; budget_ms: 1フレームの予算（ミリ秒）]
#   戻り値: [bool: まだ計算中ならtrue]
#   副作用: [終了時は下書きへ最良案を適用することがあります]
# }
static func update(tuner: TeamEditorTuner, budget_ms: float) -> bool:
	if tuner.is_busy():
		tuner.run.poll(budget_ms)
	if tuner.is_busy():
		return true
	if not tuner.handled and tuner.run.tuner != null:
		_finish(tuner)
	return false


# {
#   責務: [_finish: 探索の終了を案内し、編集が無ければ最良案を下書きへ適用します]
#   処理: [1: 処理済みの印を付ける; 2: 中止なら案内だけ出す; 3: 完走試合が0なら失敗として案内し、下書きは変えない; 4: 開始時から編集が無ければ最良案の能力の項目だけを適用する; 5: 編集があれば自動では適用せず、適用の操作を案内する]
#   引数: [tuner: チューナーの状態]
#   戻り値: [void: 状態を更新します]
#   副作用: [下書きへ最良案を書き込むことがあります（保存はしません）]
# }
static func _finish(tuner: TeamEditorTuner) -> void:
	tuner.handled = true
	var search: TeamTunerSession = tuner.run.tuner
	if search.cancelled:
		tell(tuner, "チューニングを中止しました。計算中の変更は適用していません", true)
		return
	if search.completed_matches == 0:
		tell(tuner, "チューニング失敗：%s。下書きは変更していません" % search.finish_reason, true)
		return
	var label: String = "評価区間" if search.evaluation_mode == "speed" else "完走試合"
	var text: String = "チューニング完了：%s（%s%d回・採用%d回）" % [
		search.finish_reason, label, search.completed_matches, search.accepted_trials,
	]
	if tuner.draft.payload == tuner.start_payload:
		var reason: String = _apply(tuner, search.best_payload)
		if reason.is_empty():
			tell(tuner, text + "。下書きへ反映しました（保存はしていません）")
		else:
			tell(tuner, text + "。" + reason, true)
	else:
		tuner.pending_best = search.best_payload.duplicate(true)
		tell(tuner, text + "。調整中に他の項目を編集したため自動では反映していません。「最良案を適用」で反映できます", true)


# {
#   責務: [apply_pending: 編集があって反映しなかった最良案を、利用者の操作で下書きへ反映します]
#   処理: [1: 計算中や最良案が無ければ案内だけ出す; 2: 最良案の能力の項目だけを適用する（選手の増減・並べ替えがあれば適用せず理由を出す）; 3: 案内を出す]
#   引数: [tuner: チューナーの状態]
#   戻り値: [void: 状態を更新します]
#   副作用: [下書きへ最良案を書き込みます（保存はしません）]
# }
static func apply_pending(tuner: TeamEditorTuner) -> void:
	if tuner.is_busy() or tuner.pending_best.is_empty():
		tell(tuner, "反映できる最良案はありません", true)
		return
	var reason: String = _apply(tuner, tuner.pending_best)
	if reason.is_empty():
		tell(tuner, "最良案を下書きへ反映しました（保存はしていません）")
	else:
		tell(tuner, reason, true)


# {
#   責務: [undo: 直近の適用を取り消し、適用前の能力値へ戻します]
#   処理: [1: 計算中や適用の記録が無ければ案内だけ出す; 2: 適用した項目の今の値（有無を含む）が適用の後のままか確かめる; 3: 適用した項目だけを適用前の状態へ戻す。適用で新しく作った項目は項目ごと消す（他の編集は残す）]
#   引数: [tuner: チューナーの状態]
#   戻り値: [void: 状態を更新します]
#   エラー: [適用した項目を編集していれば戻さず、案内を出します]
#   副作用: [下書きの能力の項目を適用前へ戻します（保存はしません）]
# }
static func undo(tuner: TeamEditorTuner) -> void:
	if tuner.is_busy():
		tell(tuner, "シミュレーション中は取り消せません。中止してから操作してください", true)
		return
	if not tuner.has_apply or tuner.draft == null:
		tell(tuner, "取り消せる適用はありません", true)
		return
	var players: Array = _players(tuner.draft.payload)
	for change: Dictionary in _change_list(tuner.applied_changes):
		var index: int = TeamEditorNumber.as_int(change["index"])
		if index >= players.size() or not _holds(players[index] as Dictionary, change, "after"):
			tell(tuner, "適用のあとに編集があるため取り消せません。編集の内容を確かめてください", true)
			return
	for change: Dictionary in _change_list(tuner.applied_changes):
		_set_item(players[TeamEditorNumber.as_int(change["index"])] as Dictionary, change, "before")
	tuner.draft.dirty = true
	tuner.has_apply = false
	tuner.applied_changes = []
	tuner.changed_items = -1
	tell(tuner, "適用を取り消し、適用前の能力値へ戻しました")


# {
#   責務: [adjust_selected: 今の対象（選手単体かチーム全体）を基準値へ自動調整します]
#   処理: [1: 計算中や下書きが無ければ拒否する; 2: 調整の前の複製を取る; 3: 既存の自動調整サービスを呼ぶ; 4: 失敗なら案内、成功なら取消し用の記録と変更数を残す]
#   引数: [tuner: チューナーの状態]
#   戻り値: [void: 状態を更新します]
#   エラー: [サービスが失敗を返したら下書きの案内に理由を出します]
#   副作用: [下書きの能力値と設定を書き換えます（保存はしません）]
# }
static func adjust_selected(tuner: TeamEditorTuner) -> void:
	if tuner.is_busy():
		tell(tuner, "シミュレーション中は基準値を変更できません", true)
		return
	if tuner.draft == null:
		return
	var request: TeamAdjustRequest = TeamAdjustRequest.new()
	var player_scope: bool = tuner.scope_is_player()
	request.scope = "player" if player_scope else "team"
	request.player_index = tuner.selected_player_index()
	var before: Dictionary = tuner.draft.payload.duplicate(true)
	var result: Dictionary = TeamAdjustService.adjust_team_payload(tuner.draft.payload, request, tuner.options, tuner.session.rng)
	if str(result["error"]) != "":
		tell(tuner, "自動調整できません: " + str(result["error"]), true)
		return
	var outcome: TeamAdjustOutcome = result["outcome"] as TeamAdjustOutcome
	tuner.draft.dirty = true
	tuner.applied_changes = _player_changes(before, before, tuner.draft.payload)["changes"]
	tuner.has_apply = true
	tuner.pending_best = {}
	tuner.changed_items = outcome.changes
	tell(tuner, "%sをタイプ・ポジションに合わせて自動調整しました（%d項目）" % [tuner.scope_label(), outcome.changes])


# {
#   責務: [_apply: 探索の開始時から変わった選手の能力の項目だけを下書きへ入れ、取消し用の記録を残します]
#   処理: [1: 開始時と最良案の差分（選手ごとの項目。消えた項目を含む）を求め、下書きへ適用できるか確かめる; 2: できなければ理由を返す; 3: 差分の項目だけ下書きへ書く（無い項目は消す。名前・陣形などは変えない）; 4: 未保存にして変更数と取消し用の記録を残す]
#   引数: [tuner: チューナーの状態; best: 最良案のチームデータ]
#   戻り値: [String: 適用できたら空文字、できなければ理由]
#   副作用: [下書きの選手の能力の項目を書き換えます]
# }
static func _apply(tuner: TeamEditorTuner, best: Dictionary) -> String:
	var plan: Dictionary = _player_changes(tuner.draft.payload, tuner.start_payload, best)
	if not plan["ok"]:
		return str(plan["reason"])
	var players: Array = _players(tuner.draft.payload)
	var changes: Array = plan["changes"] as Array
	for change: Dictionary in _change_list(changes):
		_set_item(players[TeamEditorNumber.as_int(change["index"])] as Dictionary, change, "after")
	tuner.draft.dirty = true
	tuner.applied_changes = changes
	tuner.has_apply = true
	tuner.pending_best = {}
	tuner.changed_items = changes.size()
	return ""


# {
#   責務: [_player_changes: 基準の選手と変更後の選手を比べ、選手ごとの項目の変更の一覧を作ります（チームの他の項目は比べません）]
#   処理: [1: 選手の人数が基準と変更後で同じか確かめる; 2: 選手IDが同じ並びか確かめる（違えば理由を返す）; 3: 基準と違う項目（変更後に無くなった項目を含む）を、今の値と有無（before・before_has）と変更後の値と有無（after・after_has）の組で集める]
#   引数: [current: 今の下書き（before の元）; base: 比べる基準（開始時の複製など）; tuned: 変更後のチームデータ]
#   戻り値: [Dictionary: ok（適用できるか）・changes（{index・key・before・after}の配列）・reason（できない理由）]
# }
static func _player_changes(current: Dictionary, base: Dictionary, tuned: Dictionary) -> Dictionary:
	var now_players: Array = _players(current)
	var base_players: Array = _players(base)
	var tuned_players: Array = _players(tuned)
	if now_players.size() != base_players.size() or tuned_players.size() != base_players.size():
		return {"ok": false, "changes": [], "reason": "選手の増減があるため、最良案を適用できません"}
	var changes: Array = []
	for index: int in base_players.size():
		var base_player: Dictionary = base_players[index] as Dictionary
		var now_player: Dictionary = now_players[index] as Dictionary
		var tuned_player: Dictionary = tuned_players[index] as Dictionary
		if str(now_player.get("選手ID", "")) != str(base_player.get("選手ID", "")):
			return {"ok": false, "changes": [], "reason": "選手の並びが変わったため、最良案を適用できません"}
		for key: Variant in _item_keys(base_player, tuned_player):
			if _same_item(tuned_player, base_player, key):
				continue
			changes.append({"index": index, "key": key,
				"before": _copy(now_player.get(key)), "before_has": now_player.has(key),
				"after": _copy(tuned_player.get(key)), "after_has": tuned_player.has(key)})
	return {"ok": true, "changes": changes, "reason": ""}


# {
#   責務: [_item_keys: 比べる項目の名前を、変更後の選手の順に、基準にしか無いものを後ろに足して返します]
#   処理: [1: 変更後の選手の項目名を集める; 2: 基準の選手だけにある項目名を足す]
#   引数: [base_player: 基準の選手; tuned_player: 変更後の選手]
#   戻り値: [Array: 項目名の一覧]
# }
static func _item_keys(base_player: Dictionary, tuned_player: Dictionary) -> Array:
	var keys: Array = tuned_player.keys()
	for key: Variant in base_player.keys():
		if not tuned_player.has(key):
			keys.append(key)
	return keys


# {
#   責務: [_same_item: 変更後と基準の選手で、一つの項目が同じ（有無も値も同じ）かを返します]
#   処理: [1: 有無が違えば違う; 2: 両方に無ければ同じ; 3: 両方にあれば値を比べる]
#   引数: [tuned_player: 変更後の選手; base_player: 基準の選手; key: 項目名]
#   戻り値: [bool: 同じならtrue]
# }
static func _same_item(tuned_player: Dictionary, base_player: Dictionary, key: Variant) -> bool:
	if tuned_player.has(key) != base_player.has(key):
		return false
	return not tuned_player.has(key) or tuned_player[key] == base_player[key]


# {
#   責務: [_holds: 選手の一つの項目が、記録の側（before または after）の有無と値のままかを返します]
#   処理: [1: 有無を比べる; 2: 有るなら値を比べる]
#   引数: [player: 今の選手; change: 取消し用の記録; side: "before" か "after"]
#   戻り値: [bool: 記録と同じならtrue]
# }
static func _holds(player: Dictionary, change: Dictionary, side: String) -> bool:
	var has: bool = change.get(side + "_has", true) as bool
	if player.has(change["key"]) != has:
		return false
	return not has or player[change["key"]] == change[side]


# {
#   責務: [_set_item: 記録の側（before または after）の有無と値を、選手の項目へ入れます]
#   処理: [1: 有るなら値を複製して入れる; 2: 無いなら項目ごと消す]
#   引数: [player: 書き換える選手; change: 記録; side: "before" か "after"]
#   戻り値: [void: 選手を書き換えます]
# }
static func _set_item(player: Dictionary, change: Dictionary, side: String) -> void:
	if change.get(side + "_has", true) as bool:
		player[change["key"]] = _copy(change[side])
	else:
		player.erase(change["key"])


# {
#   責務: [_change_list: 取消し用の記録を配列として返します（無い時は空）]
#   処理: [1: 配列なら各要素を辞書として返す; 2: 違えば空の配列を返す]
#   引数: [changes: 記録の配列]
#   戻り値: [Array: 辞書の配列]
# }
static func _change_list(changes: Array) -> Array:
	var result: Array = []
	for change: Variant in changes:
		if change is Dictionary:
			result.append(change)
	return result


# {
#   責務: [_copy: 値を複製します（配列と辞書は中身まで複製し、他の値はそのまま返します）]
#   処理: [1: 配列か辞書なら深い複製を返す; 2: それ以外はそのまま返す]
#   引数: [value: 複製する値]
#   戻り値: [Variant: 複製した値]
# }
static func _copy(value: Variant) -> Variant:
	if value is Array:
		return (value as Array).duplicate(true)
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	return value


# {
#   責務: [_players: チームデータから選手一覧を配列として返します]
#   処理: [1: 選手一覧が配列なら返す; 2: 無ければ空の配列を返す]
#   引数: [payload: チームデータ]
#   戻り値: [Array: 選手一覧]
# }
static func _players(payload: Dictionary) -> Array:
	var value: Variant = payload.get("選手一覧", [])
	return value as Array if value is Array else []


# {
#   責務: [tell: 画面の案内を置き、画面へ知らせます]
#   処理: [1: 案内と誤りの有無を置く; 2: 画面へ通知する]
#   引数: [tuner: チューナーの状態; text: 案内文; error: 誤りならtrue]
#   戻り値: [void: 案内を更新します]
# }
static func tell(tuner: TeamEditorTuner, text: String, error: bool = false) -> void:
	tuner.message = text
	tuner.is_error = error
	if tuner.session != null:
		tuner.session.edited(false)


# {
#   責務: [_option_int: チューナーの既定設定から整数を読みます]
#   処理: [1: 値を整数として読む; 2: 読めなければ既定値を返す]
#   引数: [options: チューナーの既定設定; key: 項目名; fallback: 既定値]
#   戻り値: [int: 整数]
# }
static func _option_int(options: Dictionary, key: String, fallback: int) -> int:
	return TeamEditorNumber.as_int(options.get(key, fallback))


# {
#   責務: [_option_float: チューナーの既定設定から実数を読みます]
#   処理: [1: 値を実数として読む; 2: 読めなければ既定値を返す]
#   引数: [options: チューナーの既定設定; key: 項目名; fallback: 既定値]
#   戻り値: [float: 実数]
# }
static func _option_float(options: Dictionary, key: String, fallback: float) -> float:
	return TeamEditorNumber.as_float(options.get(key, fallback))


# {
#   責務: [_text_int: 設定の文字を整数にし、読めなければ既定値を返します]
#   処理: [1: 整数の表記なら変換する; 2: それ以外は既定値]
#   引数: [text: 設定の文字; fallback: 既定値]
#   戻り値: [int: 整数]
# }
static func _text_int(text: String, fallback: int) -> int:
	return int(text) if TeamTunerField.is_integer_text(text) else fallback
