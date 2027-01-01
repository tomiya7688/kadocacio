# Godotリーグ評価CLI（#141 後半）

## 要約

- 目的: Python版の `scripts/tools/developer_league_evaluator.py` が行う、全リーグの長時間評価（複数シーズンの無人実行、試合の並列、失敗の記録、チェックポイントによる再開）を、Godot 4.7.2 のヘッドレスCLIで行えるようにします。
- 状態: 実装済みです。試合は計算用の子プロセス（`WorkerJobPool` の `league_eval` の種類）で行い、Python版で値を持っていた項目（試合時間、行動の件数、奪取・失い、密集、横幅、残りのスタミナ、再開の欄）を埋めています。検査は `run_league_evaluator_checks`（GDScript）と、CLIを実プロセスで起動する検査（10件）が通っています。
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
| `--processes` | `auto` | 同時に計算する試合の数（子プロセスの本数）。`auto` または1以上の整数。0以下と数でない値は終了コード2 |
| `--max-processes` | `8` | `auto` のときの上限 |
| `--sample-every-steps` | `18` | 行動・混雑・横幅・体力を観測する刻みの間隔（最小1）。試合の結果は変わりません |
| `--max-matchdays` | `0` | 実行する試合日の上限。`0` で無制限 |
| `--stop-on-error` / `--no-stop-on-error` | 両方無し | `--stop-on-error` は、評価の失敗（子の異常終了・拒否・返らない試合）が出た時点で止めます。再試行も未完走の記録もしません。両方付けた時は `--no-stop-on-error` が優先します（Godot版の動き）|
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
| `matches.jsonl` | 試合ごとの結果（一行に一試合。時刻の欄あり。計測の欄を含みます） |
| `seasons.jsonl` | シーズンごとの記録 |
| `events.jsonl` | 開始・試合日の開始と完了などの出来事 |
| `errors.jsonl` | 失敗と未完走の試合。理由つき |
| `checkpoint.json` | 再開のための状態（試合日ごとに更新） |
| `summary.json` | 集計（状態・試合数・シーズン数・失敗数・時間の統計・チームの順位表） |
| `team_summary.csv` | チームごとの集計（Python版と同じ列） |
| `commands.csv` | 行動の件数（チーム・行動・件数。件数の多い順、同数は最初に現れた順） |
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

- 書き込みに失敗したときは、評価を止めて `status` を `error` にします。分類は `output-write-failed` で、対象のパスと理由を `errors` に入れます。書けたファイルがあれば終了コードは4、何も書けなければ3です。状態を `pass` にはしません。

## 再開

- 試合日ごとに `checkpoint.json` を書きます。再開は、最後に書いた試合日の次から続けます。
- 再開するとき、`checkpoint.json` に記録済みの件数（`matches_completed`・`seasons_completed`）があれば、`matches.jsonl` と `seasons.jsonl` をその件数の行まで切り詰めてから続けます。記録の後でチェックポイントの前に止まった試合日の行を落とすためです。切り詰めたときは一行知らせます。途中で切れた末尾の行は数えずに落とします。件数の項目が無い古いチェックポイントは切り詰めず、行数で補います。
- `--step-limit` を再開のときに付けると、保存された刻みの上限を上書きします。0以下は1になります。
- 試合の結果は、記録が済んだ試合日だけ `matches.jsonl` と順位表に入ります。途中の試合日の結果は記録されません。そのため再開しても二重に数えません。
- 同じ seed・同じ設定で、通しの実行と再開を行うと、試合の結果と順位表が一致します（`run_league_evaluator_checks` で確かめています。本数1と2の一致も同じ検査です）。
- チェックポイントの内容が読めないときは終了コード1です。再開先が無いときは終了コード2です。

## 失敗と未完走

- 試合の計算は子プロセス（`WorkerJobPool`、種類 `league_eval`）で行います。子の本数は `--processes` と CPU上限で決めます。
- 子が異常終了した試合は `ChildCrashed`、拒否された試合は `MatchRejected`、返らなかった試合は `NoResult` として `errors.jsonl` に理由を書き、その試合は失敗として扱います。
- 未完走の試合（刻みの上限に達した試合）は、刻みの上限を2倍にして1回だけ計算し直します。それでも完走しなければ、`match_incomplete_after_retry` を `errors.jsonl` に書きます。
- `--stop-on-error` を付けると、評価の失敗の最初の一試合で止めます。止めた時は `試合評価に失敗しました: <試合ID>` を理由にし、再試行も `match_incomplete_after_retry` の記録もしません（Python版の `_failed_result` と同じ）。未完走（刻みの上限）は評価の失敗ではないため、付けていても従来どおり再試行と記録を行います。
- 未完走の試合が一つでもある試合日は記録しません。実行の状態は `error` になり、終了コードは4です。`--stop-on-error` の有無に関わらず、試合日は記録されず、状態は `error` です（Python版も同じ動きです）。
- 中断（内部の中断要求）の時は、子プロセスを止めて終わるまで待ってから終了します。

## 既知の差

Python版と違う所は次のとおりです。

1. 計測の値（行動の件数、奪取・失い、密集、横幅、ボールまでの距離、残りのスタミナ）は、Godotの試合から Python版と同じ定義で集計します。ただし、同じ試合を Python版と並べて値が一致するかは確かめていません。浮動小数点の計算の順が違う可能性があります。
2. 平均の丸めは、Python版の `statistics.mean` と同じ結果になるように、和を二重の浮動小数で求めて商を正しく丸めます。検査では一致を確かめています。
3. 既定の品質（`PRECISE`）とCPUの割合（`100`）は、Python版のように `performance_settings.json` を読まず、コードの既定値を使います。
4. リーグの定義は、ゲームの読み込み先（利用者の設定を先に、無ければ同梱の既定）から読みます。Python版のようにリポジトリのファイルだけは読みません。
5. チェックポイントの `manager_state` の中身は、Godotのセーブ形式（`LeagueSaveCodec`）です。Python版のチェックポイントとは互換がありません。
6. `--debug` は、追加の表示をしません（GDScriptの流れに例外の追跡はありません）。
7. Ctrl+C（割り込み）は扱いません。プロセスが止まるだけです。最後に書いた試合日の次から、`--resume` で再開できます。
8. 未完走の扱いは、Python版の実際の動き（試合日を記録せず、実行を `error` で止める）に合わせました。仕様の文言（「他の試合は続ける」）とは違うため、利用者の判断が必要です。
9. Godot版だけの引数として `--output-dir` と `--step-limit` があります。

## 試験

- `godot/tests/run_league_evaluator_checks.gd`（`--oracle` に参照fixtureを渡す）: 次を確かめます。
  - 1試合の仕事（`LeagueEvalJob`）と逐次の試合（`LeagueMatchSimulator`）が、得点・シュート・支配・得点者・歩数・完走・終了理由で一致すること。
  - 集計（summary）と三つのCSVを、Pythonの参照値と照合すること。合成の行（計測欄は0と0でない値の両方）を使います。
  - 子プロセスの本数1と2、同じプロセス内の計算の結果が一致すること。中断の後に子が残らないこと。
  - 観測の間隔を変えても試合結果が変わらず、行動の欄だけが変わること。
  - 評価の失敗で止める時と続ける時の違い（停止の理由、未完走の記録の有無）。
  - 書けない保存先（ファイルやフォルダの置き場所）で、状態が `error`・終了コード0以外になり、一試合も計算しないこと。
  - 記録の後でチェックポイントの前に止まった状態からの再開が、切り詰めを経て通しと一致すること。`--step-limit` の上書き。
  - 再開と通しの一致、未完走の記録、日の記録の有無、小数の表記、`--processes` の受け入れ。
- `scripts/tools/godot_evaluator_cli_checks.py` の `run_league_evaluator_cli_checks`: CLIを実プロセスで10回起動します。dry-run、`--processes` の誤り、リーグ名の誤り、再開先の不在、壊れたチェックポイント、既存の `--output` の保護、子プロセスによる未完走の記録（終了コード4）、子プロセス1本と2本の未完走の記録の一致、`--stop-on-error` を付けても未完走の記録が変わらないことを確かめます。
- `scripts/tools/godot_league_evaluator_fixture.py`: 参照値（集計・CSV・計測ありの集計・CSV・小数表記・`--processes`）を書き出します。`tests/test_godot_league_evaluator_fixture.py` で確かめます。
- 実行: `python3 -m scripts.tools.godot_runner test --one run_league_evaluator_checks`（両方を順に行います）。

## 確認できていないこと

- 完走する長時間の実行（1シーズン）の結果は、「1シーズンの実行結果」の欄に書きます。
- 同じ試合をPython版と並べた計測値の一致は確かめていません（既知の差の1）。
- 子プロセスを使った完走の試合の本数一致と、途中で止めての再開は、CLIの起動では確かめていません。GDScriptの検査（子プロセスの結果の一致・中断後の後始末）と、差し替えの計算による再開の一致で確かめています。
