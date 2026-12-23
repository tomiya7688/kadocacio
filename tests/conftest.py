"""テスト共通の設定。利用者の実セーブ・設定をテストが読み書きしないよう保存先を一時フォルダへ向ける。"""

import shutil
from pathlib import Path

import pytest

from scripts.core import performance_settings
from scripts.league import league_manager
from scripts.team import team_editor_data

ROOT = Path(__file__).resolve().parents[1]
STATE_FILE_NAMES = ("leagues.json", "league_state.json", "performance_settings.json")
# 差し替える保存先の定数名。リーグ管理とチーム編集の両モジュールが同名の定数を持つ。
REDIRECTED_CONSTANT_NAMES = (
    "LEAGUES_PATH",
    "LEAGUE_STATE_PATH",
    "LEAGUE_SAVE_DIR",
    "LEAGUE_TEMPLATE_DIR",
)


# {
#   責務: [isolated_save_paths: 全テストの保存先をテストごとの一時フォルダとは別のpytest一時フォルダへ向け、リポジトリ直下の利用者データを守る]
#   処理: [1: tmp_path_factoryでテスト本体のtmp_pathとは別のisolated_saves一時フォルダを作る; 2: そこへリポジトリ直下の状態JSONの複製を置く; 3: リーグ・チーム編集モジュールの保存先定数を差し替える; 4: 設定の既定保存先を差し替える; 5: テスト終了後にすべて元へ戻す]
#   引数: [tmp_path_factory: セッション共通の一時フォルダ作成機能（テストのtmp_pathには何も作らない）; monkeypatch: 差し替えを元へ戻すpytest機能]
#   戻り値: [None: fixtureとして副作用だけを提供する]
#   副作用: [テスト中のモジュール定数と関数の既定引数が隔離先を指す。リポジトリ直下のファイルは読み取りのみ]
#   補足: [テストが自分で同名の定数を差し替えた場合は、そちらの値が優先される。隔離先はテストの tmp_path の外にあるため、tmp_path が空であることを検査するテストと衝突しない]
# }
@pytest.fixture(autouse=True)
def isolated_save_paths(tmp_path_factory, monkeypatch):
    isolated_root = tmp_path_factory.mktemp("isolated_saves")
    state_dir = isolated_root / "state"
    state_dir.mkdir(parents=True)
    for name in STATE_FILE_NAMES:
        source = ROOT / name
        if source.is_file():
            shutil.copy2(source, state_dir / name)

    targets = {
        "LEAGUES_PATH": state_dir / "leagues.json",
        "LEAGUE_STATE_PATH": state_dir / "league_state.json",
        "LEAGUE_SAVE_DIR": state_dir.parent / "league_save",
        "LEAGUE_TEMPLATE_DIR": state_dir.parent / "league_templates",
    }
    for module in (league_manager, team_editor_data):
        for name in REDIRECTED_CONSTANT_NAMES:
            if hasattr(module, name):
                monkeypatch.setattr(module, name, targets[name])

    # 既定引数はモジュール読込時に束縛されるため、定数ではなく既定値そのものを差し替える。
    settings_path = state_dir / "performance_settings.json"
    for function in (
        performance_settings.load_performance_settings,
        performance_settings.save_performance_settings,
    ):
        monkeypatch.setattr(function, "__defaults__", (settings_path,))
    yield
