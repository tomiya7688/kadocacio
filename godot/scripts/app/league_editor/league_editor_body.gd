# {
#   責務: [LeagueEditorBody: リーグとトーナメントの切替と、各編集の表示を1つにまとめます。テンプレート編集の画面と進行中の編集の両方で使います]
#   フィールド: [kind_buttons: リーグとトーナメントの切替（0がリーグ、1がトーナメント）; league_panel: リーグの操作; team_panel: チーム配置; schedule_panel: 日程; tournament_panel: トーナメントの操作]
#   補足: [状態は session、操作は actions に任せます。表示の切替と、残りの高さをチーム配置と参加元の格子へ渡す設定だけを持ちます]
# }
class_name LeagueEditorBody
extends VBoxContainer

var kind_buttons: Array[Button] = []
var league_panel: LeagueEditorLeaguePanel
var team_panel: LeagueEditorTeamPanel
var schedule_panel: LeagueEditorSchedulePanel
var tournament_panel: LeagueEditorTournamentPanel
var _session: LeagueEditorSession
var _actions: LeagueEditorActions


# {
#   責務: [_init: 状態と操作を受け取ります]
#   処理: [1: 参照を保持します]
#   引数: [session: 画面の状態; actions: 操作の中継]
#   戻り値: [void: 部品は作りません（_readyで作ります）]
# }
func _init(session: LeagueEditorSession, actions: LeagueEditorActions) -> void:
	_session = session
	_actions = actions


# {
#   責務: [_ready: 種類の切替と4つの表示を作り、状態の変化につなぎます]
#   処理: [1: リーグとトーナメントの切替を作ります; 2: リーグ・チーム配置・日程・トーナメントの順に作ります; 3: 状態の変化を表示へ知らせ、今の状態を写します]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var kinds: HBoxContainer = HBoxContainer.new()
	add_child(kinds)
	for entry: Array in [["リーグ編集", LeagueEditorSession.KIND_LEAGUE], ["トーナメント編集", LeagueEditorSession.KIND_TOURNAMENT]]:
		var button: Button = TeamEditorWidgets.button(str(entry[0]), _session.set_kind.bind(str(entry[1])))
		button.toggle_mode = true
		kinds.add_child(button)
		kind_buttons.append(button)
	league_panel = LeagueEditorLeaguePanel.new(_session, _actions)
	add_child(league_panel)
	team_panel = LeagueEditorTeamPanel.new(_session, _actions)
	add_child(team_panel)
	schedule_panel = LeagueEditorSchedulePanel.new(_session, _actions)
	add_child(schedule_panel)
	tournament_panel = LeagueEditorTournamentPanel.new(_session, _actions)
	add_child(tournament_panel)
	_session.changed.connect(refresh)
	refresh()


# {
#   責務: [refresh: 種類と表示の切替を今の状態に合わせます]
#   処理: [1: 種類の切替の押し状態を写します; 2: 種類と表示に応じて部品の表示を決めます]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func refresh() -> void:
	if league_panel == null:
		return
	var league: bool = _session.kind == LeagueEditorSession.KIND_LEAGUE
	kind_buttons[0].button_pressed = league
	kind_buttons[1].button_pressed = not league
	league_panel.visible = league
	team_panel.visible = league and _session.mode == LeagueEditorSession.MODE_TEAMS
	schedule_panel.visible = league and _session.mode == LeagueEditorSession.MODE_SCHEDULE
	tournament_panel.visible = not league
