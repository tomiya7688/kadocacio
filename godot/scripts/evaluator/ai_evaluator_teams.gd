# {
#   責務: [AiEvaluatorTeams: 配布データのチームを読み、評価と再現確認で使う選択データの配列にします]
#   補足: [チームの保存場所は MigrationPaths.team_roots() を使います。読めなかったチームは含みません]
# }
class_name AiEvaluatorTeams
extends RefCounted

# {
#   責務: [team_choices: 配布データのチームを読み、試合用の選択データの配列にします]
#   処理: [1: チームの保存場所を全て見て探す; 2: 読めたチームを選択データにする]
#   引数: []
#   戻り値: [Array: チームの選択データの配列]
# }
static func team_choices() -> Array:
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(MigrationPaths.team_roots())
	var choices: Array = []
	for team: TeamDefinition in catalog.teams:
		choices.append(team.to_choice())
	return choices


