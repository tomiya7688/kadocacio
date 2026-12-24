# Python証明書の信頼状態の確認

## 要約

- 目的: 開発者が、実行中のPythonの版・OpenSSL・pip/certifiのCAバンドル・既知の除去済みルートを読み取り専用で確認できるようにします。
- 状態: `scripts/tools/python_trust_check.py` で提供します。ツールはPythonの設定・証明書ストア・パッケージを変更しません。起動時の強制確認にはしていません。
- 最終確認日: 2026-12-24
- 関連: [開発者ツール対応表](開発者ツール対応表.md)、[開発者CLI契約](開発者CLI契約.md)、[共通運用手順](共通運用手順.md)
- 対象ファイル: `scripts/tools/python_trust_check.py`、`tests/test_python_trust_check.py`

## 目次

- 使い方
- 結果の見方
- 検査の範囲
- 起動時に強制しない理由
- 取り込まなかったもの

## 使い方

リポジトリのルートで、検査するPythonを指定して実行します。

```powershell
python -m scripts.tools.python_trust_check
```

このPCのプロジェクト用仮想環境では次のように実行します。

```powershell
.\.venv\Scripts\python.exe -m scripts.tools.python_trust_check
```

引数はありません。外部のサーバーへは接続しません。結果は標準出力へJSONで書かれます。結果を残す場合は標準出力をファイルへ保存してください。

次の2つの場合は、ツールの外側の設定によって例外が生じます。

- 環境変数 `SSLKEYLOGFILE` が設定されていると、Pythonの標準動作により、その鍵ログのファイルが作られることがあります。
- 証明書の場所（`SSL_CERT_FILE` など）がネットワーク共有を指していると、その共有からファイルを読みます。

## 結果の見方

終了コードで判定します。標準出力の文字列では判定しないでください。

| 終了コード | 意味 |
| --- | --- |
| 0 | 検査した範囲はすべて合格です。 |
| 1 | 1つ以上の検査が不合格です。未導入、不正なCA、必要版未満、既知ルートの残存、未対応の系列を含みます。 |
| 2 | 引数が誤っています（argparseの誤用）。標準出力は空で、使用方法は標準エラーへ出ます。 |

JSONの主な項目は次のとおりです。

- `executable`、`python`、`openssl`: 実行中のPython、版、OpenSSLです。
- `checks.cpython_tls`: CPythonの修正版かどうかです。`status` で理由を示します。
  - `ok`: 下限以上の安定版です。
  - `below_minimum`: 同じ系列の下限より古い版です。
  - `unsupported_series`: 公式案内で下限を確認していない系列（例: 3.10）です。版番号が新しくても合格にしません。
  - `not_final_release`: 候補版や開発版です。
  - `not_cpython`: CPython以外の実装です。
- `checks.certifi`、`checks.pip_certifi`: 使用中のCAバンドルの版、パス、ファイルSHA-256、CA数、既知ルートの有無です。
- `checks.system_store`: 既定のTLSコンテキストに読み込まれたCAと、OpenSSLが遅延読込するハッシュ名CAディレクトリの結果です。
- `checks.pip`、`checks.uv`、`checks.sigstore`: 版の確認だけを行います。`uv` と `sigstore` は未導入なら適用外です。新規導入はしません。

既知の除去ルートは、CAの名前ではなくDERのSHA-256で照合します。
信頼付きPEM（`BEGIN TRUSTED CERTIFICATE`）は、先頭の証明書DERだけを照合に使います。後ろの信頼情報は無視します。
循環リンクなどで読めないCAは読込失敗として記録し、同じディレクトリの後続ファイルの検査は続けます。
CAファイルが無く、capathのハッシュ名CAだけがある場合は、SSLがCAとして読み込んだ件数（`capath_ca_count`）で判定します。CA属性を持たない証明書は件数に含めません。両方とも0件の時だけ空ストアとして不合格です。

## 検査の範囲

この診断の合格は、版の下限と既知ルートの照合だけを示します。次のことは確かめていません。

- 実際のTLS接続（ハンドシェイク）
- OSの失効確認
- ほかのTLSクライアントの挙動
- ほかのフォルダにあるPython環境

## 起動時に強制しない理由

ゲームの起動や通常の開発コマンドでは、この診断を自動実行しません。次の理由からです。

- CIは複数の版のPythonで動いています。起動時に特定の版（例: 3.13.18）へ固定すると、ゲームが起動しなくなります。
- 診断の結果は、環境の版と証明書の状態で変わります。起動を止めると、利用者が原因を確認する前に作業ができなくなります。
- このツールは原因を示すだけで、環境を変更しません。

## 取り込まなかったもの

旧ブランチ `feat/issue-36-match-seed` にあった次のものは取り込みません（Issue #153）。

- `verify_python.bat`、`.python-version`、`.github/windows-python.json`、`requirements-bootstrap.txt`
- 起動バッチとCI設定の変更、`test_game_launcher.py`
- 外部へ接続する検査（`public_tls_probe.py`、`--live-tls`）
