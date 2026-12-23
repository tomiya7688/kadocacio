"""チーム編集サービスのPython参照結果をGodot検査用のfixtureとして書き出します。チーム原本は変更しません。"""

from __future__ import annotations

import json
from copy import deepcopy
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.team import team_editor_data as editor
from scripts.team.team_data import PLAYER_KEY_ALIASES
from scripts.team.uniform_data import default_uniform, normalize_uniform, validate_uniform
from scripts.tools.godot_team_oracle import assert_sources_unchanged, file_fingerprints, public_team_paths
from scripts.tools.godot_team_editor_contract import check_contract


FIXTURE_ROOT = USER_LOG_DIR / "godot" / "team_editor"
FORMATION_CASES = ("4-4-2", "3-5-2", "4-3-3", "4-5-1", "5-4-1", "4-2-3-1", "未登録")
STAT_KEYS = tuple(editor.STAT_FIELDS)
ROLES_Y = (-1, 0, 1, 3, 4, 7, 8, 10, 11, 12, 99)


# {
#   責務: [roundtrip: 値をGodotのJSON読込と同じ型の表現へ変換します]
#   処理: [1: Python値をJSON文字列にします; 2: 同じJSONを読み直して、int・floatの区別を保ちます]
#   引数: [value: fixtureに入れるJSON互換の値]
#   戻り値: [object: JSONを読み直した値]
# }
def roundtrip(value: object) -> object:
    # 期待値と入力を同じ経路で作り、型の差を検査対象の意味論だけにします。
    return json.loads(json.dumps(value, ensure_ascii=False))


# {
#   責務: [player: 編集画面で扱う一人分の選手辞書を作ります]
#   処理: [1: 必須項目を既定値で埋めます; 2: 配置と背番号を引数で上書きします]
#   引数: [number: 背番号; identifier: 選手ID; x: 配置X; y: 配置Y; role: ポジション; name: 名前]
#   戻り値: [dict: 新しい選手辞書]
# }
def player(number: object, identifier: str, x: object, y: object, role: str = "MF", name: str | None = None) -> dict:
    # 既定の能力は全項目を同じ値にし、差分の原因を配置と入力に絞ります。
    result = {
        "選手ID": identifier,
        "名前": name if name is not None else f"選手{identifier}",
        "ポジション": role,
        "背番号": number,
        "プレイヤータイプ": "オールラウンド",
        "ポジションX": x,
        "ポジションY": y,
        "性別": "男",
        "年齢": "20",
        "スキル": [],
        "戦術への忠実さ": "50",
    }
    for key in STAT_KEYS:
        result[key] = "2500"
    return result


# {
#   責務: [base_team: 正常と判定される最小のチームJSONを作ります]
#   処理: [1: 4-4-2の11人と控え3人を作ります; 2: 尺度メタデータと既定のチーム情報を付けます]
#   引数: []
#   戻り値: [dict: 検証が通る新しいチームJSON]
# }
def base_team() -> dict:
    # 正常ケースの基準を一箇所に置き、変異ケースはこの複製から作ります。
    starters = [
        (8, 11, "GK"),
        (2, 8, "DF"),
        (6, 8, "DF"),
        (10, 8, "DF"),
        (14, 8, "DF"),
        (2, 5, "MF"),
        (6, 5, "MF"),
        (10, 5, "MF"),
        (14, 5, "MF"),
        (5, 2, "FW"),
        (11, 2, "FW"),
    ]
    players = [player(index + 1, f"P{index + 1}", x, y, role) for index, (x, y, role) in enumerate(starters)]
    players.extend(player(12 + index, f"B{index + 1}", 0, 0, "控え") for index in range(3))
    info = {
        "チーム名": "テストチーム",
        "チームの略称": "TST",
        "チーム紹介": "紹介文",
        "監督名": "監督",
        "戦術変更への積極性": "2063",
        "選手交代への積極性": "2063",
        "インテリジェンス": "2979",
        "チームカラー": "#D84442",
        "戦術": "バランス",
        "ゾーン手前": "3",
        "ゾーン奥": "7",
        "戦術への忠実さ": "50",
        "ホームコート": "テストホーム",
        "ユニフォーム": default_uniform(),
    }
    return {
        "能力値スケール": editor.current_scale_metadata(),
        "チーム情報": info,
        "選手一覧": players,
    }


# {
#   責務: [english_keys: 選手と情報の日本語キーを、契約の別名表にある英語の正準キーへ置き換えます]
#   処理: [1: 選手一覧の各キーを正準キーへ変えます; 2: チーム紹介をdescriptionへ変えます]
#   引数: [team: 変換するチームJSON（複製して使います）]
#   戻り値: [dict: 英語キーを含む新しいチームJSON]
# }
def english_keys(team: dict) -> dict:
    # 変換は別名表の正本だけに従い、英語名を手で書き直しません。
    result = deepcopy(team)
    canonical_by_japanese = {names[0]: canonical for canonical, names in PLAYER_KEY_ALIASES.items()}
    for item in result["選手一覧"]:
        for japanese, canonical in canonical_by_japanese.items():
            if japanese in item:
                item[canonical] = item.pop(japanese)
    result["チーム情報"]["description"] = result["チーム情報"].pop("チーム紹介")
    return result


# {
#   責務: [mutated: 基準チームを複製し、与えた変更関数で一つの変異を加えます]
#   処理: [1: 基準を複製します; 2: 変更関数を適用して返します]
#   引数: [change: チームJSONを受け取り書き換える関数]
#   戻り値: [dict: 変異を加えた新しいチームJSON]
# }
def mutated(change) -> dict:
    # 変異の意図を関数の中に閉じ、ケース名と一緒に読めるようにします。
    team = base_team()
    change(team)
    return team


# {
#   責務: [normalize_cases: 編集読込の正規化と検証を比べるケース一覧を作ります]
#   処理: [1: 正常・旧尺度・別名・欠落・型違い・重複・範囲・配置・スキル等のケースを作ります; 2: 公開チームの実データを加えます]
#   引数: []
#   戻り値: [list[tuple[str, object]]]: ケース名と入力値の組
# }
def normalize_cases() -> list[tuple[str, object]]:
    # 各ケースは意味のある1種類の差分だけを持ち、失敗時の原因を特定しやすくします。
    def set_player(team: dict, index: int, key: str, value: object) -> None:
        team["選手一覧"][index][key] = value

    def scale_stats(team: dict, value: object) -> None:
        for item in team["選手一覧"]:
            for key in STAT_KEYS:
                item[key] = value

    def remove_metadata(team: dict) -> None:
        team.pop(editor.STAT_SCALE_METADATA_KEY, None)

    cases: list[tuple[str, object]] = [
        ("seed", base_team()),
        ("not_dict", [1, 2]),
        ("english_keys", english_keys(base_team())),
        ("legacy_scale", mutated(lambda team: (remove_metadata(team), scale_stats(team, "700")))),
        ("legacy_stat_strings", mutated(lambda team: (remove_metadata(team), scale_stats(team, "50")))),
        (
            "custom_bounds",
            mutated(
                lambda team: (
                    team.__setitem__(editor.STAT_SCALE_METADATA_KEY, {"最小": 10, "最大": 90}),
                    scale_stats(team, "50"),
                )
            ),
        ),
        ("inverted_bounds", mutated(lambda team: team.__setitem__(editor.STAT_SCALE_METADATA_KEY, {"最小": 90, "最大": 10}))),
        ("bounds_text", mutated(lambda team: team.__setitem__(editor.STAT_SCALE_METADATA_KEY, {"最小": "abc", "最大": 10}))),
        ("bounds_missing_max", mutated(lambda team: team.__setitem__(editor.STAT_SCALE_METADATA_KEY, {"最小": 100}))),
        ("missing_team_keys", mutated(lambda team: (team["チーム情報"].pop("チームの略称"), team["チーム情報"].pop("戦術")))),
        ("missing_player_keys", mutated(lambda team: (team["選手一覧"][2].pop("名前"), team["選手一覧"][3].pop("スキル")))),
        (
            "type_mismatch",
            mutated(
                lambda team: (
                    set_player(team, 1, "背番号", "abc"),
                    team["チーム情報"].__setitem__("ゾーン手前", "x"),
                    team["チーム情報"].__setitem__("戦術への忠実さ", True),
                    set_player(team, 2, "パスの上手さ", "NaN"),
                    set_player(team, 3, "シュート力", "inf"),
                    set_player(team, 4, "パス力", ""),
                    set_player(team, 5, "ドリブルの上手さ", True),
                    set_player(team, 6, "ゴールストップ力", None),
                    set_player(team, 7, "ジャンプの高さ", "1_000"),
                    set_player(team, 8, "メンタル", "５００"),
                    set_player(team, 9, "自信", "  2500  "),
                )
            ),
        ),
        (
            "duplicates",
            mutated(
                lambda team: (
                    set_player(team, 1, "選手ID", "P1"),
                    set_player(team, 2, "背番号", 1),
                    set_player(team, 3, "選手ID", " P2 "),
                    set_player(team, 4, "ポジションX", 2),
                    set_player(team, 4, "ポジションY", 8),
                    set_player(team, 5, "ポジションX", 2),
                    set_player(team, 5, "ポジションY", 8),
                )
            ),
        ),
        (
            "int_and_text_ids",
            mutated(
                lambda team: (
                    set_player(team, 0, "選手ID", 7),
                    set_player(team, 1, "選手ID", "7"),
                )
            ),
        ),
        (
            "ranges",
            mutated(
                lambda team: (
                    set_player(team, 1, "シュート力", "6000"),
                    set_player(team, 2, "戦術への忠実さ", "101"),
                    set_player(team, 3, "背番号", 1000),
                    set_player(team, 4, "ポジションX", 16),
                    set_player(team, 5, "ポジションY", 12),
                    set_player(team, 6, "ポジションX", 3.5),
                    set_player(team, 7, "背番号", 0),
                )
            ),
        ),
        ("no_goalkeeper", mutated(lambda team: set_player(team, 0, "ポジションY", 5))),
        ("six_starters", mutated(lambda team: [set_player(team, index, "ポジションY", 0) for index in range(6, 11)])),
        (
            "twelve_starters",
            mutated(
                lambda team: (
                    set_player(team, 11, "ポジションX", 3),
                    set_player(team, 11, "ポジションY", 1),
                )
            ),
        ),
        (
            "unknown_skills",
            mutated(
                lambda team: set_player(
                    team,
                    1,
                    "スキル",
                    ["未知A", "ヘディングシュート", "未知B", "未知C", "未知D", "ヘディングシュート"],
                )
            ),
        ),
        ("skills_not_list", mutated(lambda team: set_player(team, 1, "スキル", "abc"))),
        ("players_not_list", {**base_team(), "選手一覧": "x"}),
        ("info_not_dict", {**base_team(), "チーム情報": []}),
        (
            "tactic_color_invalid",
            mutated(
                lambda team: (
                    team["チーム情報"].__setitem__("戦術", "謎"),
                    team["チーム情報"].__setitem__("チームカラー", "#GGGGGG"),
                )
            ),
        ),
        ("color_with_newline", mutated(lambda team: team["チーム情報"].__setitem__("チームカラー", "#AABBCC\n"))),
        (
            "whitespace_names",
            mutated(
                lambda team: (
                    team["チーム情報"].__setitem__("チーム名", "\u3000"),
                    set_player(team, 2, "名前", " \u00a0名\u3000"),
                    set_player(team, 3, "名前", "\u001c"),
                )
            ),
        ),
        (
            "empty_and_spaced_id",
            mutated(lambda team: (set_player(team, 1, "選手ID", "   "), set_player(team, 2, "選手ID", ""))),
        ),
        (
            "falsy_values",
            mutated(
                lambda team: (
                    set_player(team, 1, "名前", ""),
                    team["チーム情報"].__setitem__("チーム名", 0),
                    set_player(team, 2, "背番号", False),
                )
            ),
        ),
        (
            "zone_order",
            mutated(
                lambda team: (
                    team["チーム情報"].__setitem__("ゾーン手前", "8"),
                    team["チーム情報"].__setitem__("ゾーン奥", "2"),
                )
            ),
        ),
        (
            "manager_nan",
            mutated(
                lambda team: (
                    team["チーム情報"].__setitem__("インテリジェンス", "nan"),
                    team["チーム情報"].__setitem__("戦術変更への積極性", "1e3"),
                )
            ),
        ),
        (
            "tuner_targets",
            mutated(
                lambda team: team.__setitem__(
                    "チームチューナー",
                    {"基準値ステータス": {"シュート力": "50", "パス力": "abc", "スタミナ最大値": None}},
                )
            ),
        ),
        (
            "uniform_invalid",
            mutated(
                lambda team: team["チーム情報"].__setitem__(
                    "ユニフォーム",
                    {"パーツ": {"胸": [["P"]], "左腕": "x"}},
                )
            ),
        ),
        (
            "uniform_lowercase",
            mutated(
                lambda team: team["チーム情報"].__setitem__(
                    "ユニフォーム",
                    {"パーツ": {"胸": [["p", "#aabbcc", "x", "#aabbcc\n", "s", 5]] * 6}},
                )
            ),
        ),
        (
            "description_alias",
            mutated(
                lambda team: (
                    team["チーム情報"].pop("チーム紹介"),
                    team["チーム情報"].__setitem__("description", "説明"),
                )
            ),
        ),
        (
            "skill_alias",
            mutated(
                lambda team: set_player(team, 1, "スキル", ["ヘディングシュート", "ヘディングシュート", "ナックルシュート"])
            ),
        ),
        ("player_type_unknown", mutated(lambda team: set_player(team, 1, "プレイヤータイプ", "未知"))),
        ("keeper_text_11_with_float", mutated(lambda team: set_player(team, 0, "ポジションY", 11.0))),
    ]
    for path in public_team_paths()[:3]:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
        cases.append((f"public:{path.parent.name}/{path.name}", data))
    return cases


# {
#   責務: [normalize_expected: 一件のケースについてPython参照の正規化・検証結果を作ります]
#   処理: [1: 入力を複製して正規化します; 2: 正規化結果と生の入力の検証結果を記録します]
#   引数: [name: ケース名; value: 入力値]
#   戻り値: [dict: fixtureの一件分]
# }
def normalize_expected(name: str, value: object) -> dict:
    # 入力を書き換えていないことはGodot側で比べるため、ここでは入力を変更しない形で記録します。
    raw = roundtrip(value)
    normalized = editor.normalize_editor_payload(deepcopy(raw))
    return {
        "name": name,
        "input": raw,
        "normalized": roundtrip(normalized),
        "issues": issues_to_rows(editor.validate_payload(normalized)),
        "raw_issues": issues_to_rows(editor.validate_payload(deepcopy(raw))),
    }


# {
#   責務: [issues_to_rows: 検証結果をpath・message・fixableの行へ変えます]
#   処理: [1: 各問題の属性を取り出します]
#   引数: [issues: EditorIssueの一覧]
#   戻り値: [list[dict]: 行の一覧]
# }
def issues_to_rows(issues: list) -> list[dict]:
    # Godot側の比較キーと同じ名前にして、対応を取りやすくします。
    return [{"path": issue.path, "message": issue.message, "fixable": issue.fixable} for issue in issues]


# {
#   責務: [formation_inputs: フォーメーション適用のための選手一覧の組を作ります]
#   処理: [1: 通常・少人数・同距離・GKなし・GK文字列・小数のY・座標欠落・空・混在の入力を作ります]
#   引数: []
#   戻り値: [list[tuple[str, list]]]: 名前と選手一覧の組
# }
def formation_inputs() -> list[tuple[str, list]]:
    # 同距離の判定は入力順が結果に効くため、同じ座標の選手を並べたケースを含めます。
    full = base_team()["選手一覧"]
    few = [player(1, "A", 2, 5, "MF"), player(2, "B", 9, 9, "FW"), player(3, "C", 0, 0, "控え")]
    tied = [player(index + 1, f"T{index}", 5, 8, "DF") for index in range(4)]
    tied.append(player(9, "K", 8, 11, "GK"))
    no_keeper_y = deepcopy(full)
    no_keeper_y[0]["ポジションY"] = 5
    no_keeper_y[1]["ポジション"] = "GK"
    no_keeper_y[0]["ポジション"] = "MF"
    no_keeper_last = deepcopy(full)
    for item in no_keeper_last:
        item["ポジションY"] = 5
    missing_x = deepcopy(full)
    missing_x[2].pop("ポジションX")
    missing_x[3]["ポジションY"] = "11.0"
    missing_x[3]["ポジション"] = "MF"
    mixed = [5, deepcopy(full[0]), "x"] + deepcopy(full[1:4])
    return [
        ("full", roundtrip(full)),
        ("few_players", roundtrip(few)),
        ("tied_distance", roundtrip(tied)),
        ("keeper_by_role", roundtrip(no_keeper_y)),
        ("no_keeper_last_player", roundtrip(no_keeper_last)),
        ("missing_x_and_float_y", roundtrip(missing_x)),
        ("mixed_non_dict", roundtrip(mixed)),
        ("empty", []),
    ]


# {
#   責務: [formation_cases: 雛形名と入力の全組み合わせについてPython参照の割り当て結果を作ります]
#   処理: [1: 入力ごとに各雛形名を適用します; 2: 適用後の選手一覧を記録します]
#   引数: []
#   戻り値: [list[dict]: fixtureの行一覧]
# }
def formation_cases() -> list[dict]:
    # 全雛形と未登録名の両方を通し、既定の4-4-2への戻りも確かめます。
    rows: list[dict] = []
    for input_name, players in formation_inputs():
        for formation in FORMATION_CASES:
            payload = {"選手一覧": deepcopy(players)}
            editor.apply_formation(payload, formation)
            rows.append(
                {
                    "name": f"{input_name}:{formation}",
                    "formation": formation,
                    "input": roundtrip(players),
                    "output": roundtrip(payload["選手一覧"]),
                }
            )
    return rows


# {
#   責務: [filename_cases: 保存名の変換をPython参照の結果と組にします]
#   処理: [1: 禁止文字・偽値・空白・長い名前を入れます; 2: safe_team_filenameの結果を記録します]
#   引数: []
#   戻り値: [list[dict]]: 入力と出力の行一覧
# }
def filename_cases() -> list[dict]:
    # 偽値や空白だけの入力を含め、既定名へ戻る経路を確かめます。
    values: list[object] = [
        "テスト",
        "a/b\\c:d*?",
        " .x. ",
        "..",
        "",
        "   ",
        '<>|"',
        "名前\t改行",
        "x" * 60,
        0,
        None,
        False,
        12,
        "  .  ",
        "東京 FC",
        "\u3000",
    ]
    return [{"input": roundtrip(value), "output": editor.safe_team_filename(value)} for value in values]


# {
#   責務: [folder_cases: フォルダ名の検査をPython参照の結果と組にします]
#   処理: [1: 区切り・空・ドット・長い部分・禁止文字を入れます; 2: 成功は部分列、失敗は例外文言を記録します]
#   引数: []
#   戻り値: [list[dict]]: 入力と成否の行一覧
# }
def folder_cases() -> list[dict]:
    # 例外は文言まで記録し、Godot側の拒否理由が同じであることも確かめます。
    values: list[object] = [
        "",
        "  ",
        "a/b",
        "a\\b",
        "/a/",
        ".",
        "..",
        "a/../b",
        "a//b",
        " / ",
        "CON:x",
        "a" * 60,
        "a/ .b/ ",
        "日本 語/x",
        "b" * 47 + " ",
        None,
        0,
        "x/" + "y" * 50,
        " \u3000a\u3000 ",
        "a/ /b",
        "a/.",
    ]
    rows: list[dict] = []
    for value in values:
        try:
            parts = editor.safe_team_folder(value).parts
            rows.append({"input": roundtrip(value), "ok": True, "path": "/".join(parts), "error": ""})
        except ValueError as error:
            rows.append({"input": roundtrip(value), "ok": False, "path": "", "error": str(error)})
    return rows


# {
#   責務: [uniform_cases: ユニフォームの正規化と検証をPython参照の結果と組にします]
#   処理: [1: 正常・小文字・形状違い・色違い・ラッパー・空を入れます; 2: normalize_uniformとvalidate_uniformの結果を記録します]
#   引数: []
#   戻り値: [list[dict]]: fixtureの行一覧
# }
def uniform_cases() -> list[dict]:
    # 寸法と色の検査は既存の規則を正本とし、Godot側の再利用が同じ結果になるかを見ます。
    inputs: list[tuple[str, object]] = [
        ("default", default_uniform()),
        ("empty", {}),
        ("wrapped", {"ユニフォーム": {"パーツ": {"胸": [["p"] * 6] * 6}}}),
        ("bad_shape", {"パーツ": {"胸": [["P"] * 5] * 6, "左腕": [["P"] * 3] * 4}}),
        ("bad_colors", {"パーツ": {"胸": [["#GGGGGG"] * 6] * 6, "左脚": [["#aabbcc\n"] * 3] * 5}}),
        ("not_dict", "x"),
        ("no_parts", {"バージョン": 1}),
    ]
    rows: list[dict] = []
    for name, value in inputs:
        raw = roundtrip(value)
        rows.append(
            {
                "name": name,
                "input": raw,
                "normalized": roundtrip(normalize_uniform(deepcopy(raw))),
                "issues": validate_uniform(deepcopy(raw)),
            }
        )
    return rows


# {
#   責務: [known_differences: Godotで再現できないPython表記の差を、Python側の値と分けて記録します]
#   処理: [1: 数値の文字表記の差（11.0、-0.0、1e16、配列）をPythonのstr()で記録します; 2: 11.0の配置は11として配置した結果をGodotの期待値にします]
#   引数: []
#   戻り値: [dict]: textとformationの二つの一覧。各行はpython（Python参照）とgodot（Godotの期待値）を持つ
# }
def known_differences() -> dict:
    # Godotは11と11.0を区別できないため、11.0の入力では「11として扱った結果」をGodotの期待値にします。
    # 差が実在することは、Godot検査でも両方の値が異なることを確かめます。
    text_rows = [
        {
            "name": "float_integer_11",
            "input": 11.0,
            "python": str(11.0),
            "godot": "11",
            "reason": "Godotは11と11.0を同じ実数として読むため、整数値の実数は整数の表記になります",
        },
        {
            "name": "negative_zero",
            "input": -0.0,
            "python": str(-0.0),
            "godot": "0",
            "reason": "Godotの整数表記では負のゼロの符号が残りません",
        },
        {
            "name": "float_1e16",
            "input": 1e16,
            "python": str(1e16),
            "godot": "10000000000000000.0",
            "reason": "Python は1e16以上を指数表記にしますが、Godotの実数表記は指数表記にしません",
        },
        {
            "name": "list_value",
            "input": ["a"],
            "python": str(["a"]),
            "godot": '["a"]',
            "reason": "Pythonの配列表記と、Godotの配列表記は異なります",
        },
    ]
    full = base_team()["選手一覧"]
    # 実在するGKの配置Yを8へ移し、11を持つ選手を一人だけにして、11と11.0の解釈の差が結果に出るようにします。
    float_keeper = deepcopy(full)
    for item in float_keeper:
        if str(item.get("ポジションY")) == "11":
            item["ポジションY"] = 8
            item["ポジション"] = "DF"
    float_keeper[3]["ポジションY"] = 11.0
    float_keeper[3]["ポジション"] = "MF"
    integer_keeper = deepcopy(float_keeper)
    integer_keeper[3]["ポジションY"] = 11
    python_payload = {"選手一覧": deepcopy(float_keeper)}
    editor.apply_formation(python_payload, "4-4-2")
    godot_payload = {"選手一覧": deepcopy(integer_keeper)}
    editor.apply_formation(godot_payload, "4-4-2")
    formation_rows = [
        {
            "name": "float_keeper_y:4-4-2",
            "formation": "4-4-2",
            "input": roundtrip(float_keeper),
            "python_output": roundtrip(python_payload["選手一覧"]),
            "godot_output": roundtrip(godot_payload["選手一覧"]),
            "reason": "Pythonは配置Yの11.0を「11」と一致させないためGKを取り違え、Godotは11として扱います",
        },
    ]
    return {"text": text_rows, "formation": formation_rows}


# {
#   責務: [fixture_document: 全ケースをまとめた参照データを作ります]
#   処理: [1: 各検査領域のケースを作ります; 2: 文書の形式と件数を一箇所で組み立てます]
#   引数: []
#   戻り値: [dict]: normalize・uniform・role・formation・filename・folder・known_differencesの一覧
# }
def fixture_document() -> dict:
    # 検査の対象を一つの文書に集め、Godot側は件数の0と欠落を失敗として扱います。
    return {
        "normalize": [normalize_expected(name, value) for name, value in normalize_cases()],
        "uniform": uniform_cases(),
        "role": [{"y": y, "role": editor.role_for_position_y(y)} for y in ROLES_Y],
        "formation": formation_cases(),
        "filename": filename_cases(),
        "folder": folder_cases(),
        "known_differences": known_differences(),
    }


# {
#   責務: [write_fixture: 現在のPython参照からGodot検査用のfixtureを隔離フォルダへ書き、原本の不変を確かめます]
#   処理: [1: 契約の鮮度と公開チームを確認します; 2: 原本のハッシュを取ります; 3: fixtureを書き出し、原本のハッシュを照合します]
#   引数: []
#   戻り値: [tuple[Path, dict[str, str]]]: 書き出したfixtureのパスと原本のハッシュ
# }
def write_fixture() -> tuple[Path, dict[str, str]]:
    # 古い契約では検査を通さず、原本の保護は書き出しの前後で必ず照合します。
    if not check_contract():
        raise ValueError("Godot team editor contract is stale; regenerate explicitly with godot_team_editor_contract --write")
    paths = public_team_paths()
    if not paths:
        raise ValueError("No tracked public teams available for Godot team editor checks")
    before = file_fingerprints(paths)
    try:
        FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
        output = FIXTURE_ROOT / "oracle.json"
        output.write_text(json.dumps(fixture_document(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return output, before
    finally:
        assert_sources_unchanged(before)


__all__ = ("FIXTURE_ROOT", "fixture_document", "write_fixture")
