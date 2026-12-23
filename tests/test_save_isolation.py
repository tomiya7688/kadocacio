"""実際の Game() を進めても、リポジトリ直下の利用者セーブ・設定が変化しないことを確認する。"""

import hashlib
import os
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("KADOKA_DISABLE_GPU", "1")

from scripts.app.game_app import Game  # noqa: E402 環境変数の設定後に読み込む
from scripts.league import league_manager  # noqa: E402 環境変数の設定後に読み込む

ROOT = Path(__file__).resolve().parents[1]
GUARDED_JSON_NAMES = ("leagues.json", "league_state.json", "performance_settings.json")
GUARDED_DIR_NAMES = ("league_save", "user_data")


# {
#   責務: [_snapshot: 利用者データの置き場所の状態（有無・内容・更新時刻）を記録する]
#   処理: [1: ルート直下の状態JSONの内容ハッシュを集める; 2: 保存先ディレクトリの全ファイルのサイズと更新時刻を集める; 3: 存在しない場合も含めて辞書にする]
#   引数: [root: 検査するリポジトリのルート]
#   戻り値: [dict: 相対パスから状態への対応。存在しない項目はNone]
# }
def _snapshot(root: Path) -> dict:
    state = {}
    for name in GUARDED_JSON_NAMES:
        path = root / name
        state[name] = (
            hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None
        )
    for name in GUARDED_DIR_NAMES:
        directory = root / name
        if not directory.is_dir():
            state[name + "/"] = None
            continue
        for path in sorted(directory.rglob("*")):
            stat = path.stat()
            key = path.relative_to(root).as_posix()
            state[key] = (stat.st_size, stat.st_mtime_ns, path.is_dir())
    return state


# {
#   責務: [test_game_session_does_not_touch_repository_saves: 実Gameでセーブ・設定を操作しても保存先がテスト用に切り替わっていることを確認する]
#   処理: [1: 操作前の状態を記録; 2: Gameを作り設定変更・セーブ作成・保存を行う; 3: 保存先がリポジトリ外であることと状態の不変を検査]
#   引数: [tmp_path: pytest標準の一時フォルダ（未使用、保存先の隔離を示すため受け取る）]
#   戻り値: [None: assertの成否で判定する]
# }
def test_game_session_does_not_touch_repository_saves(tmp_path):
    before = _snapshot(ROOT)

    game = Game()
    game.set_cpu_limit(50)
    game.league_manager.create_new_save("回帰テスト")
    game.league_manager.save()

    assert (
        not Path(league_manager.LEAGUE_SAVE_DIR)
        .resolve()
        .is_relative_to(ROOT.resolve())
    )
    assert (
        not Path(league_manager.LEAGUE_STATE_PATH)
        .resolve()
        .is_relative_to(ROOT.resolve())
    )
    assert _snapshot(ROOT) == before


# {
#   責務: [test_shared_fixture_does_not_write_into_test_tmp_path: 共通fixtureがテスト自身のtmp_pathに何も作らないことを確認する]
#   処理: [1: fixture適用後のtmp_path直下を列挙する; 2: 空であることを検査する]
#   引数: [tmp_path: テスト専用の一時フォルダ（fixture適用後の状態を見る）]
#   戻り値: [None: assertの成否で判定する]
# }
def test_shared_fixture_does_not_write_into_test_tmp_path(tmp_path):
    assert list(tmp_path.iterdir()) == []
