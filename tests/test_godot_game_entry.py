"""Godot版の通常入口（run_game.bat）の契約を、Windowsを使わずに確かめる試験です。"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUN_GAME = ROOT / "run_game.bat"
RUN_GAME_PYTHON = ROOT / "run_game_python.bat"
START_SCRIPT = ROOT / "scripts" / "tools" / "start_godot_game.ps1"
BOOTSTRAP_WORKFLOW = ROOT / ".github" / "workflows" / "godot-bootstrap.yml"
SMOKE_WORKFLOW = ROOT / ".github" / "workflows" / "windows-smoke.yml"
GITIGNORE = ROOT / ".gitignore"


# {
#   責務: [_read_text: 対象ファイルをUTF-8の文字列として読みます]
#   処理: [1: UTF-8で読む]
#   引数: [path: 読むファイル]
#   戻り値: [str: ファイルの全文]
# }
def _read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


# {
#   責務: [test_run_game_starts_godot_entry: run_game.bat がGodot版の起動スクリプトを呼び、Pythonの本体を呼ばないことを確かめます]
#   処理: [1: run_game.bat を読む; 2: start_godot_game.ps1 の呼び出しがあるか調べる; 3: main.py を呼んでいないか調べる]
#   引数: []
#   戻り値: [None: 契約を満たさない時は試験が失敗します]
# }
def test_run_game_starts_godot_entry() -> None:
    text = _read_text(RUN_GAME)
    assert "scripts\\tools\\start_godot_game.ps1" in text
    assert "main.py" not in text


# {
#   責務: [test_run_game_python_keeps_python_entry: run_game_python.bat が旧Python版の main.py を起動することを確かめます]
#   処理: [1: run_game_python.bat を読む; 2: main.py の起動があるか調べる]
#   引数: []
#   戻り値: [None: 契約を満たさない時は試験が失敗します]
# }
def test_run_game_python_keeps_python_entry() -> None:
    text = _read_text(RUN_GAME_PYTHON)
    assert "main.py" in text


# {
#   責務: [test_batch_entries_are_ascii_only: 両方の入口batファイルが ASCII 文字だけで書かれていることを確かめます]
#   処理: [1: 両ファイルをバイト列で読む; 2: ASCIIとして復号できるか調べる]
#   引数: []
#   戻り値: [None: 非ASCIIの文字があると試験が失敗します]
# }
def test_batch_entries_are_ascii_only() -> None:
    for path in (RUN_GAME, RUN_GAME_PYTHON):
        path.read_bytes().decode("ascii")


# {
#   責務: [test_start_script_has_utf8_bom: 起動スクリプトがUTF-8 BOM付きであることを確かめます]
#   処理: [1: 先頭3バイトを読む; 2: EF BB BF と一致するか調べる]
#   引数: []
#   戻り値: [None: BOMが無いと試験が失敗します]
#   補足: [BOMが無いとWindows PowerShell 5.1が日本語を別の文字コードで読むため]
# }
def test_start_script_has_utf8_bom() -> None:
    assert START_SCRIPT.read_bytes()[:3] == b"\xef\xbb\xbf"


# {
#   責務: [test_start_script_hash_matches_bootstrap_workflow: 起動スクリプトのSHA-256がワークフローのWindows用の値と一致することを確かめます]
#   処理: [1: godot-bootstrap.yml のWindows行のsha256を読む; 2: 起動スクリプトの定数を読む; 3: 両方を比べる]
#   引数: []
#   戻り値: [None: 値が違う、または読めない時は試験が失敗します]
# }
def test_start_script_hash_matches_bootstrap_workflow() -> None:
    workflow = _read_text(BOOTSTRAP_WORKFLOW)
    workflow_match = re.search(
        r"os: windows-latest\s+archive: [^\n]+\s+binary: [^\n]+\s+sha256: ([0-9a-f]{64})",
        workflow,
    )
    assert workflow_match is not None
    script_match = re.search(
        r"\$GodotWindowsZipSha256\s*=\s*'([0-9a-f]{64})'",
        _read_text(START_SCRIPT),
    )
    assert script_match is not None
    assert script_match.group(1) == workflow_match.group(1)


# {
#   責務: [test_gitignore_excludes_pinned_engine_folder: 取得したGodotのフォルダが版管理から除外されていることを確かめます]
#   処理: [1: .gitignore の行を読む; 2: .godot-engine/ の行があるか調べる]
#   引数: []
#   戻り値: [None: 行が無いと試験が失敗します]
# }
def test_gitignore_excludes_pinned_engine_folder() -> None:
    lines = [line.strip() for line in _read_text(GITIGNORE).splitlines()]
    assert ".godot-engine/" in lines


# {
#   責務: [test_windows_smoke_runs_game_entry_check: Windows用のスモークが run_game.bat -Check を実行し、対象パスに起動スクリプトを含むことを確かめます]
#   処理: [1: windows-smoke.yml を読む; 2: shell: cmd の直後に run_game.bat -Check があるか調べる; 3: push と pull_request の両方の paths に起動スクリプトと版番号ファイルがあるか調べる]
#   引数: []
#   戻り値: [None: 契約を満たさない時は試験が失敗します]
# }
def test_windows_smoke_runs_game_entry_check() -> None:
    text = _read_text(SMOKE_WORKFLOW)
    assert re.search(r"shell: cmd\s*\n\s*run: run_game\.bat -Check", text) is not None
    assert text.count('"scripts/tools/start_godot_game.ps1"') == 2
    assert text.count('"godot/engine_version.txt"') == 2


# {
#   責務: [test_run_game_success_exits_before_pause: 終了コード0の分岐が pause より前に exit /b 0 で抜けることを確かめます]
#   処理: [1: run_game.bat を行ごとに読む; 2: 終了コード0で抜ける行の位置を探す; 3: 最初の pause の位置より前にあるか調べる]
#   引数: []
#   戻り値: [None: 抜ける行が pause より後、または無い時は試験が失敗します]
#   補足: [成功時に pause で止まると、ダブルクリックの起動が終わらないため]
# }
def test_run_game_success_exits_before_pause() -> None:
    lines = [line.strip() for line in _read_text(RUN_GAME).splitlines()]
    exit_index = lines.index('if "%GAME_EXIT%"=="0" exit /b 0')
    pause_indexes = [index for index, line in enumerate(lines) if line.startswith("if") and line.endswith("pause")]
    assert pause_indexes, "pause の行が無い"
    assert exit_index < pause_indexes[0]


# {
#   責務: [test_start_lock_wraps_resolve_through_import: 起動の排他が取得と取り込みを囲み、ゲーム起動の前に解放されることを確かめます]
#   処理: [1: 起動スクリプトを読む; 2: 排他の取得、Resolve、取り込み、finally の解放、ゲーム起動の出現順を調べる; 3: 排他が共有なしの OpenOrCreate で開かれることを調べる]
#   引数: []
#   戻り値: [None: 順序が違う、または開き方が違う時は試験が失敗します]
#   補足: [ゲーム本体の実行中に排他を握らないことを、解放がゲーム起動より前にあることで確かめます]
# }
def test_start_lock_wraps_resolve_through_import() -> None:
    text = _read_text(START_SCRIPT)
    assert "[System.IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')" in text
    enter = text.index("$lock = Enter-GodotStartLock -ProjectRoot $root")
    resolve = text.index("$engine = Resolve-GodotEngine -ProjectRoot $root -Version $version")
    imported = text.index("Invoke-GodotImportIfNeeded -Engine $engine -ProjectRoot $root")
    release = text.index("Exit-GodotStartLock -Lock $lock")
    assert text.index("finally", imported) < release
    launch = text.index("& $engine --path $godotDir")
    assert enter < resolve < imported < release < launch
