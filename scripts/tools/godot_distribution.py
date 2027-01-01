"""Godot配布版の取得・書き出し・配置・検査・zip作成・自己検査を行う開発者用の道具です。"""

from __future__ import annotations

import argparse
import fnmatch
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from collections.abc import Sequence
from pathlib import Path

from scripts.core.paths import PROJECT_ROOT
from scripts.tools.cli_render import configure_console_streams
from scripts.tools.godot_runner import resolve_engine, validate_engine

GODOT_PROJECT = PROJECT_ROOT / "godot"
RELEASE_BASE = "https://github.com/godotengine/godot/releases/download"
# 公式のSHA512-SUMS.txtに載る export_templates.tpz の値です（版を上げる時はこの値も更新します）。
TEMPLATE_SHA512 = "ca4d71c4d7b81dfc15d1a98baa07534aa95b03fdda78a0075b06672e1648d2e5f40980c9adc28d23e1b92e732ee7bf3461997aa804af74ec2fcd7a93ccb84079"
# tpzから取り出すファイルと、取り出した後のSHA-256です（tpz内のCRCとは別に固定します）。
TEMPLATE_MEMBERS = {
    "version.txt": "38885c88f75abbc797a1db7559719800279a00cfb9fa8b2e2868a7f6f84bad2e",
    "linux_release.x86_64": "d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63",
    "windows_release_x86_64.exe": "d34d36f3be1a6c49c56525ae86469b92e4f417ddf0b43cf00dd80c385c4b0562",
}
TARGETS = {
    "windows": {"preset": "Windows Desktop", "exe": "Kadocacio.exe", "template": "windows_release_x86_64.exe"},
    "linux": {"preset": "Linux (CI smoke)", "exe": "Kadocacio.x86_64", "template": "linux_release.x86_64"},
}
SMOKE_FLAG = "--kadocalcio-smoke"
SMOKE_RESULT = Path("user_data/logs/distribution_smoke.json")
# EXEの隣に書けない扱いで起動する検査専用の指定です（自己検査の指定と一緒の時だけ効きます）。
DENY_WRITE_FLAG = "--kadocalcio-smoke-unwritable"
# 書けない場所の検査で、必ず通っているべき保存の検査の名前です。
SAVE_CHECKS = ("team_save", "league", "uniform_save")
SKIP_UNWRITABLE_NOTE = "SKIP: 書けない場所の検査は、Windowsでは利用者データの場所を一時フォルダへ分けられないため行いません（CIのWindowsの手順で行います）"
# 配布物の直下に同梱するのは、リポジトリのteams・assets（フォルダ）とleagues.json（ファイル）だけです。
BUNDLED_DIRS = ("teams", "assets")
BUNDLED_FILES = ("leagues.json",)
# 公開してはいけない名前です。チームの非公開フォルダ、利用者データ、生成物、ログ、キャッシュ、秘密を含みます。
EXCLUDED_TEAM_DIRS = ("カルチョビット",)
FORBIDDEN_DIRS = ("user_data", "league_save", "カルチョビット", ".godot", ".git", "__pycache__", "logs", "cache")
FORBIDDEN_FILES = (
    "*.log",
    ".env",
    ".env.*",
    "*.key",
    "*.pem",
    "*.p12",
    "*.pfx",
    "credentials*",
    "export.cfg",
    "export_credentials.cfg",
    "*.bak",
    "*.import",
)
DOWNLOAD_TIMEOUT = 120.0
EXPORT_TIMEOUT = 600.0
SMOKE_TIMEOUT = 300.0
CHUNK = 1 << 20
# 利用者が相対パスで渡せる引数の名前です（Godotは --path の下を基準に読むため、絶対パスへ直します）。
PATH_ARGUMENTS = ("out", "cache", "folder")


# {
#   責務: [engine_version: 編集用と同じ固定のGodot版を、engine_version.txt から読みます]
#   処理: [1: godot/engine_version.txt を読む; 2: 前後の空白を除く]
#   引数: []
#   戻り値: [str: 版の番号（例 4.7.2）]
# }
def engine_version() -> str:
    return (GODOT_PROJECT / "engine_version.txt").read_text(encoding="utf-8").strip()


# {
#   責務: [app_version: 配布物の版番号を、doc/versions.md の最新の版（一番上の実際の版）から読みます]
#   処理: [1: 版の記録を上から読む; 2: 「ver 数字.数字.数字」の最初の行の番号を返す]
#   引数: []
#   戻り値: [str: 版番号（例 0.7.147）]
# }
def app_version() -> str:
    text = (PROJECT_ROOT / "doc" / "versions.md").read_text(encoding="utf-8")
    match = re.search(r"(?m)^ver (\d+\.\d+\.\d+)$", text)
    if match is None:
        raise ValueError("doc/versions.md に版の記録がありません")
    return match.group(1)


PRESETS_PATH = GODOT_PROJECT / "export_presets.cfg"
VERSION_LINE = re.compile(r'^(application/(?:file|product)_version)="([^"]*)"$', re.MULTILINE)


# {
#   責務: [check_preset_version: 書き出しの設定の版が、doc/versions.md の最新の版と一致するかを確かめます]
#   処理: [1: 版の行（file_version と product_version）を集める; 2: 二行が末尾 .0 付きの版と一致するかを調べる; 3: 違えば直す方法を添えて例外にする]
#   引数: [text: export_presets.cfg の中身; version: doc/versions.md の最新の版（例 0.7.148）]
#   戻り値: [None: 一致すれば何もしません]
#   エラー: [ValueError: 版の行が二つ無い、または一致しない時。sync-version で直せる旨を含みます]
# }
def check_preset_version(text: str, version: str) -> None:
    values = [match.group(2) for match in VERSION_LINE.finditer(text)]
    expected = f"{version}.0"
    if len(values) != 2 or any(value != expected for value in values):
        found = ", ".join(values) or "なし"
        raise ValueError(
            f"export_presets.cfg の版（{found}）が doc/versions.md の最新の版 {version} と違います。"
            "python -m scripts.tools.godot_distribution sync-version で合わせてください"
        )


# {
#   責務: [sync_version_text: 書き出しの設定の版の行を、最新の版（末尾 .0 付き）へ書き換えた文字列を返します]
#   処理: [1: file_version と product_version の行を探す; 2: 値を最新の版の .0 付きへ置き換える]
#   引数: [text: export_presets.cfg の中身; version: doc/versions.md の最新の版]
#   戻り値: [str: 書き換え後の中身（既に合っていれば同じ内容）]
# }
def sync_version_text(text: str, version: str) -> str:
    return VERSION_LINE.sub(lambda match: f'{match.group(1)}="{version}.0"', text)


# {
#   責務: [sync_version_main: export_presets.cfg の版を doc/versions.md の最新の版へ合わせます]
#   処理: [1: 最新の版を読む; 2: 設定の版を書き換える; 3: 変わった時だけ書き込み、結果を表示する]
#   引数: [args: 解析済みの引数（sync-version は引数なし）]
#   戻り値: [int: 常に0]
#   副作用: [変わった時だけ export_presets.cfg を書き換えます]
# }
def sync_version_main(args: argparse.Namespace) -> int:
    version = app_version()
    text = PRESETS_PATH.read_text(encoding="utf-8")
    updated = sync_version_text(text, version)
    if updated == text:
        print(f"export_presets.cfg は既に {version}.0 です")
    else:
        PRESETS_PATH.write_text(updated, encoding="utf-8")
        print(f"export_presets.cfg を {version}.0 に合わせました")
    return 0


# {
#   責務: [template_install_dir: テンプレートを置くフォルダと、Godotへ渡す環境変数を返します]
#   処理: [1: Windowsは利用者のAPPDATAの下（Godotが標準で見る場所）を使う; 2: それ以外は取得用のフォルダの下に作り、XDG_DATA_HOMEで見せる]
#   引数: [cache: 取得と作業に使うフォルダ; version: Godot版; windows: Windowsの配置に従うか（既定は実行環境）]
#   戻り値: [tuple[Path, dict[str, str]]: テンプレートのフォルダと、追加する環境変数]
# }
def template_install_dir(cache: Path, version: str, windows: bool = os.name == "nt") -> tuple[Path, dict[str, str]]:
    name = f"{version}.stable"
    if windows:
        return Path(os.environ["APPDATA"]) / "Godot" / "export_templates" / name, {}
    data_home = cache / "xdg"
    return data_home / "godot" / "export_templates" / name, {"XDG_DATA_HOME": str(data_home)}


# {
#   責務: [sha512_file: ファイルのSHA-512を16進で返します]
#   処理: [1: 一定の大きさずつ読み込みながらハッシュを更新する]
#   引数: [path: 対象のファイル]
#   戻り値: [str: 小文字の16進数]
# }
def sha512_file(path: Path) -> str:
    digest = hashlib.sha512()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(CHUNK), b""):
            digest.update(chunk)
    return digest.hexdigest()


# {
#   責務: [sha256_bytes: バイト列のSHA-256を16進で返します]
#   処理: [1: ハッシュを計算する]
#   引数: [data: 対象のバイト列]
#   戻り値: [str: 小文字の16進数]
# }
def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# {
#   責務: [download: 公式の配布元からファイルを取得します（TLS検証は既定のまま）]
#   処理: [1: HTTPSで開く（検証を無効にしない）; 2: 一定の大きさずつ一時ファイルへ書く; 3: 完了後に正式な名前へ置き換える]
#   引数: [url: 取得先のHTTPSのURL; destination: 保存先のパス]
#   戻り値: [None: 保存先へファイルを作ります]
#   副作用: [ネットワーク通信と一時ファイルの作成を行います]
# }
def download(url: str, destination: Path) -> None:
    if not url.startswith("https://"):
        raise ValueError(f"HTTPS以外の取得先は使いません: {url}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_name(destination.name + ".part")
    with urllib.request.urlopen(url, timeout=DOWNLOAD_TIMEOUT) as response, partial.open("wb") as handle:
        for chunk in iter(lambda: response.read(CHUNK), b""):
            handle.write(chunk)
    partial.replace(destination)


# {
#   責務: [ensure_archive: 固定した版のテンプレートのtpzを、SHA-512が一致する状態で用意します]
#   処理: [1: 既にあって一致すれば使う; 2: 無い・不一致なら取得し直す; 3: 取得後も不一致なら失敗にする]
#   引数: [cache: 取得先のフォルダ; version: Godot版]
#   戻り値: [Path: 検証済みのtpzのパス]
#   副作用: [必要ならネットワークから取得し、cacheへ保存します]
# }
def ensure_archive(cache: Path, version: str) -> Path:
    name = f"Godot_v{version}-stable_export_templates.tpz"
    archive = cache / name
    if archive.is_file() and sha512_file(archive) == TEMPLATE_SHA512:
        return archive
    download(f"{RELEASE_BASE}/{version}-stable/{name}", archive)
    if sha512_file(archive) != TEMPLATE_SHA512:
        archive.unlink()
        raise ValueError("テンプレートのSHA-512が公式の値と一致しません")
    return archive


# {
#   責務: [install_templates: tpzから必要なファイルを取り出し、固定のSHA-256を確かめて書き出します]
#   処理: [1: tpz内の対象名を探す; 2: 読んだ内容のSHA-256を固定値と照合する; 3: 一致したらテンプレートのフォルダへ書く]
#   引数: [archive: 検証済みのtpz; destination: テンプレートのフォルダ; names: 取り出すファイル名]
#   戻り値: [None: ファイルを作ります]
# }
def install_templates(archive: Path, destination: Path, names: Sequence[str]) -> None:
    destination.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive) as bundle:
        for name in names:
            data = bundle.read(f"templates/{name}")
            if sha256_bytes(data) != TEMPLATE_MEMBERS[name]:
                raise ValueError(f"テンプレートのSHA-256が一致しません: {name}")
            (destination / name).write_bytes(data)


# {
#   責務: [prepare_templates: 対象の書き出しに必要なテンプレートを、利用者の場所へ揃えます]
#   処理: [1: 版とフォルダを決める; 2: tpzを用意して検証する; 3: 必要な名前だけ書き出す]
#   引数: [cache: 取得と作業のフォルダ; targets: 対象の名前の並び]
#   戻り値: [Path: テンプレートのフォルダ]
#   副作用: [取得と書き出しを行います]
# }
def prepare_templates(cache: Path, targets: Sequence[str]) -> tuple[Path, dict[str, str]]:
    version = engine_version()
    install_dir, env = template_install_dir(cache, version)
    names = ["version.txt", *(TARGETS[target]["template"] for target in targets)]
    archive = ensure_archive(cache, version)
    install_templates(archive, install_dir, names)
    return install_dir, env


# {
#   責務: [run_godot: Godotを指定の引数で実行し、失敗を例外にします]
#   処理: [1: 環境変数を足して実行する; 2: 終了コードが非0、またはエラー表示があれば失敗にする]
#   引数: [engine: 固定版の実行ファイル; args: 引数の並び; env: 追加する環境変数; timeout: 制限時間（秒）]
#   戻り値: [str: 標準出力と標準エラーを合わせた文字列]
# }
def run_godot(engine: Path, args: Sequence[str], env: dict[str, str], timeout: float) -> str:
    merged = {**os.environ, **env}
    result = subprocess.run(
        [str(engine), "--headless", *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=timeout,
        env=merged,
        check=False,
    )
    output = result.stdout + result.stderr
    if result.returncode or "ERROR:" in output:
        raise RuntimeError(f"Godotの実行に失敗しました（終了コード {result.returncode}）:\n{output[-2000:]}")
    return output


# {
#   責務: [export_build: 指定のプリセットでGodotの書き出しを行い、できたファイルの有無を確かめます]
#   処理: [1: 取り込みを行いキャッシュを作る; 2: 指定のプリセットで書き出す; 3: 実行ファイルができたか確かめる]
#   引数: [engine: 固定版の実行ファイル; preset: プリセット名; output: 書き出す実行ファイルのパス; env: 追加する環境変数]
#   戻り値: [None: 実行ファイルを作ります]
#   副作用: [godot/.godot の取り込みキャッシュを作り、書き出しを行います]
# }
def export_build(engine: Path, preset: str, output: Path, env: dict[str, str]) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    run_godot(engine, ["--path", str(GODOT_PROJECT), "--import"], env, EXPORT_TIMEOUT)
    run_godot(engine, ["--path", str(GODOT_PROJECT), "--export-release", preset, str(output)], env, EXPORT_TIMEOUT)
    if not output.is_file():
        raise RuntimeError(f"書き出しの実行ファイルができていません: {output}")


# {
#   責務: [is_excluded_team: チームフォルダの名前が、非公開の除外対象かを返します]
#   処理: [1: 除外名の一覧と照合する]
#   引数: [name: チームフォルダの名前]
#   戻り値: [bool: 除外なら真]
# }
def is_excluded_team(name: str) -> bool:
    return name in EXCLUDED_TEAM_DIRS


# {
#   責務: [copy_bundled: リポジトリの同梱データを、実行ファイルの隣へ複製します（非公開のチームは除きます）]
#   処理: [1: teams・assetsのフォルダを除外つきで複製する; 2: leagues.jsonを複製する; 3: 存在しない元があれば失敗にする]
#   引数: [repo: リポジトリの根; folder: 配布フォルダ]
#   戻り値: [list[str]: 配置した相対パスの一覧]
# }
def copy_bundled(repo: Path, folder: Path) -> list[str]:
    placed: list[str] = []
    for name in BUNDLED_DIRS:
        source = repo / name
        if not source.is_dir():
            raise FileNotFoundError(f"同梱データが見つかりません: {source}")
        shutil.copytree(source, folder / name, ignore=lambda _, names: [n for n in names if is_excluded_team(n)])
        placed.append(name + "/")
    for name in BUNDLED_FILES:
        source = repo / name
        if not source.is_file():
            raise FileNotFoundError(f"同梱データが見つかりません: {source}")
        shutil.copy2(source, folder / name)
        placed.append(name)
    return placed


# {
#   責務: [inspect_folder: 配布フォルダに公開してはいけない物や、必要な物の欠落が無いかを調べます]
#   処理: [1: 実行ファイルと同梱データの有無を確かめる; 2: 禁止したフォルダ名・ファイル名を全て探す; 3: 見つかった問題を文字列の一覧で返す]
#   引数: [folder: 配布フォルダ; exe_name: 実行ファイルの名前]
#   戻り値: [list[str]: 問題の説明。問題が無ければ空]
# }
def inspect_folder(folder: Path, exe_name: str) -> list[str]:
    problems: list[str] = []
    if not (folder / exe_name).is_file():
        problems.append(f"実行ファイルがありません: {exe_name}")
    for name in BUNDLED_DIRS:
        if not (folder / name).is_dir():
            problems.append(f"同梱フォルダがありません: {name}/")
    for name in BUNDLED_FILES:
        if not (folder / name).is_file():
            problems.append(f"同梱ファイルがありません: {name}")
    for path in sorted(folder.rglob("*")):
        relative = path.relative_to(folder).as_posix()
        if path.is_dir() and path.name in FORBIDDEN_DIRS:
            problems.append(f"公開してはいけないフォルダが含まれています: {relative}")
        elif path.is_file() and any(fnmatch.fnmatch(path.name, pattern) for pattern in FORBIDDEN_FILES):
            problems.append(f"公開してはいけないファイルが含まれています: {relative}")
    return problems


# {
#   責務: [make_zip: 配布フォルダを、利用者が展開して使える一つのzipにします]
#   処理: [1: 既存のzipを消す; 2: 配布フォルダの中身を Kadocacio/ の下に入れて書く]
#   引数: [folder: 配布フォルダ; archive: 作るzipのパス; root_name: zipの中の最上位フォルダ名]
#   戻り値: [Path: 作ったzipのパス]
#   副作用: [zipファイルを作ります]
# }
def make_zip(folder: Path, archive: Path, root_name: str) -> Path:
    if archive.exists():
        archive.unlink()
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
        for path in sorted(folder.rglob("*")):
            if path.is_file():
                bundle.write(path, (Path(root_name) / path.relative_to(folder)).as_posix())
    return archive


# {
#   責務: [folder_size: 配布フォルダの中身の合計バイト数を返します]
#   処理: [1: 通常ファイルのサイズを合計する]
#   引数: [folder: 配布フォルダ]
#   戻り値: [int: 合計バイト数]
# }
def folder_size(folder: Path) -> int:
    return sum(path.stat().st_size for path in folder.rglob("*") if path.is_file())


# {
#   責務: [build_target: 一つの対象の取得・書き出し・配置・検査・zip作成を順に行います]
#   処理: [1: テンプレートを用意する; 2: 書き出す; 3: 同梱データを置く; 4: 検査する; 5: zipを作る]
#   引数: [target: 対象名; engine: 固定版の実行ファイル; repo: リポジトリの根; out: 出力のフォルダ; cache: 取得のフォルダ]
#   戻り値: [list[str]: 検査の問題（空なら成功）]
# }
def build_target(target: str, engine: Path, repo: Path, out: Path, cache: Path) -> list[str]:
    spec = TARGETS[target]
    env = prepare_templates(cache, [target])[1]
    folder = out / f"Kadocacio-{target}"
    if folder.exists():
        shutil.rmtree(folder)
    folder.mkdir(parents=True)
    export_build(engine, spec["preset"], folder / spec["exe"], env)
    copy_bundled(repo, folder)
    problems = inspect_folder(folder, spec["exe"])
    if not problems:
        archive = make_zip(folder, out / f"Kadocacio-{app_version()}-{target}.zip", "Kadocacio")
        print(f"zip: {archive} ({archive.stat().st_size} bytes, folder {folder_size(folder)} bytes)")
    return problems


# {
#   責務: [plan_lines: dry-runで、これから行う手順と対象の場所を表示用の行にします（書込みも通信もしません）]
#   処理: [1: 版・対象・出力先を並べる; 2: 同梱と除外の規則を並べる]
#   引数: [targets: 対象名の並び; out: 出力のフォルダ; cache: 取得のフォルダ]
#   戻り値: [list[str]: 表示する行]
# }
def plan_lines(targets: Sequence[str], out: Path, cache: Path) -> list[str]:
    lines = [
        f"配布版: {app_version()}（Godot {engine_version()}）",
        f"取得: {RELEASE_BASE}/{engine_version()}-stable/ （SHA-512を固定値と照合）",
    ]
    lines.append(f"キャッシュ: {cache}")
    for target in targets:
        lines.append(f"対象 {target}: 書き出し {TARGETS[target]['preset']} → {out / ('Kadocacio-' + target)}")
    lines.append("同梱: " + ", ".join([*BUNDLED_DIRS, *BUNDLED_FILES]) + "（カルチョビットは除外）")
    return lines


# {
#   責務: [run_smoke_case: 配布フォルダを複製して実行ファイルを自己検査モードで起動し、結果のJSONを読みます]
#   処理: [1: 配布フォルダを指定の場所へ複製する; 2: 自己検査の引数で実行する（環境変数を渡せる）; 3: 結果のJSONで ok を確かめる]
#   引数: [source: 配布フォルダ; exe_name: 実行ファイル名; where: 実行ファイルを複製する先（一時フォルダの下）; env: 追加する環境変数（KADOCALCIO_DATA_ROOTを含む場合は、その下の user_data/logs を読む）]
#   戻り値: [list[str]: 問題の説明（空なら成功）]
# }
def run_smoke_case(source: Path, exe_name: str, where: Path, env: dict[str, str]) -> list[str]:
    copy = where / source.name
    shutil.copytree(source, copy)
    try:
        result = subprocess.run(
            [str(copy / exe_name), "--headless", "--", SMOKE_FLAG],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=SMOKE_TIMEOUT,
            cwd=str(copy),
            env={**os.environ, **env},
            check=False,
        )
        if result.returncode:
            return [f"自己検査の終了コードが {result.returncode} です（{where}）"]
        roots = [copy] if not env else [Path(env["KADOCALCIO_DATA_ROOT"])]
        report_path = roots[0] / SMOKE_RESULT
        if not report_path.is_file():
            return [f"自己検査の結果がありません: {report_path}"]
        report = json.loads(report_path.read_text(encoding="utf-8"))
        failed = [check["name"] for check in report["checks"] if not check["ok"]]
        return [f"自己検査で失敗: {', '.join(failed)}"] if failed or not report["ok"] else []
    finally:
        shutil.rmtree(copy, ignore_errors=True)


# {
#   責務: [snapshot_files: フォルダの中の全ての項目の相対パスを集めます（検査の前後で、EXEの隣に何も作られていないかを比べるためです）]
#   処理: [1: 再帰的に全項目を列挙する; 2: フォルダからの相対パス（/区切り）にする]
#   引数: [folder: 調べるフォルダ]
#   戻り値: [set[str]: 相対パスの集合]
# }
def snapshot_files(folder: Path) -> set[str]:
    return {path.relative_to(folder).as_posix() for path in folder.rglob("*")}


# {
#   責務: [find_user_report: 一時の利用者フォルダの中から、自己検査の結果のJSONを探します]
#   処理: [1: user_data/logs の下にある結果のファイルを再帰的に探す; 2: 最初に見つかったものを返す]
#   引数: [user_dir: 一時の利用者フォルダ]
#   戻り値: [Path | None: 見つかった結果のパス（無ければNone）]
# }
def find_user_report(user_dir: Path) -> Path | None:
    logs = SMOKE_RESULT.parent.as_posix()
    for path in sorted(user_dir.rglob(SMOKE_RESULT.name)):
        if path.parent.as_posix().endswith(logs):
            return path
    return None


# {
#   責務: [unwritable_report_problems: 書けない場所での自己検査の結果から、問題の説明を作ります]
#   処理: [1: 失敗した検査と全体の結果を確かめる; 2: 保存の検査（SAVE_CHECKS）が全て通っているか確かめる; 3: 利用者データがユーザーフォルダへ退避したかを確かめる]
#   引数: [report: 自己検査の結果のJSON（checks・ok・paths）]
#   戻り値: [list[str]: 問題の説明（空なら成功）]
# }
def unwritable_report_problems(report: dict) -> list[str]:
    checks = {str(check["name"]): bool(check["ok"]) for check in report["checks"]}
    problems: list[str] = []
    failed = [name for name, ok in checks.items() if not ok]
    if failed or not report["ok"]:
        problems.append(f"書けない場所での自己検査で失敗: {', '.join(failed) or '理由なし'}")
    missing = [name for name in SAVE_CHECKS if not checks.get(name)]
    if missing:
        problems.append(f"書けない場所で保存の検査が通っていません: {', '.join(missing)}")
    paths = report.get("paths")
    if not isinstance(paths, dict) or not paths.get("fallback"):
        problems.append("書けない場所で、利用者データがユーザーフォルダへ退避していません")
    return problems


# {
#   責務: [run_unwritable_case: 配布フォルダを書けない扱いで起動し、利用者データが一時の利用者フォルダへ行き、EXEの隣に何も作られず、保存の検査が通ることを確かめます]
#   処理: [1: 一時フォルダの下に配布フォルダを複製する; 2: 利用者データの場所を一時フォルダへ向け、書けない扱いの指定で自己検査を起動する; 3: 複製の中身が前後で変わらないことを確かめる; 4: 利用者フォルダの結果で保存の検査と退避を確かめる; 5: 複製と利用者フォルダを消す]
#   引数: [source: 配布フォルダ; exe_name: 実行ファイル名; where: 一時フォルダ（この下に作って消します）]
#   戻り値: [list[str]: 問題の説明（空なら成功）]
#   副作用: [where の下に複製と利用者フォルダを作り、終わりに消します。利用者の本当のユーザーフォルダには触れません]
# }
def run_unwritable_case(source: Path, exe_name: str, where: Path) -> list[str]:
    copy = where / source.name
    user_dir = where / "user-data"
    shutil.copytree(source, copy)
    try:
        before = snapshot_files(copy)
        result = subprocess.run(
            [str(copy / exe_name), "--headless", "--", SMOKE_FLAG, DENY_WRITE_FLAG],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=SMOKE_TIMEOUT,
            cwd=str(copy),
            env={**os.environ, "XDG_DATA_HOME": str(user_dir)},
            check=False,
        )
        if result.returncode:
            return [f"書けない場所での自己検査の終了コードが {result.returncode} です"]
        problems = [f"書けない場所で、EXEの隣に作られました: {name}" for name in sorted(snapshot_files(copy) - before)]
        report_path = find_user_report(user_dir)
        if report_path is None:
            return problems + [f"利用者フォルダに自己検査の結果がありません: {user_dir}"]
        report = json.loads(report_path.read_text(encoding="utf-8"))
        return problems + unwritable_report_problems(report)
    finally:
        shutil.rmtree(copy, ignore_errors=True)
        shutil.rmtree(user_dir, ignore_errors=True)


# {
#   責務: [run_smoke: 日本語と空白を含むフォルダでの既定の場所、環境変数の指定での場所、EXEの隣に書けない扱いの三通りを自己検査します]
#   処理: [1: 一時フォルダの下に日本語と空白の名前で配布フォルダを複製し、既定の場所で実行する; 2: 別のフォルダを KADOCALCIO_DATA_ROOT にして実行する; 3: Windowsは書けない場所の検査をSKIPと表示する; 4: それ以外は書けない扱いで実行する; 5: 全ての問題を合わせる]
#   引数: [folder: 配布フォルダ; exe_name: 実行ファイル名; work: 一時フォルダの親（空なら新規）; windows: Windowsの手順か（既定は実行環境。試験では直接指定します）]
#   戻り値: [list[str]: 問題の説明（空なら成功）]
# }
def run_smoke(folder: Path, exe_name: str, work: Path | None = None, windows: bool = os.name == "nt") -> list[str]:
    with tempfile.TemporaryDirectory(dir=work) as temporary:
        base = Path(temporary)
        spaced = base / "カドカルチョ 自己検査"
        spaced.mkdir()
        problems = run_smoke_case(folder, exe_name, spaced, {})
        data_root = base / "data root"
        data_root.mkdir()
        shutil.copytree(folder, data_root / "dist", dirs_exist_ok=True)
        problems += run_smoke_case(folder, exe_name, base, {"KADOCALCIO_DATA_ROOT": str(data_root / "dist")})
        if windows:
            print(SKIP_UNWRITABLE_NOTE)
            return problems
        unwritable = base / "書けない 場所"
        unwritable.mkdir()
        return problems + run_unwritable_case(folder, exe_name, unwritable)


# {
#   責務: [absolutize_args: 相対パスで渡された出力・取得・配布フォルダを、今のフォルダを基準にした絶対パスへ直します]
#   処理: [1: PATH_ARGUMENTS の引数を順に見る; 2: 値がある物だけ os.path.abspath で絶対パスにする; 3: 引数をそのまま返す]
#   引数: [args: 解析済みの引数（build・smoke・sync-version のどれでもよい）]
#   戻り値: [argparse.Namespace: 絶対パスへ直した同じ引数]
#   副作用: [args の該当する属性を書き換えます。--engine は resolve_engine が絶対パスへ直すため対象外です]
# }
def absolutize_args(args: argparse.Namespace) -> argparse.Namespace:
    for name in PATH_ARGUMENTS:
        value = getattr(args, name, None)
        if value:
            setattr(args, name, os.path.abspath(value))
    return args


# {
#   責務: [build_main: 書き出し・配置・検査・zip作成の全体を、対象ごとに行って結果の終了コードを返します]
#   処理: [1: 対象を並べる; 2: dry-runなら計画だけ表示して0を返す; 3: 対象ごとに build_target を行い、問題があれば表示して1を返す]
#   引数: [args: 解析済みの引数]
#   戻り値: [int: 成功0、検査の不合格1、実行の失敗2]
# }
def build_main(args: argparse.Namespace) -> int:
    targets = list(TARGETS) if args.target == "all" else [args.target]
    out = Path(args.out)
    cache = Path(args.cache)
    check_preset_version(PRESETS_PATH.read_text(encoding="utf-8"), app_version())
    if args.dry_run:
        print("\n".join(plan_lines(targets, out, cache)))
        return 0
    engine = resolve_engine(args.engine)
    validate_engine(engine, GODOT_PROJECT)
    for target in targets:
        problems = build_target(target, engine, PROJECT_ROOT, out, cache)
        if problems:
            for problem in problems:
                print(f"FAIL: {problem}")
            return 1
    return 0


# {
#   責務: [smoke_main: 書き出し済みの配布フォルダで自己検査を行います]
#   処理: [1: dry-runなら計画だけ表示する; 2: 配布フォルダの検査を先に行う; 3: 自己検査を二通りで行う]
#   引数: [args: 解析済みの引数]
#   戻り値: [int: 成功0、不合格1]
# }
def smoke_main(args: argparse.Namespace) -> int:
    folder = Path(args.folder)
    exe_name = TARGETS[args.target]["exe"]
    if args.dry_run:
        print(f"自己検査: {folder / exe_name} を {SMOKE_FLAG} で3通り起動します（一時フォルダのみ使用）")
        return 0
    problems = inspect_folder(folder, exe_name)
    problems += run_smoke(folder, exe_name)
    for problem in problems:
        print(f"FAIL: {problem}")
    if not problems:
        print("SMOKE PASS")
    return 1 if problems else 0


# {
#   責務: [_parser: 道具の引数（build・smoke）を作ります]
#   処理: [1: build の引数（対象・出力・取得先・実行ファイル・dry-run）を作る; 2: smoke の引数（配布フォルダ・対象・dry-run）を作る; 3: sync-version の指定を作る]
#   引数: []
#   戻り値: [argparse.ArgumentParser: 引数の解析器]
# }
def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    build = commands.add_parser("build", help="テンプレートを取得し、書き出し・配置・検査・zip作成を行う")
    build.add_argument("--target", choices=[*TARGETS, "all"], default="windows")
    build.add_argument("--out", default=str(PROJECT_ROOT / "dist"), help="出力先（dist/は git 無視）")
    build.add_argument("--cache", default=str(PROJECT_ROOT / "build" / "godot-templates"), help="テンプレートの取得先")
    build.add_argument("--engine", help="固定版のGodot実行ファイル（既定は GODOT_BIN）")
    build.add_argument("--dry-run", action="store_true", help="取得も書き出しもせず、手順を表示する")
    commands.add_parser("sync-version", help="export_presets.cfg の版を doc/versions.md の最新の版へ合わせる")
    smoke = commands.add_parser("smoke", help="書き出し済みの配布フォルダで自己検査を行う")
    smoke.add_argument("folder", help="配布フォルダ（Kadocacio-windows など）")
    smoke.add_argument("--target", choices=list(TARGETS), default="windows")
    smoke.add_argument("--dry-run", action="store_true", help="起動せず、行う内容だけ表示する")
    return parser


# {
#   責務: [main: 道具の入口として、引数に応じた処理を行い終了コードを返します]
#   処理: [1: 標準出力と標準エラーを表せない文字で落ちないようにする; 2: 引数を解析し、相対パスを絶対パスへ直す; 3: build か smoke を実行する; 4: 実行の失敗は終了コード2で表示する]
#   引数: [argv: 引数の並び（省略時はsys.argv）]
#   戻り値: [int: 成功0、検査の不合格1、実行の失敗2]
#   副作用: [標準出力と標準エラーの誤り時の扱いを変えます（cp1252のWindowsでも日本語の表示で落ちません）]
# }
def main(argv: Sequence[str] | None = None) -> int:
    configure_console_streams()
    args = absolutize_args(_parser().parse_args(argv))
    try:
        if args.command == "build":
            return build_main(args)
        if args.command == "sync-version":
            return sync_version_main(args)
        return smoke_main(args)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, zipfile.BadZipFile) as error:
        print(f"GODOT DISTRIBUTION FAILED: {error}")
        return 2


if __name__ == "__main__":
    sys.exit(main())
