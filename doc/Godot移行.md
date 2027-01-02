# Godot移行の作業地図

正本は [移行管理 #119](https://github.com/tomiya7688/kadocacio/issues/119) と各実装Issue。ここは入口と依存の索引であり、進捗の固定コピーを置かない。

## 優先順位と一回の作業

1. リモートをfetchし、現在のGitルート・変更・PRの依存順を確認する。未マージPRの状態を捨てない。
2. 依存待ちの移行Issueのうち、前提Issueが完了したもの、または前提PRの実装・テスト・CIが成功したものだけ blocked を解除する。PRが未マージならその検証済みブランチへ積む。
3. `start_task.bat` で実装Issueを1件だけ選ぶ。明示番号は自動選択を迂回するので、依存待ちの番号を渡して前提を飛ばさない。
4. 当該Issueの最小範囲を実装し、関連テスト・全体回帰・必要なGodot実行/画像/実機確認を行い、互換性・未検証条件を区別する。
5. 変更履歴・クラス一覧・作業地図を更新し、コミット・push・PRを作る。検証成功した実装Issueは in-review とし、PRをIssueに関連付ける。完了条件を満たすまではIssueを閉じない。
6. 次の依存が満たされたか確認し、着手可能な後続だけ blocked を解除して引き継ぐ。親Issue自体を実装タスクとして選ばない。

優先度の正本は [`Issue優先度方針.md`](Issue優先度方針.md)。P0は緊急専用、通常の優先作業はP1、未指定はP2。P0→P1→P2→P3→P4を守り、`task_selection.json` のgodot-migration優先は同じ優先度内だけに適用する。tracking/blocked/in-review は自動対象外。Godot移行の依存待ちはblockedで扱い、待ち時間だけを理由にP4へ落とさない。既存のPygame見た目追加や移植を妨げない全体リファクタは後回しにする。

## 実装単位

| 順序 | 実装Issue | 依存 |
|---|---|---|
| 01 | #120 起動基盤とヘッドレステスト入口 | なし |
| 02 | #121 チームJSON・能力スケールの読込互換 | #120 |
| 03 | #122 メインメニュー・設定・試合テスト選択 | #121 |
| 04 | #123 試合Command・Snapshot・差分検証契約 | #121 |
| 05 | #124 試合状態・固定ステップ・乱数の演算核 | #123 |
| 06 | #125 ボール弾道・減速・境界とゴール判定 | #124 |
| 07 | #126 移動・スタミナ・ジャンプ・フィジカル | #124 |
| 08 | #127 キック・パス・シュートのコマンド | #125, #126 |
| 09 | #128 奪取・トラップ・ヘディング・GK判断 | #125, #126 |
| 10 | #129 反則・セットプレー・交代待ちの進行 | #127, #128 |
| 11 | #130 ユーティリティAI・戦術・ポジショニング | #127, #128, #129 |
| 12 | #131 監督AI・戦術変更・3回交代 | #130 |
| 13 | #132 スキル定義・発動・却下・クールダウン基盤 | #130 |
| 14 | #133 シュート・パス系スキルの効果 | #127, #132 |
| 15 | #134 守備・ドリブル・GK・状態系スキルの効果 | #128, #132 |
| 16 | #135 3D試合表示・観客・モーション・観戦HUD | #122, #125, #126, #127, #128, #129, #130, #131, #133, #134 |
| 17 | #136 リーグ進行・年度履歴・セーブ互換 | #121, #129, #131, #133, #134 |
| 18 | #137 裏試合の並列処理・独立時計・観戦切替 | #135, #136 |
| 19 | #138 チームエディタ・フォーメーション・ユニフォーム | #121, #122, #132 |
| 20 | #139 リーグ/トーナメントエディタ・テンプレート | #122, #136 |
| 21 | #140 チームチューナー・平均維持・対象表示 | #130, #136, #138 |
| 22 | #141 ヘッドレス評価・CLI・回帰レポートの移行 | #135, #137, #140 |
| 23 | #142 90試合の実測・プロファイル・性能ゲート | #137, #141 |
| 24 | #143 Windows配布・旧セーブ確認・Godotへ入口切替 | #138, #139, #140, #141, #142 |

#135の第一段（3D表示と最小HUD）の設計と残件は [Godot試合表示](Godot試合表示.md) を参照します。

## #128 の進捗

- 完了（予約キックの適用）: `pending_kick_apply_system.gd`（`PendingKickApplySystem`）が、Pythonの`update_pending_kick`の後半と`start_offside_free_kick`（#129）を移しました。接触時点に達した予約を、パス系（オフサイドなら受け手の位置から`FREE_KICK`を始め、「(受け手名)のオフサイド」を記録し案内「FREE KICK」0.72秒）・GKパント・シュート・クリアの既存の解放へ振り分けます。パス成功・パスのオフサイド・パント・シュート・クリア・保持者変更による取消しを、実エンジンの186条件でPython参照と照合しました（`pending_kick_apply_tests.gd`、誤差1e-9）。毎刻みの登録は後に`decisions`段階へ配線済みです（ver 0.7.97）。
- 完了: 滑り開始、GKの飛び込み・キャッチ・パンチング、GKの読みとセーブ（`keeper_save`）、コーナー局面、空中ジャンプ（`consider_aerial_jumps`）とヘディング・オーバーヘッドの打ち出し（`header_ball`。`aerial_system.gd`、420条件・638,050検査をPython参照と照合）。
- 完了（#128 ルーズボールの接触解決）: `update_loose_ball`の接触ループ（`for player in nearby`の本体）を`ball_contact_system.gd`の`resolve_touch`へ移植。空中のヘディング（`header_ball`の呼出し）、受け手のダイレクトボレー・セット＆シュート・ワンタッチリレー、GKのセーブ（`resolve_keeper_contact`）、本人のトラップ・敵のインターセプト・ブロック・回収（味方回収の加算を含む）、トラップの型（`trap_rules.gd`）、失敗時の触れ直しを、Pythonと同じ式・乱数順で実装しました。960条件・933,630検査（失敗0）をPython参照と照合しています（`ball_contact_tests.gd`。Python側は`keeper_save`を外して接触ループだけを時間0で動かします）。解決器は`BallContactSystem.connect_to`で`BallSimulationSystem`へ接続できます。
- 同時に見つけた差の修正: `ShotReleaseSystem.release`にPythonの`_release_shot`の自信加算（+0.008）が無かったため追加しました。`BallContactQuery`は、Pythonの空中判定・高さ・実効ジャンプ精度に合わせ、`position.z`と基準能力ではなく`body.z`と実効能力を使うよう直しました。
- 完了（#128 ルーズボール更新の配線）: `update_loose_ball`全体を`loose_ball_system.gd`（`LooseBallSystem.update`）として毎刻みの`ball`段階へ配線しました。Pythonの処理を飛行（曲がり・ナックル・バウンド・転がり・空中抵抗）、再取得待ち・回収側の減算、GKセーブ、場外・得点・ポスト・枠外通知、接触ループの順に既存の移植と1つずつ突き合わせ、不一致は見つかりませんでした。不足していたのは、解決器の接続と、境界を同じ刻みで再開へ変換する呼出しの配線です。720条件・最大5刻み・1,433,451検査（失敗0）をPython参照と照合しています（`loose_ball_tests.gd`。`keeper_save`は実物）。
- 配線（#128 予約キックの刻み）: `update_pending_kick`を`PendingKickApplySystem.update`へ`decisions`段階で配線し、未配線は0件になりました（ver 0.7.97）。
- 配線（#128 毎刻みの段階）: `match_tick_schedule.gd`（`MatchTickSchedule`）が、Pythonの`update_step`の順（タイマー減算→manager_ai→保持加算→保持停滞→動的状態→縦移動→移動→タックル→衝突→切り返し→保持者の判断→予約キック→ルーズボール→空中ジャンプ）の一覧を持ち、移植済みの処理だけを`players`・`decisions`・`ball`へ割り当てます。移植済み: 監督AI（`update_manager_ai`、#131）、ルーズボール（`update_loose_ball`）、タイマー減算（コーナー・ヘディング奪取待ち・カテナチオとその再発動待ち・カウンター・再接触禁止）、保持加算、保持停滞、動的状態、縦移動、移動（#130）、`try_tackles`、衝突、切り返し、保持者の判断、`consider_aerial_jumps`。未配線の段階はありません（`update_pending_kick`は ver 0.7.97 で`decisions`段階へ配線）。`update_loose_ball`は`LooseBallSystem`（`BallContactSystem`接続済みの`BallSimulationSystem`＋境界の再開変換）として配線済みです。未配線が一つでも残る場合は`register`が全段階の登録を拒否し、空の関数で埋めません。`match_tick_schedule_tests.gd`は呼出し順と拒否だけの検査で、試合全体のPython照合ではありません。

- 完了（#128 タックルとスライドのキック）: `try_tackles`と`choose_slide_kick`を`tackle_system.gd`の`TackleSystem`へ移植しました。保持者へのスライディング開始（`slide_tackle_utility`と`slide_start_probability`）、パワースライド・密着封鎖の発動、スライディングのファウル（`FoulSystem.call_foul`。PKを含む）、GKの足元確保（`KeeperContactSystem.try_keeper_claim_from_dribbler`）、ドリブルの保護と各スキル効果による保持力、片道封鎖・闘争心の補正、奪取（`change_owner`）、奪取後のスライドフィニッシュ・スライディングパスを、Pythonと同じ式と乱数の消費順で実装しました。`behavior_quality`、シュート系スキルの選択（`choose_shot_skill`）と`shoot`も、Godotに無かったため同じ単位で移しました。1,080条件・約97万検査（失敗0）をPython参照（`scripts/tools/godot_tackle_fixture.py`、`tackle_tests.gd`）と全選手・ボール・集計・イベント・乱数の次の値まで1e-9の許容差で照合しています。
- 同時に足した状態: `MatchState.slide_attempts`（Pythonの`slide_attempts`）と`PlayerBodyState.last_slide_kick`。
- 未移植: ドリブル、キャリー。試合の通常更新（`players`・`decisions`・`ball`の段階）への本番の接続（`try_tackles`の毎刻みの呼出しを含む）、`consider_aerial_jumps`の毎刻みの呼出しと`header_intercept_cooldown`の減算は未配線です（いずれも後に`MatchTickSchedule`で配線済み）。

## #128 ドリブルとキャリー（保持者の判断）

- 完了: `update_owner_decision`を`owner_decision_system.gd`の`OwnerDecisionSystem.update_owner`へ、`choose_owner_carry_skill`・`open_space_target`・`shot_lane_quality`・`enforce_goal_line_cutback`・`can_consider_skill`を`carry_skill_rules.gd`の`CarrySkillRules`へ移植しました。ボールの追従（ヒール反転・タイトタッチ・ルーレットの保持位置、GKの抱え持ち）、予約キック中の停止、ワンタッチシュート、GKの配球、コーナー守備のクリア、判断待ちの圧力・ゴール前・停滞による短縮、ラストチャンス砲・フューチャーリード・キャリーショット・ハーフウェイ砲・キャノンミドル・ブラインドフィード、シュート・パス・ドリブルの効用補正と選択を、Pythonと同じ式・順序・乱数消費で移しました。スキルの発動は`SkillSystem`の実スキルで判定し、何もしない代替は使っていません。
- 照合: 1,584条件（保持者の判断1,200、キャリーのスキル選択240、ゴールライン際の切り返し144）・約276万検査・失敗0をPython参照と照合しています（`owner_decision_tests.gd`。全選手・ボール・請求通番・クールダウン・集計・予約キック・イベント・乱数の次の値を1e-9で比較）。
- 同時に見つけた差の修正: `PassDecisionSystem.choose_pass_target`が、Pythonの現在の自信（`owner.confidence`）ではなく能力の基準値を前進の重みに使っていたため直しました。
- 同時に足した状態: `MatchState.possession_stagnation`と、`PlayerBodyState`の`roulette_direction`・`cruyff_direction`・`tricky_feint_direction`。
- 未配線（当時。後に`MatchTickSchedule`の`decisions`段階へ配線済み）: `OwnerDecisionSystem.update`は`MatchKernel.register_system("decisions", ...)`へ渡せる形ですが、毎刻みの`decisions`段階には接続していません。`possession_stagnation`の毎刻みの更新（`update_possession_stagnation`）、`choose_owner_carry_skill`と`enforce_goal_line_cutback`の呼出し元（`update_player_movement`）も未移植です。ボールを持たない選手の動き（`attacking_support_context`・`support_location_value`・`defensive_intercept_target`）は保持者の判断から呼ばれないため、今回は移していません。

## #129 の進捗

- 完了: 陣形の基準位置、セットプレーの開始と準備中の移動、反則とレフェリー、交代・戦術の待ち、`update_set_piece`（PK・FK・ゴールキック・コーナーのキック実行。直接FKの魔術師のプレースキックとコーナーのアークカーブを含む）。
- 完了（追加）: スローインの開始と実行（`start_throw_in` / `update_throw_in`。`throw_in_system.gd`、168条件を刻みごとにPython参照と照合）。ゴールライン再開の開始は`start_goal_line_restart`、実行は`update_set_piece`で完了済み。
- 完了（配線）: 試合カーネル（`MatchKernel._step`）が境界イベントを`BoundaryRestartSystem`で再開へ変換します（タッチラインの外は`start_throw_in`、ゴールラインの外は`start_goal_line_restart`でゴールキックかコーナー。Pythonと同じく場外になった刻みのうちに開始）。再開準備中の刻みは、Pythonの`update_step`と同じく時計を止め、`update_throw_in`→`update_set_piece`の順に一つだけ呼んで終えます。キック開始後に`approach`だけ残った`restart`（`type`が空）は準備中と見なしません。24条件（4辺・最後の接触HOME/AWAY/無し）を境界の刻みから再開準備の全刻みまでPython参照と照合しています（`boundary_restart_tests.gd`）。
- 完了（得点）: 境界イベント`GOAL`を`BoundaryRestartSystem.resolve`が`GoalSystem.handle_goal`で解決します（得点・得点者名・自信の増減・イベント・`goal_scorers`の末尾8件・案内「GOAL  略称」2.2秒・保留中の監督変更・失点側のキックオフ再配置。再開の準備は始めません）。24条件（得点側・最後の接触が得点側/失点側/無し・既存の得点者0/3/7/8件・交代待ち）をPython参照と照合しています（`goal_tests.gd`）。
- 完了（他会場の時計）: 再開準備中に止まるのはその試合の時計だけで、他会場を一括停止しないことを検査しました（ver 0.7.100）。`boundary_restart_tests.gd`の`_check_independent_venues`が、同じ入力の`MatchKernel`を二つ作り、片方だけをスローインの準備へ入れて同じ回数STEPします。準備中の会場は`game_time`が止まり`simulation_elapsed`は進むこと、別会場は準備中でなく`game_time`が進むことを確認します。時計は核ごとの`MatchState.clock`にあり、共有の停止状態を持ちません。
- 残り（当時）: 接触候補（`ball_contact`）の解決器は未配線で、カーネルは従来どおりその刻みで停止します。後に`LooseBallSystem`が`BallContactSystem`を接続したため、既定の刻み表では接触候補を同じ刻みで解決します。`team`・`type`を持たない旧形の準備状態は、従来どおり登録段階（players・decisions・ball）を呼びます。
- 完了判定（2026-12-23）: #129の完了条件を確認しました。全件Godotテストは41スイートで失敗0です（通し試合の検査の上限調整はPR #218）。実行スモーク（`godot_runner smoke`）は終了コード0です。再開時の時計停止は `boundary_restart_tests.gd`、最後の接触とカード・退場は `foul_tests.gd` で検査します。上の「残り（当時）」の接触候補の解決器は、接続済みです。監督AIは #131 の範囲です。

## #130 の進捗

- 完了（#130 移動系）: Pythonの`update_possession_stagnation`・`update_vertical_motion`・`update_dynamic_player_states`を`dynamic_state_system.gd`（`DynamicStateSystem`）へ、`update_player_movement`（徘徊・休息・判断の再考・GK・保持者・ルーズボール・攻守のオフボール・ダッシュ・弾き飛ばし・滑り・転倒・スタミナ）を`movement_system.gd`（`MovementSystem`）へ、`cached_off_ball_decision`・`attacking_support_context`・`support_location_value`・`choose_attacking_run`等を`off_ball_system.gd`（`OffBallSystem`）へ、`choose_defensive_action`・`defensive_intercept_target`を`defensive_action_system.gd`（`DefensiveActionSystem`）へ移植しました。乱数は試合の一本を同じ順で消費します。
- 共有キャッシュ: Pythonの0.10秒の陣形位置・サポート順位・プレス順のキャッシュ（期限と保持者）を`MatchState`へ持たせ、セットプレー・スローインの陣形位置も同じキャッシュを通します。交代でキャッシュを空にします。
- 同時に足した状態: `MatchState`の`catenaccio_cooldown`・`dynamic_state_timer`・`possession_anchor`・`possession_anchor_owner`・各キャッシュ、`PlayerState`の`aggressiveness`・`roam_target`・`ai_decision_context`（保持者はインスタンスIDで持ち、参照の循環を作らない）・`ai_cached_*`。
- 照合: `scripts/tools/godot_movement_fixture.py`が実Pythonエンジンで384条件（攻撃・守備・保持者・GK・オフサイド位置・サポート・ラン・プレス・マンマーク・インターセプト・スタミナ低下・交代後・予約キック・空中・連携・カテナチオ・カウンター・重みの小さいスキルの強制保持）を作り、`movement_tests.gd`が850,931検査を誤差1e-9で照合します（失敗0）。
- 配線: `match_tick_schedule.gd`の`players`段階へPythonの順（保持停滞→動的状態→縦移動→移動）で割り当てました。`update_manager_ai`（#131）と`update_pending_kick`の段階が未配線のため、`register`は引き続き拒否します。試合全体のPython照合（オラクル）はまだ作れず、順序と状態の検査と関数ごとの照合に限ります。
- 解消済み: 交代で入る選手の`venue_role`はチームの値を引き継ぎます（Pythonと一致）。試合開始時に会場区分から両チームの役割を決め、全選手へ写します（`match_setup.gd`の`apply_venue_roles`、検査は`venue_role_tests.gd`の216件）。
- 実行スモーク（ver 0.7.98）: `godot/tests/match_full_run_tests.gd`が、公開チーム（`teams/kadoka_original_A`のAOBA UNITEDとLOAD SPIn、中立会場、seed 20260101）で`MatchKernel`へ既定の刻み表を登録し、0.05秒刻みでキックオフからFULLTIMEまで通しで進めます。途中で一度も拒否されないこと、ハーフタイムと試合終了のイベント、試合時計が5400秒に達すること、得点が0以上の整数であること、同じseedの2回で得点・イベント列（文と順序）・刻み数が一致することを検査します（例: 12,016刻み・2-1・イベント67件、1試合約30秒）。`godot_runner test`の`run_full_run_checks`から刻み表の検査の直後に実行します。試合全体のPython照合（オラクル）ではなく、得点数や試合内容がPython版と同じ分布になることは未確認です。

- 能力値の対応表（ver 0.7.99）: `scripts/tools/godot_stat_usage.py`が、チーム契約の全能力キーを主キー・行動傾向・旧キーに分け、Godotの試合演算（`godot/scripts/match`・`godot/scripts/core`）とPython版の参照ファイルを[`Godot能力値対応表.md`](Godot能力値対応表.md)へ書き出します。旧キー（Kick・Speed・Stamina・Technique・Jump・Physical）は読込時に主キーへ変換されるため、対応する主キーを表に書きます。`tests/test_godot_stat_usage.py`が、Godotで未参照の主キーが0件であること・表が生成結果と一致することを回帰として検査します。参照の有無を文字列で確かめる静的な検査であり、能力値の作用の強さがPython版と同じかは関数ごとの照合（各`*_tests.gd`）に任せます。
- 知性の判断差と密集抑制の指標（ver 0.7.102）: `scripts/tools/godot_intelligence_fixture.py`がPython版の判断式と実エンジンから参照値を作り、`godot/tests/intelligence_tests.gd`が一致（誤差1e-9）と方向性を検査します。`godot_runner test`に組み込みました。
  - 判断差: seed 123・12,000回の二択で、正解数がPythonと一致し、知性0・0.5・1の順に正しく選びます（僅差0.08では高低の差が0.25超、明白な差0.20では低くても0.78超）。自陣の危険罰則は知性とともに大きくなります。
  - 密集抑制: 保持者から165未満の味方0〜7人で混雑が0から1へ単調に上がります。混雑が3人以上で増えるほど、順位2の選手の目標はレーンへ大きく広がります。候補位置を味方0〜2人が占有するほどサポート価値が下がり、下げ幅と味方からの押し離し量は知性1が知性0より大きくなります。
  - 画面非依存: 判断は`godot/scripts/match`のNodeを持たない型と`MatchState`のデータだけで行います。
  - 限界: 指定した配置と判断関数の指標です。試合全体の行動分布の比較は #142・#143 で扱います。

## #131 の進捗

- 完了（#131 監督AI）: Pythonの`manager_system.py`（`review_interval`・`tactic_target`・`choose_tactic`・`substitution_fatigue_threshold`）を`manager_decision_rules.gd`へ、`ManagerProfile`と`match_engine.manager_profile`を`manager_profile.gd`へ、`update_manager_ai`・`review_manager_team`・`role_rating`・`bench_role_rating`を`manager_ai_system.gd`へ移植しました。乱数は試合の一本をPythonと同じ順で消費します。待ちの適用（戦術の切替・交代の実行）は既存の`SubstitutionSystem.apply_pending_manager_changes`を流用し、二重に書いていません。`team_progress`は`PassDecisionSystem.team_progress`が既にあります。
- 照合: `scripts/tools/godot_manager_fixture.py`が実Pythonエンジンで360条件（全戦術・各積極性と知性・空白だけの監督名・疲労と会場補正・控えの欠損や不正値・待ちの有無・交代回数・更新の連続）と判断式の単体960条件を作り、`manager_ai_tests.gd`が誤差1e-9で照合します（失敗0、乱数の次値も比較）。
- 配線: `match_tick_schedule.gd`の`players`段階で、Pythonと同じ位置（タイマー減算の後・保持加算の前）へ登録しました。未配線は`update_pending_kick`のみでしたが、後に#128で`decisions`段階へ配線済みです。
- 完了判定（確認済み）: 条件ごとの根拠は次のとおりです。
  - 判断能力: 知性0..1を含む単体960条件と360条件の照合に加え、同じ状況を20通りの種で評価し、知性1は判断が一通り、知性0は複数通りになることを`manager_ai_tests.gd`で確認します。
  - 交代の制約: 3回まで成功し4回目は拒否され、名簿は変わりません。3回使った後は監督も交代を準備しません。退場した選手は下げられません。GKを含む交代で人数とGK枠の数は変わりません（同じ検査）。
  - 時計と適用タイミング: 通常更新で決まった戦術と交代はその場では適用されず、スローインの開始で適用されます。再開準備中は試合時計が止まり、監督AIは走りません（同じ検査）。セットプレー・スロー・得点での適用のPython照合は`set_piece_tests.gd`・`throw_in_tests.gd`・`goal_tests.gd`です。
  - Snapshotとイベント: 適用後の`MatchKernel.observe()`に新しい戦術と入った選手が出て、準備・戦術・交代のイベントが順に並びます（同じ検査）。
- 完了判定（未確認・対象外）: 交代回数と待ちはv1の観測契約（[`試合境界契約.md`](試合境界契約.md)）に無いため、Snapshotには含めません。試合全体のPython照合は#143の範囲で未実施です。GKを場の選手の控えと交代させない制限はPythonに無く、追加していません。

## #132 の進捗

- 完了判定（#132 スキル定義・発動・却下・クールダウン基盤）: 次の3条件を、実Godotの検査とPython参照で確かめました。
  - 未保有・判定失敗・連続発動（クールダウン・検討間隔）・実行中・スタミナ不足・GK専用の非GKで効果が発生しない: `godot/tests/skill_tests.gd` の却下検査（`refused:` の診断名で、発動しないことと発動集計が増えないことを確認）。`scripts/tools/godot_skill_fixture.py` の `make_refusal_cases` が7理由を決定的に作り、理由ごとに同じ種・同じ状況で妨げている条件だけを外した対照ケース（`control_for`）が発動することを `skill_tests.gd` の `control_fires` で検査します。`tests/test_godot_fixtures.py` の `test_skill_fixture_covers_refusal_reasons_probability_and_aliases` が理由の網羅・却下の結果・対照の発動を確認します。変異確認: スタミナ判定を無効にした変異は却下ケースの発動で検出し、クールダウン判定を `should_activate` だけで無効にした変異は `Player.activate_skill` の判定で却下が保たれるため検出しません（両方の判定を外した変異は検出）。
  - 全40スキルと旧名称に対応するコマンドと分類がある: `skill_tests.gd` の `table.size`・`table.<スキル名>.command|cooldown|weight` 検査。旧名称は `aliases` 検査で、`godot/data/team_contract.json` の `skill_aliases` と Python の `LEGACY_SKILL_ALIASES` が完全一致することを確かめ、各旧名称の新名称が `SkillRules.COMMAND` にあることを検査します。
  - 強力なスキルの低確率と知性による判断差: `skill_tests.gd` の `probability(...)` 検査（知性・状況・実行の18組について基礎確率と全40スキルの重み付き確率をPythonと照合）、`intelligence.discriminates`（同じ状況で知性が高い方が基礎確率が高い）、`strong.rare`（フューチャーリードの重み付き確率が1%未満で、スプリントキャリーより低い）。
- 追加した検査: 却下理由の明示、確率表、旧名称の対応。既存の検査は発動判定の結果をPython参照と比べるものでしたが、却下理由ごとの網羅と確率の順序は検査していませんでした。
- 変更の範囲: 検査とfixtureのみです。スキルの数値・式・乱数の消費順は変えていません。Godot側の旧名称互換は既存の`team_payload_decoder.gd`（`TeamContract`の別名表）を使います。
- 検証: 実Godot（4.7.2、`run_skill_checks`）で `KADOCALCIO_SKILL_TESTS: 23056 assertions, 0 failures`（終了コード0）。Python側は `tests/test_godot_fixtures.py`・`tests/test_skill_name_migration.py`・`tests/test_intelligence_scaling.py` の関連10件が成功。全件のGodotテストは実行していません（CIが行います）。
- 範囲外: 個別スキルの効果本体は、次の「#133・#134 の進捗」で扱います。

## #133・#134 の進捗

- 完了判定（個別スキルの効果）: 全40スキルの効果を、対応する系の試合処理へ接続しました。シュート・パス系はキックの解放・結果判定・浮き球・セットプレー、守備・ドリブル・GK・状態系は移動・接触・タックル・保持者の判断・セーブが担当します。
- 今回つないだ効果: 「不動の体幹」は処理だけがあり、通常の試合から呼ばれていませんでした。`PlayerContactSystem.resolve`が既定で使い、弾き飛ばしに耐える判定をPythonと同じ式・同じ乱数の順で行います。
- 照合: 効果はPythonの実エンジンが作るfixtureと実Godotの結果を、位置・状態・乱数の状態まで比べます。`tests/test_godot_fixtures.py`は、効果を比べる8種のfixtureの生成中に、全40スキルが1回以上実際に発動したことを確認します。発動判定だけを調べる`godot_skill_fixture.py`は数えません。発動しないスキルがあると、その名前を出して失敗します。
- 今回加えた条件: 「スイーパーキーパー」はどのfixtureでも発動していなかったため、発動して攻撃参加する条件と、参加中に相手が近づいて自陣へ戻る条件を、`godot_movement_fixture.py`へ足しました。
- 接続漏れの検出: `tests/test_godot_skill_coverage.py`は、各スキルが表の定義以外の試合処理から参照されていることを確認します。
- 捕球禁止: 強力なシュートの`catch_forbidden`は`shot_release_system.gd`が設定し、GKの接触とセーブのfixtureで照合します。
- 能力値: スキルは試合中の一時的な状態だけを変え、選手定義の能力値は書き換えません。
- 範囲外: 発動時の演出と音、旧Python版を含む数値バランスの変更は行っていません。

## #136 の進捗

- 完了（第一段・日程と順位表）: 総当りの組合せ、節日の割当て、複数所属チームの日程衝突の解消、入替戦の日、順位表の計算を、Node無しの`league_schedule_rules.gd`と`league_standings_rules.gd`へ移植しました。詳細は[Godotリーグ進行](Godotリーグ進行.md)です。
- 照合: `scripts/tools/godot_league_schedule_fixture.py`がPythonの結果（総当り22・入替戦日40・日程96・順位144ケース）を作り、`league_schedule_tests.gd`が307検査で照合します（失敗0）。
- 完了（第二段・トーナメント・入替戦・日付進行）: トーナメントの組合せと進行、入替戦の作成と結果、日付進行、結果記録、年度切替を、`league_tournament_rules.gd`・`league_promotion_rules.gd`・`league_season_progress.gd`・`league_season_state.gd`へ移植しました。保存はせず、変更の有無を代用品の保存回数で比べます。
- 照合（第二段）: `scripts/tools/godot_league_season_fixture.py`が実際のPythonメソッドから24シナリオ・752操作の結果を作り、`league_season_tests.gd`が2620検査で照合します（失敗0）。
- 完了（第三段・セーブ）: 形式の移行、状態との相互変換、一覧の診断、読込・保存・新規作成・削除、移行前のバックアップ、チームスナップショットの作成と復元を移植しました。壊れたセーブは上書きしません。
- 照合（第三段）: `scripts/tools/godot_league_save_fixture.py`が一時フォルダで実際の`LeagueManager`を動かし、`run_league_save_checks.gd`が照合します。Godotが書いたセーブはPythonで読み直して確かめます。
- 性能（第三段の続き）: 大きなセーブのJSONの読み書きを、正規表現による一括の字句検査と、断片の一括連結で速くしました。約7.3MBのセーブで、`load_save` は約13.1秒から約4.7秒になりました（詳細は[Godotリーグ進行](Godotリーグ進行.md)の「性能」）。
- 完了（第四段・リーグ編集とテンプレート）: 開幕前後の編集を`league_editing.gd`（`LeagueEditing`）へ、テンプレートの一覧・読込み・保存・作成・改名・削除を`league_template_files.gd`（`LeagueTemplateFiles`）へ移植しました。失敗の返し方は関数で異なります。`LeagueEditing`の編集操作は失敗を文字列で返し、成功は空文字です。`LeagueTemplateFiles`の`load_template`・`save_template`・`create_template`は成功でも失敗でもDictionaryを返し、`ok`と`error`で判定します。`rename_template`・`delete_template`は文字列を返し、空なら成功です。テンプレートの書込みは`TeamFileStore.write_text_atomic`で、Pythonと同じく改行無し・Windowsで`CRLF`にします。
- 移植した編集操作: リーグの追加・改名・削除・上位リーグ設定（`cycle_upper_league`を含む）、所属・優先リーグの割当て、大会の追加・改名・削除・設定、大会の対象リーグの切替え、試合日の変更、開幕済みの判定です。
- 移植していない操作: 選択・表示の切替え（`toggle_league`、`toggle_tournament`、`toggle_watch`）と、チームファイル側の名前の一括書換え（`rename_team_reference`）です。どちらも画面または別の経路の責務で、この段の対象外です。
- 照合（第四段）: `scripts/tools/godot_league_editor_fixture.py`が一時フォルダでPythonの`LeagueManager`とテンプレート関数を動かし、`godot/tests/run_league_editor_checks.gd`が操作列ごとに状態・結果文言・保存回数・書かれたファイルを照合します。検査は398件、失敗0です。
- 既知の差（意図して残した差）: Pythonの`json.load`は標準外のJSONも読みますが、Godotは厳格に読みます。Pythonの例外文は、Godot側では固定の日本語文言に置き換えます。テンプレートが無い時の文言は「テンプレートが見つかりません」に統一します。
- Pythonの指摘（直さず報告のみ）: 所属の振替えで、チームの`league`が空のままになります（`delete_league`。再現済み。所属は「Aリーグ」になり、`choices_by_id`の`league`は空です）。テンプレートIDは英数字と`_-`以外を黙って削除します（`../ok1`は`ok1.json`になり、ファイルの中と一覧のIDは`../ok1`のままです。再現済み）。
- Pythonと同じにした注意点（Python側を動かして確認済み）: `configure_tournament`は、途中の検査で失敗しても、それまでに変えた値がメモリ上に残ります。画面から呼ぶ時は、全ての値を確かめてから渡します。
- 確認して問題が無かった点: `rename_tournament`は`tournament_progress`の鍵を直接は直しませんが、続けて行う日程の作り直しで全体が作り直されるため、古い名前は残りません。
- 完了（第五段・描画なしの1試合）: 試合の種の計算、1試合の計算、結果の記録を`league_match_simulator.gd`（`LeagueMatchSimulator`）へ移植しました。消化済みの試合は計算し直さず、最後まで進まなかった試合は記録しません。
- 照合（第五段）: 種は`scripts/tools/godot_league_match_fixture.py`が作るPythonの結果と照合します。得点や統計がPythonの同じ試合と一致するかは、まだ照合していません。
- 完了（第六段・セーブを選ぶ画面）: メニューの「リーグ戦を開始」で、セーブの一覧・新規開始・途中から再開・2回押しの削除を行う画面を`league_start_session.gd`（`LeagueStartSession`）と`league_start_view.gd`（`GodotLeagueStartView`）へ移植しました。画面を開くだけではファイルを書きません。`godot/tests/league_start_screen_tests.gd`が一時フォルダで操作を確かめます。
- 未移植: リーグを進める画面（順位表・日程・日付進行の操作）です。複数の試合の並列処理・時計の同期・進み具合の表示は#137で扱います。このため #136 は続行中です。

## #138 の進捗

- 完了（第一段・編集サービス）: 画面に依存しない編集処理を移植しました。入力の正規化は`team_editor_normalizer.gd`、保存前の検証は`team_editor_validator.gd`、フォーメーションの割当は`team_editor_formation.gd`、ファイル名とフォルダ名の安全化は`team_editor_filename.gd`です。GUIとCLIが同じ処理を使えるよう、Nodeと入出力を持ちません。
- 定義の正本: 必須項目・表示項目・配置表の正本はPythonです。`scripts/tools/godot_team_editor_contract.py`が`godot/data/team_editor_contract.json`へ導出し、古い場合は検査が止まります。能力値の換算は`StatScale`の1か所だけで行います。
- 照合: `scripts/tools/godot_team_editor_fixture.py`がPythonの結果を作り、`team_editor_tests.gd`が374検査で照合します（失敗0）。入力を書き換えないことも確認します。
- 既知の差: Godotは`11`と`11.0`を区別できません。`11.0`・`-0.0`・`1e16`以上の実数・配列や辞書を文字にした時の表記も、Pythonと異なります。差はfixtureの`known_differences`に分けて検査します。通常の保存データは整数と文字列なので、影響するのは手で書き換えたJSONだけです。
- 完了（第二段・ファイル操作）: チームJSONの保存・改名・フォルダ移動・削除・フォルダ内の一覧を、画面に依存しないサービスへ移植しました。`team_file_store.gd`がPython参照の`save_editor_payload`・`delete_team_file`・`scan_team_directory`・`scan_team_files`を、`team_identity.gd`が永続IDと旧パスIDの別名を、`team_reference_updater.gd`が旧IDの置換を担当します。新規IDの生成は差し替え可能にし、試験で固定します。
- 安全の条件: 操作はチームフォルダの中だけに限り、`..`・絶対パス・ドライブ指定・JSON以外の拡張子・途中のリンク（ジャンクションを含む）を拒否します。保存は未使用名の一時ファイルへ書き、読み直して内容の一致を確かめてから置き換えます。既存のファイルは保存先に置いたまま未使用名の複製へ写して内容の一致を確かめ、新しい内容の改名に成功してから複製を消します。改名に失敗して保存先が残っていれば、一時ファイルと複製を消して元の内容のまま失敗を返します。保存先が先に消されていた時は、複製を保存先へ戻します。戻せなかった時は元の内容が残る複製と一時ファイルの場所を`leftover`・説明文で返し、どちらも消しません。複製の削除だけが失敗した時は保存を成功とし、残した複製を`leftover`で返します。改名は新しいファイルの保存が成功してから旧ファイルを消します。旧ファイルは、新しい名前が一覧で同じ実体と判定できる時（大文字小文字だけの違いでWindowsのように一つしか残らない時）だけ消しません。大文字小文字だけ違う二つの名前が一覧に並ぶ環境では別のファイルとして扱い、上書きしません。消す前に、元がファイルとして存在することを確かめます（フォルダは消しません）。元が無い・フォルダの時は何も書かずに失敗します。同名の別ファイルは`名前 (2).json`のように番号を付けます。旧ID置換は呼び出し元が渡したファイルだけを対象にし、読めない・書けないファイルは理由を付けて返します。
- 照合: `scripts/tools/godot_team_file_fixture.py`が一時フォルダでPythonの実処理を動かし、`team_file_store_tests.gd`が181検査で同じ操作をGodotで行って照合します（失敗0）。隠し項目（先頭のドットと Windows の隠し属性）は一覧に含め、Pythonと一致させます（`hidden_file_is_listed`・`hidden_folder_is_scanned`）。Godot の既定の列挙は隠し項目を含まないため、列挙では `include_hidden` を明示します。リンクの4検査は、Windowsで権限によりリンクを作れない時は飛ばして件数を出し、Linux CIでは必ず実行して失敗を検出します。書式はPythonの`json.dump(indent=2, ensure_ascii=False)`と同じ文字列で比べ、キーの順・日本語・改行のエスケープまで確かめます。保存したファイルは既存の`TeamJsonRepository`で読めることも確かめます。
- 既知の差（第二段）: 整数値の実数は整数の表記で書きます（`11.0`は`11`）。Godotの読込は整数と実数を区別しないためです。読込失敗の説明文は、Pythonの解析器の文言と一致しません。リンクはルートの内側を指すものも拒否します（Pythonは内側への参照を受け入れることを実測で確認）。大文字小文字だけの改名は、同じ実体を消さない設計です（Pythonも今回の観測では残りました）。フォルダ名（`A.json/`）や壊れたリンクの名前は使用中として数え、`A (2).json`を選びます（Pythonの`path.exists()`と同じ）。保存元・削除対象の最後の項目がリンクなら拒否します。移行用の決定的ID（UUID5）は、保存の経路では使われないため移植していません。
- 既知の差（第二段・書き込み）: 元のファイルが無い、またはフォルダの時、Godotは何も書かずに失敗します。Pythonは新しいファイルを書いてから元の削除で失敗するため、新しいファイルが残ります（`save_missing_or_folder_source`で照合）。Pythonも`scripts/core/atomic_file.py`で一意な一時名（`.<16桁の16進>.tmp`。長いチーム名でもファイル名の上限を超えないよう、保存先の名前を含めません）を作るため、一時名がフォルダなどで塞がれていても書込みは失敗せず、Godotと同じく未使用の一時名を選びます。この失敗は試験fixtureに含めず、複製・改名・戻しの失敗は`team_file_store_tests.gd`で複製と改名を差し替えて確かめます。削除は、フォルダを指定すると失敗します（Pythonも失敗するため一致）。
- 完了（第三段・ひな形と修復）: 新規チームのひな形（初期・ランダム・目標値の3モード）と選手の追加を`team_editor_template.gd`へ、壊れたチームの修復を`team_editor_repair.gd`へ移植しました。生成プロファイルの配分は`team_editor_profile.gd`です。乱数は`PythonRandomStream`で引数として受け取り、Pythonと同じ消費順にします。
- 照合（第三段）: `scripts/tools/godot_team_repair_fixture.py`がPythonの`create_team_template`・`add_default_player`・`repair_payload`の結果と、その後の乱数の値を作り、`run_team_repair_checks.gd`が628検査で照合します（失敗0）。修復の場合分けは59件、ひな形は合成データだけで作ります（ひな形175件、目標値の境界1e20・-1e20・2979.7を含む、選手追加3件、保存の往復6件。辞書でない入力の修復結果4件は、修復し直したものを保存して読み直し、能力値が変わらないことを確かめます）。チームの保存と読込は、`TeamFileStore`で一時フォルダへ保存し`TeamJsonRepository`で読めることを確かめます。
- 既知の差（第三段）: `TeamEditorNumber.py_text`は整数値の実数を整数の表記で書きます（`2.0`は`2`）。Pythonの`str(2.0)`は`2.0`です。そのため、選手IDや名前、戦術などに小数の整数値を手で入れたJSONでは、修復の出力が一致しません（fixtureには未収録。通常の保存データは文字列か整数で、影響しません）。能力の`1e999`などの入力では、既存の正規化が`Exponent too high`の警告を出しますが、結果はPythonと一致します。
- 完了（画面の第一段）: `team_editor.tscn` で、フォルダ移動、選択、ひな形からの新規作成、読めないファイルの理由表示、確認付きの削除、チーム情報・選手・能力値・スキル・陣形ひな形の編集、検証と自動修正、保存と改名、未保存の確認を行えます。状態と操作は画面から分け、`team_editor_session_tests.gd` と `team_editor_screen_tests.gd` で確かめます。詳細は[Godotチームエディタ](Godotチームエディタ.md)です。
- 完了（画面の続き）: 陣形のクリック・ドラッグ・キーボード配置、ユニフォームの描画編集とプレビュー・色の抽出、増減ボタンの長押し、ランク指定の目標値を実装しました。ユニフォームの色見本は、Python正本の`editor_options.json`から`godot_team_editor_contract`が導出した`editor_options.uniform_palette`を読み、画面に色を直書きしません。詳細は[Godotチームエディタ](Godotチームエディタ.md)です。
- 残件: 実OSの日本語入力の手動確認です。チームチューナー（#140）は下の節のとおり実装しました。

## #139 の進捗

- 完了: リーグ・上位リーグ・チーム配置・優先リーグ・トーナメント・試合日・テンプレートの編集画面を `godot/scripts/app/league_editor/` へ移植しました。進行中のセーブは、進行画面の「リーグ戦編集」タブで同じ部品を使って編集します。詳細は[Godotリーグエディタ](Godotリーグエディタ.md)です。
- 意図して変えた点: Pythonは進行中の編集でもテンプレートのファイルを書き換えますが、Godotはセーブだけを変えます。
- 検査: 状態と操作223検査、画面53検査（999件の一覧、1280x720と800x600の重なりを含む）で失敗0です。
- 残件: 実OSの日本語入力の手動確認です。

## #140 の進捗

- 完了: 能力の自動調整、平均の維持、対象の表示、実試合での探索、中止、結果の適用と取消しを、チームエディタの画面とコマンドから使えます。詳細は[Godotチームチューナー](Godotチームチューナー.md)です。
- 検査: Python版の計算結果との照合、画面、実試合の評価、コマンドの4種類です。
- 残件: 評価の試合は裏のスレッドで動きます。同時に動かしても速くならないため、#137の別プロセスの仕組みへ載せ替えます。

## #135 の進捗（観客席・審判・試合中の操作）

- 完了: 観客席と観客、レア観客、照明、審判とカード、胸・腕・脚の模様、スキップ、中断の確認、再戦、キー操作を追加しました。詳細は[Godot試合表示](Godot試合表示.md)です。
- 残件: 人の操作による酔いの確認です。

## #142 の進捗

- 完了（第一段）: 試合計算の無駄な呼出しと再計算を減らしました。1,500刻みのCPU時間の最小値は、同じ機械で3.57秒から2.07秒です（各3回、ほかの処理と同時に計測）。
- 結果の一致: 3組×3種×3,000刻みの全状態のハッシュが、変更の前後で一致しています。
- 描画: 影を含む描画呼出しを1,694回から864回へ減らしました（22人、同じ試合の同じ時点）。
- 90試合の実測: 完走し、エラーは0件です。ただしPython版より遅く、所要時間は約1.6倍です。数値は[Godot裏試合](Godot裏試合.md)にあります。
- 原因: 画面の1コマの約9割は描画で、GPUの無い環境でCPUが描いているためです。描画を除くと平均6.9msです。全体の時間は裏の試合計算で決まります。
- 完了: 影とアンチエイリアスを切れる描画品質の設定（高・標準・軽量）を足しました。
- 試合計算の内訳（1刻み約2.2ms）: 約8割が選手の行動決定と移動（`MovementSystem.update_player_movement`）です。一番重い `choose_attacking_run` でも約19%で、小さな計算に分かれています。
- 第二段: 2候補のサポート評価の一括化、相手の近い順の上位選抜、空き地探索の補助（OpenSpaceSearch）、判断の再利用時の無名関数の省略、能力の係数の一度きり計算で、1,500刻みのCPU時間を約4〜9%短縮しました（目標15〜25%には未達）。
- 結果の一致: 3組×3種×3,000刻みの全ハッシュが変更の前後で一致し、移動・知性の検査も通ります。
- 残り: 主な時間は choose_defensive_action と乱数の動的呼出し（変更対象外）です。15%を超えるにはC++（GDExtension）化か、対象外ファイルの変更が必要です。
- 次の手: チーム単位の値を刻みごとに一度だけ求める構造への変更か、C++（GDExtension）への移行です。結果の一致とCPU時間は `godot/tests/match_kernel_bench.gd` で確かめます。
- 残件: 試合計算の高速化、GPUのある実機での測定です。

## #143 の進捗

- 完了: 配布物の書き出し、保存先の決定、旧版の単独セーブの引き継ぎ、配布版の自己検査、入口（`run_game.bat`）のGodot版への切替、旧版へ戻す手順、アイコンを追加しました。詳細は[Godot配布](Godot配布.md)です。
- 残件: Windowsの実機での確認（通常起動の画面、日本語入力、全画面）です。

## 移行時の契約

- 型付きGDScriptを基本とし、UI/表示と、Nodeの無い試合演算・データモデルを分ける。1クラス1ファイル・1責務を移行先でも守る。
- Python/Pygameは比較用に維持。通常入口は #143 でGodot版へ切り替え済み。旧版は `run_game_python.bat` で起動でき、旧コードは削除しない。既存巨大クラスをそのままGDScriptの巨大クラスへ写さない。
- 表示、ヘッドレス、リーグ、チューナーは移行先の同じ演算核を使う。移行途中の二重実装は検証用だけとし、本番の異なる判定分岐を残さない。
- 最大0.05秒の固定ステップ、実時間1秒で試合10秒、90分、倍速1/2/3/5/10/100、セットプレー準備中の独立時計を維持。時計だけで高速完走しない。
- 3D表示、選手サイズ/目/モーション、ボール追従と酔い対策、観客1席1人とレア観客、既存の編集/リーグ機能を移す。
- 能力0..5500、旧スケール/日本語・英語キー、忠実さ0..100、自由なFW/MF/DFと7～11人/GK、監督、全スキル、選手タイプ、能力ごとの作用を維持する。
- JSONの初期値とセーブ内の能力を区別し、全年度履歴・旧セーブ・複数テンプレートの互換を試験する。teams/カルチョビット/とユーザーセーブは公開/破壊/一括変換しない。
- PythonとGodotのRNG/浮動小数点は同一seedだけで一致すると仮定しない。比較fixture、乱数の契約、許容誤差、主要結果/イベントの比較基準を先に作る。
- 90試合（表示1＋ヘッドレス89）のカクつき/完走/CPU/メモリは実測する。移行しただけで高速化したと宣言しない。必要なC++拡張はプロファイル後に小さい別Issueへ分ける。

## 既存Issueとの担当

#22/#43 は層分離の原則、#36 は再現性の参照、#107 は責務分割の原則、#113～#117 はShell-first CLI、#42 は配布方針として再利用する。Godot側の実装は本表のIssueで管理し、同じ業務ロジック・判定・仕様を別々に再実装しない。既存Issueの達成をこの計画だけで宣言しない。

## 現時点の検証境界

起動基盤・チーム読込API・実エンジン検証手順・Pythonとの対応は [`godot/README.md`](../godot/README.md)。#120ではGodot 4.7.2を固定し、型チェック、正常/異常fixture、ウィンドウ/ヘッドレス起動・終了を扱う。#121ではNode無しの読み取り専用モデル/診断を追加し、Python由来の契約と公開チーム/合成ケースで正規化・原本保持を照合する。通常入口はPythonのまま。

#122では4つのControl入口・Esc設定・チーム/会場選択を移す。設定の画面サイズと全画面は実適用、CPU/計算モード/GPU希望はGodot専用設定への保存のみ。本体未移行のルートは未実装と表示する。実エンジンのUI入力・設定永続化・長文・960×540/非16:9/全画面検査は `run_godot.bat test` / `ui-test`。実OSのIME候補操作は手動確認が残る。設定はPython版と別ファイルで、チーム/セーブを変更しない。

#123の操作/観測/差分境界は [`試合境界契約.md`](試合境界契約.md)。START/最大0.05秒のSTEP/倍率/停止と、時計・得点・所有者・再開・判断・イベント・最終結果を独立JSON値で扱う。公開2チームのPython実試合からfixtureを作り、実Godotで読込/再出力と最初の差分を検査する。読込検査は演算せず、レポートへ `contract_roundtrip` / `kernel_parity: not_evaluated` を明示する。seedの文字列輸送はRNG同一性を意味しない。

#124の基盤は [`Godot試合核.md`](Godot試合核.md)。Node無しの型付き試合状態・初期配置・独立時計・固定更新の接続と整数seed互換の乱数を追加する。実Godotで初期状態/キックオフ50tick・8seed・6時計ケースをPython参照と照合し、テスト専用更新で描画頻度/倍速非依存・90分時計を検査する。通常プレイの必要な更新が未接続なら時計更新前に拒否し、仮の結果は返さない。短い観測一致は全試合互換ではなく、`kernel_parity: not_evaluated` を維持。

#125の範囲は [`Godotボール物理.md`](Godotボール物理.md)。自由ボールの減速/重力/バウンド/曲球、所有情報/こぼれ球、ポスト/ゴール/場外検出と幾何学的接触候補を分離する。公開チーム由来の64ケースでPythonの実弾道/境界を実Godotと毎tick照合し、30/60/120Hz×全倍速の更新非依存を検査する。接触の成否・技能・再開は隔離して未移行を明示し、未解決の接触/境界は次STEPを拒否する。次の#126で移動/疲労/ジャンプ/衝突を接続し、#127/#128はその依存も満たしてから進める。

選手物理/AI/接触の成否/得点確定/再開進行・3D試合表示・旧セーブのGodot読込・移行後の性能は未実装/未検証。各Issueの検証済みPR/CIを確認して次へ進む。
