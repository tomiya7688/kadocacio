"""チームファイル操作のPython参照結果をGodot検査用のfixtureとして書き出します。実在のチーム・連盟の原本には触れません。"""

from __future__ import annotations

import copy
import json
import shutil
import tempfile
from pathlib import Path
from unittest import mock

from scripts.core.paths import LEAGUE_STATE_PATH, LEAGUES_PATH, USER_LOG_DIR
from scripts.team import team_editor_data as editor
from scripts.team import team_identity
from scripts.tools.godot_team_oracle import assert_sources_unchanged, file_fingerprints, public_team_paths


FIXTURE_ROOT = USER_LOG_DIR / "godot" / "team_file"
ID_TEMPLATE = "team:00000000-0000-4000-8000-{:012d}"
TEAM_ID_A = "team:11111111-1111-4111-8111-111111111111"
TEAM_ID_B = "team:22222222-2222-4222-8222-222222222222"
OUTSIDE = "teamsフォルダ外は操作できません"
OUTSIDE_SAVE = "teamsフォルダ外へは保存できません"
OUTSIDE_LIST = "teamsフォルダ外は表示できません"
NOT_JSON = "JSONファイルだけを操作できます"
FOLDER_DOTS = "フォルダ名に . や .. は使用できません"
BAD_ID = "チームIDは team: で始まる英数字IDにしてください"


# {
#   責務: [team: チームの最小限の辞書を作ります]
#   処理: [1: チーム情報に名前と戦術などの基本値を入れます; 2: 追加の項目を上書きします]
#   引数: [name: チーム名; extra: 追加または上書きする項目]
#   戻り値: [dict: 新しいチーム辞書]
# }
def team(name: str, **extra: object) -> dict:
    # 試験の入力は保存形式の値だけにし、正規化の差を持ち込まないようにします。
    info: dict = {"チーム名": name, "戦術": "バランス", "ゾーン手前": "3", "ゾーン奥": "7"}
    info.update(extra)
    return {"チーム情報": info, "選手一覧": []}


# {
#   責務: [text_of: チームを Python の保存と同じ書式の文字列にします]
#   処理: [1: indent=2 と ensure_ascii=False で書き、末尾に改行を付けます]
#   引数: [payload: 書き出す辞書]
#   戻り値: [str: 保存ファイルの内容]
# }
def text_of(payload: dict) -> str:
    # Python の保存処理と同じ書式にし、比べる文字列を一致させます。
    return json.dumps(payload, ensure_ascii=False, indent=2) + "\n"


# {
#   責務: [godot_text_of: 整数値の実数を整数として書いた場合の期待文字列を作ります]
#   処理: [1: 整数値の実数を整数へ変換して再帰的に複製します; 2: 同じ書式で書きます]
#   引数: [value: 書き出す値]
#   戻り値: [str: Godot側の期待する保存内容]
# }
def godot_text_of(value: object) -> str:
    # 第一段の方針（11と11.0を同じ整数表記にする）を、期待値の側で明示します。
    def convert(item: object) -> object:
        if isinstance(item, float) and item.is_integer():
            return int(item)
        if isinstance(item, dict):
            return {key: convert(child) for key, child in item.items()}
        if isinstance(item, list):
            return [convert(child) for child in item]
        return item

    return text_of(convert(value))


# {
#   責務: [scenarios: 保存・改名・移動・削除・一覧・失敗時の操作の試験ケースを定義します]
#   処理: [1: 各ケースに初期ファイル・操作列・期待される形を並べます]
#   引数: []
#   戻り値: [list[dict]: ケースの一覧]
# }
def scenarios() -> list[dict]:
    # 操作の順番と初期状態を明示し、同じ入力をPythonとGodotへ同じ順で与えます。
    base_team = team("A", チーム紹介="改行\nと\t区切り/日本語")
    return [
        {
            "name": "new_team_basic",
            "seed": {},
            "ids": [1],
            "steps": [
                {"op": "save", "payload": team("東京FC/本拠", 背番号=10, チーム紹介="改行\nと\t区切り/日本語")},
            ],
        },
        {
            "name": "rename_updates_references",
            "seed": {
                "teams/旧名.json": text_of(team("旧名")),
                "leagues.json": text_of({"所属": ["json:旧名.json", "keep"], "件数": 3}),
            },
            "ids": [1],
            "steps": [
                {"op": "save", "payload": team("新名"), "source": "旧名.json"},
            ],
        },
        {
            "name": "resave_keeps_identity_and_adds_alias",
            "seed": {
                "teams/A.json": text_of({**team("A"), "チームID": TEAM_ID_A, "チームID別名": ["json:old.json"]}),
            },
            "ids": [],
            "steps": [
                {
                    "op": "save",
                    "payload": {**team("A"), "チームID": TEAM_ID_A, "チームID別名": ["json:old.json"]},
                    "source": "A.json",
                },
            ],
        },
        {
            "name": "duplicate_names_are_numbered",
            "seed": {"teams/A.json": text_of(base_team)},
            "ids": [1, 2],
            "steps": [
                {"op": "save", "payload": team("A")},
                {"op": "save", "payload": team("A")},
            ],
        },
        {
            "name": "move_to_folder",
            "seed": {"teams/A.json": text_of(base_team)},
            "ids": [1],
            "steps": [
                {"op": "save", "payload": team("A"), "source": "A.json", "folder": "sub/区分"},
            ],
        },
        {
            "name": "rename_avoids_overwrite",
            "seed": {"teams/A.json": text_of(team("A")), "teams/B.json": text_of(team("B"))},
            "ids": [1],
            "steps": [
                {"op": "save", "payload": team("B"), "source": "A.json"},
            ],
        },
        {
            "name": "case_only_rename",
            "seed": {"teams/Foo.json": text_of(team("Foo"))},
            "ids": [1],
            "steps": [
                {"op": "save", "payload": team("foo"), "source": "Foo.json"},
            ],
        },
        {
            "name": "rejects_outside_and_bad_names",
            "seed": {"teams/A.json": text_of(team("A"))},
            "ids": [1, 2, 3],
            "steps": [
                {"op": "save", "payload": team("X"), "source": "../evil.json"},
                {"op": "save", "payload": team("X"), "source": "../teams2/x.json"},
                {"op": "save", "payload": team("X"), "source": "sub.txt"},
                {"op": "save", "payload": team("X"), "folder": "../x"},
                {"op": "save", "payload": team("X"), "folder": "a/../b"},
                {"op": "save", "payload": team("X"), "folder": "a/./b"},
                {"op": "save", "payload": {**team("X"), "チームID": "bad id"}},
            ],
        },
        {
            "name": "delete_and_missing",
            "seed": {
                "teams/A.json": text_of(team("A")),
                "teams/B.json": text_of(team("B")),
                "teams/Dir.json/": "",
            },
            "ids": [],
            "steps": [
                {"op": "delete", "path": "A.json"},
                {"op": "delete", "path": "../x.json"},
                {"op": "delete", "path": "missing.json"},
                {"op": "delete", "path": "Dir.json"},
            ],
        },
        {
            "name": "scan_folders",
            "seed": {
                "teams/b.json": text_of(team("B")),
                "teams/A.json": text_of(team("A")),
                "teams/bad.json": "[1, 2]\n",
                "teams/note.txt": "x",
                "teams/sub/c.json": text_of(team("C")),
            },
            "ids": [],
            "steps": [
                {"op": "scan", "folder": ""},
                {"op": "scan", "folder": "sub"},
                {"op": "scan", "folder": "../x"},
                {"op": "scan", "folder": "missing"},
            ],
        },
        {
            "name": "save_missing_or_folder_source",
            "seed": {"teams/Dir.json/": ""},
            "ids": [1, 2],
            "steps": [
                {"op": "save", "payload": team("X"), "source": "missing.json"},
                {"op": "save", "payload": team("Y"), "source": "Dir.json"},
            ],
        },
        {
            "name": "hidden_file_is_listed",
            "seed": {
                "teams/.Hidden.json": text_of(team("H")),
                "teams/B.json": text_of(team("B")),
            },
            "ids": [],
            "steps": [
                {"op": "scan", "folder": ""},
            ],
        },
        {
            "name": "hidden_folder_is_scanned",
            "seed": {"teams/.archive/Arc.json": text_of(team("Arc"))},
            "ids": [],
            "steps": [
                {"op": "scan", "folder": ".archive"},
                {"op": "scan", "folder": ""},
            ],
        },
        {
            "name": "folder_name_collision_is_numbered",
            "seed": {"teams/A.json/": ""},
            "ids": [1],
            "steps": [
                {"op": "save", "payload": team("A")},
            ],
        },
        {
            "name": "float_integer_is_known_difference",
            "seed": {},
            "ids": [1],
            "steps": [
                {"op": "save", "payload": team("F", テスト数=11.0)},
            ],
        },
    ]


# {
#   責務: [known_godot_outcomes: Pythonと意図的に違うGodotの結果を、理由付きで定義します]
#   処理: [1: 整数値の実数は整数表記で書く結果を期待値にします]
#   引数: []
#   戻り値: [list[dict]: 名前・理由・Godot側の最終ファイルの一覧]
# }
def known_godot_outcomes() -> list[dict]:
    # Python側で観測した値と、Godot側の期待値を並べて残します。
    float_payload = {**team("F", テスト数=11.0), "チームID": ID_TEMPLATE.format(1)}
    return [
        {
            "name": "float_integer_is_known_difference",
            "reason": "Godotは11と11.0を区別できないため、整数値の実数は整数表記で書きます（第一段の方針）",
            "godot_files": {"teams/F.json": godot_text_of(float_payload)},
            "godot_dirs": ["teams"],
        },
        {
            "name": "save_missing_or_folder_source",
            "reason": "Pythonは新しいファイルを書いてから元の削除で失敗します。Godotは元がファイルとして無いことを書く前に確かめて失敗するため、新しいファイルを残しません（第二段）",
            "godot_files": {},
            "godot_dirs": ["teams", "teams/Dir.json"],
        },
    ]


# {
#   責務: [tree: 作業フォルダの中のファイルとフォルダを、相対パスの形で一覧にします]
#   処理: [1: すべてのファイルを読み、UTF-8の文字列にします; 2: フォルダを相対パスで並べます]
#   引数: [base: 作業フォルダ]
#   戻り値: [tuple[dict[str, str], list[str]]]: ファイルの内容とフォルダの一覧
# }
def tree(base: Path) -> tuple[dict[str, str], list[str]]:
    # 文字列の比較で、キーの順・日本語のエスケープ・改行まで照合できるようにします。
    files: dict[str, str] = {}
    dirs: list[str] = []
    for path in sorted(base.rglob("*")):
        relative = path.relative_to(base).as_posix()
        if path.is_dir():
            dirs.append(relative)
        else:
            files[relative] = path.read_bytes().decode("utf-8")
    return files, dirs


# {
#   責務: [inside: パスが作業フォルダの中にあるかを確かめます]
#   処理: [1: 解決したパスと作業フォルダを比べます]
#   引数: [path: 確かめるパス; base: 作業フォルダ]
#   戻り値: [bool: 中にあればTrue]
# }
def inside(path: Path, base: Path) -> bool:
    # 差し替えが作業フォルダの外へ出ないことを、実行前に確かめるために使います。
    try:
        path.resolve().relative_to(base.resolve())
        return True
    except ValueError:
        return False


# {
#   責務: [run_scenario: 一つのケースをPythonの実処理で一時フォルダの中だけに対して実行します]
#   処理: [1: 初期ファイルを作ります; 2: 保存先・連盟ファイル・ID生成を一時フォルダへ差し替えます; 3: 操作列を順に実行し結果を記録します; 4: 最終的な一覧を返します]
#   引数: [case: 試験ケース; work: 一時フォルダの親]
#   戻り値: [dict]: steps（各操作の結果）・files（最終ファイル）・dirs（最終フォルダ）
# }
def run_scenario(case: dict, work: Path) -> dict:
    # 差し替えの全部を先に確かめてから操作し、実在の原本へ書かないようにします。
    base = work / case["name"]
    base.mkdir(parents=True)
    for relative, text in case["seed"].items():
        target = base / relative
        if relative.endswith("/"):
            target.mkdir(parents=True, exist_ok=True)
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(text.encode("utf-8"))
    teams = base / "teams"
    teams.mkdir(exist_ok=True)
    paths = {
        "TEAMS_DIR": teams,
        "LEAGUES_PATH": base / "leagues.json",
        "LEAGUE_STATE_PATH": base / "league_state.json",
        "LEAGUE_TEMPLATE_DIR": base / "league_templates",
        "LEAGUE_SAVE_DIR": base / "league_save",
    }
    for value in paths.values():
        assert inside(value, base), value
    counter = iter(case["ids"])
    steps: list[dict] = []
    with (
        mock.patch.multiple(editor, **paths),
        mock.patch.object(team_identity, "new_team_id", side_effect=lambda: ID_TEMPLATE.format(next(counter))),
    ):
        for step in case["steps"]:
            steps.append(run_step(step, teams))
    files, dirs = tree(base)
    return {"steps": steps, "files": files, "dirs": dirs}


# {
#   責務: [run_step: 一つの操作をPython参照の関数で行い、結果を比べられる形にします]
#   処理: [1: 保存・削除・一覧のどれかを呼びます; 2: 値の不正はerror、OSの失敗はioとして記録します]
#   引数: [step: 操作の内容; teams: チームフォルダ]
#   戻り値: [dict]: 操作の結果
# }
def run_step(step: dict, teams: Path) -> dict:
    # 例外の種類をそのまま記録し、Godot側が同じ種類の失敗を返すかを照合できるようにします。
    try:
        if step["op"] == "save":
            payload = copy.deepcopy(step["payload"])
            source = teams / step["source"] if step.get("source") else None
            saved = editor.save_editor_payload(payload, source, step.get("folder"))
            return {"ok": True, "path": saved.relative_to(teams.resolve()).as_posix(), "id": payload.get("チームID", "")}
        if step["op"] == "delete":
            editor.delete_team_file(teams / step["path"])
            return {"ok": True}
        folders, entries = editor.scan_team_directory(step["folder"])
        return {
            "ok": True,
            "folders": [folder.name for folder in folders],
            "entries": [
                {
                    "path": path.relative_to(teams.resolve()).as_posix(),
                    "payload": payload,
                    "issues": [{"path": issue.path, "message": issue.message, "fixable": issue.fixable} for issue in issues],
                }
                for path, payload, issues in entries
            ],
        }
    except ValueError as error:
        return {"ok": False, "error": str(error)}
    except OSError:
        return {"ok": False, "io": True}


# {
#   責務: [fixture_document: 全ケースのPython結果と既知の差をまとめた参照データを作ります]
#   処理: [1: 一時フォルダの親を用意します; 2: 各ケースを実行します; 3: 既知の差を並べて作業フォルダを消します]
#   引数: []
#   戻り値: [dict]: cases・known_differencesを持つ参照データ
# }
def fixture_document() -> dict:
    # 作業フォルダは実行の終わりに必ず消し、Python側の残骸を次回の照合へ混ぜません。
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="team_file_", dir=FIXTURE_ROOT))
    try:
        definitions = scenarios()
        results = {case["name"]: run_scenario(case, work) for case in definitions}
        return {
            "cases": [
                {
                    "name": case["name"],
                    "seed": case["seed"],
                    "ids": case["ids"],
                    "operations": case["steps"],
                    **results[case["name"]],
                }
                for case in definitions
            ],
            "known_differences": known_godot_outcomes(),
        }
    finally:
        shutil.rmtree(work, ignore_errors=True)


# {
#   責務: [write_fixture: 参照データを隔離フォルダへ書き、原本の不変を書き出しの前後で確かめます]
#   処理: [1: 原本のハッシュを取ります; 2: 参照データを作って書き出します; 3: 原本のハッシュを照合します]
#   引数: []
#   戻り値: [tuple[Path, dict[str, str]]]: 書き出したfixtureのパスと原本のハッシュ
# }
def write_fixture() -> tuple[Path, dict[str, str]]:
    # 原本の保護は、実処理が走る前後で必ず照合します。
    guarded = [*public_team_paths(), LEAGUES_PATH, LEAGUE_STATE_PATH]
    guarded = [path for path in guarded if path.exists()]
    before = file_fingerprints(guarded)
    try:
        FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
        output = FIXTURE_ROOT / "team_files.json"
        output.write_text(json.dumps(fixture_document(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return output, before
    finally:
        assert_sources_unchanged(before)


__all__ = ("FIXTURE_ROOT", "fixture_document", "scenarios", "write_fixture")
