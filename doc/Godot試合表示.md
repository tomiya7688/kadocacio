# Godot試合表示（#135）

## 要約

- 目的: Godot版の試合テストで両チームを選んで開始し、移植済みの試合演算を3Dで観戦できるようにします。
- 状態: 第一段（ピッチ・ゴール・ボール・選手・追従カメラ・最小HUD）と第二段（勝敗予想・試合統計・試合ログ・選手一覧）と、ボール保持者の名前・行動・体力バーの表示、能力ランク表示（Gキー）を実装済みです。観客やモーションなどは残件です。
- 最終確認日: 2026-12-27
- 関連文書: [Godot移行](Godot移行.md)、[Godot試合核](Godot試合核.md)、[試合境界契約](試合境界契約.md)、[Godot移行の対応表](../godot/README.md)、対象Issue [#135](https://github.com/tomiya7688/kadocacio/issues/135)

## 構成

表示は試合の状態を読むだけで、演算を変えません。すべて `godot/scripts/app/match_view/` に置きます。

| ファイル | 責務 |
|---|---|
| `match_view_session.gd` | 2チーム・会場・種から試合入力を作り、開始と刻み表の登録を行う |
| `match_playback.gd` | 実時間と速度からSTEP回数を決め、停止と速度の操作を送る |
| `match_frame_reader.gd` | 試合状態を表示用の値へ読み取る（状態を参照する唯一の場所） |
| `match_frame.gd` / `match_frame_player.gd` | 読み取った値（統計・キックオフ前の判定を含む） |
| `match_pitch_space.gd` | 寸法と、試合座標から3D座標への変換 |
| `match_pitch_builder.gd` / `match_meshes.gd` | 芝・ライン・ゴールと3D部品 |
| `match_player_node.gd` / `match_team_colors.gd` | 選手の部品とチーム色 |
| `match_owner_label.gd` | ボール保持者の行動名（Pythonの `draw_player_label` と同じ優先順）と体力バーの色 |
| `match_camera_follow.gd` | ボール追従とズームの計算 |
| `match_stage.gd` | 3Dの場面全体 |
| `match_hud.gd` | スコア・時計・操作・結果表示 |
| `match_prediction_panel.gd` | キックオフ前だけ出す勝敗予想（上中央、案内の下） |
| `match_stats_block.gd` | シュート数と支配率（右の観戦欄） |
| `match_log_block.gd` | 試合ログ（新しい順。件数か連番が変わった時だけ作り直す） |
| `match_side_panel.gd` | 右の観戦欄（統計・ログ・選手一覧ボタン） |
| `match_player_list.gd` | 選手一覧（両チームの状態。Lキーで開閉、Gキーで能力ランク表示へ切替） |
| `godot/scripts/match/match_prediction_rules.gd` / `match_team_forecast.gd` | 勝敗予想の計算（Node無し。Pythonの `prediction_system.py` と同じ式） |
| `match_view.gd` | 画面の組み立てと操作の中継 |

```mermaid
flowchart LR
  T[チーム選択画面] -->|MatchViewSession| V[観戦画面]
  V -->|経過秒| P[MatchPlayback]
  P -->|STEP・PAUSE・SET_SPEED| K[MatchKernel]
  K -->|状態| R[MatchFrameReader]
  R -->|MatchFrame| S[MatchStage]
  R -->|MatchFrame| H[MatchHud]
```

## 処理の流れ

1. チーム選択画面の開始ボタンで、`TeamDefinition.to_choice()` と会場区分（HOME・NEUTRAL・AWAY）から試合入力を作ります。形は `LeagueMatchSimulator` と同じです。略称が空のチームは、Python版のチーム一覧と同じく「KAD」（名前にkadokaを含む場合）か名前の先頭3文字を補います。種は開始のたびに変わります。

   得点時の案内「GOAL  略称」は移植済みの `goal_system.gd` が作ります。Python版の `scripts/match/match_engine.py` の `show_banner(f"GOAL  {scoring_team.short_name}", 2.2)` と同じです。
2. 入力か登録が拒否された場合は、選択画面に理由を表示して開始しません。
3. 毎フレーム、実時間×速度を固定幅（0.05秒）のSTEPへ変換します。駆動は既存の `FixedStepDriver` を使います。
4. 1フレームの上限は30STEPかつ約8ミリ秒です。追いつけない分は1.5秒までを残して捨てます。画面が固まらないようにするためで、値はPythonの `RealtimeSimulationDriver` に合わせています。
5. 進行中にSTEPが拒否された場合（刻み上限など）は、理由を結果欄に表示して止まります。
6. 画面が隠れている間（設定画面）は進めません。

速度と描画間隔はSTEP回数だけを変えます。同じ入力と種なら、同じSTEP数の得点と座標は一致します。

## 勝敗予想・統計・ログ・選手一覧（第二段）

- 予想は試合開始前の値を1回だけ計算し、以後は使い回します。表示はキックオフ案内中かつ試合時間が約0の時だけです（Pythonの `rendering.py` の条件と同じ）。
- 予想の式・丸め・百分率の配分（`percentage_triplet`）・支配率の丸めはPythonと同じです。`godot/tests/match_prediction_tests.gd` が `scripts/tools/godot_prediction_fixture.py` の参照値（30ケース＋丸めの境界）と照合します。
- 統計はシュート数と支配率（未記録は50%）です。ログは `MatchEventLog` の連番で新しい行だけを取り込みます。
- 選手一覧を開いても試合は進みます（Pythonの「一覧を開いても試合は進行します」と同じ）。選手の詳細は開いている時だけ読みます。
- 一覧を開いたまま結果欄が出た時（試合終了または進行エラー）は、一覧を閉じて結果欄の戻るボタンへフォーカスを移します。
- 状態を直接読むのは `match_frame_reader.gd` だけです。

Python版との違い:

- GKがいない時、Pythonは例外になりますが、Godotは予想を無効にして表示しません。
- ログは全件を保持し、画面には新しい6件を出します（Pythonは8件を保持して表示）。画面の高さ540に収めるためです。
- 支配率は文字と進捗バーだけで、チームの色と略称は使いません。
- 選手一覧は1人1行で、位置・名前・選手タイプ・状態・スタミナ・カードを出します。アライメントの詳細は出しません。
- 能力ランク（Pythonの `G` キー）は、表示中の選手一覧だけで切り替えます。一覧が閉じている時のGは何もしません（Pythonと同じ）。切替の状態は一覧を閉じても保持します。
- ランクは元の能力（`raw`）から求めるため、試合中の消耗では変わりません。分類・しきい値は契約JSON（`godot/data/team_editor_contract.json` の `rank`）から読み、計算は `scripts/data/team_rank.gd`（`TeamRank`）が行います。行は二段になり、二段目に分類ごとの短い名前とランク（例「キD  速E-」）を出します。見出しには短い名前と分類名の対応を出します。
- 選手一覧のキーは `L` です。Godotでは `P` が一時停止、`Tab` がフォーカス移動に使われるため、空いていた `L` にしました。

## ボール保持者の表示

ボールを持つ選手の頭上に「名前｜行動」と体力バーを出します。Pythonの `draw_player_label` と同じ規則です。

- 行動は `action_command` の表示名です。`skill_command` が待機以外ならそちらを、`technique_command` がトラップで直近のトラップの型があれば型をそのまま出します。表示名は `godot/data/match_contract.json` の `player_commands` から引きます。
- 高さは選手の足元から `63 × PLAYER_VISUAL_SCALE`（ジャンプ中は持ち上げ分を足します）です。
- 体力バーは文字の9単位下に置き、幅48・高さ5で、割合が0.5を超えると緑（73,190,103）、0.25を超えると金（246,190,49）、それ以外は赤（222,68,66）です。
- 名前と行動は保持者の分だけ読み取ります（`match_frame_reader.gd`）。

Python版との違い: 文字の大きさは3D空間の寸法で決まるため、ズームに合わせて変わります（Pythonは常に13ピクセル）。体力バーの位置と幅も3D空間の単位です（Pythonは文字の10ピクセル下・幅48ピクセル）。退場した選手には出しません。

## 寸法とカメラ

寸法はPythonの `scripts/core/settings.py` と `scripts/app/rendering.py` に合わせます。3Dの座標は試合座標の0.01倍で、ピッチ中央が原点です。定数の一致は `tests/test_godot_runner.py` が確かめます。

- カメラは注視点の手前800・高さ390に置きます。
- 焦点距離は速度ごとの値（520〜305）にズーム倍率（0.70〜1.65）を掛け、垂直画角へ変換します。
- 追従はPythonの `update_camera` と同じです。中央の不感帯を超えた分だけを追い、速度は毎秒300までです。
- 一時停止中・終了後もズームの変更は焦点距離へ反映します（注視点は動かしません）。ボールは地上でも芝に埋まらないよう球の半径以上の高さに描きます。

Python版との違い: 画面右の操作パネルは上下の帯にしたため、横に広く映ります。ユニフォームは主色（胴・腕）と副色（脚）の単色で、画素の模様は未対応です。

## 操作

| 操作 | ボタン | キー |
|---|---|---|
| 一時停止・再開 | 一時停止 | P |
| 選手一覧の開閉 | 選手一覧 (L) / 閉じる (L) | L |
| 能力ランク表示の切替（一覧を開いている時だけ） | 表示 (G) | G |
| 速度（1・2・3・5・10・100倍） | 速度の選択 | 1〜6 |
| ズーム | 縮小・拡大 | `-` `=`（`[` `]`） |
| チーム選択へ戻る | 戻る | Tabで移動してEnter |
| 設定 | なし | Esc（試合は止まります） |

主要な部品には読み上げ名（`accessibility_name`）を付けています。得点・時計・ズームは値を含む名前にします。スクリーンリーダーでの実機確認は未実施です。

## 検証

`godot/tests/match_view_tests.gd`（`godot_runner test` に含みます）で次を確かめます。

- 直接STEPした結果と、描画間隔・速度を変えた結果の一致
- 一時停止と設定画面で進まないこと
- 寸法、座標変換、カメラの追従と範囲
- 結果欄が出ている間は案内を空にすること、地上のボールの高さ、停止中のズームの反映、暗色の偶数丸め（主色50・90・130→22・40・58）
- 960×540・1280×720・1920×1080で部品が画面内にあり重ならないこと（予想・右の観戦欄・選手一覧は `godot/tests/match_panel_checks.gd`）
- 予想の参照値との一致、キックオフ前だけの表示、ログの件数と順序、選手一覧の開閉と試合の進行（`match_prediction_tests.gd`、`match_panel_checks.gd`）
- 拒否された入力と進行の拒否で理由が出ること、戻る操作で画面が解放されること

通常の検査は短時間で終えるため、終了画面の部品と戻り先は、終了直前の状態を設定して確かめます。状態を書き換えずに最後まで早送りする確認は `--full-match` で行います。固定の種の1試合で約2分半かかるため、通常の検査とCIには含めません。2026-12-26の実行では11583 STEPで終了画面が出て、0対0でした。

```powershell
<godot> --headless --path godot --script res://tests/match_view_tests.gd -- --data-root <空のフォルダ> --full-match
```

ウィンドウでの撮影は次のとおりです。出力先はリポジトリの外にします。終了画面の写真は `--full-match` を付けた実行で撮ります。

```powershell
<godot> --path godot --windowed --script res://tests/match_view_tests.gd -- --data-root <空のフォルダ> --shot <出力先>
```

## 残件

- 観客、レア観客、照明、スタンド、審判
- 選手の全モーション（走る・蹴る・スライディング・ヘディング・転倒）
- ユニフォームの画素模様
- 手動操作、残り時間のスキップ、中断の確認
- 戻った時のチーム選択の保持
- 性能の実測（#142）と、人の操作による酔いの確認
