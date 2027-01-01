# Godot裏試合（#137）

## 要約

- 目的: Python版の裏試合（同じ日の他会場の並列計算、独立した時計、観戦との同期、他会場速報）を、Godot版へ移します。
- 状態: 並列計算（複数スレッド）、並列数とCPU上限の決定、計算モードの適用、観戦と同期する独立時計、他会場速報、オート進行との接続を実装しました。並列=逐次の一致と中止・失敗の隔離を検査で確かめます。スレッドの伸び方は[実測](#実測)を参照してください。
- 最終確認日: 2027-01-01
- 関連文書: [Godotリーグ進行](Godotリーグ進行.md)、[Godot試合表示](Godot試合表示.md)、[Godot移行](Godot移行.md)、対象Issue [#137](https://github.com/tomiya7688/kadocacio/issues/137)

## 適用範囲

この文書は、裏試合の並列計算（`LeagueMatchPool` と `LeagueMatchWorker`）、並列数・CPU上限・計算モードの決定、観戦中の独立時計と同期、他会場速報の表示を扱います。リーグ進行の記録・保存は[Godotリーグ進行](Godotリーグ進行.md)、観戦画面そのものは[Godot試合表示](Godot試合表示.md)を参照してください。

対象外は次のとおりです。

- GPUによる試合演算（未実装。設定画面にも未実装と書きます）。
- 別プロセスによる計算（検討のみ。[実測](#実測)の結果で判断します）。

## Pythonとの対応

| Python（正） | Godot | 内容 |
| --- | --- | --- |
| `scripts/league/league_worker_budget.py` の `recommended_worker_count` | `league/league_worker_budget.gd`（`LeagueWorkerBudget.recommended_worker_count`） | CPU数から物理コア数（論理数+1の半分）を求め、1コア残し、1〜8に収め、CPU上限とメモリで絞ります。 |
| 同 `limited_worker_count` / `scripts/core/performance_settings.py` | `LeagueWorkerBudget.limited_worker_count` | 並列数に上限%を掛けて四捨五入し、1以上にします。 |
| 同 `worker_duty_cycle` | `LeagueWorkerBudget.worker_duty_cycle` | 稼働割合を 0.05〜1 に収めます。 |
| `scripts/core/performance_settings.py` の `LEAGUE_SIMULATION_MODES` | `league/league_simulation_mode.gd`（`LeagueSimulationMode`） | 超精密0.65・精密1.0・通常1.6・軽量2.4の再判断倍率と正規化です。 |
| `scripts/league/league_simulation_workers.py` | `app/league_progress/league_match_worker.gd` と `league_match_pool.gd` | 待ち行列を使う全件計算と、観戦中の同期計算です。 |
| `scripts/league/league_simulation_session.py` の `_run_synchronized_match_batch` | `league_match_worker.gd` の `_run_synced` と `league/league_sync_clock.gd` | 表の試合の演算秒を目標に、他会場を進めます。 |
| `scripts/core/cpu_usage_limiter.py` | `league/league_cpu_limiter.gd`（`LeagueCpuLimiter`） | 稼働割合に合わせて眠る時間を決めます（[既知の差](#既知の差)）。 |
| `scripts/league/league_live_view.py` の `merged_live_results` | `league/league_live_rows.gd`（`LeagueLiveRows.merged`） | 確定結果を優先して、現在状態の一覧を作ります。 |
| 同 `OTHER_MATCH_COLUMNS=3` / `VISIBLE_ROWS=9` | `LeagueLiveRows.COLUMNS` / `VISIBLE_ROWS` | 3列・9行で、表示範囲をスクロールします。 |
| `scripts/app/other_matches_view.py` | `app/match_view/match_other_matches.gd`（`MatchOtherMatches`） | 他会場速報の描画と操作です。 |
| `scripts/app/game_app.py` のOキー | `match_view.gd` のOキー（Escでも閉じる） | 表示の開閉です。Godotの既存の割当てと衝突しません。 |

## 構成

```mermaid
flowchart LR
  S[LeagueProgressSession] --> B[LeagueMatchBatch]
  B --> P[LeagueMatchPool]
  P --> W[LeagueMatchWorker 複数]
  W --> R[LeagueMatchRunner]
  W --> C[LeagueMatchControl]
  C --> L[LeagueLiveBoard]
  B --> K[LeagueSyncClock]
  V[MatchView] --> L
```

- `LeagueMatchBatch` は主スレッドだけが触ります。完了の記録、保存、進捗の表示を担当します。
- `LeagueMatchRunner` は1試合分の計算です。並列と逐次で同じ経路を使うため、結果が一致する構造になっています。
- `LeagueMatchControl` は待ち行列、中止フラグ、失敗の記録をまとめます。`LeagueLiveBoard` は各試合の現在状態と完了結果の受け渡し箱です。どちらも Mutex で守ります。

## スレッドの流れ

1. 主スレッドが並列数を決めます（`LeagueWorkerBudget.plan`）。
2. 主スレッドが `LeagueThreadWarmup.prepare` で共有の遅延読込みを済ませます。
3. 並列数ぶんのスレッドを起動します。全件計算は共有の待ち行列から試合を取り、観戦中の同期計算は試合を番号順に割り振ります。
4. 各スレッドは試合を刻み単位で進め、途中経過を `LeagueLiveBoard` へ出し、完了した結果を押し込みます。
5. 主スレッドは `poll` で結果を受け取り、完了順に記録します。
6. 中止・画面移動・終了では `cancel` で全スレッドへ止めるよう知らせ、`join_all` で全員の終了を待ってから戻ります。

失敗は試合ごとに閉じ込めます。1試合の失敗や拒否は、その試合の結果だけを失敗として返し、他の試合は続きます。GDScriptには例外の捕捉がないため、失敗は結果の形で表します。

## 独立時計と観戦の同期

- 観戦中は、同じ試合日の他会場を裏で同時に進めます。
- 目標の演算秒は表の試合の `simulation_elapsed` です。各会場は自分の演算秒が目標より先へ進まないように止まります。
- 停止（セットプレー等）は会場ごとに独立し、他会場の待ちで止まりません。
- 表の試合が終わると `finish_fast` で目標を無限にし、残りを最高速で完走させます（Pythonの `finish_remaining_as_fast_as_possible` 相当）。
- 刻みの予算は Python と同じで、同期中は20刻み、最高速は240刻みです。速報の更新間隔は通常5.0秒、最高速は60.0秒です。

## 計算モードと並列数の適用

- 設定（`ui_preferences`）のCPU上限と計算モードは、次に計算を始める時から反映します。実行中の計算には反映しません。
- 計算モードの倍率は、裏試合と観戦のAI判断の頻度に使います。
- 並列数は `LeagueWorkerBudget.plan` が決めます。メモリの見積りは Python と同じ320MB/試合（未測定）です。
- 現在の実装はスレッド方式です。[実測](#実測)の結果、並列の効果が出ないため、方式の変更（別プロセス）を推奨として報告しています。方式の確定は未決定です。

## スレッド安全の確認

| 共有の対象 | 状態 | 対応 |
| --- | --- | --- |
| `LooseBallSystem._shared`（遅延生成） | 試合ごとの状態は持たず、保存先は設定時に一度だけ決まります。遅延生成には競合があり得ます | `LeagueThreadWarmup.prepare` で主スレッドが先に作ります |
| `MatchProtocol.values` / `TeamContract.values` / `UiContract.values` / `TeamEditorContract.values` の遅延読込み | 読込みは主スレッドで済ませます | `LeagueThreadWarmup.prepare` で先に読みます。以後は読むだけです |
| `StrictJsonReader` の正規表現（遅延生成） | 契約の読込みの中で作られます | 上記の読込みで作られます |
| 試合の演算中に共有辞書を書き換える箇所 | 見つかりませんでした | 該当なし |
| 試合ごとの乱数・イベント・選手 | 試合ごとに独立した状態です | 該当なし |
| 共有辞書の毎刻みの読取り | 契約の値を毎刻み読むと、全スレッドで同じ参照数を更新し、並列の効果が出ません（[実測](#実測)） | `LeagueMatchRunner` は開始時に一度だけ読みます。残りの約40箇所は別担当の範囲で未修正です |

## 試験

- `godot/tests/league_parallel_tests.gd` が、並列数・CPU上限・計算モード・他会場速報・独立時計・失敗の隔離・中止と待ち合わせを検査します。
- 並列=逐次の一致は、同じ公開チームの組を「1本で順番に計算」と「複数スレッドで同時に計算」で比べ、得点と統計の全項目が一致することを確かめます。
- Python参照値は `scripts/tools/godot_league_parallel_fixture.py` が書き出します。試験は `scripts/tools/godot_runner.py` の `run_league_parallel_checks` から実行します。
- `tests/test_godot_league_parallel_fixture.py` が、fixtureの全分岐と実行の受け渡しを確かめます。

## 実測

条件: 公開チームの12試合（同じ組）、刻み上限3000、同じ実行ファイル、機械は4論理コアで、計測中の負荷平均は約10（他の作業と競合）です。負荷が高いため、実時間（wall）よりも「1試合あたりのCPU秒（作業分のみ）」を主な指標にします。

### スレッド（1プロセス内）

| スレッド数 | 実時間（秒） | 作業のCPU秒 | 1試合あたりCPU秒 | CPU÷実時間 |
| --- | --- | --- | --- | --- |
| 1 | 125.16 | 100.24 | 8.35 | 0.80 |
| 2 | 143.50 | 143.84 | 11.99 | 1.00 |
| 3 | 169.28 | 177.56 | 14.80 | 1.05 |
| 4 | 193.41 | 196.83 | 16.40 | 1.02 |

1試合あたりのCPU秒が、スレッド数とともに8.35から16.40へ約2倍になりました。取り合いが起きています。実時間も長くなり、並列の効果はありません。

### 別プロセス（試作。同じ12試合を子プロセスに分けた）

| プロセス数 | 実時間（秒） | 作業のCPU秒 | 1試合あたりCPU秒 |
| --- | --- | --- | --- |
| 1 | 145.86 | 94.79 | 7.90 |
| 2 | 74.75 | 94.70 | 7.89 |
| 3 | 45.10 | 89.90 | 7.49 |
| 4 | 54.38 | 130.15 | 10.85 |

2プロセスで実時間が約1.95倍、3プロセスで約3.2倍に速くなり、1試合あたりのCPU秒は増えません。4プロセスは4コアに負荷10の他作業が乗っているため、CPU秒が増えて3プロセスより遅くなりました。

### 原因の切り分け

同じ1スレッドと4スレッドで、作業の種類を変えて比べました（スループット比は、4スレッドの処理量を1スレッドの4倍と比べた値で、理想は4.0）。

| 作業 | スループット比 | 読み方 |
| --- | --- | --- |
| 整数計算のみ | 0.92 | 共有データに触れない。機械が混んでいるため、ほぼ伸びない基準 |
| 共有辞書（`MatchProtocol.values()["max_dt"]`）の読取り | 0.53 | 基準より明らかに悪い。共有の参照数の更新が原因と考えられる |
| static関数の呼出し | 1.30 | 基準の誤差の範囲。悪化しない |
| 小さなRefCountedの生成 | 0.81 | 基準に近い |

試合の計算では契約の辞書（`MatchProtocol` ・ `TeamContract` ・ `UiContract` など）を毎刻み読むため、全スレッドが同じ参照数を更新します。これが取り合いの主な原因です。

### 修正の範囲

- 済んだ修正: `LeagueMatchRunner` の `max_dt` を開始時に一度だけ読むように直しました。検査は113件成功です。
- 未修正: 契約の読取りは `godot/scripts/match/` と `godot/scripts/core/` の約40箇所にあり、別の担当が高速化中のため、この作業では触れません。ここを直すのが根本対策です。

### 推奨

- 推奨は別プロセス方式です。同じ実行ファイルを `--headless` で子として起動し、試合の仕事とCPU秒をJSONファイルで受け渡します。共有データを持たないため、スレッドの取り合いが起きません。
- 1スレッド内の並列化は、契約の読取りを直すまで効果がありません。
- 並列数は、この4コア機では3を上限にします。物理コアの式の結果（2）より多く取れますが、負荷が高い時は4で悪化しました。
- 方式は確定していません。実装の前に、配布版（EXE）での起動と、子の起動時間（プロジェクトの読込み）を確かめる必要があります。

## 既知の差

- メモリ見積りは Python と同じ320MB/試合です。スレッドではプロセスごとの使用量が違うため、実測していません。
- CPU上限は、壁時計の時間から眠る時間を決める近似です。Pythonのプロセス時間（process_time）とは一致しません。
- GDScriptに例外の捕捉がないため、失敗は結果の形で表します。
- Pythonは並列数をCPU上限で二重に絞ります（推奨値で一度、さらに `limited_worker_count` で再び）。Godotも同じ式を使うため、同じ結果になります。
- 設定の変更は次の計算から反映します。実行中の計算には反映しません。
- GPUによる試合演算は未実装です。
