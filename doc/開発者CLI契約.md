# 開発者CLIの共通契約

## 要約

- 目的: Codex、CI、shellスクリプトが、ツールごとの出力の書き方を解釈せずに結果を読めるようにします。
- 状態: 移行ツール3つ（能力値スケール、チームメタデータ、チームID）、チームの能力値（`team_adjust`、show・adjust）、書込み系3つ（K1〜K9生成、評価後の再配置、元チーム生成）、配布（`distribution_layout`）、作業資料（`context_pack`）、生成（`context_docs`、`godot_stat_usage`）、負荷試験（`league_stress_test`）、読むだけの検査（`check_changed_format`）、リーグ定義の一覧・内容・検査（`league_definitions`、読むだけ）に適用しました。評価（`developer_league_evaluator`、`ai_evaluator`）にも適用しました（`--json`、`--dry-run`、`--output`、`--overwrite`、`--debug`）。リーグ定義の編集（`league_edit`、計画と `--write`）に適用しました。`godot_*_contract` は未適用です。
- 最終確認日: 2026-12-28
- 関連: Issue #115（本書の起点）、Issue #41、Issue #52、[開発者ツール対応表](開発者ツール対応表.md)

## 共通の引数

| 引数 | 意味 |
| --- | --- |
| `--json` | 結果を1つのJSONとして標準出力へ書きます。引数の誤りや失敗もJSONです。 |
| `--dry-run` | 何も書かず、変更する予定の対象を表示します。 |
| `--output <ファイル>` | 結果JSONをファイルにも書きます。変換したデータの出力先ではありません。 |
| `--overwrite` | `--output` の既存ファイルを上書きします。指定がなければ、処理を始める前に終了コード2で止まります。`generate_k_league_teams` では、生成先の既存チームファイルを上書きする従来の意味も兼ねます（1つの指定で両方に効きます）。 |
| `--debug` | 失敗時にstack traceを標準エラーへ表示します。通常は表示しません。 |

`--dry-run` では `--output` のファイルも書きません。その旨を警告に出します。

`--output` が変更対象と重なる時は、`--dry-run` と `--overwrite` の有無によらず、変更の前に終了コード2（`output-conflicts`）で断ります。結果ファイルは書きません。パスは絶対パスに解決し、Windowsでは大文字小文字の違いを同じとみなします。重なるとみなす対象は次のとおりです。

| ツール | 入力を読む前に検査する対象 | 計画ができ次第、変更の前に検査する対象 |
| --- | --- | --- |
| `generate_k_league_teams` | `--config`、`--names-file`、編集用データ、`--template-path` | 設定の「既存チーム参照」のフォルダの中（設定を読んだ直後）、生成先のファイルと、生成先のチームフォルダの中 |
| `generate_original_league_teams` | `--leagues-path`、`--teams-root` 配下のA・Bフォルダの中 | なし |
| `reseed_k_league_teams` | チェックポイント、`--template`、`--backup-root` の中 | 移動計画の移動元・移動先のフォルダの中 |
| `migrate_stat_scale` | `--root` の中 | なし |
| `migrate_team_metadata` | `--teams-root` 配下の対象フォルダの中 | なし |
| `migrate_team_ids` | `--teams-root` の中、参照ファイル、参照ファイルを列挙するフォルダの中（`--no-reference-update` なら参照は対象外） | なし |
| `distribution_layout`（`stage`） | `--source-root` の元ファイル3件と、配布フォルダの中（配置先の名前を含む） | なし（配置先は入力の段階で検査） |
| `context_pack` | `task_selection.json`（設定ファイル） | 資料フォルダ `context/<番号>/` の中と、四つの資料ファイル（Issueを取得した後） |
| `team_adjust` | 対象のチームファイル | なし |

全ての検査が終わる前に失敗した場合（設定やチェックポイントが読めないなど）は、すでに存在する `--output` へ結果を書きません。`output-not-checked` の警告を出し、終了コードは元の失敗のまま保ちます。存在しない `--output` には、失敗の結果を書きます。検査を行わない処理が成功した場合も、すでに存在する `--output` へは書きません。

`--help` はJSON指定があっても通常の文章を表示します。

`--json` を付けた引数の誤り（値の無いオプションや排他指定など）は、`check_changed_format`・`godot_stat_usage`・`league_stress_test` でもJSONの終了コード2になります（共通解析器 `ContractArgumentParser`）。`check_changed_format` は読むだけのため、書込み系の引数（`--dry-run`・`--output`・`--overwrite`・`--debug`）を持ちません（`write_options=False`）。
`league_stress_test` は、環境変数（`KADOKA_STRESS_*`）の数値の誤りを終了コード2、ゲームの生成・実行・既定ログ保存の例外は、診断ログが残っていなければ終了コード3の結果にします。ゲームを作れた後の実行の例外で診断ログ（`LOG_DIR` のJSON）が保存済みなら、終了コード4（部分成功）にして、そのログを `artifacts` に入れます（ログを書いたため、変更なしの3と区別します）。通常は stack trace を出さず、`--debug` 指定時だけ標準エラーへ出します。`--json` の時はゲーム中の標準出力を標準エラーへ向け、標準出力は結果のJSON1つだけです。

## 既定の動作と書く指定

書込み系は、既定の動作がツールごとに違います。呼出元の後方互換を保つため、従来の既定は変えていません。

| ツール | 既定 | 書く指定 | 同時指定 |
| --- | --- | --- | --- |
| `migrate_stat_scale`、`migrate_team_metadata`、`migrate_team_ids` | 書く | `--dry-run` で書かない | - |
| `generate_original_league_teams` | 書く | `--dry-run` で書かない | - |
| `distribution_layout` の `stage` | 書く | `--dry-run` で書かない | - |
| `distribution_layout` の `validate` | 書かない（検査だけ） | - | `--output` と `--dry-run` は使い方の誤り（終了コード2） |
| `context_pack` | 書く | `--dry-run` で書かない | - |
| `generate_k_league_teams` | 計画だけ表示（結果の `dry_run` は true、`artifacts` は `would_modify`。生成先に既存ファイルがあれば終了コード0で `destination-exists` の警告を出す） | `--write` | `--write` と `--dry-run` の同時指定は終了コード2 |
| `reseed_k_league_teams` | 移動計画だけ表示（同上） | `--apply` | `--apply` と `--dry-run` の同時指定は終了コード2 |
| `context_docs` | 書く（`--check` で検査のみ） | `--dry-run` で書かない | `--check` と `--dry-run` の同時指定は使い方の誤り（終了コード2） |
| `godot_stat_usage` | 表示のみ（`--write` で保存） | `--write` と `--dry-run` の同時指定で保存しない（`--dry-run` は `--write` と同時のみ） | `--dry-run` を `--write` なしで使うと終了コード2 |
| `league_stress_test` | 実行（ゲームを起動） | `--dry-run` で起動しない | - |
| `check_changed_format` | 検査だけ（書かない） | - | 読むだけのため `--dry-run` は持たない |
| `league_definitions` | 読むだけ（書かない） | - | `--dry-run`・`--output`・`--overwrite` は持たない（書換えは未対応）。`--teams` は `show` だけ | - |
| `league_edit` | 計画だけ表示（書かない） | `--write` で保存。`--expect-sha256 <値>` で読んだ内容を確かめる | `--dry-run`・`--output`・`--overwrite` は持たない（既定が計画のため） | `--write` と `--expect-sha256` の形式の誤りは終了コード2 |
| `developer_league_evaluator` | 実行（試合を動かし、保存先へログを書く） | `--dry-run` で試合もフォルダも作らない | `--output` は結果JSONだけ。`--resume` の再開と `--list-templates --json` を使える |
| `ai_evaluator` | 実行（試合を動かし、JSONとCSVを書く） | `--dry-run` で試合を動かさず、ファイルも書かない | 同じ秒の既存ファイルは上書きせず、番号を付けて別名にする |
| `team_adjust show` | 読むだけ（書かない） | - | `--write` などは使えない（終了コード2） |
| `team_adjust adjust` | 計画だけ表示（書かない） | `--write` で元のチームファイルを置き換える。`--expect-sha256 <値>` で読んだ内容を確かめられる | `--write` と `--dry-run` の同時指定は終了コード2。`--expect-sha256` の形式誤り（16進64文字でない）と `show` での使用は終了コード2 |

## JSONの項目

最上位は次の6項目だけです。

| 項目 | 型 | 内容 |
| --- | --- | --- |
| `status` | 文字列 | `pass`（成功）、`fail`（失敗）、`partial`（一部を変更した後の失敗） |
| `command` | 文字列 | `migrate stat-scale` などのコマンド名 |
| `summary` | オブジェクト | `message`（人向けの1行目と同じ文）、`dry_run`、`changed`（対象ファイル数）。ツール固有の件数（`examined`、`mapped_ids`、`teams`、`moves` など）も入ります。`reseed_k_league_teams` は `backup`（復旧用バックアップの場所）も入ります。引数や出力先の誤りでは `message` だけです。 |
| `warnings` | 配列 | 下の4項目を持つ警告 |
| `errors` | 配列 | 下の4項目を持つエラー |
| `artifacts` | 配列 | `path` と `action`（`modified`、`would_modify`、`report`） |

警告とエラーの項目は、`target`（修正対象の種類: `file`、`argument`、`output`）、`path`、`rule`（安定した分類名）、`reason`（理由）です。

非ASCII文字はJSONのエスケープ（`\uXXXX`）で出力します。コンソールの文字コードに依存しないためです。

通常の表示と `--help`、引数の誤りの文面では、コンソールの文字コードで表せない文字だけを `\uXXXX` の形に置き換えます。日本語を表せない環境でも、道具は落ちません。

人向け出力は、同じ結果から作ります。1行目が `summary.message`、続いて件数、対象、警告を標準出力へ書き、エラーは標準エラーへ書きます。

## 終了コード

| コード | 意味 | 主な `rule` |
| --- | --- | --- |
| 0 | 成功 | なし |
| 1 | 検証失敗（入力データが不正） | `invalid-json`、`invalid-encoding`、`invalid-data` |
| 2 | 使い方の誤り（argparseの2と同じ） | `invalid-usage`、`output-exists`、`output-is-directory`、`output-conflicts`、`unknown-template`、`invalid-template-id`（`league_definitions`） |
| 3 | 実行失敗（ファイルは変更していない） | `io-error`、`interrupted`、`unexpected-error`、`gh-failed`、`no-issue`、`no-runnable-issue`、`input-changed`（`team_adjust` で読んだ後に内容が変わった、または消えた、`--expect-sha256` と違う）、`run-failed`（`league_stress_test` で診断ログが無い実行の例外） |
| 4 | 部分成功（一部を変更した後の失敗） | 失敗の原因の分類名 |

終了コード4では、`artifacts` が書き終えた対象を示し、`errors[].path` が失敗した対象を示します。

`generate_k_league_teams` は、生成先に既存のチームファイルがあり、上書き指定がない場合は、終了コード3（`io-error`）で止まります。生成先の衝突は、書く前に全件を検査するため、1件も書きません。`generate_original_league_teams` は、既存のA・Bチームを `--overwrite` の指定がなくても上書きします（従来どおりの既定です）。

## dry-runと本実行

計画と書込みは同じ関数を通ります。各関数は `dry_run` を受け取り、書込みの直前だけを分岐します。そのため、dry-runの対象一覧は本実行の対象一覧と一致します。

`generate_k_league_teams` は、dry-runでも内容の生成と検証を行います。生成先の衝突は、dry-runでは失敗にせず警告にします（`--write` には `--overwrite` が必要という案内を出します）。本実行では衝突があれば1件も書かずに終了コード3で止まります。`reseed_k_league_teams` は、dry-runでも移動計画の検証を行います。

## 設計の判断

| 判断 | 採用案 | 代替案と採用しなかった理由 |
| --- | --- | --- |
| `--output` の意味 | 結果JSONの保存先 | 変換後データの保存先。3ツールとも元の場所を書き換える業務ロジックで、参照ファイルの更新もあるため、変換処理の作り直しが必要になります。 |
| 失敗の扱い | 途中で止め、部分成功を終了コード4で示す。ただし `reseed_k_league_teams` は元へ戻す | 全件を事前検査してから書く、または全件を元に戻す方式。移行ツールは変換の業務ロジックを変えるため、今回は行いません。再配置は戻す処理があるため、戻し切れた時は変更なし（終了コード3）として報告します。 |
| 既定の動作 | 移行ツールと `generate_original_league_teams` は従来どおり書く（`--dry-run` で書かない）。`generate_k_league_teams` と `reseed_k_league_teams` は従来どおり計画だけ表示する | 既定を計画表示にする案。移行ツールの呼出元の後方互換を壊します。生成と再配置は従来の既定が計画表示なので、契約に合わせても互換は保たれます。 |
| `--overwrite` の兼用 | `generate_k_league_teams` では生成先の上書きと `--output` の上書きを兼ねる | 別名の引数を足す案。既存の呼出し（`--overwrite`）の意味を変えないため、兼用にし、helpと本書に両方を書きます。 |
| 失敗分類 | 4種類の非0コード | すべて1。CIが「直すべきデータ」と「環境の失敗」を区別できません。 |

## 実装の場所

`scripts/tools/` の次のモジュールが共通部分です（標準ライブラリだけを使います）。

- `cli_exit_code.py`、`cli_issue.py`、`cli_result.py`、`cli_failure.py`: 出力モデルと失敗の分類（`cli_failure.py` は分類名と終了コードを指定する例外 `CliFailure`）
- `cli_progress.py`: 変更対象と失敗位置、結果へ足す補足（`details`）、出力先の検査が済んだかの記録
- `cli_parser.py`: 共通引数と引数誤りのJSON化
- `cli_render.py`: 人向けとJSONの出力
- `cli_runner.py`: 実行、失敗分類、`--output`
- `cli_atomic_write.py`: 同じフォルダの一時ファイルへ書いてから置き換える原子的な書込み。元の内容は書込み失敗時も変わりません
- `__init__.py`: 読み込まれるpygameの起動文を標準出力に出さないよう、一括で抑止します（JSON出力を壊さないため）

テストは `tests/test_developer_cli_contract.py`（移行ツール）と `tests/test_developer_cli_write_tools.py`（書込み系3ツール）です。

## 制約

- `league_definitions`（`scripts/tools/league_definitions.py`）は読むだけです。`list` は一覧（読めないファイルは問題として出し、終了コード1）、`show <ID>` は1件の内容、`validate [<ID>...]` は省略で全件を検査します。検査は元のJSONを補正の前の値で見ます。誤り（読込みに失敗する、意味が変わる。例: 形の誤り・名前の空や重複・存在しない上位リーグ・循環・日付の順序違い・参加方式の不正）は終了コード1、注意（ゲームが補正して動く。例: 表示色の形式違い・範囲外の日・存在しないチームID）だけなら終了コード0です。既定のファイルが読めない（`io-error`）は終了コード3です。規則は `scripts/league/league_definition_checker.py` と `scripts/league/league_rules.py` にあり、GUIのリーグ編集と同じ定数を使います。検査の処理は `scripts/league/league_definition_service.py` で、pygameに依存しません。所属チームの存在は、チームのファイルを読んで確かめます（読めなければ注意で、確かめていないことを残します）。IDは英数字・`_`・`-` だけに限り、フォルダの外は読みません。値の型が想定と違っても落ちず、問題として報告します（想定外の例外は `check-failed` の誤りになります）。開幕日が無く旧キーの `開始日` があれば、その値を検査し、`start-day-legacy` の注意を出します（ゲームは開始日を読みます）。表示の名前は `template_display_name` で決め、ゲームと同じです。

- 移行ツールの書込みと `--output` の結果ファイルは、`cli_atomic_write.py` で同じフォルダの一時ファイルへ書いてから置き換えます。書込み途中で失敗したファイルは元の内容のまま残り、`artifacts` に含まれません。一部のファイルを変えた後の失敗は終了コード4で示し、変更済みは `artifacts` に入ります。置換の直後に中断された場合も、書込み前後のファイルの識別情報（番号・更新時刻・大きさ）を比べ、置き換わっていれば `artifacts` に入れます。`--output` の結果ファイルの書込み中に中断された時も、結果JSONは出力します。置換の前に止まったら `report` は `artifacts` に入れず、置換の後なら入れます。変更済みがあれば終了コード4、無ければ中断の分類（終了コード3、`interrupted`）にします。
- `generate_k_league_teams` は、チームとリーグテンプレートを書く前に、全チームの内容を作って検証します。生成先の衝突（上書き指定なし）も書く前に全件検査し、本実行では1件も書かずに終了コード3で止まります。計画表示（`--write` なし）では衝突で失敗させず、終了コード0と `destination-exists` の警告（件数と最初の1件のパス）を返します。 計画の中で生成先が重なる時（`./` や大文字小文字の違いを含む）は、計画表示でも本実行でも、書く前に終了コード1（`invalid-data`）で断ります。
- `reseed_k_league_teams` は、コピー・テンプレート更新・移動元の削除の途中で失敗したら、作ったコピー先を消し、移動元を戻し、テンプレートを元に戻します。戻し切れた時は `artifacts` を空にし、終了コード3（失敗分類による）で「変更していない」と報告します。元へ戻す復旧は、移動元を同じフォルダの一時ファイル経由で置き換えるため、途中で失敗しても壊れたファイルを移動元の名前では残しません。テンプレートは書換えの前に復旧対象へ入れるため、書換えの直後に中断されても戻します。内容が開始時と同じ（置換の前に失敗した）場合は書き戻さず、変更なしとして扱います。戻せなかった対象（復旧に失敗した対象を含む。存在の有無によらず）は必ず `artifacts` に入り、1件以上あれば終了コード4にします。`errors[].path` にその一つを示します。件数は `summary.changed` と `artifacts` の件数が一致します。復旧用バックアップの場所は `summary.backup` に入ります。バックアップの途中で失敗した時は、フォルダを作った後なら場所を入れ、フォルダを作る前の失敗なら入れません（存在しない場所を示さないため）。復旧の一時ファイルは同じフォルダに一意な名前を排他的に確保するので、同名の既存ファイルを上書きしません。移行ツールの一時ファイルも同じ方式です。
- `generate_original_league_teams` は、`--teams-root` と `--leagues-path` で書込み先を変えられます（既定はリポジトリの `teams/` と `leagues.json`）。テストは一時フォルダで行い、実データには触れません。
- `migrate_team_metadata` は、`--teams-root` で対象の親フォルダを指定できます。省略時はリポジトリの `teams/` です。
- `migrate_team_ids` は、`--no-reference-update` がなければ、実際のリーグ定義とセーブの参照も更新します。`--teams-root` に別のフォルダを指定しても同じです。
- 対象フォルダがない場合は、従来どおり終了コード0で、警告を出します。
- `distribution_layout stage` は、元ファイルが1件でも無ければ、1件も書かずに終了コード3（`io-error`）で止まります。`validate` は配布フォルダを書きません。
- `context_pack` は、GitHubの取得失敗を `gh-failed`、開いたIssueが無い時を `no-issue`、除外ラベルだけの時を `no-runnable-issue`（いずれも終了コード3）、`task_selection.json` の不正を終了コード1（`invalid-data` または `invalid-json`）で返します。`--output` は読む前の `task_selection.json` と、書く前の資料の4ファイルに重ならないことを確かめます。

- `team_adjust` は、チームファイルを元の場所で置き換えます（一時ファイル経由）。チーム登録の保存（別フォルダへの移動や参照の更新を伴う `save_editor_payload`）は使いません。調整後が検証に通らない時は保存せず、終了コード1（`invalid-data`）で止まります。`show` は検証の問題があれば終了コード1で、要約も `summary` に入ります。範囲外の基準値・選手の位置・カテゴリIDは終了コード2です。乱数の種（`--seed`）は省略時にCLIが1つ決め、結果の `summary.seed` と計画の説明文に出します。計画で出た種を `--seed <値> --write` に渡すと、同じ結果を保存します。ただし種だけでは同じ入力とは限らないため、計画の案内文は `--seed <値> --expect-sha256 <値> --write` を示します。負の種は終了コード2です。

`team_adjust` は、チームファイルを1回だけ読み、そのバイト列のSHA-256を `source_sha256`（`show` と `adjust` の `summary`）に出します。`--expect-sha256 <値>`（adjust用。16進64文字、大文字可）を付けると、読んだ内容が一致しない時は調整も保存もせず、終了コード3（`input-changed`、ファイル未変更）で止まります。`show` での使用と形式の誤りは終了コード2です。`--write` で保存する直前にも、読んだ時と同じ内容かを確かめます。違う時と消えた時は保存せず、終了コード3（`input-changed`）で止まります。ただし、確かめてから置き換えるまでの短い隙間は残ります。ロックは使わないため、この隙間に他者が書き換えると検出できません。
- `developer_league_evaluator` は、`--json` の時は進行の表示を標準エラーへ回し、標準出力には結果のJSON1つだけを出します。`--list-templates` は通常は従来の「id<TAB>名前」、`--json` では機械可読です。リーグ名・テンプレートID・`--processes` の誤り、`--resume` の指定先が無い場合は終了コード2、チェックポイントの内容が壊れている場合は終了コード1です。集計の状態が `error` の時と中断（`interrupted`）の時は、ログを書いた後の失敗として終了コード4（部分成功）にします。`--dry-run` は保存先のフォルダを作りません。`--output` の結果JSONは、既存のファイルを `--overwrite` なしに上書きしません（終了コード2）。
- `ai_evaluator` は、チーム・選手パラメータ・比較値（0～5500の整数）・`--matches`（1以上）・`--processes`（autoか1以上の整数）の誤りを終了コード2の入力エラーにします。JSONとCSVは一時ファイル経由で書き、CSVの書込みに失敗したら今回書いたJSONを消して終了コード3にします。既存の同名ファイルは上書きせず、`_2` などの番号を付けます（既存の呼出し元のための `evaluate` の戻り値は変えていません）。
- `check_changed_format` は、人向けとJSONで同じ終了コード（0通過・1未整形・2中止）を返します。`--output` は持ちません（読むだけで、CIは標準出力を使います）。中止の2は契約の3（実行失敗）ではなく、既存のCI判定を維持するためです。
- `godot_stat_usage` の中止（読込・構文の失敗）は、既存の呼出し互換のため終了コード2のままです。契約の3には合わせていません。`--output` は持ちません（生成物そのものが結果です）。
- `context_docs` の人向けの表示は、契約の形（1行目が要約、続いて件数と変更予定）になりました。`generate_context_docs` は従来の呼出し用に残しています。
- `league_stress_test` は、引数・環境変数・既定値の順に設定を決めます（引数が優先）。`--json` の時は進行の表示を標準エラーへ回し、標準出力には結果のJSONだけを出します。計測の上限時間で終えた時は、BATとの互換のため終了コード0のまま警告を出します。`--output` の既存ファイルは、起動の前に `--overwrite` が無ければ終了コード2で断ります。

- `league_edit`（`scripts/tools/league_edit.py`）は、リーグ定義（テンプレート）を画面（`LeagueManager`）と同じ規則（`scripts/league/league_definition_editor.py`）で編集します。対象は標準（`leagues.json`）と個別テンプレート（`league_templates/<ID>.json`）です。操作は、リーグの追加・改名・削除、大会の追加・改名・削除・設定（`tournament-configure`）、チームの所属の追加・削除（`team-add`・`team-remove`。`--league` が必要で、既に所属・未所属なら「変更なし」）、テンプレートの複製・改名（`template-duplicate`・`template-rename`）です。テンプレートの削除、上位リーグの設定、チームの自動配置は対象外です。テンプレート名のキーが無い時は、ゲームと同じ名前（標準は「標準テンプレート」、個別はテンプレートID）で扱います。計画の警告 `template-name-missing` で分かり、保存する時に名前を書き込みます。既定は計画だけを表示し、`--write` の時だけ保存します。`--expect-sha256` で読んだ内容を確かめ、違えば保存も計画もせず終了コード3（`input-changed`）にします。保存の直前にも同じ確認をします。ただし確認から置き換えまでの短い隙間は残ります（ロックは作りません）。保存の前に、画面の保存で消えるもの（トップレベルの未知のキー、名前の無い項目、保存で変わるテンプレート名）があれば拒否します（終了コード1、`would-drop-keys`）。編集後の検査（`check_payload`）で、元の問題とは別に新しく増えた問題があれば拒否します（終了コード1、`new-problems`）。元からの問題は警告として報告します。規則が拒否した操作（存在しない名前、空、`|`、重複、上限超過、最後の1件の削除など）は終了コード2（`rule-rejected`）です。チームIDは、チームのファイルを読んで存在を確かめます。チームを読めない時は追加を拒否します（終了コード3、`team-catalog-unavailable`）。規則の拒否は、定義を途中まで変えません（検査を全て終えてから変えます）。**進行中のセーブへの影響**: セーブは作成時に定義の写し（`competition_template`）を持ち、読込みでもその写しを使います（`LeagueManager._apply_state`）。テンプレートを読み直さないため、CLIの編集は既存のセーブに影響しません。新しいセーブ（`create_new_save`）と、次に起動した時の新しいリーグ戦が、編集後の定義を使います。ただし、写しのリーグ一覧が空のセーブだけは、読込みでテンプレートファイルの定義を使うため、編集が反映されます。**未解決**: 画面を開いたままCLIで編集すると、その画面が次に定義を編集して保存した時に、CLIの変更を上書きします。CLIは画面の保存を止められません。

## 適用状況と残り

| ツール | 状況 |
| --- | --- |
| `migrate_stat_scale`、`migrate_team_metadata`、`migrate_team_ids` | 適用済み |
| `generate_k_league_teams`、`reseed_k_league_teams`、`generate_original_league_teams` | 適用済み（書込み系。既定の動作は上の表のとおり） |
| `developer_league_evaluator`、`ai_evaluator` | 適用済み（評価・シミュレーション。`--json`、`--dry-run`、`--output`（developer_league_evaluatorのみ）、`--overwrite`、`--debug`）。終了コードは下の制約のとおり |
| `league_stress_test` | 適用済み（`--dry-run`、`--json`、`--output`。実行はゲームを起動します） |
| `distribution_layout` | 適用済み（`stage` と `validate`。既定の動作は上の表） |
| `godot_*_contract` | 未適用（生成） |
| `context_docs`、`godot_stat_usage` | 適用済み（`context_docs` は既定で書きます。`godot_stat_usage` の中止は2のままです） |
| `team_adjust`（`show`、`adjust`） | 適用済み（`--json`、`--dry-run`、`--output`、`--write`、`--seed`、`--expect-sha256`。GUIの自動調整と同じサービスを使う） |
| `static_analysis`、`coverage_gate`、`git_workflow` | 未適用 |
| `context_pack` | 適用済み（既定は書く。`--dry-run` で書かない） |
| `check_changed_format` | 適用済み（`--json` のみ。終了コードは0・1・2のまま） |
| `league_definitions`（`list`、`show`、`validate`） | 適用済み（読むだけ。`--json` のみ。`--dry-run`・`--output`・`--overwrite` は持たない。書換えは未対応） |
| `league_edit`（リーグ・大会・チームの所属・テンプレートの複製と改名） | 適用済み（`--json`、計画（既定）と `--write`、`--expect-sha256`。`--dry-run`・`--output` は持たない。テンプレートの削除は未対応） |
