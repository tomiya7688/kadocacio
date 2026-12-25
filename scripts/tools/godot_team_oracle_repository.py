from __future__ import annotations

import json
import os
import tempfile
from copy import deepcopy
from pathlib import Path


# {
#   責務: [GodotTeamOracleRepository: 公開チームの読込と隔離した参照fixtureのファイル入出力を担当します]
#   フィールド: [_team_root: 読取対象のteamsルート; _output_root: 実行ごとのfixtureを格納するGit管理外のログ親]
# }
class GodotTeamOracleRepository:
    # {
    #   責務: [__init__: 原本の読取ルートとfixtureの保存ルートを保持します]
    #   処理: [1: 呼び出し元が選んだ二つのルートを保持します]
    #   引数: [team_root: 原本のルート; output_root: 検証用ログの親ディレクトリ]
    #   戻り値: [None: この段階ではディレクトリやファイルを作りません]
    # }
    def __init__(self, team_root: Path, output_root: Path):
        # PROJECT_ROOT等の正本パスは入口で解決し、ここでは再計算しません。
        self._team_root = team_root
        self._output_root = output_root

    # {
    #   責務: [read_sources: 指定した公開チームをBOM対応で読み、出所情報と共に返します]
    #   処理: [1: 各パスをteams内の相対出所へ変換します; 2: JSON値と元ファイルの照合情報を読みます]
    #   引数: [paths: Git追跡済み公開チームのパス一覧]
    #   戻り値: [list: payloadとfileを持つ読込値。原本への書込はせず、読込・JSON失敗は伝播します]
    # }
    def read_sources(self, paths: list[Path]) -> list[dict]:
        sources = []
        for path in paths:
            # root外を相対化で拒否し、読込成否の判定はReferenceBuilderへ分離します。
            source = path.relative_to(self._team_root).as_posix()
            sources.append(
                {
                    "payload": json.loads(path.read_text(encoding="utf-8-sig")),
                    "file": {"path": str(path), "root": str(self._team_root), "source": source},
                }
            )
        return sources

    # {
    #   責務: [write_fixture: 一実行専用の領域へ全fixtureを書き、完了したoracleだけを公開します]
    #   処理: [1: 衝突しない新しいログ領域を確保します; 2: 全本文を直列化します; 3: カタログを書いてからoracleを公開します]
    #   引数: [cases: 変換済みケース; files: 原本の照合情報; seed: カタログ用の有効チーム]
    #   戻り値: [Path: 完了したoracle.json。失敗は伝播し、以前の実行結果は上書きしません]
    # }
    def write_fixture(self, cases: list[dict], files: list[dict], seed: dict) -> Path:
        # 固定パスを使い回さず、並行検査と以前の入力を隔離します。
        self._output_root.mkdir(parents=True, exist_ok=True)
        output = Path(tempfile.mkdtemp(prefix="run-", dir=self._output_root))
        fixture_root = output / "teams"
        contents = self._fixture_contents(cases, files, seed, fixture_root)
        (fixture_root / "nested").mkdir(parents=True)
        # 全本文の変換に成功してから書きます。失敗した実行の部分ファイルは診断用に残します。
        for relative_path, text in contents.items():
            if relative_path != "oracle.json":
                (output / relative_path).write_text(text, encoding="utf-8")
        return self._publish_oracle(output, contents["oracle.json"])

    # {
    #   責務: [_fixture_contents: カタログとoracleの本文をファイルI/Oなしで準備します]
    #   処理: [1: カタログ専用IDを種チームのコピーへ設定します; 2: 日本語・BOM・不正JSONの本文と全oracleを直列化します]
    #   引数: [cases: 参照ケース; files: 原本照合情報; seed: 有効チーム; fixture_root: カタログ出力先]
    #   戻り値: [dict: 出力相対パスから本文への対応。非標準数値等は書込前に拒否します]
    # }
    @staticmethod
    def _fixture_contents(cases: list[dict], files: list[dict], seed: dict, fixture_root: Path) -> dict[str, str]:
        fixture_payload = deepcopy(seed)
        fixture_payload["チームID"] = "team:fixture"
        fixture_payload["チームID別名"] = ["json:old.json", "json:old.json", None]
        # 直列化に失敗しても、既存実行の本文やカタログへ変更は戻りません。
        team_text = json.dumps(fixture_payload, ensure_ascii=False, allow_nan=False)
        oracle_text = json.dumps(
            {"cases": cases, "files": files, "catalog_root": str(fixture_root)}, ensure_ascii=False, allow_nan=False
        )
        return {
            "teams/nested/good.json": "\ufeff" + team_text,
            "teams/invalid.json": '{"選手一覧": [}',
            "teams/duplicate.json": team_text,
            "oracle.json": oracle_text,
        }

    # {
    #   責務: [_publish_oracle: 最終本文を原子的な置換でoracle.jsonとして公開します]
    #   処理: [1: 同じフォルダの一意な一時ファイルへ最終本文を書きます; 2: 完了後だけ対象へ置換します; 3: 失敗時は一時ファイルを消し、既存のoracle.jsonを残します]
    #   引数: [output: 今回だけのログ領域; text: 直列化済みの最終本文]
    #   戻り値: [Path: 公開済み本文。書込・置換失敗では正常oracleを作りません]
    # }
    @staticmethod
    def _publish_oracle(output: Path, text: str) -> Path:
        destination = output / "oracle.json"
        # 固定名の一時ファイルを避けるため、同じフォルダに一意な名前を排他的に作ります。
        # cli_atomic_write を使わないのは、既存の試験が一時本文の書込み（Path.write_text）へ故障を注入するためです。
        descriptor, name = tempfile.mkstemp(prefix="oracle.json.", suffix=".tmp", dir=output)
        os.close(descriptor)
        temporary = Path(name)
        try:
            # 完了マーカーとなる本文だけは部分書込を正常ファイルとして見せません。
            temporary.write_text(text, encoding="utf-8")
            os.replace(temporary, destination)
        finally:
            temporary.unlink(missing_ok=True)
        return destination
