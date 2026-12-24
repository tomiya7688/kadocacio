"""旧版・不正CA・配布形態・未対応系列の誤合格を検査する。"""

import base64
import hashlib
import io
import json
import os
import ssl
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

from scripts.tools.python_trust_check import PythonTrustCheck
from scripts.tools.python_trust_check import main as trust_check_main


# {
#   責務: [PythonTrustCheckTests: 既知ルートとツール版・系列の誤合格を検出する]
#   フィールド: []
# }
class PythonTrustCheckTests(unittest.TestCase):
    # {
    #   責務: [test_versions_fail_closed: 数値の順序と旧版・不明版・開発版の拒否を確認する]
    #   処理: [1: 下限の前後と不正表記を比較する]
    #   引数: []
    #   戻り値: [None: 不明な版や古い版の誤合格は試験失敗]
    # }
    def test_versions_fail_closed(self):
        # 文字列なら逆転する26.10も、数値として比較する。
        for version, expected in (
            ("26.2.2", True),
            ("26.10", True),
            ("26.2.1", False),
            ("unknown", False),
            ("26.2.2rc1", False),
        ):
            with self.subTest(version=version):
                self.assertEqual(PythonTrustCheck.version_is_supported(version, "26.2.2"), expected)

    # {
    #   責務: [test_cpython_tls_uses_series_minimum: 公式修正版の系列別下限と適用範囲を確認する]
    #   処理: [1: 各系列の下限とその直前を比較する; 2: 開発版と未確認の実装・系列を拒否する]
    #   引数: []
    #   戻り値: [None: 既知の修正版の誤拒否や未確認ランタイムの誤合格は試験失敗]
    # }
    def test_cpython_tls_uses_series_minimum(self):
        checker = PythonTrustCheck()
        # 他系列のパッチ番号が現在の系列へ流用されないよう、系列ごとに境界を照合する。
        for minor, minimum in ((11, 18), (12, 16), (13, 18), (14, 10), (15, 2)):
            for micro, expected, status in (
                (minimum - 1, False, "below_minimum"),
                (minimum, True, "ok"),
                (minimum + 1, True, "ok"),
            ):
                version = SimpleNamespace(major=3, minor=minor, micro=micro, releaselevel="final")
                with self.subTest(version=version), patch.object(sys, "version_info", version):
                    report = checker.cpython_tls_report()
                    self.assertEqual(report["minimum"], f"3.{minor}.{minimum}")
                    self.assertEqual(report["ok"], expected)
                    self.assertEqual(report["status"], status)

        # 公式案内で下限を確認していない系列（3.10など）は、版番号が十分でも合格にしない。
        for minor in (10, 16):
            version = SimpleNamespace(major=3, minor=minor, micro=99, releaselevel="final")
            with self.subTest(unsupported_minor=minor), patch.object(sys, "version_info", version):
                report = checker.cpython_tls_report()
                self.assertIsNone(report["minimum"])
                self.assertFalse(report["ok"])
                self.assertEqual(report["status"], "unsupported_series")

        # 先行リリースや別実装は、同じ版番号でもCPython安定版の根拠を適用しない。
        for name, minor, releaselevel in (
            ("cpython", 10, "final"),
            ("cpython", 16, "final"),
            ("cpython", 13, "candidate"),
            ("pypy", 13, "final"),
        ):
            version = SimpleNamespace(major=3, minor=minor, micro=99, releaselevel=releaselevel)
            with (
                self.subTest(implementation=name, version=version),
                patch.object(sys, "implementation", SimpleNamespace(name=name)),
                patch.object(sys, "version_info", version),
            ):
                self.assertFalse(checker.cpython_tls_report()["ok"])

    # {
    #   責務: [test_legacy_runtime_fails_with_valid_cas: CA合格時も旧CPythonが診断で失敗することを確認する]
    #   処理: [1: 実行形態ごとに旧版と正常CAを用意する; 2: CLI終了値と各診断を確認する]
    #   引数: []
    #   戻り値: [None: 旧CPythonの誤合格やCA結果の混同は試験失敗]
    # }
    def test_legacy_runtime_fails_with_valid_cas(self):
        # CAの合格と旧版の失敗が、ソース・配布物の双方で個別に出力されることを確認する。
        version = SimpleNamespace(major=3, minor=10, micro=11, releaselevel="final")
        for frozen in (False, True):
            output = io.StringIO()
            with (
                self.subTest(frozen=frozen),
                patch.object(sys, "frozen", frozen, create=True),
                patch.object(sys, "version_info", version),
                patch.object(PythonTrustCheck, "bundle_report", return_value={"ok": True}),
                patch.object(PythonTrustCheck, "system_store_report", return_value={"ok": True}),
                patch.object(PythonTrustCheck, "package_report", return_value={"ok": True}),
                redirect_stdout(output),
            ):
                self.assertEqual(trust_check_main([]), 1)
            report = json.loads(output.getvalue())
            self.assertFalse(report["checks"]["cpython_tls"]["ok"])
            self.assertTrue(report["checks"]["certifi"]["ok"])
            self.assertFalse(report["ok"])

    # {
    #   責務: [test_ca_inventory_rejects_empty_and_removed_root: 空ストアと実DERの対象ハッシュを拒否する]
    #   処理: [1: 空のCAを拒否する; 2: 同じDERハッシュだけを除去対象と判定する]
    #   引数: []
    #   戻り値: [None: 空ストアの合格や対象DERの見逃しは試験失敗]
    # }
    def test_ca_inventory_rejects_empty_and_removed_root(self):
        checker = PythonTrustCheck()
        context = Mock()
        context.get_ca_certs.return_value = []
        self.assertFalse(checker.ca_summary(context)["ok"])
        # 証明書名・PEMコメントを使わず、SSLから得たDERを判定対象とする。
        context.get_ca_certs.return_value = [b"test removed certificate"]
        fingerprint = hashlib.sha256(context.get_ca_certs.return_value[0]).hexdigest()
        with patch.object(checker, "REMOVED_ROOT_SHA256", fingerprint):
            report = checker.ca_summary(context)
            self.assertTrue(report["removed_root_present"])
            self.assertFalse(report["ok"])
        context.get_ca_certs.assert_called_with(binary_form=True)

    # {
    #   責務: [test_missing_or_invalid_bundle_is_not_safe: 未導入・不在・不正CAを失敗として返す]
    #   処理: [1: import失敗を検査する; 2: 不正PEMと存在しない実パスを検査する]
    #   引数: []
    #   戻り値: [None: 読込失敗を合格に置き換えると試験失敗]
    # }
    def test_missing_or_invalid_bundle_is_not_safe(self):
        checker = PythonTrustCheck()
        with patch("scripts.tools.python_trust_check.importlib.import_module", side_effect=ModuleNotFoundError("certifi")):
            self.assertFalse(checker.bundle_report("certifi", "2026.10.19")["ok"])
        # 実SSLのPEM解析を使い、単なる文字列の存在確認にはしない。
        with tempfile.TemporaryDirectory(prefix="kadocalcio-trust-") as directory:
            bundle = Path(directory) / "cacert.pem"
            module = SimpleNamespace(__version__="2026.10.23", where=Mock(return_value=bundle))
            with patch("scripts.tools.python_trust_check.importlib.import_module", return_value=module):
                self.assertFalse(checker.bundle_report("certifi", "2026.10.19")["ok"])
                bundle.write_text("not a certificate", encoding="ascii")
                self.assertFalse(checker.bundle_report("certifi", "2026.10.19")["ok"])

    # {
    #   責務: [test_valid_bundle_still_requires_supported_version: 実CAの一致とCA配布版の下限を両方確認する]
    #   処理: [1: インストール済みCAを実SSLで読む; 2: 同じCAでも旧版メタデータなら拒否する]
    #   引数: []
    #   戻り値: [None: CAの存在だけによる旧版の誤合格やファイルSHAの誤記録は試験失敗]
    # }
    def test_valid_bundle_still_requires_supported_version(self):
        import certifi

        # 実データを利用し、SSLContextの解析成功経路も検証する。
        bundle = Path(certifi.where()).resolve()
        module = SimpleNamespace(__version__="2026.10.23", where=Mock(return_value=bundle))
        # 導入済みcertifiの版や内容に依存せず、構造と版の判定だけを試す。
        with (
            patch("scripts.tools.python_trust_check.importlib.import_module", return_value=module),
            patch.object(PythonTrustCheck, "REMOVED_ROOT_SHA256", "0" * 64),
        ):
            report = PythonTrustCheck().bundle_report("certifi", "2026.10.19")
            self.assertTrue(report["ok"])
            self.assertEqual(report["sha256"], hashlib.sha256(bundle.read_bytes()).hexdigest())
            module.__version__ = "2026.10.18"
            self.assertFalse(PythonTrustCheck().bundle_report("certifi", "2026.10.19")["ok"])

    # {
    #   責務: [test_lazy_capath_cannot_hide_a_removed_root: 読込済みCAが正常でも遅延CAの対象残存と列挙失敗を拒否する]
    #   処理: [1: 別の実証明書をハッシュ名ファイルへ置く; 2: 未読込の対象CAと読取失敗を検出する]
    #   引数: []
    #   戻り値: [None: SSLContextの既存一覧だけによる誤合格や列挙不能の合格は試験失敗]
    # }
    def test_lazy_capath_cannot_hide_a_removed_root(self):
        import certifi

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cafile=certifi.where())
        first, second = context.get_ca_certs(binary_form=True)[:2]
        loaded = Mock()
        loaded.get_ca_certs.return_value = [first]
        checker = PythonTrustCheck()
        with tempfile.TemporaryDirectory(prefix="kadocalcio-capath-") as directory:
            paths = ssl.DefaultVerifyPaths(None, directory, "KADOCALCIO_TEST_CA_FILE", "", "KADOCALCIO_TEST_CA_DIR", directory)
            entry = Path(directory) / "1234abcd.0"
            # PEM外の日本語コメントも含め、実SSLで解析可能な証明書を使う。
            entry.write_text("# 日本語コメント\n" + ssl.DER_cert_to_PEM_cert(second), encoding="utf-8")
            with (
                patch.object(checker, "REMOVED_ROOT_SHA256", hashlib.sha256(second).hexdigest()),
                patch("scripts.tools.python_trust_check.ssl.create_default_context", return_value=loaded),
                patch("scripts.tools.python_trust_check.ssl.get_default_verify_paths", return_value=paths),
            ):
                report = checker.system_store_report()
                self.assertFalse(report["removed_root_present"])
                self.assertFalse(report["ok"])
                self.assertEqual(report["capath"]["directories"][0]["removed_root_files"], [str(entry)])
                # インデックス外のファイルは対象外で、正常な遅延CAは合格できる。
                (Path(directory) / "unhashed.pem").write_text("not an indexed CA", encoding="ascii")
                entry.write_text(ssl.DER_cert_to_PEM_cert(first), encoding="ascii")
                self.assertTrue(checker.system_store_report()["ok"])
                # 明示パスの不在・空要素は、既定ディレクトリ不在の適用外扱いに混ぜない。
                with patch.dict(os.environ, {paths.openssl_capath_env: str(Path(directory) / "missing")}):
                    self.assertFalse(checker.system_store_report()["ok"])
                with patch.dict(os.environ, {paths.openssl_capath_env: directory + os.pathsep}):
                    self.assertFalse(checker.system_store_report()["ok"])
                with patch.dict(os.environ, {paths.openssl_capath_env: ""}):
                    self.assertFalse(checker.system_store_report()["ok"])
                with patch.object(Path, "iterdir", side_effect=PermissionError("unreadable CA directory")):
                    self.assertFalse(checker.system_store_report()["ok"])

    # {
    #   責務: [test_bad_capath_files_do_not_hide_later_removed_roots: 不正CAや読取失敗の後も対象ルートを診断に残す]
    #   処理: [1: 不正PEM・読取不能・対象ルートの順にファイルを準備する; 2: エラーと後続の照合結果を確認する]
    #   引数: []
    #   戻り値: [None: 走査の中断・エラー欠落・対象ルートの欠落は試験失敗]
    # }
    def test_bad_capath_files_do_not_hide_later_removed_roots(self):
        import certifi

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cafile=certifi.where())
        certificate = context.get_ca_certs(binary_form=True)[0]
        checker = PythonTrustCheck()
        with tempfile.TemporaryDirectory(prefix="kadocalcio-capath-errors-") as directory:
            invalid, missing, target = (Path(directory) / f"{number:08x}.0" for number in (1, 2, 3))
            invalid.write_text("invalid PEM", encoding="ascii")
            target.write_text(ssl.DER_cert_to_PEM_cert(certificate), encoding="ascii")
            paths = ssl.DefaultVerifyPaths(None, directory, "KADOCALCIO_TEST_CA_FILE", "", "KADOCALCIO_TEST_CA_DIR", directory)
            # 列挙後に消えたファイルも再現し、ディレクトリの列挙順に依存させない。
            with (
                patch.object(Path, "iterdir", return_value=iter((invalid, missing, target))),
                patch.object(checker, "REMOVED_ROOT_SHA256", hashlib.sha256(certificate).hexdigest()),
            ):
                report = checker.capath_report(paths)
            self.assertFalse(report["ok"])
            item = report["directories"][0]
            self.assertEqual(item["removed_root_files"], [str(target)])
            self.assertEqual(item["checked_files"], 1)
            self.assertEqual(len(item["errors"]), 2)
            self.assertIn(str(invalid), item["errors"][0])
            self.assertIn(str(missing), item["errors"][1])

    # {
    #   責務: [test_pem_fingerprints_do_not_depend_on_ca_filter: CA一覧から除外される証明書も実DERで照合する]
    #   処理: [1: 実PEMと空のCA一覧を準備する; 2: 対象一致を拒否し非対象の有効ファイルを認める]
    #   引数: []
    #   戻り値: [None: 空ファイルとの混同・CA属性による対象見逃し・certifiの空CA許容は試験失敗]
    # }
    def test_pem_fingerprints_do_not_depend_on_ca_filter(self):
        import certifi

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cafile=certifi.where())
        certificate = context.get_ca_certs(binary_form=True)[0]
        filtered = Mock()
        filtered.get_ca_certs.return_value = []
        checker = PythonTrustCheck()
        with tempfile.TemporaryDirectory(prefix="kadocalcio-ca-filter-") as directory:
            entry = Path(directory) / "1234abcd.0"
            entry.write_text(ssl.DER_cert_to_PEM_cert(certificate), encoding="ascii")
            with patch("scripts.tools.python_trust_check.ssl.SSLContext", return_value=filtered):
                with patch.object(checker, "REMOVED_ROOT_SHA256", hashlib.sha256(certificate).hexdigest()):
                    self.assertFalse(checker.ca_file_report(entry)["ok"])
                # 合格側は一致しない対象値にして、導入済みcertifiの内容に依存させない。
                with patch.object(checker, "REMOVED_ROOT_SHA256", "0" * 64):
                    report = checker.ca_file_report(entry)
                self.assertTrue(report["ok"])
                self.assertEqual((report["ca_count"], report["certificate_count"]), (0, 1))
                module = SimpleNamespace(__version__="2026.10.23", where=Mock(return_value=entry))
                with patch("scripts.tools.python_trust_check.importlib.import_module", return_value=module):
                    self.assertFalse(checker.bundle_report("certifi", "2026.10.19")["ok"])

    # {
    #   責務: [test_installed_optional_tool_must_be_current: 任意ツールも存在するなら旧版を拒否する]
    #   処理: [1: 不在の任意ツールを適用外とする; 2: 存在する旧版を拒否する]
    #   引数: []
    #   戻り値: [None: uv等の旧版の誤合格は試験失敗]
    # }
    def test_installed_optional_tool_must_be_current(self):
        from importlib.metadata import PackageNotFoundError

        checker = PythonTrustCheck()
        with patch("scripts.tools.python_trust_check.importlib.metadata.version", side_effect=PackageNotFoundError("uv")):
            self.assertTrue(checker.package_report("uv", "0.13.4", optional=True)["ok"])
            self.assertFalse(checker.package_report("pip", "26.2.2")["ok"])
        with patch("scripts.tools.python_trust_check.importlib.metadata.version", return_value="0.13.3"):
            self.assertFalse(checker.package_report("uv", "0.13.4", optional=True)["ok"])

    # {
    #   責務: [test_store_and_cli_failures_stay_failures: ストア読込とCLI集約の失敗を隠さない]
    #   処理: [1: 実ストア読込例外を失敗として受ける; 2: CLIのJSONと終了1を確認する]
    #   引数: []
    #   戻り値: [None: ストア未確認や診断失敗の誤合格は試験失敗]
    # }
    def test_store_and_cli_failures_stay_failures(self):

        with patch(
            "scripts.tools.python_trust_check.ssl.create_default_context", side_effect=ssl.SSLError("unreadable store")
        ):
            self.assertFalse(PythonTrustCheck().system_store_report()["ok"])
        # JSONを読む運用でも終了コードだけを使うCIでも、失敗を検出できる。
        output = io.StringIO()
        with patch.object(PythonTrustCheck, "collect_report", return_value={"ok": False}), redirect_stdout(output):
            self.assertEqual(trust_check_main([]), 1)
        self.assertFalse(json.loads(output.getvalue())["ok"])

    # {
    #   責務: [test_cli_json_preserves_unicode_without_locale_dependency: 日本語を失わず出力コードページへの依存を除く]
    #   処理: [1: 日本語パスの診断を出力する; 2: ASCIIだけで表現されJSON再読込で復元されることを確認する]
    #   引数: []
    #   戻り値: [None: Windowsの文字コードによるデータ損失や不正JSONは試験失敗]
    # }
    def test_cli_json_preserves_unicode_without_locale_dependency(self):
        report = {"ok": True, "executable": "E:/日本語/python.exe"}
        output = io.StringIO()
        with patch.object(PythonTrustCheck, "collect_report", return_value=report), redirect_stdout(output):
            self.assertEqual(trust_check_main([]), 0)
        self.assertTrue(output.getvalue().isascii())
        self.assertEqual(json.loads(output.getvalue()), report)

    # {
    #   責務: [test_frozen_runtime_does_not_require_installer: 配布物にpipを要求せず実certifiは検査する]
    #   処理: [1: 配布実行属性で検査器を作る; 2: インストーラーを参照せずCA失敗を集約する]
    #   引数: []
    #   戻り値: [None: pipの必須化または配布CAの失敗見逃しは試験失敗]
    # }
    def test_frozen_runtime_does_not_require_installer(self):
        with patch.object(sys, "frozen", True, create=True):
            checker = PythonTrustCheck()
        # 偽の配布状態はCLIへ露出せず、試験内でのみ注入する。
        with (
            patch.object(checker, "package_report", side_effect=AssertionError("installer must not be used")),
            patch.object(checker, "bundle_report", return_value={"ok": False}) as bundle,
            patch.object(checker, "system_store_report", return_value={"ok": True}),
        ):
            self.assertFalse(checker.collect_report()["ok"])
            bundle.assert_called_once_with("certifi", "2026.10.19")

    # {
    #   責務: [test_unknown_argument_exits_with_usage_error: 引数誤りを終了コード2で拒否し、診断を実行しない]
    #   処理: [1: 未知の引数で入口を呼ぶ; 2: SystemExitの終了コードと診断の未実行を確認する]
    #   引数: []
    #   戻り値: [None: 引数誤りが合格扱いになるか診断を実行すると試験失敗]
    # }
    def test_unknown_argument_exits_with_usage_error(self):
        # 文書の「終了コード2は引数誤り」を裏付ける。引数を無視して診断を走らせない。
        with (
            patch.object(PythonTrustCheck, "collect_report", side_effect=AssertionError("must not run")),
            redirect_stdout(io.StringIO()),
            self.assertRaises(SystemExit) as usage,
        ):
            trust_check_main(["--unknown"])
        self.assertEqual(usage.exception.code, 2)

    # {
    #   責務: [test_symlink_loop_is_recorded_without_stopping_scan: 解決に失敗するCAを読込失敗として記録し後続を続ける]
    #   処理: [1: 循環リンクの解決失敗をresolveの差替えで再現する; 2: OSErrorへの変換と後続ファイルの照合を確認する; 3: 作成できる環境では実際の循環も試す]
    #   引数: []
    #   戻り値: [None: RuntimeErrorの漏出・後続の未走査・失敗の合格扱いは試験失敗]
    # }
    def test_symlink_loop_is_recorded_without_stopping_scan(self):
        import certifi

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cafile=certifi.where())
        certificate = context.get_ca_certs(binary_form=True)[0]
        checker = PythonTrustCheck()
        with tempfile.TemporaryDirectory(prefix="kadocalcio-symlink-loop-") as directory:
            loop, target = (Path(directory) / f"{number:08x}.0" for number in (1, 2))
            target.write_text(ssl.DER_cert_to_PEM_cert(certificate), encoding="ascii")
            # 解決に失敗する実体をディレクトリへ置き、列挙対象にする。
            loop.write_text("placeholder", encoding="ascii")
            paths = ssl.DefaultVerifyPaths(None, directory, "KADOCALCIO_TEST_CA_FILE", "", "KADOCALCIO_TEST_CA_DIR", directory)
            original_resolve = Path.resolve

            # 3.12以前の循環リンクは RuntimeError になるため、どの環境でもその例外を再現する。
            def loop_resolve(self, *args, **kwargs):
                if self == loop:
                    raise RuntimeError(f"Symlink loop from '{loop}'")
                return original_resolve(self, *args, **kwargs)

            with patch.object(Path, "resolve", loop_resolve), self.assertRaises(OSError):
                checker.ca_file_report(loop)
            with (
                patch.object(Path, "resolve", loop_resolve),
                patch.object(checker, "REMOVED_ROOT_SHA256", hashlib.sha256(certificate).hexdigest()),
            ):
                report = checker.capath_report(paths)
            item = report["directories"][0]
            self.assertFalse(report["ok"])
            self.assertEqual(item["checked_files"], 1)
            self.assertEqual(item["removed_root_files"], [str(target)])
            self.assertIn(str(loop), item["errors"][0])

            # 作成できる環境では実際の自己参照リンクでも同じく読込失敗として記録する。
            real_loop = Path(directory) / "0000000a.0"
            try:
                os.symlink(real_loop, real_loop)
            except OSError:
                real_loop_created = False
            else:
                real_loop_created = True
                with self.assertRaises(OSError):
                    checker.ca_file_report(real_loop)
            self.assertTrue(real_loop_created or not real_loop.is_symlink())

    # {
    #   責務: [test_trusted_pem_uses_only_the_certificate_der: 信頼付きPEMから証明書DERだけを取り出して照合する]
    #   処理: [1: 証明書DERの後ろに追加情報を付けたPEMを作る; 2: 既知ルートの照合に証明書DERだけを使うことを確認する]
    #   引数: []
    #   戻り値: [None: 信頼付きPEMの抽出失敗・追加情報を含めたハッシュ・既知ルートの見逃しは試験失敗]
    # }
    def test_trusted_pem_uses_only_the_certificate_der(self):
        import certifi

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cafile=certifi.where())
        certificate = context.get_ca_certs(binary_form=True)[0]
        # 証明書の後ろに続くCertAuxの代わりに、有効なSEQUENCEを追加する。
        # 公開CA証明書の複製であり秘密値ではない。CodeQLの名前判定を避けるため変数名を分けている。
        pem_text = self._pem_with_aux(certificate + b"\x30\x03\x02\x01\x01")
        checker = PythonTrustCheck()
        with tempfile.TemporaryDirectory(prefix="kadocalcio-pem-aux-") as directory:
            path = Path(directory) / "pem_with_aux.pem"
            path.write_text(pem_text, encoding="ascii")
            with patch.object(checker, "REMOVED_ROOT_SHA256", "0" * 64):
                report = checker.ca_file_report(path)
            self.assertTrue(report["ok"])
            self.assertEqual((report["certificate_count"], report["ca_count"]), (1, 1))
            with patch.object(checker, "REMOVED_ROOT_SHA256", hashlib.sha256(certificate).hexdigest()):
                self.assertTrue(checker.ca_file_report(path)["removed_root_present"])

    # {
    #   責務: [test_invalid_trusted_pem_still_fails: 壊れた信頼付きPEMと不正な長さのDERを失敗にする]
    #   処理: [1: 長さ・タグ・非最小の長さ・base64・閉じ忘れを順に作る; 2: いずれもValueErrorになることを確認する]
    #   引数: []
    #   戻り値: [None: 不正データが合格になると試験失敗]
    # }
    def test_invalid_trusted_pem_still_fails(self):
        checker = PythonTrustCheck()
        broken_der = {
            "length_exceeds_data": b"\x30\x82\x10\x00\x01\x02",
            "not_sequence": b"\x31\x03\x02\x01\x01",
            "non_minimal_length": b"\x30\x81\x03\x02\x01\x01",
            "one_byte": b"\x30",
            "indefinite_length": b"\x30\x80\x02\x01\x01\x00\x00",
            "too_many_length_bytes": b"\x30\x85\x00\x00\x00\x00\x01",
            "truncated_long_length": b"\x30\x82\x01",
            "truncated_short_length": b"\x30\x09\x02\x01",
        }
        bodies = {name: self._pem_with_aux(der) for name, der in broken_der.items()}
        bodies["invalid_base64"] = "-----BEGIN TRUSTED CERTIFICATE-----\n!!!!\n-----END TRUSTED CERTIFICATE-----\n"
        bodies["missing_end"] = "-----BEGIN TRUSTED CERTIFICATE-----\nMAMCAQE=\n"
        with tempfile.TemporaryDirectory(prefix="kadocalcio-pem-invalid-") as directory:
            for name, body in bodies.items():
                with self.subTest(case=name):
                    path = Path(directory) / f"{name}.pem"
                    path.write_text(body, encoding="ascii")
                    with self.assertRaises(ValueError):
                        checker.ca_file_report(path)

    # {
    #   責務: [test_capath_only_store_counts_hashed_cas: CAファイルが無くてもcapathの実CAで空ストアを判定する]
    #   処理: [1: CAを持たない既定ストアとcapathの実CAを用意する; 2: 実CAがある時は合格、両方0件と除去ルート残存は不合格を確認する]
    #   引数: []
    #   戻り値: [None: capath側のCAを無視する・両方0件を合格にする・除去ルートを見逃すと試験失敗]
    # }
    def test_capath_only_store_counts_hashed_cas(self):
        import certifi

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cafile=certifi.where())
        certificate = context.get_ca_certs(binary_form=True)[0]
        checker = PythonTrustCheck()
        with tempfile.TemporaryDirectory(prefix="kadocalcio-capath-only-") as directory:
            (Path(directory) / "1234abcd.0").write_text(ssl.DER_cert_to_PEM_cert(certificate), encoding="ascii")
            empty = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
            paths = ssl.DefaultVerifyPaths(None, directory, "KADOCALCIO_TEST_CA_FILE", "", "KADOCALCIO_TEST_CA_DIR", directory)
            with (
                patch("scripts.tools.python_trust_check.ssl.create_default_context", return_value=empty),
                patch("scripts.tools.python_trust_check.ssl.get_default_verify_paths", return_value=paths),
                patch.object(checker, "REMOVED_ROOT_SHA256", "0" * 64),
            ):
                report = checker.system_store_report()
                self.assertTrue(report["ok"])
                self.assertEqual(report["ca_count"], 0)
                self.assertEqual(report["capath_ca_count"], 1)
                with patch.object(checker, "REMOVED_ROOT_SHA256", hashlib.sha256(certificate).hexdigest()):
                    self.assertFalse(checker.system_store_report()["ok"])
            empty_dir = Path(directory) / "empty"
            empty_dir.mkdir()
            paths = ssl.DefaultVerifyPaths(
                None, str(empty_dir), "KADOCALCIO_TEST_CA_FILE", "", "KADOCALCIO_TEST_CA_DIR", str(empty_dir)
            )
            with (
                patch("scripts.tools.python_trust_check.ssl.create_default_context", return_value=empty),
                patch("scripts.tools.python_trust_check.ssl.get_default_verify_paths", return_value=paths),
            ):
                report = checker.system_store_report()
            self.assertFalse(report["ok"])
            self.assertEqual((report["ca_count"], report["capath_ca_count"]), (0, 0))

    # {
    #   責務: [_pem_with_aux: テスト用の信頼付きPEMを組み立てる（公開CA証明書の複製で、秘密値ではない）]
    #   処理: [1: DERをbase64で折り返す; 2: BEGIN/ENDのTRUSTED行で囲む]
    #   引数: [der: 証明書DERと追加情報を連結したバイト列]
    #   戻り値: [str: ASCIIの信頼付きPEM本文]
    # }
    @staticmethod
    def _pem_with_aux(der: bytes) -> str:
        body = base64.encodebytes(der).decode("ascii")
        return "-----BEGIN TRUSTED CERTIFICATE-----\n" + body + "-----END TRUSTED CERTIFICATE-----\n"

    # {
    #   責務: [test_capath_non_ca_certificate_is_not_counted: CA属性のない証明書だけのcapathを実CAとして数えない]
    #   処理: [1: 証明書1件を持つハッシュ名ファイルだけのcapathを用意する; 2: SSLが読み込むCAが0件のとき不合格になることを確認する]
    #   引数: []
    #   戻り値: [None: 非CA証明書を実CAとして数えて合格にすると試験失敗]
    # }
    def test_capath_non_ca_certificate_is_not_counted(self):
        import certifi

        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cafile=certifi.where())
        certificate = context.get_ca_certs(binary_form=True)[0]
        checker = PythonTrustCheck()
        # CA属性を持たない証明書は、SSLのCA一覧には現れず、ca_countは0になる。
        not_ca = Mock()
        not_ca.get_ca_certs.return_value = []
        with tempfile.TemporaryDirectory(prefix="kadocalcio-non-ca-") as directory:
            (Path(directory) / "1234abcd.0").write_text(ssl.DER_cert_to_PEM_cert(certificate), encoding="ascii")
            empty = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
            paths = ssl.DefaultVerifyPaths(None, directory, "KADOCALCIO_TEST_CA_FILE", "", "KADOCALCIO_TEST_CA_DIR", directory)
            with (
                patch("scripts.tools.python_trust_check.ssl.create_default_context", return_value=empty),
                patch("scripts.tools.python_trust_check.ssl.get_default_verify_paths", return_value=paths),
                patch("scripts.tools.python_trust_check.ssl.SSLContext", return_value=not_ca),
                patch.object(checker, "REMOVED_ROOT_SHA256", "0" * 64),
            ):
                report = checker.system_store_report()
            self.assertEqual(report["capath_ca_count"], 0)
            self.assertFalse(report["ok"])
