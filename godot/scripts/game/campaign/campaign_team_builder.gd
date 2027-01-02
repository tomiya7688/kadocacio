# {
#   責務: [CampaignTeamBuilder: 生成した選手とクラブの入力から、既存のチームデータ（日本語のキー）と同じ形の辞書を作ります]
#   補足: [作った辞書は TeamJsonRepository.load_payload で既存の検査を通してから使います。このクラスは検査をせず、形を作るだけです]
# }
class_name CampaignTeamBuilder
extends RefCounted

const GENDER_KEY: String = "性別"
const TACTICAL_KEY: String = "戦術への忠実さ"
const DESCRIPTION_FORMAT: String = "%sは%sを拠点とする新しいクラブです。監督は%sです。"


# {
#   責務: [build: 選手の一覧とクラブの入力から、チームデータの辞書を作ります]
#   処理: [1: 選手の能力を日本語の名前へ写し、選手ごとの辞書を作る（配置・年齢・タイプを含む）; 2: チーム情報（名前・監督・色・既定の値）を作る; 3: チームID・チューナー・能力値スケールを付けて返す]
#   引数: [request: 正規化した入力; team_defaults: 雛形のチームの既定値; template: 雛形（player_tactical_discipline・player_gender を含む）; roster: 生成した選手（GeneratedRoster）; team_id: 作るチームのID]
#   戻り値: [Dictionary: チームデータの辞書（既存の読込と同じキー）]
#   副作用: [無し]
# }
static func build(request: CampaignCreateRequest, template: Dictionary, team_defaults: Dictionary, roster: GeneratedRoster, team_id: String) -> Dictionary:
	var names: Dictionary = _japanese_names()
	var players: Array[Dictionary] = []
	for player: Dictionary in roster.players:
		players.append(_player_record(player, template, names))
	var tactical: String = str(team_defaults.get("tactic", "指示なし"))
	var info: Dictionary = {
		"チーム名": request.club_name,
		"チームの略称": request.club_short_name,
		"監督名": request.manager_name,
		"戦術変更への積極性": str(team_defaults.get("manager_tactic_aggression", "2062")),
		"選手交代への積極性": str(team_defaults.get("manager_substitution_aggression", "2062")),
		"インテリジェンス": str(team_defaults.get("manager_intelligence", "2979")),
		"チームカラー": "#" + request.primary_color.to_html(false).to_upper(),
		"戦術": tactical,
		"ゾーン手前": str(team_defaults.get("zone_near", "3")),
		"ゾーン奥": str(team_defaults.get("zone_far", "7")),
		"ホームコート": request.club_name + str(team_defaults.get("home_court_suffix", "ホーム")),
		"戦術への忠実さ": str(team_defaults.get("tactical_discipline", "0")),
		"チーム紹介": DESCRIPTION_FORMAT % [request.club_name, request.home_town, request.manager_name],
	}
	return {
		"選手一覧": players,
		"チーム情報": info,
		"チームチューナー": (team_defaults.get("tuner", {}) as Dictionary).duplicate(true),
		"能力値スケール": (team_defaults.get("scale", {}) as Dictionary).duplicate(true),
		"チームID": team_id,
		"チームID別名": [],
	}


# {
#   責務: [_player_record: 生成した一人分を、チームデータの選手の辞書（日本語のキー）にします]
#   処理: [1: 選手IDと名前・ポジション・背番号を入れる; 2: 能力を日本語の名前の文字列にする; 3: 配置・年齢・タイプ・性別・忠実さを入れる]
#   引数: [player: 生成した選手の辞書; template: 雛形; names: 正準の名前から日本語の名前への辞書]
#   戻り値: [Dictionary: 選手の辞書]
# }
static func _player_record(player: Dictionary, template: Dictionary, names: Dictionary) -> Dictionary:
	var record: Dictionary = {
		"選手ID": str(player["player_id"]),
		"名前": str(player["name"]),
		"ポジション": str(player["position"]),
		"背番号": str(JsonValue.integer(player["number"])),
		"スキル": [],
		"プレイヤータイプ": str(player["player_type"]),
		"ポジションX": JsonValue.integer(player["x"]),
		"ポジションY": JsonValue.integer(player["y"]),
		"年齢": JsonValue.integer(player["age"]),
		GENDER_KEY: str(template.get("player_gender", "男性")),
		TACTICAL_KEY: str(template.get("player_tactical_discipline", "60")),
	}
	var stats: Dictionary = player["stats"] as Dictionary
	for key: Variant in stats:
		var japanese: String = str(names.get(str(key), ""))
		if japanese.is_empty():
			continue
		record[japanese] = str(JsonValue.integer(stats[key]))
	return record


# {
#   責務: [_japanese_names: 契約の能力の正準の名前から、チームデータの最初の日本語の名前への辞書を作ります]
#   処理: [1: 契約の選手の別名を読む; 2: 各正準の名前の最初の別名を写す]
#   引数: []
#   戻り値: [Dictionary: 正準の名前から日本語の名前]
# }
static func _japanese_names() -> Dictionary:
	var result: Dictionary = {}
	var aliases: Dictionary = TeamContract.values().get("player_aliases", {}) as Dictionary
	for key: Variant in aliases:
		var names: Array = aliases[key] as Array
		if not names.is_empty():
			result[str(key)] = str(names[0])
	return result
