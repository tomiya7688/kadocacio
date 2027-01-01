"""Generate and validate compact Codex context documents for major source folders."""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Sequence

from scripts.tools.cli_atomic_write import atomic_write_text
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_failure import CliFailure
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_render import configure_console_streams
from scripts.tools.cli_runner import ensure_output_separate, run_mutation


ROOT = Path(__file__).resolve().parents[2]
TICK = chr(96)

CONTEXT_SPECS = {
    "scripts/app": {
        "responsibility": "Pygame application shell: input, screen transitions, rendering orchestration, and player-facing presentation.",
        "entrypoints": ("game_app.py", "rendering.py"),
        "classes": ("Game", "RendererMixin", "GpuPresenter"),
        "data": (
            "Reads runtime configuration and league/team state through lower-level modules; do not invent local data roots.",
        ),
        "allowed": ("scripts.core", "scripts.match", "scripts.league", "scripts.team"),
        "forbidden": ("scripts.tools.static_analysis", "direct writes to repository-root runtime outputs"),
        "read_first": ("game_app.py for flow/input", "rendering.py for visual changes", "matching tests from AGENTS.md"),
        "ignore": ("unrelated screens/render paths", "developer evaluation tools"),
        "related": ("AGENTS.md", "SPEC.md", "doc/クラス一覧.md"),
    },
    "scripts/core": {
        "responsibility": "Portable shared primitives, paths, settings, simulation drivers, telemetry, and scale/limit models.",
        "entrypoints": ("paths.py", "simulation_runtime.py", "settings.py"),
        "classes": ("PerformanceSettings", "RealtimeSimulationDriver", "SimulationLimits", "SimulationResult"),
        "data": ("Owns canonical runtime path resolution and shared settings contracts.",),
        "allowed": ("Python standard library", "narrow portability adapters such as simulation_geometry.py"),
        "forbidden": (
            "scripts.app",
            "scripts.league",
            "scripts.team",
            "new direct pygame dependencies outside the portability boundary",
        ),
        "read_first": (
            "paths.py for filesystem work",
            "simulation_runtime.py for headless/fixed-step work",
            "stat_scale.py for player-stat scale",
        ),
        "ignore": ("UI/rendering code", "game-specific editor behavior"),
        "related": ("AGENTS.md", "doc/UPD_Commander適用方針.md", "doc/クラス一覧.md"),
    },
    "scripts/match": {
        "responsibility": "Soccer match domain: fixed-step rules, player/team/ball state, AI decisions, physics, commands, and match results.",
        "entrypoints": ("match_engine.py", "player.py", "team.py"),
        "classes": ("Match", "MatchResult", "MatchStatusSnapshot", "MatchLogEvent", "Player", "Team", "Ball", "PlayerCommand"),
        "data": ("Consumes normalized team snapshots; match hot paths should not perform filesystem I/O.",),
        "allowed": ("scripts.core", "other scripts.match modules"),
        "forbidden": ("scripts.app", "scripts.tools", "filesystem discovery/persistence in match hot paths"),
        "read_first": (
            "the smallest *_system.py matching the behavior",
            "match_engine.py only for orchestration/cross-system behavior",
            "matching match tests",
        ),
        "ignore": ("rendering", "league persistence", "developer tooling"),
        "related": ("AGENTS.md", "SPEC.md", "doc/クラス一覧.md"),
    },
    "scripts/league": {
        "responsibility": "League definitions, fixtures, standings, saves/migrations, background match sessions, and league-facing views.",
        "entrypoints": ("league_manager.py", "league_simulation_session.py", "save_migrations.py"),
        "classes": ("LeagueManager", "LeagueSimulationSession", "LeagueAutoProgressConfig"),
        "data": ("Uses user_data/config and user_data/saves through scripts.core.paths; save compatibility is versioned.",),
        "allowed": ("scripts.core", "scripts.match", "scripts.team"),
        "forbidden": ("repository-root live saves", "silent overwrite after load/migration failure"),
        "read_first": (
            "league_manager.py for state/persistence",
            "league_simulation_session.py for background matches",
            "specific *_view.py for UI-only work",
        ),
        "ignore": ("match rendering internals", "unrelated team editor code"),
        "related": ("AGENTS.md", "doc/実行時データ配置.md", "doc/クラス一覧.md"),
    },
    "scripts/team": {
        "responsibility": "Team data identity/loading, editor and uniform tooling, templates/ratings, and team-tuner workflows.",
        "entrypoints": ("team_data.py", "team_editor_data.py", "team_identity.py"),
        "classes": ("TeamEditor", "UniformEditor", "TeamTunerSession"),
        "data": (
            "Standard teams live under bundled teams; packaged user edits live under user_data/teams with stable team IDs.",
        ),
        "allowed": ("scripts.core", "scripts.match for simulation/tuning"),
        "forbidden": ("path-derived permanent team identity", "implicit repository-root user writes in packaged mode"),
        "read_first": (
            "team_data.py for loading",
            "team_identity.py for IDs",
            "team_editor_data.py for JSON editing/validation",
        ),
        "ignore": ("league scheduling", "rendering outside editor/uniform scope"),
        "related": ("AGENTS.md", "doc/チーム生成基準値テンプレート.md", "doc/クラス一覧.md"),
    },
    "scripts/tools": {
        "responsibility": "Developer-only CLI workflows for evaluation, migration, generation, packaging validation, context reduction, and Git automation.",
        "entrypoints": ("context_pack.py", "git_workflow.py", "distribution_layout.py"),
        "classes": ("NinetyMatchStressGame", "LeagueEvaluationRunner"),
        "data": (
            "Generated evaluation/performance outputs belong under ignored user_data/logs; migration tools must support safe/dry-run behavior where applicable.",
        ),
        "allowed": ("runtime modules when needed for evaluation/migration", "scripts.tools.static_analysis"),
        "forbidden": (
            "being imported by player-facing runtime hot paths",
            "silently mutating user data without an explicit tool action",
        ),
        "read_first": ("the single CLI module matching the task", "tests for that tool", "AGENTS.md tool map"),
        "ignore": ("unrelated migration/evaluation tools", "large generated logs"),
        "related": ("AI_CONTEXT.md", "AGENTS.md", "doc/実行時データ配置.md"),
    },
    "scripts/tools/static_analysis": {
        "responsibility": "Pre-commit/CI repository inspection: architecture rules, UPD checks, reports, and the shared validation runner.",
        "entrypoints": ("run_all.py", "architecture_boundary.py", "upd_checker.py"),
        "classes": ("Rule", "Violation", "Profile"),
        "data": (
            "Writes generated reports under ignored static_analysis/reports; checks source without changing runtime behavior.",
        ),
        "allowed": ("Python standard library", "developer-only checker dependencies"),
        "forbidden": ("imports from player-facing runtime code into this package", "runtime side effects"),
        "read_first": (
            "run_all.py for check orchestration",
            "the checker module being changed",
            "tests/test_static_analysis_runner.py",
        ),
        "ignore": ("gameplay implementation unless a checker explicitly inspects it",),
        "related": ("AGENTS.md", "AI_CONTEXT.md", "doc/UPD_Commander適用方針.md"),
    },
}


def discover_modules(relative: str, *, root: Path = ROOT) -> list[str]:
    folder = root / relative
    if not folder.is_dir():
        return []
    return sorted(path.name for path in folder.glob("*.py") if path.name != "__init__.py")


def discover_packages(relative: str, *, root: Path = ROOT) -> list[str]:
    folder = root / relative
    if not folder.is_dir():
        return []
    return sorted(path.name + "/" for path in folder.iterdir() if path.is_dir() and (path / "__init__.py").is_file())


def bullet_lines(items: Sequence[str]) -> list[str]:
    return [f"- {item}" for item in items] if items else ["- (none)"]


def quoted(items: Sequence[str]) -> list[str]:
    return [f"{TICK}{item}{TICK}" for item in items]


def render_context(relative: str, spec: dict, *, root: Path = ROOT) -> str:
    modules = quoted(discover_modules(relative, root=root))
    packages = quoted(discover_packages(relative, root=root))
    lines = [
        f"# {relative} Context",
        "",
        f"> AUTO-GENERATED by {TICK}python -m scripts.tools.context_docs{TICK}. Do not hand-edit.",
        "",
        "## Responsibility",
        str(spec["responsibility"]),
        "",
        "## Main entrypoints",
        *bullet_lines(quoted(spec["entrypoints"])),
        "",
        "## Notable classes",
        *bullet_lines(quoted(spec["classes"])),
        "",
        "## Data",
        *bullet_lines(spec["data"]),
        "",
        "## Dependency rules",
        "Allowed:",
        *bullet_lines(spec["allowed"]),
        "",
        "Forbidden / avoid:",
        *bullet_lines(spec["forbidden"]),
        "",
        "## Read first",
        *bullet_lines(spec["read_first"]),
        "",
        "## Ignore normally",
        *bullet_lines(spec["ignore"]),
        "",
        "## Current modules",
        *bullet_lines(modules),
        "",
        "## Child packages",
        *bullet_lines(packages),
        "",
        "## Related",
        *bullet_lines(quoted(spec["related"])),
        "",
    ]
    return "\n".join(lines)


# {
#   責務: [planned_docs: 各資料フォルダのCONTEXT.mdの保存先と、今の内容から作る期待本文を一覧にする]
#   処理: [1: CONTEXT_SPECSの各フォルダについて保存先を決める; 2: render_contextで期待本文を作る; 3: 相対パス・保存先・本文の三つ組で返す]
#   引数: [root: プロジェクトのルート]
#   戻り値: [list[tuple[str, Path, str]]: 相対パス・保存先・期待本文の一覧（CONTEXT_SPECSの順）]
# }
def planned_docs(root: Path = ROOT) -> list[tuple[str, Path, str]]:
    return [
        (relative, root / relative / "CONTEXT.md", render_context(relative, spec, root=root))
        for relative, spec in CONTEXT_SPECS.items()
    ]


# {
#   責務: [_is_stale: 保存先が無い、または本文が期待と違うかを判定する]
#   処理: [1: 保存先が無ければTrue; 2: 既存の本文と期待本文を比べる]
#   引数: [target: 保存先; expected: 期待本文]
#   戻り値: [bool: 古い・無い時True]
# }
def _is_stale(target: Path, expected: str) -> bool:
    return not target.is_file() or target.read_text(encoding="utf-8") != expected


# {
#   責務: [stale_relatives: 保存先が無い、または今の内容と違うCONTEXT.mdのフォルダを一覧にする]
#   処理: [1: planned_docsで期待本文を作る; 2: 保存先が無いか本文が違うものを集める]
#   引数: [root: プロジェクトのルート]
#   戻り値: [list[str]: 古いまたは無いCONTEXT.mdの相対フォルダ。全件最新なら空]
# }
def stale_relatives(root: Path = ROOT) -> list[str]:
    return [relative for relative, target, expected in planned_docs(root) if _is_stale(target, expected)]


# {
#   責務: [generate_context_docs: CONTEXT.mdを検査するか生成し、人向けの表示と終了コードを返す（従来の呼出し用）]
#   処理: [1: checkなら古いものを表示して1を返す; 2: 無ければ全件を書く; 3: 生成件数を表示して0を返す]
#   引数: [root: プロジェクトのルート; check: Trueなら書かずに検査する]
#   戻り値: [int: 成功0、古い・無いCONTEXT.mdがあれば1]
#   副作用: [checkでない時は各CONTEXT.mdを上書きする]
# }
def generate_context_docs(*, root: Path = ROOT, check: bool = False) -> int:
    if check:
        stale = stale_relatives(root)
        if stale:
            print("CONTEXT DOCS: STALE")
            for relative in stale:
                print(f"- {relative}/CONTEXT.md")
            print("Run: python -m scripts.tools.context_docs")
            return 1
        print("CONTEXT DOCS: PASS")
        return 0

    for _relative, target, expected in planned_docs(root):
        target.parent.mkdir(parents=True, exist_ok=True)
        atomic_write_text(target, expected, encoding="utf-8")
    print(f"CONTEXT DOCS: GENERATED ({len(CONTEXT_SPECS)})")
    return 0


# {
#   責務: [build_parser: 共通引数つきのcontext_docsの引数解析器を作る]
#   処理: [1: 書込み系の共通引数（--json・--dry-run・--output・--overwrite・--debug）を持つ解析器を作る; 2: --checkを足す]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        "context-docs",
        prog="python -m scripts.tools.context_docs",
        description=__doc__,
        dry_run_help="何も書かず、書き換える予定のCONTEXT.mdを表示する（--checkとは同時に指定できない）",
        overwrite_help="--outputの既存ファイルを上書きする",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="CONTEXT.mdが無いか古い時は終了コード1で失敗する（書かない）",
    )
    return parser


# {
#   責務: [parse_args: CLIの引数を解析する（従来の呼出し用）]
#   処理: [1: build_parserで解析器を作る; 2: 引数を解析する]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [argparse.Namespace: 解析結果]
# }
def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    return build_parser().parse_args(argv)


# {
#   責務: [_write_doc: 一つのCONTEXT.mdを原子的に書く]
#   処理: [1: 親フォルダを作る; 2: 同じフォルダの一時ファイル経由で置き換える]
#   引数: [target: 保存先; text: 書く本文]
#   戻り値: [None: 保存先を書く。失敗はOSError]
# }
def _write_doc(target: Path, text: str) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    atomic_write_text(target, text, encoding="utf-8")


# {
#   責務: [_operation: CONTEXT.mdの検査または書込みを行い、要約を返す（run_mutationから呼ぶ）]
#   処理: [1: 保存先と--outputが重ならないか確かめる; 2: --checkなら古いものを分類つきの失敗にする; 3: dry-runは予定だけ、通常は各ファイルを書く]
#   引数: [args: 解析済み引数; progress: 処理位置と変更対象の記録]
#   戻り値: [tuple: 要約・説明・警告]
# }
def _operation(args: argparse.Namespace, progress: CliProgress):
    docs = planned_docs(ROOT)
    ensure_output_separate(args.output, [target for _, target, _ in docs])
    progress.output_checked = True
    summary = {"examined": len(docs)}
    if args.check:
        stale = [relative for relative, target, expected in docs if _is_stale(target, expected)]
        if stale:
            raise CliFailure(
                "stale-context",
                ExitCode.VALIDATION,
                "CONTEXT.mdが無いか古いです: "
                + ", ".join(f"{relative}/CONTEXT.md" for relative in stale)
                + "。python -m scripts.tools.context_docs で再生成してください",
            )
        return summary, "CONTEXT DOCS: PASS", []
    for _relative, target, expected in docs:
        progress.current = target
        if args.dry_run:
            progress.changed.append(target)
        else:
            progress.record_write(target, lambda path=target, text=expected: _write_doc(path, text))
    if args.dry_run:
        return summary, f"CONTEXT DOCS: WOULD GENERATE ({len(docs)})", []
    return summary, f"CONTEXT DOCS: GENERATED ({len(docs)})", []


# {
#   責務: [main: CONTEXT.mdの検査・生成をCLIから実行し、結果を終了コードへ反映する]
#   処理: [1: 引数を解析し、--checkと--dry-runの同時指定を使い方の誤りにする; 2: run_mutationで検査または書込みを行う]
#   引数: [argv: CLI引数。Noneならプロセスの引数]
#   戻り値: [int: 成功0、古い・無いCONTEXT.mdは1、使い方の誤りと出力先の重なりは2]
# }
def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.check and args.dry_run:
        parser.error("--check と --dry-run は同時に指定できません（--checkは書かないため）")
    return run_mutation("context-docs", args, lambda progress: _operation(args, progress))


if __name__ == "__main__":
    configure_console_streams()
    raise SystemExit(main())
