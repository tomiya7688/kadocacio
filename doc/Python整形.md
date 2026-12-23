# Python整形

- 目的: 今回変更したPythonだけを固定版Ruffで整形し、CIで同じ基準の確認を行う。
- 状態: 有効。CIは `scripts/tools/check_changed_format.py` で変更分だけを確認する。
- 最終確認日: 2026-12-24
- 関連: [開発者ツール対応表](開発者ツール対応表.md)、[コーディング規約](コーディング規約.md)、[エージェント作業手順](エージェント作業手順.md)、`ruff.toml`、`.flake8`、`.github/workflows/python-app.yml`

## 1. 方針

整形の対象は、今回の作業で変更したPythonファイルだけです。リポジトリ全体を一度に整形しません。

理由は次のとおりです。

- 既存のPythonには、未整形のファイルが多くあります（確認時点で207ファイル）。
- 一括整形は、担当外の変更や試合処理の差分を大量に含むため、レビューと原因の切り分けが困難になります。
- そのため、CIは「基準コミットの時点で整形済みだったファイル」と「新規ファイル」だけを必須の確認対象にします。もともと未整形のファイルは、件数と名前を表示して通します。

formatterは整形だけを担います。既存のflake8・pytest・静的検査は省略しません。

## 2. 準備

プロジェクトのルートで、開発用の依存を導入します。

```powershell
python -m pip install -r requirements-dev.txt
python -m ruff --version
```

`ruff 0.16.8` と表示されることを確認してください。`ruff.toml` の `required-version` により、別バージョンは拒否されます。

## 3. 作業後の操作

変更したファイルだけを整形します。対象を指定し、`.` やフォルダ全体を指定しないでください。

```powershell
python -m ruff format --no-cache -- <変更したPythonファイル>
python -m ruff format --check --no-cache -- <変更したPythonファイル>
```

`--check` は書き換えず、整形漏れがあれば終了コード1で止まります。その場合は、対象を `ruff format` で整形し、差分を確認してから再度 `--check` を実行してください。

## 4. 変更分の確認（CIと同じ判定）

基準とHEADの分岐点（`git merge-base`）との差分で、CIと同じ判定を行います。基準側だけが先に進んだ場合も、作業ブランチが触っていないファイルは対象になりません。

```powershell
python -m scripts.tools.check_changed_format --base origin/main
```

判定の規則は次のとおりです。

| 変更の種類 | 扱い |
|---|---|
| 新規追加 | 必須の確認対象 |
| 基準で整形済みだったファイルの変更 | 必須の確認対象 |
| 基準で未整形だったファイルの変更 | 検査対象外。件数と名前を表示 |
| 改名 | 基準側の旧パスで判定する |
| 削除 | 対象外 |
| シンボリックリンク・サブモジュール | 中止（終了コード2） |

終了コードは次のとおりです。

| 終了コード | 意味 |
|---|---|
| 0 | 成功、または確認対象なし |
| 1 | 必須の確認対象に未整形がある |
| 2 | 中止（基準が不正、ruff未導入、設定なし、通常でないファイル、ruffの失敗など） |

`--base` を省略または空、全ゼロの場合は直前コミット（`HEAD^`）と比べます。親のない初回コミットでは、追跡済みのPythonをすべて確認します。

基準と HEAD に共通の祖先がない場合は、黙って通さず終了コード2で中止します。

CIでは `python-app.yml` の「Check changed Python formatting」ステップが、PRの基準SHA（pushでは更新前SHA）を `--base` に渡して同じ判定を行います。チェックアウトは `fetch-depth: 0` で全履歴を取得します。

## 5. 試験

```powershell
python -m pytest tests/test_check_changed_format.py
```

使い捨てのGitリポジトリを一時フォルダに作って試験します。実リポジトリのindexや設定は変更しません。実ruffを使う試験は、ruffが導入されている環境でだけ実行されます。CIの別ジョブ（branch-coverage）はruffを導入しないため、その環境では該当の試験が省かれます。

## 6. 注意

- ruffを通すために、既存のlintや試験を省略しないでください。
- 整形済みと判定されたことは、ファイル全体がレビュー済みであることを意味しません。
- `.flake8` の行長（127文字）と `ruff.toml` の `line-length = 127` は揃えています。
- 生成物、vendor、仮想環境、ユーザーデータは `ruff.toml` の `extend-exclude` と `force-exclude` で対象外にしています。
