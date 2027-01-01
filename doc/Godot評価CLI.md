# Godot評価CLI（#141 前半）

## 要約

- 目的: Python版の `scripts/tools/ai_evaluator.py`（能力値を変えて試合を繰り返し、得点・勝率・AIの行動の違いをJSON/CSVに出す）と `scripts/tools/match_repro_check.py`（同じ入力で画面なしと画面ありの試合が一致するかを調べる）を、Godotの試合計算で動く2つのCLIとして移植します。
- 状態: 実装し、Godot内の検査（`run_ai_evaluator_checks`・`run_match_repro_checks`）と、CLIを実際に起動する検査が通っています。並列（子プロセス）とCPU上限は、汎用の親 `WorkerJobPool` で動きます（後述）。
- 範囲: 評価CLIは能力値の比較・計画・集計・JSON/CSV出力です。再現確認CLIは画面なしの2回の一致と、画面ありの描画データ読み取りとの一致です。
- 配布: Pythonが無くても、Godot本体と `--script` の引数だけで動きます。計算・集計・出力はGDScript側にあります。
- 最終確認日: 2027-01-01
- 関連文書: [Godot移行](Godot移行.md)、[開発者CLI契約](開発者CLI契約.md)、[開発者ツール対応表](開発者ツール対応表.md)、[Godot試合核](Godot試合核.md)、[試合再現性](試合再現性.md)

## 起動の形

Godot 4.7.2 の実行ファイルを `GODOT_BIN` に入れ、プロジェクトの `godot/` を指定します。`--` の後ろがCLIの引数です。

```text
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/ai_evaluator_cli.gd -- <引数>
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/match_repro_cli.gd -- <引数>
```

Godotは起動時に版の表示（`Godot Engine v4.7.2...`）を標準出力へ書きます。`--json` の出力を読むときは、最初の `{` から後ろをJSONとして読んでください。

## 構成

表示と計算を分け、1クラス1ファイルにしています。共通部品（引数・終了コード・結果・出力）は、後で作る「リーグの長時間評価」でも使えるように `godot/scripts/cli/` に置きました。

| ファイル | 責務 |
|---|---|
| `godot/scripts/cli/cli_exit_code.gd` | 終了コード（0完了・1入力データの不正・2入力の誤り・3実行の失敗・4一部のみ） |
| `godot/scripts/cli/cli_options.gd` | `--名前 値`・`--名前=値`・フラグの解釈 |
| `godot/scripts/cli/cli_result.gd` | 結果の辞書（status・command・summary・warnings・errors・artifacts）と問題の記録 |
| `godot/scripts/cli/cli_console.gd` | 結果の表示（`--json` はASCIIのJSON、通常は日本語の文）。警告は標準出力、誤りは標準エラー |
| `godot/scripts/cli/cli_output_files.gd` | 既存ファイルを上書きしない保存（`_2`・`_3` の付け足し、一時ファイルから改名） |
| `godot/scripts/evaluator/ai_evaluator_cli.gd` | 評価CLIの入口（引数 → 計画 → 実行 → 報告 → 保存） |
| `godot/scripts/evaluator/ai_evaluator_options.gd` | 数値列・並列数・能力名の解釈 |
| `godot/scripts/evaluator/ai_evaluator_plan.gd` | 検査の順（チーム → 相手 → 能力 → 値 → 試合数 → 並列数）と計画 |
| `godot/scripts/evaluator/ai_evaluator_variant.gd` | 能力値を書き換えた対象チームの作成（0〜5500に収める） |
| `godot/scripts/evaluator/ai_evaluator_job.gd` | 一試合の実行（完走・時間切れ・刻み上限）と指標の取り出し |
| `godot/scripts/evaluator/ai_evaluator_job_runner.gd` | 仕事の配列を受けて結果の配列を返す差し替え口（今は1件ずつ） |
| `godot/scripts/evaluator/ai_evaluator_telemetry.gd` | 行動・奪取・失いの集計（Python版の TeamTelemetry と同じ指標名） |
| `godot/scripts/evaluator/ai_evaluator_aggregate.gd` | 平均・完走数・打ち切り数・行動の平均（多い順、同数は名前順） |
| `godot/scripts/evaluator/ai_evaluator_report.gd` | JSON報告とCSV（BOM付き、CRLF） |
| `godot/scripts/evaluator/ai_evaluator_teams.gd` | チーム候補の読み込み（既存のチームJSON） |
| `godot/scripts/evaluator/match_repro_cli.gd` | 再現確認CLIの入口 |
| `godot/scripts/evaluator/match_repro_input.gd` | 入力記録の作成と検査（Python版の形式） |
| `godot/scripts/evaluator/match_repro_state.gd` | 試合状態の抜き出しと出来事の要約（SHA-256） |
| `godot/scripts/evaluator/match_repro_runner.gd` | 画面なし（刻みを直接進める）と描画データ読み取り（`MatchPlayback` と `MatchFrameReader`） |
| `godot/scripts/evaluator/match_repro_compare.gd` | 状態・出来事の比較と最初の違い |

試合の本体は既存の `godot/scripts/match/`（`MatchKernel`・`MatchPlayback`・`MatchFrameReader`）を使います。これらは変更していません。

検査は `godot/tests/run_ai_evaluator_checks.gd` と `godot/tests/run_match_repro_checks.gd` にあり、Python参照のfixtureは `scripts/tools/godot_ai_evaluator_fixture.py` と `scripts/tools/godot_match_repro_fixture.py` が作ります。CLIを実際に起動する検査は `scripts/tools/godot_evaluator_cli_checks.py` にあり、`godot_runner.py` の `check_order()` の末尾から呼びます。

## 評価CLI（ai_evaluator_cli）

### 使い方の例

```text
# 計画だけを確かめる（試合を動かさず、何も書かない）
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/ai_evaluator_cli.gd -- \
  --dry-run --team 熊本 --opponent 多摩 --values 0,2750,5500 --matches 2 --processes 3 --json

# 90分の試合を各能力値で2試合ずつ動かし、JSON報告とCSVを保存する
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/ai_evaluator_cli.gd -- \
  --team 熊本 --opponent 多摩 --parameter インテリジェンス --values 0,2750,5500 --matches 2 --full-match

# 時間切れの確認（実時間の上限を短くすると、終わった試合の結果が残る）
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/ai_evaluator_cli.gd -- \
  --team 熊本 --opponent 多摩 --values 0,5500 --matches 4 --wall-seconds 60 --output-dir ./out
```

### 引数

| 引数 | 既定値 | 内容 |
|---|---|---|
| `--team` | 必須 | 対象チーム（名前かID） |
| `--opponent` | 必須 | 相手チーム |
| `--parameter` | インテリジェンス | 書き換える能力（日本語名と英語の別名を受け付けます） |
| `--values` | 0,2750,5500 | 比較する値（カンマ区切り、0〜5500の整数） |
| `--matches` | 2 | 一つの値あたりの試合数（1以上の整数） |
| `--game-minutes` | 15 | 試合の目標時間（分）。下限は1分、上限は90分（5400秒）に収めます |
| `--full-match` | 偽 | 完走まで動かします（刻みの上限18000） |
| `--wall-seconds` | 30（`--full-match` の時は0） | 実時間の上限（秒）。0は無制限です。超えた試合は途中打ち切りとして記録します。Python版の既定は `--full-match` でも30ですが、90分の試合は1本20〜30秒かかり環境しだいで打ち切られるため、Godot版は無制限にします |
| `--processes` | 1 | 要求する並列数（数字または `auto`）。CPU上限で絞った後の本数で子プロセスが計算します（後述） |
| `--max-processes` | 8 | 並列数の上限 |
| `--cpu-limit` | 100 | CPU上限（％）。並列の本数と1本の稼働割合を絞ります（後述） |
| `--seed` | 72401 | 乱数の種。試合ごとに連番を使います |
| `--output-dir` | 利用者データの `logs/ai_evaluation` | 保存先フォルダ |
| `--dry-run` | 偽 | 計画だけを表示します。試合を動かさず、何も書きません |
| `--json` | 偽 | 結果を1つのJSONで出します |
| `--debug` | 偽 | 受け付けますが、今は表示を変えません |

### 出力

- 保存名は `ai_evaluation_<時刻>.json` と `.csv` です。同じ名前が既にあれば `_2`・`_3` を付けます。既存のファイルは上書きしません。
- 報告の欄は、`kind` が `measured`（実測）、`truncated`（途中で打ち切った試合）、`planned`（dry-runの予定）で区別します。
- 各行は `status`（measured か truncated）と `simulation`（完走したか・理由・刻み数・経過秒）を持ちます。
- 時間切れでも、終わった試合の行は残ります（終了コードは0です）。

### 終了コード

| 値 | 意味 | 例 |
|---|---|---|
| 0 | 完了（打ち切りを含む） | 通常の実行、`--wall-seconds` による打ち切り |
| 2 | 入力の誤り | 不明なチーム、範囲外の値（`invalid-value`）、不正な並列数 |
| 3 | 実行の失敗 | 試合の作成の拒否（`kernel-rejected`）、保存の失敗（`io-error`） |

dry-runで入力が正しければ0です。

## 再現確認CLI（match_repro_cli）

### 使い方の例

```text
# 同じ入力で画面なし2回と描画データの読み取りを動かし、一致を確かめる（600刻み）
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/match_repro_cli.gd -- \
  --home 熊本 --away 多摩 --seed 12345 --max-steps 600 --allow-partial

# 入力を保存し、報告を保存する（既存のファイルは上書きせず、終了コード2で止まります）
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/match_repro_cli.gd -- \
  --home 熊本 --away 多摩 --save-input ./input.json --save-report ./report.json --render-every 60

# 保存した入力を読み直す（チーム・試合設定の引数とは併用できません）
"$GODOT_BIN" --headless --path godot --script res://scripts/evaluator/match_repro_cli.gd -- \
  --load-input ./input.json --allow-partial
```

### 引数

| 引数 | 既定値 | 内容 |
|---|---|---|
| `--home` / `--away` | 必須（`--load-input` 以外） | 両チーム（名前かID） |
| `--seed` | 12345 | 乱数の種 |
| `--max-steps` | 18000 | 刻みの上限 |
| `--venue` | HOME | 会場（HOME・AWAY・NEUTRAL） |
| `--ai-rethink-multiplier` | 1.0 | AIの再判断の倍率 |
| `--render-every` | 60 | 描画データを読む刻みの間隔（1以上） |
| `--save-input` | なし | 入力記録の保存先（既存は上書きしない） |
| `--load-input` | なし | 入力記録の読み込み |
| `--save-report` | なし | 報告の保存先（既存は上書きしない） |
| `--allow-partial` | 偽 | 完走しなくても成功にします |

### 判定

- 終了コード0: 画面なしの一回目と二回目が一致し、画面ありと一致し、かつ（完走または `--allow-partial`）です。
- 終了コード1: 一致しない、または完走せず `--allow-partial` もない場合です。
- 終了コード2: 入力の誤り（会場・刻みの間隔・既存ファイル・併用の誤り）です。
- 終了コード3: 試合の作成に失敗しました。

報告のJSONは `{"format": "kadocalcio.match-repro-report", "version": 1, "input": 入力記録, "comparison": 比較結果}` の形です。入力記録は `kadocalcio.match-repro-input` の版1で、Python版の `match_repro_input` と同じ形を読めます。

## Python版との対応

| 項目 | Python版 | Godot版 |
|---|---|---|
| 評価CLI | `scripts/tools/ai_evaluator.py` | `godot/scripts/evaluator/ai_evaluator_cli.gd` |
| 再現確認CLI | `scripts/tools/match_repro_check.py` | `godot/scripts/evaluator/match_repro_cli.gd` |
| 入力記録 | `scripts/tools/match_repro_input.py` | `match_repro_input.gd`（形式と版は同じ） |
| 値の解釈 | `_parse_values`・`_parse_processes`・`_canonical_parameter` | `ai_evaluator_options.gd` |
| 計画 | `_plan` | `ai_evaluator_plan.gd` |
| 能力値の書き換え | `_with_parameter` | `ai_evaluator_variant.gd` |
| 集計 | `_aggregate` | `ai_evaluator_aggregate.gd`（同数の行動は名前順） |
| 保存 | `_free_output_paths`・`_write_outputs` | `cli_output_files.gd`・`ai_evaluator_report.gd` |
| 出来事の比較 | `compare_matches`・`_first_event_difference` | `match_repro_compare.gd`（履歴の要約は SHA-256） |
| 終了コード | 0・1・2・3 | 0・1・2・3（4は未使用） |
| 並列計算の親 | `ProcessPoolExecutor`（spawn） | `godot/scripts/worker/worker_job_pool.gd`（`WorkerJobPool`、汎用） |
| CPU上限の式 | `limited_worker_count`・`worker_duty_cycle` | `league_worker_budget.gd`（`LeagueWorkerBudget`、同じ式） |

## 並列計算とCPU上限

- 本数: 要求された並列数（`requested_process_count`）を、仕事の数と `--max-processes` で抑えます。さらに `--cpu-limit` で絞り、実際の本数を `process_count` に記録します（Python版の `limited_worker_count` と同じ式）。
- 稼働割合: 1本の稼働割合（`worker_duty_cycle`）は `worker_duty_cycle` と同じ式で決め、仕事の辞書の `cpu_duty_cycle` に入れて子へ渡します。1試合の刻みごとに、その割合に合うように短く眠ります（Python版の `cpu_duty_cycle` と同じ扱いです）。
- 本数1: 今までと同じく、同じプロセス内で1件ずつ計算します。
- 本数2以上: 汎用の親 `WorkerJobPool` が子プロセスへ1件ずつ配ります。子は `ai_evaluator`（`AiEvaluatorJob.run`）を1件計算し、結果を番号つきで返します。結果は入力と同じ順番に並べ直すので、本数を変えても集計は変わりません。
- 代替: 子を起動できない時は、残りを同じプロセス内で1件ずつ計算し、標準エラーと `warnings` に「計算用プロセスを起動できないため」の注意を出します。この時の `process_count` は1です。
- 時間だけが変わります: 稼働割合と本数は、試合の結果（得点・刻み数・出来事）を変えません。実時間の上限（`--wall-seconds`）で打ち切られた試合だけは、時間の違いで結果が変わることがあります。

### 並列の実測

条件: 熊本×多摩、値0・2750・5500を2試合ずつ（計6試合）、`--full-match`、4論理コア、各1回です。この時の上限は旧既定の30秒でした。

| 本数 | 実時間（秒） | 30秒で打ち切られた試合 |
|---|---|---|
| 1 | 129.0 | 0 |
| 2 | 75.4 | 2 |
| 3 | 53.1 | 0 |
| 4 | 62.4 | 3 |

- 1本と3本は、計算時間以外のCSVが一致しました。
- 2本と4本は打ち切りを含むため、結果も時間も同列に比べられません。`--full-match` の既定を無制限に変えた理由です。変更後の測り直しはまだ行っていません。

### 汎用の親（WorkerJobPool）

- 場所: `godot/scripts/worker/worker_job_pool.gd`。試合以外の計算（チームチューナーなど）も同じ親を使えます。
- 使い方: `WorkerJobPool.new(種類, 本数, 稼働割合, 代替の計算関数)` を作り、`begin(仕事の配列)` の後で `poll()` が真を返すまで呼びます。`results()` は入力と同じ順番の結果を返し、`cancel()` と `dispose()` は子を残しません。`cancel(0)` は子の終わりを待たずに強制終了します（画面の中止で使います。既定の `cancel()` は子が自分で終わるのを最大3秒待ちます）。
- 種類: 子の側は `WorkerJobRegistry` の表で決めます。1件を関数で計算する種類は `WorkerFunctionSession` を使い、`ai_evaluator` がこれに当たります。
- 障害: 子が落ちた仕事は1回だけやり直し、2回目は `{"error": ...}` の結果にして他の仕事は続けます。起動回数には上限（仕事の数×2＋本数＋2）があります。
- 同じ箱の再利用: `begin` を繰り返せます。各 `begin` は前の仕事の子を全て終わらせてから始めます。

## 未対応の点

- 乱数: Godot版は乱数の内部状態を比べません。比べるのは試合の状態と出来事の履歴です。
- 描画: 再現確認の「画面あり」は、描画データの読み取り（`MatchFrameReader`・`MatchPlayback`）を動かします。実際の画面ノードは動かしません。
- 同数の行動の並び: Python版は集合の順で並べるため同数の並びが定まりません。Godot版は名前順にします。比べるときは鍵で読んでください。
- CSVの数値の書式: 小数の桁がPython版と違うことがあります。
- 完走の上限: 完走の刻みは18000までです。通常の試合時間で終わらない場合は `--allow-partial` か `--max-steps` を使ってください。
- 標準出力の版表示: Godot本体が最初に出す版の行は、`--json` の出力を読むときに取り除いてください。
- 既定の保存先: 評価の保存先は利用者データの `logs/ai_evaluation` です（`.gitignore` の `ai_evaluation/` で除外されます）。
- 検査時間: 再現確認のCLIの完走検査（約66秒）は、手元の60秒の目安を超えるため検査には含めていません。検査は刻みを絞って行います。

## 検査

| 検査 | 内容 | 件数 |
|---|---|---|
| `run_ai_evaluator_checks` | 値・並列数・能力名・計画（CPU上限による本数と稼働割合を含む）・書き換え・集計をPython版と照合し、CLIを起動（正常・入力誤り・dry-run・時間切れ・上書きしない・並列2の起動） | Godot内の照合186件・CLI 6件 |
| `run_league_worker_process_checks` | 子の通信・親の死亡・中止・異常終了からの回復・起動失敗の戻し・1/2/3プロセスの一致に加え、AI評価の仕事を汎用の親で動かし、順番・落ちた子の隔離・再試行・代替・稼働割合・中止後の後始末を照合 | Godot内の照合65件（子の試験の全体。AI評価の仕事の検査を含みます） |
| `run_match_repro_checks` | 入力記録の検査・出来事の最初の違い・短い試合の一致、CLIを起動（一致・途中で止まった試合・会場の誤り・入力の保存と読み直し・報告の上書き防止） | Godot内の照合26件・CLI 5件 |

Python側の分岐は、`tests/test_godot_ai_evaluator_fixture.py`・`tests/test_godot_match_repro_fixture.py`・`tests/test_godot_evaluator_cli_checks.py` で100%（分岐）を確かめます。
