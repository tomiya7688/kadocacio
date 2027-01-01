# カドカルチョ AI開発チートシート

このファイルはAIエージェント向けの最短作業地図。ユーザーの最新指示が常に優先される。
README/SPECを最初から全読せず、まずこの地図と`rg`で対象だけを読むこと。

## 30秒セットアップ

- 正式プロジェクト: 現在のGitルート。この環境では `E:\projects\kadocacio`（古いCドライブの同名コピーへ作業しない）。
- Python: `.venv\Scripts\python.exe`
- Godot開発入口: `godot/README.md`、`run_godot.bat [run|check|test|smoke|ui-test]`。`GODOT_BIN`または`--engine`で `godot/engine_version.txt` の固定版を指定。入口・設定・チーム/会場選択、試合状態/時計/RNGと自由ボール物理/境界/接触候補はGodot。選手物理/AI/接触成否/再開/エディタ本体は未移行。通常プレイ入口はまだPython。
- Godot試合境界: `doc/試合境界契約.md`、`scripts/core/match_protocol.py` が正本。`godot_match_contract --write` で定義を導出、`godot_runner test` で公開fixtureの読込/差分を検証。観測再出力は演算互換の証明ではない。
- Godot試合核: `doc/Godot試合核.md`、`godot/scripts/match/match_kernel.gd` / `core/fixed_step_driver.gd` / `core/python_random_stream.gd`。未接続の通常プレイは時計更新前に拒否。`godot_runner test` で初期状態/固定更新/乱数を実行照合するが全試合互換ではない。
- Godotボール: `doc/Godotボール物理.md`、`godot/scripts/match/ball_*_system.gd` / `ball_contact_query.gd`。`godot_ball_fixture` と実Godotで弾道/境界/接触候補を照合。未解決の接触/ゴール/場外は次STEPを拒否し、成否と再開は#128/#129へ接続する。疲労補正済み接触ジャンプ精度の更新は#126。
- Godot試合表示: [`doc/Godot試合表示.md`](doc/Godot試合表示.md)、`godot/scripts/app/match_view/`、`godot/tests/match_view_tests.gd`。観客席の座標は `match_spectator_seats.gd`、観客とレア観客の抽選は `match_spectator_crowd.gd`。
- 作業手順・マージ条件・レビュー運用: [エージェント作業手順](doc/エージェント作業手順.md)、[共通運用手順](doc/共通運用手順.md)、[使用量削減方針](doc/使用量削減方針.md)、[エージェント協働](doc/エージェント協働.md)
- 配布物・Releaseの署名と検証: `doc/配布物の署名方針.md`
- 開発者ツールの対応範囲（shell・JSON・GUI専用の一覧）: [開発者ツール対応表](doc/開発者ツール対応表.md)
- 開発者CLIの`--json`・終了コード・dry-run契約: [開発者CLI契約](doc/開発者CLI契約.md)
- Pythonの整形（変更分だけ・固定版Ruff）: [Python整形](doc/Python整形.md)
- 起動: `run_game.bat`（Godot版）/ `run_game_python.bat`（旧Python版）
- 作業開始: リモートをfetchしてPRの依存順を確認し、`start_task.bat [ISSUE_NUMBER]`。番号指定時はそのIssue、未指定時は `task_selection.json` の方針で着手可能なopen Issueを1件だけ選び、`context/<issue>/`へTask Capsuleを生成する。
- Issue一覧本文を広く読まず、`start_task.bat` が選んだ1件と生成されたTask Capsuleから開始する。
- 対象が `scripts/app|core|match|league|team|tools` 配下なら、そのフォルダの `CONTEXT.md` を先に読む。`CONTEXT.md` は自動生成物なので手編集せず、`python -m scripts.tools.context_docs` で更新する。
- ルートのPythonは`main.py`だけに保ち、実装は必ず`scripts/`の役割別パッケージへ置く。
- importは`from scripts.<role>...`の絶対importを使う。
- データパスを`__file__`から再計算せず、`scripts/core/paths.py`を使う。
- Git状態は作業開始時に確認する。全ファイルが未追跡に見える履歴があるため、`git diff`だけで変更範囲を判断しない。

## 変更してはいけない基本契約

- 現行の参照実装はPython/Pygame、移行先はGodot/型付きGDScript。試合表示は3Dを維持し、2Dトップビューへ戻さない。
- ジャンプはAIの自動判断。Jキー等の手動ジャンプを追加しない。
- 試合時計は実時間1秒で試合内10秒、90分で終了。
- 倍速順は`1, 2, 3, 5, 10, 100`。
- 物理・AIの固定ステップは最大`0.05`秒。高速処理でも時計だけを飛ばさない。
- 描画あり、ヘッドレス、リーグ、チューナーは同じ`Match`判定を使う。簡易結果式へ置換しない。
- セットプレー準備中はその試合の試合時計だけ止める。他会場までは止めない。
- 試合演算へ新しい直接`pygame`依存を増やさない。座標型は`scripts/core/simulation_geometry.py`を交換点として使う。

## 優先作業: Godot移行

- 管理Issueは #119、実装単位と依存は [`doc/Godot移行.md`](doc/Godot移行.md)。最初は #120。通常の新機能・Pygameの見た目追加より移行を優先する。
- 優先度はP0=緊急対応専用、P1=優先、P2=通常（未指定時もP2）、P3=後回し可、P4=将来予定。重要なリファクタや移行でも緊急でなければP0を使わない。正本は [`doc/Issue優先度方針.md`](doc/Issue優先度方針.md)。
- 自動選択はP0→P1→P2→P3→P4。同じ優先度内で着手可能なgodot-migration、次にIssue番号順。優先度ラベルを正とし旧タイトル表記も読める。tracking/blocked/in-reviewは除外する。P0はbugラベルの有無で制限しない。
- 作業前とPR検証後に前提Issue/PRを確認し、検証済みの依存を持つ後続だけblockedを解除する。未マージPRへ積む場合はそのブランチを基準にし、既存のPR順を壊さない。
- 検証済み実装PRを作ったIssueはin-reviewへ移す。明示番号指定は自動選択を迂回するので、依存待ちを無視しない。
- Python版は比較用に残し、JSON/セーブ互換・同じ試合核・能力値の作用を維持する。移行先の検証前に削除・通常入口切替をしない。
- Godotも1クラス1ファイル/1責務。UI/表示とNode無しの演算/データを分け、Pythonの巨大クラスを丸写ししない。重い処理のネイティブ化は90試合の実測後に判断する。

## 能力値とJSON

- 現行能力値は`0..5500`。内部では`0..1`へ正規化する。
- 範囲、旧`50..1250`変換、ランクは`scripts/core/stat_scale.py`だけを正とする。
- ランク: `S 5000 / A+ 4500 / A- 4000 / B+ 3500 / B- 3000 / C+ 2500 / C- 2000 / D+ 1500 / D 1000 / E+ 500 / E- 0`。
- メタデータなしのチームJSONは旧スケールとして読む。既存互換を壊さない。
- `戦術への忠実さ`は能力値ではなく`0..100`。高いほど指示に忠実、低いほど柔軟。
- チームJSONの正式編集キーは日本語。旧英語キーも読める。
- 先発は7〜11人、GKは1人以上。FW/MF/DFは0人でも有効。
- チーム追加・変更時は`teams/**/*.json`と`teameditor_templete/*.json`の両方を確認する。

## コード地図

| 変更対象 | 主な場所 | 先に走らせるテスト |
|---|---|---|
| 起動、入力、画面遷移、ポーズ | `scripts/app/game_app.py` | `test_pause_menu.py`, `test_tournaments_and_ime.py` |
| 3D投影、選手・コート・UI描画 | `scripts/app/rendering.py` | 起動スモーク＋関連画面テスト |
| ユニフォーム描画 | `scripts/app/uniform_rendering.py` | `test_uniforms.py`, `test_rendering_smoke.py` |
| CPU上限・GPU/CPU表示 | `scripts/core/performance_settings.py`, `performance_settings_model.py`, `cpu_usage_limiter.py`, `scripts/app/performance_backend.py` | `test_performance_settings.py`, ダミーSDL起動 |
| 共通定数、時計、コート | `scripts/core/settings.py` | `test_restart_clock.py` |
| 固定ステップ、ヘッドレス | `scripts/core/simulation_runtime.py`, `realtime_simulation_driver.py`, `simulation_limits.py` | `test_simulation_runtime.py`, `test_simulation_driver.py` |
| 試合進行、パス、シュート、GK、反則 | `scripts/match/match_engine.py` | `test_pass_logic.py`, `test_goal_urgency.py`, `test_ai_tactical_lookahead.py` |
| 選手・チーム・ボール状態 | `scripts/match/player.py`, `team.py`, `ball.py`（`entities.py`は互換窓口） | `test_effective_stat_cache.py` |
| AI効用・判断差 | `scripts/match/intelligence_system.py` | `test_intelligence_scaling.py`, `test_ai_planning.py` |
| コマンド | `scripts/match/player_commands.py` | AI/パス系テスト |
| スタミナ、技術、ジャンプ、フィジカル | 各`scripts/match/*_system.py` | 同名・近接機能のテスト |
| 監督 | `scripts/match/manager_system.py`＋`match_engine.py`（Godot: `godot/scripts/match/manager_ai_system.gd`・`manager_decision_rules.gd`・`substitution_system.gd`） | `test_manager_system.py`, `godot/tests/manager_ai_tests.gd` |
| チーム読込・旧キー互換 | `scripts/team/team_data.py` | `test_stat_scale.py`, `test_flexible_formations.py` |
| チームエディタ | `scripts/team/team_editor.py`, `team_editor_data.py`（Godot: `godot/scripts/app/team_editor/`、[`doc/Godotチームエディタ.md`](doc/Godotチームエディタ.md)） | `test_team_file_organization.py`, `test_team_editor_tuner_scope.py`, `godot/tests/team_editor_session_tests.gd`, `godot/tests/team_editor_screen_tests.gd` |
| リーグエディタ | `scripts/league/league_rendering.py`, `league_templates.py`（Godot: `godot/scripts/app/league_editor/`、[`doc/Godotリーグエディタ.md`](doc/Godotリーグエディタ.md)） | `test_league_team_browser.py`, `test_tournaments_and_ime.py`, `godot/tests/league_editor_session_tests.gd`, `godot/tests/league_editor_screen_tests.gd` |
| ユニフォームデータ・エディタ | `scripts/team/uniform_data.py`, `uniform_editor.py`, `uniforms/` | `test_uniforms.py` |
| チーム生成基準値・補正 | `scripts/team/team_template_profile.py`, `teameditor_templete/editor_options.json` | `test_team_template_profiles.py` |
| K1～K9開発チーム生成・評価後再配置 | `scripts/tools/generate_k_league_teams.py`, `reseed_k_league_teams.py`, `teameditor_templete/k_league_generation.json` | `test_k_league_team_generator.py`, `test_k_league_reseed.py`＋CLIプレビュー |
| チューナー | `scripts/team/team_tuner.py`（Godot: `godot/scripts/tuner/`・`godot/scripts/app/team_editor/team_editor_tuner*.gd`、[`doc/Godotチームチューナー.md`](doc/Godotチームチューナー.md)） | `test_team_tuner_means.py`, `test_team_tuner_optimizer.py`, `godot/tests/run_team_tuner_checks.gd`, `godot/tests/team_tuner_screen_tests.gd` |
| リーグ・同時試合・保存 | `scripts/league/league_manager.py`, `league_simulation_session.py`, `league_simulation_workers.py`, `league_worker_budget.py` | `test_league_manager.py`, `test_restart_clock.py` |
| リーグ一覧UI | `scripts/league/*_view.py`, `league_rendering.py` | `test_league_live_view.py`, `test_league_schedule_view.py`, `test_league_team_browser.py` |
| AI評価・負荷試験 | `scripts/tools/ai_evaluator.py`, `league_stress_test.py`, `developer_league_evaluator.py` | `test_developer_league_evaluator.py`＋CLIヘルプ＋必要な実測 |

## データ地図

- `teams/`: 再帰的に読むチームJSON。フォルダ構成も機能の一部。
- `teameditor_templete/`: エディタ選択肢、能力カテゴリ、ランク、フォーメーション。
- `leagues.json`: リーグ・トーナメント定義とチーム配置。
- `performance_settings.json`: CPU演算枠の上限とGPU描画の有効設定。
- `user_data/saves/`: 実行時リーグセーブ。開始時の参加チーム能力スナップショットを持つ。Git管理しない。
- ルートの `league_state.json`: 新規環境へseedする既定データ。実行中の状態ファイルではない。
- `task_selection.json`: 同一優先度内で優先するカテゴリラベルと除外ラベル。ゲームの実行設定ではない。
- `assets/`: スタジアム、観客等。
- `user_data/logs/ai_evaluation/`, `user_data/logs/performance/`: AI評価・性能実測の実行時出力。Git管理しない。
- `user_data/logs/development_evaluation/`: 放置リーグ評価のJSONL、CSV、チェックポイント。通常のリーグセーブとは独立。
- `user_data/logs/development_reseed_backup/`: Kリーグ再配置前のチームとリーグテンプレート。Git管理しない。
- `teams/カルチョビット/`: 参考データで公開対象外。削除・公開・一括変換は明示指示時のみ。

## 検証コマンド

Windows `cmd.exe`想定。PowerShellがエラー1920になる環境では無理に使わない。

```bat
set SDL_VIDEODRIVER=dummy& set SDL_AUDIODRIVER=dummy& set KADOKA_DISABLE_GPU=1& .venv\Scripts\python.exe -m unittest discover -s tests -v
.venv\Scripts\python.exe -m compileall -q main.py scripts tests
.venv\Scripts\python.exe -m scripts.tools.migrate_stat_scale --dry-run
.venv\Scripts\python.exe -m scripts.tools.ai_evaluator --help
```

- 小変更は対応表のテストを先に実行し、完了前に全テストを実行する。
- 2026-09-02時点の基準は全188テスト成功。件数より終了コードを信頼する。
- 高速化では、同じ乱数シード・固定ステップで結果傾向が維持されることも確認する。

## 作業ルール

- 宣言コメントは `doc/コメント規約.md` と指定のJson-like-comment-outs日本語正本に従う。変更したクラスへ責務・フィールド、関数へ責務・処理・引数・戻り値を宣言直前に記す。空の説明や逐語訳で代替しない。PRの実base/headを `scripts.tools.static_analysis.json_like_comments` で検査し、本文を実装と照合する。コメント不足のPRは差し戻し、閉じられたPRも確認する。
- 調査は`rg`/`rg --files`から始め、巨大なREADMEや`match_engine.py`を丸ごと読まない。
- 一つの挙動に複数の実装を作らず、既存コマンド・能力・固定ステップへ接続する。
- 原則として一つのPythonファイルにはクラスを一つだけ置き、追加・移動時は`doc/クラス一覧.md`も更新する。
- クラスは一覧に書ける一つの役割へ絞り、別の役割はサービスまたは値オブジェクトとして別ファイルへ分ける。
- 関数は検証、計算、状態変更、入出力のいずれか一処理へ絞る。ホットパスでは分割による一時オブジェクト生成を増やさない。
- マルチプロセスへ渡す関数とデータはpickle可能に保ち、ワーカー入口はモジュール直下に置く。
- JSONを機械変換する場合は再実行可能なツールにし、`--dry-run`と範囲検証を用意する。
- READMEは人間向け概要、SPECは深い仕様確認用。対象見出しだけ`rg -n`して読む。
- 実装やデータを変更した場合は、`doc/versions.md`の先頭へ指定形式のバージョン記録を追記する。
- 最終報告には変更ファイル、互換性への影響、実行したテスト、未検証事項を短く記載する。

## 継承の共通規約（必須・レビュー基準）

### 禁止：具象クラス起点の連続継承

- **具象クラス A を継承するクラス B を、クラス C がさらに継承してはならない。** すなわち `具象 A → B → C` を禁止する。中間の B が具象か抽象かは問わない。
- **`抽象 A → 具象 B → C` は、この禁止規則の違反ではない。** ただし設計・可読性のレビューは必要とする。
- この規則単独では `具象 A → B` の一段の継承を一律には禁止しない。ただし、既存の「具象クラスの継承そのものを禁止」など、より厳しいプロジェクト規則を常に優先する。
- 言語に暗黙で存在する `Object` / `System.Object` / `java.lang.Object` 等の最上位基底型、インターフェースの継承・実装はこの違反判定の対象外とする。

### 継承を選ぶ前の設計原則

- **具体的な処理を持つクラスの継承は原則として避ける。** 抽象クラスであっても具体的な実装を持つなら同じ。継承関係そのものに意味がなく、処理の再利用だけが目的なら委譲・合成を優先する。
- 基底型と派生型に共通する意味のある形・契約が実際に存在する、または同じ形の型が今後必要になると合理的に予想できる場合に限って継承を検討する。抽象化・継承階層を「いつか使うかもしれない」というだけで作らない。
- 形式上許可される継承でも、階層が読みづらい、責務の理解が難しい、変更の波及が過大、置換可能性が成立しない等の問題があれば**レビューで不合格**とする。「禁止規則に抵触しない」は設計の承認を意味しない。

### 適用範囲と例外

- 当該プロジェクトが意図的にその継承構造を採用し、設計正本に理由・適用範囲を明記している箇所は例外とする。単に既存コードに同じ形があることを例外の根拠にしない。
- コンパイラ・解析器が入力として扱う言語の継承仕様、サンプル、検証用fixtureと、プロジェクト自身の実装規約を区別する。
- 新規・変更するプロジェクト所有コードへ適用し、無関係な既存コードの一斉書き換えを要求しない。

## サブエージェントの使い方

- 実装（コード・テスト・スクリプトの作成と修正）は必ずサブエージェントが行う。主担当は設計・依頼文・結果の確認を受け持つ。
- 担当: `implementer`（haiku、基本）、`implementer-sonnet`（複数ファイル・込み入った不具合）、`implementer-opus`（設計をまたぐ難所。指定を許可済み）。
- 調査や長い出力の要約は読み取り専用のサブエージェントに分け、結論だけを受け取る。
- 同じファイルを複数のエージェントに同時に編集させない。サブエージェントから別のサブエージェントを起動しない。
- 返ってきた結果は、重要な点だけ主担当が原典で確認する。

