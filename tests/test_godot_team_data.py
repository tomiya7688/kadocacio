from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

from scripts.core.stat_scale import current_scale_metadata, normalize_player_stat
from scripts.tools import godot_team_contract as contract
from scripts.tools import godot_team_oracle as oracle
from scripts.tools import godot_team_oracle_repository as oracle_repository
from scripts.tools.godot_team_reference_builder import GodotTeamReferenceBuilder


# {
#   責務: [team_payload: 参照fixture生成の検査に使う最小の有効チームを作ります]
#   処理: [1: 現行スケール、GK一人とフィールド六人を新しい値で組み立てます]
#   引数: []
#   戻り値: [dict: 他の試験と可変値を共有しないチーム入力です]
# }
def team_payload() -> dict:
    # 実チームを読み書きせず、必要な正規化条件だけを持つ入力を使います。
    return {
        "能力値スケール": current_scale_metadata(),
        "チーム情報": {"チーム名": "テスト", "戦術への忠実さ": 30},
        "選手一覧": [
            {"名前": f"選手{i}", "ポジションX": i + 1, "ポジションY": 11 if i == 0 else 8}
            for i in range(7)
        ],
    }


# {
#   責務: [GodotTeamOracleTests: Python参照fixtureの生成・公開範囲・正規化・原本不変を検査します]
#   フィールド: []
# }
class GodotTeamOracleTests(unittest.TestCase):
    # {
    #   責務: [test_public_oracle_excludes_private_and_untracked_teams: 公開用の参照対象が追跡済みチームだけに限定されることを確認します]
    #   処理: [1: Gitの追跡一覧を模擬します; 2: 参考データと非JSONの除外・並び順・読取コマンドを確認します]
    #   引数: []
    #   戻り値: [None: 公開範囲やGitの呼出条件の相違を試験失敗へ反映します]
    # }
    def test_public_oracle_excludes_private_and_untracked_teams(self):
        # 接続先や実ファイルを変更せず、公開対象の選択だけを検査します。
        listing = "teams/z.json\0teams/カルチョビット/private.json\0teams/a.json\0teams/readme.md\0"
        with patch.object(oracle.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, listing, "")) as run:
            paths = oracle.public_team_paths()
        self.assertEqual(paths, [oracle.PROJECT_ROOT / "teams/a.json", oracle.PROJECT_ROOT / "teams/z.json"])
        self.assertEqual(run.call_args.args[0], ["git", "ls-files", "-z", "--", "teams"])
        self.assertTrue(run.call_args.kwargs["check"])

    # {
    #   責務: [test_reference_case_keeps_payload_and_normalizes_parameters: 参照ケースが元入力・ID・日本語別名・正規化能力を保持することを確認します]
    #   処理: [1: 拡張した正常入力を変換します; 2: IDと各正規化値・入力不変を確認します; 3: 不正入力の期待成否を確認します]
    #   引数: []
    #   戻り値: [None: 変換値・元入力・期待成否の違いを試験失敗へ反映します]
    # }
    def test_reference_case_keeps_payload_and_normalizes_parameters(self):
        # 正本の能力計算を別式で再実装せず、同じ正規化関数との対応を確認します。
        payload = team_payload()
        payload["チームID"] = "team:test"
        payload["チームID別名"] = ["json:case.json"]
        payload["選手一覧"][0].update({"Intelligence": 5500, "名前": "日本語", "Name": "ignored", "スキル": ["バナナシュート", "unknown"]})
        original = deepcopy(payload)
        result = oracle.reference_case(payload, "case.json")
        self.assertTrue(result["valid"])
        self.assertEqual(result["choice"]["id"], "team:test")
        self.assertEqual(result["choice"]["legacy_ids"], ["json:case.json"])
        self.assertEqual(result["choice"]["starters"][0]["name"], "日本語")
        self.assertEqual(result["parameters"][0]["stats"]["Intelligence"], normalize_player_stat(5500, 0))
        self.assertEqual(result["parameters"][0]["skills"], [contract.LEGACY_SKILL_ALIASES["バナナシュート"]])
        self.assertEqual(result["parameters"][0]["tactical_discipline"], 0.3)
        self.assertEqual(payload, original)
        for invalid in (None, [], {"選手一覧": []}):
            with self.subTest(invalid=invalid):
                self.assertFalse(oracle.reference_case(invalid, "bad.json")["valid"])

    # {
    #   責務: [test_path_id_equal_to_formal_id_adds_no_legacy_alias: パス由来IDが正式IDと同じ時に旧ID別名を重ねないことを確認します]
    #   処理: [1: 正式IDを持たない入力をパスから変換します; 2: IDと旧ID一覧が重複なしであることを確認します]
    #   引数: []
    #   戻り値: [None: IDや旧ID一覧の相違を試験失敗へ反映します]
    # }
    def test_path_id_equal_to_formal_id_adds_no_legacy_alias(self):
        # 正式IDがパス由来IDと同じ入力では、同じIDを旧IDとして追加しません。
        result = oracle.reference_case(team_payload(), "case.json")
        self.assertTrue(result["valid"])
        self.assertEqual(result["choice"]["id"], "json:case.json")
        self.assertEqual(result["choice"]["legacy_ids"], [])

    # {
    #   責務: [test_path_id_in_payload_aliases_is_not_duplicated: パス由来IDが既存の旧ID別名にある時に二重登録しないことを確認します]
    #   処理: [1: 正式IDと旧ID別名を持つ入力をパスから変換します; 2: 正式IDと旧ID一覧の重複なしを確認します]
    #   引数: []
    #   戻り値: [None: IDや旧ID一覧の重複を試験失敗へ反映します]
    # }
    def test_path_id_in_payload_aliases_is_not_duplicated(self):
        # 別名に既にあるパス由来IDは、一覧へもう一度追加しません。
        payload = team_payload()
        payload["チームID"] = "team:test"
        payload["チームID別名"] = ["json:case.json"]
        result = oracle.reference_case(payload, "case.json")
        self.assertTrue(result["valid"])
        self.assertEqual(result["choice"]["id"], "team:test")
        self.assertEqual(result["choice"]["legacy_ids"], ["json:case.json"])

    # {
    #   責務: [test_path_id_outside_aliases_is_added_once: パス由来IDが別名にない時に一度だけ旧IDとして追加されることを確認します]
    #   処理: [1: 正式IDと別名なしの入力をパスから変換します; 2: 旧ID一覧にパス由来IDが1件だけあることを確認します]
    #   引数: []
    #   戻り値: [None: 旧ID一覧の欠落や重複を試験失敗へ反映します]
    # }
    def test_path_id_outside_aliases_is_added_once(self):
        # 正式IDとパス由来IDが異なる時だけ、パス由来IDを旧IDとして追加します。
        payload = team_payload()
        payload["チームID"] = "team:test"
        result = oracle.reference_case(payload, "case.json")
        self.assertTrue(result["valid"])
        self.assertEqual(result["choice"]["id"], "team:test")
        self.assertEqual(result["choice"]["legacy_ids"], ["json:case.json"])

    # {
    #   責務: [test_synthetic_cases_cover_legacy_new_formation_and_invalid_inputs: 合成fixtureが能力スケール・自由編成・長文・不正入力を含むことを確認します]
    #   処理: [1: 合成ケースを作ります; 2: 代表条件の期待成否と長文・旧スケールを確認します; 3: 標準JSONへ直列化できることを確認します]
    #   引数: []
    #   戻り値: [None: ケースの欠落や非標準値を試験失敗へ反映します]
    # }
    def test_synthetic_cases_cover_legacy_new_formation_and_invalid_inputs(self):
        # 件数だけでなく、必要な境界条件が実際に含まれることを検査します。
        cases = oracle.synthetic_cases(team_payload())
        self.assertGreater(len(cases), 100)
        self.assertTrue(any(not row["valid"] for row in cases))
        self.assertTrue(next(row for row in cases if row["source"].endswith("formation-7-7.json"))["valid"])
        self.assertFalse(next(row for row in cases if row["source"].endswith("formation-6-1.json"))["valid"])
        self.assertTrue(any("能力値スケール" not in row["payload"] for row in cases if isinstance(row["payload"], dict)))
        long_case = next(row for row in cases if "japanese-precedence" in row["source"])
        self.assertGreater(len(long_case["choice"]["description"]), 10000)
        json.dumps(cases, allow_nan=False)

    # {
    #   責務: [test_fingerprints_detect_any_source_mutation: 原本の変更をハッシュ照合が検出することを確認します]
    #   処理: [1: 隔離ファイルの初期ハッシュを保持します; 2: 不変を確認してから本文を変更します; 3: 原本変更の拒否を確認します]
    #   引数: []
    #   戻り値: [None: 原本変更の見逃しを試験失敗へ反映します]
    # }
    def test_fingerprints_detect_any_source_mutation(self):
        # 実チームを壊さず、試験が作成したファイルだけを意図的に変更します。
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "team.json"
            source.write_text("{}", encoding="utf-8")
            before = oracle.file_fingerprints([source])
            oracle.assert_sources_unchanged(before)
            source.write_text("[]", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "modified"):
                oracle.assert_sources_unchanged(before)

    # {
    #   責務: [test_oracle_writes_only_ignored_fixtures_and_keeps_sources: fixture生成が原本を保持し、指定したログ領域だけへ出力することを確認します]
    #   処理: [1: 隔離した参照チームとログ先を用意します; 2: fixtureを生成します; 3: 原本ハッシュ・相対source・BOM入力・公開一覧を確認します]
    #   引数: []
    #   戻り値: [None: 原本変更や誤った出力・参照範囲を試験失敗へ反映します]
    # }
    def test_oracle_writes_only_ignored_fixtures_and_keeps_sources(self):
        # 公開ディレクトリや実行中のセーブは、生成の対象にも出力先にも使用しません。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "teams/nested/team.json"
            source.parent.mkdir(parents=True)
            source.write_text(json.dumps(team_payload(), ensure_ascii=False), encoding="utf-8-sig")
            with patch.object(oracle, "PROJECT_ROOT", root), patch.object(oracle, "USER_LOG_DIR", root / "logs"), patch.object(oracle, "public_team_paths", return_value=[source]):
                path, before = oracle.write_oracle()
            oracle.assert_sources_unchanged(before)
            fixture = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(fixture["files"][0]["source"], "nested/team.json")
            self.assertTrue(fixture["cases"][0]["valid"])
            self.assertTrue((Path(fixture["catalog_root"]) / "nested/good.json").read_bytes().startswith(b"\xef\xbb\xbf"))
            self.assertEqual(set(before), {str(source)})

    # {
    #   責務: [test_oracle_fails_closed_without_valid_reference_or_fresh_contract: 前提がない状態で参照fixtureを作らないことを確認します]
    #   処理: [1: 古い契約と追跡対象なしを拒否させます; 2: 全参照が無効の場合も生成前に拒否させます]
    #   引数: []
    #   戻り値: [None: 不完全な参照を正常fixtureにする経路を試験失敗へ反映します]
    # }
    def test_oracle_fails_closed_without_valid_reference_or_fresh_contract(self):
        # 失敗を正常な空fixtureへ置き換えず、明確な生成拒否を要求します。
        with patch.object(oracle, "check_contract", return_value=False), self.assertRaisesRegex(ValueError, "stale"):
            oracle.write_oracle()
        with patch.object(oracle, "public_team_paths", return_value=[]), self.assertRaisesRegex(ValueError, "No tracked"):
            oracle.write_oracle()
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "teams/bad.json"
            source.parent.mkdir()
            source.write_text("{}", encoding="utf-8")
            with patch.object(oracle, "PROJECT_ROOT", root), patch.object(oracle, "public_team_paths", return_value=[source]), self.assertRaisesRegex(ValueError, "No valid"):
                oracle.write_oracle()

    # {
    #   責務: [test_oracle_runs_do_not_share_output_files: 別の生成が既存の検査入力を上書きしないことを確認します]
    #   処理: [1: 隔離チームから二回生成します; 2: 出力パスの独立と初回本文の不変を確認します]
    #   引数: []
    #   戻り値: [None: 同時検査の入力共有や上書きを試験失敗へ反映します]
    # }
    def test_oracle_runs_do_not_share_output_files(self):
        # 同じログ親へ生成しても、先行検査が参照するファイルは変更しません。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "teams/team.json"
            source.parent.mkdir()
            source.write_text(json.dumps(team_payload()), encoding="utf-8")
            with patch.object(oracle, "PROJECT_ROOT", root), patch.object(oracle, "USER_LOG_DIR", root / "logs"), patch.object(oracle, "public_team_paths", return_value=[source]):
                first, _ = oracle.write_oracle()
                first_text = first.read_text(encoding="utf-8")
                second, _ = oracle.write_oracle()
            self.assertNotEqual(first, second)
            self.assertEqual(first.read_text(encoding="utf-8"), first_text)
            self.assertNotEqual(json.loads(first_text)["catalog_root"], json.loads(second.read_text(encoding="utf-8"))["catalog_root"])

    # {
    #   責務: [test_oracle_write_failure_does_not_publish_partial_result: 書込失敗が既存fixtureを壊さず、不完全なoracleを公開しないことを確認します]
    #   処理: [1: 正常な生成結果を保持します; 2: oracle本文の途中書込失敗を模擬します; 3: 元結果と原本確認・未公開状態を検査します]
    #   引数: []
    #   戻り値: [None: 既存結果の破損や部分本文の公開、失敗時の原本照合漏れを試験失敗へ反映します]
    # }
    def test_oracle_write_failure_does_not_publish_partial_result(self):
        # 実チームではなく一時領域だけへ、保存途中の異常を注入します。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "teams/team.json"
            source.parent.mkdir()
            source.write_text(json.dumps(team_payload()), encoding="utf-8")
            original_write = Path.write_text
            # {
            #   責務: [fail_oracle_write: 最終本文の書込だけを途中で失敗させます]
            #   処理: [1: oracleの本文なら一部を書いて拒否します; 2: その他のfixtureは通常どおり書きます]
            #   引数: [path: 保存先; text: 本文; args: 位置引数; kwargs: エンコードなどの指定]
            #   戻り値: [int: 通常書込の文字数。最終本文はPermissionErrorです]
            # }
            def fail_oracle_write(path, text, *args, **kwargs):
                # 公開前の一時本文にも同じ故障を注入し、実装方法に依存しません。
                if path.name.startswith("oracle.json"):
                    original_write(path, "partial", *args, **kwargs)
                    raise PermissionError("oracle write denied")
                return original_write(path, text, *args, **kwargs)

            with patch.object(oracle, "PROJECT_ROOT", root), patch.object(oracle, "USER_LOG_DIR", root / "logs"), patch.object(oracle, "public_team_paths", return_value=[source]):
                first, before = oracle.write_oracle()
                first_bytes = first.read_bytes()
                with patch.object(Path, "write_text", new=fail_oracle_write), patch.object(oracle, "assert_sources_unchanged", wraps=oracle.assert_sources_unchanged) as guard:
                    with self.assertRaisesRegex(PermissionError, "write denied"):
                        oracle.write_oracle()
                guard.assert_called_once_with(before)
            self.assertEqual(first.read_bytes(), first_bytes)
            self.assertEqual(list((root / "logs").rglob("oracle.json")), [first])

    # {
    #   責務: [test_oracle_checks_sources_even_when_input_reading_fails: 生成前の読込失敗でも原本の不変照合が走ることを確認します]
    #   処理: [1: 隔離した壊れたJSONを読みます; 2: 生成例外とfinallyによる照合を確認します]
    #   引数: []
    #   戻り値: [None: 入力読込エラー時の照合漏れを試験失敗へ反映します]
    # }
    def test_oracle_checks_sources_even_when_input_reading_fails(self):
        # 正常fixtureがない失敗経路も、ハッシュ取得後の保護対象です。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "teams/bad.json"
            source.parent.mkdir()
            source.write_text("{broken", encoding="utf-8")
            before = oracle.file_fingerprints([source])
            with patch.object(oracle, "PROJECT_ROOT", root), patch.object(oracle, "USER_LOG_DIR", root / "logs"), patch.object(oracle, "public_team_paths", return_value=[source]), patch.object(oracle, "assert_sources_unchanged", wraps=oracle.assert_sources_unchanged) as guard:
                with self.assertRaises(json.JSONDecodeError):
                    oracle.write_oracle()
                guard.assert_called_once_with(before)
            self.assertFalse((root / "logs").exists())

    # {
    #   責務: [test_case_builder_detaches_contract_and_outputs: 期待値変換器が入力契約・ケース間で可変値を共有しないことを確認します]
    #   処理: [1: 契約と変換器を用意して能力を計算します; 2: 外部契約と初回出力を変更します; 3: 次の出力と元入力の不変を確認します]
    #   引数: []
    #   戻り値: [None: 契約やケースの編集が別の変換へ漏れた場合は試験失敗です]
    # }
    def test_case_builder_detaches_contract_and_outputs(self):
        # 編集される定義をテスト間で共有せず、正本から独立した契約だけを変更します。
        definitions = oracle.build_contract()
        builder = GodotTeamReferenceBuilder(definitions)
        payload = team_payload()
        original = deepcopy(payload)
        first = builder.build_case(payload, "case.json")
        expected = deepcopy(first)
        definitions["stat_fallbacks"].clear()
        definitions["scale"]["player_default"] = 5500
        first["choice"]["starters"][0]["raw"]["Name"] = "edited"
        first["parameters"][0]["stats"].clear()
        self.assertEqual(builder.build_case(payload, "case.json"), expected)
        self.assertEqual(payload, original)

    # {
    #   責務: [test_batch_contract_is_built_once_and_refreshed_on_next_call: 一括生成の再読込削減と次回呼出しの定義更新を確認します]
    #   処理: [1: 合成ケース二回の導出回数を確認します; 2: 二回目の契約既定値の変更を結果と照合します]
    #   引数: []
    #   戻り値: [None: ケースごとの導出や呼出し間の古いキャッシュを試験失敗へ反映します]
    # }
    def test_batch_contract_is_built_once_and_refreshed_on_next_call(self):
        # 実際の能力関数は使用し、契約の既定値だけを二回目に差し替えます。
        first_contract = oracle.build_contract()
        second_contract = deepcopy(first_contract)
        second_contract["scale"]["player_default"] = 5000
        with patch.object(oracle, "build_contract", side_effect=[first_contract, second_contract]) as build:
            first = oracle.synthetic_cases(team_payload())
            second = oracle.synthetic_cases(team_payload())
        self.assertEqual(build.call_count, 2)
        self.assertEqual(len(first), 107)
        self.assertEqual(first[0]["parameters"][0]["stats"]["ShotPower"], normalize_player_stat(first_contract["scale"]["player_default"], 0))
        self.assertEqual(second[0]["parameters"][0]["stats"]["ShotPower"], normalize_player_stat(5000, 0))

    # {
    #   責務: [test_oracle_replace_failure_keeps_previous_fixture: 最後の公開処理が失敗しても既存入力と原本が保護されることを確認します]
    #   処理: [1: 一回目の正常結果を保持します; 2: 二回目の置換を拒否させます; 3: 既存本文・一時本文の除去・原本照合を確認します]
    #   引数: []
    #   戻り値: [None: 置換失敗による旧結果破損や一時本文の残存を試験失敗へ反映します]
    # }
    def test_oracle_replace_failure_keeps_previous_fixture(self):
        # 試験が作ったログだけへ障害を注入し、実ログや既存セーブは触りません。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "teams/team.json"
            source.parent.mkdir()
            source.write_text(json.dumps(team_payload()), encoding="utf-8")
            with patch.object(oracle, "PROJECT_ROOT", root), patch.object(oracle, "USER_LOG_DIR", root / "logs"), patch.object(oracle, "public_team_paths", return_value=[source]):
                first, before = oracle.write_oracle()
                original = first.read_bytes()
                with patch.object(oracle_repository.os, "replace", side_effect=PermissionError("replace denied")), patch.object(oracle, "assert_sources_unchanged", wraps=oracle.assert_sources_unchanged) as guard:
                    with self.assertRaisesRegex(PermissionError, "replace denied"):
                        oracle.write_oracle()
                    guard.assert_called_once_with(before)
            self.assertEqual(first.read_bytes(), original)
            self.assertEqual(list((root / "logs").rglob("oracle.json")), [first])
            self.assertEqual(list((root / "logs").rglob("oracle.json.tmp")), [])

    # {
    #   責務: [test_source_mutation_is_reported_even_after_generation_failure: 失敗経路でも原本変更を検出し、元の失敗原因も例外に残すことを確認します]
    #   処理: [1: 保存呼出しで試験原本を変更して失敗させます; 2: 原本変更の拒否と元例外を確認します]
    #   引数: []
    #   戻り値: [None: 生成失敗時の原本変更を見逃した場合は試験失敗です]
    # }
    def test_source_mutation_is_reported_even_after_generation_failure(self):
        # 原本を壊す操作は一時ファイルに限定し、検査の保護経路を確認します。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "teams/team.json"
            source.parent.mkdir()
            source.write_text(json.dumps(team_payload()), encoding="utf-8")
            # {
            #   責務: [mutate_then_fail: 試験原本の変更直後に生成失敗を注入します]
            #   処理: [1: 一時原本を変更します; 2: 生成例外を発生させます]
            #   引数: [args: fixture保存の引数]
            #   戻り値: [None: 常にRuntimeErrorで停止します]
            # }
            def mutate_then_fail(*args):
                # 本番チームではなく、この試験が所有する一時原本だけを書き換えます。
                source.write_text("{}", encoding="utf-8")
                raise RuntimeError("generation failed")

            with patch.object(oracle, "PROJECT_ROOT", root), patch.object(oracle, "USER_LOG_DIR", root / "logs"), patch.object(oracle, "public_team_paths", return_value=[source]), patch.object(oracle_repository.GodotTeamOracleRepository, "write_fixture", side_effect=mutate_then_fail):
                with self.assertRaisesRegex(ValueError, "modified") as raised:
                    oracle.write_oracle()
                self.assertIsInstance(raised.exception.__context__, RuntimeError)


if __name__ == "__main__":
    unittest.main()
