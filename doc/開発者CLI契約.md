# 開発者CLIの共通契約

## 要約

- 目的: Codex、CI、shellスクリプトが、ツールごとの出力の書き方を解釈せずに結果を読めるようにします。
- 状態: 最初の一区切りです。能力値スケール、チームメタデータ、チームIDの3つの移行ツールに適用しました。他のツールは未適用です。
- 最終確認日: 2026-12-23
- 関連: Issue #115（本書の起点）、Issue #41、Issue #52、[開発者ツール対応表](開発者ツール対応表.md)

## 共通の引数

| 引数 | 意味 |
| --- | --- |
| `--json` | 結果を1つのJSONとして標準出力へ書きます。引数の誤りや失敗もJSONです。 |
| `--dry-run` | 何も書かず、変更する予定の対象を表示します。 |
| `--output <ファイル>` | 結果JSONをファイルにも書きます。変換したデータの出力先ではありません。 |
| `--overwrite` | `--output` の既存ファイルを上書きします。指定がなければ、処理を始める前に終了コード2で止まります。 |
| `--debug` | 失敗時にstack traceを標準エラーへ表示します。通常は表示しません。 |

`--dry-run` では `--output` のファイルも書きません。その旨を警告に出します。`--help` はJSON指定があっても通常の文章を表示します。

## JSONの項目

最上位は次の6項目だけです。

| 項目 | 型 | 内容 |
| --- | --- | --- |
| `status` | 文字列 | `pass`（成功）、`fail`（失敗）、`partial`（一部を変更した後の失敗） |
| `command` | 文字列 | `migrate stat-scale` などのコマンド名 |
| `summary` | オブジェクト | `message`（人向けの1行目と同じ文）、`dry_run`、`changed`（対象ファイル数）。ツール固有の件数（`examined`、`mapped_ids`）も入ります。引数や出力先の誤りでは `message` だけです。 |
| `warnings` | 配列 | 下の4項目を持つ警告 |
| `errors` | 配列 | 下の4項目を持つエラー |
| `artifacts` | 配列 | `path` と `action`（`modified`、`would_modify`、`report`） |

警告とエラーの項目は、`target`（修正対象の種類: `file`、`argument`、`output`）、`path`、`rule`（安定した分類名）、`reason`（理由）です。

非ASCII文字はJSONのエスケープ（`\uXXXX`）で出力します。コンソールの文字コードに依存しないためです。

人向け出力は、同じ結果から作ります。1行目が `summary.message`、続いて件数、対象、警告を標準出力へ書き、エラーは標準エラーへ書きます。

## 終了コード

| コード | 意味 | 主な `rule` |
| --- | --- | --- |
| 0 | 成功 | なし |
| 1 | 検証失敗（入力データが不正） | `invalid-json`、`invalid-encoding`、`invalid-data` |
| 2 | 使い方の誤り（argparseの2と同じ） | `invalid-usage`、`output-exists`、`output-is-directory` |
| 3 | 実行失敗（ファイルは変更していない） | `io-error`、`interrupted`、`unexpected-error` |
| 4 | 部分成功（一部を変更した後の失敗） | 失敗の原因の分類名 |

終了コード4では、`artifacts` が書き終えた対象を示し、`errors[].path` が失敗した対象を示します。

## dry-runと本実行

計画と書込みは同じ関数を通ります。各移行関数は `dry_run` を受け取り、書込みの直前だけを分岐します。そのため、dry-runの対象一覧は本実行の対象一覧と一致します。

## 設計の判断

| 判断 | 採用案 | 代替案と採用しなかった理由 |
| --- | --- | --- |
| `--output` の意味 | 結果JSONの保存先 | 変換後データの保存先。3ツールとも元の場所を書き換える業務ロジックで、参照ファイルの更新もあるため、変換処理の作り直しが必要になります。 |
| 失敗の扱い | 途中で止め、部分成功を終了コード4で示す | 全件を事前検査してから書く、または元に戻す方式。変換の業務ロジックを変えるため、今回は行いません。 |
| 既定の動作 | `--dry-run` がなければ書き込む（従来どおり） | 既定を計画表示にする案。呼出元の後方互換を壊します。 |
| 失敗分類 | 4種類の非0コード | すべて1。CIが「直すべきデータ」と「環境の失敗」を区別できません。 |

## 実装の場所

`scripts/tools/` の次のモジュールが共通部分です（標準ライブラリだけを使います）。

- `cli_exit_code.py`、`cli_issue.py`、`cli_result.py`: 出力モデル
- `cli_progress.py`: 変更対象と失敗位置の記録
- `cli_parser.py`: 共通引数と引数誤りのJSON化
- `cli_render.py`: 人向けとJSONの出力
- `cli_runner.py`: 実行、失敗分類、`--output`
- `cli_atomic_write.py`: 同じフォルダの一時ファイルへ書いてから置き換える原子的な書込み。元の内容は書込み失敗時も変わりません

テストは `tests/test_developer_cli_contract.py` です。

## 制約

- 3ツールの書込みと `--output` の結果ファイルは、`cli_atomic_write.py` で同じフォルダの一時ファイルへ書いてから置き換えます。書込み途中で失敗したファイルは元の内容のまま残り、`artifacts` に含まれません。一部のファイルを変えた後の失敗は終了コード4で示し、変更済みは `artifacts` に入ります。
- `migrate_team_metadata` は、`--teams-root` で対象の親フォルダを指定できます。省略時はリポジトリの `teams/` です。
- `migrate_team_ids` は、`--no-reference-update` がなければ、実際のリーグ定義とセーブの参照も更新します。`--teams-root` に別のフォルダを指定しても同じです。
- 対象フォルダがない場合は、従来どおり終了コード0で、警告を出します。

## 適用状況と残り

| ツール | 状況 |
| --- | --- |
| `migrate_stat_scale`、`migrate_team_metadata`、`migrate_team_ids` | 適用済み |
| `generate_k_league_teams`、`reseed_k_league_teams`、`generate_original_league_teams` | 未適用（書込み系） |
| `developer_league_evaluator`、`ai_evaluator`、`league_stress_test` | 未適用（評価・シミュレーション） |
| `distribution_layout` | 未適用（build/package） |
| `context_docs`、`godot_*_contract`、`godot_stat_usage` | 未適用（生成） |
| `static_analysis`、`coverage_gate`、`context_pack`、`git_workflow` | 未適用 |
