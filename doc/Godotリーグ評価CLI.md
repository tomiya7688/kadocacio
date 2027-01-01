# Godotリーグ評価CLI（#141 後半）

## 要約

- 目的: Python版の `scripts/tools/developer_league_evaluator.py` が行う、全リーグの長時間評価（複数シーズンの無人実行、試合の並列、失敗の記録、チェックポイントによる再開）を、Godot 4.7.2 のヘッドレスCLIで行えるようにします。
- 状態: 実装し、Godot内の検査 `run_league_evaluator_checks`（集計・CSV・小数表記・入力の検査を参照値と照合し、通し・本数による一致・再開・未完走の記録を確かめます）と、CLIを実プロセスで起動する検査（7件）が通っています。
- 範囲: 引数名・既定値・終了コード・出力ファイル名・JSONの欄・CSVの列は、Python版と同じにしています。違う所は「既知の差」に書いています。
- 配布: Pythonが無くても、Godot本体と `--script` の引数だけで動きます。
- 利用者のリーグのセーブ（`league_save/` など）は読み書きしません。テンプレートとチームの原本は読むだけです。
- 最終確認日: 2027-01-01
- 関連文書: [Godot評価CLI](Godot評価CLI.md)、[Godotリーグ進行](Godotリーグ進行.md)、[開発者CLI契約](開発者CLI契約.md)、[開発者ツール対応表](開発者ツール対応表.md)、[開発者用リーグ評価](開発者用リーグ評価.md)

## 起動例

Godotの実行ファイルを `GODOT_BIN` に入れ、プロジェクトを先に取り込みます。

```
$GODOT_BIN --headless --path godot --import
```

テンプレートの一覧と、計画だけの表示（試合もフォルダも作りません）:

```
$GODOT_BIN --headless --path godot --script res://scripts/evaluator/league_evaluator_cli.gd -- --list-templates --json
$GODOT_BIN --headless --path godot --script res://scripts/evaluator/league_evaluator_cli.gd -- --dry-run --json
```

1シーズンの評価（試合の並列は自動、結果JSONを書く）:

```
$GODOT_BIN --headless --path godot --script res://scripts/evaluator/league_evaluator_cli.gd -- --leagues all --seasons 1 --hours 0 --json --output result.json
```

途中で止めた評価の再開（保存先のフォルダか `checkpoint.json` を指定します）:

```
$GODOT_BIN --headless --path godot --script res://scripts/evaluator/league_evaluator_cli.gd -- --resume <保存先のフォルダ> --json
```

## 引数

Python版と同じ名前と既定値です。

| 引数 | 既定値 | 内容 |
| --- | --- | --- |
| `--template` | `default` | リーグテンプレートのID |
| `--leagues` | `all` | 対象のリーグ名（カンマ区切り）。`all` は2チーム以上のリーグ全部 |
| `--hours` | `8.0` | 実行時間の上限（時間）。`0` で無制限 |
| `--seasons` | `0` | 完走するシーズン数の上限。`0` で無制限 |
| `--quality` | `PRECISE` | `ULTRA_PRECISE` / `PRECISE` / `NORMAL` / `LIGHT` |
| `--cpu-limit` | `100` | 使うCPUの割合（%）。稼働割合の計算に使う |
| `--processes` | `auto` | 同時に計算する試合の数。`auto` または1以上の整数。0以下と数でない値は終了コード2 |
| `--max-processes` | `8` | `auto` のときの上限 |
| `--sample-every-steps` | `18` | 受け付けますが、Godot版では効果がありません（既知の差を参照） |
| `--max-matchdays` | `0` | 実行する試合日の上限。`0` で無制限 |
| `--stop-on-error` / `--no-stop-on-error` | 両方無し | 同時指定は受け付けます。Godot版は未完走の試合日で必ず止まります（後述） |
| `--output-name` | 実行時刻 | 保存先のフォルダ名（記号は `_` に置き換えます） |
| `--resume` | 無し | 再開する保存先のフォルダ、または `checkpoint.json` |
| `--list-templates` | 無し | テンプレートの一覧を表示して終了 |
| `--json` | 無し | 結果を1つのJSONで表示 |
| `--dry-run` | 無し | 計画だけを表示。試合もフォルダも作りません |
| `--output` | 無し | 結果JSONを書くパス（既存のファイルは `--overwrite` が無ければ拒否） |
| `--overwrite` | 無し | `--output` の既存のファイルを置き換える |
| `--debug` | 無し | 受け付けますが、Godot版では追加の表示はありません |
| `--output-dir` | `user_data/logs/development_evaluation` 相当 | （Godot版のみ）保存先の親フォルダ。試験で使います |
| `--step-limit` | `18000` | （Godot版のみ）1試合の計算の刻みの上限。短い試験で使います |

## 出力

保存先は既定で `development_evaluation` の下に `league_eval_YYYYMMDD_HHMMSS` というフォルダを作ります。同じ名前があれば `_2`、`_3` と付けます。既存のフォルダは上書きしません。

| ファイル | 内容 |
| --- | --- |
| `config.json` | 実行時の設定 |
| `matches.jsonl` | 試合ごとの結果（一行に一試合。時刻の欄あり） |
| `seasons.jsonl` | シーズンごとの記録 |
| `events.jsonl` | 開始・試合日の開始と完了などの出来事 |
| `errors.jsonl` | 失敗と未完走の試合。理由つき |
| `checkpoint.json` | 再開のための状態（試合日ごとに更新） |
| `summary.json` | 集計（状態・試合数・シーズン数・失敗数・時間の統計・チームの順位表） |
| `team_summary.csv` | チームごとの集計（Python版と同じ列） |
| `commands.csv` | 行動の件数（Godot版では空。BOMだけのCSV） |
| `performance.csv` | 試合ごとの時間・刻み数・完走の有無 |

`--output` の結果JSONは、`command`、`status`、`errors`、`warnings`、`artifacts`、`summary` を持ちます（共通の形は[開発者CLI契約](開発者CLI契約.md)に従います）。

## 終了コード

| 値 | 意味 |
| --- | --- |
| 0 | 成功（dry-runを含む） |
| 1 | 入力データが無効（チェックポイントの内容が読めない） |
| 2 | 使い方の誤り（引数の値、リーグ名、再開先の不在、既存の `--output`） |
| 3 | 実行の失敗 |
| 4 | 部分的・未完走・中断（未完走の試合日があった、`status` が `error` や `interrupted`） |

## 再開

- 試合日ごとに `checkpoint.json` を書きます。再開は、最後に書いた試合日の次から続けます。
- 試合の結果は、記録が済んだ試合日だけ `matches.jsonl` と順位表に入ります。途中の試合日の結果は記録されません。そのため再開しても二重に数えません。
- 同じ seed・同じ設定で、通しの実行と再開を行うと、試合の結果と順位表が一致します（`run_league_evaluator_checks` で確かめています。本数1と2の一致も同じ検査です）。
- チェックポイントの内容が読めないときは終了コード1です。再開先が無いときは終了コード2です。

## 失敗と未完走

- 試合が計算の途中で失敗したときは、理由を `errors.jsonl` に書き、その試合は失敗として扱います。
- 未完走の試合は、刻みの上限を2倍にして1回だけ計算し直します。それでも完走しなければ、`match_incomplete_after_retry` を `errors.jsonl` に書きます。
- 未完走の試合が一つでもある試合日は記録しません。実行の状態は `error` になり、終了コードは4です。Python版も同じ動きです。
- 試合の計算は子プロセス（`LeagueMatchPool`）で行います。終了時には、子プロセスを待つか止めてから終わります。

## 既知の差

Python版と違う所は次のとおりです。

1. 試合ごとの計算時間（`wall_seconds`）は0です。子プロセスの結果に計算時間が無いためです。そのため、時間の平均・95パーセンタイル・最大は0になります。
2. 行動の件数、奪取、ターンオーバー、残りのスタミナ、密集、横幅などの詳細項目は0です（Godotの試合結果に無いためです）。`commands.csv` は見出しの無いBOMだけのCSVになります。
3. 既定の品質（`PRECISE`）とCPUの割合（`100`）は、Python版のように `performance_settings.json` を読まず、コードの既定値を使います。
4. リーグの定義は、ゲームの読み込み先（利用者の設定を先に、無ければ同梱の既定）から読みます。Python版のようにリポジトリのファイルだけは読みません。
5. チェックポイントの `manager_state` の中身は、Godotのセーブ形式（`LeagueSaveCodec`）です。Python版のチェックポイントとは互換がありません。
6. `--sample-every-steps` は受け付けますが、何もしません。`--debug` も、追加の表示はしません（GDScriptの流れに例外の追跡はありません）。
7. Ctrl+C（割り込み）は扱いません。プロセスが止まるだけです。最後に書いた試合日の次から、`--resume` で再開できます。
8. 未完走の扱いは、Python版の実際の動き（試合日を記録せず、実行を `error` で止める）に合わせました。仕様の文言（「他の試合は続ける」）とは違うため、利用者の判断が必要です。
9. `--stop-on-error` と `--no-stop-on-error` は受け付けますが、Godot版では値を使いません。未完走の試合日では常に止まります。
10. Godot版だけの引数として `--output-dir` と `--step-limit` があります。

## 試験

- `godot/tests/run_league_evaluator_checks.gd`（`--oracle` に参照fixtureを渡す）: 集計（summary）と三つのCSVを、Pythonの参照値と照合します。小数の表記、`--processes` の受け入れ、本数1と2の一致、再開と通しの一致、未完走の記録、日の記録の有無を確かめます。試合は決まった計算の差し替えで動かし、子プロセスは使いません。約4秒です。
- `scripts/tools/godot_evaluator_cli_checks.py` の `run_league_evaluator_cli_checks`: CLIを実プロセスで7回起動します。dry-run、`--processes` の誤り、リーグ名の誤り、再開先の不在、壊れたチェックポイント、既存の `--output` の保護、子プロセスによる未完走の記録（終了コード4）を確かめます。
- `scripts/tools/godot_league_evaluator_fixture.py`: 参照値（集計・CSV・小数表記・`--processes`）を書き出します。`tests/test_godot_league_evaluator_fixture.py` で確かめます。
- 実行: `python3 -m scripts.tools.godot_runner test --one run_league_evaluator_checks`（両方を順に行います。約23秒）。

確認できていないこと:

- 子プロセスを使った本数2の通しと再開の一致は、CLIの起動では確かめていません（一致の確認は差し替えの計算で行いました）。
- 子プロセスが終了後に残らないことは、確かめていません。
- 実際のシーズンを完走させる長時間の実行は行っていません。
