# {
#   責務: [TeamTunerMatchRunner: 探索の候補1件・相手1チーム・会場1つの試合を、描画なしで刻み上限まで進めて採点します（Python _simulate_tuner_job の1試合分）]
#   フィールド: [STEP_SAMPLE_INTERVAL: 行動を標本にする刻み間隔（Pythonの18刻みと同じ）; IDLE_COMMANDS: 標本から外す行動（待機・位置へ戻る・位置を保つ）; DEFAULT_MATCH_SECONDS: 試合の既定の長さ（秒）; MIN_EVALUATION_SECONDS: 評価区間の下限（秒）; WALL_CHECK_STEPS: 壁時計の上限を見る刻み間隔（時計読みの負担を抑えます）]
#   補足: [状態を共有しないので、裏のスレッドから同時に呼べます。通常は刻み上限で止めるため、同じ種なら何台で動かしても結果が一致します。壁時計の上限（wall_time_limit）を過ぎた時は、そこまでの試合を採点して返し、completed_matches だけを0にします（Pythonの worker_deadline と同じ扱いです。完走しないので、採点は残りますが完走の数には入りません）。中止だけはerrorを返して採用させません]
# }
class_name TeamTunerMatchRunner
extends RefCounted

const STEP_SAMPLE_INTERVAL: int = 18
const IDLE_COMMANDS: Array[String] = ["IDLE", "RETURN_POSITION", "HOLD_POSITION"]
const DEFAULT_MATCH_SECONDS: float = 5400.0
const MIN_EVALUATION_SECONDS: float = 60.0
const WALL_CHECK_STEPS: int = 60
const VENUE_MODE: String = "HOME"
const TUNER_CHOICE_ID: String = "memory:tuner-worker"


# {
#   責務: [evaluate_job: 仕事1件（候補・相手・会場・種）を1試合として計算し、採点の結果を返します]
#   処理: [1: 候補と相手の選択データを作り、会場に応じて並べる; 2: 種と刻み上限から試合入力を作り、STARTと刻み表を登録する; 3: 完走・評価区間の終わり・刻み上限まで毎刻みSTEPし、拒否と中止は即座に止める; 4: 18刻みごとに対象チームの行動を標本にする; 5: WALL_CHECK_STEPSごとに壁時計の上限を過ぎたら、そこで止めて途中までを採点する（失敗にしない）; 6: 終了時の状態から採点と指標を作る（壁時計で止めた時は完走数を0にする）]
#   引数: [job: candidate（チームデータ）・opponent（相手の選択データ）・opponent_key・is_home・fixture_seed（整数）・target_game_time（評価区間の秒）・match_seconds・step_limit・wall_time_limit（壁時計の上限の秒。0以下なら時間では止めない。1秒未満は1秒として扱う）; should_stop: 中止の確認（trueで中止。空なら確認しない）]
#   戻り値: [Dictionary: score・metrics・completed_matches（完走した時だけ1、それ以外は0）・fixture_count・evaluation_target・opponent_key・steps・game_time・timed_out（壁時計の上限で止めた時だけtrue）。失敗時は error を持ちます（拒否・中止）]
#   エラー: [試合入力の作成・START・刻み表の登録・STEPが拒否された時は error に理由を入れます。中止時は error="中止"。壁時計の上限を過ぎた時は error を入れず、途中までの採点（timed_out=true・completed_matches=0）を返します]
# }
static func evaluate_job(job: Dictionary, should_stop: Callable = Callable()) -> Dictionary:
	var match_seconds: float = TeamTunerField.number(job.get("match_seconds", DEFAULT_MATCH_SECONDS), DEFAULT_MATCH_SECONDS)
	var target_time: float = clampf(TeamTunerField.number(job.get("target_game_time", match_seconds), match_seconds), MIN_EVALUATION_SECONDS, match_seconds)
	var step_limit: int = maxi(1, TeamEditorNumber.as_int(job.get("step_limit", LeagueMatchSimulator.DEFAULT_STEP_LIMIT)))
	var is_home: bool = job.get("is_home", true) == true
	var tuner_choice: Dictionary = _tuner_choice(job.get("candidate", {}) as Dictionary)
	var opponent: Dictionary = job.get("opponent", {}) as Dictionary
	var home: Dictionary = tuner_choice if is_home else opponent
	var away: Dictionary = opponent if is_home else tuner_choice
	var seed_text: String = str(TeamEditorNumber.as_int(job.get("fixture_seed", 0)))
	var kernel: MatchKernel = MatchKernel.from_input(_payload(home, away, seed_text, step_limit))
	if not kernel.error.is_empty():
		return _failure("kernel create: " + kernel.error)
	if not kernel.apply({"kind": "START"}):
		return _failure("START: " + kernel.error)
	if not MatchTickSchedule.register(kernel):
		return _failure("register: " + kernel.error)
	var state: MatchState = kernel._state
	var dt: float = MatchProtocol.values()["max_dt"] as float
	var steps: int = 0
	var sample: Dictionary = {"counts": {}, "active": 0, "samples": 0}
	var wall_seconds: float = TeamTunerField.number(job.get("wall_time_limit", 0.0), 0.0)
	var wall_deadline_us: int = Time.get_ticks_usec() + int(maxf(1.0, wall_seconds) * 1000000.0) if wall_seconds > 0.0 else -1
	var timed_out: bool = false
	while state.clock.state != "FULLTIME" and state.clock.game_time < target_time and steps < step_limit:
		if should_stop.is_valid() and should_stop.call():
			return _failure("中止")
		if wall_deadline_us >= 0 and steps % WALL_CHECK_STEPS == 0 and Time.get_ticks_usec() >= wall_deadline_us:
			timed_out = true
			break
		if not kernel.apply({"kind": "STEP", "dt": dt}):
			return _failure("刻み %d で拒否: %s" % [steps + 1, kernel.error])
		steps += 1
		if steps % STEP_SAMPLE_INTERVAL == 0:
			_sample_team(state, is_home, sample)
	# 壁時計で止めた試合は完走として数えない（Pythonの completed_matches と同じ扱い。採点は残します）
	var completed: bool = not timed_out and (state.clock.state == "FULLTIME" or state.clock.game_time >= target_time)
	var scored: Dictionary = _score(state, is_home, match_seconds, sample)
	scored["opponent_key"] = str(job.get("opponent_key", ""))
	scored["completed_matches"] = 1 if completed else 0
	scored["timed_out"] = timed_out
	scored["fixture_count"] = 1
	scored["evaluation_target"] = target_time
	scored["steps"] = steps
	scored["game_time"] = state.clock.game_time
	return scored


# {
#   責務: [choice_from_payload: チームデータを試合用の選択データへ変換します（相手の選択データにも使います）]
#   処理: [1: チーム定義へ復号して選択データを作る; 2: 略称が空なら既定値の略称を入れる]
#   引数: [payload: 検証済みのチームデータ; source: 出所の名前]
#   戻り値: [Dictionary: 試合入力へ渡す選択データ]
# }
static func choice_from_payload(payload: Dictionary, source: String) -> Dictionary:
	var choice: Dictionary = TeamPayloadDecoder.decode(payload, source).to_choice()
	if str(choice.get("short", "")).is_empty():
		choice["short"] = "TUNE"
	return choice


# {
#   責務: [_tuner_choice: 候補のチームデータを試合用の選択データへ変換し、チューナー用の識別を付けます]
#   処理: [1: choice_from_payloadで選択データを作る; 2: 識別を固定の値にする]
#   引数: [candidate: 候補のチームデータ]
#   戻り値: [Dictionary: 試合入力へ渡す選択データ]
# }
static func _tuner_choice(candidate: Dictionary) -> Dictionary:
	var choice: Dictionary = choice_from_payload(candidate, "<team-tuner-worker>")
	choice["id"] = TUNER_CHOICE_ID
	return choice


# {
#   責務: [_payload: 2チームと種から、STARTだけを含む試合入力を組み立てます]
#   処理: [1: MatchProtocolの形式・版を使う; 2: 会場HOME・刻み上限・文字列の種を設定する; 3: STARTの操作を付ける]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ; seed_text: 10進文字列の種; step_limit: 刻み上限]
#   戻り値: [Dictionary: MatchKernel.from_inputに渡す試合入力]
# }
static func _payload(home: Dictionary, away: Dictionary, seed_text: String, step_limit: int) -> Dictionary:
	var values: Dictionary = MatchProtocol.values()
	return {"format": values["input_format"], "version": values["version"],
		"repro_input": {"format": "kadocalcio.match-repro-input", "version": 1,
			"settings": {"fixed_physics_dt": values["max_dt"], "seed": seed_text, "max_steps": step_limit,
				"venue_mode": VENUE_MODE, "ai_rethink_multiplier": 1.0},
			"teams": {"home": home, "away": away}, "commands": []},
		"operations": [{"kind": "START"}]}


# {
#   責務: [_sample_team: 対象チームの選手の行動を1回分、標本として数えます]
#   処理: [1: 選手の身体の現在の行動（body.action_command）を種類の数に加える（Pythonの action_command と同じ値）; 2: 待機・位置系以外の行動を活動として数える; 3: 標本の総数を増やす]
#   引数: [state: 試合の状態; is_home: 対象がホームか; sample: 標本の集計（counts・active・samplesを持つ辞書。呼び出し元が持ち回し、この関数が書き換えます）]
#   戻り値: [void]
#   副作用: [sampleの辞書を書き換えます]
# }
static func _sample_team(state: MatchState, is_home: bool, sample: Dictionary) -> void:
	var team: TeamState = state.home if is_home else state.away
	var counts: Dictionary = sample["counts"] as Dictionary
	for player: PlayerState in team.players:
		var command: String = str(player.body.action_command)
		counts[command] = TeamEditorNumber.as_int(counts.get(command, 0)) + 1
		sample["samples"] = TeamEditorNumber.as_int(sample["samples"]) + 1
		if not IDLE_COMMANDS.has(command):
			sample["active"] = TeamEditorNumber.as_int(sample["active"]) + 1


# {
#   責務: [_score: 終了時の状態から、Pythonの _score_match_sample と同じ採点と指標を作ります]
#   処理: [1: 得点差・シュート差・支配率・残スタミナを求める; 2: 試合の区切りの割合を0.08..1に制限する; 3: 行動の種類と活動率を加える; 4: 完了時の勝ち負けの加点を付ける]
#   引数: [state: 試合の状態; is_home: 対象がホームか; match_seconds: 試合の長さ（秒）; sample: 行動の標本の集計]
#   戻り値: [Dictionary: score と metrics（得点・失点・シュート・被シュート・支配率・残スタミナ・行動種類・活動率・進行率）]
# }
static func _score(state: MatchState, is_home: bool, match_seconds: float, sample: Dictionary) -> Dictionary:
	var target: TeamState = state.home if is_home else state.away
	var opponent: TeamState = state.away if is_home else state.home
	var fraction: float = clampf(state.clock.game_time / match_seconds, 0.08, 1.0)
	var goal_difference: float = float(target.score - opponent.score) / fraction
	var shot_difference: float = float(target.shots - opponent.shots) / fraction
	var possession_total: float = target.possession + opponent.possession
	var possession_share: float = target.possession / possession_total if possession_total > 0.0 else 0.5
	var stamina_ratio: float = _stamina_ratio(target)
	var counts: Dictionary = sample["counts"] as Dictionary
	var action_diversity: int = counts.size()
	var active_ratio: float = float(TeamEditorNumber.as_int(sample["active"])) / float(maxi(1, TeamEditorNumber.as_int(sample["samples"])))
	var score: float = goal_difference * 4.8 + shot_difference * 0.16 + (possession_share - 0.5) * 4.0 + stamina_ratio * 0.35 + minf(float(action_diversity), 12.0) * 0.018 - absf(active_ratio - 0.68) * 0.25
	if state.clock.state == "FULLTIME":
		score += 1.1 if target.score > opponent.score else -0.8 if target.score < opponent.score else 0.15
	return {"score": score, "metrics": {
		"得点": float(target.score), "失点": float(opponent.score),
		"シュート": float(target.shots), "被シュート": float(opponent.shots),
		"支配率": possession_share * 100.0, "残スタミナ": stamina_ratio * 100.0,
		"行動種類": float(action_diversity), "活動率": active_ratio * 100.0,
		"進行率": fraction * 100.0}}


# {
#   責務: [_stamina_ratio: チームの選手の残スタミナの平均（0..1）を返します]
#   処理: [1: 選手ごとに残量を最大で割る（最大が0以下なら0）; 2: 人数で平均する（0人なら1除算を避ける）]
#   引数: [team: チームの状態]
#   戻り値: [float: 平均の残スタミナ比]
# }
static func _stamina_ratio(team: TeamState) -> float:
	var total: float = 0.0
	for player: PlayerState in team.players:
		total += player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0
	return total / float(maxi(1, team.players.size()))


# {
#   責務: [_failure: 失敗の結果（error を持つ辞書）を作ります]
#   処理: [1: 理由を error に入れる]
#   引数: [reason: 失敗の理由]
#   戻り値: [Dictionary: {"error": 理由}]
# }
static func _failure(reason: String) -> Dictionary:
	return {"error": reason}
