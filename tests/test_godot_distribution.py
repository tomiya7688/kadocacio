"""Godot配布の道具（取得・書き出し・配置・検査・zip・自己検査）の全分岐を、通信とGodotを使わずに確かめます。"""

from __future__ import annotations

import hashlib
import io
import json
import os
import subprocess
import sys
import zipfile
from pathlib import Path
from types import SimpleNamespace

import pytest

from scripts.core.paths import PROJECT_ROOT as PROJECT_ROOT_FOR_TESTS
from scripts.tools.cli_render import configure_console_streams
from scripts.tools import godot_distribution as dist


def _write(path: Path, data: bytes | str = b"x") -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(data, str):
        path.write_text(data, encoding="utf-8")
    else:
        path.write_bytes(data)
    return path


def _fake_repo(root: Path) -> Path:
    repo = root / "repo"
    _write(repo / "teams" / "kadoka_original_A" / "team.json", "{}")
    _write(repo / "teams" / "カルチョビット" / "secret.json", "{}")
    _write(repo / "assets" / "stadium.png", b"png")
    _write(repo / "leagues.json", "{}")
    return repo


def _fake_folder(root: Path, exe: str = "Kadocacio.exe") -> Path:
    folder = root / "Kadocacio-windows"
    _write(folder / exe, b"exe")
    _write(folder / "teams" / "kadoka_original_A" / "team.json", "{}")
    _write(folder / "assets" / "stadium.png", b"png")
    _write(folder / "leagues.json", "{}")
    return folder


class _Response:
    def __init__(self, data: bytes) -> None:
        self._buffer = io.BytesIO(data)

    def read(self, size: int = -1) -> bytes:
        return self._buffer.read(size)

    def __enter__(self):
        return self

    def __exit__(self, *args: object) -> None:
        return None


def _completed(returncode: int = 0, stdout: str = "", stderr: str = "") -> SimpleNamespace:
    return SimpleNamespace(returncode=returncode, stdout=stdout, stderr=stderr)


def test_engine_version_reads_the_pinned_file(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    _write(tmp_path / "engine_version.txt", "4.7.2\n")
    monkeypatch.setattr(dist, "GODOT_PROJECT", tmp_path)
    assert dist.engine_version() == "4.7.2"


def test_template_install_dir_uses_appdata_on_windows(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setitem(os.environ, "APPDATA", str(tmp_path / "roaming"))
    path, env = dist.template_install_dir(tmp_path / "cache", "4.7.2", windows=True)
    assert path == tmp_path / "roaming" / "Godot" / "export_templates" / "4.7.2.stable"
    assert env == {}


def test_template_install_dir_uses_the_cache_on_posix(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    path, env = dist.template_install_dir(tmp_path, "4.7.2", windows=False)
    assert path == tmp_path / "xdg" / "godot" / "export_templates" / "4.7.2.stable"
    assert env == {"XDG_DATA_HOME": str(tmp_path / "xdg")}


def test_hash_helpers_match_hashlib(tmp_path: Path) -> None:
    path = _write(tmp_path / "f.bin", b"abc")
    assert dist.sha512_file(path) == hashlib.sha512(b"abc").hexdigest()
    assert dist.sha256_bytes(b"abc") == hashlib.sha256(b"abc").hexdigest()


def test_download_refuses_non_https_urls(tmp_path: Path) -> None:
    with pytest.raises(ValueError, match="HTTPS"):
        dist.download("http://example.invalid/x", tmp_path / "x")


def test_download_writes_through_a_partial_file(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    seen: dict[str, object] = {}

    def fake_urlopen(url: str, timeout: float) -> _Response:
        seen["url"] = url
        seen["timeout"] = timeout
        return _Response(b"payload" * 10)

    monkeypatch.setattr(dist.urllib.request, "urlopen", fake_urlopen)
    destination = tmp_path / "nested" / "file.bin"
    dist.download("https://example.invalid/file.bin", destination)
    assert destination.read_bytes() == b"payload" * 10
    assert not destination.with_name("file.bin.part").exists()
    assert seen["timeout"] == dist.DOWNLOAD_TIMEOUT


def test_ensure_archive_keeps_a_matching_cached_file(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    archive = _write(tmp_path / "Godot_v4.7.2-stable_export_templates.tpz", b"good")
    monkeypatch.setattr(dist, "TEMPLATE_SHA512", hashlib.sha512(b"good").hexdigest())

    def no_download(url: str, destination: Path) -> None:
        raise AssertionError("a matching cache must not be downloaded")

    monkeypatch.setattr(dist, "download", no_download)
    assert dist.ensure_archive(tmp_path, "4.7.2") == archive


def test_ensure_archive_downloads_when_the_cache_is_stale(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    _write(tmp_path / "Godot_v4.7.2-stable_export_templates.tpz", b"stale")
    monkeypatch.setattr(dist, "TEMPLATE_SHA512", hashlib.sha512(b"good").hexdigest())
    urls: list[str] = []

    def fake_download(url: str, destination: Path) -> None:
        urls.append(url)
        destination.write_bytes(b"good")

    monkeypatch.setattr(dist, "download", fake_download)
    assert dist.ensure_archive(tmp_path, "4.7.2").read_bytes() == b"good"
    assert urls == [f"{dist.RELEASE_BASE}/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz"]


def test_ensure_archive_rejects_and_removes_a_wrong_download(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(dist, "TEMPLATE_SHA512", hashlib.sha512(b"good").hexdigest())

    def bad_download(url: str, destination: Path) -> None:
        destination.write_bytes(b"tampered")

    monkeypatch.setattr(dist, "download", bad_download)
    with pytest.raises(ValueError, match="SHA-512"):
        dist.ensure_archive(tmp_path, "4.7.2")
    assert not (tmp_path / "Godot_v4.7.2-stable_export_templates.tpz").exists()


def _template_archive(path: Path, members: dict[str, bytes]) -> Path:
    with zipfile.ZipFile(path, "w") as bundle:
        for name, data in members.items():
            bundle.writestr(f"templates/{name}", data)
    return path


def test_install_templates_copies_only_verified_members(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    archive = _template_archive(tmp_path / "t.tpz", {"version.txt": b"4.7.2.stable", "extra.bin": b"skip"})
    monkeypatch.setitem(dist.TEMPLATE_MEMBERS, "version.txt", hashlib.sha256(b"4.7.2.stable").hexdigest())
    destination = tmp_path / "out"
    dist.install_templates(archive, destination, ["version.txt"])
    assert (destination / "version.txt").read_bytes() == b"4.7.2.stable"
    assert not (destination / "extra.bin").exists()


def test_install_templates_rejects_a_member_with_the_wrong_hash(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    archive = _template_archive(tmp_path / "t.tpz", {"version.txt": b"changed"})
    monkeypatch.setitem(dist.TEMPLATE_MEMBERS, "version.txt", hashlib.sha256(b"original").hexdigest())
    with pytest.raises(ValueError, match="SHA-256"):
        dist.install_templates(archive, tmp_path / "out", ["version.txt"])


def test_prepare_templates_installs_version_and_the_target_template(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    calls: dict[str, object] = {}
    monkeypatch.setattr(dist, "engine_version", lambda: "4.7.2")
    monkeypatch.setattr(dist, "ensure_archive", lambda cache, version: tmp_path / "a.tpz")

    def fake_install(archive: Path, destination: Path, names: list[str]) -> None:
        calls["names"] = names
        calls["destination"] = destination

    monkeypatch.setattr(dist, "install_templates", fake_install)
    destination, env = dist.prepare_templates(tmp_path, ["linux"])
    assert calls["names"] == ["version.txt", "linux_release.x86_64"]
    assert destination == calls["destination"]
    assert isinstance(env, dict)


def test_run_godot_fails_on_exit_code_or_logged_error(monkeypatch: pytest.MonkeyPatch) -> None:
    outputs = iter([_completed(0, "fine\n"), _completed(3, "", "boom"), _completed(0, "ERROR: broken script")])
    monkeypatch.setattr(dist.subprocess, "run", lambda *a, **k: next(outputs))
    assert dist.run_godot(Path("godot"), ["--version"], {}, 5.0) == "fine\n"
    with pytest.raises(RuntimeError, match="終了コード 3"):
        dist.run_godot(Path("godot"), ["--version"], {}, 5.0)
    with pytest.raises(RuntimeError, match="ERROR: broken"):
        dist.run_godot(Path("godot"), ["--version"], {}, 5.0)


def test_export_build_requires_the_executable(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(dist, "run_godot", lambda *a, **k: "")
    with pytest.raises(RuntimeError, match="書き出しの実行ファイル"):
        dist.export_build(Path("godot"), "Linux (CI smoke)", tmp_path / "out" / "x", {})
    monkeypatch.setattr(dist, "run_godot", lambda engine, args, env, timeout: _write(tmp_path / "out" / "x", b"bin") and "")
    dist.export_build(Path("godot"), "Linux (CI smoke)", tmp_path / "out" / "x", {})


def test_is_excluded_team_matches_the_private_folder_only() -> None:
    assert dist.is_excluded_team("カルチョビット")
    assert not dist.is_excluded_team("kadoka_original_A")


def test_copy_bundled_skips_private_teams_and_checks_sources(tmp_path: Path) -> None:
    repo = _fake_repo(tmp_path)
    folder = tmp_path / "folder"
    folder.mkdir()
    placed = dist.copy_bundled(repo, folder)
    assert placed == ["teams/", "assets/", "leagues.json"]
    assert (folder / "teams" / "kadoka_original_A" / "team.json").is_file()
    assert not (folder / "teams" / "カルチョビット").exists()


def test_copy_bundled_reports_missing_sources(tmp_path: Path) -> None:
    repo = _fake_repo(tmp_path)
    (repo / "assets" / "stadium.png").unlink()
    (repo / "assets").rmdir()
    with pytest.raises(FileNotFoundError, match="assets"):
        dist.copy_bundled(repo, tmp_path / "f1")
    repo2 = _fake_repo(tmp_path / "second")
    (repo2 / "leagues.json").unlink()
    with pytest.raises(FileNotFoundError, match="leagues.json"):
        dist.copy_bundled(repo2, tmp_path / "f2")


def test_inspect_folder_passes_a_clean_distribution(tmp_path: Path) -> None:
    folder = _fake_folder(tmp_path)
    assert dist.inspect_folder(folder, "Kadocacio.exe") == []


def test_inspect_folder_reports_missing_parts(tmp_path: Path) -> None:
    folder = tmp_path / "empty"
    folder.mkdir()
    problems = dist.inspect_folder(folder, "Kadocacio.exe")
    assert any("実行ファイル" in p for p in problems)
    assert any("teams/" in p for p in problems)
    assert any("leagues.json" in p for p in problems)


def test_inspect_folder_rejects_private_and_secret_files(tmp_path: Path) -> None:
    folder = _fake_folder(tmp_path)
    _write(folder / "user_data" / "saves" / "x.json", "{}")
    _write(folder / "teams" / "カルチョビット" / "a.json", "{}")
    _write(folder / ".env", "TOKEN=1")
    _write(folder / "ui.log", "log")
    _write(folder / "cert.pem", "pem")
    problems = dist.inspect_folder(folder, "Kadocacio.exe")
    text = "\n".join(problems)
    assert "user_data" in text
    assert "カルチョビット" in text
    assert ".env" in text
    assert "ui.log" in text
    assert "cert.pem" in text


def test_make_zip_replaces_old_archive_and_skips_folders(tmp_path: Path) -> None:
    folder = _fake_folder(tmp_path)
    archive = _write(tmp_path / "out.zip", b"old")
    result = dist.make_zip(folder, archive, "Kadocacio")
    with zipfile.ZipFile(result) as bundle:
        names = sorted(bundle.namelist())
    assert "Kadocacio/Kadocacio.exe" in names
    assert "Kadocacio/teams/kadoka_original_A/team.json" in names
    assert all(not name.endswith("/") for name in names)


def test_folder_size_sums_regular_files(tmp_path: Path) -> None:
    folder = _fake_folder(tmp_path)
    assert dist.folder_size(folder) == sum(p.stat().st_size for p in folder.rglob("*") if p.is_file())


def test_build_target_writes_zip_only_when_inspection_passes(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    repo = _fake_repo(tmp_path)
    out = tmp_path / "dist"
    monkeypatch.setattr(dist, "engine_version", lambda: "4.7.2")
    monkeypatch.setattr(dist, "app_version", lambda: "1.2.3")
    monkeypatch.setattr(dist, "prepare_templates", lambda cache, targets: (tmp_path, {}))
    monkeypatch.setattr(dist, "export_build", lambda engine, preset, output, env: _write(output, b"exe"))
    problems = dist.build_target("linux", Path("godot"), repo, out, tmp_path / "cache")
    assert problems == []
    assert (out / "Kadocacio-1.2.3-linux.zip").is_file()
    # 二回目は既存のフォルダを作り直します。公開禁止の物が入れば zip を作りません。
    _write(repo / "teams" / "カルチョビット" / "x.json", "{}")
    monkeypatch.setattr(
        dist,
        "export_build",
        lambda engine, preset, output, env: _write(output, b"exe") and _write(output.parent / "user_data" / "x.json", "{}"),
    )
    (out / "Kadocacio-1.2.3-linux.zip").unlink()
    problems = dist.build_target("linux", Path("godot"), repo, out, tmp_path / "cache")
    assert any("user_data" in problem for problem in problems)
    assert not (out / "Kadocacio-1.2.3-linux.zip").exists()


def test_app_version_reads_the_latest_recorded_version(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    _write(tmp_path / "doc" / "versions.md", "ver num.num.num\n\nver 0.7.150\n\nver 0.7.149\n")
    monkeypatch.setattr(dist, "PROJECT_ROOT", tmp_path)
    assert dist.app_version() == "0.7.150"
    _write(tmp_path / "doc" / "versions.md", "no record here\n")
    with pytest.raises(ValueError, match="版の記録"):
        dist.app_version()


def test_export_presets_match_the_latest_version_and_author() -> None:
    presets = (PROJECT_ROOT_FOR_TESTS / "godot" / "export_presets.cfg").read_text(encoding="utf-8")
    version = dist.app_version()
    assert f'application/file_version="{version}.0"' in presets
    assert f'application/product_version="{version}.0"' in presets
    assert 'application/company_name="Tomiya"' in presets
    assert 'include_filter="*.json"' in presets
    assert "tests/*" in presets


def test_plan_lines_lists_targets_and_rules(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(dist, "engine_version", lambda: "4.7.2")
    monkeypatch.setattr(dist, "app_version", lambda: "0.7.147")
    lines = dist.plan_lines(["windows"], tmp_path / "dist", tmp_path / "cache")
    text = "\n".join(lines)
    assert "配布版: 0.7.147（Godot 4.7.2）" in text
    assert "Kadocacio-windows" in text
    assert "カルチョビットは除外" in text


def _smoke_payload(ok: bool, failed: bool) -> dict[str, object]:
    checks = [{"name": "teams", "ok": not failed, "detail": ""}, {"name": "match", "ok": True, "detail": ""}]
    return {"ok": ok, "checks": checks}


def _fake_smoke_run(report: dict[str, object] | None, returncode: int = 0, where: list[Path] | None = None):
    def run(command: list[str], **kwargs: object) -> SimpleNamespace:
        env = kwargs.get("env") or {}
        root = Path(env["KADOCALCIO_DATA_ROOT"]) if "KADOCALCIO_DATA_ROOT" in env else Path(str(kwargs["cwd"]))
        if where is not None:
            where.append(root)
        if report is not None:
            path = root / dist.SMOKE_RESULT
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(report), encoding="utf-8")
        return SimpleNamespace(returncode=returncode, stdout="", stderr="")

    return run


def test_run_smoke_case_accepts_a_passing_report(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = _fake_folder(tmp_path / "src")
    monkeypatch.setattr(dist.subprocess, "run", _fake_smoke_run(_smoke_payload(True, False)))
    assert dist.run_smoke_case(source, "Kadocacio.exe", tmp_path / "where", {}) == []


def test_run_smoke_case_reports_exit_code_missing_and_failed_checks(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = _fake_folder(tmp_path / "src")
    monkeypatch.setattr(dist.subprocess, "run", _fake_smoke_run(None, returncode=7))
    assert "終了コード" in dist.run_smoke_case(source, "Kadocacio.exe", tmp_path / "w1", {})[0]
    monkeypatch.setattr(dist.subprocess, "run", _fake_smoke_run(None))
    assert "結果がありません" in dist.run_smoke_case(source, "Kadocacio.exe", tmp_path / "w2", {})[0]
    monkeypatch.setattr(dist.subprocess, "run", _fake_smoke_run(_smoke_payload(False, True)))
    assert "teams" in dist.run_smoke_case(source, "Kadocacio.exe", tmp_path / "w3", {})[0]
    monkeypatch.setattr(dist.subprocess, "run", _fake_smoke_run({"ok": False, "checks": []}))
    assert "自己検査で失敗" in dist.run_smoke_case(source, "Kadocacio.exe", tmp_path / "w4", {})[0]


def test_run_smoke_case_reads_the_result_from_the_environment_root(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = _fake_folder(tmp_path / "src")
    data_root = tmp_path / "data root"
    monkeypatch.setattr(dist.subprocess, "run", _fake_smoke_run(_smoke_payload(True, False)))
    problems = dist.run_smoke_case(source, "Kadocacio.exe", tmp_path / "where", {"KADOCALCIO_DATA_ROOT": str(data_root)})
    assert problems == []
    assert (data_root / dist.SMOKE_RESULT).is_file()


def test_run_smoke_runs_spaced_default_and_environment_cases(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = _fake_folder(tmp_path / "src")
    cases: list[tuple[str, dict[str, str]]] = []

    def fake_case(folder: Path, exe: str, where: Path, env: dict[str, str]) -> list[str]:
        cases.append((where.name, env))
        return []

    monkeypatch.setattr(dist, "run_smoke_case", fake_case)
    monkeypatch.setattr(dist, "run_unwritable_case", lambda folder, exe, where: [])
    assert dist.run_smoke(source, "Kadocacio.exe", tmp_path, windows=False) == []
    assert cases[0][0] == "カドカルチョ 自己検査"
    assert cases[0][1] == {}
    assert "KADOCALCIO_DATA_ROOT" in cases[1][1]


def test_run_smoke_collects_problems_from_both_cases(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = _fake_folder(tmp_path / "src")
    monkeypatch.setattr(dist, "run_smoke_case", lambda folder, exe, where, env: [f"problem {len(env)}"])
    monkeypatch.setattr(dist, "run_unwritable_case", lambda folder, exe, where: ["problem 2"])
    assert dist.run_smoke(source, "Kadocacio.exe", windows=False) == ["problem 0", "problem 1", "problem 2"]


def test_build_main_dry_run_makes_no_changes(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str], matching_preset: Path
) -> None:
    monkeypatch.setattr(dist, "engine_version", lambda: "4.7.2")
    args = dist._parser().parse_args(
        ["build", "--target", "all", "--out", str(tmp_path / "d"), "--cache", str(tmp_path / "c"), "--dry-run"]
    )
    assert dist.build_main(args) == 0
    assert "対象 windows" in capsys.readouterr().out
    assert not (tmp_path / "d").exists()


def test_build_main_runs_each_target_and_stops_on_problems(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str], matching_preset: Path
) -> None:
    monkeypatch.setattr(dist, "resolve_engine", lambda engine: Path("godot"))
    monkeypatch.setattr(dist, "validate_engine", lambda engine, project: "4.7.2.stable")
    built: list[str] = []
    monkeypatch.setattr(dist, "build_target", lambda target, engine, repo, out, cache: built.append(target) or [])
    args = dist._parser().parse_args(
        ["build", "--target", "all", "--out", str(tmp_path / "d"), "--cache", str(tmp_path / "c")]
    )
    assert dist.build_main(args) == 0
    assert built == list(dist.TARGETS)
    monkeypatch.setattr(dist, "build_target", lambda target, engine, repo, out, cache: ["問題A"])
    assert dist.build_main(args) == 1
    assert "FAIL: 問題A" in capsys.readouterr().out


def _unwritable_report(checks: dict[str, bool], ok: bool = True, fallback: bool = True) -> dict[str, object]:
    report: dict[str, object] = {"ok": ok, "checks": [{"name": name, "ok": passed} for name, passed in checks.items()]}
    report["paths"] = {"fallback": fallback}
    return report


_SAVE_OK = {"team_save": True, "league": True, "uniform_save": True}


def _fake_unwritable_run(report: dict[str, object] | None, returncode: int = 0, touch: str = ""):
    def run(command: list[str], **kwargs: object) -> SimpleNamespace:
        env = kwargs["env"]
        cwd = Path(str(kwargs["cwd"]))
        assert env["XDG_DATA_HOME"] and "--kadocalcio-smoke-unwritable" in command
        if touch:
            (cwd / touch).write_text("x", encoding="utf-8")
        if report is not None:
            path = Path(env["XDG_DATA_HOME"]) / "godot" / "app_userdata" / "Kadocacio" / dist.SMOKE_RESULT
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(report), encoding="utf-8")
        return SimpleNamespace(returncode=returncode, stdout="", stderr="")

    return run


def test_unwritable_report_problems_checks_each_requirement() -> None:
    assert dist.unwritable_report_problems(_unwritable_report(_SAVE_OK)) == []
    failed = dist.unwritable_report_problems(_unwritable_report({**_SAVE_OK, "teams": False}, ok=False))
    assert failed[0].startswith("書けない場所での自己検査で失敗: teams")
    unnamed = dist.unwritable_report_problems(_unwritable_report(_SAVE_OK, ok=False))
    assert unnamed == ["書けない場所での自己検査で失敗: 理由なし"]
    missing = dist.unwritable_report_problems(_unwritable_report({"team_save": True, "league": False}))
    assert "書けない場所で保存の検査が通っていません: league, uniform_save" in missing
    assert dist.unwritable_report_problems(_unwritable_report(_SAVE_OK, fallback=False))[-1].endswith("退避していません")
    no_paths = {"ok": True, "checks": [{"name": name, "ok": True} for name in _SAVE_OK]}
    assert dist.unwritable_report_problems(no_paths)[-1].endswith("退避していません")


def test_run_unwritable_case_accepts_a_passing_run_and_cleans_up(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = _fake_folder(tmp_path / "src")
    monkeypatch.setattr(dist.subprocess, "run", _fake_unwritable_run(_unwritable_report(_SAVE_OK)))
    where = tmp_path / "where"
    where.mkdir()
    assert dist.run_unwritable_case(source, "Kadocacio.exe", where) == []
    assert list(where.iterdir()) == []


def test_run_unwritable_case_reports_exit_code_new_files_and_missing_results(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    source = _fake_folder(tmp_path / "src")
    where = tmp_path / "where"
    where.mkdir()
    monkeypatch.setattr(dist.subprocess, "run", _fake_unwritable_run(None, returncode=3))
    assert "終了コードが 3" in dist.run_unwritable_case(source, "Kadocacio.exe", where)[0]
    monkeypatch.setattr(dist.subprocess, "run", _fake_unwritable_run(_unwritable_report(_SAVE_OK), touch="stray.log"))
    assert dist.run_unwritable_case(source, "Kadocacio.exe", where) == ["書けない場所で、EXEの隣に作られました: stray.log"]
    monkeypatch.setattr(dist.subprocess, "run", _fake_unwritable_run(None))
    assert "結果がありません" in dist.run_unwritable_case(source, "Kadocacio.exe", where)[0]
    monkeypatch.setattr(dist.subprocess, "run", _fake_unwritable_run(_unwritable_report({"team_save": False}, ok=False)))
    problems = dist.run_unwritable_case(source, "Kadocacio.exe", where)
    assert problems[0].startswith("書けない場所での自己検査で失敗")
    assert list(where.iterdir()) == []


def test_run_smoke_skips_the_unwritable_case_on_windows(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    source = _fake_folder(tmp_path / "src")
    calls: list[str] = []
    monkeypatch.setattr(dist, "run_smoke_case", lambda folder, exe, where, env: [])
    monkeypatch.setattr(dist, "run_unwritable_case", lambda folder, exe, where: calls.append(exe) or [])
    assert dist.run_smoke(source, "Kadocacio.exe", tmp_path, windows=True) == []
    assert calls == []
    assert "SKIP:" in capsys.readouterr().out
    assert dist.run_smoke(source, "Kadocacio.exe", tmp_path, windows=False) == []
    assert calls == ["Kadocacio.exe"]


def test_snapshot_and_user_report_lookup(tmp_path: Path) -> None:
    folder = _fake_folder(tmp_path / "f")
    assert "Kadocacio.exe" in snapshot_names(folder)
    assert dist.find_user_report(tmp_path / "none") is None
    report = _write(tmp_path / "u" / "user_data" / "logs" / "distribution_smoke.json", "{}")
    _write(tmp_path / "u" / "other" / "distribution_smoke.json", "{}")
    assert dist.find_user_report(tmp_path / "u") == report


def snapshot_names(folder: Path) -> set[str]:
    return dist.snapshot_files(folder)


def test_smoke_main_dry_run_and_results(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    folder = _fake_folder(tmp_path)
    dry = dist._parser().parse_args(["smoke", str(folder), "--dry-run"])
    assert dist.smoke_main(dry) == 0
    assert "3通り" in capsys.readouterr().out
    run = dist._parser().parse_args(["smoke", str(folder)])
    monkeypatch.setattr(dist, "run_smoke", lambda folder, exe, work=None: [])
    assert dist.smoke_main(run) == 0
    assert "SMOKE PASS" in capsys.readouterr().out
    monkeypatch.setattr(dist, "run_smoke", lambda folder, exe, work=None: ["坏"])
    assert dist.smoke_main(run) == 1
    assert "FAIL: 坏" in capsys.readouterr().out


def test_smoke_main_reports_missing_parts_before_running(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    empty = tmp_path / "empty"
    empty.mkdir()
    monkeypatch.setattr(dist, "run_smoke", lambda folder, exe, work=None: [])
    assert dist.smoke_main(dist._parser().parse_args(["smoke", str(empty)])) == 1
    assert "FAIL: 実行ファイル" in capsys.readouterr().out


def test_main_dispatches_and_maps_failures_to_exit_code_two(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    monkeypatch.setattr(dist, "build_main", lambda args: 0)
    monkeypatch.setattr(dist, "smoke_main", lambda args: 5)
    assert dist.main(["build", "--dry-run"]) == 0
    assert dist.main(["smoke", "x", "--dry-run"]) == 5

    def broken(args: object) -> int:
        raise RuntimeError("確認用の失敗")

    monkeypatch.setattr(dist, "build_main", broken)
    assert dist.main(["build"]) == 2
    assert "確認用の失敗" in capsys.readouterr().out


def test_parser_requires_a_command() -> None:
    with pytest.raises(SystemExit):
        dist._parser().parse_args([])
    with pytest.raises(SystemExit):
        dist._parser().parse_args(["build", "--target", "mac"])


def test_subprocess_timeouts_are_reported_as_failures(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    def slow(args: object) -> int:
        raise subprocess.TimeoutExpired(cmd="godot", timeout=1)

    monkeypatch.setattr(dist, "build_main", slow)
    assert dist.main(["build"]) == 2
    assert "FAILED" in capsys.readouterr().out


@pytest.fixture
def matching_preset(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    # 試験用の設定ファイルと最新の版（1.2.3）を一致させ、実際の版に依存させません。
    preset = tmp_path / "export_presets.cfg"
    preset.write_text('application/file_version="1.2.3.0"\napplication/product_version="1.2.3.0"\n', encoding="utf-8")
    monkeypatch.setattr(dist, "PRESETS_PATH", preset)
    monkeypatch.setattr(dist, "app_version", lambda: "1.2.3")
    return preset


def test_check_preset_version_accepts_a_match_and_explains_a_mismatch() -> None:
    dist.check_preset_version('application/file_version="2.0.0.0"\napplication/product_version="2.0.0.0"\n', "2.0.0")
    with pytest.raises(ValueError, match="sync-version"):
        dist.check_preset_version('application/file_version="1.0.0.0"\napplication/product_version="2.0.0.0"\n', "2.0.0")
    with pytest.raises(ValueError, match="なし"):
        dist.check_preset_version('name="x"\n', "2.0.0")


def test_sync_version_text_rewrites_both_lines_and_keeps_the_rest() -> None:
    text = 'name="a"\napplication/file_version="1.0.0.0"\napplication/product_version="1.0.0.0"\nx=1\n'
    updated = dist.sync_version_text(text, "1.0.1")
    assert updated == 'name="a"\napplication/file_version="1.0.1.0"\napplication/product_version="1.0.1.0"\nx=1\n'
    assert dist.sync_version_text(updated, "1.0.1") == updated


def test_sync_version_main_writes_only_when_the_version_changes(
    matching_preset: Path, capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    args = dist._parser().parse_args(["sync-version"])
    assert dist.sync_version_main(args) == 0
    assert "既に 1.2.3.0 です" in capsys.readouterr().out
    monkeypatch.setattr(dist, "app_version", lambda: "1.2.4")
    assert dist.sync_version_main(args) == 0
    assert "1.2.4.0 に合わせました" in capsys.readouterr().out
    assert 'application/file_version="1.2.4.0"' in matching_preset.read_text(encoding="utf-8")


def test_main_stops_build_with_a_message_when_the_preset_version_differs(
    matching_preset: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    monkeypatch.setattr(dist, "app_version", lambda: "9.9.9")
    assert dist.main(["build", "--dry-run"]) == 2
    assert "sync-version" in capsys.readouterr().out
    assert dist.main(["sync-version"]) == 0
    assert dist.main(["build", "--dry-run"]) == 0


def test_absolutize_args_makes_output_paths_absolute_from_the_current_folder(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # 相対パスは今のフォルダ基準の絶対パスになり、Godotへ渡る時も同じ場所を指します。
    monkeypatch.chdir(tmp_path)
    args = dist.absolutize_args(dist._parser().parse_args(["build", "--out", "dist", "--cache", "cache/x"]))
    assert args.out == os.path.abspath(tmp_path / "dist")
    assert args.cache == os.path.abspath(tmp_path / "cache" / "x")
    smoke = dist.absolutize_args(dist._parser().parse_args(["smoke", "dist/Kadocacio-windows"]))
    assert smoke.folder == os.path.abspath(tmp_path / "dist" / "Kadocacio-windows")


def test_absolutize_args_leaves_missing_values_and_engine_alone(monkeypatch: pytest.MonkeyPatch) -> None:
    # sync-versionにはパスの引数が無く、--engine は resolve_engine が絶対パスへ直すので触りません。
    sync = dist.absolutize_args(dist._parser().parse_args(["sync-version"]))
    assert not hasattr(sync, "out")
    build = dist.absolutize_args(dist._parser().parse_args(["build", "--engine", "godot_console"]))
    assert build.engine == "godot_console"


def test_configure_console_streams_skips_streams_without_reconfigure(monkeypatch: pytest.MonkeyPatch) -> None:
    # StringIOのように reconfigure を持たない出力先は、そのままにして落ちません。
    monkeypatch.setattr(sys, "stdout", io.StringIO())
    monkeypatch.setattr(sys, "stderr", io.StringIO())
    configure_console_streams()


def _run_cli_cp1252(args: list[str]) -> subprocess.CompletedProcess[bytes]:
    # Windowsの標準出力（cp1252）と同じ条件で、実際のCLIを別プロセスで動かします。
    env = {**os.environ, "PYTHONIOENCODING": "cp1252"}
    return subprocess.run(
        [sys.executable, "-m", "scripts.tools.godot_distribution", *args],
        cwd=str(PROJECT_ROOT_FOR_TESTS),
        env=env,
        capture_output=True,
        check=False,
        timeout=120,
    )


def test_cli_prints_japanese_under_cp1252_without_crashing() -> None:
    # 日本語の説明・計画を表示しても UnicodeEncodeError で落ちず、表せない文字は逃がして出力します。
    help_run = _run_cli_cp1252(["--help"])
    assert help_run.returncode == 0
    dry_run = _run_cli_cp1252(["build", "--dry-run", "--out", "配布 先", "--cache", "キャッシュ"])
    assert dry_run.returncode == 0, dry_run.stderr
    assert b"\\u" in dry_run.stdout


def test_cli_failure_exits_two_under_cp1252(tmp_path: Path) -> None:
    # 失敗の説明が日本語でも、本来の終了コード2で終わります（落ちて別の終了コードにはなりません）。
    script = (
        "from scripts.tools import godot_distribution as d\n"
        "def broken(args):\n"
        "    raise RuntimeError('確認用の日本語の失敗')\n"
        "d.build_main = broken\n"
        "import sys\n"
        "sys.exit(d.main(['build']))\n"
    )
    env = {**os.environ, "PYTHONIOENCODING": "cp1252"}
    result = subprocess.run(
        [sys.executable, "-c", script],
        cwd=str(PROJECT_ROOT_FOR_TESTS),
        env=env,
        capture_output=True,
        check=False,
        timeout=120,
    )
    assert result.returncode == 2
    assert b"GODOT DISTRIBUTION FAILED" in result.stdout
