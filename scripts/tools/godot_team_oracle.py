"""公開チームをPython正本で照合し、Godot用の参照fixtureを実行ログへ生成します。"""

from __future__ import annotations

import subprocess
from hashlib import sha256
from pathlib import Path

from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR
from scripts.tools.godot_team_contract import build_contract, check_contract
from scripts.tools.godot_team_oracle_repository import GodotTeamOracleRepository
from scripts.tools.godot_team_reference_builder import GodotTeamReferenceBuilder
from scripts.tools.godot_team_synthetic_cases import GodotTeamSyntheticCases


# {
#   責務: [public_team_paths: Git追跡済み公開チームの読取対象を選びます]
#   処理: [1: Gitからteamsの追跡一覧を読みます; 2: 非JSONと私有参考データを除外してパス順に整列します]
#   引数: []
#   戻り値: [list: 公開原本のパス。Git読込失敗は伝播し、未追跡ファイルを含めません]
# }
def public_team_paths() -> list[Path]:
    # GitのNUL区切りを使い、空白・日本語名を壊さず参考フォルダを公開対象から外します。
    result = subprocess.run(
        ["git", "ls-files", "-z", "--", "teams"], cwd=PROJECT_ROOT,
        capture_output=True, check=True, encoding="utf-8",
    )
    return sorted(
        PROJECT_ROOT / name for name in result.stdout.split("\0")
        if name.endswith(".json") and "カルチョビット" not in Path(name).parts
    )


# {
#   責務: [reference_case: 既存APIから一ケースのPython期待値生成へ接続します]
#   処理: [1: 今回の正本契約で変換器を作ります; 2: 入力と出所を変換器へ渡します]
#   引数: [payload: 外部JSON値; source: 原本相対パスまたは合成識別子]
#   戻り値: [dict: 元入力と成否、正常なら正規化期待値を持つケースです]
# }
def reference_case(payload: object, source: str) -> dict:
    # 単独呼出しは定義を毎回導出し、古いプロセス全体キャッシュは追加しません。
    return GodotTeamReferenceBuilder(build_contract()).build_case(payload, source)


# {
#   責務: [synthetic_cases: 既存APIから107ケースの合成入力・期待値生成へ接続します]
#   処理: [1: この生成単位の契約と変換器を作ります; 2: 合成ケースの構築順へ接続します]
#   引数: [seed: 有効な元チーム]
#   戻り値: [list: 旧スケール・別名・編成・不正入力を含む従来順のケースです]
# }
def synthetic_cases(seed: dict) -> list[dict]:
    # ケースごとのAST再解析とファイル読込を避け、更新単位は一呼出しだけにします。
    contract = build_contract()
    builder = GodotTeamReferenceBuilder(contract)
    return GodotTeamSyntheticCases(contract, builder).build_cases(seed)


# {
#   責務: [file_fingerprints: 原本不変の検査に使うSHA-256を読み取ります]
#   処理: [1: 指定ファイルのバイト列をハッシュ化します]
#   引数: [paths: 照合する元ファイル一覧]
#   戻り値: [dict: パス文字列とSHA-256の対応。欠落・読込失敗は伝播します]
# }
def file_fingerprints(paths: list[Path]) -> dict[str, str]:
    # JSON表記やBOMも含め、意味が同じでも原本バイトの変更を検出します。
    return {str(path): sha256(path.read_bytes()).hexdigest() for path in paths}


# {
#   責務: [write_oracle: 鮮度確認・読込・期待値生成・隔離保存の順を指揮し、原本不変を照合します]
#   処理: [1: 契約と公開対象を確認して原本ハッシュを保持します; 2: 各専用クラスで読込・ケース生成・保存を行います; 3: 成否にかかわらず原本を照合します]
#   引数: []
#   戻り値: [tuple: 完了したoracleのパスと原本ハッシュ。前提不足や実行失敗は伝播します]
# }
def write_oracle() -> tuple[Path, dict[str, str]]:
    # 古い契約を自動上書きせず、追跡対象のない正常な空fixtureも作りません。
    if not check_contract():
        raise ValueError("Godot contract is stale; regenerate explicitly with godot_team_contract --write")
    paths = public_team_paths()
    if not paths:
        raise ValueError("No tracked public teams available for Godot parity")
    before = file_fingerprints(paths)
    try:
        # I/Oや変換をここで実装せず、同じ契約スナップショットで一括生成を指揮します。
        repository = GodotTeamOracleRepository(PROJECT_ROOT / "teams", USER_LOG_DIR / "godot/team_parity")
        contract = build_contract()
        builder = GodotTeamReferenceBuilder(contract)
        sources = repository.read_sources(paths)
        cases = [builder.build_case(row["payload"], row["file"]["source"]) for row in sources]
        files = [row["file"] for row in sources]
        seed = next((case["payload"] for case in cases if case["valid"]), None)
        if seed is None:
            raise ValueError("No valid tracked public team available for Godot parity")
        cases.extend(GodotTeamSyntheticCases(contract, builder).build_cases(seed))
        return repository.write_fixture(cases, files, seed), before
    finally:
        # runnerへ戻る前の読込・変換・書込失敗も原本保護の対象です。
        assert_sources_unchanged(before)


# {
#   責務: [assert_sources_unchanged: 保持したハッシュと現在の原本バイトを照合します]
#   処理: [1: 同じパスの現在ハッシュを読みます; 2: 違いがあれば検査を失敗させます]
#   引数: [before: 生成前に保持したパスとハッシュの対応]
#   戻り値: [None: 不変なら終了。変更はValueError、欠落・読込失敗は伝播します]
# }
def assert_sources_unchanged(before: dict[str, str]) -> None:
    # 正常終了と例外終了のどちらでも、原本変更を成功扱いしません。
    after = file_fingerprints([Path(path) for path in before])
    if before != after:
        raise ValueError("Godot parity test modified a source team file")
