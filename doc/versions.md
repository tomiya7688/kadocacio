# カドカルチョ 変更履歴

新しいバージョンを上へ追記します。バージョン番号、概要、追加ファイル、変更ファイルを省略せず記録します。対象がない区分には「なし」と記載します。

## 記入形式

ver num.num.num

一言で表す

追加したファイル

- ファイル名

  一言で表す

変更したファイル

- ファイル名

  一言で表す

---

ver 0.7.160

監督の戦術（攻撃の姿勢・守備ライン・横幅・プレス・テンポなど）と、監督が選ぶ交代を試合へ反映しました（画面にはまだつないでいません）

追加したファイル

- godot/data/game/tactics_rules.json

  戦術の効き方の係数

- godot/scripts/game/match_view/manager_handover.gd

  予約した交代と戦術を試合へ反映

- godot/scripts/game/tactics/match_tactics.gd

  クラブの戦術の設定

- godot/scripts/game/tactics/tactics_command_adapter.gd

  画面の操作から試合の命令への変換

- godot/scripts/game/tactics/tactics_override.gd

  試合中だけの戦術の変更

- godot/scripts/game/tactics/tactics_service.gd

  戦術の保存と検査の窓口

- godot/scripts/match/substitution_gate.gd

  監督の交代の決まりの検査と実行

- godot/scripts/match/tactics_coefficients.gd

  戦術の係数の読み込みと検査

- godot/scripts/match/tactics_command_gate.gd

  試合中に戦術を変えられる時の判定

- godot/scripts/match/tactics_formation.gd

  試合中のフォーメーションの変更

- godot/scripts/match/tactics_table.gd

  戦術から選手ごとの効き方を作る表

- godot/tests/game/test_manager_handover.gd

  監督の交代の決まりと予約の検査

- godot/tests/game/test_manager_handover_match.gd

  試合を通した交代と再生の検査

- godot/tests/game/test_match_tactics.gd

  戦術の決まりの検査

- godot/tests/game/test_match_tactics_match.gd

  試合を回す戦術の検査

- godot/tests/match_posture_probe.gd

  攻撃の姿勢がどこで効くかの計測

- godot/tests/match_tactics_bench.gd

  戦術の効き方の測定

変更したファイル

- doc/Godotキャンペーン.md

  戦術の説明と測定

- doc/Godot能力値対応表.md

  能力値の使用箇所

- doc/Godot試合表示.md

  交代と戦術の反映の説明

- doc/Godot配布.md

  版番号

- doc/versions.md

  この版の変更履歴

- doc/クラス一覧.md

  新しいクラスの追加

- godot/data/match_contract.json

  交代と戦術の操作の追加

- godot/export_presets.cfg

  版番号

- godot/scripts/core/match_operation.gd

  交代と戦術の操作の追加

- godot/scripts/data/team_payload_decoder.gd

  戦術の入力の読み込み

- godot/scripts/game/match_view/campaign_match_run.gd

  予約の反映と結果の受け取り

- godot/scripts/game/match_view/manager_command_gate.gd

  予約の番号・重複・取り消し

- godot/scripts/game/match_view/match_view_policy.gd

  局面ごとに許す操作

- godot/scripts/match/defensive_action_system.gd

  要注意選手とプレスへの反映

- godot/scripts/match/foul_system.gd

  退場の後に上がる守備を選び直す

- godot/scripts/match/manager_ai_system.gd

  監督の予約を優先し、AIの交代を切り替え

- godot/scripts/match/match_clock.gd

  ハーフタイムの停止

- godot/scripts/match/match_input_record.gd

  操作の記録

- godot/scripts/match/match_kernel.gd

  交代と戦術の操作の受付

- godot/scripts/match/match_setup.gd

  戦術の入力

- godot/scripts/match/off_ball_system.gd

  攻撃の姿勢を動き出しへ反映

- godot/scripts/match/owner_decision_system.gd

  テンポと姿勢を判断へ反映

- godot/scripts/match/player_body_system.gd

  プレスの体力の代償

- godot/scripts/match/positioning_system.gd

  守備ライン・横幅・姿勢を位置へ反映

- godot/scripts/match/substitution_system.gd

  再開の担当と並びの引き継ぎ

- godot/scripts/match/team_state.gd

  戦術の表の保持

- godot/tests/game/test_match_record_equal.gd

  新しい呼び出しへの対応

- godot/tests/game/test_match_replay.gd

  局面ごとの操作の期待値

- godot/tests/match_kernel_bench.gd

  戦術ありの計測

- godot/tests/match_replay_capture.gd

  新しい呼び出しへの対応

- godot/tests/match_replay_pace.gd

  新しい呼び出しへの対応

- scripts/core/match_operation.py

  操作の一覧

- scripts/core/match_protocol.py

  契約の操作と参照実装の対応を分離

- scripts/match/match_session.py

  未対応の操作の分かる拒否

- scripts/tools/godot_runner.py

  新しい検査の登録

- tests/test_godot_match_contract.py

  操作の対応の検査

- tests/test_godot_runner.py

  登録の検査

ver 0.7.159

監督として観戦する試合の進め方と、試合後の結果・ダイジェストを追加しました（キャンペーンの画面にはまだつないでいません）

追加したファイル

- godot/scenes/game/match/match_hud.tscn

  観戦中の操作の帯

- godot/scenes/game/match/match_result.tscn

  試合結果の画面

- godot/scenes/game/match/replay_view.tscn

  ダイジェストの画面

- godot/scripts/game/match_view/campaign_match_run.gd

  観戦する1試合の作成・開始・進行・終了

- godot/scripts/game/match_view/manager_command_gate.gd

  監督の命令と交代の予約の受付

- godot/scripts/game/match_view/match_hud_bar.gd

  観戦中の帯の表示と操作

- godot/scripts/game/match_view/match_result_view.gd

  結果・数字・時系列の一覧の表示

- godot/scripts/game/match_view/match_view_policy.gd

  試合の局面ごとに許す操作の表

- godot/scripts/game/match_view/recording_playback.gd

  記録しながらの観戦の進行

- godot/scripts/game/match_view/recording_step_driver.gd

  1刻みごとの記録と待ち時間

- godot/scripts/game/match_view/replay_pitch.gd

  振り返りのコートと選手の描画

- godot/scripts/game/match_view/replay_view.gd

  場面の再生・速さ・前後の移動

- godot/scripts/game/replay/match_replay_record.gd

  1試合の記録の保存の形

- godot/scripts/game/replay/match_result_summary.gd

  得点者・支配率などの結果のまとめ

- godot/scripts/game/replay/match_timeline_event.gd

  時系列の出来事1件

- godot/scripts/game/replay/replay_player.gd

  記録だけを使う再生の進行

- godot/scripts/game/replay/replay_recorder.gd

  出来事の前後だけを残す記録

- godot/tests/game/test_match_record_equal.gd

  記録の有無で試合の結果が同じことの検査

- godot/tests/game/test_match_replay.gd

  記録・再生・画面の検査

- godot/tests/game/test_match_replay_full.gd

  1試合を通した記録と観戦の検査

- godot/tests/match_replay_capture.gd

  画面の画像の撮影

- godot/tests/match_replay_pace.gd

  観戦の長さの実測

変更したファイル

- doc/Godot試合表示.md

  観戦の局面・交代の予約・記録・再生の説明

- doc/Godot配布.md

  版番号

- doc/versions.md

  この版の変更履歴

- doc/クラス一覧.md

  新しいクラスの追加

- godot/export_presets.cfg

  版番号

- godot/tests/match_kernel_bench.gd

  記録ありの計測の追加

- scripts/tools/godot_runner.py

  新しい検査の登録

- tests/test_godot_runner.py

  登録の検査

ver 0.7.158

公式戦の無い週に相手を選べる練習試合を追加し、疲労が上限に張り付かないよう回復の決まりを直しました（画面にはまだつないでいません）

追加したファイル

- godot/data/game/practice_match_rules.json

  練習試合の候補・報酬・疲労の係数

- godot/scripts/game/campaign/campaign_standard_phases.gd

  週を進める時の標準の段階の組

- godot/scripts/game/practice/practice_match_history.gd

  最近の練習相手の記録と、同じ相手の繰り返しの逓減

- godot/scripts/game/practice/practice_match_offer.gd

  練習試合の候補1件

- godot/scripts/game/practice/practice_match_pool.gd

  その週の候補の一覧

- godot/scripts/game/practice/practice_match_rules.gd

  練習試合の係数の読み込みと検査

- godot/scripts/game/practice/practice_match_service.gd

  候補の作成・試合の依頼・結果の反映の窓口

- godot/scripts/game/practice/practice_team_strength.gd

  先発の能力と疲労からのチームの強さ

- godot/tests/game/test_fatigue_balance.gd

  疲労が張り付かず落ち着くことの検査

- godot/tests/game/test_practice_balance.gd

  12週の進め方ごとの報酬と疲労の比較

- godot/tests/game/test_practice_match.gd

  練習試合の検査

変更したファイル

- doc/Godotキャンペーン.md

  練習試合、疲労の係数と実測の説明

- doc/Godot配布.md

  版番号

- doc/versions.md

  この版の変更履歴

- doc/クラス一覧.md

  新しいクラスの追加

- godot/data/game/fatigue_rules.json

  試合の疲労・週の回復（比例項を追加）・怪我の確率の係数

- godot/export_presets.cfg

  版番号

- godot/scripts/game/campaign/campaign_save_codec.gd

  練習試合の記録の保存と読み直し

- godot/scripts/game/campaign/campaign_service.gd

  練習試合の完了の印を付ける処理

- godot/scripts/game/campaign/campaign_state.gd

  練習試合の記録の保存

- godot/scripts/game/campaign/week_state.gd

  今週の練習試合の完了の印

- godot/scripts/game/player/availability_match_service.gd

  練習試合の疲労の倍率の受け取り

- godot/scripts/game/player/fatigue_rules.gd

  比例の回復の係数の読み込み

- godot/scripts/game/player/fatigue_service.gd

  週の回復を「一定＋今の疲労に比例」へ変更

- godot/scripts/game/training/match_task_reward_service.gd

  練習試合の報酬の倍率の受け取り

- godot/scripts/game/training/reward_context.gd

  報酬の倍率の項目

- godot/tests/game/test_match_task_rewards.gd

  報酬の倍率の検査

- godot/tests/game/test_player_availability.gd

  新しい回復の式に合わせた期待値

- scripts/tools/godot_runner.py

  新しい検査の登録

- tests/test_godot_runner.py

  登録の検査

ver 0.7.157

自分のクラブを作って最下位の階層から始める仕組みと、作成画面を追加しました（メニューにはまだ載せていません）

追加したファイル

- godot/data/game/campaign_templates.json

  新しいクラブの雛形（人数・年齢・能力・予算）

- godot/data/game/name_pools_ja.json

  架空の選手名・クラブ名・町名の候補

- godot/scenes/app/new_campaign.tscn

  新しいクラブの作成画面

- godot/scripts/app/new_campaign/new_campaign_session.gd

  作成画面の入力・確認・作成の進行

- godot/scripts/app/new_campaign/new_campaign_view.gd

  作成画面の表示と操作

- godot/scripts/game/campaign/campaign_create_cli.gd

  画面なしでクラブを作る入口

- godot/scripts/game/campaign/campaign_create_request.gd

  作成の入力と検査

- godot/scripts/game/campaign/campaign_create_result.gd

  作成の結果

- godot/scripts/game/campaign/campaign_factory.gd

  新しいキャンペーンを組み立てる窓口

- godot/scripts/game/campaign/campaign_league_placement.gd

  最下位の階層へ新しいクラブを入れる

- godot/scripts/game/campaign/campaign_package_writer.gd

  一時フォルダへ書いてから確定する保存

- godot/scripts/game/campaign/campaign_team_builder.gd

  生成した選手からチームデータを作る

- godot/scripts/game/campaign/campaign_template_catalog.gd

  雛形の読込と検証

- godot/scripts/game/player/generated_roster.gd

  生成した選手の一覧

- godot/scripts/game/player/name_pool_catalog.gd

  名前の候補の読込と検証

- godot/scripts/game/player/player_generator.gd

  種から選手を生成

- godot/tests/game/test_campaign_factory.gd

  クラブの作成と選手の生成の検査

- godot/tests/game/test_campaign_renewal.gd

  新しいクラブの3季の更改の比較・予算0の増額の拒否・次の季の短い試合の検査（作成の検査から分けた。1ファイル60秒以内）

- godot/tests/new_campaign_screen_tests.gd

  作成画面の検査

変更したファイル

- .github/workflows/godot-bootstrap.yml

  Godotの検査をOSごとに2台へ分けて同時に流す

- doc/開発者ツール対応表.md

  検査を分けて流す --shard の説明を追加

- doc/Godotキャンペーン.md

  新しいクラブの作成と、更改の決まりを追加

- doc/Godot配布.md

  版を 0.7.157 へ更新

- doc/クラス一覧.md

  新しいクラスを追記

- godot/data/game/transfer_rules.json

  更改の希望額の上限（10%）を追加

- godot/export_presets.cfg

  版を 0.7.157 へ更新

- godot/scripts/game/campaign/campaign_save_store.gd

  キャンペーンの一覧で一時フォルダを除く

- godot/scripts/game/campaign/season_advance_service.gd

  決めた所属でリーグを始める関数を追加

- godot/scripts/game/transfer/transfer_rules.gd

  更改の希望額の上限を追加

- godot/scripts/game/transfer/transfer_service.gd

  更改の希望額の上限と、先発11人までの緊急の更改

- scripts/tools/godot_runner.py

  新しい検査を登録し、検査を分けて流す --shard を追加

- tests/test_godot_runner.py

  登録した検査の確認を追加

---

ver 0.7.156

昇降格・カップの参加資格と、次のシーズンへ進む処理を追加しました（画面はまだありません）

追加したファイル

- godot/data/game/playable_competitions.json

  リーグの階層・昇降格・カップの設定

- godot/scripts/game/campaign/campaign_progress.gd

  シーズンごとの成績と昇降格の履歴

- godot/scripts/game/campaign/season_advance_service.gd

  シーズンを締めて次の季へ進む窓口

- godot/scripts/game/competition/campaign_competition_rules.gd

  大会の設定の読込と検証

- godot/scripts/game/competition/promotion_service.gd

  昇降格と入替戦

- godot/scripts/game/competition/qualification_service.gd

  カップの参加資格

- godot/tests/game/test_campaign_competitions.gd

  大会とシーズンの進行の検査

変更したファイル

- doc/Godotキャンペーン.md

  大会とシーズンの進行の節を追加

- doc/Godot配布.md

  版を 0.7.156 へ更新

- doc/クラス一覧.md

  新しいクラスを追記

- godot/export_presets.cfg

  版を 0.7.156 へ更新

- godot/scripts/game/campaign/campaign_save_codec.gd

  成績の履歴を保存・復元

- godot/scripts/game/campaign/campaign_state.gd

  成績の履歴を保持

- godot/scripts/game/club/club_economy_service.gd

  予算の超過の記録と、超過中の契約の拒否

- godot/scripts/game/club/supporter_service.gd

  大会ごとの支持率の倍率

- godot/scripts/game/competition/suspension_service.gd

  大会ごとの警告の上限

- godot/scripts/game/player/availability_match_service.gd

  大会ごとの警告の上限を渡す

- godot/scripts/game/player/player_availability_state.gd

  季の締めで、記録した週を付け替える

- godot/scripts/game/training/campaign_match_service.gd

  大会ごとの設定を試合の反映へ渡す

- godot/scripts/game/transfer/transfer_service.gd

  人数が足りない時の緊急の更改

- godot/tests/game/test_transfer_market.gd

  緊急の更改の検査を追加

- scripts/tools/godot_runner.py

  新しい検査を登録

- tests/test_godot_runner.py

  登録した検査の確認を追加

---

ver 0.7.155

選手どうしの連携、クラブの経営、移籍と契約の仕組みを追加しました（画面はまだありません）

追加したファイル

- godot/data/game/club_economy_rules.json

  支持率・規模・予算の係数

- godot/data/game/cohesion_rules.json

  連携と慣れの係数

- godot/data/game/transfer_rules.json

  年俸・オファー・人数枠の係数

- godot/scripts/game/club/club_economy_rules.gd

  経営の係数の読込と検証

- godot/scripts/game/club/club_economy_service.gd

  収入・年俸の予約と確定・シーズンの締め

- godot/scripts/game/club/club_state.gd

  クラブの支持率・規模・予算の状態

- godot/scripts/game/club/supporter_service.gd

  試合の結果による支持率の変化

- godot/scripts/game/player/player_season_record.gd

  選手の今季の出場時間と得点

- godot/scripts/game/team/cohesion_match_service.gd

  消化した試合から連携を育てる

- godot/scripts/game/team/cohesion_rules.gd

  連携の係数の読込と検証

- godot/scripts/game/team/cohesion_service.gd

  連携の計算と、試合へ渡す判断の係数の作成

- godot/scripts/game/team/cohesion_week_phase.gd

  週の進行で、出場の無い連携を下げる

- godot/scripts/game/team/player_tactical_familiarity.gd

  選手の役割とゾーンの慣れ

- godot/scripts/game/team/team_cohesion_state.gd

  チームと選手の組の連携の状態

- godot/scripts/game/transfer/player_contract.gd

  選手の契約1件

- godot/scripts/game/transfer/transfer_market_state.gd

  移籍市場と契約の状態

- godot/scripts/game/transfer/transfer_offer.gd

  オファー1件

- godot/scripts/game/transfer/transfer_player_ids.gd

  キャンペーンの中で重ならない選手IDを付ける

- godot/scripts/game/transfer/transfer_pricing.gd

  年俸と移籍の金額の計算

- godot/scripts/game/transfer/transfer_rules.gd

  移籍の係数の読込と検証

- godot/scripts/game/transfer/transfer_service.gd

  オファー・契約・更改・解雇・シーズンの締めの窓口

- godot/scripts/game/transfer/transfer_week_phase.gd

  週の進行でオファーの返答を決める

- godot/scripts/match/judgement_multipliers.gd

  試合へ渡す判断の係数の検査と計算

- godot/scripts/match/judgement_table.gd

  試合中に引く判断の係数の表

- godot/tests/game/test_campaign_flow.gd

  試合から次の試合の準備までの通しの検査

- godot/tests/game/test_club_economy.gd

  クラブ経営の検査

- godot/tests/game/test_team_cohesion.gd

  連携の検査

- godot/tests/game/test_transfer_market.gd

  移籍と契約の検査

変更したファイル

- doc/Godotキャンペーン.md

  連携・経営・移籍の節と、試合の反映の順番を追加

- doc/Godot配布.md

  版を 0.7.155 へ更新

- doc/クラス一覧.md

  新しいクラスを追記

- godot/data/game/fatigue_rules.json

  出場時間（分）を使う係数へ変更

- godot/export_presets.cfg

  版を 0.7.155 へ更新

- godot/scripts/game/campaign/campaign_save_codec.gd

  移籍市場の状態を保存・復元

- godot/scripts/game/campaign/campaign_service.gd

  週の進行に連携の低下を追加

- godot/scripts/game/campaign/campaign_state.gd

  移籍市場の状態を保持

- godot/scripts/game/player/availability_match_service.gd

  自クラブの出来事だけを使い、出場時間で疲労を計算

- godot/scripts/game/player/fatigue_rules.gd

  出場時間の係数の検証

- godot/scripts/game/player/fatigue_service.gd

  疲労を出場時間で計算

- godot/scripts/game/player/player_availability_state.gd

  直近の試合の出場時間を保持

- godot/scripts/game/training/campaign_match_service.gd

  支持率・連携・今季の記録の反映と、試合の照合を追加

- godot/scripts/match/defensive_action_system.gd

  守備のカバーの判断へ係数を反映

- godot/scripts/match/match_action_log.gd

  件数の上限を超えても出場時間・得点・カードを残す

- godot/scripts/match/match_action_recorder.gd

  選手ごとの出場時間を記録

- godot/scripts/match/match_input_record.gd

  判断の係数の入力を検査

- godot/scripts/match/off_ball_system.gd

  サポートの判断へ係数を反映

- godot/scripts/match/pass_decision_system.gd

  パスの受け手の判断へ係数を反映

- godot/scripts/match/substitution_system.gd

  交代で入る選手に自分の係数を付ける

- godot/scripts/match/team_state.gd

  判断の係数の表を試合の開始時に作る

- godot/tests/game/test_campaign_week.gd

  週の段階の追加に合わせた

- godot/tests/game/test_player_availability.gd

  出場時間と相手の記録の検査を追加

- godot/tests/match_kernel_bench.gd

  判断の係数ありの計測を追加

- scripts/tools/godot_runner.py

  新しい検査4つを登録

- tests/test_godot_runner.py

  登録した検査の確認を追加

---

ver 0.7.154

選手の伸びしろ・成長・衰えと、疲労・怪我・出場停止の仕組みを追加しました（画面はまだありません）。予備の計算経路がまれに異常終了する不具合も直しました

追加したファイル

- godot/scripts/match/match_shared_data.gd

  スレッドを動かす前に、試合計算の共有データを用意する

- godot/data/game/fatigue_rules.json

  疲労・怪我・カードの係数

- godot/data/game/growth_curves.json

  成長の型と衰えの係数

- godot/scripts/game/competition/suspension_service.gd

  カードの集計と、大会ごとの出場停止

- godot/scripts/game/player/availability_match_service.gd

  消化した試合の疲労・怪我・カードを選手へ反映する

- godot/scripts/game/player/availability_service.gd

  出場と特訓ができるかの判定、疲労を反映したチームデータの作成

- godot/scripts/game/player/availability_week_phase.gd

  週の進行で怪我と出場停止を減らす

- godot/scripts/game/player/fatigue_rules.gd

  疲労の係数の読込と検証

- godot/scripts/game/player/fatigue_service.gd

  疲労の加算・回復と能力の下げ幅

- godot/scripts/game/player/fatigue_training_hooks.gd

  特訓に疲労と怪我を効かせる

- godot/scripts/game/player/fatigue_week_phase.gd

  週の進行で疲労を回復する

- godot/scripts/game/player/growth_context.gd

  週の成長の条件

- godot/scripts/game/player/growth_curve.gd

  年齢ごとの成長の倍率1本

- godot/scripts/game/player/growth_curve_catalog.gd

  成長の型の読込と検証

- godot/scripts/game/player/growth_result.gd

  週の成長の結果

- godot/scripts/game/player/injury_service.gd

  怪我の抽選

- godot/scripts/game/player/player_availability_state.gd

  選手の疲労・怪我・停止の状態

- godot/scripts/game/player/player_career_state.gd

  選手の年齢・伸びしろ・成長の型

- godot/scripts/game/player/player_growth_service.gd

  伸びしろの生成、特訓の倍率、週の成長と衰え

- godot/scripts/game/player/player_growth_training_hooks.gd

  特訓に伸びしろの倍率を効かせる

- godot/scripts/game/player/player_growth_week_phase.gd

  週の進行で自主練と衰えを効かせる

- godot/tests/game/test_player_availability.gd

  疲労・怪我・出場停止の検査

- godot/tests/game/test_player_growth.gd

  成長と衰えの検査

変更したファイル

- godot/scripts/tuner/team_tuner_worker_pool.gd

  予備の経路の計算スレッドを同時1本にし、起動前に短い試合を1回通す

- godot/scripts/app/league_progress/league_match_fallback.gd

  予備の経路の起動前に共有データを用意し、短い試合を1回通す

- godot/scripts/league/league_thread_warmup.gd

  共有データの用意を1か所にまとめた

- godot/tests/run_team_tuner_runtime_checks.gd

  共有データが用意済みであることの検査を追加

- doc/Godotチームチューナー.md

  予備の経路の異常終了の原因と対策を追記

- doc/Godot裏試合.md

  予備の経路の起動前の用意を追記

- doc/Godotキャンペーン.md

  成長と、疲労・怪我・出場停止の節を追加

- doc/Godot配布.md

  版を 0.7.154 へ更新

- doc/クラス一覧.md

  新しいクラスを追記

- godot/export_presets.cfg

  版を 0.7.154 へ更新

- godot/scripts/game/campaign/campaign_calendar.gd

  1シーズンの週数を返す関数を追加

- godot/scripts/game/campaign/campaign_save_codec.gd

  今週消化した大会を保存・復元

- godot/scripts/game/campaign/week_state.gd

  今週消化した大会を保持

- godot/scripts/game/training/campaign_match_service.gd

  試合の疲労・怪我・カードの反映を呼ぶ

- godot/scripts/game/training/training_hooks.gd

  特訓の可否と、特訓の後の差し込み口を追加

- godot/scripts/game/training/training_preview.gd

  上限で切った後の増減を予告に出す

- godot/scripts/game/training/training_recipe_catalog.gd

  型の変化の確率の合計を検査

- godot/scripts/game/training/training_service.gd

  不正な能力値の拒否、一括の登録、型の抽選を表示の確率どおりに修正

- godot/scripts/match/foul_system.gd

  カードを出来事として記録

- godot/tests/game/test_training_service.gd

  特訓の直しの検査を追加

- scripts/tools/godot_runner.py

  新しい検査2つを登録

- tests/test_godot_runner.py

  登録した検査の確認を追加

---

ver 0.7.153

試合中の出来事を構造化して記録し、消化した公式戦から育成の課題を受け取り、1〜3個を組み合わせて選手を特訓できるようにしました（画面はまだありません）。試合計算も結果を変えずに少し短くしました

追加したファイル

- godot/scripts/match/match_action_event.gd

  試合中の出来事1件（種類・時刻・チーム・選手・付加情報）

- godot/scripts/match/match_action_log.gd

  1試合分の出来事を上限つきで保持する

- godot/scripts/match/match_action_recorder.gd

  試合の状態を読むだけで、出来事・保持・走行距離を記録する

- godot/scripts/match/nearest_ranking.gd

  近い順の上位だけを選ぶ補助

- godot/scripts/match/open_space_search.gd

  空き地の探索の補助

- godot/scripts/game/training/campaign_match_service.gd

  消化した公式戦から育成の課題を作り、同じ試合の二重の受け取りを防ぐ

- godot/tests/match_action_tests.gd

  実際の1試合で出来事の記録を確かめる検査

- godot/tests/game/test_campaign_match.gd

  試合から課題、週の進行、保存までの接続の検査

- godot/data/game/training_recipes.json

  汎用1〜3個と特別な組み合わせ14種のデータ

- godot/scripts/game/training/training_commit_result.gd

  特訓の確定の結果

- godot/scripts/game/training/training_hooks.gd

  伸びしろ（#161）と疲労（#162）の差し込み口

- godot/scripts/game/training/training_preview.gd

  特訓の予告の内容

- godot/scripts/game/training/training_recipe.gd

  組み合わせメニュー1件

- godot/scripts/game/training/training_recipe_catalog.gd

  組み合わせメニューの読込と検証

- godot/scripts/game/training/training_service.gd

  特訓の予告と確定、試合へ渡すチームデータへの反映

- godot/tests/game/test_training_service.gd

  特訓の検査

変更したファイル

- godot/scripts/match/ball_simulation_system.gd

  ボールが外へ出た時に出来事の記録を区切る

- godot/scripts/match/foul_system.gd

  反則で出来事の記録を区切る

- godot/scripts/match/throw_in_system.gd

  スローインの開始で出来事の記録を区切る

- godot/scripts/match/match_kernel.gd

  出来事の記録を始める・取り出す窓口を追加

- godot/scripts/match/movement_system.gd

  同じ計算の繰り返しを減らした

- godot/scripts/match/off_ball_system.gd

  サポート位置の評価を一度の走査にまとめた

- godot/scripts/match/match_setup.gd

  配置を戻す時に、届くのを待つパスの記録を消す

- doc/Godot移行.md

  #142 の高速化の結果を追記

- doc/Godot能力値対応表.md

  能力の使用箇所の表を作り直した

- godot/scripts/match/shot_release_system.gd

  シュートを記録

- godot/scripts/match/goal_system.gd

  得点を記録

- godot/scripts/match/pass_release_system.gd

  蹴ったパスを、味方に届くまで待つ記録として置く

- godot/scripts/match/ball_contact_system.gd

  ボールに触れた時の出来事を記録

- godot/scripts/match/tackle_system.gd

  タックルの成功を記録

- godot/scripts/match/keeper_contact_system.gd

  セーブを記録

- godot/scripts/match/aerial_system.gd

  空中戦の勝ちを記録

- godot/scripts/match/set_piece_system.gd

  セットプレーを記録

- godot/scripts/league/league_match_runner.gd

  任意指定で出来事の記録を結果に含める

- godot/scripts/league/league_match_simulator.gd

  記録の任意指定を追加

- godot/scripts/league/league_match_child_session.gd

  仕事の任意項目 record_actions を受け取る

- godot/scripts/game/campaign/campaign_state.gd

  報酬を受け取った試合IDを保持

- godot/scripts/game/campaign/campaign_save_codec.gd

  報酬を受け取った試合IDを保存・復元

- godot/data/game/training_tasks.json

  パス・保持・スタミナの対応を追加

- godot/tests/match_kernel_bench.gd

  照合のハッシュから実行ごとに変わる内部IDを除外

- scripts/tools/godot_runner.py

  新しい検査3つを登録

- tests/test_godot_runner.py

  登録した検査の確認を追加

- godot/export_presets.cfg

  版を 0.7.153 へ更新

- doc/Godot配布.md

  版を 0.7.153 へ更新

- doc/Godotキャンペーン.md

  出来事の表と二重に足さない仕組みを追記

- doc/クラス一覧.md

  新しいクラスを追記

---

ver 0.7.152

描画品質の設定と、週単位のキャンペーン進行・試合の出来事から育成の課題を作る仕組み（土台）を追加しました

追加したファイル

- doc/Godotキャンペーン.md

  キャンペーンの週の進行と、課題の生成の設計書

- godot/data/game/training_tasks.json

  試合の出来事と課題の対応表

- godot/scripts/app/match_view/match_render_quality.gd

  描画品質（高・標準・軽量）の保存値を判定し、観戦画面の太陽光の影とアンチエイリアスへ適用します

- godot/scripts/app/match_view/match_render_quality.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_advance_result.gd

  週を進めた結果（成否・理由・前後の週・次の公式戦・保存できる複製）を呼び出し元へ返す結果の型です

- godot/scripts/game/campaign/campaign_advance_result.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_calendar.gd

  既存のリーグ状態の日程から、キャンペーンの週に対応する公式戦を読み取る小さなカレンダーです。日程は作らず、読むだけです

- godot/scripts/game/campaign/campaign_calendar.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_random_stream.gd

  キャンペーンの週ごとの乱数の流れを、seed・季・週・サブシステムIDから一か所で決めます

- godot/scripts/game/campaign/campaign_random_stream.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_save_codec.gd

  キャンペーン状態と保存用の辞書を相互に変換し、形式版・必須キー・値の型を検証します。ファイルには触れません

- godot/scripts/game/campaign/campaign_save_codec.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_save_store.gd

  キャンペーンの保存フォルダの中の campaign.json を、既存のリーグのファイル処理（厳密なJSON読込・原子的な書込み）で読み書きします

- godot/scripts/game/campaign/campaign_save_store.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_service.gd

  キャンペーンの週進行を行うapplication serviceです。試合・特訓の記録と、advance_weekの固定順の更新を、この一か所で行います

- godot/scripts/game/campaign/campaign_service.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_state.gd

  キャンペーン1件の進行状態（形式版・ID・乱数の種・年と週・クラブ・現在の週・在庫・選手の状態・クラブの状態）を保持します。更新はCampaignServiceを通します

- godot/scripts/game/campaign/campaign_state.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/campaign_week_phase.gd

  advance_weekの固定順の一つの差し込み口を表します。既定では何もしません。後続Issueは派生クラスでapplyを置き換えます

- godot/scripts/game/campaign/campaign_week_phase.gd.uid

  Godotのファイル識別子

- godot/scripts/game/campaign/week_state.gd

  キャンペーンの1週の進行状態（公式戦・練習試合・完了の有無・特訓と休養の選手・通知）を保持します。更新はCampaignServiceを通します

- godot/scripts/game/campaign/week_state.gd.uid

  Godotのファイル識別子

- godot/scripts/game/training/match_task_reward_service.gd

  試合の自クラブのイベントから、決定論的に育成用の課題tokenを作り、キャンペーンの在庫へ加えます

- godot/scripts/game/training/match_task_reward_service.gd.uid

  Godotのファイル識別子

- godot/scripts/game/training/reward_context.gd

  課題の報酬を決める時の条件（公式戦か練習試合か、両チームの強さ、乱数の基になる値、季と週）を保持します

- godot/scripts/game/training/reward_context.gd.uid

  Godotのファイル識別子

- godot/scripts/game/training/training_reward_candidate.gd

  報酬の候補1件（課題の種類・集計した重み・一致したイベント数・由来のイベント）を保持します

- godot/scripts/game/training/training_reward_candidate.gd.uid

  Godotのファイル識別子

- godot/scripts/game/training/training_reward_candidates.gd

  自クラブの試合イベントから、課題の報酬の候補を集計します。表示用の文章は見ず、イベントの種類と選手だけを使います

- godot/scripts/game/training/training_reward_candidates.gd.uid

  Godotのファイル識別子

- godot/scripts/game/training/training_task_catalog.gd

  課題カタログ（イベントの種類からの課題の候補）をデータから読み、検証して提供します

- godot/scripts/game/training/training_task_catalog.gd.uid

  Godotのファイル識別子

- godot/scripts/game/training/training_task_entry.gd

  課題カタログの1件（どのイベントの種類から、どのカテゴリの、どのレア度の課題を作るか）を保持します

- godot/scripts/game/training/training_task_entry.gd.uid

  Godotのファイル識別子

- godot/scripts/game/training/training_task_token.gd

  試合で得た育成用の課題1件と、その由来（どの選手・どのイベント・どの試合・何週目か）を保持します

- godot/scripts/game/training/training_task_token.gd.uid

  Godotのファイル識別子

- godot/tests/match_kernel_bench.gd

  試合核の結果のハッシュとCPU時間を測る道具（高速化の時に使います）

- godot/tests/match_kernel_bench.gd.uid

  Godotのファイル識別子

- godot/tests/game/test_campaign_week.gd

  キャンペーンの週進行（公式戦・特訓の記録、advance_weekの拒否と固定順、乱数の流れ、保存と読込、未来の版と不正なIDの拒否、headlessでの実行）を10件の試験で確かめます

- godot/tests/game/test_campaign_week.gd.uid

  Godotのファイル識別子

- godot/tests/game/test_match_task_rewards.gd

  試合の課題報酬（イベントからの候補、決定論、強敵補正の統計、自クラブ限定、練習試合の係数、在庫と由来の保存）を、headlessで9件の試験として検査します

- godot/tests/game/test_match_task_rewards.gd.uid

  Godotのファイル識別子

変更したファイル

- doc/Godot試合表示.md

  描画品質の節を足しました

- doc/Godot配布.md

  描画品質の保存と版番号を追記しました

- doc/クラス一覧.md

  新しいクラスを足しました

- docs/README.md

  目次へキャンペーンを足しました

- godot/export_presets.cfg

  版番号を更新しました

- godot/scripts/app/bootstrap.gd

  描画品質を観戦画面へ渡します

- godot/scripts/app/match_view/match_lighting.gd

  影の有無を選べるようにしました

- godot/scripts/app/match_view/match_stage.gd

  太陽光の参照を保ち、後から影を切り替えられるようにしました

- godot/scripts/app/match_view/match_view.gd

  描画品質を適用します

- godot/scripts/app/settings_overlay.gd

  描画品質の選択欄を足しました

- godot/scripts/core/ui_preferences.gd

  描画品質を保存・読込します

- godot/tests/match_view_tests.gd

  描画品質の検査を足しました

- godot/tests/run_tests.gd

  設定の検査を足しました

- scripts/tools/godot_runner.py

  キャンペーンと課題の検査を登録しました

- tests/test_godot_runner.py

  新しい検査の登録を確かめます

---

ver 0.7.151

選手と審判の頭（肌・髪・目の箱）を1つのメッシュにまとめ、試合画面の描画呼出しを減らしました（22人と審判の画面で472回から348回。頭の分は164回から42回）

追加したファイル

- godot/scripts/app/match_view/match_head_mesh.gd

  選手と審判の頭の箱を頂点色つきの1メッシュにまとめ、同じ色の組み合わせでは面と材質を共有します

- godot/scripts/app/match_view/match_head_mesh.gd.uid

  上のスクリプトの識別子

変更したファイル

- godot/scripts/app/match_view/match_player_node.gd
- godot/scripts/app/match_view/match_referee_node.gd
- godot/tests/match_visual_tests.gd
- doc/Godot試合表示.md
- doc/クラス一覧.md
- doc/versions.md
- godot/export_presets.cfg

---

ver 0.7.150

初回に2つ同時に起動しても準備が壊れないようにし、負荷試験で描画とスクリプトの時間を分けて測れるようにしました

追加したファイル

- .claude/cloud-rules/TOKEN_RULES.md

  トークン使用量の減らし方と、その根拠・実測

変更したファイル

- .claude/cloud-rules/HANDOFF.md

  引き継ぎの上限を300kトークンへ上げました

- CLAUDE.md

  引き継ぎの上限を300kトークンへ上げました

- .claude/skills/start-finish-checklist/SKILL.md

  引き継ぎの上限を300kトークンへ上げました

- .claude/hooks/prompt_cloud.py

  引き継ぎを促す上限を300kトークンにしました

- .claude/settings.json

  使わないプラグインの停止、スキル一覧の短縮、長い出力のファイル保存を設定しました

- .github/workflows/windows-smoke.yml

  準備中の別の起動を待つことを確かめます

- doc/Godot移行.md

  #142 の進み具合を更新しました

- doc/Godot裏試合.md

  描画の内訳と、描画なしの90試合の実測を追記しました

- doc/Godot配布.md

  同時に起動した時の待ち合わせを追記しました

- godot/export_presets.cfg

  版番号を更新しました

- godot/scripts/evaluator/league_stress_run.gd

  1コマの時間を描画とスクリプトに分けて測ります

- godot/tests/run_league_stress_checks.gd

  時間の内訳の検査を足しました

- scripts/tools/start_godot_game.ps1

  取得と素材の取り込みが、別の起動と重ならないようにしました

- tests/test_godot_game_entry.py

  待ち合わせの順序の試験を足しました

- tests/test_prompt_cloud_hook.py

  新しい上限に合わせました

---

ver 0.7.149

裏試合・AI評価・チームチューナーを別プロセスで計算し、AI評価・再現確認・リーグ長時間評価のCLIをGodotで使えるようにしました。通常の入口（run_game.bat）をGodot版へ切り替え、アイコンを付けました

公開前の点検で見つけた次の不具合も直しました

- 計算用プロセスを起動できない時に試合が失われる、起こし直した子へ目標の秒が届かない、標準エラーへ書いた子が落ちる、余分な子を起動する
- 観戦中に他会場の速報が消える、欠けたチームがある時や観戦を終えた後に残りの計算が進まない、計算や保存の失敗が次の画面へ伝わらない、計算の設定が次の試合へ反映されない
- リーグ評価CLIが書き込みの失敗を成功として終える、再開した時に記録の行が重なる、--step-limit で上書きできない

追加したファイル

- godot/icon.ico

  Windows用の実行ファイルのアイコン

- godot/icon.svg

  自作のアプリのアイコン

- godot/icon.svg.import

  アイコンの取り込み設定

- run_game_python.bat

  旧版（Python/Pygame）の起動口

- scripts/tools/start_godot_game.ps1

  固定版のGodotを用意し（無ければ公式から取得して照合）、Godot版のゲームを起動します

- scripts/tools/godot_league_stress_fixture.py

  90試合の負荷試験の検査に使う、Python版の基準値を作ります

- tests/test_godot_game_entry.py

  通常の入口と旧版の入口の試験

- tests/test_godot_league_stress_fixture.py

  負荷試験の基準値の試験

- doc/Godotリーグ評価CLI.md

  Godotリーグ評価CLI（#141 後半）の設計書

- doc/Godot裏試合.md

  Godot裏試合（#137）の設計書

- doc/Godot評価CLI.md

  Godot評価CLI（#141 前半）の設計書

- godot/scripts/app/league_progress/league_match_control.gd

  計算スレッドが共有する仕事の待ち行列・中止の印・速報と結果の箱・同期時計を、排他して束ねます

- godot/scripts/app/league_progress/league_match_control.gd.uid

  Godotのファイル識別子

- godot/scripts/app/league_progress/league_match_fallback.gd

  子プロセスを起動できない時の代替として、1本のスレッドで試合を逐次（同じ仕事の処理で）計算します

- godot/scripts/app/league_progress/league_match_fallback.gd.uid

  Godotのファイル識別子

- godot/scripts/app/league_progress/league_match_pool.gd

  裏試合を計算用プロセスへ割り振り、結果を完了順に箱へ入れる親側の管理です

- godot/scripts/app/league_progress/league_match_pool.gd.uid

  Godotのファイル識別子

- godot/scripts/app/match_view/match_other_matches.gd

  他会場の現在の得点・時間を3列のスクロール一覧で描きます（演算や記録はしません）

- godot/scripts/app/match_view/match_other_matches.gd.uid

  Godotのファイル識別子

- godot/scripts/cli/cli_console.gd

  CliResultの辞書を、人向けの行またはJSON一つとして標準出力と標準エラーへ書きます

- godot/scripts/cli/cli_console.gd.uid

  Godotのファイル識別子

- godot/scripts/cli/cli_exit_code.gd

  開発者CLIの終了コードを失敗の分類ごとに固定します（Python版 scripts/tools/cli_exit_code.py と同じ値）

- godot/scripts/cli/cli_exit_code.gd.uid

  Godotのファイル識別子

- godot/scripts/cli/cli_options.gd

  コマンドライン引数を「--名前 値」と「--フラグ」に分け、未知の引数や値の欠落を誤りとして返します

- godot/scripts/cli/cli_options.gd.uid

  Godotのファイル識別子

- godot/scripts/cli/cli_output_files.gd

  出力ファイルを既存のファイルを上書きせず、途中状態を残さない形で書きます

- godot/scripts/cli/cli_output_files.gd.uid

  Godotのファイル識別子

- godot/scripts/cli/cli_result.gd

  一回の実行結果を、Python版の開発者CLI（scripts/tools/cli_result.py）と同じ6項目の形にまとめます

- godot/scripts/cli/cli_result.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_aggregate.gd

  試合の行を比較値ごとにまとめ、平均・完走数・平均の所要時間・行動の平均回数を作ります

- godot/scripts/evaluator/ai_evaluator_aggregate.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_cli.gd

  引数を読み、描画なしの試合で選手パラメータの差を比べ、JSONとCSVを書いて終了コードでプロセスを終えます

- godot/scripts/evaluator/ai_evaluator_cli.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_job.gd

  評価の仕事1件（1試合）を描画なしで動かし、結果の行を作ります

- godot/scripts/evaluator/ai_evaluator_job.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_job_runner.gd

  評価の仕事の配列を、本数に応じて1件ずつ（本数1）か計算用の子プロセス（本数2以上）で計算し、同じ順番の結果を返します

- godot/scripts/evaluator/ai_evaluator_job_runner.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_options.gd

  AI評価の入力（チーム・選手パラメータ・比較値・並列数）を検査し、誤りを分類名つきで返します

- godot/scripts/evaluator/ai_evaluator_options.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_plan.gd

  試合を動かさずに、対象・相手・比較値・試合数・仕事の一覧・並列数の計画を作ります

- godot/scripts/evaluator/ai_evaluator_plan.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_report.gd

  計画と行から、JSONの報告とCSVの文字列を作ります（書込みは行いません）

- godot/scripts/evaluator/ai_evaluator_report.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_teams.gd

  配布データのチームを読み、評価と再現確認で使う選択データの配列にします

- godot/scripts/evaluator/ai_evaluator_teams.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_telemetry.gd

  試合を動かしながら、両チームの行動・間隔・支配の変化を読み取り専用で集めます

- godot/scripts/evaluator/ai_evaluator_telemetry.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/ai_evaluator_variant.gd

  評価対象のチームの選手パラメータを一つ書き換えた複製を作ります

- godot/scripts/evaluator/ai_evaluator_variant.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_eval_job.gd

  リーグ評価の1試合を描画なしで最後まで計算し、Python版 _run_headless_league_match と同じ欄の結果を返します

- godot/scripts/evaluator/league_eval_job.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_eval_options.gd

  リーグ評価CLIの引数から数値・設定・再開の内容を決め、誤りを分類名つきで返します

- godot/scripts/evaluator/league_eval_options.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_eval_report.gd

  試合の行から集計（summary）・チーム別の表・コマンドの表・試合の表とCSVの文字列を作ります

- godot/scripts/evaluator/league_eval_report.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_eval_runner.gd

  リーグを放置で進め、試合を計算用の子プロセスへ並列に割り振り、日ごとに記録してチェックポイントを残します

- godot/scripts/evaluator/league_eval_runner.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_eval_store.gd

  評価の保存先への追記（jsonl）・読込み・途中状態を残さない置換を行います

- godot/scripts/evaluator/league_eval_store.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_evaluator_cli.gd

  実際の試合でリーグを放置運転し、日程・順位・試合の記録をフォルダへ書く開発者CLIの入口です

- godot/scripts/evaluator/league_evaluator_cli.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/match_repro_cli.gd

  同じ入力の試合を画面なし・画面ありの経路で動かして一致を調べ、最初の違いを示し、終了コードでプロセスを終えます

- godot/scripts/evaluator/match_repro_cli.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/match_repro_compare.gd

  二つの試合の最後の状態と出来事を比べ、違う項目と最初の違う出来事を示します

- godot/scripts/evaluator/match_repro_compare.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/match_repro_input.gd

  再現確認の入力記録（kadocalcio.match-repro-input）を作り、読み戻して検査します

- godot/scripts/evaluator/match_repro_input.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/match_repro_runner.gd

  同じ入力の試合を、画面なしの経路と描画部品を動かす経路で動かし、結果の辞書を返します

- godot/scripts/evaluator/match_repro_runner.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/match_repro_state.gd

  試合状態から、結果に関わる項目だけを比べやすい辞書にします（読み取りのみ）

- godot/scripts/evaluator/match_repro_state.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_cpu_limiter.gd

  1スレッドの仕事の時間を、指定の稼働割合に近づけるため短く眠らせます（PythonのCpuUsageLimiterの壁時計版）

- godot/scripts/league/league_cpu_limiter.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_live_board.gd

  計算スレッドの現在の得点・時間と、完了した結果の受け渡し箱を排他して持ちます

- godot/scripts/league/league_live_board.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_live_rows.gd

  他会場速報の表示用の行を、確定結果の反映・スクロール範囲・時計の文として作ります（描画はしません）

- godot/scripts/league/league_live_rows.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_match_child_session.gd

  リーグの試合を計算用プロセス（または1本の代替スレッド）で進める仕事です

- godot/scripts/league/league_match_child_session.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_match_runner.gd

  リーグ1試合を描画なしで刻みごとに進める計算の単位です

- godot/scripts/league/league_match_runner.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_simulation_mode.gd

  裏試合の計算モード（超精密・精密・通常・軽量）の正規化と、AIの再判断倍率を返します

- godot/scripts/league/league_simulation_mode.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_sync_clock.gd

  観戦中の表の試合の演算秒を、裏の試合のスレッドへ渡す目標の時計です（排他して読み書きします）

- godot/scripts/league/league_sync_clock.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_thread_warmup.gd

  裏の計算スレッドを始める前に、試合計算が読む共有の遅延読込みを主スレッドで済ませます

- godot/scripts/league/league_thread_warmup.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_stress_cli.gd

  90試合の負荷試験CLIの入口。引数を読み、結果と終了コードを出します

- godot/scripts/evaluator/league_stress_cli.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_stress_run.gd

  90試合の日を実際の画面で動かし、フレーム間隔と計算時間を測ります

- godot/scripts/evaluator/league_stress_run.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_stress_timing.gd

  測った時間の平均・百分位・最大を求めます

- godot/scripts/evaluator/league_stress_timing.gd.uid

  Godotのファイル識別子

- godot/scripts/evaluator/league_stress_fixtures.gd

  負荷試験に使う試合日を作ります

- godot/scripts/evaluator/league_stress_fixtures.gd.uid

  Godotのファイル識別子

- godot/scripts/league/league_worker_budget.gd

  裏試合の並列数と1スレッドあたりのCPU割合を、Pythonのrecommended_worker_count・limited_worker_count・worker_duty_cycleと同じ式で決めます

- godot/scripts/league/league_worker_budget.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/process_memory.gd

  自分のプロセスの常駐メモリをLinuxの/procから読みます

- godot/scripts/worker/process_memory.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_child_main.gd

  計算用プロセスの本体です

- godot/scripts/worker/worker_child_main.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_child_session.gd

  計算用の仕事の基底です

- godot/scripts/worker/worker_child_session.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_function_session.gd

  計算用プロセスで、1件の仕事を関数1つで計算して結果を返す汎用の仕事です

- godot/scripts/worker/worker_function_session.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_job_pool.gd

  仕事の配列を計算用の子プロセスへ1件ずつ配り、入力と同じ順番の結果を返す汎用の親です

- godot/scripts/worker/worker_job_pool.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_job_registry.gd

  仕事の種類から計算用の処理への対応を1箇所にまとめる表です（新しい仕事はここへ1行足します）

- godot/scripts/worker/worker_job_registry.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_launch.gd

  計算用プロセスの起動方法と、自分が計算用として起動されたかの判定を1箇所にまとめます

- godot/scripts/worker/worker_launch.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_process.gd

  親側から1つの計算用プロセスを扱う部品です

- godot/scripts/worker/worker_process.gd.uid

  Godotのファイル識別子

- godot/scripts/worker/worker_protocol.gd

  計算用プロセスと親の間で1行1件のJSONを作り、読み取ります（Godotの起動表示などの行は印で区別します）

- godot/scripts/worker/worker_protocol.gd.uid

  Godotのファイル識別子

- godot/tests/league_parallel_tests.gd

  裏試合の並列数・CPU割合・計算モード・他会場速報の規則をPython参照値と照合し、子プロセスの計算が逐次と全項目で完全に一致することと、再試行・本数の上限・中止・主スレッドの停止時間を実Godotで検査する

- godot/tests/league_parallel_tests.gd.uid

  Godotのファイル識別子

- godot/tests/league_worker_process_tests.gd

  計算用プロセスの試験です

- godot/tests/league_worker_process_tests.gd.uid

  Godotのファイル識別子

- godot/tests/run_ai_evaluator_checks.gd

  AI評価CLIの純粋な判定（入力の検査・計画・変換・集計）を、Python参照fixtureと照合します

- godot/tests/run_ai_evaluator_checks.gd.uid

  Godotのファイル識別子

- godot/tests/run_league_evaluator_checks.gd

  リーグ評価CLIの集計・CSV（計測欄のある行を含む）・小数表記・--processes の検査をPython参照fixtureと照合し、試合の仕事の一致・子プロセスの一致と後始末・観測の間隔・評価の失敗で止めるかの違い・通し・再開・失敗の記録を確かめます

- godot/tests/run_league_evaluator_checks.gd.uid

  Godotのファイル識別子

- godot/tests/run_match_repro_checks.gd

  再現確認の入力検査・出来事の最初の違い・画面なしと画面ありの一致を、Python参照fixtureと実試合で照合します

- godot/tests/run_match_repro_checks.gd.uid

  Godotのファイル識別子

- scripts/tools/godot_ai_evaluator_fixture.py

  AI評価CLIの参照値を作る

- godot/tests/run_league_stress_checks.gd

  負荷試験CLIの引数・集計・書込みの検査

- godot/tests/run_league_stress_checks.gd.uid

  Godotのファイル識別子

- scripts/tools/godot_evaluator_cli_checks.py

  評価CLIと再現確認CLIを起動して検査する

- scripts/tools/godot_league_evaluator_fixture.py

  リーグ評価CLIの参照値を作る

- scripts/tools/godot_league_parallel_fixture.py

  裏試合の並列の規則の参照値を作る

- scripts/tools/godot_match_repro_fixture.py

  再現確認の参照値を作る

- tests/test_godot_ai_evaluator_fixture.py

  AI評価CLIのGodot参照fixture生成器が、入力の検査・計画・書き換え・集計の各分岐を通ることを検査する

- tests/test_godot_evaluator_cli_checks.py

  Godot評価CLIと再現確認CLIの起動検査が、正常・入力誤り・上書き防止・注意表示の各分岐を通ることを検査する

- tests/test_godot_league_evaluator_fixture.py

  リーグ評価CLIのGodot参照fixture生成器が、集計・CSV・小数表記・--processes の検査の参照値を作り、書き出せることを検査する

- tests/test_godot_league_parallel_fixture.py

  裏試合の並列数・計算モード・他会場速報のfixtureが、Pythonの式と一致して書き出されることを確かめます

- tests/test_godot_match_repro_fixture.py

  再現確認のGodot参照fixture生成器が、入力の変更・最初の違い・書き出しの各分岐を通ることを検査する

- tests/test_prompt_cloud_hook.py

  引き継ぎを知らせる入力フックの試験

変更したファイル

- .github/workflows/windows-smoke.yml

  最後に run_game.bat -Check で起動を確かめます

- .gitignore

  取得したGodotの置き場所を除外します

- AGENTS.md

  起動の入口を更新しました

- README.md

  起動の方法をGodot版に合わせました

- doc/Godot配布.md

  入口の切替、旧版へ戻す方法、アイコンを追記しました

- doc/Godot移行.md

  #142 と #143 の進み具合を更新しました

- godot/README.md

  今の状態に合わせました

- godot/project.godot

  アイコンを設定しました

- run_game.bat

  Godot版を起動するようにしました

- .github/workflows/godot-bootstrap.yml

  構文検査の重複を無くし、検査の結果をためずに文字化けなく出します

- .claude/cloud-rules/HANDOFF.md

  新しい会話へ引き継ぐ基準と手順を記載

- .claude/hooks/prompt_cloud.py

  文脈が大きくなった時に引き継ぎを知らせる

- CLAUDE.md

  引き継ぎの決まりを追加

- doc/Godotチームチューナー.md

  試合の評価を子プロセスで行う設計へ更新

- doc/versions.md

  ver 0.7.149の変更内容を追加

- doc/クラス一覧.md

  評価と計算用プロセスの構成に合わせて更新

- doc/開発者ツール対応表.md

  AI評価・再現確認・リーグ評価のGodot版を追加

- docs/README.md

  裏試合と評価CLIの設計書を目次へ追加

- godot/export_presets.cfg

  配布物の版を更新

- godot/scripts/app/bootstrap.gd

  画面の解放時と終了時に裏の計算の子プロセスを止める

- godot/scripts/app/distribution_smoke.gd

  配布物の自己検査に、計算用プロセスとの結果の一致を追加

- godot/scripts/app/league_progress/league_auto_progress.gd

  過去日の試合を観戦した時に控える試合を、その試合の日に合わせた

- godot/scripts/app/league_progress/league_match_batch.gd

  試合日の計算をプロセスの管理へ渡す

- godot/scripts/app/league_progress/league_progress_session.gd

  観戦中の裏試合と他会場の速報を扱う

- godot/scripts/app/league_progress/league_progress_view.gd

  画面を外れても裏の計算を続けるため、画面側の停止処理を除いた

- godot/scripts/app/league_start/league_start_session.gd

  観戦と同じ日の他会場を並列に進め、計算の設定・記録・中止を扱う

- godot/scripts/app/match_view/match_key_router.gd

  他会場の一覧を開閉するキーを追加

- godot/scripts/app/match_view/match_view.gd

  他会場の一覧を表示する

- godot/scripts/app/match_view/match_view_session.gd

  観戦の試合にも計算モードのAI再判断倍率を渡せるようにした

- godot/scripts/app/settings_overlay.gd

  CPU上限と計算モードが効く範囲の説明を、今の動きに合わせた

- godot/scripts/app/team_editor/team_editor_view.gd

  画面の解放時にチューナーの計算を止める

- godot/scripts/league/league_match_simulator.gd

  1試合の計算を、刻みごとに進められる部品へ分けた

- godot/scripts/tuner/team_tuner_worker_pool.gd

  試合の評価を子プロセスで行い、使えない時は裏のスレッドで計算する

- godot/tests/league_progress_screen_tests.gd

  並列の計算と他会場の速報に合わせて更新

- godot/tests/run_team_tuner_runtime_checks.gd

  子プロセスとスレッドの結果の一致、起動失敗、中止の検査を追加

- godot/tests/team_tuner_parallel_screen_tests.gd

  画面を閉じた後に子プロセスが残らないことの検査を追加

- scripts/tools/CONTEXT.md

  ツールの一覧を作り直した

- scripts/tools/godot_runner.py

  新しい検査を登録し、チューナー画面の検査の二重実行を除いた

- tests/test_godot_runner.py

  新しい検査の試験と、検査の登録漏れを見つける試験を追加

削除したファイル

- godot/scripts/app/league_progress/league_match_task.gd

  試合を計算する従来のスレッド（計算用プロセスへ置き換え）

- godot/scripts/app/league_progress/league_match_task.gd.uid

  試合を計算する従来のスレッド（計算用プロセスへ置き換え）

---

ver 0.7.148

Godotでチームチューナー・観客席と審判・試合中の操作を使えるようにし、試合計算を速くし、Windows配布物を作れるようにしました

追加したファイル

- doc/Godotチームチューナー.md

  チームチューナーの設計書

- godot/scripts/app/match_view/match_abort_dialog.gd

  試合を途中でやめる前に、続けるか中断するかを尋ねる確認欄を出します（試合は進めません）

- godot/scripts/app/match_view/match_box_batch.gd

  同じ材質の箱を1つのメッシュにまとめ、描画呼出しを1回にします（観客席の建物の部品で使います）

- godot/scripts/app/match_view/match_crowd_view.gd

  観客席の観客とレア観客を3Dの部品として作り、歓声の揺れを時間だけで動かします

- godot/scripts/app/match_view/match_key_router.gd

  試合画面のキー入力と選手一覧の開閉を、各操作へ振り分けます（試合の演算はしません）

- godot/scripts/app/match_view/match_lighting.gd

  試合場の照明（太陽の影・環境光・スタンドの投光器）を作ります

- godot/scripts/app/match_view/match_limb_mesh.gd

  腕・脚の単位の箱を、模様の画素が長さ方向（付け根が上）に並び、見る人から見て読める向きに貼られるメッシュとして作ります

- godot/scripts/app/match_view/match_rare_sprites.gd

  レア観客の画像（assets/の鉢巻きの画像）を実行時に読み、透過の外側を切って板（ビルボード）の部品にします

- godot/scripts/app/match_view/match_referee_node.gd

  審判1人（黄色の胴・黒い短パン・脚・腕・頭・地面の影）と頭上のカードの3D部品を持ち、読み取り値の位置・歩き・カードを反映します

- godot/scripts/app/match_view/match_skip_runner.gd

  残りの試合を通常再生と同じ固定刻みのSTEPだけで、1フレームの時間の上限つきに進めて試合終了まで運びます（描画はしません）

- godot/scripts/app/match_view/match_stand_builder.gd

  ピッチの奥の観客席（段・座席の背・屋根・支柱）と両端の段（手すり付き）の3D部品を組み立てます

- godot/scripts/app/match_view/match_stand_layout.gd

  観客席の座標（Python版の座席格子）を、ピッチを囲むスタンドの3D位置へ写す計算をまとめます

- godot/scripts/app/match_view/match_uniform_pattern.gd

  チームの部位（胸・左腕・右腕・左脚・右脚）の画素模様を、試合の色で解いた材質にします（チームごとに部位ごとに1つ作り、選手で共有します）

- godot/scripts/app/team_editor/team_editor_tuner.gd

  チューナー画面の状態と設定・選択の操作を、Nodeを使わずに持ちます。表示は持たず、案内文と状態だけを渡します

- godot/scripts/app/team_editor/team_editor_tuner_flow.gd

  チューナーの開始・中止・毎フレームの進行・結果の適用と取消し・基準値への自動調整を、Python版の手順と同じ順に行います

- godot/scripts/app/team_editor/team_editor_tuner_opponents.gd

  対戦相手の候補を複数選択の一覧にし、重み・分類・重点か予備かを各行に添えて表示します

- godot/scripts/app/team_editor/team_editor_tuner_panel.gd

  チームチューナーの画面を組み立て、表示対象・分野カード・単体の選手・試合の欄を並べます

- godot/scripts/app/team_editor/team_editor_tuner_run.gd

  チューナーの探索を画面の毎フレームの予算の内で進め、候補の仕事と結果の受け渡しを受け持ちます

- godot/scripts/app/team_editor/team_editor_tuner_run_panel.gd

  試合シミュレーションの設定（時間・終了・裏能力・評価）、相手の選択、開始と中止、進み具合、適用と取消しを右の欄に表示します

- godot/scripts/app/team_editor/team_editor_tuner_targets.gd

  分野ごとのカードを並べ、基準値の入力・ランク指定・平均と評価を表示します

- godot/scripts/app/team_editor/team_editor_tuner_workers.gd

  ヘッドレス試合を同時に動かす数を、Python版（TeamTunerSessionの並列数）と同じ式で決めます

- godot/scripts/tuner/team_adjust_outcome.gd

  自動調整の結果（変更件数・基準値・調整前後の要約）を値として表します

- godot/scripts/tuner/team_adjust_request.gd

  チームの能力値の自動調整の依頼条件を値として表します（画面とCLIで共有します）

- godot/scripts/tuner/team_adjust_service.gd

  能力値の自動調整を画面に依存せず行い、チームの調整設定を読み書きします

- godot/scripts/tuner/team_tuner_adjust.gd

  分野ごとの能力値の自動調整・分野の平均と順位の集計を行います

- godot/scripts/tuner/team_tuner_cli.gd

  コマンドラインの引数を読み、チューナーを実行して出力JSONを書き、終了コードでプロセスを終えます

- godot/scripts/tuner/team_tuner_cli_input.gd

  CLIの入力JSONと、そこから指定されたチームファイルを読んで検証し、実行の設定へ変換します

- godot/scripts/tuner/team_tuner_cli_run.gd

  読み込んだ設定でチューナーを動かし、出力の辞書と終了コードを作ります

- godot/scripts/tuner/team_tuner_distribution.gd

  能力値の配分の変異・平均の固定・カテゴリ内の正規化を行います

- godot/scripts/tuner/team_tuner_field.gd

  選手1人・能力1項目について、役割・タイプから配分の向き（係数）を求めます

- godot/scripts/tuner/team_tuner_match_runner.gd

  探索の候補1件・相手1チーム・会場1つの試合を、描画なしで刻み上限まで進めて採点します（Python _simulate_tuner_job の1試合分）

- godot/scripts/tuner/team_tuner_parallel_driver.gd

  探索の候補ごとの仕事を裏のプールへ渡し、主スレッドのpollで結果を集めて探索を終わりまで進めます

- godot/scripts/tuner/team_tuner_scoring.gd

  試合の観測から相手の重み（偵察）と候補の採点を計算します

- godot/scripts/tuner/team_tuner_session.gd

  候補の生成・相手の重みの校正・採点・収束・最良案の保持を、候補単位の流れとして進めます

- godot/scripts/tuner/team_tuner_weights.gd

  チューナーが能力配分の向きに使う役割別・タイプ別の係数表を保持します

- godot/scripts/tuner/team_tuner_worker_pool.gd

  探索の評価の仕事を、同時実行数を上限に裏のスレッドで実行し、主スレッドのpollで結果を受け取ります

- godot/tests/match_operation_layout_tests.gd

  試合中の操作の画面（通常の試合・中断の確認・スキップ中・試合終了）が4つの画面サイズで重ならず、指定があれば撮影もします

- godot/tests/match_operation_tests.gd

  試合中の操作（スキップと通常再生の一致、1フレームの上限、中断の確認、キー、選択の保持、再戦）を、公開チームと実エンジンで検査します

- godot/tests/match_stand_tests.gd

  観客席の3D配置（座席の写し、レア観客の除外、観客の部品数、照明の設定）を実Godotで検査します

- godot/tests/match_visual_tests.gd

  審判の3D部品・胸の模様・レア観客の画像・スタンドの描画呼出しと、描画が試合の状態を変えないことを実Godotで検査します

- godot/tests/run_team_tuner_checks.gd

  チューナーの純粋計算・採点・調整サービス・探索の流れを、Python参照fixtureと実エンジンで照合します

- godot/tests/run_team_tuner_runtime_checks.gd

  実試合の評価・裏の実行・中止の確かめを、実エンジンの試合で行います

- godot/tests/team_tuner_parallel_screen_tests.gd

  実試合の評価を画面から動かす検査（中止・閉じる操作を含む）

- godot/tests/team_tuner_screen_tests.gd

  チューナー画面の検査

- scripts/tools/godot_team_tuner_fixture.py

  Python版のチューナーから照合用データを作る道具

- tests/test_godot_team_tuner.py

  照合用データの道具の検査

- .github/workflows/godot-distribution.yml

  Windows配布物の書き出しと自己検査のCI

- doc/Godot配布.md

  Godot版の配布の設計書

- docs/README.md

  設計書の入口

- godot/export_presets.cfg

  WindowsとLinuxの書き出し設定

- godot/scripts/app/distribution_smoke.gd

  配布版の自己検査

- godot/scripts/data/distribution_roots.gd

  配布版の読込み元と保存先を決める

- godot/tests/distribution_roots_tests.gd

  保存先の決め方の検査

- godot/tests/league_legacy_adoption_tests.gd

  旧版の単独セーブの引き継ぎの検査

- scripts/tools/godot_distribution.py

  配布物の書き出し・検査・zip作成の道具

- tests/test_godot_distribution.py

  配布の道具の検査

変更したファイル

- doc/Godot試合表示.md

  観客席・審判・模様・照明・試合中の操作の節を追加

- godot/data/team_editor_contract.json

  チューナーの画面が使う選択肢を追加

- godot/scripts/app/bootstrap.gd

  試合中の中断・再戦と、チューナーの終了処理を画面の切替へつなぐ

- godot/scripts/app/match_test_view.gd

  試合テストから再戦できるようにした

- godot/scripts/app/match_view/match_frame.gd

  審判とカードの表示値を追加

- godot/scripts/app/match_view/match_frame_reader.gd

  審判とカードの状態を読む

- godot/scripts/app/match_view/match_hud.gd

  スキップ・中断・再戦の操作と進み具合を追加

- godot/scripts/app/match_view/match_meshes.gd

  観客席と模様の部品で使う形と材質を追加

- godot/scripts/app/match_view/match_pitch_builder.gd

  芝・線・ゴールを少ない描画命令にまとめ、不要な影を切った

- godot/scripts/app/match_view/match_player_node.gd

  胸・腕・脚の模様を表示

- godot/scripts/app/match_view/match_stage.gd

  観客席・観客・照明・審判を配置

- godot/scripts/app/match_view/match_team_colors.gd

  部位ごとの模様の色を返す

- godot/scripts/app/match_view/match_view.gd

  キー操作・スキップ・中断の確認・再戦を追加

- godot/scripts/app/match_view/match_view_session.gd

  同じ条件での再戦を作れるようにした

- godot/scripts/app/settings_overlay.gd

  試合中の操作に合わせて設定画面の開閉を調整

- godot/scripts/app/team_editor/team_editor_session.gd

  チューナーの結果を編集中のチームへ反映

- godot/scripts/app/team_editor/team_editor_view.gd

  チューナーの画面を追加

- godot/scripts/app/team_picker.gd

  選んだチームを保持する

- godot/scripts/core/observed_match_random.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/core/stat_scale.gd

  チューナーで使う値の換算を追加

- godot/scripts/match/aerial_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/ball_contact_query.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/ball_contact_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/ball_possession_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/carry_skill_rules.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/clear_release_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/corner_phase_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/defensive_action_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/dynamic_state_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/foul_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/intelligence_rules.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/jump_rules.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/keeper_contact_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/keeper_distribution_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/keeper_save_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/manager_ai_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/match_team_forecast.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/movement_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/off_ball_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/owner_decision_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/pass_decision_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/pass_release_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/player_body_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/player_contact_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/player_state.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/positioning_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/set_piece_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/shot_release_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/tackle_system.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/team_state.gd

  試合計算の高速化（結果は変えない）

- godot/scripts/match/throw_in_system.gd

  試合計算の高速化（結果は変えない）

- godot/tests/league_auto_tests.gd

  試合中の操作の追加に合わせた検査

- godot/tests/league_progress_screen_tests.gd

  試合中の操作の追加に合わせた検査

- scripts/tools/godot_runner.py

  観客席・見た目・試合中の操作・チューナーの検査を追加

- scripts/tools/godot_team_editor_contract.py

  チューナーの画面が使う選択肢をPython版から書き出す

- tests/test_godot_runner.py

  追加した検査の登録を確認

- AGENTS.md

  チューナーのGodot版の場所を対応表へ追加

- doc/Godot移行.md

  #135・#140・#142の進捗を追加

- doc/versions.md

  本バージョンの記録を追加

- doc/クラス一覧.md

  追加したクラスの説明を追加

- godot/README.md

  画面の適用範囲を更新

- godot/scripts/app/league_editor/league_editor_locations.gd

  利用者データの保存先を分けた

- godot/scripts/app/league_editor/league_editor_view.gd

  利用者データの保存先を渡す

- godot/scripts/app/league_start/league_start_session.gd

  保存先を分け、旧版の単独セーブを引き継ぐ

- godot/scripts/app/league_start/league_start_view.gd

  利用者データの保存先を渡す

- godot/scripts/app/team_editor/team_editor_locations.gd

  利用者データの保存先を分けた

- godot/scripts/data/migration_paths.gd

  配布版の読込み元と保存先に対応

- scripts/tools/CONTEXT.md

  道具の索引を更新

- .claude/agents/implementer.md

  CIと同じ整形検査を手順へ追加

- .claude/agents/implementer-sonnet.md

  CIと同じ整形検査を手順へ追加

- .claude/agents/implementer-opus.md

  CIと同じ整形検査を手順へ追加

- .claude/skills/start-finish-checklist/SKILL.md

  整形検査と索引の更新を確認項目へ追加

ver 0.7.147

Godotでリーグ・トーナメント・試合日・テンプレートを編集できるようにしました

追加したファイル

- doc/Godotリーグエディタ.md

  リーグエディタの設計書

- godot/scripts/app/league_editor/league_editor_actions.gd

  リーグ・トーナメント・配置・試合日の操作

- godot/scripts/app/league_editor/league_editor_body.gd

  テンプレート画面と進行画面で共用する編集の本体

- godot/scripts/app/league_editor/league_editor_league_panel.gd

  リーグと上位リーグの欄

- godot/scripts/app/league_editor/league_editor_locations.gd

  標準と個別のテンプレートの保存先

- godot/scripts/app/league_editor/league_editor_rows.gd

  チーム一覧のフォルダ分けと絞込み

- godot/scripts/app/league_editor/league_editor_schedule_panel.gd

  試合日の一覧と変更

- godot/scripts/app/league_editor/league_editor_session.gd

  テンプレート編集と進行中の編集の状態、未保存の確認

- godot/scripts/app/league_editor/league_editor_team_panel.gd

  チーム配置の一覧（見える範囲だけ行を作る）

- godot/scripts/app/league_editor/league_editor_template_bar.gd

  テンプレートの選択・保存・改名・複製・削除の欄

- godot/scripts/app/league_editor/league_editor_tournament_panel.gd

  トーナメントの欄

- godot/scripts/app/league_editor/league_editor_view.gd

  リーグエディタの画面

- godot/scripts/app/league_progress/league_progress_edit_tab.gd

  進行中のセーブを編集する「リーグ戦編集」タブ

- godot/tests/league_editor_screen_tests.gd

  画面の切替・999件・重なり・進行中の編集の検査

- godot/tests/league_editor_session_tests.gd

  編集の操作・未保存の確認・新規セーブへの反映の検査

- 上記の新しい .gd に対応する .gd.uid

  Godotのスクリプト識別子

変更したファイル

- godot/scenes/app/league_editor.tscn

  未実装の案内から編集画面へ差し替え

- godot/scripts/app/bootstrap.gd

  リーグエディタの接続と、閉じる時の未保存の確認

- godot/scripts/app/league_progress/league_progress_view.gd

  「リーグ戦編集」タブの追加

- godot/scripts/app/main_menu_view.gd

  リーグエディタの説明文

- godot/scripts/league/league_editing.gd

  進行中の編集でテンプレートを書かない指定

- godot/tests/run_tests.gd

  リーグエディタの表示と閉じる時の確認の検査

- scripts/tools/godot_runner.py

  リーグエディタの検査を登録

- tests/test_godot_runner.py

  登録と実行順の検査

- doc/Godot移行.md / doc/Godotリーグ進行.md / doc/クラス一覧.md / godot/README.md / AGENTS.md

  移行範囲、クラスの責務、実装箇所を記載

ver 0.7.146

Godotの観戦表示用にPython版と同じ観客とレア観客の抽選を追加しました

追加したファイル

- godot/scripts/app/match_view/match_spectator_crowd.gd

  観客席から通常の観客（色つき）とレア観客を抽選する処理

- godot/scripts/app/match_view/match_spectator_crowd.gd.uid

  Godotのスクリプト識別子

変更したファイル

- godot/scripts/core/python_random_stream.gd

  Pythonの random.sample と random.shuffle と同じ乱数消費の抽選と並べ替え

- godot/tests/match_view_tests.gd

  観客・レア観客・抽選と並べ替えをPython参照値と照合する検査

- doc/Godot試合表示.md

  観客の抽選の計算と検証範囲を記載

- AGENTS.md / godot/README.md / doc/クラス一覧.md

  観客の抽選の実装箇所、移行範囲、クラスの責務を記載

ver 0.7.145

Godotの観戦表示用にPython版と同じ観客席配置を追加しました

追加したファイル

- godot/scripts/app/match_view/match_spectator_seats.gd

  スタンド幅から列ごとの座席座標を求める処理

- godot/scripts/app/match_view/match_spectator_seats.gd.uid

  Godotのスクリプト識別子

変更したファイル

- godot/tests/match_view_tests.gd

  参照幅での全座席と狭い幅での境界を照合する検査

- doc/Godot試合表示.md

  座席配置の計算と検証範囲を記載

- AGENTS.md / godot/README.md / doc/クラス一覧.md

  観客席の実装箇所、移行範囲、クラスの責務を記載

ver 0.7.144

リーグの試合日を自動で進めるオート進行をGodot版に追加しました

追加したファイル

- godot/scripts/app/league_progress/league_auto_dialog.gd

  オート進行の設定欄（観戦の方法・速さ・指定チーム）

- godot/scripts/app/league_progress/league_auto_dialog.gd.uid

  Godotの識別子

- godot/scripts/app/league_progress/league_auto_progress.gd

  オート進行の状態と、1段階ずつ進める処理、停止の条件

- godot/scripts/app/league_progress/league_auto_progress.gd.uid

  Godotの識別子

- godot/scripts/league/league_auto_config.gd

  オート進行の設定値と正規化

- godot/scripts/league/league_auto_config.gd.uid

  Godotの識別子

- godot/scripts/league/league_auto_rules.gd

  観戦する試合と指定できるチームの選択規則

- godot/scripts/league/league_auto_rules.gd.uid

  Godotの識別子

- godot/tests/league_auto_tests.gd

  オート進行の検査

- godot/tests/league_auto_tests.gd.uid

  Godotの識別子

- scripts/tools/godot_league_auto_fixture.py

  Python版の選択規則から参照値を作るツール

- tests/test_godot_league_auto.py

  参照値を作るツールの試験

変更したファイル

- doc/Godotリーグ進行.md

  オート進行の設計、Python版との違い、検査の内容と件数を追加

- doc/versions.md

  この版の変更履歴を追加

- doc/クラス一覧.md

  オート進行のクラスを追加

- godot/scripts/app/bootstrap.gd

  オート中の観戦の後に進行画面へ戻る処理と、画面の移動・終了時の停止を追加

- godot/scripts/app/league_progress/league_match_batch.gd

  失敗の一覧と、中止されたかを返す関数を追加

- godot/scripts/app/league_progress/league_progress_session.gd

  オート用の試合日の開始と翌年への移動、オート中の手動操作の禁止を追加

- godot/scripts/app/league_progress/league_progress_view.gd

  オート進行のボタンと設定欄、オート中の表示とフォーカスを追加

- godot/scripts/app/league_progress/league_schedule_panel.gd

  オート中は観戦予約を変えられないように変更

- godot/scripts/app/settings_overlay.gd

  オート進行を止めるボタンを追加

- godot/tests/league_progress_screen_tests.gd

  確認する部品にオート進行のボタンを追加

- scripts/tools/CONTEXT.md

  参照値を作るツールを追加

- scripts/tools/godot_runner.py

  オート進行の検査を追加

- tests/test_godot_runner.py

  オート進行の検査を追加

---

ver 0.7.143

リーグ定義を編集するコマンドを追加し、編集規則を画面と共有しました

追加したファイル

- scripts/league/league_definition_editor.py

  リーグと大会の編集規則を画面から分離

- scripts/tools/league_edit.py

  リーグ定義を編集するコマンド

- tests/test_league_definition_editor.py

  リーグと大会の編集規則を画面から分離

- tests/test_league_edit_cli.py

  編集コマンドの試験

変更したファイル

- doc/versions.md

  この変更の記録

- doc/クラス一覧.md

  編集規則の例外とCLIの内部クラスを追加

- doc/実行時データ配置.md

  リーグ定義の書換えの入口を追記

- doc/開発者CLI契約.md

  編集コマンドの保存条件と拒否、終了コードを追記

- doc/開発者ツール対応表.md

  編集コマンドを対応済みへ更新

- scripts/league/CONTEXT.md

  編集規則のファイルを追加

- scripts/league/league_manager.py

  画面の編集が共通の規則を使うよう変更

- scripts/tools/CONTEXT.md

  道具の一覧を更新

- tests/test_tournaments_and_ime.py

  リーグ数の上限の読込み先を変更

---

ver 0.7.142

Godot版の3D試合で、選手が走る・蹴る・倒れるなどの動きを表示するようにしました

追加したファイル

- godot/scripts/app/match_view/match_player_pose.gd

  Pythonのdraw_playerと同じ式で姿勢の点を求める

- godot/scripts/app/match_view/match_player_pose.gd.uid

  Godotの識別子

- godot/tests/match_pose_tests.gd

  姿勢の点をPythonの参照値と照合する検査

- godot/tests/match_pose_tests.gd.uid

  Godotの識別子

- scripts/tools/godot_pose_fixture.py

  Pythonの描画の処理から姿勢の参照値を作る道具

- tests/test_godot_pose_fixture.py

  Pythonの描画の処理から姿勢の参照値を作る道具

変更したファイル

- doc/Godot試合表示.md

  選手の姿勢の設計、Pythonとの照合、描画時間の測定

- doc/versions.md

  この変更の記録

- doc/クラス一覧.md

  姿勢を求めるクラスを追加

- godot/scripts/app/match_view/match_frame.gd

  姿勢に使う試合の経過時間を持つ

- godot/scripts/app/match_view/match_frame_player.gd

  速度・キック・ヘディング・転倒などの読み取り値を追加

- godot/scripts/app/match_view/match_frame_reader.gd

  追加した読み取り値を試合から写す

- godot/scripts/app/match_view/match_player_node.gd

  手足・胴・頭・影・走りの線を姿勢に合わせて動かす

- godot/scripts/app/match_view/match_stage.gd

  選手の表示へ経過時間を渡す

- godot/tests/match_view_tests.gd

  試合画面での姿勢の検査

- scripts/tools/CONTEXT.md

  道具の一覧を更新

- scripts/tools/godot_runner.py

  姿勢の検査を登録

- tests/test_godot_runner.py

  姿勢の検査を登録

---

ver 0.7.141

Godot版のリーグ進行画面で、チーム別の戦績（年度ごとの順位と試合結果）を見られるようにしました

追加したファイル

- godot/scripts/app/league_progress/league_team_history_panel.gd

  年度とチームを選んで順位と試合結果を見る画面

- godot/scripts/app/league_progress/league_team_history_panel.gd.uid

  Godotの識別子

- godot/scripts/league/league_team_history.gd

  チームの一覧、年度の順位、試合結果を求める規則

- godot/scripts/league/league_team_history.gd.uid

  Godotの識別子

- godot/tests/league_team_history_tests.gd

  戦績の規則をPythonの参照値と照合する検査

- godot/tests/league_team_history_tests.gd.uid

  Godotの識別子

- scripts/tools/godot_league_team_history_fixture.py

  Pythonの戦績の処理から参照値を作る道具

- tests/test_godot_league_team_history.py

  参照値の道具と検査の試験

変更したファイル

- doc/Godotリーグ進行.md

  チーム別の戦績の設計、Pythonとの違い、測定の結果

- doc/versions.md

  この変更の記録

- doc/クラス一覧.md

  戦績の2クラスを追加

- godot/scripts/app/league_progress/league_progress_view.gd

  順位表と戦績の切替。隠れている間は戦績を読まない

- godot/scripts/league/league_season_history.gd

  年度の順位表を複製せずに読む関数

- godot/tests/league_progress_screen_tests.gd

  戦績の画面の検査

- scripts/tools/CONTEXT.md

  道具の一覧を更新

- scripts/tools/godot_runner.py

  戦績の検査を登録

- tests/test_godot_runner.py

  戦績の検査を試験の段の一覧と差し替えの指定へ登録

---

ver 0.7.140

Godot版のユニフォームの色見本を、Python版の設定から作る契約で読むようにしました

追加したファイル

- なし

変更したファイル

- scripts/tools/godot_team_editor_contract.py

  ユニフォームの色の列をPython版の色見本と同じ規則で契約へ書き出す

- godot/data/team_editor_contract.json

  契約へユニフォームの色の列を追加

- godot/scripts/app/team_editor/team_editor_uniform_panel.gd

  直書きの16色をやめ、契約の色の列を読む

- godot/tests/team_formation_screen_tests.gd

  色見本が契約の色の列と一致することの検査

- tests/test_godot_team_editor.py

  色の列の規則（重複・小文字・上限・配列以外）の試験

- doc/Godotチームエディタ.md

  色見本の出所と残件

- doc/Godot移行.md

  #138 の進捗と残件

- doc/versions.md

  この変更の記録

---

ver 0.7.139

Godot版で、選手の能力をランクでも見られるようにし、新しいチームの目標をランクで選べるようにしました

追加したファイル

- godot/scripts/data/team_rank.gd

  能力値を10分類のランクに直す計算と、ランクからの目標値

- godot/scripts/data/team_rank.gd.uid

  Godotの識別子

- godot/tests/team_rank_tests.gd

  ランクの計算をPython版の結果と照合する検査

- godot/tests/team_rank_tests.gd.uid

  Godotの識別子

- scripts/tools/godot_team_rank_fixture.py

  照合に使うPython版の結果を作るツール

- tests/test_godot_team_rank.py

  照合用のツールとランクの計算の試験

変更したファイル

- doc/Godotチームエディタ.md

  目標のランク選択

- doc/Godot試合表示.md

  選手一覧の能力ランクと観戦欄の扱い

- doc/versions.md

  この変更履歴

- godot/README.md

  移植状況の更新

- godot/data/team_editor_contract.json

  ランクの分類と段階

- godot/scripts/app/match_view/match_frame_reader.gd

  選手一覧にランクの文字を渡します

- godot/scripts/app/match_view/match_player_list.gd

  状態と能力ランクの切替、11人が収まる配置、上下キーでの送り

- godot/scripts/app/match_view/match_view.gd

  一覧を開いている間は観戦欄を隠し、閉じると戻します

- godot/scripts/app/team_editor/team_editor_list_panel.gd

  新規作成の目標をランクでも選べるようにしました

- godot/tests/match_panel_checks.gd

  ランク表示・重なり・送り・観戦欄の検査

- godot/tests/match_view_tests.gd

  ランク表示の撮影と検査

- godot/tests/team_editor_screen_tests.gd

  目標のランク選択と配置の検査

- scripts/tools/CONTEXT.md

  ツールの一覧の更新

- scripts/tools/godot_runner.py

  ランクの検査を全件の検査へ登録しました

- scripts/tools/godot_team_editor_contract.py

  エディタへ渡す定義にランクの分類と段階を加えました

- tests/test_godot_runner.py

  ランクの検査の呼び出しの試験

---

ver 0.7.138

Godot版で、途中でやめた試合のデータの一部がメモリに残る不具合を直しました

追加したファイル

- godot/tests/match_release_tests.gd

  途中でやめた試合のデータが残らないことの検査

- godot/tests/match_release_tests.gd.uid

  Godotの識別子

変更したファイル

- doc/Godot試合核.md

  連携相手の参照の持ち方

- doc/versions.md

  この変更履歴

- godot/scripts/match/player_body_state.gd

  連携相手を弱い参照で持ち、互いを指し合って解放されなくなるのを防ぎます

- scripts/tools/godot_runner.py

  解放の検査を全件の検査へ登録しました

- tests/test_godot_runner.py

  解放の検査の呼び出しの試験

---

ver 0.7.137

リーグ定義の一覧・表示・検査をコマンドからできるようにしました（#116）

追加したファイル

- scripts/core/color_text.py

  色の文字列（#RRGGBB）を読む処理を、画面に依存しない場所へ分けました

- scripts/league/league_definition_checker.py

  リーグ定義の中身を検査し、誤りと注意を場所つきで返します

- scripts/league/league_definition_problem.py

  検査で見つけた問題1件の形です

- scripts/league/league_definition_service.py

  リーグ定義の一覧・内容・検査を、ゲームの画面なしで行う共通の処理です

- scripts/league/league_rules.py

  リーグの上限数や文字数などの決まりを1か所にまとめました

- scripts/league/league_template_entry.py

  見つけたテンプレート1件の形です

- scripts/tools/league_definitions.py

  list・show・validate の3つの操作をするコマンドです。読むだけで、書き換えません

- tests/test_league_definition_service.py

  リーグ定義の一覧・内容・検査を、ゲームの画面なしで行う共通の処理です

- tests/test_league_definitions_cli.py

  コマンドの終了コードと出力の試験です

変更したファイル

- doc/versions.md

  この項目を足しました

- doc/クラス一覧.md

  新しいクラスを足しました

- doc/実行時データ配置.md

  leagues.json をコマンドで検査できることを書きました

- doc/開発者CLI契約.md

  契約に合わせたツールとして足しました

- doc/開発者ツール対応表.md

  コマンドの使い方と扱うファイルを足しました

- scripts/core/CONTEXT.md

  色を読む処理の置き場所を書きました

- scripts/core/settings.py

  色を読む処理を color_text.py から使うようにしました

- scripts/league/CONTEXT.md

  新しいファイルの役割を書きました

- scripts/league/league_manager.py

  上限数や文字数を league_rules.py から使うようにしました。動きは変わりません

- scripts/league/league_templates.py

  表示名の決め方を1つの関数にまとめ、コマンドと共用しました

- scripts/tools/CONTEXT.md

  新しいコマンドの役割を書きました

---

ver 0.7.136

Godot版のリーグ進行に、観戦予約と3D観戦の結果記録を追加しました（#136）

追加したファイル

なし

変更したファイル

- doc/Godotリーグ進行.md

  第八段（観戦予約と3D観戦）の設計とPythonとの違い

- doc/versions.md

  この変更履歴

- godot/README.md

  リーグ観戦の移植状況

- godot/scripts/app/bootstrap.gd

  進行画面と観戦画面の行き来、終了時の記録と保存に失敗した時の案内

- godot/scripts/app/league_progress/league_match_batch.gd

  観戦した試合を直近の結果に残す指定

- godot/scripts/app/league_progress/league_progress_session.gd

  観戦予約、観戦の入力、結果の記録

- godot/scripts/app/league_progress/league_progress_view.gd

  「観戦する」の操作

- godot/scripts/app/league_progress/league_schedule_panel.gd

  日程の一覧での観戦予約と解除

- godot/scripts/app/league_start/league_start_session.gd

  観戦の案内文

- godot/scripts/league/league_season_progress.gd

  観戦の結果を足す時に、同じ日の結果を残す

- godot/scripts/league/league_selection_rules.gd

  観戦予約の切替の規則

- godot/tests/league_progress_screen_tests.gd

  予約から記録まで、閉じる時の保存の失敗の検査

- scripts/league/league_manager.py

  Python版でも同じ日の結果を残す

- scripts/tools/godot_league_season_fixture.py

  同じ日に結果がある場合の照合資料

- tests/test_godot_league_season.py

  照合資料に必要な事象の追加

- tests/test_league_manager.py

  同じ日の結果を残し、別の日の結果を外す試験

---

ver 0.7.135

Godot版の試合表示に、ボール保持者の名前・行動・体力バーを追加しました（#135）

追加したファイル

- godot/scripts/app/match_view/match_owner_label.gd

  保持者の行動名と体力バーの色の規則

変更したファイル

- doc/versions.md

  この変更履歴

- doc/Godot試合表示.md / doc/クラス一覧.md / godot/README.md

  保持者の表示の設計と対応表

- godot/scripts/app/match_view/match_frame_player.gd / match_frame_reader.gd / match_player_node.gd

  保持者の名前・行動・体力を読み取り、頭上に表示

- godot/tests/match_view_tests.gd

  行動名の優先順・体力の色の境界・表示の切替の検査

---

ver 0.7.134

勝敗予想の照合に控えのいるケースを加え、照合データの作成ツールに試験を追加しました（#135）

追加したファイル

- tests/test_godot_prediction_fixture.py

  勝敗予想の照合データの作成を確かめる試験

変更したファイル

- doc/versions.md

  この変更履歴

- godot/tests/match_prediction_tests.gd

  控えを置く操作を追加

- scripts/tools/godot_prediction_fixture.py

  控えのいるケースを追加

---

ver 0.7.133

Godot版のチームエディタに、試合での見え方の表示・色の抽出・増減ボタンの長押しを追加しました（#138）

追加したファイル

- godot/scripts/app/team_editor/team_editor_repeat.gd

  増減ボタンを押し続けた時の連続入力

- godot/scripts/app/team_editor/team_editor_repeat.gd.uid

  Godotの識別子

- godot/scripts/app/team_editor/team_editor_uniform_preview.gd

  試合表示と同じ選手の絵でユニフォームを見せる欄

- godot/scripts/app/team_editor/team_editor_uniform_preview.gd.uid

  Godotの識別子

- godot/tests/team_uniform_preview_tests.gd

  見え方の表示・色の抽出・長押しの検査

- godot/tests/team_uniform_preview_tests.gd.uid

  Godotの識別子

変更したファイル

- doc/Godotチームエディタ.md

  追加した操作と残りの作業を更新

- doc/versions.md

  この版の記録

- godot/README.md

  検査の一覧を更新

- godot/scripts/app/team_editor/team_editor_field.gd

  増減ボタンの長押しに対応

- godot/scripts/app/team_editor/team_editor_uniform_grid.gd

  色の抽出を追加し、小さい画面でも区切り線が消えないように変更

- godot/scripts/app/team_editor/team_editor_uniform_panel.gd

  見え方の表示・色の抽出・色の見本を追加

- scripts/tools/godot_runner.py

  ユニフォーム表示の検査を追加

- tests/test_godot_runner.py

  検査の一覧の更新に合わせた確認

---

ver 0.7.132

評価ツール2つを共通のCLI契約に合わせる（#115）

追加したファイル

- tests/test_ai_evaluator_cli.py

  AI評価の入力誤り・dry-run・保存失敗・JSON出力の検査

- tests/test_developer_evaluator_cli.py

  リーグ評価の終了コード・dry-run・一覧・再開・JSON出力の検査

変更したファイル

- doc/versions.md

  この版の記録

- doc/クラス一覧.md

  EvaluatorInputErrorを追加

- doc/開発者CLI契約.md

  評価ツール2つの既定の動作と終了コードを追加

- doc/開発者ツール対応表.md

  評価ツール2つの対応状況を更新

- run_ai_evaluator.bat

  終了コードを呼出し元へ返し、待機を省けるように変更

- scripts/tools/ai_evaluator.py

  JSON出力・dry-run・入力検査を追加し、既存の結果を上書きしないように変更

- scripts/tools/cli_runner.py

  例外の分類を他のツールから使える入口を追加

- scripts/tools/developer_league_evaluator.py

  JSON出力・dry-run・入力検査を追加し、終了コードを契約に合わせた

---

ver 0.7.131

Godot版で、リーグ戦の日付を進め、試合の計算・順位表・日程・結果を画面で見られるようにしました（#136）

追加したファイル

- godot/scenes/app/league_progress.tscn

  リーグ進行画面

- godot/scripts/app/league_progress/league_match_batch.gd

  試合を1件ずつ計算し、進み具合・中止・失敗をまとめる

- godot/scripts/app/league_progress/league_match_batch.gd.uid

  Godotの識別子

- godot/scripts/app/league_progress/league_match_task.gd

  1試合を別スレッドで計算し、中止と終了待ちを行う

- godot/scripts/app/league_progress/league_match_task.gd.uid

  Godotの識別子

- godot/scripts/app/league_progress/league_progress_session.gd

  進行・一括計算・保存・状態の文言（Node無し）

- godot/scripts/app/league_progress/league_progress_session.gd.uid

  Godotの識別子

- godot/scripts/app/league_progress/league_progress_view.gd

  リーグ進行画面の表示と操作

- godot/scripts/app/league_progress/league_progress_view.gd.uid

  Godotの識別子

- godot/scripts/app/league_progress/league_schedule_panel.gd

  次の試合日の日程と直近の結果

- godot/scripts/app/league_progress/league_schedule_panel.gd.uid

  Godotの識別子

- godot/scripts/app/league_progress/league_standings_panel.gd

  年度を選べる順位表と入れ替え戦の結果

- godot/scripts/app/league_progress/league_standings_panel.gd.uid

  Godotの識別子

- godot/scripts/league/league_season_history.gd

  過去の年度の順位表と入れ替え戦の読み取り

- godot/scripts/league/league_season_history.gd.uid

  Godotの識別子

- godot/scripts/league/league_selection_rules.gd

  進める大会の選択（Python版と同じ規則）

- godot/scripts/league/league_selection_rules.gd.uid

  Godotの識別子

- godot/tests/league_progress_screen_tests.gd

  一時フォルダでの画面操作の検査

- godot/tests/league_progress_screen_tests.gd.uid

  Godotの識別子

変更したファイル

- doc/Godotリーグ進行.md

  進行画面の設計・操作・残件を記載

- doc/versions.md

  本版の履歴を追加

- doc/クラス一覧.md

  追加したクラスを記載

- godot/README.md

  移植の対応表を更新

- godot/scripts/app/bootstrap.gd

  進行画面への移動と、閉じる時の計算の終了待ち

- godot/scripts/app/league_start/league_start_session.gd

  選んだセーブで進行画面を開く

- godot/scripts/app/league_start/league_start_view.gd

  「リーグを進める」ボタンを追加

- godot/scripts/league/league_match_simulator.gd

  途中で止める指定と、チーム欠場時の結果を分離

- godot/scripts/league/league_season_progress.gd

  同じ回に計算した試合の結果を残す指定を追加

- scripts/tools/godot_runner.py

  進行画面の検査を追加

- tests/test_godot_runner.py

  進行画面の検査の呼び出しを確認

---

ver 0.7.130

Godot版の試合表示に、勝敗予想・試合統計・試合ログ・選手一覧を追加しました（#135）

追加したファイル

- godot/scripts/app/match_view/match_log_block.gd

  試合ログの表示（新しい順に6件）

- godot/scripts/app/match_view/match_log_block.gd.uid

  Godotの識別子

- godot/scripts/app/match_view/match_player_list.gd

  両チームの選手一覧（Lキーで開閉）

- godot/scripts/app/match_view/match_player_list.gd.uid

  Godotの識別子

- godot/scripts/app/match_view/match_prediction_panel.gd

  キックオフ前だけ出す勝敗予想の表示

- godot/scripts/app/match_view/match_prediction_panel.gd.uid

  Godotの識別子

- godot/scripts/app/match_view/match_side_panel.gd

  統計・ログ・選手一覧ボタンをまとめる右の観戦欄

- godot/scripts/app/match_view/match_side_panel.gd.uid

  Godotの識別子

- godot/scripts/app/match_view/match_stats_block.gd

  シュート数と支配率の表示

- godot/scripts/app/match_view/match_stats_block.gd.uid

  Godotの識別子

- godot/scripts/match/match_prediction_rules.gd

  期待得点・勝ち分けの確率・百分率の計算（Node無し）

- godot/scripts/match/match_prediction_rules.gd.uid

  Godotの識別子

- godot/scripts/match/match_team_forecast.gd

  予想に使うチームの強さの計算（Node無し）

- godot/scripts/match/match_team_forecast.gd.uid

  Godotの識別子

- godot/tests/match_panel_checks.gd

  観戦欄・予想・選手一覧の配置と動作の検査

- godot/tests/match_panel_checks.gd.uid

  Godotの識別子

- godot/tests/match_prediction_tests.gd

  予想と丸めをPython版の参照値と照合する検査

- godot/tests/match_prediction_tests.gd.uid

  Godotの識別子

- scripts/tools/godot_prediction_fixture.py

  予想の参照値をPython版の実装から作る道具

変更したファイル

- doc/Godot試合表示.md

  第二段の設計・操作・残件を記載

- doc/versions.md

  本版の履歴を追加

- godot/README.md

  移植の対応表を更新

- godot/scripts/app/match_view/match_frame.gd

  統計とキックオフ前の判定を追加

- godot/scripts/app/match_view/match_frame_reader.gd

  予想・ログ・選手一覧の読み取りを追加

- godot/scripts/app/match_view/match_view.gd

  新しい表示の組み込みとLキー

- godot/scripts/match/match_event_log.gd

  最後の連番と、途中からの読み取りの高速化

- godot/tests/match_view_tests.gd

  観戦欄の検査を呼び出す

- scripts/tools/CONTEXT.md

  道具の一覧を再生成

- scripts/tools/godot_runner.py

  予想の検査を追加

- tests/test_godot_runner.py

  予想の検査を追加

---

ver 0.7.129

Godot版の「リーグ戦を開始」で、セーブの一覧・新規開始・途中から再開・削除ができるようにしました（#136）

追加したファイル

- godot/scripts/app/league_start/league_start_session.gd

  セーブの一覧・新規作成・再開・2回押しの削除と状態の要約（Node無し）

- godot/scripts/app/league_start/league_start_session.gd.uid

  Godotの識別子

- godot/scripts/app/league_start/league_start_view.gd

  セーブ選択画面の表示と操作

- godot/scripts/app/league_start/league_start_view.gd.uid

  Godotの識別子

- godot/tests/league_start_screen_tests.gd

  一時フォルダでの画面操作の検査

- godot/tests/league_start_screen_tests.gd.uid

  Godotの識別子

変更したファイル

- godot/scenes/app/league_start.tscn

  移行待ちの案内からセーブ選択画面へ差し替え

- godot/scripts/app/bootstrap.gd

  画面へセッションを渡し、戻る操作をつなぐ

- godot/scripts/app/main_menu_view.gd

  「リーグ戦を開始」の説明を今の機能に合わせる

- godot/tests/run_tests.gd

  メニューから開いて戻る検査へ更新

- scripts/tools/godot_runner.py

  run_league_start_checks を追加し test へ登録

- tests/test_godot_runner.py

  新しい検査の登録を反映

- doc/Godotリーグ進行.md

  第六段（セーブを選ぶ画面）を追記

- doc/Godot移行.md

  #136 の進捗を更新

- doc/クラス一覧.md

  2クラスを追加

- godot/README.md

  移行表と画面の説明を更新

- doc/versions.md

  この変更を記録

---

ver 0.7.128

Godot版のチームエディタで、選手の配置とユニフォームを画面から編集できるようにしました（#138 第五段）

追加したファイル

- godot/scripts/app/team_editor/team_editor_formation_grid.gd
- godot/scripts/app/team_editor/team_editor_formation_grid.gd.uid
- godot/scripts/app/team_editor/team_editor_uniform_grid.gd
- godot/scripts/app/team_editor/team_editor_uniform_grid.gd.uid
- godot/scripts/app/team_editor/team_editor_uniform_panel.gd
- godot/scripts/app/team_editor/team_editor_uniform_panel.gd.uid
- godot/scripts/data/team_editor_formation_place.gd
- godot/scripts/data/team_editor_formation_place.gd.uid
- godot/scripts/data/team_uniform_edit.gd
- godot/scripts/data/team_uniform_edit.gd.uid
- godot/scripts/data/team_uniform_file.gd
- godot/scripts/data/team_uniform_file.gd.uid
- godot/tests/team_formation_screen_tests.gd
- godot/tests/team_formation_screen_tests.gd.uid
- godot/tests/team_formation_uniform_tests.gd
- godot/tests/team_formation_uniform_tests.gd.uid
- scripts/tools/godot_formation_uniform_fixture.py

変更したファイル

- doc/Godotチームエディタ.md
- doc/versions.md
- doc/クラス一覧.md
- godot/README.md
- godot/scripts/app/team_editor/team_editor_draft.gd
- godot/scripts/app/team_editor/team_editor_player_panel.gd
- godot/scripts/app/team_editor/team_editor_session.gd
- godot/scripts/app/team_editor/team_editor_view.gd
- godot/tests/team_editor_screen_tests.gd
- scripts/tools/CONTEXT.md
- scripts/tools/godot_runner.py

---

ver 0.7.127

Godot版の試合テストで、2チームの試合を3Dで観戦できるようにしました（#135 第一段）

追加したファイル

- doc/Godot試合表示.md
- godot/scenes/app/match_view.tscn
- godot/scripts/app/match_view/match_camera_follow.gd
- godot/scripts/app/match_view/match_camera_follow.gd.uid
- godot/scripts/app/match_view/match_frame.gd
- godot/scripts/app/match_view/match_frame.gd.uid
- godot/scripts/app/match_view/match_frame_player.gd
- godot/scripts/app/match_view/match_frame_player.gd.uid
- godot/scripts/app/match_view/match_frame_reader.gd
- godot/scripts/app/match_view/match_frame_reader.gd.uid
- godot/scripts/app/match_view/match_hud.gd
- godot/scripts/app/match_view/match_hud.gd.uid
- godot/scripts/app/match_view/match_meshes.gd
- godot/scripts/app/match_view/match_meshes.gd.uid
- godot/scripts/app/match_view/match_pitch_builder.gd
- godot/scripts/app/match_view/match_pitch_builder.gd.uid
- godot/scripts/app/match_view/match_pitch_space.gd
- godot/scripts/app/match_view/match_pitch_space.gd.uid
- godot/scripts/app/match_view/match_playback.gd
- godot/scripts/app/match_view/match_playback.gd.uid
- godot/scripts/app/match_view/match_player_node.gd
- godot/scripts/app/match_view/match_player_node.gd.uid
- godot/scripts/app/match_view/match_stage.gd
- godot/scripts/app/match_view/match_stage.gd.uid
- godot/scripts/app/match_view/match_team_colors.gd
- godot/scripts/app/match_view/match_team_colors.gd.uid
- godot/scripts/app/match_view/match_view.gd
- godot/scripts/app/match_view/match_view.gd.uid
- godot/scripts/app/match_view/match_view_session.gd
- godot/scripts/app/match_view/match_view_session.gd.uid
- godot/tests/match_view_tests.gd
- godot/tests/match_view_tests.gd.uid

変更したファイル

- AGENTS.md
- doc/Godot移行.md
- doc/versions.md
- doc/クラス一覧.md
- godot/README.md
- godot/scripts/app/bootstrap.gd
- godot/scripts/app/main_menu_view.gd
- godot/scripts/app/match_test_view.gd
- scripts/tools/godot_runner.py
- tests/test_godot_runner.py

---

ver 0.7.126

チームの能力値の自動調整を、画面と同じ処理でコマンドからも使えるようにしました（#116）

追加したファイル

- scripts/team/team_adjust_outcome.py
- scripts/team/team_adjust_request.py
- scripts/team/team_adjust_service.py
- scripts/tools/team_adjust.py
- tests/test_team_adjust_cli.py

変更したファイル

- doc/versions.md
- doc/クラス一覧.md
- doc/開発者CLI契約.md
- doc/開発者ツール対応表.md
- scripts/team/CONTEXT.md
- scripts/team/team_editor.py
- scripts/tools/CONTEXT.md
- tests/test_check_changed_format.py
- tests/test_cli_console_encoding.py
- godot/README.md
- godot/scripts/app/team_editor/team_editor_session.gd
- godot/tests/team_editor_session_tests.gd
- scripts/tools/check_changed_format.py
- scripts/tools/cli_parser.py
- scripts/tools/godot_stat_usage.py
- scripts/tools/league_stress_test.py
- tests/test_godot_stat_usage_cli.py
- tests/test_league_stress_test_cli.py

---

ver 0.7.125

Godot版で、リーグの1試合を描画なしで計算し、結果を記録できるようにしました（#136）

追加したファイル

- godot/scripts/league/league_match_simulator.gd
- godot/scripts/league/league_match_simulator.gd.uid
- godot/tests/league_match_simulator_tests.gd
- godot/tests/league_match_simulator_tests.gd.uid
- scripts/tools/godot_league_match_fixture.py
- tests/test_godot_league_match_fixture.py

変更したファイル

- scripts/tools/godot_runner.py
- scripts/tools/CONTEXT.md
- tests/test_godot_runner.py
- godot/README.md
- doc/Godotリーグ進行.md
- doc/Godot移行.md
- doc/versions.md

---

ver 0.7.124

開発ツール4つ（整形確認・文脈文書の生成・Godotの能力値調査・リーグ負荷試験）を共通のCLI契約に合わせました（#115）

追加したファイル

- tests/test_context_docs_cli.py
- tests/test_godot_stat_usage_cli.py
- tests/test_league_stress_test_cli.py

変更したファイル

- doc/開発者CLI契約.md
- doc/開発者ツール対応表.md
- scripts/tools/check_changed_format.py
- scripts/tools/cli_render.py
- scripts/tools/context_docs.py
- scripts/tools/godot_stat_usage.py
- scripts/tools/league_stress_test.py
- tests/test_check_changed_format.py
- tests/test_cli_console_encoding.py
- tests/test_context_docs.py
- doc/versions.md

---

ver 0.7.123

Godot版のチームエディタで、チームの一覧・新規作成・編集・修復・保存・削除を画面から行えるようにしました（#138）

追加したファイル

- doc/Godotチームエディタ.md
- godot/scripts/app/team_editor/team_editor_draft.gd
- godot/scripts/app/team_editor/team_editor_draft.gd.uid
- godot/scripts/app/team_editor/team_editor_field.gd
- godot/scripts/app/team_editor/team_editor_field.gd.uid
- godot/scripts/app/team_editor/team_editor_info_panel.gd
- godot/scripts/app/team_editor/team_editor_info_panel.gd.uid
- godot/scripts/app/team_editor/team_editor_issue_panel.gd
- godot/scripts/app/team_editor/team_editor_issue_panel.gd.uid
- godot/scripts/app/team_editor/team_editor_list_panel.gd
- godot/scripts/app/team_editor/team_editor_list_panel.gd.uid
- godot/scripts/app/team_editor/team_editor_locations.gd
- godot/scripts/app/team_editor/team_editor_locations.gd.uid
- godot/scripts/app/team_editor/team_editor_player_panel.gd
- godot/scripts/app/team_editor/team_editor_player_panel.gd.uid
- godot/scripts/app/team_editor/team_editor_session.gd
- godot/scripts/app/team_editor/team_editor_session.gd.uid
- godot/scripts/app/team_editor/team_editor_view.gd
- godot/scripts/app/team_editor/team_editor_view.gd.uid
- godot/scripts/app/team_editor/team_editor_widgets.gd
- godot/scripts/app/team_editor/team_editor_widgets.gd.uid
- godot/tests/support/failing_team_file_store.gd
- godot/tests/support/failing_team_file_store.gd.uid
- godot/tests/team_editor_screen_tests.gd
- godot/tests/team_editor_screen_tests.gd.uid
- godot/tests/team_editor_session_tests.gd
- godot/tests/team_editor_session_tests.gd.uid

変更したファイル

- AGENTS.md
- doc/Godot移行.md
- doc/クラス一覧.md
- godot/README.md
- godot/data/team_editor_contract.json
- godot/scenes/app/team_editor.tscn
- godot/scripts/app/bootstrap.gd
- godot/scripts/app/main_menu_view.gd
- godot/scripts/data/migration_paths.gd
- godot/scripts/data/team_file_store.gd
- godot/tests/run_tests.gd
- scripts/tools/godot_runner.py
- scripts/tools/godot_team_editor_contract.py
- tests/test_godot_runner.py
- doc/versions.md
- tests/test_godot_team_editor.py

---

ver 0.7.122

Godot版に、リーグと大会の編集とテンプレートの読み書きを足しました（#136）

追加したファイル

- godot/scripts/league/league_editing.gd
- godot/scripts/league/league_editing.gd.uid
- godot/scripts/league/league_template_files.gd
- godot/scripts/league/league_template_files.gd.uid
- godot/tests/run_league_editor_checks.gd
- godot/tests/run_league_editor_checks.gd.uid
- scripts/tools/godot_league_editor_fixture.py
- tests/test_godot_league_editor.py

変更したファイル

- godot/scripts/data/team_file_store.gd
- scripts/tools/godot_runner.py
- scripts/tools/CONTEXT.md
- tests/test_godot_runner.py
- doc/Godotリーグ進行.md
- doc/Godot移行.md
- doc/versions.md

---

ver 0.7.121

大きなリーグのセーブの読み書きを速くしました（#136）。

追加したファイル

- なし

変更したファイル

- godot/scripts/data/strict_json_reader.gd
- godot/scripts/data/team_file_store.gd
- godot/tests/team_payload_validation_tests.gd
- godot/tests/team_file_store_tests.gd
- doc/Godotリーグ進行.md
- godot/README.md
- doc/versions.md

---

ver 0.7.120

配布物の検査と課題資料の道具を共通のCLI契約に合わせ、固定名の一時ファイルをなくしました（#115）。

追加したファイル

- scripts/tools/cli_failure.py

  道具の失敗を、共通の結果の形にまとめる。

- tests/test_cli_console_encoding.py

  日本語を表せない文字コードでも、使い方と引数の誤りを表示できることを試験する。

- tests/test_context_pack_cli.py

  課題資料の道具のCLI契約を試験する。

- tests/test_distribution_layout_cli.py

  配布物の道具のCLI契約を試験する。

- tests/test_fixed_temp_file_writes.py

  同じ名前のファイルを上書きしないことを試験する。

変更したファイル

- scripts/tools/cli_parser.py

  使い方の表示で、表せない文字があっても落ちないようにする。

- scripts/tools/cli_render.py

  表せない文字の置き換えを1つの関数にまとめ、元の文字が分かる形で出す。

- scripts/tools/cli_runner.py

  失敗のまとめ方を共通の処理に合わせる。

- scripts/tools/context_pack.py

  課題資料の作成を共通のCLI契約に合わせる。

- scripts/tools/distribution_layout.py

  配布物の配置と検査を共通のCLI契約に合わせる。

- scripts/tools/godot_team_oracle_repository.py

  固定名の一時ファイルを使わずに書き込む。

- scripts/tools/league_evaluation_report.py

  固定名の一時ファイルを使わずに書き込む。

- scripts/tools/CONTEXT.md

  自動生成の一覧を更新する。

- doc/クラス一覧.md

  新しいクラスを加える。

- doc/開発者CLI契約.md

  契約に合わせた道具と、文字の置き換え方を書く。

- doc/開発者ツール対応表.md

  契約に合わせた道具の状態を更新する。

---

ver 0.7.119

チームエディタの新しいチームのひな形、選手の追加、壊れたデータの修復をGodotへ移植しました（#138の第三段）。

追加したファイル

- scripts/team/team_editor_data.py

  修復結果に現行の尺度情報を付け、辞書でない入力も保存後に能力値が再換算されないようにしました。

- godot/scripts/data/team_editor_template.gd

  新しいチームのひな形（初期・ランダム・目標値）の作成と、選手の追加を行う。

- godot/scripts/data/team_editor_repair.gd

  壊れたチームのデータを、使える値へ直す。

- godot/scripts/data/team_editor_profile.gd

  能力の生成に使う配分を計算する。

- godot/scripts/data/ の上記3ファイルの .uid

  Godotが使うスクリプトの識別子。

- godot/tests/run_team_repair_checks.gd（.uidを含む）

  ひな形・追加・修復の結果と乱数の順番を、Pythonの結果と照合する。

- scripts/tools/godot_team_repair_fixture.py

  照合用のデータを合成データから作る。

- tests/test_godot_team_repair.py

  照合用データの作成を試験する。

変更したファイル

- godot/scripts/core/python_random_stream.gd

  Pythonと同じ整数の乱数を外から使えるようにする。

- godot/scripts/data/team_editor_normalizer.gd

  能力の尺度の情報を外から使えるようにする。

- godot/scripts/data/team_editor_number.gd

  Pythonと同じ丸め方を加える。

- godot/scripts/data/team_editor_validator.gd

  修復から検証の処理を使えるようにする。

- godot/data/team_editor_contract.json

  ひな形と修復に使う値を加える。

- scripts/tools/godot_team_editor_contract.py

  ひな形と修復に使う値を書き出す。

- scripts/tools/godot_runner.py

  チーム系の検査へ、ひな形と修復の検査を加える。

- scripts/tools/CONTEXT.md

  自動生成の一覧へ新しい道具を加える。

- tests/test_godot_runner.py

  検査の段が10段になったことに合わせる。

- doc/Godot移行.md

  ひな形と修復の範囲、照合の方法、既知の差を書く。

- doc/クラス一覧.md

  新しいクラスを加える。

- godot/README.md

  移植の対応表へ、ひな形と修復を加える。

---

ver 0.7.118

リーグのセーブの読込み・保存・移行・一覧・削除を Godot へ移しました（#136）。

追加したファイル

- godot/scripts/league/league_save_format.gd

  セーブの形式版の判定・検証と、旧形式からの移行を行う。

- godot/scripts/league/league_save_codec.gd

  セーブの辞書とリーグ進行の状態を相互に変換する。

- godot/scripts/league/league_save_files.gd

  枠名の整形、置き場の範囲の検査、読込み、上書きしない複製を行う。

- godot/scripts/league/league_save_diagnostics.gd

  セーブの一覧に出す情報と、読み込めない理由をまとめる。

- godot/scripts/league/league_save_store.gd

  セーブの一覧・読込み・保存・新規作成・削除を行う。

- godot/scripts/league/league_team_snapshot.gd

  チームの選択肢と、セーブ内のスナップショットを相互に変換する。

- godot/scripts/league/league_team_refresh.gd

  読み込んだ状態へチームの選択肢を結び付け、所属と日程を整える。

- godot/scripts/league/ の上記7ファイルの .uid

  Godotが使うスクリプトの識別子。

- godot/tests/run_league_save_checks.gd（.uidを含む）

  Pythonの結果と照合し、壊れたセーブを上書きしないことなどを確かめる。

- scripts/tools/godot_league_save_fixture.py

  照合用のデータを隔離した場所に作り、Godotの保存をPythonで読み返す。

- tests/test_godot_league_saves.py

  照合用データの作成と読み返しを試験する。

変更したファイル

- godot/scripts/league/league_season_state.gd

  テンプレート、枠名、スナップショット、未知のキーを保持する。

- scripts/tools/godot_runner.py

  チーム系の検査の最後に、リーグのセーブの検査を加える。

- scripts/tools/CONTEXT.md

  自動生成の一覧へ新しい道具を加える。

- tests/test_godot_runner.py

  検査の段が9つになったことに合わせる。

- godot/README.md

  リーグのセーブの検査を説明へ加える。

- doc/Godotリーグ進行.md

  セーブの形式、守る条件、Pythonとの違いを加える。

- doc/Godot移行.md

  #136 の進み具合を更新する。

- doc/クラス一覧.md

  新しいクラスを加える。

- doc/versions.md

  ver 0.7.118 の記録を加える。

---

ver 0.7.117

セーブ、テンプレート、チーム、ユニフォーム、画面設定の保存を、固定名の一時ファイルを使わない安全な置き換えにそろえました。

追加したファイル

- scripts/core/atomic_file.py

  未使用の名前の一時ファイルへ書いてから、保存先を置き換える。

- tests/test_atomic_file.py

  同名の一時ファイルを壊さないこと、置き換えの失敗で元の内容が残ることを確かめる。

変更したファイル

- scripts/league/league_manager.py

  リーグのセーブを共通の置き換え処理で保存する。

- scripts/league/league_templates.py

  リーグテンプレートを共通の置き換え処理で保存する。

- scripts/team/team_editor_data.py

  チームファイルと、旧IDを参照するファイルを共通の置き換え処理で保存する。

- scripts/team/uniform_data.py

  ユニフォームを共通の置き換え処理で書き出す。

- scripts/tools/cli_atomic_write.py

  書込みの本体を共通の処理へ移し、道具用の薄い入口にする。

- godot/scripts/data/ui_preferences_repository.gd

  画面設定を、未使用の一時名から置き換えて保存する。

- godot/scripts/data/team_file_store.gd

  保存先を置いたまま複製してから置き換え、保存中に終了しても元のファイルが無くならないようにする。

- godot/tests/team_file_store_tests.gd

  複製・置き換え・戻しの失敗で、元の内容が残ることを確かめる。

- godot/README.md

  チームファイルの検査数を直す。

- godot/tests/run_tests.gd

  画面設定の保存が、同名の一時ファイルを壊さないことを確かめる。

- doc/Godot移行.md

  Pythonの一時名の説明を今の動作に直す。

- scripts/core/CONTEXT.md

  追加したファイルを一覧へ載せる。

---

ver 0.7.116

チームファイルの保存、改名、移動、削除、一覧をGodotへ移植しました（#138の第二段）。

追加したファイル

- godot/scripts/data/team_file_store.gd（.uidを含む）

  チームファイルを保存、改名、移動、削除し、一覧を作る。

- godot/scripts/data/team_identity.gd（.uidを含む）

  チームの永続IDと、旧パスIDの別名を扱う。

- godot/scripts/data/team_reference_updater.gd（.uidを含む）

  改名や移動の後に、旧IDを新IDへ置き換える。

- godot/tests/team_file_store_tests.gd（.uidを含む）

  ファイル操作の結果と安全の条件をPythonと照合する。

- scripts/tools/godot_team_file_fixture.py

  Pythonの実処理から、照合に使う参照値を作る。

- tests/test_godot_team_files.py

  参照値の内容と、元のデータを変えないことを確かめる。

変更したファイル

- scripts/tools/godot_runner.py

  チームファイル操作の検査を加える。

- scripts/tools/CONTEXT.md

  ツールの一覧を作り直す。

- tests/test_godot_runner.py

  検査の実行順にチームファイル操作を加える。

- doc/Godot移行.md

  第二段の範囲、安全の条件、Pythonとの既知の差を書く。

- doc/クラス一覧.md

  追加した3クラスを載せる。

- godot/README.md

  移行の対応表へ第二段を加える。

---

ver 0.7.115

チームを生成・再配置する3つの開発ツールを、共通のCLI契約に合わせました（#115）。

追加したファイル

- tests/test_developer_cli_write_tools.py

  チーム生成と再配置の計画表示、衝突、途中失敗からの復旧を確かめる。

変更したファイル

- scripts/tools/generate_k_league_teams.py

  書く前に全件の衝突を検査し、結果を共通の形で返す。計画表示では既存ファイルを警告で知らせる。

- scripts/tools/generate_original_league_teams.py

  --dry-run、--json、出力先の指定に対応する。--helpで生成が動く不具合を直す。

- scripts/tools/reseed_k_league_teams.py

  途中で失敗した時に元へ戻し、戻せない対象が残れば終了コード4で知らせる。

- scripts/tools/cli_parser.py

  --overwriteの説明をツールごとに変えられるようにする。

- scripts/tools/cli_progress.py

  バックアップの場所など、結果へ足す補足を持てるようにする。書込みの直後に中断しても、変更した対象を記録する。

- scripts/tools/cli_runner.py

  失敗した時も補足を結果に残す。出力先が安全と確かめる前に失敗したら、既存ファイルへ結果を書かない。

- scripts/tools/migrate_stat_scale.py、scripts/tools/migrate_team_ids.py、scripts/tools/migrate_team_metadata.py

  結果の出力先が移行の対象と重なる時は、変更の前に断る。

- scripts/tools/__init__.py

  pygameの起動文が標準出力のJSONに混ざらないようにする。

- scripts/tools/CONTEXT.md

  ツールの一覧を作り直す。

- doc/開発者CLI契約.md

  生成と再配置の終了コード、上書き、復旧の扱いを書く。

- doc/開発者ツール対応表.md

  3つのツールを契約へ対応済みに変える。

- doc/クラス一覧.md

  出力先の衝突を表す例外クラスを載せる。

- tests/test_godot_league_season.py

  同点でPKになった入替戦だけで、両方の結果を確かめる。

---

ver 0.7.114

トーナメント、入替戦、日付の進行、結果の記録、年度の切替をGodotへ移植しました（#136の第二段）。

追加したファイル

- godot/scripts/league/league_season_state.gd（.uidを含む）

  リーグの進行状態を1か所で持つ。

- godot/scripts/league/league_tournament_rules.gd（.uidを含む）

  参加チーム、組み合わせ、次の回戦、PK戦の結果を決める。

- godot/scripts/league/league_promotion_rules.gd（.uidを含む）

  入替戦を作り、結果に応じて所属リーグを入れ替える。

- godot/scripts/league/league_season_progress.gd（.uidを含む）

  日付を進め、試合結果を記録し、年度を切り替える。

- godot/tests/league_season_tests.gd（.uidを含む）

  Pythonの結果と2620検査で照合する。

- scripts/tools/godot_league_season_fixture.py

  Pythonの実処理から24シナリオの照合データを作る。

- tests/test_godot_league_season.py

  照合データの内容と、元データを変えないことを確かめる。

変更したファイル

- scripts/tools/godot_runner.py

  リーグ進行の検査を登録。

- tests/test_godot_runner.py

  検査の登録数を更新。

- scripts/tools/CONTEXT.md

  照合データの生成器を反映。

- doc/Godotリーグ進行.md

  第二段の設計とPythonとの差を追記。

- doc/Godot移行.md

  #136の進捗を更新。

- doc/クラス一覧.md

  追加した4クラスを記載。

- godot/README.md

  リーグ進行の移植状況を更新。

---

ver 0.7.113

実行中のPythonの版と証明書の状態を、読み取りだけで調べるツールを追加しました（#153）。

追加したファイル

- scripts/tools/python_trust_check.py

  CPython・pip・certifiの版と、除去済みルート証明書の有無を調べ、JSONと終了コードで返す。

- tests/test_python_trust_check.py

  合格・版不足・未対応の系列・壊れた証明書・引数誤りの判定を確かめる。

- doc/Python証明書対応.md

  使い方、結果の見方、検査の範囲、起動時に強制しない理由を説明する。

変更したファイル

- doc/クラス一覧.md

  PythonTrustCheckを追加。

- doc/開発者ツール対応表.md

  証明書の確認ツールを追加。

- scripts/tools/CONTEXT.md

  ツールの追加を反映。

---

ver 0.7.112

リーグの日程と順位表の計算をGodotへ移植し、Pythonの結果と照合するようにしました（#136の第一段）。

追加したファイル

- godot/scripts/league/league_schedule_rules.gd

  総当り・節日・複数所属の日程衝突・入替戦日を計算する

- godot/scripts/league/league_standings_rules.gd

  消化済みの試合から順位表を計算する

- godot/tests/league_schedule_tests.gd / scripts/tools/godot_league_schedule_fixture.py

  Pythonの参照結果を作り、Godotの計算と307検査で照合する

- tests/test_godot_league_schedule.py

  参照データの生成が決定的で、実クラスと一致することを確かめる

- doc/Godotリーグ進行.md

  リーグ進行の移植範囲と未移植の項目をまとめた設計書

変更したファイル

- scripts/tools/godot_runner.py / tests/test_godot_runner.py

  Godotの検査の流れへリーグ日程の照合を追加した

- godot/README.md / doc/Godot移行.md / doc/クラス一覧.md

  対応表・進捗・クラス一覧へリーグ日程と順位表を追加した

---

ver 0.7.111

「不動の体幹」を試合の接触処理へつなぎ、全40スキルが照合用の条件で実際に発動することを検査するようにしました（#133・#134）。

追加したファイル

- tests/test_godot_skill_coverage.py

  全スキルが、表の定義以外の試合処理から参照されていることを確認する

変更したファイル

- godot/scripts/match/player_contact_system.gd / match_tick_schedule.gd

  弾き飛ばしに「不動の体幹」で耐える判定を、通常の試合で使うようにした

- scripts/tools/godot_contact_fixture.py / godot/tests/player_contact_tests.gd

  耐える判定の発動・失敗と、奪取後の反撃の照合条件を追加

- scripts/tools/godot_movement_fixture.py

  「スイーパーキーパー」が発動する条件と、危険になって戻る条件を追加

- tests/test_godot_fixtures.py

  全スキルの実発動を確認し、同じfixtureを一度だけ作って使い回すようにした

- doc/Godot移行.md / godot/README.md

  スキル効果の照合範囲を追加し、未移植と書かれた古い説明を修正

---

ver 0.7.110

チーム編集の正規化・検証・フォーメーション割当・ファイル名の安全化を、画面に依存しない処理としてGodotへ移植しました（#138の第一段）。

追加したファイル

- godot/scripts/data/team_editor_contract.gd

  導出済みの編集項目と配置表を読む

- godot/scripts/data/team_editor_normalizer.gd / team_editor_number.gd

  編集用のチームデータと数値入力を、Pythonと同じ規則で整える

- godot/scripts/data/team_editor_validator.gd / team_editor_issue.gd

  保存前のチームデータを検証し、問題の場所と説明を返す

- godot/scripts/data/team_editor_formation.gd

  フォーメーションの配置と役割を選手へ割り当てる

- godot/scripts/data/team_editor_filename.gd

  チーム名とフォルダ名を安全な名前へ直す

- godot/data/team_editor_contract.json

  Pythonの定義から導出した編集項目と配置表

- scripts/tools/godot_team_editor_contract.py

  編集項目と配置表の導出と、古くなっていないかの検査

- scripts/tools/godot_team_editor_fixture.py

  Pythonの編集結果と、再現できない表記の差を検査用に書き出す

- godot/tests/team_editor_tests.gd / tests/test_godot_team_editor.py

  実GodotとPythonの両側で編集処理を検査する

変更したファイル

- godot/scripts/core/stat_scale.gd

  数値の範囲と換算を、編集処理と共用できる関数に分けた

- godot/scripts/data/uniform_decoder.gd

  色の形式の確認を、文字列全体との一致に変更した

- scripts/tools/godot_runner.py / tests/test_godot_runner.py

  チーム検査に編集処理の検査を追加

- godot/README.md / doc/Godot移行.md

  対応表、進捗、既知の差、未移植の範囲を追加

- doc/クラス一覧.md / doc/開発者ツール対応表.md / scripts/tools/CONTEXT.md

  追加したクラスとツールを反映

---

ver 0.7.109

変更したPythonファイルだけを、固定した版のRuffで整形確認する仕組みを、CIと手元の両方に加えました。

追加したファイル

- ruff.toml

  整形の設定。行長127・Python 3.10・対象外フォルダと、Ruffの版を固定する

- scripts/tools/check_changed_format.py

  基準との分岐点から変更されたPythonを選び、新規ファイルと整形済みだったファイルだけを必須で確認する。もともと未整形のファイルは件数と名前を表示して通す

- tests/test_check_changed_format.py

  追加・変更・改名・削除・不正な基準・共通の祖先なし・Ruffの失敗と、基準側だけが先に進んだ場合を使い捨てリポジトリで確認する

- doc/Python整形.md

  整形の方針、操作、判定の規則、終了コードを説明する

変更したファイル

- .github/workflows/python-app.yml

  全履歴を取得し、変更されたPythonの整形確認を追加

- requirements-dev.txt

  開発用にruff 0.16.8を追加

- AGENTS.md

  整形手順へのリンクを追加

- docs/ENGINEERING.md

  整形の確認コマンドを実在するものに更新

- CONTEXT.md

  追加したツールを反映して再生成

---

ver 0.7.108

テストが利用者の実セーブ・設定を読み書きしないよう、保存先を一時フォルダへ向けました。

追加したファイル

- tests/conftest.py

  全テストに自動適用し、リーグ・チーム編集の保存先定数と設定の既定保存先を一時フォルダへ向ける

- tests/test_save_isolation.py

  実際の Game() でセーブ・設定を操作しても、リポジトリ直下の状態JSONと league_save/・user_data/ が変わらないことを確認する

変更したファイル

- docs/ENGINEERING.md

  テストの保存先隔離の仕組みと、新しい保存先を追加する時の手順を1段落追記

---

ver 0.7.107

試合の再現性確認CLIの保存入力・レポート保存を回収し、新規保存の途中失敗で部分ファイルを残さないようにしました。

追加したファイル

- scripts/tools/match_repro_files.py

  新規JSONを同じフォルダの一時ファイルへ全文書き、os.link で宛先へ排他的に付ける。既存先は上書きせず、途中失敗の一時ファイルは消す

- tests/test_match_repro_cli.py、tests/test_match_repro_files.py

  保存順・不一致レポート・既存ファイル保護・BOM入力の再読込と、新規保存の部分ファイル防止を確認

変更したファイル

- scripts/tools/match_repro_check.py

  `--save-input` と `--save-report` を match_repro_files.write_new_json で保存するように変更

- scripts/tools/match_repro_input.py

  判断倍率の巨大整数を OverflowError にせず入力エラーとして拒否し、先発の各要素が辞書かを検査

- tests/test_match_repro_input.py

  先発の位置付き拒否、巨大整数の拒否、倍率境界の型保持の試験を追加

- doc/開発者ツール対応表.md、scripts/tools/CONTEXT.md

  保存の方針と生成文書を更新

---

ver 0.7.106

スキルの発動基盤（#132）の検査を、却下理由・確率・旧名称まで広げました。スキルの数値や効果本体は変えていません。

追加したファイル

- なし

変更したファイル

- godot/tests/skill_tests.gd

  却下理由7種の検査、知性・状況・実行の確率18組と重み付き確率の照合、旧名称の別名表の照合、知性による判断差と強力なスキルの低確率の検査を追加

- scripts/tools/godot_skill_fixture.py

  却下理由の決定的なケースと、理由ごとの対照ケース（同じ種・同じ状況で妨げている条件だけを外したもの）、確率の参照、旧名称の別名表を追加。却下ケースが発動した時、または対照ケースが発動しなかった時は理由名つきで生成を失敗させる

- tests/test_godot_fixtures.py

  却下理由の網羅、却下の結果、対照ケースの発動、確率・別名の参照の形を検査するテストを追加

- doc/Godot移行.md、godot/README.md

  #132の進捗と完了判定（条件→証拠のテスト名）を記録し、検査数を更新

---

ver 0.7.105

開発者CLIの共通出力・終了コード・dry-run契約を定め、移行ツール3つに適用しました。

追加したファイル

- doc/開発者CLI契約.md

  共通引数、JSON項目、終了コード、残りの適用対象を記載

- scripts/tools/cli_exit_code.py、cli_issue.py、cli_progress.py、cli_result.py、cli_parser.py、cli_render.py、cli_runner.py、cli_atomic_write.py

  共通の出力モデルと実行処理。cli_atomic_write.py は同じフォルダの一時ファイルへ書いてから置き換える原子的な書込み

- tests/test_developer_cli_contract.py

  実CLIと同一プロセスの契約テスト

変更したファイル

- scripts/tools/migrate_stat_scale.py、migrate_team_metadata.py、migrate_team_ids.py、cli_runner.py

  `--json`、`--dry-run`、`--output` に対応し、失敗を分類。書込みは原子的な置換に変更し、途中失敗で元の内容を残すようにした

- doc/開発者ツール対応表.md、doc/クラス一覧.md、AGENTS.md、scripts/tools/CONTEXT.md

  契約の適用に合わせて更新

---

ver 0.7.104

PR #102で失われた回帰テストを main のAPIに合わせて回収し、seed・AI評価・チューナーの確認を強めました。

追加したファイル

- tests/test_ai_evaluator_job.py
- tests/test_team_tuner_seed_contract.py

変更したファイル

- tests/test_match_seed_contract.py
- tests/test_league_simulation_session.py
- tests/test_match_event_history.py
- doc/versions.md

---

ver 0.7.103

Godot移行（#131）: 監督の決定が次の再開で適用されSnapshotへ出ること、交代の制約、知性による判断差を回帰検査で確認できるようにしました

追加したファイル

- なし

変更したファイル

- godot/tests/manager_ai_tests.gd

  知性による判断のぶれ、決定から適用・Snapshot・イベントまで、交代3回の上限と人数・GK枠の検査を追加

- godot/scripts/match/substitution_system.gd

  待ちの書込みが未移行という古い説明を修正

- doc/Godot移行.md / doc/クラス一覧.md / AGENTS.md / godot/README.md / doc/versions.md

  #131の完了判定・クラス・作業地図・対応表・変更履歴を更新

---

ver 0.7.102

Godot移行（#130）: 知性による判断差と密集抑制を、Python参照と照合する指標と回帰検査で確認できるようにしました

追加したファイル

- scripts/tools/godot_intelligence_fixture.py

  判断の正解数・危険罰則・混雑と押し離しの参照値をPython実装から生成

- godot/tests/intelligence_tests.gd

  参照値との一致と、知性・人数に対する方向性を実Godotで検査

変更したファイル

- scripts/tools/godot_runner.py

  上記の検査を全件検査に追加

- doc/Godot移行.md / doc/クラス一覧.md / scripts/tools/CONTEXT.md / godot/README.md / doc/versions.md

  #130の指標・クラス・作業地図・変更履歴を更新

---

ver 0.7.101

Python版の試合画面で芝と観客席に奥行きを加え、得点と試合情報を読みやすくしました。

追加したファイル

- なし

変更したファイル

- scripts/app/rendering.py

  芝の陰影とスタンドの照明を調整し、看板の装飾を抑えました。

- scripts/app/match_hud_view.py

  時計・得点・試合速度を上部にまとめ、右側の統計と操作欄を整理しました。

---

ver 0.7.100

Godot移行（#129）: 再開準備中はその試合の時計だけ止まり、別会場の時計は進むことを実Godotで検査します

追加したファイル

- なし

変更したファイル

- godot/tests/boundary_restart_tests.gd

  同じ入力の核を二つ作り、片方だけをスローインの準備へ入れて同じ回数STEPし、準備中の会場は試合時計が止まり演算経過は進むこと、別会場は準備中でなく試合時計が進むことを確認する`_check_independent_venues`を追加

- doc/Godot移行.md / godot/README.md / doc/versions.md

  #129の進捗と移行表に検査を追記

---

ver 0.7.99

Godot移行（#130）: 全能力値がGodotの試合演算で参照されているかの対応表と回帰検査を追加しました

追加したファイル

- scripts/tools/godot_stat_usage.py

  チーム契約の全能力キーを主キー・行動傾向・旧キーに分け、Godot/Pythonの参照ファイルの対応表を生成・検査（--write / --check）

- tests/test_godot_stat_usage.py

  Godotで未参照の主キーが0件であること、旧キーの分類、表と生成結果の一致、合成入力での未参照検出を検査

- doc/Godot能力値対応表.md

  ツールが生成する能力キーと参照ファイルの対応表

変更したファイル

- doc/Godot移行.md / godot/README.md

  #130の進捗と移行表へ対応表を記載

- doc/クラス一覧.md / scripts/tools/CONTEXT.md

  StatRowの登録と、生成物の再生成

検証

- pytest tests/test_godot_stat_usage.py tests/test_godot_team_contract.py: 12件通過。godot_stat_usage --check: PASS（Godotで未参照の主キー0件）
- 静的解析一式（run_all）: 本変更に起因する失敗なし（upd-commanderはこのクラウド環境に開発用依存が無いため未実行）

補足

- 参照の有無を確かめる静的な検査です。作用の強さの一致は関数ごとの照合（各*_tests.gd）に任せます

ver 0.7.98

Godot移行（#130）: 既定の刻み表を登録したGodotの試合演算核で、キックオフから試合終了まで通しで進む実行スモークを追加しました

追加したファイル

- godot/tests/match_full_run_tests.gd

  公開チーム2つで既定の刻み表を登録し、FULLTIMEまで拒否なく進むこと・時計・イベント・得点・同一seedの決定性を検査

変更したファイル

- scripts/tools/godot_runner.py

  run_full_run_checksを追加し、godot_runner testの刻み表の検査の直後に実行。通し試合2回（約60秒）が既定の--timeout 60で切れないよう、上限秒の下限を240秒にしました

- tests/test_godot_runner.py

  run_full_run_checksのコマンドとマーカー、全検査の実行順への組込みを検査

- doc/Godot移行.md / godot/README.md

  通し試合スモークの記載と、配線済みになった旧「未配線」記述の注記

検証

- 単体: KADOCALCIO_MATCH_FULL_RUN_TESTS 11件通過・失敗0（12,016刻み、2-1、イベント67件、2試合で約60秒）、KADOCALCIO_MATCH_TICK_SCHEDULE_TESTS 51件・失敗0
- pytest tests/test_godot_runner.py は追加分を含め15件通過。残り14件の失敗はmainでも同じ既存の失敗（このクラウド環境のPython 3.13でのpatch解決）

補足

- 試合全体のPython照合ではありません。試合内容の分布の比較は#142（90試合の実測）と#143で行います

ver 0.7.97

Godot移行（#128）: 予約キックの解放（update_pending_kick）をPendingKickApplySystem.updateへ配線し、未配線を0件にしました

変更したファイル

- godot/scripts/match/match_tick_schedule.gd

  update_pending_kickを移植済みのPendingKickApplySystem.updateへ配線（decisions段階、Pythonの順どおり）。未配線の一覧は空になりました

- godot/tests/match_tick_schedule_tests.gd

  既定の登録が成功することと未配線が0件であることを検査し、update_pending_kickだけ未配線にした場合の拒否と名前、配線先（PendingKickApplySystem.update・decisions段階）を検査

検証

- 単体: KADOCALCIO_MATCH_TICK_SCHEDULE_TESTS 51件、KADOCALCIO_LOOSE_BALL_TESTS 1,433,451件、KADOCALCIO_PENDING_KICK_TESTS 14,029件、いずれも失敗0
- Godot全体のテストは終了コード0、ERROR・FAILなし
- pytest tests/test_godot_runner.py は21件通過

補足

- 全ての処理が配線されたため、既定の一覧は登録を通るようになりました。試合全体のPython照合は、試合の入口を切り替える#143までは行いません

ver 0.7.96

Godot移行（#131）: 監督AI（見直し間隔・戦術の目標と選択・交代の評価・待ちの書込み）を移植し、update_manager_aiをplayers段階へ配線

追加したファイル

- godot/scripts/match/manager_profile.gd

  監督の名前と三能力を持つManagerProfile（Pythonのstr.strip()と同じ空白判定）

- godot/scripts/match/manager_decision_rules.gd

  見直し間隔・戦術の目標・戦術の選択・交代の疲労しきい値の式

- godot/scripts/match/manager_ai_system.gd

  update_manager_ai・review_manager_team・role_rating・bench_role_ratingの移植

- godot/tests/manager_ai_tests.gd

  判断式の単体と監督AI全体を誤差1e-9で照合する検査

- scripts/tools/godot_manager_fixture.py

  実Pythonエンジンで監督AIを多数の条件から動かし参照値を作るfixture

変更したファイル

- godot/scripts/match/match_tick_schedule.gd

  update_manager_aiをManagerAiSystem.updateへ配線（未配線は予約キックの解放のみ）

- godot/tests/match_tick_schedule_tests.gd

  未配線の一覧と配線先の検査を更新

- scripts/tools/godot_runner.py

  run_manager_ai_checksを追加し検査の末尾へ登録

- tests/test_godot_runner.py

  検査の一覧へrun_manager_ai_checksを追加

- tests/test_godot_fixtures.py

  監督AIのfixtureの検査を追加

- doc/Godot移行.md

  #131の進捗を追加

- godot/README.md

  対応表へ監督AIを追加

- scripts/tools/CONTEXT.md

  再生成

---

ver 0.7.95

Godot移行（#130）: 移動系（保持停滞・動的状態・縦移動・選手の移動・攻守のオフボール判断）を移植してplayers段階へ配線

Godot移行（#130の付随）: 会場役割（venue_role）をPythonと一致させました。試合開始時に会場区分から両チームの役割を決め、全選手へ写し、交代で入る選手はチームの値を引き継ぎます。

追加したファイル

- godot/scripts/match/dynamic_state_system.gd

  保持停滞・縦運動・動的状態（個人戦術・気分・警戒度）のDynamicStateSystem

- godot/scripts/match/movement_system.gd

  選手の移動（update_player_movement）と共有キャッシュのMovementSystem

- godot/scripts/match/off_ball_system.gd

  攻撃側のオフボール判断（判断キャッシュ・サポート順位・ラン選択）のOffBallSystem

- godot/scripts/match/defensive_action_system.gd

  守備行動とパスカットの狙いのDefensiveActionSystem

- godot/scripts/match/dynamic_state_system.gd.uid

  Godotのスクリプト識別子

- godot/scripts/match/movement_system.gd.uid

  Godotのスクリプト識別子

- godot/scripts/match/off_ball_system.gd.uid

  Godotのスクリプト識別子

- godot/scripts/match/defensive_action_system.gd.uid

  Godotのスクリプト識別子

- godot/tests/movement_tests.gd

  移動系をPython参照と照合する検査

- godot/tests/movement_tests.gd.uid

  Godotのスクリプト識別子

- scripts/tools/godot_movement_fixture.py

  移動系の参照値を実Pythonエンジンで作る生成器

変更したファイル

- godot/scripts/match/match_state.gd

  カテナチオ再発動待ち・動的状態の残り秒・保持の基準・共有キャッシュの欄を追加

- godot/scripts/match/player_state.gd

  攻撃性・徘徊の目標・判断キャッシュの欄を追加

- godot/scripts/match/match_tick_schedule.gd

  保持停滞・動的状態・縦移動・移動をplayers段階へ配線し、カテナチオ再発動待ちを減算

- godot/scripts/match/substitution_system.gd

  交代で共有キャッシュを空にする

- godot/scripts/match/set_piece_system.gd

  陣形位置を共有キャッシュ経由にする

- godot/scripts/match/throw_in_system.gd

  陣形位置を共有キャッシュ経由にする

- godot/tests/match_tick_schedule_tests.gd

  移動系の配線とmanager_aiの未配線を検査

- scripts/tools/godot_runner.py

  移動系の検査を実行対象へ追加

- tests/test_godot_runner.py

  移動系の検査の実行を確認

- tests/test_godot_fixtures.py

  移動系fixtureの生成器の分岐を確認

- godot/README.md

  移動系の対応表を追加

- doc/Godot移行.md

  #130の進捗を追加

- doc/versions.md

  0.7.95を追加（会場役割の一致を含む）

- scripts/tools/CONTEXT.md

  生成器の追加を反映して再生成

---

ver 0.7.94

Godot移行（#128）: ルーズボール更新（update_loose_ball）の毎刻み配線を追加

追加したファイル

- godot/scripts/match/loose_ball_system.gd

  接触の解決器を接続したボール更新と境界の再開変換をまとめ、毎刻みの段階から呼べるようにしたLooseBallSystem

- godot/scripts/match/loose_ball_system.gd.uid

  Godotのスクリプト識別子

- godot/tests/loose_ball_tests.gd

  update_loose_ball全体の結果をPython参照と刻みごとに照合するテスト

- godot/tests/loose_ball_tests.gd.uid

  Godotのスクリプト識別子

- scripts/tools/godot_loose_ball_fixture.py

  飛行・場外・得点・セーブ・接触の多数の条件でPythonのupdate_loose_ballを動かす参照値の生成器

変更したファイル

- godot/scripts/match/match_tick_schedule.gd

  update_loose_ballを未配線から配線済みへ変更

- godot/tests/match_tick_schedule_tests.gd

  未配線の一覧からupdate_loose_ballを外す

- scripts/tools/godot_runner.py

  run_loose_ball_checksを追加し、実行する検査の一覧へ登録

- tests/test_godot_fixtures.py

  ルーズボール参照値生成器の全条件・全結果を確認するテストを追加

- tests/test_godot_runner.py

  executeの検査一覧へrun_loose_ball_checksを加える

- scripts/tools/CONTEXT.md

  生成器の一覧を再生成

- godot/README.md

  update_loose_ballの対応表を更新

- doc/Godot移行.md

  #128のルーズボール配線の進捗を追記

- doc/versions.md

  ver 0.7.94を追記

---

ver 0.7.93

Godot移行（#128・#129）: 予約キックの適用とオフサイドのフリーキック開始を追加

追加したファイル

- godot/scripts/match/pending_kick_apply_system.gd

  接触時点に達した予約を、パス・オフサイド再開・GKパント・シュート・クリアへ振り分けるPendingKickApplySystem

- godot/tests/pending_kick_apply_tests.gd

  適用の結果をPython参照と照合するテスト

- scripts/tools/godot_pending_kick_fixture.py

  Python実エンジンで予約キックの各分岐を動かして参照値を作る

変更したファイル

- scripts/tools/godot_runner.py

  run_pending_kick_checksを追加し、testの検査列へ登録

- tests/test_godot_runner.py

  新しい検査の登録と実行のテストを追加

- godot/README.md

  対応表へ予約キックの適用を追記

- doc/Godot移行.md

  #128の進捗と配線の未了の記述を更新

- doc/versions.md

  ver 0.7.93を追記

---

ver 0.7.92

Godot移行（#128の配線）: Pythonのupdate_stepの順で、移植済みの処理をカーネルの段階へ登録する仕組みを追加

追加したファイル

- godot/scripts/match/match_tick_schedule.gd

  update_stepの順の処理一覧と、未配線の列挙・全て揃うまで登録を拒否する登録処理、時計系タイマーの減算

- godot/tests/match_tick_schedule_tests.gd

  呼出し順（プローブ）と未配線の拒否の検査。試合全体のPython照合ではありません

変更したファイル

- scripts/tools/godot_runner.py

  run_tick_schedule_checksを追加し、testの検査列へ登録

- tests/test_godot_runner.py

  新しい検査の登録と実行のテストを追加

- godot/README.md

  対応表へ配線の状態を追記

- doc/Godot移行.md

  #128の進捗へ配線の状態を追記

- doc/versions.md

  ver 0.7.92を追記

---

ver 0.7.91

Godot移行（#128の第八段）: 保持者の判断（update_owner_decision）とキャリーのスキル選択（choose_owner_carry_skill）を移植し、Python参照と照合

追加したファイル

- godot/scripts/match/owner_decision_system.gd

  update_owner_decisionの移植（ボールの追従・GKの配球・コーナーのクリア・スキルシュート・シュート/パス/ドリブルの効用選択）

- godot/scripts/match/carry_skill_rules.gd

  choose_owner_carry_skill・open_space_target・shot_lane_quality・enforce_goal_line_cutback・can_consider_skillの移植

- godot/tests/owner_decision_tests.gd

  1,584条件をPython参照と照合（全選手・ボール・予約キック・集計・イベント・乱数の次の値）

- scripts/tools/godot_owner_decision_fixture.py

  Pythonの実エンジンから保持者の判断・キャリー選択・切り返しの参照fixtureを生成（型ごとに偏らせ、全分岐を通す）

変更したファイル

- godot/scripts/match/match_state.gd

  possession_stagnationを追加

- godot/scripts/match/player_body_state.gd

  roulette_direction・cruyff_direction・tricky_feint_directionを追加

- godot/scripts/match/player_state.gd

  上の向きの初期値と再配置時の復元を追加

- godot/scripts/match/pass_decision_system.gd

  choose_pass_targetの前進の重みを、能力の基準値から現在の自信（owner.confidence）へ修正

- scripts/tools/godot_runner.py

  run_owner_decision_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_owner_decision_checksの登録とコマンド組み立てを検査

- tests/test_godot_fixtures.py

  保持者の判断fixtureの分岐網羅を検査

- doc/Godot移行.md

  #128の保持者の判断の進捗を追記

- godot/README.md

  対応表へ保持者の判断の行を追加

- scripts/tools/CONTEXT.md

  context_docsで再生成

---

ver 0.7.90

Godot移行（#128の第七段）: タックル（try_tackles）とスライドのキック（choose_slide_kick）を移植し、Python参照と照合

追加したファイル

- godot/scripts/match/tackle_system.gd

  try_tackles・choose_slide_kick・behavior_quality・choose_shot_skill・shootの移植（スライディング開始・パワースライド・ファウル・GKの足元確保・密着封鎖・片道封鎖・奪取・スライドフィニッシュとスライディングパス。乱数の消費順もPythonと同じ）

- godot/tests/tackle_tests.gd

  1,080条件をPython参照と照合（全選手・ボール・集計・予約キック・再開・イベント・乱数の次の値）

- scripts/tools/godot_tackle_fixture.py

  Pythonの実エンジンからタックルとスライドのキックの参照fixtureを生成（型ごとに偏らせ、全分岐を通す）

変更したファイル

- godot/scripts/match/match_state.gd

  slide_attemptsを追加

- godot/scripts/match/player_body_state.gd

  last_slide_kickを追加

- scripts/tools/godot_runner.py

  run_tackle_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_tackle_checksの登録とコマンド組み立てを検査

- tests/test_godot_fixtures.py

  タックルfixtureの分岐網羅を検査

- doc/Godot移行.md

  #128のタックルとスライドのキックの進捗を追記

- godot/README.md

  対応表へタックルの行を追加

- scripts/tools/CONTEXT.md

  context_docsで再生成

---

ver 0.7.89

Godot移行（#128の第六段）: ルーズボールの接触解決（update_loose_ballの接触ループ）を移植し、Python参照と照合

追加したファイル

- godot/scripts/match/ball_contact_system.gd

  接触ループの移植（ヘディング・受け手のダイレクトボレー／セット＆シュート／ワンタッチリレー・GKのセーブ・トラップ・インターセプト・ブロック・回収・失敗時の触れ直し。乱数の消費順もPythonと同じ）。BallSimulationSystemへ接続するconnect_toを含む

- godot/scripts/match/trap_rules.gd

  trap_success_chance・choose_trap_style・trap_touch_offsetの移植

- godot/tests/ball_contact_tests.gd

  960条件をPython参照と照合（ボール・全選手・集計・判断待ち・イベント・乱数の次値）

- scripts/tools/godot_ball_contact_fixture.py

  Pythonの実エンジンから接触解決の参照fixtureを生成（keeper_saveを外して接触ループだけを動かす）

変更したファイル

- godot/scripts/match/ball_contact_query.gd

  空中判定・到達高さ・ジャンプ精度をPythonと同じ身体状態の高さと実効能力へ変更

- godot/scripts/match/shot_release_system.gd

  Pythonの_release_shotにある自信の加算（+0.008）を追加

- godot/scripts/match/player_body_state.gd

  last_trap_styleを追加

- godot/tests/ball_physics_tests.gd

  接触候補の入力を、身体状態の高さと実効のジャンプ精度で設定するよう変更

- scripts/tools/godot_runner.py

  run_ball_contact_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_ball_contact_checksを差し替え対象へ追加

- tests/test_godot_fixtures.py

  ball_contact参照fixtureの生成検査と、全ての結果分類が通ることの検査を追加

- godot/README.md

  対応表へ接触解決を追加（try_tackles・スライドのキック・ドリブル・キャリーは未移植）

- doc/Godot移行.md

  #128の進捗へ接触解決を追加

- scripts/tools/CONTEXT.md

  context_docsで再生成

---
#125 の stash からチーム data 系（Godot 側の読込・検証・契約）と、その検証ツール・テスト・文書を取り込みました。stamina・jump・movement 系は main の #126（PlayerBodySystem）を正として取り込まず、stash に残しています。

追加したファイル

- godot/tests/support/team_oracle_fixture_validator.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/support/team_oracle_fixture_validator.gd.uid

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/support/team_oracle_fixture_validator_tests.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/support/team_oracle_fixture_validator_tests.gd.uid

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/team_json_repository_tests.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/team_json_repository_tests.gd.uid

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/team_payload_decoder_tests.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/team_payload_decoder_tests.gd.uid

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/team_payload_validation_tests.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/team_payload_validation_tests.gd.uid

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/godot_team_contract_builder.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/godot_team_contract_repository.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/godot_team_oracle_repository.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/godot_team_reference_builder.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/godot_team_synthetic_cases.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- tests/test_godot_team_contract.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

変更したファイル

- doc/クラス一覧.md

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/core/README.md

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/core/json_value.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/core/stat_scale.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/core/team_contract.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/README.md

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/manager_definition.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/player_definition.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/strict_json_reader.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/team_catalog.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/team_data_diagnostic.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/team_definition.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/team_json_repository.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/team_load_result.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/team_payload_decoder.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/team_payload_validator.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/scripts/data/uniform_decoder.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- godot/tests/team_data_tests.gd

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/CONTEXT.md

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/godot_team_contract.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- scripts/tools/godot_team_oracle.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。

- tests/test_godot_team_data.py

  #125 の統合で取り込んだ Godot チーム data・契約・検証ツール。


ver 0.7.88

Godot移行（#128の第五段）: 空中ジャンプの判断（consider_aerial_jumps）とヘディング・オーバーヘッドの打ち出し（header_ball）を移植し、Python参照と照合

追加したファイル

- godot/scripts/match/aerial_system.gd

  consider_aerial_jumps・header_ball・aerial_reading_techniqueの移植（乱数の消費順もPythonと同じ）

- godot/tests/aerial_tests.gd

  420条件を操作ごとにPython参照と照合（選手・ボール・請求通番・インターセプト待ち・集計・イベント・乱数の次値）

- scripts/tools/godot_aerial_fixture.py

  Pythonの実エンジンから空中ジャンプとヘディングの参照fixtureを生成

変更したファイル

- godot/scripts/match/player_body_system.gd

  start_heading_motionを追加

- godot/scripts/match/player_body_state.gd

  heading_direction_x・heading_direction_y・last_header_typeを追加

- godot/scripts/match/player_state.gd

  ヘディングの向きの初期化と再配置時の戻しを追加

- godot/scripts/match/match_state.gd

  header_claim_serial・header_intercept_cooldown・header_attempts・header_attempt_countsを追加

- scripts/tools/godot_runner.py

  run_aerial_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_aerial_checksを差し替え対象へ追加

- tests/test_godot_fixtures.py

  aerial参照fixtureの生成検査を追加

- godot/README.md

  対応表へ空中ジャンプとヘディングを追加（接触ループ・try_tackles・スライドのキック・ドリブル・キャリーは未移植）

- doc/Godot移行.md

  #128の進捗節を追加

- scripts/tools/CONTEXT.md

  context_docsで再生成

---

ver 0.7.87

Godot移行（#129の配線）: 得点（GOAL境界）の解決をGoalSystem.handle_goalとして移植し、試合カーネルへ配線

追加したファイル

- godot/scripts/match/goal_system.gd

  Pythonのhandle_goalの移植（得点・得点者・自信・イベント・goal_scorers・案内・保留中の監督変更・失点側キックオフの再配置）

- godot/tests/goal_tests.gd

  24条件をPython参照と照合し、核の刻みでの解決も確認

- scripts/tools/godot_goal_fixture.py

  Pythonのhandle_goalから参照fixtureを生成（得点側・最後の接触・得点者の履歴・交代待ち）

変更したファイル

- godot/scripts/match/boundary_restart_system.gd

  can_resolveとresolveにGOALを追加（境界を空にしhandle_goalを呼び、再開の準備は始めない）

- godot/scripts/match/match_state.gd

  goal_scorersを追加

- godot/scripts/match/match_setup.gd

  開始時にgoal_scorersを空にする

- godot/scripts/match/match_kernel.gd

  説明を更新（GOALの解決を反映。ball_contactは未配線のまま）

- godot/tests/boundary_restart_tests.gd

  GOAL停止の確認を外した（goal_tests.gdで検査）

- godot/README.md

  対応表へhandle_goalを追加

- doc/Godot移行.md

  #129の進捗へ得点の配線完了とball_contactの未配線を明記

- scripts/tools/godot_runner.py

  run_goal_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_goal_checksのpatchを追加

- tests/test_godot_fixtures.py

  goal fixtureの生成確認を追加

- scripts/tools/CONTEXT.md

  再生成

---

ver 0.7.86

Godot移行（#129の配線）: 境界イベントからの再開開始と、再開準備中の毎刻みの更新を試合カーネルへ配線

追加したファイル

- godot/scripts/match/boundary_restart_system.gd

  境界イベントの変換（タッチライン外はstart_throw_in、ゴールライン外はstart_goal_line_restart）、準備中の判定、準備中の更新（update_throw_in→update_set_pieceの順）

- godot/tests/boundary_restart_tests.gd

  24条件を核のSTEP経由で境界の刻みから再開準備の全刻みまでPython参照と照合し、得点とball_contactが従来どおり停止することを確認

- scripts/tools/godot_boundary_restart_fixture.py

  Pythonのupdate_loose_ballとupdate_stepから参照fixtureを生成（4辺・最後の接触HOME/AWAY/無し・交代待ち・所持スキル）

変更したファイル

- godot/scripts/match/match_kernel.gd

  _stepで境界を同じ刻みに再開へ変換し、準備中はPythonと同じ順で再開の更新だけを呼ぶ（得点とball_contactは従来どおり停止）

- godot/scripts/match/ball_simulation_system.gd

  準備中の判定を共通化し、キック開始後にapproachだけ残ったrestartでボールが止まり続けないようにした

- godot/scripts/match/throw_in_system.gd

  補足の説明を配線済みへ更新

- godot/README.md

  対応表へ境界からの再開の配線を追加

- doc/Godot移行.md

  #129の進捗へ配線の範囲と未配線（得点・ball_contact）を明記

- scripts/tools/godot_runner.py

  run_boundary_restart_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_boundary_restart_checksのpatchを追加

- tests/test_godot_fixtures.py

  boundary_restart fixtureの生成確認を追加

- scripts/tools/CONTEXT.md

  再生成

---

ver 0.7.85

Godot移行（#129の第五段）: スローインの開始と実行（start_throw_in / update_throw_in）をPython参照と照合

追加したファイル

- godot/scripts/match/throw_in_system.gd

  start_throw_in（投げ手選び・配置・ボール初期化）とupdate_throw_in（準備待ち・受け手選び・投げ）を移植。状態はstate.throw_in（team・thrower・spot・approach・elapsed・stoppage_timer）へ置く

- godot/tests/throw_in_tests.gd

  168条件のスローインを開始直後と刻みごとにPython参照と照合（set_piece_tests.gdの配置関数を引き継ぐ）

- scripts/tools/godot_throw_in_fixture.py

  Pythonのstart_throw_inとupdate_throw_inから参照fixtureを生成（上下・左右の外、HOME・AWAY、最後の接触者なし、ロングスロー、受け手なしの代替、準備待ち）

変更したファイル

- godot/scripts/match/set_piece_system.gd

  補足の説明をスローイン移行済みへ更新

- godot/README.md

  #129の対応表へスローインを追加

- doc/Godot移行.md

  #129の進捗を完了扱いへ更新（境界イベントからの呼び出しは未配線と明記）

- scripts/tools/godot_runner.py

  run_throw_in_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_throw_in_checksのpatchを追加

- tests/test_godot_fixtures.py

  throw_in fixtureの生成確認を追加

---

ver 0.7.84

Godot移行（#129の第四段）: セットプレーのキック実行（update_set_piece）をPython参照と照合

追加したファイル

- godot/tests/set_piece_kick_tests.gd

  168条件のキック実行を刻みごとにPython参照と照合（set_piece_tests.gdの配置関数を引き継ぐ）

- scripts/tools/godot_set_piece_kick_fixture.py

  Pythonのupdate_set_pieceから参照fixtureを生成（PK・直接FK・間接FK・ゴールキック・コーナー、スキル成立・不成立、受け手なし）

変更したファイル

- godot/scripts/match/set_piece_system.gd

  choose_open_set_piece_targetとupdate_set_pieceを追加

- godot/README.md

  #129の対応表へupdate_set_pieceを追加

- doc/Godot移行.md

  #129の進捗（残りはスローインとゴールラインの実行）を追記

- scripts/tools/godot_runner.py

  run_set_piece_kick_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_set_piece_kick_checksのpatchを追加

- tests/test_godot_fixtures.py

  set_piece_kick fixtureの生成確認を追加

---

ver 0.7.83

Godot移行（#129の第三段）: 反則の宣告とレフェリーの進行をPython参照と照合

追加したファイル

- godot/scripts/match/foul_system.gd

  foul_is_penalty・call_foul・update_referee（接触から危険度を求める処理とキックの実行は未移行）

- godot/tests/foul_tests.gd

  160条件の反則とレフェリー単独48条件の参照照合

- scripts/tools/godot_foul_fixture.py

  Pythonのcall_foulとupdate_refereeから参照fixtureを生成

変更したファイル

- godot/scripts/match/match_state.gd

  レフェリーの状態（位置・目標・活動・待ち・カード・対象選手）を追加

- godot/scripts/match/player_state.gd

  yellow_cardsを追加

- scripts/tools/godot_runner.py

  run_foul_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_foul_checksのpatchを追加

- tests/test_godot_fixtures.py

  foulのwriterを一覧へ追加

- godot/README.md

  対応表へ#129の第三段の行を追加

- scripts/tools/CONTEXT.md

  context_docsで再生成

---

ver 0.7.82

Godot移行（#129の第二段）: セットプレーの配置・移動・開始と交代待ちの適用をPython参照と照合

追加したファイル

- godot/scripts/match/set_piece_system.gd

  configure_set_piece_positions・move_set_piece_players・start_set_piece・start_goal_line_restart（update_set_piece・キックの実行・反則・審判・スローは未移行）

- godot/scripts/match/substitution_system.gd

  execute_substitutionとapply_pending_manager_changes（待ちを書くreview_manager_teamは#131で未移行）

- godot/tests/set_piece_tests.gd

  168条件の参照照合

- scripts/tools/godot_set_piece_fixture.py

  Pythonのstart_set_pieceなどから参照fixtureを生成

変更したファイル

- godot/scripts/match/team_state.gd

  交代回数・退場済み一覧・戦術待ち・交代待ち・監督の変更履歴の項目とreset_manager_stateを追加

- godot/scripts/match/match_setup.gd

  試合開始時にreset_manager_stateを呼ぶ

- scripts/tools/godot_runner.py

  run_set_piece_checksを追加し、testの照合列へ入れた

- tests/test_godot_runner.py

  run_set_piece_checksのpatchを追加

- tests/test_godot_fixtures.py

  set_pieceのwriterを追加

- godot/README.md

  対応表に行を追加

- scripts/tools/CONTEXT.md

  context_docsで再生成

---

ver 0.7.81

Godot移行（#129の第一段）: 陣形の基準位置（shape_position）と戦術係数・zone_rankをPython参照と照合

追加したファイル

- godot/scripts/match/positioning_system.gd

  shape_positionとprogress_to_world_x（Pythonの結果キャッシュは持たない。セットプレーの配置・移動・反則・交代・update_set_pieceは未移行）

- godot/tests/positioning_tests.gd

  200条件の参照照合

- scripts/tools/godot_positioning_fixture.py

  Pythonのshape_positionから参照fixtureを生成

変更したファイル

- godot/scripts/match/team_state.gd

  zone_near・zone_far・tactical_discipline・戦術係数表・assign_zone_ranks・tactical_settingsを追加

- godot/scripts/match/player_state.gd

  personal_tactic・tactical_loyalty・zone_awareness・position_awareness・zone_rank・roamを追加

- godot/scripts/match/match_state.gd

  catenaccio_timerを追加

- godot/README.md

  対応表に行を追加

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / tests/test_godot_fixtures.py

  positioning検査を登録

- scripts/tools/CONTEXT.md

  context_docsで再生成

- doc/versions.md

  ver 0.7.81 の記録を追加

---

ver 0.7.80

Godot移行（#128の第四段）: コーナー局面の生成（arrange_corner_players）・残り秒の進行・反撃先の選択をPython参照と照合

追加したファイル

- godot/scripts/match/corner_phase_system.gd

  clear_corner_context・centered_offsets・arrange_corner_players・choose_corner_counter_target・tick_corner_phase（configure_set_piece_positions・コーナーキック実行は未移行）

- godot/tests/corner_phase_tests.gd

  150条件の参照照合

- scripts/tools/godot_corner_phase_fixture.py

  Pythonのコーナー局面生成から参照fixtureを生成

変更したファイル

- godot/scripts/match/match_state.gd

  corner（コーナー状態）とset_piece_targets（目標位置の表）を追加

- godot/README.md

  対応表に行を追加

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / tests/test_godot_fixtures.py

  corner_phase検査を登録

- scripts/tools/CONTEXT.md

  context_docsで再生成

- doc/versions.md

  ver 0.7.80 の記録を追加

---

ver 0.7.79

Godot移行（#128の第三段）: 飛来球へのキーパー反応（keeper_save）と読み位置（prepare_keeper_read）をPython参照と照合

追加したファイル

- godot/scripts/match/keeper_save_system.gd

  ball_is_shot・prepare_keeper_read・keeper_save（呼出し元のupdate部分は未移行）

- godot/tests/keeper_save_tests.gd

  180条件の参照照合

- scripts/tools/godot_keeper_save_fixture.py

  Pythonの読み位置とセーブから参照fixtureを生成

変更したファイル

- godot/scripts/match/player_body_state.gd

  keeper_read_y・keeper_read_shot_serial・keeper_wrong_readを追加

- godot/README.md

  対応表に行を追加

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / tests/test_godot_fixtures.py

  keeper_save検査を登録

- doc/versions.md

  ver 0.7.79 の記録を追加

---

ver 0.7.78

Godot移行（#128の第二段）: キーパーの接触（足元への飛び込み・キャッチ・足元トラップ・パンチング）と保持移行（change_owner）をPython参照と照合

追加したファイル

- godot/scripts/match/keeper_contact_system.gd

  手の使用可否・ペナルティエリア判定・足元への飛び込み・接触の解決（keeper_saveは未移行）

- godot/tests/keeper_contact_tests.gd

  180条件・12,076検査の参照照合（失敗0）

- scripts/tools/godot_keeper_contact_fixture.py

  Pythonのキーパー接触から参照fixtureを生成

変更したファイル

- godot/scripts/match/ball_possession_system.gd

  change_owner（判断待ち・自信・奪取カウンター・ヘディング解除）を追加

- godot/scripts/match/match_state.gd

  keeper_response_countsを追加

- godot/scripts/match/player_state.gd / player_body_state.gd / player_body_system.gd

  試合中の自信（confidence）・adjust_confidence・heading_purposeを追加

- godot/scripts/match/skill_system.gd

  発動の自信補正を試合中の自信へ変更

- godot/README.md

  対応表に行を追加

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / tests/test_godot_fixtures.py

  keeper_contact検査を登録

- doc/versions.md

  ver 0.7.78 の記録を追加

---

ver 0.7.77

エージェント向け運用文書（作業手順・共通運用手順・使用量削減方針・協働・コーディング規約・ENGINEERING・レビューSkill）を追加し、マージ条件を明記

追加したファイル

- doc/エージェント作業手順.md

  開始・終了手順。必須チェックが成功し有効な指摘への対応が済んだPRは確認を求めずmainへマージする

- doc/エージェント協働.md

  他エージェントへの引継ぎ・指示書の更新

- doc/コーディング規約.md

  コーディング規約（R01〜R20）

- doc/使用量削減方針.md

  使用量の分析・読取と待機の節約

- doc/共通運用手順.md

  レビュー・整形の共通運用

- docs/ENGINEERING.md

  検証コマンド・完了条件・依存方向

- .github/skills/kadocalcio-review/SKILL.md

  検証・レビュー・PR提出のSkill

- .github/copilot-instructions.md

  GitHub Copilot向けの指示

変更したファイル

- AGENTS.md

  運用文書へのリンクを1行追加

- doc/versions.md

  ver 0.7.77 の記録を追加

---

ver 0.7.76

配布物の署名・検証方針（#156）を文書化

追加したファイル

- doc/配布物の署名方針.md

  Release がない現状、配布ゲート（Artifact Attestation・SHA256SUMS・CI検証）、Windows署名の扱い、未決事項

変更したファイル

- AGENTS.md

  署名方針へのリンクを追加

- doc/versions.md

  ver 0.7.76 の記録を追加

---

ver 0.7.75

Godot移行（#151の差し戻し解消）: 乱数・固定更新・時計の6ファイルへ、宣言の日本語JSON風コメントと処理単位のコメントを追加（挙動は変更なし）

追加したファイル

なし

変更したファイル

- godot/scripts/core/fixed_step_driver.gd

  固定更新の駆動に宣言コメントと処理単位のコメントを追加

- godot/scripts/core/observed_match_random.gd

  観測付き試合乱数に宣言コメントを追加

- godot/scripts/core/python_random_stream.gd

  Python互換の乱数列に宣言コメントを追加

- godot/scripts/core/simulation_coordinate.gd

  座標変換に宣言コメントを追加

- godot/scripts/match/match_clock.gd

  試合時計に宣言コメントを追加

- scripts/tools/match_random_audit.py

  乱数監査ツールに宣言コメントを追加

- doc/versions.md

  ver 0.7.75 の記録を追加

---

ver 0.7.74

Issueを閉じる条件を優先度方針に追記

追加したファイル

なし

変更したファイル

- doc/Issue優先度方針.md

  Issueを閉じる条件（受入条件・mainへの取り込み・検証の成功）と、閉じる時の記録、未達時の扱いを追加

- doc/versions.md

  ver 0.7.74 の記録を追加

---

ver 0.7.73

Godot移行（#128の第一段）: スライディング開始と弾き飛ばしによるボール解放をPython参照と照合。解放の食い違い（予約キック動作の取消・判断待ち0.28秒）を修正

追加したファイル

- godot/tests/slide_tests.gd

  滑り開始120条件・解放120条件の参照照合（6,181検査、失敗0）

- scripts/tools/godot_slide_fixture.py

  Pythonのstart_slide・release_ball_from_knockbackから参照fixtureを生成

変更したファイル

- godot/scripts/match/player_body_state.gd

  スライディングの全長・向き・キック済み・反則確認済みを追加

- godot/scripts/match/player_state.gd

  スライディングの初期向きを攻撃方向の横に設定

- godot/scripts/match/player_body_system.gd

  start_slideを追加（拒否条件・向きの単位化・残り秒・クールダウン3.0秒）

- godot/scripts/match/ball_possession_system.gd

  release_knockbackで予約キックの動作を取り消し、判断待ち0.28秒を設定

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / tests/test_godot_fixtures.py

  slide検査を登録

---

ver 0.7.72

Godot移行（#132基盤）: スキル発動基盤と、パス・シュート解放のスキル分岐・連携走を移植しPython参照と照合

追加したファイル

- godot/scripts/match/skill_rules.gd

  40スキルの対応コマンド・クールダウン・発動重みと発動確率の式（Python表と全件照合）

- godot/scripts/match/skill_system.gd

  スキルの発動判定・有効化・集計（Pythonのtry_activate_player_skillと乱数順まで一致）

- godot/tests/skill_tests.gd

  21,816検査の参照照合

- scripts/tools/godot_skill_fixture.py

  Python実装からスキル参照fixtureを生成

変更したファイル

- godot/scripts/match/player_body_state.gd

  スキル再使用待ち・検討間隔・効果タイマー・連携走の状態を追加

- godot/scripts/match/player_body_system.gd

  効果タイマーとクールダウンの更新、行動傾向（サポート・ラン等）の合成値behaviorを追加

- godot/scripts/match/shot_release_system.gd

  11種のシュートスキル・背後の狩人・直接コーナーの分岐を実装

- godot/scripts/match/pass_release_system.gd

  ブラインドフィード・サイン連携の分岐と連携走計画の呼出を実装（差し込み口を廃止）

- godot/scripts/match/pass_decision_system.gd

  連携走計画plan_combination_runとサイン連携発動を実装、行動傾向の合成値を使用

- godot/scripts/match/keeper_distribution_system.gd

  パス呼出を乱数付きへ変更

- godot/scripts/match/match_state.gd

  スキル集計を追加

- scripts/tools/godot_release_fixture.py / godot/tests/release_tests.gd / scripts/tools/godot_pass_decision_fixture.py / godot/tests/pass_decision_tests.gd

  スキルなし前提のモックを廃止し、実スキルを含めて照合

- scripts/tools/godot_runner.py / tests/test_godot_runner.py

  run_skill_checksを追加

- godot/README.md

  対応表を更新

---

ver 0.7.71

Godot移行（#127完了）: パス経路評価・受け手選択・GK配球・オフサイド・知性式を移植し630条件でPython参照と照合

追加したファイル

- godot/scripts/match/intelligence_rules.gd

  知覚ぶれ付き効用・行動選択・危険罰則・スライディング/ヘディング効用の式

- godot/scripts/match/pass_decision_system.gd

  経路評価・受け手選択・パス種類・オフサイド判定・ノールック/反撃先・クリア予約

- godot/scripts/match/keeper_distribution_system.gd

  GKの配球先選択・方法選択・スロー・ロングキック解放

- godot/tests/pass_decision_tests.gd

  47,573検査の参照照合

- scripts/tools/godot_pass_decision_fixture.py

  Python実装から参照fixtureを生成

変更したファイル

- scripts/tools/godot_runner.py

  run_pass_decision_checksを追加

- tests/test_godot_runner.py

  新検査を差し替え

- godot/README.md

  対応表を更新

---

ver 0.7.70

#127 の第二段として、パス・シュート・クリアの解放（弾道・結果・種類・集計）をGodotへ移し、200条件でPython参照と照合

追加したファイル

- godot/scripts/match/pass_release_system.gd、shot_release_system.gd、clear_release_system.gd

  接触時点に達したキックでボールを放ちます。結果の抽選・着地点・速度・高さ・曲がり・種類・受け手の行動・判断待ち・集計・通知を、同じ式と乱数順で実装します。スキル分岐（ブラインドフィード・サイン連携・アークカーブ等）、背後の狩人、自信度の更新は未移行でスキルなしとして扱います。

- godot/scripts/match/plane_math.gd

  Vector2は単精度のため、倍精度の平面計算（正規化・回転・補間・コース距離）を配列で提供します。

- godot/tests/release_tests.gd、scripts/tools/godot_release_fixture.py

  パス90・シュート70・クリア40の条件（位置・疲労・守備者・行動・計画先・目標の種類）をPythonと照合します。

変更したファイル

- godot/scripts/match/match_state.gd、player_body_state.gd

  パス・シュート結果の集計、チーム別カウンター残り秒、直近のパス・シュート種類を追加します。

- scripts/tools/godot_runner.py、tests/test_godot_runner.py、godot/README.md

  `test` へ照合を追加し、対応表を更新します。未移行: パス経路評価（evaluate_pass_route）、目標選択（choose_pass_target・カウンター目標）、連携走の計画本体、オフサイド判定の本体、スキル分岐、得点機会とスタミナの優先判断。

---

ver 0.7.69

#127 の第一段として、予約キック（モーション開始から接触時点まで）とパス・シュートの結果分類をGodotへ移し、Python参照と照合

追加したファイル

- godot/scripts/match/pending_kick_system.gd

  キックの予約開始・取消・接触時点の検出を行います（保持者以外と二重予約は拒否、保持者が変われば取消、パスのオフサイドは差し込み口）。

- godot/scripts/match/kick_outcome_rules.gd

  キック出力、パス結果（正確・逆方向・危険なコース・強すぎ・弱すぎ）、シュート結果（枠内・ポスト・枠外・キーパー正面・上）の抽選を同じ式と乱数順で実装します。

- godot/scripts/match/command_specs.gd

  コマンド別の優先度と最低拘束秒の表です（Pythonから生成）。

- godot/tests/kick_tests.gd、scripts/tools/godot_kick_fixture.py

  9つの予約シナリオ（疲労・スライド中・取消・拒否・優先度）と約200件の結果抽選をPythonと照合します。

変更したファイル

- godot/scripts/match/player_body_state.gd、player_body_system.gd、match_state.gd

  キックモーション・行動発行・技の発行・判断待ち秒を追加します。

- scripts/tools/godot_runner.py、tests/test_godot_runner.py、godot/README.md

  `test` へ照合を追加し、対応表を更新します。未移行: パス・シュート・クリア・GKパントの弾道解放、目標選択（choose_pass_target）、パス経路評価、オフサイド判定の本体、得点機会とスタミナの優先判断。

---

ver 0.7.68

レビュー指摘への対応として、技・スキルのコマンドが残り秒の経過でIDLEへ戻るようにし、未接続であることを設計書へ明記

追加したファイル

- なし

変更したファイル

- godot/scripts/match/player_body_state.gd、player_body_system.gd

  技・スキルのタイマーを追加し、尽きたらIDLEへ戻します（タックル判定が残り続けない）。

- scripts/tools/godot_body_state_fixture.py、godot/tests/body_state_tests.gd

  技・スキルの解除を含むケースを追加し、Python参照と照合します。

- godot/README.md

  身体規則と接触がまだ試合の固定更新へ未接続であることを明記します。

---

ver 0.7.67

#126 の完了条件「移動・ジャンプ・転倒の状態をスナップショットで観測できる」を満たすため、選手の身体状態を観測へ追加

追加したファイル

- なし

変更したファイル

- godot/scripts/match/match_snapshot.gd、player_body_state.gd、scripts/match/match_observation.py

  選手の観測に `body`（高さ・垂直速度・ジャンプ待ち・上昇中・転倒残り・ヘディング動作・弾き飛ばし残りと速度・衝突待ち）を追加します。PythonとGodotで同じキーを出し、キックオフ比較で一致を確認します。行動AIに依存する行動・移動コマンドは含めません。

- tests/test_godot_runner.py

  新しい照合（身体計算・身体状態・接触）を `execute` の試験でモックし、実エンジンを起動しないようにします（前回までの変更で壊れていたため修正）。

- scripts/tools/CONTEXT.md

  自動生成を更新します。

---

ver 0.7.66

#126 の第三段として、選手同士の接触（重なり解消・タックル限定の弾き飛ばし・ボール解放・再接触禁止）をGodotへ移し、刻みごとにPythonと照合

追加したファイル

- godot/scripts/match/player_contact_system.gd

  全選手組の接触を解決します。重なりは必ず離し、タックルを実行している敵同士で相対速度18以上の時だけ競り合い点で敗者を弾き飛ばします。同じ組は接触が続く間と1.6秒の間は再度弾き飛ばしません。技能で耐える判定は差し込み口にしました（未接続なら耐えない）。

- godot/tests/player_contact_tests.gd

  9条件（通常接触・タックル・低速・同一チーム・退場・競技場端・技のタックル・同位置・双方タックル）を、各刻み後の位置・弾き飛ばし・ボール・接触記録・乱数位置までPythonと比較します。

- scripts/tools/godot_contact_fixture.py

  Pythonの接触解決から参照値を生成します。

変更したファイル

- godot/scripts/match/match_state.gd、player_body_state.gd

  接触記録・再接触禁止・衝突数と、技のコマンドを追加しました。

- scripts/tools/godot_match_contract.py、godot/data/match_contract.json

  選手の接触距離を契約へ追加し、再生成しました。

- scripts/tools/godot_runner.py、godot/README.md

  `test` へ照合を追加し、対応表を更新します。未移行: 技能で耐える判定の本体、タックル成否判定（try_tackles）、反則、身体状態のスナップショット出力。

---

ver 0.7.65

#126 の第二段として、選手の身体状態（スタミナ更新・ジャンプ・着地転倒・弾き飛ばし・タイマー）をGodotへ移し、操作ごとにPythonと照合

追加したファイル

- godot/scripts/match/player_body_state.gd、player_body_system.gd

  身体状態の保持と、スタミナ消費/回復・温存・ダッシュ可否・実効能力・ジャンプ・垂直運動・弾き飛ばし・タイマー更新を分離して実装します。

- godot/tests/body_state_tests.gd

  Pythonの選手を同じ操作列で動かした各操作後の値（約1.6万件）と一致するか検査します。ゼロスタミナ、疲労段階、会場補正、乱数消費順を含みます。

- scripts/tools/godot_body_state_fixture.py

  参照値の生成器です。

変更したファイル

- godot/scripts/match/player_state.gd

  `body` を追加しました（既存の観測・乱数順は変更しません）。

- scripts/tools/godot_runner.py、godot/README.md

  `test` に照合を追加し、対応表を更新します。未移行: 通常接触の判定とクールダウン起動、スキル系タイマー、スライディング開始、キック動作、スナップショットへの身体状態の出力。

---

ver 0.7.64

#126 の第一段として、スタミナ・ジャンプ・フィジカルの純粋な計算式をGodotへ移し、Python参照値と照合

追加したファイル

- godot/scripts/match/stamina_rules.gd、jump_rules.gd、physical_rules.gd

  スタミナ消費/回復/疲労倍率、ジャンプ高・時間・ヘディング、会場補正・接触強度・反則確率・カード・弾き飛ばし量を型付きで実装します。

- godot/tests/body_rules_tests.gd

  全85コマンドの消費表、能力格子、疲労段階、乱数消費順、能力0と最大の差、ゼロスタミナの下限を実エンジンで検査します。

- scripts/tools/godot_body_fixture.py

  Python実装から参照値を生成します。

変更したファイル

- scripts/tools/godot_runner.py

  `test` に身体計算の照合を追加します。

- godot/README.md

  対応表へ身体計算を追加します。移動状態・転倒・接触の状態遷移とスナップショット観測は未移行です。

---

ver 0.7.63

PR #152のコメント修正を公開済み演算コードから独立して提出

追加したファイル

- なし

変更したファイル

- godot/scripts/match/ball_boundary_event.gd、ball_boundary_system.gd、ball_contact_candidate.gd、ball_contact_query.gd

  境界の検出順、手の規則、接触候補と成否判定の違いを説明します。

- godot/scripts/match/ball_flight_system.gd、ball_observation.gd、ball_possession_system.gd、ball_state.gd

  弾道の更新順、独立した観測、保持・解放で変更する情報を説明します。

- godot/scripts/match/match_kernel.gd、match_setup.gd、match_state.gd、player_state.gd

  未解決イベントの停止、再配置と初期化時の状態を、今回提出する実装に合わせて説明します。

- godot/tests/ball_physics_tests.gd、scripts/tools/godot_ball_fixture.py、tests/test_godot_ball_physics.py

  比較する実演算の範囲、模擬する境界と元チーム保護の試験を説明します。

- doc/PRコメント確認.md

  提出用コードのコメント検査と演算構造の不変を記録します。未提出の身体更新・UI実装は含めません。

---

ver 0.7.39

差し戻されたPR #144の作業選択と回帰試験へ指定形式の宣言説明を追加

追加したファイル

- なし

変更したファイル

- scripts/tools/context_pack.py

  設定読込・ラベル正規化・選択キー・候補選択の目的、処理順と失敗条件を説明。

- tests/test_context_pack.py

  変更クラスと7試験の検査対象、一時データの範囲、失敗条件を宣言直前に記録。

- doc/PRコメント確認.md

  #144の再レビュー用下書きへの復帰と、後続の最新優先度方針を維持した統合を記録。

---

ver 0.7.38

親PRのコメント修正を依存順に統合し、Godotの再開準備中の自由ボール更新を修正

追加したファイル

- なし

変更したファイル

- godot/scripts/match/ball_simulation_system.gd

  スロー/セットプレー準備中を自由飛行と接触の対象から除外し、変更宣言を説明。

- godot/tests/ball_physics_tests.gd / godot/tests/fixtures/ball_rule_probe.gd

  準備中のボール停止・時計停止・配置段階更新と解除後の飛行再開を実Godotで検査。

- scripts/match/match_session.py / scripts/tools/godot_runner.py

  親の説明と後続の監査乱数引数・ボール検査を両立し、衝突で機能を失わないよう統合。

- doc/試合境界契約.md / doc/Godot試合核.md / doc/Godotボール物理.md / doc/PRコメント確認.md

  正式な完走結果と部分基盤の時計試験を区別し、準備中の更新範囲と閉じられたPRの修正状況を記録。

---

ver 0.7.37

差し戻されたPR #112（設定UI #118を含む）の全変更宣言に指定形式の説明を追加

追加したファイル

- なし

変更したファイル

- scripts/app/{game_app,rendering,other_matches_view,settings_view}.py / scripts/league/league_live_view.py

  画面ホスト・速報・設定・結果合成の責務、主要状態、処理順と入出力を宣言直前に記録。

- tests/{test_other_matches_view,test_settings_view,test_league_live_view,test_main_menu}.py

  変更した試験と入れ子関数に、隔離する状態・観測内容・失敗条件を記録。

---

ver 0.7.36

指定の宣言コメント規約を導入し、PR #150のコメント不足と境界検証の指摘を修正

追加したファイル

- doc/コメント規約.md / doc/PRコメント確認.md

  日本語正本、Python/GDScriptへの適用、閉じられたPRも含む監査と差し戻し基準を記録。

- scripts/tools/static_analysis/json_like_comments.py / tests/test_json_like_comments.py

  PRの実base/headから変更宣言の必須項目を検査し、本文品質の確認とは区別。

変更したファイル

- scripts/core/{match_operation,match_protocol,match_trace_comparison}.py / scripts/match/{match_observation,match_session}.py

  宣言説明を整備し、追加観測の巨大数と試合状態に矛盾する結果を比較前に拒否。

- scripts/tools/{match_contract_input,match_contract_cases,match_contract_trace,godot_match_contract,godot_match_fixture,godot_runner}.py

  宣言説明と入力整数範囲を整備し、両実装で共通に拒否するfixtureを追加。

- godot/scripts/core/{match_operation,match_protocol,match_trace_comparison}.gd / godot/scripts/match/{match_input_record,match_trace_record}.gd

  状態・戻り値の説明とPython共通の観測値・結果位相検証を実装。

- tests/test_godot_match_contract.py / tests/test_godot_runner.py / godot/tests/match_contract_tests.gd

  変更宣言を説明し、数値の境界・巨大整数・結果欠落と途中結果を検証。

- AGENTS.md / scripts/tools/static_analysis/CONTEXT.md / doc/試合境界契約.md

  コメント規約の入口と新しい交換可能性検査を開発地図へ反映。

---

ver 0.7.35

Godotへ自由ボールの物理・境界・接触候補を分離移植し実Python弾道と照合

追加したファイル

- godot/scripts/match/{ball_flight_system,ball_boundary_event,ball_boundary_system,ball_contact_candidate,ball_contact_query,ball_possession_system,ball_observation,ball_simulation_system}.gd と各 .gd.uid

  減速/重力/バウンド/曲球、ポスト/ゴール/場外、接触候補/所有解除/詳細観測と更新順を一責務ずつ実装。

- godot/tests/ball_physics_tests.gd / godot/tests/fixtures/ball_rule_probe.gd と各 .gd.uid

  実参照64ケース・30/60/120Hz×全倍速・未移行処理での進行拒否を実エンジンで検査。

- scripts/tools/godot_ball_fixture.py / tests/test_godot_ball_physics.py

  公開チームの実Matchから弾道/境界/接触候補を捕捉し、隔離箇所・原本保持・失敗分岐を検査。

- doc/Godotボール物理.md

  参照対応・resolver接続・現行離散判定と未移行の接触成否/技能/再開の境界を記録。

変更したファイル

- godot/scripts/match/{ball_state,player_state,match_state,match_setup,match_kernel}.gd

  飛行/所有/回収情報と有効接触精度・保留情報を保持し、未解決の接触/境界による時計単独進行を拒否。

- scripts/core/match_protocol.py / scripts/tools/godot_match_contract.py / godot/data/match_contract.json

  飛行/シュート連番の厳密比較とPython由来のボール/ゴール/接触定数を導出。

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / .github/workflows/godot-bootstrap.yml

  実Godotのボール演算照合を既存検証入口とWindows/Linux CIへ接続。

- AGENTS.md / godot/README.md / doc/{Godot移行,Godot試合核,クラス一覧}.md

  クラス責務・検証範囲・後続依存を更新。Python通常入口/判定とチーム/セーブは変更せず、全試合互換は未評価。

- scripts/tools/CONTEXT.md

  実ボールルールfixture生成の開発地図を再生成。

---

ver 0.7.34

Godotへ描画非依存の試合状態・固定更新・整数seed互換乱数の基盤を追加

追加したファイル

- godot/scripts/core/{python_random_stream,observed_match_random,simulation_coordinate,fixed_step_driver}.gd と各 .gd.uid

  MT19937互換サブセット・監査・倍精度座標・未処理時間を保持する固定更新を分離。

- godot/scripts/match/{player_state,team_state,ball_state,match_clock,match_event_log,match_state,match_setup,match_snapshot,match_kernel}.gd と各 .gd.uid

  Node無しの状態・初期配置・独立時計・観測・更新接続を実装し、未移行処理の時計単独進行を拒否。

- godot/tests/match_kernel_tests.gd / godot/tests/fixtures/kernel_step_probe.gd と各 .gd.uid

  初期状態・時計・乱数の実参照照合と、テスト専用更新で描画頻度/倍率/停止/予算を検査。

- scripts/tools/{match_random_audit,godot_kernel_fixture}.py / tests/test_godot_match_kernel.py

  通常の乱数を変えず監査し、公開チームの実Matchから初期状態と乱数/時計fixtureを生成。

- doc/Godot試合核.md

  参照対応・接続API・再現範囲・未移行処理と検証の限界を記録。

変更したファイル

- scripts/match/{match_engine,match_session}.py

  検証用RNGの任意注入を追加し、通常呼出しは従来のRandomと判定を維持。

- scripts/core/match_protocol.py / scripts/tools/godot_match_contract.py / godot/data/match_contract.json

  MT状態の厳密比較とPython由来の時計/フィールド/スタミナ初期値を導出。

- godot/scripts/core/match_operation.gd / godot/scripts/data/team_payload_decoder.gd

  整数倍率の互換読込を修正し、正規化選手の定義変換を再利用。

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / .github/workflows/godot-bootstrap.yml

  共通の新規ネイティブtrace照合経路と実Godot基盤検査をWindows/Linux CIへ接続。

- AGENTS.md / godot/README.md / doc/{Godot移行,試合境界契約,試合エンジン境界,クラス一覧}.md

  クラス責務・作業地図・互換範囲を更新。実際の物理/AI/得点/試合表示は未移行。

- scripts/tools/CONTEXT.md

  開発用監査/fixture生成の地図を再生成。

---

ver 0.7.33

Python/Godot共通の試合操作・観測・最初の差分境界を追加

追加したファイル

- scripts/core/{match_protocol,match_operation,match_trace_comparison}.py

  操作・比較許容差の正本と不変操作値、最初の状態/イベント/結果差分を定義。

- scripts/match/{match_observation,match_session}.py

  既存Matchを操作し、内部オブジェクトを渡さず独立した観測値を取得。

- scripts/tools/{match_contract_input,match_contract_trace,match_contract_cases,godot_match_contract,godot_match_fixture}.py

  既存再現入力の互換ラッパー、公開fixture・不正ケース・導出契約と差分CLIを追加。

- godot/scripts/core/{match_protocol,match_operation,match_trace_comparison}.gd と各 .gd.uid

  導出契約・操作検証・差分計算をNode無しで実装。

- godot/scripts/match/{match_input_record,match_trace_record}.gd と各 .gd.uid

  共通入力/観測を検証し独立したコピーを返す読込モデルを追加。

- godot/data/match_contract.json / godot/tests/match_contract_tests.gd と .gd.uid

  Python正本由来の定義と実エンジンの読込/再出力・差分照合を追加。

- tests/test_godot_match_contract.py / doc/試合境界契約.md

  実Match・不正値・固定ステップ・不変コピー・最終結果・差分と公開データ保護を検査し、精度/乱数の境界を明記。

変更したファイル

- scripts/tools/godot_runner.py / tests/test_godot_runner.py

  新規一時出力でネイティブ観測を照合し、失敗/タイムアウト時も原本照合。

- .github/workflows/godot-bootstrap.yml

  Windows/Linuxの実Godot・共通契約の開発テストへ接続。

- AGENTS.md / godot/README.md / doc/Godot移行.md / doc/試合エンジン境界.md / doc/クラス一覧.md

  API対応・作業入口・検証範囲を更新。観測再出力を試合演算一致とみなさない。

- scripts/{core,match,tools}/CONTEXT.md

  新しい責務別モジュールの作業地図を再生成。

---

ver 0.7.32

Godotへメインメニュー・設定・チーム/会場選択を移行

追加したファイル

- godot/scenes/app/{main_menu,league_start,league_editor,team_editor,match_test}.tscn

  入口を個別Controlシーンへ分割し、未実装の機能は移行待ちと明示。

- godot/scripts/app/{main_menu_view,match_test_view,migration_notice_view,team_picker,settings_overlay}.gd と各 .gd.uid

  ルート・両チーム/会場・検索/長文閲覧・設定入力を責務別に実装。

- godot/scripts/app/{menu_theme,ui_layout,window_preferences_controller}.gd と各 .gd.uid

  共通外観と部品、16:9の画面サイズ/全画面操作を分離。

- godot/scripts/core/{ui_contract,ui_preferences}.gd と各 .gd.uid

  Python由来のUI契約と設定希望値モデルを追加。

- godot/scripts/data/{migration_paths,ui_preferences_repository}.gd と各 .gd.uid

  データ位置とGodot専用設定JSONの読み書きを分離し、既存ゲームデータを保護。

- godot/data/ui_contract.json

  CPU枠・裏試合モード・画面サイズのPython正本由来の導出契約。

- scripts/tools/godot_ui_contract.py

  UI契約の明示生成と鮮度検査。

- tests/test_godot_ui_contract.py

  正本との一致・未作成/古い契約・明示生成を検査。

変更したファイル

- godot/scripts/app/bootstrap.gd / godot/scenes/app/bootstrap.tscn

  メニュー遷移・設定の背面入力遮断・IME中のキー保護を仲介。

- godot/project.godot

  正式タイトルと最小960×540の画面を設定。

- godot/tests/run_tests.gd

  隔離fixtureでUI操作・設定保存・入力・長文と表示寸法を実エンジン検査。

- scripts/tools/godot_runner.py / tests/test_godot_runner.py

  ui-test入口と契約鮮度の失敗検出を追加。

- .github/workflows/godot-bootstrap.yml

  Windows/Linux仮想表示のネイティブUI操作検査を追加。

- godot/README.md / doc/Godot移行.md / doc/クラス一覧.md / AGENTS.md / scripts/tools/CONTEXT.md

  移行対応・実適用/保存のみの境界・確認手順と作業地図を更新。

---

ver 0.7.31

Issue優先度を緊急専用P0から将来予定P4まで整理

追加したファイル

- doc/Issue優先度方針.md

  P0〜P4の基準、未指定P2、ラベル正本、依存状態と作業順を明記。

- scripts/tools/issue_priority.py

  優先度ラベル・旧タイトル・既定値の解釈だけを専用モジュールへ分離。

変更したファイル

- scripts/tools/context_pack.py / tests/test_context_pack.py / task_selection.json

  P4とラベル優先を追加し、P0は分類を問わず最優先、カテゴリ優先は同一優先度内だけに適用。

- AGENTS.md / AI_CONTEXT.md / doc/Godot移行.md / doc/開発予定.md / scripts/tools/CONTEXT.md

  AI入口と開発文書を新方針へ揃え、旧数値優先度との混同を防止。

---

ver 0.7.30

GodotへチームJSONの読込互換とPython参照による差分検査を追加

追加したファイル

- godot/scripts/core/team_contract.gd / json_value.gd / stat_scale.gd

  Python導出の契約、互換スカラー変換、能力換算をNode無しで分離。

- godot/scripts/data/team_definition.gd / player_definition.gd / manager_definition.gd

  元JSONを残したチーム・選手・監督の独立モデル。

- godot/scripts/data/team_data_diagnostic.gd / team_load_result.gd / team_catalog.gd

  診断と読込結果、再帰フォルダの有効チーム一覧。

- godot/scripts/data/team_json_repository.gd / strict_json_reader.gd / team_payload_validator.gd / team_payload_decoder.gd / uniform_decoder.gd

  読み取り専用I/O・厳密JSON解析・検証・変換・ユニフォーム正規化を責務別に分離。

- godot/data/team_contract.json / scripts/tools/godot_team_contract.py

  能力スケール・別名・タイプ・スキル等をPython正本から明示再生成し、差異を検出。

- scripts/tools/godot_team_oracle.py / tests/test_godot_team_data.py / godot/tests/team_data_tests.gd / godot/**/*.gd.uid

  公開チームと境界fixtureのPython/Godot照合、元チーム不変チェックと負の検査。

変更したファイル

- scripts/tools/godot_runner.py / tests/test_godot_runner.py / .github/workflows/godot-bootstrap.yml

  開発test入口とWindows/Linux CIへ互換照合を接続し、失敗時も元JSONのハッシュを検査。

- godot/README.md / godot/scripts/core/README.md / godot/scripts/data/README.md / doc/Godot移行.md / doc/クラス一覧.md / scripts/tools/CONTEXT.md

  読込API、移行対応、検証境界、クラスの役割と開発地図を更新。

---

ver 0.7.29

Godotの起動基盤と実エンジンによる型検査・ヘッドレス検証を追加

追加したファイル

- godot/project.godot / godot/engine_version.txt / godot/README.md

  Godot 4.7.2を固定し、移行用の開発入口とPythonとの対応を記録。

- godot/scripts/app/bootstrap.gd / godot/scenes/app/bootstrap.tscn

  試合未移行を明示する画面と正常終了処理。

- godot/scripts/core/README.md / godot/scripts/data/README.md / godot/scripts/match/README.md

  表示・共通プリミティブ・データ・Node無し演算の配置境界。

- godot/tests/run_tests.gd / godot/tests/fixtures/*.gd.txt / godot/**/*.gd.uid

  実エンジンのアサーション、構文/型の異常検出fixtureと参照ID。

- run_godot.bat / scripts/tools/godot_runner.py / tests/test_godot_runner.py

  薄いWindows入口、実行ファイル/固定版検証、全スクリプト検査と失敗時の終了コード。描画smokeは無音ドライバーを明示し、CIの音声デバイス不在とコードエラーを分離。

- .github/workflows/godot-bootstrap.yml

  Windows/Linuxで公式配布のハッシュを検証し、実Godotの起動・型検査を実行。

変更したファイル

- .gitignore

  Godotの生成キャッシュとexport資格情報を除外。

- AGENTS.md / AI_CONTEXT.md / doc/Godot移行.md / doc/クラス一覧.md

  開発入口・移行対応・クラスの役割・未検証境界を追加。通常のPython入口とユーザーデータは維持。

- scripts/tools/CONTEXT.md

  追加した開発用モジュールの索引を自動更新。

---

ver 0.7.28

Godot移行を24実装Issueへ分割し、依存待ちを除外する優先作業選択を整備

追加したファイル

- doc/Godot移行.md

  管理Issue #119、実装Issue #120～#143の依存、互換契約と一回分の作業手順を記録。

- task_selection.json

  優先ラベル・除外ラベル・重大バグラベルを編集可能な設定として保持。

変更したファイル

- scripts/tools/context_pack.py / tests/test_context_pack.py

  重大P0バグ、Godot移行、通常Issueの順で選択し、親/依存待ち/レビュー待ちを除外。旧設定なし・明示指定の互換を検証。

- AGENTS.md / AI_CONTEXT.md

  Godot優先、依存確認とPR検証後のラベル更新、Python参照実装の維持を作業入口へ反映。

---

ver 0.7.27

共通設定を読みやすい統一UIへ整理し、説明の見切れとキーボード操作の不足を解消

追加したファイル

- scripts/app/settings_view.py

  設定専用ビューへ分離し、CPU・裏試合精度・描画を共通の配置とフォーカスで表示。

- tests/test_settings_view.py

  画面境界、重なり、設定保存、全項目のキー操作、拡大表示と実ループの試合再開を検証。

変更したファイル

- scripts/app/game_app.py / scripts/app/rendering.py

  設定描画を委譲し、Tab・Shift+Tab・Enter・F10・F11を共通入力経路へ接続。

- tests/test_main_menu.py

  設定のキー操作が背面メニューへ流れない既存テストを専用ビューへ接続。

- README.md / SPEC.md

  設定操作、CPU演算枠とGPU描画の反映タイミング・実行環境の区別を記録。

- doc/クラス一覧.md / scripts/app/CONTEXT.md

  設定ビューの役割と自動生成の作業地図を更新。

---

ver 0.7.26

他会場の速報を統一デザインへ整理し、説明の不整合と表示による元データの書換えを解消

追加したファイル

- scripts/app/other_matches_view.py

  独立した会場時計・スコアを文字幅に応じて表示し、27件ずつ全試合をスクロール閲覧。

- tests/test_other_matches_view.py

  90件の全件閲覧、長文、速報データの不変性、独立時計、操作と表示中の実試合進行を検証。

変更したファイル

- scripts/app/game_app.py / scripts/app/rendering.py

  他会場表示を専用ビューへ委譲し、独立時計と共通Esc設定に合う説明へ変更。

- scripts/league/league_live_view.py / tests/test_league_live_view.py

  確定結果を元データへ書き込まず重ね合わせ、ID欠落時の誤照合も防ぐ。

- README.md / SPEC.md

  独立時計・速報一覧の全件閲覧・共通Esc設定の説明を、実装の動作へ揃える。

- scripts/app/CONTEXT.md / doc/クラス一覧.md / doc/versions.md

  描画の地図・役割・履歴を更新。試合計算・並列実行・保存形式は維持。

---

ver 0.7.25

試合中の選手一覧を統一デザインへ整理し、長文の重なりと背面へのキー入力を解消

追加したファイル

- scripts/app/player_status_view.py

  両チームの11人、カード、保持者、現在のスタミナと能力ランクを専用の表示領域へ整理。

- tests/test_player_status_view.py

  22人・長文の表示、全能力系統、現在値更新、操作の分離と実際の試合進行を検証。

変更したファイル

- scripts/app/game_app.py

  選手一覧ビューを保持し、Gキーでの表示切替と一覧表示中の背面入力の遮断を追加。

- scripts/app/rendering.py

  選手一覧の描画を専用ビューへ委譲。

- README.md / SPEC.md

  Gキーの表示切替、両チーム7〜11人の表示と一覧内の操作ルールを記載。

- scripts/app/CONTEXT.md / doc/クラス一覧.md / doc/versions.md

  描画の地図・役割・履歴を更新。試合計算・能力値・保存形式を維持。

---

ver 0.7.24

試合中のスコア・情報パネルを整理し、長文とログによる表示の重なりを解消

追加したファイル

- scripts/app/match_hud_view.py

  共通の配色でスコア、勝敗予想、統計、最新8件のログと既存の観戦操作を表示。

- tests/test_match_hud_view.py

  長文の収まり、ログとボタンの分離、実際の操作経路、縮小・余白付き画面、確率と時計を検証。

変更したファイル

- scripts/app/game_app.py

  試合情報専用ビューを保持し、既存の入力操作へ接続。

- scripts/app/rendering.py

  スコア・情報パネル・開始時の勝敗予想を専用ビューへ委譲。

- tests/test_match_status_snapshot.py

  新しい描画環境で、スコアボードが可変のチーム状態を要求しない契約を維持。

- scripts/app/CONTEXT.md / doc/クラス一覧.md / doc/versions.md

  描画の地図・役割・履歴を更新。試合計算・能力値・保存形式は維持。

---

ver 0.7.23

試合終了画面のデザインを統一し、得点記録と同日結果を全件閲覧可能に

追加したファイル

- scripts/app/fulltime_view.py

  スコア・実際の試合統計・ページ切替・次の操作を表示する専用ビュー。

- scripts/app/fulltime_pagination.py

  描画に依存せず、終了後の記録ページの上限と初期化を管理。

- tests/test_fulltime_view.py

  全得点者・90試合の結果閲覧、他会場待ち、再戦の初期化、長文と旧操作の遮断を検証。

変更したファイル

- scripts/app/game_app.py

  終了画面のクリックとキーを共通の操作へ接続し、ページ内のホイール入力を追加。

- scripts/app/rendering.py

  終了画面を専用ビューへ委譲し、終了後のピッチ描画と隠れたカメラ操作を停止。

- scripts/app/CONTEXT.md / doc/クラス一覧.md / doc/versions.md

  専用ビューの地図・役割・変更履歴を更新。試合計算・能力値・保存形式は維持。

---

ver 0.7.22

対戦設定画面を開始メニューと統一し、長い名前のはみ出しと描画中のファイル走査を解消

追加したファイル

- scripts/app/team_select_view.py

  対戦カード・フォーメーション・会場・開始操作を描画専用クラスへ分離。

- scripts/app/ui_theme.py

  入口画面の共通配色と、文字サイズを保って長い名前を省略する関数。

- tests/test_team_select_view.py

  長文、同チーム、監督なし、全会場、各操作、描画中の走査禁止を検証。

変更したファイル

- scripts/app/rendering.py / scripts/app/game_app.py

  対戦設定を専用ビューへ委譲し、JSONの毎フレーム走査を廃止。既存操作と試合計算は維持。

- scripts/app/main_menu_view.py

  共通テーマから配色を取得して対戦設定と統一。

- scripts/app/CONTEXT.md / doc/クラス一覧.md / doc/versions.md

  描画クラスと共通テーマの地図・役割・変更履歴を更新。能力値とセーブ形式は変更なし。

---

ver 0.7.21

開始メニューの情報階層と可読性を整理し、描画分離とキーボード操作を追加

追加したファイル

- scripts/app/main_menu_view.py

  リーグ進行を主役に、試合テストと編集ツールを分類する描画専用クラス。

- tests/test_main_menu_view.py

  カードの非重複、文字の領域内配置、フォーカス表示の安定性を検証。

変更したファイル

- scripts/app/game_app.py

  クリックとキーの遷移を共通化し、Tab・矢印・Enter操作を追加。旧TITLEの誤開始を修正し、設定中の入力遮断をハンドラーでも保証。

- scripts/app/rendering.py

  開始メニューの描画を専用ビューへ委譲。毎フレームの影・ベール用Surface生成を廃止。

- tests/test_main_menu.py

  旧TITLE、既存数字ショートカット、フォーカス移動、設定中の入力遮断を回帰検証。

- scripts/app/CONTEXT.md / doc/クラス一覧.md / doc/versions.md

  生成地図、クラスの役割、変更履歴を更新。試合演算・能力値・セーブ形式の変更なし。

---

ver 0.7.20

試合ログの全履歴を比較して序盤の差分も検出し、調査用JSONへ保存

追加したファイル

- scripts/match/match_log_event.py

  ログ一件の発生順・試合時計・演算経過・文面を不変値として保持。

- tests/test_match_event_history.py

  8件を超える履歴、順序・時計・初期化・不変性と試合状態への非干渉を検証。

変更したファイル

- scripts/match/match_engine.py / scripts/tools/match_repro_check.py

  既定オフの全ログ記録、全履歴比較、最初の不一致表示と詳細JSON出力を追加。

- tests/test_match_repro_check.py / tests/test_match_repro_input.py

  序盤の差分・末尾の欠落と、詳細レポートの保存・既存ファイル保護を検証。

- scripts/tools/context_docs.py / scripts/match/CONTEXT.md / doc/クラス一覧.md

  ログ観測用クラスの役割と参照先を登録。

- doc/試合再現性.md / doc/試合エンジン境界.md / doc/versions.md

  観測契約、レポート形式、記録対象と残作業を明文化。

---

ver 0.7.19

チーム編集後も同じ入力で比較できる試合条件JSONの保存・再実行を追加

追加したファイル

- scripts/tools/match_repro_input.py

  チーム能力を丸めず複製し、seed・計算条件とともにバージョン付き入力として検証・復元。

- tests/test_match_repro_input.py

  保存後の能力変更、チーム探索なしの再実行、不正入力・条件上書きの拒否を検証。

変更したファイル

- scripts/tools/match_repro_check.py / scripts/app/game_app.py

  入力JSONの保存・読込と会場・AI判断頻度指定を追加し、描画側へ保存済みチームを注入。

- scripts/tools/CONTEXT.md / doc/試合再現性.md / doc/versions.md

  入力形式、使用方法、再現範囲と未対応の外部操作を記録。

---

ver 0.7.18

ヘッドレス試合とPygame描画試合の再現性を比較する開発者ツールを追加

追加したファイル

- scripts/tools/match_repro_check.py

  同じseedの両試合を固定ステップで進め、状態差をJSONで報告。

- tests/test_match_repro_check.py

  実際のPygame描画による状態一致に加え、端数フレーム・不一致報告・CLIの正常系と異常系を検証。

変更したファイル

- scripts/tools/CONTEXT.md / doc/試合再現性.md

  開発者ツールの入口、実行方法、比較対象と残作業を記録。

- doc/versions.md

  Issue #36の描画あり・なし比較を記録。

---

ver 0.7.17

試合開始前からseedを注入してリーグ観戦・裏試合の再現性を揃える

追加したファイル

- scripts/core/match_seed.py

  リーグ試合の既存seed算出規則を共通化。

- tests/test_match_seed_contract.py / doc/試合再現性.md

  初期状態と固定ステップの再現性を検証し、契約と残作業を明文化。

変更したファイル

- scripts/match/match_engine.py / scripts/app/game_app.py / scripts/league/league_simulation_workers.py

  乱数を試合生成時に注入し、観戦・裏試合に共通のfixture seedを使用。

- scripts/tools/ai_evaluator.py / scripts/team/team_tuner.py

  評価・チューニング時の試合生成にもseedを注入。

- tests/test_league_simulation_session.py / tests/test_team_tuner_optimizer.py

  テスト用試合を新しい生成契約へ合わせる。

- scripts/core/CONTEXT.md / doc/versions.md

  新しいseedモジュールとIssue #36の段階的な変更を記録。

---

ver 0.7.16

試合中スコアボードの状態を不変Snapshotから表示

追加したファイル

- scripts/match/match_status_snapshot.py

  略称、得点、時計、バナー、倍速を値として保持する読み取り専用状態を定義。

- tests/test_match_status_snapshot.py

  Snapshotの独立性とスコアボードの可変チーム非依存を検証。

変更したファイル

- scripts/match/match_engine.py / scripts/app/rendering.py

  試合から表示用の時点状態を取得し、スコアボードに利用。

- scripts/tools/context_docs.py / scripts/match/CONTEXT.md / doc/クラス一覧.md / doc/試合エンジン境界.md

  新しい状態クラスの役割と境界移行の残作業を記録。

- doc/versions.md

  Issue #22の段階的なSnapshot導入を記録。

---

ver 0.7.15

表示試合と裏試合の確定結果を共通契約へ移行

追加したファイル

- scripts/match/match_result.py

  試合終了後の変更不能な結果とJSON化可能な値を定義。

- tests/test_match_result_contract.py

  終了前の拒否、値の独立性、シリアライズと裏試合出力を検証。

変更したファイル

- scripts/match/match_engine.py / scripts/app/game_app.py / scripts/league/league_simulation_workers.py

  確定結果を試合層から取り出し、表示試合・裏試合で共通利用。

- tests/test_league_simulation_session.py

  同期試合のテスト用Matchに確定結果契約を適用。

- scripts/tools/context_docs.py / scripts/match/CONTEXT.md / doc/クラス一覧.md / doc/試合エンジン境界.md

  新しい結果クラスの役割と未完了の外部契約を記録。

- doc/versions.md

  Issue #23のResult契約を記録。

---

ver 0.7.14

試合エンジンからチームファイル探索を分離

追加したファイル

- tests/test_match_input_contract.py

  読込済みチームの受け取りと不足時の明示的な拒否を検証。

- doc/試合エンジン境界.md

  現在の入力契約と未完了の外部契約を明記。

変更したファイル

- scripts/match/match_engine.py

  チーム選択の自動探索を除き、試合生成時に両チームを必須にした。

- static_analysis/architecture_rules.json

  試合層からチームファイル読込への依存をエラーとして検出。

- tests/test_architecture_boundary.py

  新しい依存境界ルールの適用を確認。

- doc/versions.md

  Issue #23の段階的な境界整理を記録。

---

ver 0.7.13

Codex向け5項目の作業指示と現在状態の入口を追加

追加したファイル

- なし

変更したファイル

- scripts/tools/context_pack.py

  IssueごとのTask Capsuleに5項目のrequest.mdを生成。

- tests/test_context_pack.py

  生成された作業指示の必須項目と参照先を確認。

- AI_CONTEXT.md

  現行構成と最新状態の参照先、生成される作業指示の使い分けを記載。

- doc/versions.md

  Issue #5の段階的な改善を記録。

---

ver 0.7.12

全員GKの合法チームでも試合を開始できるよう修正

追加したファイル

- なし

変更したファイル

- scripts/match/team.py

  GK以外がいない編成では全員のゾーン順位を0として扱う。

- tests/test_flexible_formations.py

  全員GKの試合開始・再開始・交代と、通常編成のゾーン順位を検証。

- doc/versions.md

  Issue #69の修正内容を記録。

---

ver 0.7.11

Issue #70のTask Capsule試合ルート誤検出を修正

追加したファイル

- なし

変更したファイル

- scripts/tools/context_pack.py

  英語キーワードを単語境界で判定し、main内のai等の部分一致を除外。日本語は従来の部分一致を維持。

- tests/test_context_pack.py

  main/maintainの誤検出、AI表記と日本語の正しい検出を確認。

- doc/versions.md

  修正内容と回帰テストを記録。

---

ver 0.7.10

主要フォルダのCodex向け説明書を自動生成

追加したファイル

- `scripts/tools/context_docs.py`

  app/core/match/league/team/tools/static_analysisの責務、入口、依存ルール、読む範囲と現在モジュールを決定論的に生成し、`--check` で乖離を検出します。

- `scripts/app/CONTEXT.md` / `scripts/core/CONTEXT.md` / `scripts/match/CONTEXT.md` / `scripts/league/CONTEXT.md` / `scripts/team/CONTEXT.md` / `scripts/tools/CONTEXT.md` / `scripts/tools/static_analysis/CONTEXT.md`

  Codexが全体探索せず対象フォルダへ入れる短い自動生成ガイドです。

- `tests/test_context_docs.py`

  モジュール探索、生成、欠落・古い説明書の検出、CLIモードを検証します。

変更したファイル

- `scripts/tools/static_analysis/run_all.py` / `tests/test_static_analysis_runner.py`

  コミット前チェックへ `context_docs --check` を追加しました。

- `AI_CONTEXT.md` / `AGENTS.md`

  フォルダ説明書への最短入口と、自動生成物を手編集しない運用を追加しました。

- `doc/versions.md`

  ver 0.7.10の変更内容を追記しました。

---

ver 0.7.7

実行成果物をuser_dataへ分離

追加したファイル

- `doc/実行時データ配置.md`

  Git管理する既定データと、Git管理しない実行時セーブ・ログ・バックアップの配置契約を整理しました。

変更したファイル

- `scripts/core/paths.py` / `scripts/tools/reseed_k_league_teams.py`

  AI評価・性能ログ・開発評価・再配置バックアップを `user_data/logs/` 配下へ統一しました。

- `.gitignore`

  旧版が生成するルート直下の実行成果物も引き続き無視するようにしました。

- `tests/test_runtime_paths.py`

  実行時出力とリーグ状態が `user_data/` 配下へ分離される契約を回帰テストします。

- `AGENTS.md` / `AI_CONTEXT.md` / `README.md` / 開発者向けドキュメント

  実際の保存先に合わせてデータ地図とCLI例を更新しました。

- `ai_evaluation/*` / `performance_logs/*`

  過去の実測生成物をGit追跡対象から外しました。

---

ver 0.7.8

開発完了フローを1本化

追加したファイル

- `run_dev_finalize.bat`

  差分確認・検証・commit・push・PR作成の安全なWindows入口を追加しました。

- `scripts/tools/git_workflow.py`

  `check / commit / pr` の3モード、main/master保護、静的解析再利用、Git/gh操作の安全停止と最終要約を実装しました。

- `tests/test_git_workflow.py`

  非破壊check、ブランチ生成、安全停止、空commit拒否、PRモードを検証します。

変更したファイル

- `AGENTS.md`

  作業完了後の標準入口と破壊的操作を自動化しないルールを追記しました。

- `doc/versions.md`

  ver 0.7.8の変更内容を追記しました。

---

ver 0.7.9

コミット前チェックの機械可読レポート

追加したファイル

- `scripts/tools/static_analysis/reporting.py`

  pytest JUnit、flake8、各チェック結果からJSON/Markdownの短い統合サマリーを生成します。

変更したファイル

- `scripts/tools/static_analysis/run_all.py`

  各チェックのstdout/stderr、終了コード、所要時間を記録し、pytest JUnitと `precommit_summary.json/.md` を生成するようにしました。

- `tests/test_static_analysis_runner.py`

  JUnit解析、lint件数、first-failure、keep-going、レポート無効化、失敗要約を検証します。

- `doc/versions.md`

  ver 0.7.9の変更内容を追記しました。

---

ver 0.7.6

チームIDをファイルパスから分離

追加したファイル

- `scripts/team/team_identity.py`

  恒久チームID、旧パス別名、ID生成と正規化を共通化しました。

- `scripts/tools/migrate_team_ids.py`

  既存チームJSONとリーグ・セーブ参照を恒久IDへ一括移行します。

- `tests/test_team_identity.py`

  ID生成、冪等な移行、参照更新、重複検出を検証します。

変更したファイル

- `scripts/team/team_data.py` / `scripts/team/team_editor_data.py`

  読込・新規作成・保存・移動で恒久IDを使用し、旧json:パスは移行別名として保持します。

- `scripts/league/league_manager.py`

  旧パスIDをチームJSONの別名から恒久IDへ安全に解決します。

- `teams/**/*.json` / `leagues.json` / `league_state.json`

  既存標準データを一度だけ恒久IDへ移行しました。

- `tests/test_team_file_organization.py` / `doc/versions.md`

  ファイル移動後もIDが変わらない回帰テストと履歴を追加しました。

---

ver 0.7.5

リーグセーブ形式のバージョン管理と安全マイグレーション

追加したファイル

- `scripts/league/save_migrations.py`

  format_version判定、v0からv1への移行、現行形式の最小スキーマ検証を担当します。

- `tests/test_save_migrations.py`

  旧形式移行、バックアップ、未来バージョン拒否、形式検証を回帰テストします。

変更したファイル

- `scripts/league/league_manager.py`

  保存時にformat_version=1を書き込み、旧形式はバックアップ後に移行し、未来形式は元データを変更せず拒否します。

- `doc/versions.md`

  ver 0.7.5の変更内容を追記しました。

---

ver 0.7.4

手動リーグ進行でも裏試合失敗を通知

追加したファイル

- なし

  既存のリーグ進行処理とテストを修正しました。

変更したファイル

- `scripts/app/game_app.py`

  裏試合workerの失敗を手動進行でも表示し、成功分は反映済み・失敗分は未消化であることを明示します。オート進行時の停止挙動は維持します。

- `scripts/league/league_simulation_session.py`

  チームデータ欠落エラーにもfixture IDと理由を含めます。

- `tests/test_league_auto_progress.py`

  手動・オート双方の部分失敗とfixture状態を回帰テストします。

- `doc/versions.md`

  ver 0.7.4の変更内容を追記しました。

---

ver 0.7.3

破損リーグセーブを上書きしない安全ロード

追加したファイル

- なし

  既存のリーグ保存処理と回帰テストを修正しました。

変更したファイル

- `scripts/league/league_manager.py`

  既存セーブの読込・適用に失敗した場合は自動保存先へ採用せず、エラーと対象パスを保持して元ファイルを保護します。初回起動でセーブが存在しない場合の自動作成は維持します。

- `tests/test_league_manager.py`

  破損した既定セーブ、明示ロード失敗、セーブ未作成の初回起動、将来のマイグレーション失敗を検証します。

- `doc/versions.md`

  ver 0.7.3の変更内容を追記しました。

---

ver 0.7.2

左右対称のオフサイド判定

追加したファイル

- なし

  既存の試合エンジンとパス判定テストを修正しました。

変更したファイル

- `scripts/match/match_engine.py`

  攻撃方向を考慮した前進量でオフサイド位置を判定し、左向き攻撃でも前方ランナーを正しく検出します。

- `tests/test_pass_logic.py`

  左右の鏡像ケース、オフサイドライン上、同位置、自陣の回帰テストを追加しました。

- `doc/versions.md`

  ver 0.7.2の変更内容を追記しました。

---

ver 0.7.1

実試合結果でKリーグを自動再配置

追加したファイル

- `scripts/tools/reseed_k_league_teams.py`

  評価チェックポイントの昇降格後所属を検証し、チームJSONとリーグテンプレートを非破壊手順で再配置します。

- `tests/test_k_league_reseed.py`

  昇降格計画、ファイル移動、テンプレート更新、バックアップ、不完全評価と不一致・衝突の拒否を検証します。

変更したファイル

- `.gitignore`

  復旧用の`development_reseed_backup`を実行時データとして除外しました。

- `README.md`, `doc/Kリーグチーム生成機.md`

  実試合評価からプレビュー、適用、復旧までの手順を追加しました。

- `doc/開発予定.md`

  完了したKリーグチーム生成機の項目を削除しました。

- `AGENTS.md`

  再配置ツール、バックアップ場所、対応テスト、全テスト基準を追加しました。

- `doc/versions.md`

  ver 0.7.1の変更内容を追記しました。

---

ver 0.7.0

K1～K9の180チーム生成基盤

追加したファイル

- `scripts/tools/generate_k_league_teams.py`

  既存A・Bを保護しながら、可変リーグ数・可変チーム数でKリーグ用JSONとリーグテンプレートを生成します。

- `teameditor_templete/k_league_generation.json`

  リーグ能力差、フォルダ、表示色、チーム傾向、名前部品を編集可能な設定として分離しました。

- `tests/test_k_league_team_generator.py`

  180チーム計画、名前重複、既存チーム非変更、JSON妥当性、リーグ能力差、テンプレート配置を検証します。

- `doc/Kリーグチーム生成機.md`

  安全なプレビュー・書出し、可変指定、外部名前JSON、今後の評価連携を説明します。

変更したファイル

- `README.md`, `doc/開発予定.md`

  K1～K9生成機の概要、詳細文書への入口、残っている評価ベース再配置を記録しました。

- `AGENTS.md`

  実装場所、対応テスト、全テスト基準を更新しました。

- `doc/versions.md`

  ver 0.7.0の変更内容を追記しました。

---

ver 0.6.1

停止しないセットプレーと安全な評価結果

追加したファイル

- なし

  既存の試合エンジン、リーグ処理、評価ツールを修正しました。

変更したファイル

- `scripts/match/match_engine.py`

  タッチライン付近でもキッカーの待機位置を移動可能なコート内へ制限し、フリーキック停止を解消しました。

- `scripts/league/league_simulation_workers.py`

  ヘッドレス試合の実際の終了状態と、試合時間、停止中セットプレー、終了理由を返すようにしました。

- `scripts/league/league_manager.py`

  90分を完走していない途中スコアを順位表へ反映しないようにしました。

- `scripts/tools/league_evaluation_runner.py`

  未完走試合を上限2倍で一度再試行し、再失敗時は試合日を未処理のまま診断ログを保存します。

- `tests/test_restart_clock.py`, `tests/test_league_manager.py`, `tests/test_developer_league_evaluator.py`

  コート境界の待機位置、途中結果の拒否、評価の再試行と安全停止を検証します。

- `README.md`, `SPEC.md`, `AGENTS.md`, `doc/開発者用リーグ評価.md`, `doc/versions.md`

  新しい完走保証、診断、テスト基準を記録しました。

---

ver 0.6.0

5パーツのドットユニフォーム

追加したファイル

- `scripts/team/uniform_data.py`

  ユニフォームの標準生成、正規化、検証、色解決、読込・書出しを実装しました。

- `scripts/team/uniform_editor.py`

  胸、左右の腕、左右の脚を編集するチームエディタ用UIを追加しました。

- `scripts/app/uniform_rendering.py`

  投影済みの選手パーツへドット模様を描画します。

- `tests/test_uniforms.py`

  データ形式、色解決、ファイル交換、リーグスナップショット保持を検証します。

- `doc/ユニフォーム機能.md`

  データ形式と処理分離を説明します。

変更したファイル

- `scripts/team/team_editor.py`, `scripts/team/team_editor_config.py`, `teameditor_templete/editor_options.json`

  ユニフォームタブと編集色パレットを統合しました。

- `scripts/team/team_editor_data.py`, `scripts/team/team_data.py`

  チームJSONの検証、修復、リーグ開始時スナップショットへユニフォームを追加しました。

- `scripts/match/team.py`, `scripts/match/match_engine.py`

  試合色に合わせてユニフォームの色トークンを解決します。

- `scripts/app/rendering.py`

  立ち姿と各モーションの胸、腕、脚へユニフォーム模様を反映しました。

- `scripts/core/paths.py`

  ユニフォーム交換フォルダの共通パスを追加しました。

- `tests/test_rendering_smoke.py`

  ユニフォームエディタと試合描画のスモークテストを追加しました。

- `README.md`, `SPEC.md`, `AGENTS.md`, `doc/クラス一覧.md`, `doc/開発予定.md`, `doc/versions.md`

  操作方法、仕様、開発地図、変更履歴を更新しました。

---

ver 0.5.1

UTF-8のまま確実に起動する評価ランチャー

追加したファイル

- なし

  既存の評価ランチャーとテストを修正しました。

変更したファイル

- `run_developer_evaluation.bat`

  コードページ設定前に日本語を解釈させず、Python入出力をUTF-8へ固定するASCII命令だけのランチャーへ変更しました。

- `tests/test_developer_league_evaluator.py`

  ランチャーがUTF-8として読め、cmd.exe安全な文字だけを使うことを検証します。

- `doc/開発者用リーグ評価.md`

  文字コード設計と引数を使った短時間の起動確認方法を追記しました。

- `AGENTS.md`

  全テスト基準を170件へ更新しました。

- `doc/versions.md`

  ver 0.5.1の変更内容を追記しました。

---

ver 0.5.0

平均を守るランク式チーム生成

追加したファイル

- `scripts/team/team_template_profile.py`

  ランクから基準値への変換と、全体平均を維持する分野別チーム補正を追加しました。

- `tests/test_team_template_profiles.py`

  ランク変換、補正後の平均、フィジカル型の能力差、UI切替を検証します。

- `doc/チーム生成基準値テンプレート.md`

  数値・ランク入力、能力予算の再配分、JSON拡張方法を説明します。

変更したファイル

- `scripts/team/team_editor.py`

  基準値の数値／ランク切替とチーム補正プリセット選択を追加しました。

- `scripts/team/team_editor_data.py`

  分野別の目標値で選手を生成し、最終的な全能力平均を基準値へ合わせます。

- `scripts/team/team_editor_config.py`

  古い設定ファイル向けにバランス補正のフォールバックを追加しました。

- `teameditor_templete/editor_options.json`

  10能力分野と8種類の編集可能なチーム補正を追加しました。

- `tests/test_rendering_smoke.py`

  基準値入力切替、補正選択、生成ボタンが同じ画面へ表示されることを検証します。

- `README.md`

  新しい基準値テンプレートの操作と平均維持仕様を追記しました。

- `doc/開発予定.md`

  完了した基準値テンプレート強化項目を削除しました。

- `AGENTS.md`

  チーム生成機能の実装場所と検証先を開発地図へ追加し、全テスト基準を169件へ更新しました。

- `doc/versions.md`

  ver 0.5.0の変更内容を追記しました。

---

ver 0.4.0

放置運転できるリーグ総合評価

追加したファイル

- `scripts/tools/developer_league_evaluator.py`

  長時間リーグ評価のコマンド、引数、再開処理を追加しました。

- `scripts/tools/league_evaluation_runner.py`

  実試合の年度進行、並列実行、ログ、チェックポイントを統括します。

- `scripts/tools/league_evaluation_report.py`

  JSONLの追記、集計、JSONとCSVの出力を担当します。

- `tests/test_developer_league_evaluator.py`

  既定設定、試合日進行、全ログ形式、集計を検証します。

- `run_developer_evaluation.bat`

  ダブルクリックで8時間の評価を開始します。

- `doc/開発者用リーグ評価.md`

  放置評価の起動、再開、ログの読み方を説明します。

変更したファイル

- `scripts/league/league_simulation_workers.py`

  評価ジョブでだけAIテレメトリ、残スタミナ、実行時間を収集できるようにしました。

- `scripts/core/paths.py`

  放置評価ログの共通保存先を追加しました。

- `.gitignore`

  実行時に生成される評価ログをGit管理対象から除外しました。

- `README.md`

  長時間リーグ評価の入口を追加しました。

- `AGENTS.md`

  評価ツールとログ保存場所を開発地図へ追加し、全テスト基準を166件へ更新しました。

- `doc/クラス一覧.md`

  リーグ評価実行クラスの役割を追加しました。

- `doc/versions.md`

  ver 0.4.0の変更内容を追記しました。

---

ver 0.3.0

全年度の順位・チーム戦績を永続保存

追加したファイル

- なし

  既存のリーグ保存・成績画面を拡張しました。

変更したファイル

- `scripts/league/league_manager.py`

  50年の保存上限を廃止し、全試合のチームID付き履歴とチーム別検索を追加しました。

- `scripts/league/league_rendering.py`

  過去の成績にチーム戦績画面を追加し、年度別順位と試合結果を表示します。

- `scripts/app/game_app.py`

  成績表示モード、チーム選択、年度・試合結果ページ操作を追加しました。

- `tests/test_league_manager.py`

  50年超の保存、年度別順位、チーム別結果、旧セーブ互換を検証します。

- `tests/test_rendering_smoke.py`

  チーム戦績画面の描画と操作項目を検証します。

- `SPEC.md`

  全年度履歴の保存契約と成績画面の仕様を明記しました。

- `AGENTS.md`

  全テスト成功の基準件数を162件へ更新しました。

- `doc/versions.md`

  ver 0.3.0の変更内容を追記しました。

---

ver 0.2.0

クラス責務とファイル配置の整理

追加したファイル

- `scripts/core/performance_settings_model.py`

  パフォーマンス設定値クラスを独立させました。

- `scripts/core/cpu_usage_limiter.py`

  CPU使用率制御クラスを独立させました。

- `scripts/core/simulation_limits.py`

  ヘッドレス試合の制限値クラスを独立させました。

- `scripts/core/team_telemetry.py`

  チーム統計クラスを独立させました。

- `scripts/core/match_telemetry.py`

  試合観測クラスを独立させました。

- `scripts/core/simulation_result.py`

  シミュレーション結果クラスを独立させました。

- `scripts/core/step_match.py`

  固定ステップ試合インターフェースを独立させました。

- `scripts/core/realtime_simulation_driver.py`

  描画あり試合の実時間実行クラスを独立させました。

- `scripts/match/player.py`

  選手状態クラスを独立させました。

- `scripts/match/team.py`

  チーム状態クラスを独立させました。

- `scripts/match/ball.py`

  ボール状態クラスを独立させました。

- `scripts/match/player_command.py`

  選手コマンド列挙を独立させました。

- `scripts/match/command_spec.py`

  コマンド仕様値クラスを独立させました。

- `scripts/match/pending_kick.py`

  保留中キック情報クラスを独立させました。

- `scripts/match/pass_route.py`

  パス経路評価クラスを独立させました。

- `scripts/league/league_simulation_session.py`

  リーグ裏試合の実行セッションを日程管理から分離しました。

- `scripts/league/league_simulation_workers.py`

  マルチプロセスへ渡す試合実行関数を独立させました。

- `scripts/league/league_worker_budget.py`

  裏試合のCPU数とメモリ予算の計算を独立させました。

- `scripts/league/windows_memory_status.py`

  Windowsメモリ取得構造を独立させました。

- `tests/test_class_layout.py`

  一ファイル一クラスとクラス一覧の同期を検査します。

- `doc/クラス一覧.md`

  全クラスと単一の役割を一覧化しました。

変更したファイル

- `scripts/core/performance_settings.py`

  設定の正規化と保存処理だけを担う互換窓口に整理しました。

- `scripts/core/simulation_runtime.py`

  固定ステップ実行処理と分離済みデータ型の公開窓口に整理しました。

- `scripts/core/simulation_driver.py`

  旧importを維持する互換窓口に変更しました。

- `scripts/match/entities.py`

  選手、チーム、ボールの旧importを維持する互換窓口に変更しました。

- `scripts/match/player_commands.py`

  コマンド値と仕様値を分離し、対応表と速度計算へ責務を絞りました。

- `scripts/match/match_engine.py`

  試合データ型を個別モジュールから参照するように変更しました。

- `scripts/match/prediction_system.py`

  選手とチームを個別モジュールから参照するように変更しました。

- `scripts/league/league_manager.py`

  裏試合セッション、ワーカー処理、資源予算、Windowsメモリ構造を分離しました。

- `scripts/app/game_app.py`

  実時間実行器とリーグセッションを個別モジュールから参照するように変更しました。

- `scripts/app/rendering.py`

  選手クラスを個別モジュールから参照するように変更しました。

- `scripts/team/team_tuner.py`

  CPU制御クラスを個別モジュールから参照するように変更しました。

- `scripts/tools/ai_evaluator.py`

  観測値と制限値を個別モジュールから参照するように変更しました。

- `tests/test_league_manager.py`

  資源予算の分離後の参照先を検証するように変更しました。

- `tests/test_league_simulation_session.py`

  分離したワーカー関数とセッションを直接検証するように変更しました。

- `AGENTS.md`

  クラス、責務、関数分割と速度維持の開発原則を追加しました。

- `doc/versions.md`

  ver 0.2.0の変更内容を追記しました。

---

ver 0.1.0

プロジェクト整合性確認と変更履歴の開始

追加したファイル

- `doc/versions.md`

  バージョンごとの変更を一定の形式で残す変更履歴を追加しました。

変更したファイル

- `AGENTS.md`

  今後の実装・データ変更時に変更履歴を更新する作業規約を追加しました。
