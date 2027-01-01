# Godot移行基盤

#120 の起動/検証入口、#121 のチームJSON読込、#122 のメニュー・設定・チーム/会場選択、#123 の操作/観測/差分境界、#124 の試合状態・時計・固定更新・乱数基盤、#125 の自由ボール物理/境界/接触候補。その後の移行で試合・リーグ・編集・配布まで動くようになり、通常入口 `run_game.bat` はこのGodot版を起動します。旧版（Python/Pygame）は `run_game_python.bat` です。今の進み具合は[Godot移行](../doc/Godot移行.md)、配布と入口は[Godot配布](../doc/Godot配布.md)にあります。

## エンジンと起動

Godot **4.7.2 stable（標準版、非.NET）** を固定。正本は `engine_version.txt`。公式配布: <https://godotengine.org/download/windows/>。CIも同じ版を公式リリースから取得し、SHA-256を照合します。エンジン本体はGitへ入れません。

開発用ラッパーは既存 `.venv` のPythonを使用し、エンジン実行ファイルを `--engine` → 環境変数 `GODOT_BIN` → PATH (`godot_console`, `godot`, `godot4`) の順に解決します。明示したパスが無効なら停止し、別版へ勝手に切り替えません。版不一致・起動失敗・タイムアウトは終了コード2、検査失敗は非0。正常時0。標準出力に書かれたGodotのエラーも検査失敗として扱います。

PowerShell例（パスは手元の配置へ変更）:

```powershell
$env:GODOT_BIN = 'C:\tools\godot\Godot_v4.7.2-stable_win64_console.exe'
.\run_godot.bat
.\run_godot.bat check
.\run_godot.bat test
.\run_godot.bat smoke
.\run_godot.bat smoke --headless
.\run_godot.bat ui-test
```

- `run`: 4つの入口と設定画面。Tab/Enter・マウスで選択、Escで設定の開閉、F11で全画面。閉じるボタン・ウィンドウの×で終了。通常プレイではない。
- `check`: headless import と全 `.gd` の実エンジン構文/型検査。型安全警告もエラー化。
- `test`: 上記に加えてヘッドレスUI操作、公開チーム・合成ケース・試合初期状態/時計/乱数・自由ボール物理/境界/接触候補のPython/Godot照合、固定更新検査、壊れた構文/型fixtureの拒否、headlessの起動/終了マーカーを確認。
- `ui-test`: 実ウィンドウでUI操作と960×540・非16:9・全画面の入力/配置を検査し、`user_data/logs/godot/ui_tests-windowed/`へ検査画像を保存。`--headless`では描画/全画面を除いた操作検査のみ。CIはWindowsとLinux仮想ディスプレイで実行する。
- `smoke`: 通常描画で起動し、同じ閉じる処理を自動呼出して終了。音声デバイス不要の `Dummy` ドライバーを明示。`--headless`で描画なし。通常 `run` の音声設定は変更しない。
- 検査ごとのタイムアウトは `--timeout 60`（0より大きく300秒以下）。通常 `run` は時間制限なし。

Pythonを使わず直接起動することも可能: `& $env:GODOT_BIN --path godot`。配布入口の切替・exportは #143。

## 役割と移行対応

| 参照Python | Godot側 | 境界 |
|---|---|---|
| `main.py` / `scripts/app/game_app.py` / `main_menu_view.py` | `project.godot` / `scenes/app/` / `scripts/app/bootstrap.gd` / `main_menu_view.gd` | 起動/終了と4ルート。未実装の本体は明示して停止 |
| `scripts/app/team_select_view.py` | `match_test_view.gd` / `team_picker.gd` | フォルダを含む検索、紹介閲覧、HOME/AWAY/中立会場。試合開始は未接続 |
| `scripts/app/settings_view.py` / `scripts/core/performance_settings.py` | `settings_overlay.gd` / `ui_preferences.gd` / `data/ui_contract.json` | 画面サイズ・全画面は実適用。CPU・モード・GPU希望は保存のみ |
| `scripts/core/paths.py` | `scripts/data/migration_paths.gd` / `ui_preferences_repository.gd` | 開発時データ位置とGodot専用設定保存。配布配置は #143 |
| `scripts/core/stat_scale.py` | `scripts/core/stat_scale.gd` / `data/team_contract.json` | Pythonから導出する範囲・既定値・ランク |
| `scripts/team/team_data.py` / `team_identity.py` | `scripts/data/team_json_repository.gd` / `team_payload_validator.gd` / `team_payload_decoder.gd` | 読込・診断・変換を分離。ユーザーJSON/セーブへ書込まない |
| `scripts/team/uniform_data.py` | `scripts/data/uniform_decoder.gd`、`scripts/data/team_uniform_edit.gd`、`scripts/data/team_uniform_file.gd` | 画素パーツの正規化（既存）。描画・全面塗り・反転・初期化（`uniform_editor.py` の `perform`）と、単体の書出し・読込・検証・安全なファイル名（#138）。照合は `godot_formation_uniform_fixture.py` |
| `scripts/match/player.py` / `player_style_system.py` / `skill_system.py` | `scripts/data/player_definition.gd` / `manager_definition.gd` | 能力・監督・タイプ・スキルの入力のみ。行動AIとスキル効果は、下の各試合処理が担当する |
| `player.py` / `team.py` / `ball.py` / `Match` の初期配置 | `player_state.gd` / `team_state.gd` / `ball_state.gd` / `match_setup.gd` | 型付きの試合内状態と初期配置。物理/AIの本体は未移行 |
| 固定更新・時計 / `random.Random` | `fixed_step_driver.gd` / `match_clock.gd` / `python_random_stream.gd` | 0.05秒tick、独立時計、整数seed互換の乱数サブセット |
| `Match.update_loose_ball` / ボール所有・こぼれ球 | `ball_flight_system.gd` / `ball_boundary_system.gd` / `ball_contact_query.gd` / `ball_possession_system.gd` / `ball_simulation_system.gd` | 弾道/境界/接触候補とボール状態変更。接触の成否・AI・再開は未移行 |
| `stamina_system.py` / `jump_system.py` / `physical_system.py` | `stamina_rules.gd` / `jump_rules.gd` / `physical_rules.gd` | #126の純粋な計算式のみ（Python参照値と照合）。移動・転倒・接触の状態遷移は未移行 |
| `player.py` の身体部分（スタミナ更新・ジャンプ・転倒・弾き飛ばし） | `player_body_state.gd` / `player_body_system.gd` | #126。操作列ごとにPython参照と照合。通常接触・スキル・スライディング開始は、下の各行の処理が担当する |
| `Match.resolve_player_collisions` | `player_contact_system.gd` | #126。重なり解消とタックル限定の弾き飛ばし・再接触禁止をPython参照と刻みごとに照合。「不動の体幹」で耐える判定も試合で使う（#134）。その配線（`MatchTickSchedule._resolve_collisions`）から照合済み。他の技能による耐えは未移行。タックル成否は `tackle_system.gd` が担当 |
| `Match.begin_kick` / `update_pending_kick` / `choose_pass_outcome` / `choose_shot_outcome` / `player_commands.py` | `pending_kick_system.gd` / `kick_outcome_rules.gd` / `command_specs.gd` / `player_body_system.gd`（キックモーション・行動発行） | #127の第一段。モーション開始から接触時点までの予約と、パス・シュートの結果分類をPython参照と照合。弾道の解放・目標選択・オフサイド判定の本体は未移行 |
| `Match._release_pass` / `_release_shot` / `_release_clear` / `clear_destination` | `pass_release_system.gd` / `shot_release_system.gd` / `clear_release_system.gd` / `plane_math.gd` | #127の第二段。弾道・結果・種類・集計を200条件でPython参照と照合（スキル分岐・連携走計画を含む） |
| `Match.update_pending_kick`（解放の適用） / `start_offside_free_kick` | `pending_kick_apply_system.gd` | #128・#129。接触時点に達した予約を、パス（オフサイドなら`FREE_KICK`再開・「(受け手)のオフサイド」・案内FREE KICK）・GKパント・シュート・クリアの既存の解放へ振り分け。パス・オフサイド・パント・シュート・クリア・保持者変更の取消しを実エンジンの96+24+30+24+12条件で照合 |
| `Match.evaluate_pass_route` / `choose_pass_target` / `pass_ball` / `is_offside_pass` / `offside_line` / `choose_no_look_target` / `choose_corner_counter_target` / `clear_ball` / `distribute_keeper_ball` / `_release_keeper_throw` / `_release_keeper_punt` / `intelligence_system.py` | `pass_decision_system.gd` / `keeper_distribution_system.gd` / `intelligence_rules.gd` | #127の第三段。630条件・47,573検査でPython参照と一致。サイン連携を含む。戦術のパス前進重みは差し込み、オフサイド再開（#129）は未移行 |
| `Player.start_slide` / `Match.release_ball_from_knockback` | `player_body_system.gd`（start_slide）/ `ball_possession_system.gd`（release_knockback） | #128の第一段。滑り開始の拒否条件・向き・残り秒と、弾き飛ばしによるこぼれ球を120条件ずつPython参照と照合（6,181検査）。タックル判定・反則の呼出し・奪取は未移行 |
| `Match.try_keeper_claim_from_dribbler` / `resolve_keeper_contact` / `keeper_can_use_hands` / `point_in_own_penalty_area` / `change_owner` | `keeper_contact_system.gd` / `ball_possession_system.gd`（change_owner） | #128の第二段。足元への飛び込みとキャッチ・足元トラップ・パンチング（反撃パンチ含む）を180条件・12,076検査でPython参照と照合。`keeper_save`（飛来球への反応）は未移行 |
| `Match.ball_is_shot` / `prepare_keeper_read` / `keeper_save` | `keeper_save_system.gd` | #128の第三段。GKの読み位置（先読みセーブ含む）と飛来球へのセーブ（セービングオーラ・確率・接触解決への接続）を180条件でPython参照と照合。`keeper_save`の呼出し元（update内）とコーナー局面の生成は未移行 |
| `Match.clear_corner_context` / `centered_offsets` / `arrange_corner_players` / `choose_corner_counter_target` / コーナー残り秒の減算（update_step内） | `corner_phase_system.gd` / `match_state.gd`（corner・set_piece_targets） | #128の第四段。攻守の人数決定（RANDOM戦術の乱数含む）・選手の選抜・目標位置の割当て・反撃先・残り秒の進行を150条件でPython参照と照合。`configure_set_piece_positions`・`move_set_piece_players`・`start_set_piece`・コーナーキックの実行は未移行（#129） |
| `Match.consider_aerial_jumps` / `Match.header_ball` / `Match.aerial_reading_technique` / `Player.start_heading_motion` | `aerial_system.gd` / `player_body_system.gd`（start_heading_motion）/ `match_state.gd`（header_claim_serial・header_intercept_cooldown・header_attempts・header_attempt_counts） | #128の第五段。空中のボールへのジャンプ判断（SAVE・BLOCK_SHOT・INTERCEPT_PASS・エアリアルヘッド・オーバーヘッドの目的、請求通番・クールダウン、予測誤差・効用・スキル発動・届く範囲・高さ）とheader_ballの4種の目的（open_sideの入れ替わり・オーバーヘッドの速度1.18倍）を420条件・638,050検査でPython参照と照合（`aerial_tests.gd`）。`header_ball`の呼出し（接触ループ）は`ball_contact_system.gd`へ移植済み。`consider_aerial_jumps`の呼出し（update内）、`header_intercept_cooldown`の毎刻み減算は未配線。`try_tackles`・スライドのキック・ドリブル・キャリーは未移植 |
| `Match.update_loose_ball`の接触ループ（`for player in nearby`） / `trap_success_chance` / `choose_trap_style` / `trap_touch_offset` | `ball_contact_system.gd` / `trap_rules.gd` / `ball_contact_query.gd` / `player_body_state.gd`（last_trap_style） | #128の第六段。空中のヘディング（`header_ball`の呼出し）、受け手のダイレクトボレー・セット＆シュート・ワンタッチリレー、GKのセーブ、本人のトラップ・敵のインターセプト・ブロック・回収（味方回収の加算）、トラップの型、失敗時の触れ直しを960条件・933,630検査でPython参照と照合（`ball_contact_tests.gd`。Python側は`keeper_save`を外して接触ループだけを時間0で動かす）。解決器は`BallContactSystem.connect_to`で`BallSimulationSystem`へ接続できるが、試合の通常更新への本番の接続は未配線。`try_tackles`・スライドのキック・ドリブル・キャリーは未移植 |
| `Match.shape_position` / `Match.progress_to_world_x` / `Match.team_progress` / `Team.tactical_settings` / `Team.assign_zone_ranks` | `positioning_system.gd` / `team_state.gd`（tactical_settings・assign_zone_ranks）/ `pass_decision_system.gd`（team_progress） | #129の第一段。陣形の基準位置（保持あり・なし、カウンター・カテナチオ中、RANDOMを含む全戦術）・戦術係数・zone_rank・進行度変換を200条件でPython参照と照合。Pythonと同じ選手別の戦術係数キャッシュ（丸め前の鍵・小数2桁の鍵）を持ち、呼び出し列でも照合（無効化の呼び出しは#131で配線、shape_positionの0.10秒共有スナップショットは未配線）。`configure_set_piece_positions`・`move_set_piece_players`・`start_set_piece`・反則・交代・`update_set_piece`は未移行 |
| `Match.configure_set_piece_positions` / `Match.move_set_piece_players` / `Match.start_set_piece` / `Match.start_goal_line_restart` / `Match.execute_substitution` / `Match.apply_pending_manager_changes` | `set_piece_system.gd` / `substitution_system.gd` / `team_state.gd`（交代・戦術の待ちの項目） | #129の第二段。FREE_KICK・PENALTY_KICK・GOAL_KICK・CORNER_KICK・ゴールライン再開の開始（キッカー選び・配置・壁・待機列・ボール初期化）、準備中の移動・到着判定、交代・戦術待ちの適用を168条件でPython参照と照合。再開の状態は`MatchState.restart`（type・team・spot・taker・elapsed・approach・stoppage_timer）へ置く。待ちの書き込み（review_manager_team）は`manager_ai_system.gd`。交代ではalertnessを引き継ぎ、入る選手のvenue_roleはチームの値を写し、戦術適用ではai_rethink_timerを0へ戻す |
| `Match.foul_is_penalty` / `Match.call_foul` / `Match.update_referee` | `foul_system.gd` / `match_state.gd`（referee_*）/ `player_state.gd`（yellow_cards） | #129の第三段。ペナルティエリア判定（左右・境界）、カード抽選とイエロー2枚目のRED・退場、PK/FKの再開準備（キッカー選び・配置・ボール停止・予約キック取消）、レフェリーの移動と待ち、イベント・案内を160条件、レフェリー単独を48条件（距離13の境界を含む）でPython参照と照合。この行の照合は反則の判定と再開準備まで。`update_set_piece`・スロー・`review_manager_team`は別の行の移植で扱う |
| `Match.update_set_piece` / `Match.choose_open_set_piece_target` | `set_piece_system.gd` | #129の第四段。update_set_piece（セットプレー実行）。PK・直接/間接FK・ゴールキック・コーナーのキック実行（魔術師のプレースキック・アークカーブの判定、受け手選び、予約キック、RECEIVE_PASS発行、イベント・再開状態の消去）を168条件・刻みごとにPython参照と照合。ゴールラインの実行は本段で完了 |
| `Match.start_throw_in` / `Match.update_throw_in` | `throw_in_system.gd` | #129の第五段。start_throw_in/update_throw_in（スローイン）。投げ位置の丸め・投げ手選び・接近位置・目標位置の割当て・ボール初期化、準備待ち・受け手選び・ロングスロー・投げの実行を168条件・刻みごとにPython参照と照合。状態は`MatchState.throw_in`（team・thrower・spot・approach・elapsed・stoppage_timer）へ置く。境界イベント（ball_boundary）からの呼び出しと毎刻みの呼び出しは`boundary_restart_system.gd`経由で`match_kernel.gd`が行う。味方が居ない場合、Pythonは例外だがGodotは何もしない |
| `skill_system.py` / `Match.try_activate_player_skill` / `Player.activate_skill` / `tick_commands`（スキル部） | `skill_rules.gd` / `skill_system.gd` / `player_body_system.gd` | #132の基盤。40スキル表と発動判定を989条件・23,056検査でPython参照と照合（却下理由7種とその対照7種・確率18組・旧名称を含む。`skill_tests.gd`）。各スキルの効果本体は対応する系の処理が持ち、#133・#134で全40スキルの発動と効果を照合 |
| `Match.update_loose_ball`の場外分岐 / `Match.update_step`の再開準備の分岐 | `boundary_restart_system.gd` / `match_kernel.gd` | #129の配線。境界イベント（THROW_IN・GOAL_KICK・CORNER_KICK）を同じ刻みで再開の開始へ変換し、再開準備中は時計を止めて`update_throw_in`→`update_set_piece`の順に呼ぶ。24条件を境界の刻みから再開準備の全刻みまでPython参照と照合（`boundary_restart_tests.gd`）。二つの核を並べ、準備中の会場の時計だけが止まり別会場は進むこと（他会場を一括停止しない）も検査する。`ball_contact`の解決器は未配線で、カーネルはその刻みで停止する（得点は下の`handle_goal`行） |
| `Match.try_tackles` / `Match.choose_slide_kick` / `Match.behavior_quality` / `Match.shoot` / `Match.choose_shot_skill` | `tackle_system.gd` | #128のタックル。スライディングの開始・パワースライド・ファウル（`FoulSystem`）・GKの足元確保（`KeeperContactSystem`）・密着封鎖・片道封鎖・奪取・スライドフィニッシュ／スライディングパスを、1,080条件・約97万検査でPython参照と照合（`tackle_tests.gd`）。`MatchState.slide_attempts`と`PlayerBodyState.last_slide_kick`を追加。毎刻みの更新段階への接続は未配線 |
| `Match.update_owner_decision` / `Match.choose_owner_carry_skill` / `Match.open_space_target` / `Match.shot_lane_quality` / `Match.enforce_goal_line_cutback` | `owner_decision_system.gd` / `carry_skill_rules.gd` / `match_state.gd`（possession_stagnation） / `player_body_state.gd`（roulette・cruyff・tricky_feintの向き） | #128の保持者の判断。ボールの追従、GKの配球、コーナーのクリア、ワンタッチシュート、判断待ちの短縮、スキルシュート（ラストチャンス砲・キャリーショット・ハーフウェイ砲・キャノンミドル）、フューチャーリード、ブラインドフィード、シュート・パス・ドリブルの効用選択、キャリーのスキル選択（幻惑ステップ・反転ヒールターン・楔のキープ・タイトタッチ・スプリントキャリー・エナジーキープ）、ゴールライン際の切り返しを、1,584条件・約276万検査でPython参照と照合（`owner_decision_tests.gd`）。毎刻みの`decisions`段階への接続、`possession_stagnation`の毎刻み更新、`choose_owner_carry_skill`の呼出し元（`update_player_movement`）は未配線・未移植 |
| `Match.update_loose_ball`（全体：飛行→GKセーブ→場外・得点→接触） | `loose_ball_system.gd` / `match_tick_schedule.gd` | #128の配線。`BallContactSystem`を接続した`BallSimulationSystem`を毎刻みの`ball`段階（`consider_aerial_jumps`の前）へ割り当て、場外・得点の再開の開始を同じ呼出しで行う。曲がり・ナックル・バウンド・転がり・空中抵抗・再取得待ちと回収の減算・GKセーブ・場外/得点/ポスト/枠外・接触を720条件・最大5刻み・1,433,451検査でPython参照と照合（`loose_ball_tests.gd`。`keeper_save`は実物のまま）。差分の洗い出しで既存の移植との不一致は無し |
| `manager_system.py`全体 / `Match.manager_profile` / `Match.role_rating` / `Match.bench_role_rating` / `Match.review_manager_team` / `Match.update_manager_ai` | `manager_profile.gd` / `manager_decision_rules.gd` / `manager_ai_system.gd` | #131。見直し間隔・戦術の目標と選択・交代のしきい値・戦術と交代の待ちの書込みを360条件と単体960条件でPython参照と照合（`manager_ai_tests.gd`）。`players`段階へ配線済み。待ちの適用は`substitution_system.gd`。決定が次の再開で適用されSnapshot・イベントへ出ること、交代3回の上限と人数・GK枠の不変、知性による判断のぶれも同じ検査で確認（Python参照なし） |
| `Match.update_step`（通常更新の順） | `match_tick_schedule.gd` | #128・#130の配線。移植済みの処理（タイマー減算・監督AI・保持加算・保持停滞・動的状態・縦移動・移動・タックル・衝突・切り返し・保持者の判断・予約キック・ルーズボール・空中ジャンプ）を`players`・`decisions`・`ball`へPythonの順で割り当てる（未配線0件。一つでも欠けると登録を拒否）。順序と拒否の検査（`match_tick_schedule_tests.gd`）と、キックオフからFULLTIMEまでの通し試合スモーク（`match_full_run_tests.gd`。拒否なし・時計・イベント・同一seedの決定性）があり、試合全体のPython照合ではない |
| `Match.update_possession_stagnation` / `Match.update_vertical_motion` / `Match.update_dynamic_player_states` | `dynamic_state_system.gd` / `match_state.gd`（possession_anchor・dynamic_state_timer） / `player_state.gd`（aggressiveness） | #130。保持停滞の基準位置、縦運動、個人戦術（RANDOM・NO_INSTRUCTION）・気分・相手への警戒度の更新を`movement_tests.gd`でPython参照と照合 |
| `Match.update_player_movement` / `cached_off_ball_decision` / `attacking_support_context` / `support_location_value` / `choose_attacking_run` / `choose_defensive_action` / `defensive_intercept_target` | `movement_system.gd` / `off_ball_system.gd` / `defensive_action_system.gd` / `match_state.gd`（陣形・サポート・プレスの共有キャッシュ、catenaccio_cooldown） / `player_state.gd`（roam_target・ai_decision_context・ai_cached_*） | #130の移動系。徘徊・休息・再考・GK・保持者・ルーズボール・攻守のオフボール・ダッシュ・弾き飛ばし・滑り・転倒・スタミナを384条件・850,931検査で誤差1e-9照合（`movement_tests.gd`、fixtureは`godot_movement_fixture.py`）。`players`段階へ配線済み。試合全体の照合は未（manager_ai #131 と予約キックの段階が未配線） |
| `Match.handle_goal` | `goal_system.gd`（`boundary_restart_system.gd`から呼ぶ） | #129の配線。GOAL境界を同じ刻みで解決し、得点・得点者名・自信（得点者+0.12、得点側+0.025、失点側-0.018・GK-0.032）・イベント・`MatchState.goal_scorers`（末尾8件）・案内2.2秒・保留中の監督変更・失点側キックオフの再配置を行う。再開の準備は始めない。24条件をPython参照と照合（`goal_tests.gd`） |
| `intelligence_system.py` の判断式 / `attacking_support_context`・`support_location_value`・`spread_attacking_target` の指標 | `scripts/tools/godot_intelligence_fixture.py` / `tests/intelligence_tests.gd` | #130。知性の高低による判断差と密集抑制をPython参照と照合し、方向性を検査 |
| `player.py`の能力値（`player_stat`）・`player_style_system.py`の`STYLE_FIELDS` | `scripts/tools/godot_stat_usage.py` / `doc/Godot能力値対応表.md` | #130。全能力キーのGodot参照ファイルの対応表と、未参照の主キーが0件である回帰検査（`tests/test_godot_stat_usage.py`）。作用の強さの一致は各関数の照合に任せる |
| `match_session.py` / `match_observation.py` / `match_trace_comparison.py` | `match_kernel.gd` / `match_snapshot.gd` / `match_trace_comparison.gd` | 共通操作・独立観測・差分。通常プレイは未接続処理があれば拒否 |
| `rendering.py`（draw_pitch・draw_goal・draw_player・draw_ball）/ `game_app.update_camera` / `RealtimeSimulationDriver` | `scripts/app/match_view/` | #135の第一段。ピッチ・ゴール・ボール・四角い選手の3D表示、追従カメラ、最小HUD、表示と分けた進行役。#135の第二段で勝敗予想・試合統計・試合ログ・選手一覧（Lキー）を追加。ボール保持者の名前・行動・体力バー（`match_owner_label.gd`）を追加。能力ランク表示（Gキー、`scripts/data/team_rank.gd`）を追加。観客席の座標は `stadium_system.py` の `stadium_seat_slots` に合わせて `match_spectator_seats.gd` で生成。`build_stadium_crowd` / `roll_special_spectators` の観客・レア観客の抽選は `match_spectator_crowd.gd`（`PythonRandomStream.sample` / `shuffle` で乱数消費を一致）。観客の描画、審判などは残件（[Godot試合表示](../doc/Godot試合表示.md)） |
| `tests/` / `scripts/tools/godot_team_oracle.py` | `tests/run_tests.gd` / `tests/team_data_tests.gd` | 実Godotで検査。Python側テストは参照fixture生成とラッパーの失敗分岐を検査 |
| `team_editor_template.py` 相当（`team_editor_data.py` の `create_team_template` / `add_default_player` / `_default_player` / `_random_stat`）、`team_template_profile.py` の `generation_field_targets` / `profile_label` | `scripts/data/team_editor_template.gd` / `team_editor_profile.gd` | #138の第三段。ひな形の3モードと選手追加を、乱数の消費順まで含めてPython参照と照合（`tests/run_team_repair_checks.gd`）。乱数は `PythonRandomStream.randrange` と偶数丸め `TeamEditorNumber.py_round` を使う |
| `team_editor_data.py` の `repair_payload` | `scripts/data/team_editor_repair.gd` | #138の第三段。入力を変えずに修復し、修復後の検証の指摘もPythonと一致させる |
| `team_editor.py` の `normalize_payload` / `validate_payload` / `apply_formation` / `role_for_position_y` / `safe_team_filename` / `safe_team_folder` | `scripts/data/team_editor_normalizer.gd` / `team_editor_validator.gd` / `team_editor_formation.gd` / `team_editor_filename.gd` / `team_editor_number.gd` / `team_editor_issue.gd` / `team_editor_contract.gd` | #138の第一段。画面に依存しない編集処理をPython参照と374検査で照合 |
| `team_editor_data.py` の `save_editor_payload` / `delete_team_file` / `scan_team_directory` / `scan_team_files` / `update_team_file_references`、`team_identity.py` の `ensure_team_identity` / `legacy_team_id` / `team_id_aliases` | `scripts/data/team_file_store.gd` / `team_reference_updater.gd` / `team_identity.gd` | #138の第二段。チームファイルの操作（保存・改名・移動・削除・一覧）はチームフォルダ内だけです。既存チームの保存で旧IDを新IDへ置き換える範囲は別で、呼び出し元が渡したJSON（`TeamEditorLocations.reference_files`: リーグ定義 `leagues.json`・進行 `league_state.json`、テンプレートとセーブのフォルダ直下のJSON）に限り、チームフォルダの外は探しません（`team_reference_updater.gd`）。旧IDが無い・変わらない時は置換しません。保存・改名・移動・削除・一覧・旧ID置換をPython実処理と181検査で照合（`tests/team_file_store_tests.gd`） |
| `team_editor.py` の画面と操作（一覧・新規作成・チーム情報・選手・スキル・陣形ひな形・修復・保存・削除） | `scripts/app/team_editor/`、`scenes/app/team_editor.tscn` | #138の画面の第一段。設計と残件は [Godotチームエディタ](../doc/Godotチームエディタ.md) |
| `team_editor.py` の `_draw_formation` / `_place_selected` / `uniform_editor.py` の画面 | `scripts/data/team_editor_formation_place.gd`、`scripts/app/team_editor/team_editor_formation_grid.gd`、`team_editor_uniform_grid.gd`、`team_editor_uniform_panel.gd`、`team_editor_uniform_preview.gd`（試合表示プレビュー）、`team_editor_repeat.gd`（増減ボタンの長押し） | #138の第二段。配置（入れ替え・役割・GK枠）はPython参照のfixtureと照合済み。試合表示プレビュー・色の抽出・長押しは `team_uniform_preview_tests.gd` で検査（陣形の数字欄の併用は残件） |
| `league_manager.py` の `_round_robin_rounds` / `_build_all_schedules`（レギュラー部分） / `_resolve_multi_league_conflicts` / `promotion_playoff_day` / `_calculate_standings` | `scripts/league/league_schedule_rules.gd` / `league_standings_rules.gd` | #136の第一段。総当り・節日・複数所属の日程衝突・入替戦日・順位表の純粋計算をPython参照と照合（[`doc/Godotリーグ進行.md`](../doc/Godotリーグ進行.md)）。トーナメント・入替戦・日付進行・結果記録・年度切替は第二段で移植（下の行）。セーブは第三段で移植（下の行）。`simulate_fixture` は第五段で移植（下の行） |
| `LeagueManager._tournament_participants` / `_make_tournament_round` / `_advance_tournament_if_ready` / `ensure_promotion_playoffs` / `_resolve_promotion_playoff` / `_process_day` / `apply_headless_results` / `record_result` / `_start_next_year` | `scripts/league/league_season_state.gd` / `league_tournament_rules.gd` / `league_promotion_rules.gd` / `league_season_progress.gd` | #136の第二段。トーナメント・入替戦・日付進行・結果記録・年度切替をNode無しで移植し、Python参照（24シナリオ・752操作）と照合（[`doc/Godotリーグ進行.md`](../doc/Godotリーグ進行.md)）。保存は第三段（下の行）。`simulate_fixture` は第五段で移植（下の行） |
| `save_migrations.py`、`LeagueManager._apply_state` / `_state_payload` / `refresh_teams` / `save` / `list_saves` / `create_new_save` / `load_save` / `delete_save`、`team_snapshot_from_choice` / `team_choice_from_snapshot` | `scripts/league/league_save_format.gd` / `league_save_codec.gd` / `league_save_store.gd` / `league_save_files.gd` / `league_save_diagnostics.gd` / `league_team_refresh.gd` / `league_team_snapshot.gd` | #136の第三段。旧セーブの移行と安全な保存・再開をPython実処理と照合（`tests/run_league_save_checks.gd`、[`doc/Godotリーグ進行.md`](../doc/Godotリーグ進行.md)）。大きなセーブのJSON読み書きは正規表現と一括連結で高速化（7.3MBで読込約4.2秒→0.5秒）。一覧・新規作成・読込・削除は第六段のリーグ開始画面から使う（下の行） |
| `league_fixture_seed`、`LeagueManager.simulate_fixture`、`league_simulation_workers.py` の `_run_headless_league_match` | `scripts/league/league_match_simulator.gd` | #136の第五段。描画なしで1試合を計算し、結果を記録する。種はPython参照と照合（`tests/league_match_simulator_tests.gd`、[`doc/Godotリーグ進行.md`](../doc/Godotリーグ進行.md)）。得点・統計のPython照合は未実施。並列処理・時計同期は#137。画面からは第七段の進行画面が使う |
| `GameApp` の `new_save` / `resume\|` / `delete\|`、`league_rendering.py` のセーブ一覧 | `scripts/app/league_start/league_start_session.gd` / `league_start_view.gd` | #136の第六段。メニューの「リーグ戦を開始」でセーブの一覧・新規開始・再開・削除（2回押し）を行い、読み込んだ状態の要約を表示する（`tests/league_start_screen_tests.gd`、[`doc/Godotリーグ進行.md`](../doc/Godotリーグ進行.md)） |
| `GameApp` の `advance_day` / `advance_matchday` / `toggle\|` / `toggle_tournament\|`、`league_rendering.py` の進行画面 | `scripts/app/league_progress/` / `scripts/league/league_selection_rules.gd` / `league_season_history.gd` | #136の第七段。日付進行・大会の切替・順位表・日程・直近の結果・途中保存。試合は裏の1スレッドで計算し、中止できる（`tests/league_progress_screen_tests.gd`、[`doc/Godotリーグ進行.md`](../doc/Godotリーグ進行.md)）。第八段で観戦予約と3D観戦を接続し、最後まで見た結果だけをリーグに記録する |

**注意（#126時点）**: 身体規則（`stamina_rules` / `jump_rules` / `physical_rules` / `player_body_system`）と接触（`player_contact_system`）は、まだ試合の固定更新へ接続していません。Python参照との照合テストからのみ呼ばれ、通常の試合では選手の `body` は初期値のままです。更新順への接続は、移動AI・タックル成否を移す後続の単位で行います。

`godot/.godot/` は生成キャッシュで非公開。`.gd.uid`はGodotの参照IDとして管理する。異常fixtureは `.gd.txt` で格納し、通常importへ混入させない。負の試験時だけ `user_data/logs/godot/` の一時 `.gd` にコピーして実行し、終了時に片付ける。

## チーム読込API（Node無し・読み取り専用）

`TeamJsonRepository.new().load_file(絶対パス, teamsフォルダ)` または `load_payload(Dictionary, 相対source)` は `TeamLoadResult` を返します。成功時 `team`、失敗時 `diagnostics`（code/source/field/message/line）を持ちます。失敗したチームの部分定義は返しません。呼び出し元は診断を画面/ログへ表示してください。相対sourceをID互換に使用し、読み込み時に新IDを生成しません。

`discover(PackedStringArray([ユーザーチームフォルダ, 同梱チームフォルダ]))` は `TeamCatalog` を返します。再帰フォルダ、先に指定したルートによるID/同名sourceの上書き、同一ルートのID重複診断を扱います。不正ファイルを診断に残し、正常チームは利用できます。リンクの再帰は行いません。root外の字句パスを拒否しますが、任意の第三者ファイルに対するセキュリティ用sandboxではありません。

`TeamDefinition` はチーム情報と `Array[PlayerDefinition]` の先発/控えを分離。`to_choice()` はPython選択データと同じ形の独立コピー、`PlayerDefinition.to_parameters()` は正規化能力/タイプ/スキル/忠実さを返します。全体の未知項目・未認識スキルを含む元JSONは `original_payload` に、選手の元項目と互換キーは `raw` に保持します。これらのモデルは編集可能ですが、まだ保存へは接続していません。試合核は独立した定義コピーを使います。

日本語キーを旧英語キーより優先。メタデータのない旧50..1250能力は0..5500へ変換し、Pythonと同じ偶数丸めを使用します。忠実さ0..100は能力換算しません。7～11人/1人以上GKの範囲ならFW/MF/DFは0人で構いません。

## Python参照契約と互換検査

範囲/ランク/キー別名/タイプ/スキル/ユニフォーム定義の正本は既存Python。Godot実行はPythonに依存せず、導出済み `data/team_contract.json` を読みます。正本変更時のみ明示再生成してください（チーム編集の項目と配置表は `data/team_editor_contract.json`。同じ手順で `godot_team_editor_contract` を使います）:

```powershell
.venv\Scripts\python.exe -m scripts.tools.godot_team_contract --write
.venv\Scripts\python.exe -m scripts.tools.godot_team_contract
.\run_godot.bat test
```

開発検査には `requirements.txt` の参照用依存が必要です。契約が古ければテストは停止し、黙って書き換えません。Git管理中の公開チームのみを照合し、`teams/カルチョビット/` と未追跡の個人チームは対象外。参照fixtureは `user_data/logs/godot/team_parity/` に生成し、終了・失敗・タイムアウト後にも元チームのSHA-256を照合します。数値比較の絶対許容差は1e-9。通常JSONの整数能力と原本項目も比較します。

#121の実機検査対象は公開41チームと合成107ケース（旧/新/小数境界スケール、能力既定値、別名優先、全スキル、長文紹介、ユニフォーム、自由フォーメーション、不正入力）、再帰/BOM/壊れたJSON/重複IDの診断。JSON数値はGodotの倍精度範囲を使用し、Pythonの任意精度整数までは保証しません。

ウィンドウsmokeは起動/終了の自動検証。人間による操作、3D試合、旧セーブ互換、移行後の性能は未検証。順序/互換契約は `doc/Godot移行.md`、Issue #119〜#143を参照する。

## メニュー・設定の適用範囲（#122）

リーグ開始/リーグエディタ/チームエディタ/試合テストは別々のControlシーンです。チームエディタにはチームチューナーがあり、試合画面ではスキップ・中断・再戦ができます。リーグ開始はセーブの一覧・新規開始・再開・削除ができ、「リーグを進める」から進行画面（日付進行・順位表・日程。観戦は未移植）へ移ります。リーグエディタはリーグ・トーナメント・チーム配置・試合日・テンプレートを編集でき、進行中のセーブは進行画面の「リーグ戦編集」タブで編集します（[doc/Godotリーグエディタ.md](../doc/Godotリーグエディタ.md)）。チームエディタは `doc/Godotチームエディタ.md` を参照してください。試合テストは有効なJSONのチーム選択と紹介・読込診断（件数とツールチップ）、会場を表示し、開始ボタンで3D観戦（[doc/Godot試合表示.md](../doc/Godot試合表示.md)）へ進みます。長い名前は一覧で省略しツールチップとスクロール可能な詳細で全文を読めます。長文紹介はリッチテキストのマークアップとして解釈しません。

設定を開く間は背面を非表示にして入力を遮断し、閉じたら直前のフォーカスへ戻します。16:9の1280×720論理画面を維持し、他比率では余白を使います。960×540/1280×720/1600×900/1920×1080、F11/全画面切替を実際のWindowへ適用します。

Godot専用の `user_data/config/godot_ui_settings.json` へ「保存して閉じる」またはEsc時に書き込みます。壊れた設定は既定値で起動し、自動上書きしません。ユーザーが設定を閉じて明示保存する際には上書きします。書込み失敗時は設定画面に留まり、再試行できます。Python設定・チーム・リーグセーブへは書き込みません。開発/試験の隔離には `KADOCALCIO_DATA_ROOT` でデータルートを指定できます。

CPU演算枠はOS全体への使用率制限ではありません。試合核は未移行なのでCPU上限と裏試合4モードは希望値保存のみ。Godot画面描画はGPUを使いますが、GPU希望のチェックでCPU描画へ切り替える処理やGPU試合演算はまだありません。これらの未適用範囲は画面内にも表示しています。UIの選択肢はPython正本から導出し、古い契約はテストを止めます:

```powershell
.venv\Scripts\python.exe -m scripts.tools.godot_ui_contract --write
.venv\Scripts\python.exe -m scripts.tools.godot_ui_contract
```

入力は独自の文字蓄積ではなくGodotのLineEdit/SpinBoxを使用します。IME合成中のEsc/F11を奪わないよう、[LineEditのhas_ime_text](https://docs.godotengine.org/en/stable/classes/class_lineedit.html#class-lineedit-method-has-ime-text)で判別します。確定日本語の挿入・カーソル・キーリピート削除、Tab/Enter/Escとクリック、設定保存は自動操作で検証します。OSの実IME変換候補ウィンドウ・未確定文字の操作は手動確認が必要で、これらの自動試験だけでIME全体の動作確認とはしません。

## 試合境界と差分検証（#123）

契約/API/精度/乱数の正本は [`doc/試合境界契約.md`](../doc/試合境界契約.md)。`MatchInputRecord` / `MatchTraceRecord` は検証済みの独立コピーを返し、`MatchTraceComparison` は最初の操作順・実更新step・状態/イベント/結果の差分を計算します。UIへ可変なMatch内部を渡すための仕組みではありません。

```powershell
.venv\Scripts\python.exe -m scripts.tools.godot_match_contract --write
.venv\Scripts\python.exe -m scripts.tools.godot_match_contract
.\run_godot.bat test
```

公開2チームの短いPython実試合を `user_data/logs/godot/match_contract/fixture.json` に生成し、実Godotの読み取り/再出力と差分期待値を照合します。旧repro入力・結果・イベントAPIを変更せず、teams原本を成功/失敗時にも照合します。不正入力/不正観測・時計/得点/所有者/再開/選手コマンド/位置許容差/イベントの差分を検査します。

この読込検査のGodot出力は `execution: contract_roundtrip`、差分レポートは `kernel_parity: not_evaluated`。今回の検査を試合結果・旧セーブ・90試合性能の互換試験として報告しないでください。

## 試合状態・固定更新・乱数基盤（#124）

API/対応表/検証境界は [`doc/Godot試合核.md`](../doc/Godot試合核.md)。`MatchKernel` の型付き状態・初期配置・独立時計と、`FixedStepDriver` の0.05秒tick/全倍速、CPython整数seed互換の `PythonRandomStream` を追加しています。通常プレイは必要な選手・判断・ボール更新が未接続なら、時計更新前に拒否します。仮の試合結果は返しません。

`run_godot.bat test` は公開2チームのPython実Matchの初期状態・キックオフ50tick、8seedの乱数API/用途/消費順、6時計ケースを実Godotと照合します。さらにテスト専用更新で30/60/120Hz・全倍速・停止・再開・準備待ち・未処理時間・90分の時計を検査。ログは `user_data/logs/godot/match_kernel/`。この短い実行出力は `execution: simulation` ですが、`kernel_parity: not_evaluated` は維持します。選手物理/AI/接触成否/得点確定・3D試合表示・旧セーブ・90試合性能は後続Issueで検証します。

## 自由ボール物理・境界・接触候補（#125）

対応表/接続/参照fixtureの隔離範囲は [`doc/Godotボール物理.md`](../doc/Godotボール物理.md)。`BallSimulationSystem` を試合核のball段階へ登録し、Node無しで減速・重力・バウンド・曲球/ナックル、ゴール/ポスト/場外、距離/高さ/拾い直し/回収順・GKの手の使用可否を処理します。保持中は自由弾道を更新せず、タックルこぼれ球は所有を解放します。

公開チーム由来の64ケースをPython実弾道から生成し、同じ固定tickの位置/速度・到達/着地・境界/接触候補を実Godotで照合。低速/高速/浮き球/曲球/ナックルは30/60/120Hz×全6倍速でも同じ演算結果を検査します。ログは `user_data/logs/godot/ball_physics/`。接触成功率/スキル/再開進行は隔離しており、未解決の接触/ゴール/場外は次STEPを拒否します。検出だけで得点/結果を返しません。全試合互換は引き続き `not_evaluated`。
