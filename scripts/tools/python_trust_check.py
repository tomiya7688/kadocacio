"""実行中Pythonのバージョンと実CAの既知ルートを読取専用で検査する。"""

from __future__ import annotations

import argparse
import base64
import hashlib
import importlib
import importlib.metadata
import json
import os
import re
import ssl
import sys
from pathlib import Path
from typing import ClassVar


# {
#   責務: [PythonTrustCheck: 実行中のCPython修正版・pip・certifiとCAの既知ルートを検査する]
#   フィールド: [frozen: 配布実行ファイルではインストーラーpipを検査対象にしない]
# }
class PythonTrustCheck:
    # certifiが除去したemSign ECC Root CA - G3のDER SHA-256。CAの名前では照合しない。
    REMOVED_ROOT_SHA256 = "86a1ecba089c4a8d3bbe2734c612ba341d813e043cf9e8a862cd5c57a36bbe6b"
    # 通常のCERTIFICATEと、OpenSSLの信頼付きPEM（TRUSTED CERTIFICATE）の1ブロックを囲む。
    CERTIFICATE_BLOCK_PATTERN = (
        rb"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----"
        rb"|-----BEGIN TRUSTED CERTIFICATE-----.*?-----END TRUSTED CERTIFICATE-----"
    )
    # CVE-2026-115557の中間CA鍵拒否を含む、Python公式案内の各系列の修正版。
    CPYTHON_TLS_MINIMUM_PATCH: ClassVar[dict[tuple[int, int], int]] = {
        (3, 11): 18,
        (3, 12): 16,
        (3, 13): 18,
        (3, 14): 10,
        (3, 15): 2,
    }

    # {
    #   責務: [__init__: 実行中の配布形態を保持する]
    #   処理: [1: PyInstallerの実行属性を読み取る]
    #   引数: []
    #   戻り値: [None: 設定・証明書・インストール状態は変更しない]
    # }
    def __init__(self):
        # CLIから配布形態を偽装するオプションは提供しない。
        self.frozen = bool(getattr(sys, "frozen", False))

    # {
    #   責務: [version_is_supported: 数値の安定版だけを下限と比較する]
    #   処理: [1: バージョン表記を検証する; 2: 数値の各桁を比較する]
    #   引数: [version: 実際の配布版; minimum: 必須の安定版]
    #   戻り値: [bool: 不明・開発版・古い版はFalse]
    # }
    @staticmethod
    def version_is_supported(version: str, minimum: str) -> bool:
        # 文字列比較による26.10と26.2の逆転や、開発版の合格を防ぐ。
        if not isinstance(version, str) or not re.fullmatch(r"\d+(?:\.\d+)*", version):
            return False
        return tuple(map(int, version.split("."))) >= tuple(map(int, minimum.split(".")))

    # {
    #   責務: [cpython_tls_report: 中間CA鍵の拒否対策を含むCPythonのリリースか版情報で判定する]
    #   処理: [1: 現在の実装と系列に対応する下限を取得する; 2: 実装・リリース種別・系列・パッチ番号の順に判定し理由を決める]
    #   引数: []
    #   戻り値: [dict: 実装・リリース種別・下限・合否と理由(status)。ok以外の理由はnot_cpython・not_final_release・unsupported_series・below_minimum]
    # }
    def cpython_tls_report(self) -> dict:
        # 別系列に前の系列の下限を流用せず、公式案内で確認できた系列だけを判定する。
        version = sys.version_info
        implementation = sys.implementation.name
        minimum_patch = self.CPYTHON_TLS_MINIMUM_PATCH.get((version.major, version.minor))
        minimum = f"{version.major}.{version.minor}.{minimum_patch}" if minimum_patch is not None else None
        # 未対応の系列は合格にせず、理由をstatusに残して利用者が判別できるようにする。
        if implementation != "cpython":
            status = "not_cpython"
        elif version.releaselevel != "final":
            status = "not_final_release"
        elif minimum_patch is None:
            status = "unsupported_series"
        elif version.micro < minimum_patch:
            status = "below_minimum"
        else:
            status = "ok"
        # 実行時の接続試験ではなく、CPythonの安定版番号を根拠にする。
        return {
            "implementation": implementation,
            "releaselevel": version.releaselevel,
            "minimum": minimum,
            "status": status,
            "ok": status == "ok",
        }

    # {
    #   責務: [ca_summary: SSLContextに実際に読み込まれたCAを照合する]
    #   処理: [1: 信頼アンカーのDERを取得する; 2: 既知の除去対象をハッシュで探す]
    #   引数: [context: 検査する信頼ストアを読み込み済みのコンテキスト]
    #   戻り値: [dict: CA数と既知ルートの有無。チェーン全体や失効確認の証明ではない]
    # }
    def ca_summary(self, context: ssl.SSLContext) -> dict:
        # subjectの文字列やPEMのコメントに依存せず、実証明書を検査する。
        certificates = context.get_ca_certs(binary_form=True)
        affected = any(hashlib.sha256(certificate).hexdigest() == self.REMOVED_ROOT_SHA256 for certificate in certificates)
        return {"ca_count": len(certificates), "removed_root_present": affected, "ok": bool(certificates) and not affected}

    # {
    #   責務: [ca_file_report: 同じ読込データから証明書とファイルSHAを確認する]
    #   処理: [1: 実ファイルを解決して読み込む（循環リンクは読込失敗にする）; 2: 通常と信頼付きのPEMから証明書DERを取り出す; 3: SSL解析と既知ルートの照合を行う]
    #   引数: [path: 検査するCAファイルまたはハッシュ名リンク]
    #   戻り値: [dict: 実パス・SHA・CA数と合否。不完全なPEM・不正なDER・読込失敗は例外]
    # }
    def ca_file_report(self, path: Path) -> dict:
        try:
            bundle = Path(path).resolve()
        except RuntimeError as error:
            # 3.12以前の循環リンクはRuntimeErrorになるため、他の読込失敗と同じOSErrorへ揃える。
            raise OSError(f"Cannot resolve CA path: {path}: {error}") from error
        bundle_bytes = bundle.read_bytes()
        # PEM外の国際化コメントを許し、通常と信頼付きの証明書を両方数える。途中で壊れた証明書は黙って省略しない。
        blocks = re.findall(self.CERTIFICATE_BLOCK_PATTERN, bundle_bytes, re.DOTALL)
        marker_count = bundle_bytes.count(b"-----BEGIN CERTIFICATE-----") + bundle_bytes.count(
            b"-----BEGIN TRUSTED CERTIFICATE-----"
        )
        if not blocks or len(blocks) != marker_count:
            raise ValueError(f"Incomplete or missing certificate PEM: {bundle}")
        ders = [self._certificate_der(block) for block in blocks]
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        # 信頼付きPEMはcadataで受け付けないため、取り出した証明書DERだけを通常のPEMへ直して読み込む。
        context.load_verify_locations(cadata="\n".join(ssl.DER_cert_to_PEM_cert(der) for der in ders))
        # get_ca_certsはCA属性を持たない証明書を除くため、照合は全証明書のDERで行う。
        affected = any(hashlib.sha256(der).hexdigest() == self.REMOVED_ROOT_SHA256 for der in ders)
        return {
            "ca_count": len(context.get_ca_certs(binary_form=True)),
            "certificate_count": len(blocks),
            "removed_root_present": affected,
            "ok": not affected,
            "path": str(bundle),
            "sha256": hashlib.sha256(bundle_bytes).hexdigest(),
        }

    # {
    #   責務: [_certificate_der: PEMブロック一つから証明書DERだけを取り出す]
    #   処理: [1: 通常のPEMは標準の変換で取り出す; 2: 信頼付きPEMは先頭のDER要素の長さで証明書部分を切り出す]
    #   引数: [block: 正規表現で得たPEMブロック（ヘッダーとフッターを含む）]
    #   戻り値: [bytes: 証明書DER。壊れたbase64・不正な長さ・SEQUENCEでないDERはValueError]
    # }
    @staticmethod
    def _certificate_der(block: bytes) -> bytes:
        if not block.startswith(b"-----BEGIN TRUSTED CERTIFICATE-----"):
            return ssl.PEM_cert_to_DER_cert(block.decode("ascii"))
        # 信頼付きPEMは証明書DERの後ろに信頼情報（CertAux）が続くため、先頭要素の長さだけを使う。
        body = re.sub(rb"-----(?:BEGIN|END) TRUSTED CERTIFICATE-----", b"", block)
        der = base64.b64decode(b"".join(body.split()), validate=True)
        return der[: PythonTrustCheck._der_element_length(der)]

    # {
    #   責務: [_der_element_length: DERの先頭SEQUENCEの全長（ヘッダー込み）を求める]
    #   処理: [1: タグがSEQUENCEか確かめる; 2: 短形式・長形式の長さを読み、DERの最小表現だけを許可する; 3: 実データに収まるか確かめる]
    #   引数: [der: 先頭に証明書を持つDERバイト列]
    #   戻り値: [int: 先頭要素の全長。末尾に続く信頼情報は含めない]
    # }
    @staticmethod
    def _der_element_length(der: bytes) -> int:
        if len(der) < 2 or der[0] != 0x30:
            raise ValueError("Trusted certificate does not start with a DER SEQUENCE")
        first = der[1]
        if first < 0x80:
            header, content = 2, first
        else:
            count = first & 0x7F
            if count == 0 or count > 4 or len(der) < 2 + count:
                raise ValueError("Invalid DER length in trusted certificate")
            header = 2 + count
            length_bytes = der[2:header]
            content = int.from_bytes(length_bytes, "big")
            if content < 0x80:
                raise ValueError("Non-minimal DER length in trusted certificate")
        if header + content > len(der):
            raise ValueError("Truncated DER certificate in trusted PEM")
        return header + content

    # {
    #   責務: [bundle_report: 指定パッケージの実バージョンと実CAファイルを検査する]
    #   処理: [1: 使用モジュールと実パスを解決する; 2: CAを読み込み照合する]
    #   引数: [module_name: certifiまたはpip内のcertifi; minimum: 必須のCA配布版]
    #   戻り値: [dict: バージョン・参照先・ファイルSHA256・照合結果。欠落や不正CAは失敗]
    # }
    def bundle_report(self, module_name: str, minimum: str) -> dict:
        # 経路の指定・CAの差替えはせず、現在のモジュールが返すwhere()を使う。
        try:
            module = importlib.import_module(module_name)
            version = getattr(module, "__version__", "unknown")
            result = self.ca_file_report(Path(module.where()))
            result.update(version=version, minimum=minimum)
            result["ok"] = result["ok"] and bool(result["ca_count"]) and self.version_is_supported(version, minimum)
            return result
        except (ImportError, OSError, ValueError, TypeError) as error:
            # 読めないCAや未導入を、安全だったという結果へ置き換えない。
            return {"ok": False, "error": f"{type(error).__name__}: {error}"}

    # {
    #   責務: [package_report: インストーラー類の実バージョンを検査する]
    #   処理: [1: 配布メタデータを取得する; 2: 必須版または任意依存の不在を判定する]
    #   引数: [name: 配布名; minimum: 必須版; optional: 未導入を適用外にできるか]
    #   戻り値: [dict: 実バージョンと合否。任意依存も存在するなら下限を守る]
    # }
    def package_report(self, name: str, minimum: str, *, optional: bool = False) -> dict:
        # uv/sigstoreを検査のために新規導入しない。
        try:
            version = importlib.metadata.version(name)
        except importlib.metadata.PackageNotFoundError:
            return {"version": None, "ok": optional, "status": "not_installed"}
        return {"version": version, "minimum": minimum, "ok": self.version_is_supported(version, minimum)}

    # {
    #   責務: [_scan_capath_entries: 1つのCAディレクトリ内のハッシュ名CAを検査し結果を記録する]
    #   処理: [1: 空の要素を拒否する; 2: ハッシュ名ファイルごとに解析し、失敗は記録して後続を続ける; 3: 対象ルートの残存を記録する]
    #   引数: [item: 結果を書き込む辞書; directory: 検査するCAディレクトリ]
    #   戻り値: [None: itemを直接更新する。列挙不能や不在は例外として呼出し元へ渡す]
    # }
    def _scan_capath_entries(self, item: dict, directory: str) -> None:
        if not directory:
            raise ValueError("Empty CA directory component")
        for entry in Path(directory).iterdir():
            # OpenSSLのハッシュ名だけを対象にし、CRLやサブディレクトリはCAと混同しない。
            if not re.fullmatch(r"[0-9a-fA-F]{8}\.[0-9]+", entry.name):
                continue
            try:
                report = self.ca_file_report(entry)
            except (OSError, ValueError) as error:
                # 壊れたCAだけを記録し、後続の対象ルートも必ず検査する。
                item["ok"] = False
                item.setdefault("errors", []).append(f"{entry}: {type(error).__name__}: {error}")
                continue
            item["checked_files"] += 1
            # SSLがCAとして読み込んだ件数だけを積む。CA属性のない証明書は0件のまま。
            item["ca_count"] += report["ca_count"]
            item["ok"] = item["ok"] and report["ok"]
            if report["removed_root_present"]:
                item["removed_root_files"].append(str(entry))

    # {
    #   責務: [capath_report: TLS接続時に遅延読込されるハッシュ名CAを検査する]
    #   処理: [1: 既定または環境指定のCAディレクトリを列挙する; 2: ファイル単位の失敗を記録し全ハッシュ名CAを解析する]
    #   引数: [paths: 実行中OpenSSLが示す既定パスと環境変数名]
    #   戻り値: [dict: ディレクトリ・解析成功数・対象ファイル・個別エラーと合否。列挙不能や不正CAは失敗]
    # }
    def capath_report(self, paths: ssl.DefaultVerifyPaths) -> dict:
        explicit = paths.openssl_capath_env in os.environ
        specification = os.environ.get(paths.openssl_capath_env, paths.openssl_capath)
        directories = []
        # Windowsの存在しない既定capathは適用外。明示した空文字や不在パスは拒否する。
        for directory in specification.split(os.pathsep) if explicit or specification else []:
            item = {"path": directory, "checked_files": 0, "ca_count": 0, "removed_root_files": [], "ok": True}
            directories.append(item)
            try:
                self._scan_capath_entries(item, directory)
            except FileNotFoundError as error:
                # デフォルト自体が不在の場合だけ適用外で、壊れたハッシュリンクは拒否する。
                absent_default = not explicit and item["checked_files"] == 0 and not Path(directory).exists()
                item.update(ok=item["ok"] and absent_default, status="not_present" if absent_default else str(error))
            except (OSError, ValueError) as error:
                item.update(ok=False, error=f"{type(error).__name__}: {error}")
        return {"directories": directories, "ok": all(item["ok"] for item in directories)}

    # {
    #   責務: [system_store_report: Pythonの既定TLSコンテキストの信頼アンカーを観測する]
    #   処理: [1: 既定の検証コンテキストを構築する; 2: 実CAと既定パスを記録する]
    #   引数: []
    #   戻り値: [dict: 現在のPythonから見た既知ルートの照合結果。OSの失効処理は未検証]
    # }
    def system_store_report(self) -> dict:
        # WindowsのROOTを編集せず、利用中PythonのSSLContextだけを読む。
        try:
            result = self.ca_summary(ssl.create_default_context())
            paths = ssl.get_default_verify_paths()
            result["default_verify_paths"] = paths._asdict()
            result["capath"] = self.capath_report(paths)
            # CAファイルが無くても、capathのハッシュ名CAが実在すれば信頼ストアとして数える。
            result["capath_ca_count"] = sum(item["ca_count"] for item in result["capath"]["directories"])
            # 両方とも0件の時だけ空ストアとし、除去対象ルートの残存はどちら側でも不合格にする。
            store_ok = not result["removed_root_present"] and (result["ca_count"] > 0 or result["capath_ca_count"] > 0)
            result["ok"] = store_ok and result["capath"]["ok"]
            return result
        except (OSError, ValueError) as error:
            return {"ok": False, "error": f"{type(error).__name__}: {error}"}

    # {
    #   責務: [collect_report: 現在の実行形態に必要な検査を一つの診断へ集約する]
    #   処理: [1: 実行環境と実CAを検査する; 2: ソース実行時のツール版を検査する; 3: 合否を集約する]
    #   引数: []
    #   戻り値: [dict: 読取専用の診断。通信・証明書変更・パッケージ更新は行わない]
    # }
    def collect_report(self) -> dict:
        # ソース実行と配布物の双方で、CAの内容と実行Pythonの版を独立して判定する。
        checks = {
            "cpython_tls": self.cpython_tls_report(),
            "certifi": self.bundle_report("certifi", "2026.10.19"),
            "system_store": self.system_store_report(),
        }
        # 配布物内で存在しないpipを必須にせず、ソース実行では同梱CAも必ず調べる。
        if not self.frozen:
            checks.update(
                pip=self.package_report("pip", "26.2.2"),
                pip_certifi=self.bundle_report("pip._vendor.certifi", "2026.10.19"),
                uv=self.package_report("uv", "0.13.4", optional=True),
                sigstore=self.package_report("sigstore", "4.5.1", optional=True),
            )
        return {
            "executable": sys.executable,
            "python": sys.version.split()[0],
            "openssl": ssl.OPENSSL_VERSION,
            "frozen": self.frozen,
            "scope": (
                "Version checks and known removed root inspection. "
                "TLS handshakes, OS revocation and other clients are untested."
            ),
            "checks": checks,
            "ok": all(check["ok"] for check in checks.values()),
        }


# {
#   責務: [main: 実行中Pythonの信頼診断を標準出力へ返す]
#   処理: [1: 引数を確認する（追加の引数は受け付けない）; 2: 実環境を検査する; 3: JSONを標準出力へ書く]
#   引数: [argv: 省略時はプロセス引数。通信を伴う検査は含まない]
#   戻り値: [int: 検査範囲の合格は0、欠落・旧版・既知ルート残存・未対応系列は1、引数誤りはargparseの2]
# }
def main(argv: list[str] | None = None) -> int:
    # 外部へ接続する検査を持たず、引数は指定されない前提で誤用を弾く。
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.parse_args(argv)
    report = PythonTrustCheck().collect_report()
    # ASCII表現のJSONなら日本語パスも保持し、Windowsの出力コードページに依存しない。
    print(json.dumps(report, ensure_ascii=True, indent=2))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
