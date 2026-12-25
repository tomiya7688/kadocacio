# Godot試合表示（#135）

## 要約

- 目的: Godot版の試合テストで両チームを選んで開始し、移植済みの試合演算を3Dで観戦できるようにします。
- 状態: 第一段（ピッチ・ゴール・ボール・選手・追従カメラ・最小HUD）を実装済みです。観客やモーションなどは残件です。
- 最終確認日: 2026-12-26
- 関連文書: [Godot移行](Godot移行.md)、[Godot試合核](Godot試合核.md)、[試合境界契約](試合境界契約.md)、[Godot移行の対応表](../godot/README.md)、対象Issue [#135](https://github.com/tomiya7688/kadocacio/issues/135)

## 構成

表示は試合の状態を読むだけで、演算を変えません。すべて `godot/scripts/app/match_view/` に置きます。

| ファイル | 責務 |
|---|---|
| `match_view_session.gd` | 2チーム・会場・種から試合入力を作り、開始と刻み表の登録を行う |
| `match_playback.gd` | 実時間と速度からSTEP回数を決め、停止と速度の操作を送る |
| `match_frame_reader.gd` | 試合状態を表示用の値へ読み取る（状態を参照する唯一の場所） |
| `match_frame.gd` / `match_frame_player.gd` | 読み取った値 |
| `match_pitch_space.gd` | 寸法と、試合座標から3D座標への変換 |
| `match_pitch_builder.gd` / `match_meshes.gd` | 芝・ライン・ゴールと3D部品 |
| `match_player_node.gd` / `match_team_colors.gd` | 選手の部品とチーム色 |
| `match_camera_follow.gd` | ボール追従とズームの計算 |
| `match_stage.gd` | 3Dの場面全体 |
| `match_hud.gd` | スコア・時計・操作・結果表示 |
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
- 960×540・1280×720・1920×1080で部品が画面内にあり重ならないこと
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
- 勝敗予想、試合ログ、選手一覧とランク、ボール保持者の名前と行動の表示
- 手動操作、残り時間のスキップ、中断の確認
- 戻った時のチーム選択の保持
- 性能の実測（#142）と、人の操作による酔いの確認
