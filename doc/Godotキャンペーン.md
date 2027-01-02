# Godotキャンペーン（#158）

## 要約

- 目的: 1週間をキャンペーンの唯一の進行単位にし、公式戦・特訓・休養・交渉・出場停止・自主練の更新順を1か所（`CampaignService.advance_week`）に固定します。
- 状態: 実装済み（第一段。週の骨組み・保存・試験。週の中身の処理は後続Issueが差し込みます）。特訓（#160）は、課題1〜3個の予告・確定・試合の能力への反映まで実装済みです（画面は #171）。選手の成長（#161）は、伸びしろ・年齢・ピーク・衰え・週の自主練と、特訓の倍率までを実装済みです（下の「選手の成長（#161）」）。
- 最終確認日: 2027-01-02
- 親ページ: [設計書の目次](../docs/README.md)
- 関連: 対象Issue [#158](https://github.com/tomiya7688/kadocacio/issues/158)、依存 [#121](https://github.com/tomiya7688/kadocacio/issues/121)・[#136](https://github.com/tomiya7688/kadocacio/issues/136)（リーグ日程とセーブ）、後続 [#159](https://github.com/tomiya7688/kadocacio/issues/159)〜[#166](https://github.com/tomiya7688/kadocacio/issues/166)

## 適用範囲

- 対象: 週の状態、公式戦と特訓の記録、`advance_week` の拒否と固定順、週の乱数の流れ、キャンペーンの保存と読込、リーグ日程からの公式戦の読み取り。
- 対象外: 課題の生成（#159）、特訓の効果（#160）、交渉・移籍（#166）、クラブ経営（#165）、UI。これらは後続Issueで差し込み口に入れます。疲労・怪我・出場停止（#162）は実装済みです（「疲労・怪我・出場停止（#162）」の節）。

## 構成要素

実装は `godot/scripts/game/campaign/` に1クラス1ファイルで置きます。

| クラス（ファイル） | 責務 |
| --- | --- |
| `CampaignState`（campaign_state.gd） | キャンペーン1件の状態を保持し、複製と内容の差し替えを行う。 |
| `WeekState`（week_state.gd） | 今週の公式戦・練習試合・試合完了・特訓と休養の選手・通知を保持する。 |
| `CampaignService`（campaign_service.gd） | 状態を変える唯一の入口。試合と特訓の記録、`advance_week` を行う。 |
| `CampaignCalendar`（campaign_calendar.gd） | 既存のリーグ状態の日程から、週に対応する未消化の公式戦を読む。日程は作らない。 |
| `CampaignWeekPhase`（campaign_week_phase.gd） | 固定順の差し込み口の基底。既定は何もしない。 |
| `CampaignAdvanceResult`（campaign_advance_result.gd） | 進行の結果（成否・理由・前後の週・次の公式戦・保存用の辞書）。 |
| `CampaignSaveCodec`（campaign_save_codec.gd） | 状態と保存用の辞書の相互変換、形式版・必須キー・型の検証、IDの判定。 |
| `CampaignSaveStore`（campaign_save_store.gd） | `campaign.json` の読込と保存。リーグのファイル処理を使う。 |
| `CampaignRandomStream`（campaign_random_stream.gd） | 乱数の流れを作る関数を1か所に置く。 |

## 週の更新順

`advance_week` は次の順で処理します。番号2〜6は差し込み口で、既定では何もしません。

| 順 | 処理 | 差し込み口の名前 | 担当Issue（予定） |
| --- | --- | --- | --- |
| 1 | 今週の公式戦が未消化なら拒否 | （サービス内で検査） | #158 |
| 2 | 交渉の進行 | `negotiation` | #166 |
| 3 | 出場停止・怪我の残り週を減らす（#162で実装） | `availability` | #162 |
| 4 | 疲労の回復（#162で実装） | `fatigue_recovery` | #162 |
| 5 | 自主練と成長（`PlayerGrowthWeekPhase` を差し込む。既定は何もしない） | `autonomous_training` | #161（実装済み） |
| 6 | 契約と季の境界 | `contract_season` | #166 |
| 7 | カレンダーから次の週の公式戦を読む | （サービス内） | #158 |
| 8 | 週の番号を1増やし、新しい週の状態を作る | （サービス内） | #158 |
| 9 | 保存用の辞書を含む結果を返す | （サービス内） | #158 |

## 拒否と失敗の扱い

- 作業用の複製に対して全ての処理を行い、成功した時だけ元の状態へ写します。
- 途中で差し込み口が失敗すると、後ろの差し込み口は呼ばれず、元の状態は一切変わりません。
- 拒否の種類は `Error` で返します。

| 操作 | 拒否の条件 | 返り値 |
| --- | --- | --- |
| `mark_match_completed` | 今週の試合が済んでいる、または練習試合を行った | `ERR_ALREADY_IN_USE` |
| `mark_match_completed` | IDが今週の公式戦ではない | `ERR_INVALID_PARAMETER` |
| `mark_player_trained` | 選手IDが空 | `ERR_INVALID_PARAMETER` |
| `mark_player_trained` | 今週既に特訓済み | `ERR_ALREADY_EXISTS` |
| `advance_week` | 今週の公式戦が未消化 | `ERR_UNAVAILABLE`（結果の `ok` は偽） |

## 乱数の流れ

- 流れの種は `CampaignRandomStream.stream_seed(seed, season, week_index, subsystem_id)` で決めます。
- 材料は `kadocacio-campaign-random-v1|seed|season|week_index|subsystem_id` の文字列で、そのUTF-8のSHA-256の先頭8バイトを符号付き64ビットとして読みます。
- Godotの `hash()` は版によって値が変わるため使いません。
- 差し込み口が乱数を使う時は `CampaignRandomStream.create` から生成器を作ります。

## 保存

### 保存先

Issueの `user://saves/<campaign_id>/campaign.json` は、配布版の決まりに合わせて次の場所へ読み替えます。

| 版 | 保存先 |
| --- | --- |
| 配布版 | EXEの隣の `user_data/saves/campaigns/<campaign_id>/campaign.json` |
| 編集用（開発版） | 利用者データの親（`MigrationPaths.user_root()`）の下の同じ相対パス |

`CampaignSaveStore.default_saves_dir()` が基準を返し、`MigrationPaths.user_root()` に従います。

### campaign_id

- 英字・数字・`_`・`-` のみ、1〜64文字。
- `.` と `/` を含めない（フォルダの外へ出られない）。
- Windowsの予約名（CON・NUL など）は大文字小文字を問わず拒否します。

### JSONのキー

| キー | 型 | 備考 |
| --- | --- | --- |
| `format_version` | 整数 | 現行は1。未来の版は拒否。 |
| `campaign_id` | 文字列 | フォルダ名と一致しなければ拒否。 |
| `seed` | 文字列 | 64ビット整数を文字列で書く（数値にすると丸められるため）。 |
| `season` | 整数 | 1開始。 |
| `week_index` | 整数 | 0開始。 |
| `club_id` | 文字列 | 空は不可。 |
| `competition_state_id` | 文字列 | 参照するリーグ状態のID。 |
| `week` | オブジェクト | `official_fixture_id`・`practice_fixture_id`・`match_completed`・`trained_player_ids`・`rested_player_ids`・`pending_notifications` を持つ。 |
| `training_inventory` | オブジェクト | 名前から0以上の個数。 |
| `player_campaign_states` | オブジェクト | 選手IDから値。中身は後続Issueで検証。 |
| `club_state` | 任意 | #165で型を確定する。今は値をそのまま保存。 |

### 読込と保存の規則

- 読込は既存の `LeagueSaveFiles.read_payload`（UTF-8と厳密なJSON）を使います。
- 保存は既存の `TeamFileStore.write_json_atomic`（一時ファイルへ書いてから置き換え）を使います。
- 保存の前に、保存用の辞書を読み返して検証します。検証できない状態は書きません。
- `club_state` と選手の状態は、JSONで値が変わるもの（NaN・無限大・文字列以外の辞書キー・StringName・JSONに無い型）を理由つきで拒否します。拒否された保存は元のファイルを残します。
- 整数の値は、小数表記でも整数値なら整数へ戻します（`2.0` は `2`）。小数部のある値は拒否します。
- 未知のキーは拒否します。
- 読込は一切書き込みません。失敗した時は元のファイルに触れません。
- 旧い版の移行はまだありません（現行の版が最初の版のため）。旧い版は拒否します。

## 公式戦の読み取り

- 週は日（1始まり）を7日ずつに区切ります（1〜7日が週0、8〜14日が週1）。
- キャンペーンの季は、リーグ状態の年（`year`）と対応させます。
- 週の公式戦は、クラブが含まれる未消化の試合のうち、週が今週以下のものの中で日、次にIDの順に一番早いものです（繰り越しは下の節）。
- 試合の完了はリーグ側ではなく、`CampaignService.mark_match_completed` で記録します。

## 検証

| 試験 | 内容 |
| --- | --- |
| 1 | 公式戦の無い週は進み、週が1増える。 |
| 2 | 公式戦が未消化なら進めず、状態は変わらない。 |
| 3 | 試合の完了後は進め、次の週の公式戦が入る。 |
| 4 | 同じ週の2試合目を拒否する。 |
| 5 | 同じ選手の2回目の特訓を拒否し、次の週で戻る。 |
| 6 | 保存と読込の後も値が保たれ、小数表記の整数も戻る。 |
| 7 | 同じ入力の結果が一致し、乱数の種が既知の値と一致する。 |
| 8 | 差し込み口が固定順に呼ばれ、途中の失敗で後ろは呼ばれず状態も変わらない。 |
| 9 | 未来と旧の版、不正なIDを拒否し、読込で元のファイルを変えない。 |
| 10 | GUIの無いheadlessで全て動く。 |
| 11 | 同じ週の複数の公式戦を日とIDの順に一つずつ返し、翌週へ繰り越して全て消化できる。 |
| 12 | 新規作成で第1週の公式戦が入り、不正なIDと空のクラブと季0を拒否する。 |

- 試験: `godot/tests/game/test_campaign_week.gd`
- 実行: `python3 -m scripts.tools.godot_runner test --one run_campaign_week_checks --timeout 900`（`GODOT_BIN` を指定します）
- 登録: `scripts/tools/godot_runner.py` の `run_campaign_week_checks` と `check_order`。
- 新規作成: `CampaignService.create_campaign(campaign_id, seed, season, club_id, competition_state_id)` は、状態と第1週の公式戦IDを `{ok, state, error}` で返します。保存はしません。

## 繰り越しと課題

### 繰り越し

| 場面 | 扱い |
| --- | --- |
| 同じ週に自クラブの試合が複数ある | 日、次にIDの順に一試合ずつ返す。 |
| 消化しきれず週を過ぎた試合 | 指定の週以下なので、翌週以降も最初に返される。 |
| 日が1未満の試合 | 週が無いため返さない。 |

- 未消化かどうかはリーグ側の `played` で判断します。キャンペーン側で完了を記録しても `played` が立たなければ、同じ試合が繰り返し返ります（未解決を参照）。

### 課題の報酬（#159）

- 実装: `godot/scripts/game/training/`（`MatchTaskRewardService`・`CampaignMatchService`）。候補のデータは `godot/data/game/training_tasks.json`（配布版に入る）です。
- 入力は試合側の構造化された出来事（`MatchActionEvent.to_dict()` の形: `event_type`・`match_time`・`team_id`・`player_id`・`secondary_player_id`・`metadata`）です。表示用の文章は解析しません。
- 報酬の数は基準3に、相手÷自クラブの強さ（0.75〜1.75）と係数（公式戦1.0・練習試合0.8）を掛け、1〜6に収めます。一致したイベント数を超えません。
- レア度2以上は、強さの比を `レア度-1` 乗して重みに掛けます（レア度が上がるほど強い相手で出やすくなります）。
- 乱数は `CampaignRandomStream` の試合IDつきの流れを使います。候補はID順に並べます。
- 重みが0以下、または有限でない候補は抽選から除きます。候補が無ければ課題は0個です。
- 取得したtokenの由来は `CampaignState.training_tokens` に保存します。在庫 `training_inventory` はその個数の集計です。

#### 試合側の出来事の記録（#159）

- 実装: `godot/scripts/match/`（`MatchActionEvent`・`MatchActionLog`・`MatchActionRecorder`）。既存の判定が起きた場所で記録するだけで、判定は新しく作りません。
- 記録の選手IDは、正式名の「ID」、次に「選手ID」の空でない最初の値を使い、どちらも無い時だけ背番号にします（読み込み後の定義は `TeamPayloadDecoder.canonical_keys` で揃います）。チームIDは `choice["id"]`（無ければ側の名前）です。
- 記録は試合の結果を変えません（乱数を使わず、状態を書かず、計算の順序も変えません）。記録は試合状態のメタ情報に付き、ハッシュ試験の対象になる script 変数には入りません。
- 既定では記録しません。`MatchKernel.enable_action_log()` を START の前に呼んだ時だけ記録します。件数の上限は `MatchActionLog.MAX_EVENTS`（3000件）です。

| event_type | 記録場所 | player | secondary_player | metadata |
| --- | --- | --- | --- | --- |
| `shot` | `shot_release_system.gd` | シュートした選手 | なし | `outcome`・`shot_type` |
| `shot_on_target` | `shot_release_system.gd` | シュートした選手 | なし | `outcome` |
| `goal` | `goal_system.gd` | 得点者（オウンゴール相当は空） | なし | 空 |
| `pass_completed` | 蹴った後、届いた刻みで決着（`MatchActionRecorder`） | 蹴った選手 | 実際に受けた選手（同じチームの別の選手だけ） | `outcome`（蹴った時の結果） |
| `interception` | `ball_contact_system.gd` | 奪った選手 | なし | `command`（パスカット） |
| `tackle` | `tackle_system.gd` | 奪った選手 | 奪われた選手 | `slide` |
| `save` | `keeper_contact_system.gd` | GK | なし | `response`（PUNCH・CATCH・TRAP など） |
| `aerial_duel` | `aerial_system.gd` | ヘッドが届いた選手 | なし | `purpose` |
| `set_piece` | `set_piece_system.gd` | 蹴った選手 | 狙った受け手（いれば） | `kind` |
| `possession` | 保持の区間が終わった時（毎刻みではない） | 保持していた選手 | なし | `kind`（hold・progress）・`duration` または `forward`・`quality` |
| `card` | 反則でカードが出た時（`foul_system.gd` の `call_foul`）。判定は変えない | 反則をした選手 | なし | `card`（YELLOW・RED） |
| `stamina` | 試合の終わりに選手ごと1件 | 選手 | なし | `distance`（一刻みの移動の合計。大きな再配置は除く）・`stamina_ratio`・`quality` |

- パス成功の記録: 蹴った時は試合状態に何も足さず、記録の `pending_pass` に「届くのを待つパス」を1件だけ置きます（CLEAN以外も対象）。
  - 刻みの後に球の保持者か最終接触者が蹴った選手以外になったら決着します。同じチームの別の選手なら成功（`pass_completed`）として蹴った時刻で記録し、相手なら記録せずに消します。蹴った選手本人が持ち直した時も記録せずに消します。
  - 受けてすぐ次を出した時（ワンタッチの中継）は、新しいパスを置く前に前の待ちを決着させます。
  - プレーが切れる時は、届いた後の決着を先にしてから待ちを消し、続いている保持の区間も切れた時点で閉じます（`MatchActionRecorder.end_play`）。切れる経路と呼び出し場所は次の通りです。
    - ボールが外へ出た時（`ball_simulation_system.gd` の境界の検出）
    - スローインの開始（`throw_in_system.gd` の `start_throw_in`）
    - セットプレーの開始（`set_piece_system.gd` の `start_set_piece`。コーナー・ゴールキック・フリーキック・PK・オフサイドの再開を含む）
    - 反則（`foul_system.gd` の `call_foul`）
    - シュート（`shot_release_system.gd`）・得点（`goal_system.gd`）
    - キックオフとハーフタイムの再配置（`match_setup.gd` の `reset_positions`）
    - 試合終了（`MatchActionRecorder.finish`）
  - 成功の件数は蹴ったパスの総数（`pass_outcome_counts` の合計。結果の `pass_sent_total`）以下です。
- 保持（hold）は同じチームが8秒以上持った区間、前進（progress）は保持中に200以上前へ進んだ区間です。相手に渡った時、または切れ目（上の `end_play`）で区間を閉じます。切れ目をまたいだ保持は続けず、再開の後の保持は新しく数えます。
- `quality` は保持は20秒、前進は400、走行距離は `DISTANCE_QUALITY_UNITS`（仮の値90000）で割り、0〜2に収めます。仮の値は実測の平均（1試合で約37000）から後で決めます。
- 位置取り（`positioning`）は既存の統計から決まらないため記録しません（残課題）。

#### 課題への対応

| 課題の候補（`training_tasks.json`） | `event_type` | カテゴリ |
| --- | --- | --- |
| `passing_clean` | `pass_completed` | passing |
| `possession_control` | `possession` | possession |
| `stamina_endurance` | `stamina` | stamina |

- finishing・defending・tackling・goalkeeping・aerial・set_piece は既存の候補を使います（記録は上の表の通り）。

#### 二重に足さない仕組み

- 入口は `CampaignMatchService.record_official_match(state, league, fixture_id, result, own_strength, opponent_strength)` の一つです。`{ok, error, token_count}` を返します。
- 拒否する条件: リーグで試合が未消化（`played` が偽）、`rewarded_match_ids` に同じ試合IDがある、結果に `match_actions` が無い。
- 成功時は、作業用の複製で `CampaignService.mark_match_completed`・課題の抽選・反映・`rewarded_match_ids` への追加を行い、成功した時だけ元の状態へ写します。途中で失敗したら状態は変わりません。
- `rewarded_match_ids` は保存（`campaign.json` の任意キー）に入るため、保存して読み直した後も同じ試合は拒否されます。
- 裏試合（並列・ワーカー）は既定で記録せず、結果の形も変えません。自クラブの試合を裏で計算した時だけ、仕事の辞書の任意キー `record_actions: true` で `match_actions` を返せます。

#### 順番（リーグとキャンペーン）

1. 公式戦を消化し、リーグの `played` を立てる。
2. `record_official_match` で、キャンペーンの `match_completed` を立て、課題を受け取る。
3. `advance_week` で週を進める。次の公式戦はリーグの未消化の試合から読むため、前の試合とは違う。

- 試験: `godot/tests/match_action_tests.gd`（1試合の記録・同じ種での一致・得点数と記録の一致・記録の有無で結果が変わらない）と `godot/tests/game/test_campaign_match.gd`（上の順番・二重反映の拒否・保存後の拒否・失敗時の不変）。
- 実行: `python3 -m scripts.tools.godot_runner test --one run_match_action_checks --timeout 900`、`--one run_campaign_match_checks`。

## 特訓（#160）

### 要約

- 目的: キャンペーンの課題（在庫）から1〜3個を選び、1選手へ週1回だけ特訓を適用します。組み合わせのレシピは、個数の汎用と特別な組み合わせを同じ窓口で処理します。
- 実装: `godot/scripts/game/training/`（`TrainingService`・`TrainingRecipeCatalog`・`TrainingRecipe`・`TrainingPreview`・`TrainingCommitResult`・`TrainingHooks`）。レシピのデータは `godot/data/game/training_recipes.json`（配布版に入る）です。
- 試験: `godot/tests/game/test_training_service.gd`（実行: `python3 -m scripts.tools.godot_runner test --one run_training_service_checks --timeout 900`）。

### レシピの書き方

レシピは `training_recipes.json` の `recipes` に並べます。汎用の1・2・3個は `generic` に必ず3件書きます（特別なレシピに一致しない時に使われます）。

```json
{
  "id": "quick_finish",
  "requires": ["finishing_basic", "passing_clean"],
  "consume": true,
  "stat_deltas": {"ShotAccuracy": 35, "DashSpeed": 10},
  "fatigue_delta": 6,
  "skill_chance": [{"skill": "ダイレクトボレー", "chance": 0.10}],
  "type_shift": {"アタッカー": 0.05}
}
```

| 項目 | 内容 |
| --- | --- |
| `id` | レシピのID（`generic_` の接頭辞は使えません）。 |
| `requires` | 必要な課題IDの多重集合（1〜3個）。並びは問いません。同じIDを2つ書けば2個必要です。`training_tasks.json` の存在するIDだけを使えます。 |
| `consume` | 省略時は真。偽なら課題を在庫に残します。 |
| `stat_deltas` | 能力キー（`data/team_contract.json` の `stat_keys` の正準名）から整数の上がり幅。負の値も書けます。 |
| `fatigue_delta` | 疲労の加算（-100〜100の整数）。#162で選手の稼働の状態（疲労）へ加えます。 |
| `skill_chance` | 技（`skills` の正準名）と確率（0〜1）の配列。技の抽選に使います。 |
| `type_shift` | 型（`player_types` の正準名）から確率（0〜1）の辞書。型の抽選に使います。確率の合計は1以下で、超えると読込で拒否します。 |

- 読み込みは起動時に行い、存在しない能力キー・技・型・課題、範囲外の数値、汎用の欠落、同じ課題の組み合わせの重複、型の確率の合計が1を超えることは拒否します。
- 検査: 能力値が整数か有限の実数でない選手は予告が不正になり確定できません（文字列を0として扱いません）。登録（`register_team`）は全員を検査してから登録するため、途中で失敗しても1人も登録しません。
- 配布版には特別なレシピを14件入れています（汎用1〜3個とは別）。上がり幅は35と10を基本にしています。
- 数値は仮の値で、#161（伸びしろ）と #162（疲労・怪我）で調整します。

### 処理の順番

1. 前提の検証（`TrainingService.preview` と `commit` で同じ）: 選手の状態の存在と形式、課題が1〜3個、全ての課題が存在し在庫が必要な個数以上、今週まだ特訓していない。
2. 予告（`preview`）: 状態の照合用ハッシュを作り、レシピを選び（並びに依らない多重集合の一致。無ければ汎用）、上がり幅に倍率（#161の窓口。既定は1）を掛けて、0〜5500に収めた後の値を計算します。予告の `stat_deltas` は、上限・下限で切った後の実際の増減（`after_stats` − `before_stats`）です。状態は変えません。
3. 確定（`commit`）: 予告の検証、予告のハッシュと現在の状態の一致（古い予告は拒否）、予告を作り直して内容の一致を確かめてから、作業用の複製で次を行います。
   1. 課題の消費（`consume` が真の時。由来のtokenと在庫を個数どおりに外す）
   2. 能力の値を予告の後の値へ写す
   3. 技と型の抽選（`CampaignRandomStream`。同じ状態なら同じ結果。技は当たりでも外れでも毎回一回ずつ抽選する。型は乱数を一回だけ引き、型名の昇順に並べた確率の累積で一つを選ぶ。確率の合計は1以下）
   4. 疲労の記録（`TrainingHooks.apply_fatigue`。失敗を返すと全体を取り消す）
   5. 今週の特訓済みの記録（`CampaignService.mark_player_trained`）
4. 全部成功した時だけ、元の状態へ `assign_from` で写します。途中で失敗すれば元の状態は一切変わりません。

### 試合への反映

- 特訓の結果は `CampaignState.player_campaign_states` に保存し、元のチームデータ（`TeamDefinition.to_choice` の形）は書き換えません。
- 試合の入力を作る時は `TrainingService.build_match_team(state, team_choice)` を使います。元のチームデータを深く複製し、状態がある選手の能力・型・技を正準名の生の値へ書き込んだ複製を返します。この複製を `TeamState` へ渡すと、試合核の選手の正規化した能力が変わります（`test_training_service.gd` で確かめています）。
- 形が不正な選手（能力が数でない等）は、0 で上書きせず元のチームデータの値のまま渡し、選手IDを `push_warning` で警告します。疲労の下げ幅（`AvailabilityService.build_match_team`）も、能力が数の選手だけに掛けます。戻り値の形は変わりません（`test_training_service.gd` と `test_player_availability.gd` で確かめています）。
- 選手の状態は `TrainingService.register_team(state, team_choice)` で初期値を作ります（登録済みの選手は変えません）。画面の接続（#171）で、キャンペーンの開始時か最初の特訓の前に呼びます。

### 保存する項目

`player_campaign_states[選手ID]` に次の項目を持ちます（`CampaignSaveCodec` は中身を検証しません。形式は `TrainingService` が検証します）。

| キー | 内容 |
| --- | --- |
| `stats` | 能力キーから整数の値（0〜5500）。登録時の元の値から始まり、特訓で変わります。 |
| `player_type` | 型の正準名（特訓の型の抽選で変わります）。 |
| `skills` | 技の正準名の配列（特訓の技の抽選で増えます。重複はしません）。 |
| `fatigue` | 疲労の値（#160の互換の項目。正本は `availability.fatigue`、#162）。 |

- 今週の特訓済みは `week.trained_player_ids` に入ります（既存の項目）。課題の在庫は `training_inventory` と `training_tokens` に入ります（既存の項目）。

### 数値の照合

- JSONで保存して読み直すと整数が実数になります。照合のハッシュ（`TrainingService.state_fingerprint`）は、整数と同じ値の実数を同じ文字列にする `canonical_text` で作るため、保存の前後で変わりません。

### 差し込み口（#161・#162）

- `TrainingHooks.growth_multiplier(player_id, stat_key)`: 既定は1.0。#161の伸びしろの倍率は `PlayerGrowthTrainingHooks` で差し替えます（下の節）。
- `TrainingHooks.apply_fatigue(player_state, delta)`: 既定は疲労の値へ加算して OK を返します。#162の `FatigueTrainingHooks` はここで稼働の状態へ加算し、壊れていれば失敗を返します。
- `TrainingHooks.training_blocked(state, player_id)`（#162）: 怪我中の選手の特訓を拒否する理由を返します（既定は空）。
- `TrainingHooks.after_training(work, player_id)`（#162）: 確定の後に一回だけ行う怪我の判定です（既定は何もしない）。
- 差し込み口は `TrainingService` の `_init` で渡します（省略時は既定）。

### 未解決

- Issueの例のうち `movement_basic`（課題にない）・`direct_shot`（技にない）・`attacking`（型にない）は、既存の定義へ置き換えて使っています（`passing_clean`・`ダイレクトボレー`・`アタッカー`）。
- 汎用1〜3個の上がり幅は仮の値で、能力の種類は課題に依りません。
- 疲労の値は #162 で稼働の状態へ加算されます。伸びしろの倍率は #161 で接続済みです（キャリアの無い選手は1.0）。
- 画面からの特訓の操作と、選手の状態の登録の呼び出し場所は #171 で接続します。

## 選手の成長（#161）

### 要約

- 目的: 選手の現在の能力（`stats`）と伸びしろ（潜在能力・成長曲線・年齢）を分け、特訓の上がり幅と週の自主練・衰えを決めます。係数は全て `godot/data/game/growth_curves.json` に置きます。
- 実装: `godot/scripts/game/player/`（`PlayerGrowthService`・`PlayerCareerState`・`GrowthCurve`・`GrowthCurveCatalog`・`GrowthContext`・`GrowthResult`・`PlayerGrowthWeekPhase`・`PlayerGrowthTrainingHooks`）。
- 試験: `godot/tests/game/test_player_growth.gd`（実行: `python3 -m scripts.tools.godot_runner test --one run_player_growth_checks --timeout 900`）。
- 注意: 週の自主練は、`CampaignService` の差し込み口 `autonomous_training` に `PlayerGrowthWeekPhase` を渡した時だけ動きます（既定は何もしません。画面の接続は #171）。

### Issueからの置き換え

- 対象: Issue の `PlayerState`（試合中の状態）ではなく、キャンペーンの選手の辞書（`stats`・`player_type`・`skills`）を対象にします。成長の計算は辞書の能力の値を直接書き換えます。
- 保存: キャリアは `player_campaign_states[選手ID]["career"]` に保存します。元のチームデータ（`TeamDefinition` の形）は書き換えません。
- `apply_weekly_growth(player, career, context)`: 辞書とキャリアを受け取り、成功した時だけ書き換えます。失敗時は何も変えず、`GrowthResult` の `ok` が偽になります。
- `advance_age(career)`: 年齢（週）を1増やし、曲線のピークに達していればピークの印を立てます。
- `weeks_since_last_match`: 試合の出場の記録がまだ無いため、今週特訓した選手を「活動」として数えます（試合の反映は後続）。
- 契約・移籍（#166）は対象外です。怪我は #162 の稼働の状態で扱います（「疲労・怪我・出場停止（#162）」の節）。

### 式

- 伸びしろの係数: `potential_factor = lerp(training_range[0], training_range[1], 潜在能力)`（既定は 0.55〜1.45）。
- 成長曲線の伸び率: `curve_multiplier = 曲線の折れ線(年齢)`。年齢は `age_weeks ÷ 52`（`CampaignCalendar.weeks_per_season()`）の年です。点の間は直線で補間し、最初の点より前と最後の点より後は端の値を使います。
- 特訓（`PlayerGrowthTrainingHooks` 経由で予告と確定の両方に効きます）: `effective_delta = round(base_delta × potential_factor × max(curve_multiplier, training_floor))`。曲線の終わりが0の年齢でも特訓は下限（既定 0.15）で効きます。週の自主練には下限を使いません（下の `g` の式のまま）。能力の下限と上限は `StatScale.current_bounds()`（0〜5500）で、既存の `TrainingService` の処理のまま効きます。
- 週の自主練（選手ごと、週に1回）:
  1. 年齢を1週進める（`advance_age`）。
  2. 活動: 今週特訓したら `weeks_since_last_match` を0にし、しなければ1増やす。
  3. 活動の減衰 `activity = max(inactive_min_factor, 1 − inactive_decay_per_week × weeks_since_last_match)`。
  4. 成長率 `g = base_points_per_week × potential_factor × curve_multiplier × activity`（点/週。曲線の倍率は下限なしの値）。
  5. 衰えの率 `d = 衰えの対象の能力の率の和`（点/週）。ピークに達し、選手の `decline_enabled` が真の時だけ効きます。
  6. 端数: `accumulated = development_points + g − d`。`n = floor(accumulated)` を `±max_points_per_week` に収めます。動かせた分を引いた残りを `development_points` として次の週へ貯めます（動かせなかった点も失いません）。貯める量は `±max_stored_points` で丸めます。
  7. 点: 一歩ごとに、その向きへ動かせる能力（上限・下限に届いていないもの）を選びます。`n > 0` なら自主練の対象（34能力）から一様に、`n < 0` なら衰えの対象から率に比例して乱数で選びます。1点につき `±points_unit`（40）を加え、0〜5500 に収めます。動かせる能力が無い所で止め、残りは端数として貯めます。
- 1週の変化の上限: 1能力につき `max_points_per_week × points_unit`（既定で 2 × 40 = 80）。
- 曲線が無い選手: データに無い曲線の名前は既定の曲線（`default_curve_id`）として読み替えます。特訓の倍率・週の自主練の両方で同じ曲線を使い、`ensure_careers`（読込）と週の成長で、保存の辞書の曲線の名前を既定へ書き戻します。週の進行は止まりません。
- 順序と乱数: 段階 `autonomous_training` で1週に1回だけ行います。選手はIDの昇順に処理します。乱数は `CampaignRandomStream` の流れ（種・季・週・`player_growth/gain/選手ID` か `player_growth/decline/選手ID`）から作るため、同じ入力なら同じ結果になります。
- 失敗: 段階が失敗すると `advance_week` 全体が拒否され、元の状態は変わりません（作業用の複製で行うため）。

### 生成と補完

- 潜在能力: `CampaignRandomStream.create(種, 0, 0, "player_growth/create/選手ID").randf()` を 1e-6 の刻みに揃えます。
- 成長曲線: 同じ乱数の流れで、曲線の名前の昇順の一覧から一つ選びます。
- 年齢: チームデータの `age`（無ければ `年齢`）を年として読みます。数でない・範囲（`age_years.min`〜`max`、既定 1〜99）外・欠落は、既定の年齢（`age_years.default`、既定 22 歳）にします。週へは年 × 52 で直します。
- チームの登録: `PlayerGrowthService.register_team(state, team_choice)` が、キャリアの無い選手へチームの年齢から作ったキャリアを入れます。`TrainingService.register_team` の後に呼びます（選手の辞書が必要なため）。既にあるキャリアは変えません。
- 古い保存の補完: `PlayerGrowthService.ensure_careers(state)`（段階の先頭で呼ばれます）が、キャリアの無い選手へ種と選手IDから同じ潜在能力・曲線を作り、年齢は既定の年齢にします。読み直しても同じ値です。
- 補完は二段階です。全員を検査して書く内容を集めてから、最後にまとめて書きます。途中で壊れた選手（キャリアが読めない・選手の辞書が無い）が一人でもいれば `ERR_INVALID_DATA` を返し、一人分も書き換えません（`test_player_growth.gd` の `_check_ensure_atomic` で確かめています）。
- 衰えの初期値: データの `decline.enabled_by_default`。選手ごとの `decline_enabled` で切り替えられます（既存の保存の選手も切り替えられます）。

### データの書き方（growth_curves.json）

```json
{
  "format_version": 1,
  "training_range": [0.55, 1.45],
  "training_floor": 0.15,
  "default_curve_id": "standard",
  "age_years": {"default": 22, "min": 1, "max": 99},
  "weekly": {"base_points_per_week": 0.9, "points_unit": 40, "max_points_per_week": 2, "inactive_decay_per_week": 0.02, "inactive_min_factor": 0.6, "max_stored_points": 4},
  "decline": {"enabled_by_default": true, "categories": [{"id": "physical", "rate_per_week": 0.04, "stats": ["DashSpeed", "..."]}]},
  "curves": {"early": {"peak_age_years": 24, "growth": [[12, 1.8], [18, 1.7], [21, 1.2], [24, 0.4], [26, 0.0]]}}
}
```

| 項目 | 内容 |
| --- | --- |
| `training_range` | 潜在能力0と1に対応する伸びしろの係数（0以上。低い値が高い値より小さいこと）。 |
| `training_floor` | 特訓の倍率の下限（0〜1）。特訓の倍率にだけ使います（週の自主練と衰えには使いません）。 |
| `default_curve_id` | 曲線の名前が見つからない選手に使う曲線（`curves` にある名前）。 |
| `age_years` | 既定の年齢と受け付ける範囲（1〜99。min ≤ default ≤ max）。 |
| `weekly` | 基本の点数（伸び率1・係数1の週あたり）、1点の変化量（内部の単位）、1週の点数の上限、活動の減衰と下限、貯める点の上限（`max_stored_points`）。 |
| `decline.categories` | 能力の区分。`rate_per_week` は区分の能力それぞれが1週に失う点数の期待値（0で衰えない）。能力キーは `team_contract.json` の `stat_keys` と一致し、重複しないこと。区分に無い能力は成長も衰えもしません。 |
| `curves` | 曲線の名前ごとの `peak_age_years`（ピークの年齢）と `growth`（[年齢, 伸び率] の昇順の点。伸び率は0以上）。 |

- 読込は `GrowthCurveCatalog.load_from_path` で行い、失敗時は理由を返して何も保持しません。版・範囲・能力キー・重複・昇順・0以上の値を検証します。
- 配布版の曲線は、早熟（`early`・ピーク24歳）・標準（`standard`・27歳）・晩成（`late`・30歳）の3つです。

### 保存する項目

`player_campaign_states[選手ID]["career"]`（`PlayerCareerState.to_dictionary`）:

| キー | 型 | 内容 |
| --- | --- | --- |
| `age_weeks` | 整数 | 年齢（週）。52週で1歳。 |
| `potential` | 実数 | 潜在能力（0〜1）。1e-6 の刻み。 |
| `curve_id` | 文字列 | 成長曲線の名前。 |
| `development_points` | 実数 | 週をまたいで貯める端数の点。1e-6 の刻み。 |
| `peak_reached` | 真偽 | ピークに達したか。 |
| `decline_enabled` | 真偽 | 衰えを効かせるか。 |
| `weeks_since_last_match` | 整数 | 活動していない週数（特訓した週は0）。 |

- 読み直し: `PlayerCareerState.from_dictionary` は、整数値の実数（JSONの読込で `52` が `52.0` になる）を整数として読みます。能力の値も整数に直して計算するため、保存の前後で結果が変わりません。
- 能力の値（`stats`）は選手の辞書の既存の項目で、特訓と同じ場所に入ります。元のチームデータは書き換えません。

### 15シーズンの例

- 条件: 三人の選手（潜在能力 0.5、年齢 18 歳から開始、能力 57 項目が全て 2979）を、`CampaignService.advance_week` で 15 × 52 週進めた時の、能力の合計（57 項目）。
- 年齢ごとの合計（18・21・24・27・30・33歳。開始から 0・3・6・9・12・15 シーズン後）:

| 曲線 | 18歳 | 21歳 | 24歳 | 27歳 | 30歳 | 33歳 | ピーク |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 早熟（early） | 169803 | 174883 | 177563 | 172843 | 167683 | 162563 | 24歳（177563） |
| 標準（standard） | 169803 | 173803 | 177363 | 180003 | 176123 | 171043 | 27歳（180003） |
| 晩成（late） | 169803 | 173203 | 177003 | 181123 | 185283 | 182323 | 30歳（185283） |

- 伸びの順番: 18〜21歳の増えは、早熟 +5080、標準 +4000、晩成 +3400。27〜30歳の増えは、晩成 +4160、早熟は −5160（下り）。
- ピーク後の低下: 早熟はピーク後 9 シーズンで −15000（能力1項目あたり 1 シーズン約 −29）。標準は 9 シーズンで −8960、晩成は 3 シーズンで −2960（能力1項目あたり 1 シーズン約 −17）。低下は緩やかで、急落はしません。
- 1週の変化: 1能力の 1 週の変化は ±80 以内（試験で確認）。
- 確認（この変更の後も同じ）: 上の表の例（三人・能力2979・上限と下限に届かない）は、変更の前後で同じ値です。
- 能力が下限に届く例（能力60から始め、15 シーズン、潜在能力0.5）: 標準の能力の合計は 3040 → 2340、晩成は 6940 → 5060、早熟の貯めた点は 0.964 → −4（衰えの点が、動かせる能力が無い間に貯まり、上限 −4 で止まります）。特訓の倍率は、曲線の終わりの年齢（26・31・34歳）で 0 → 0.150 になります。
- 試験（`_check_review_fixes`）: 曲線が無い選手でも週の進行が止まること、読込で曲線の名前が既定へ書き戻ること、曲線の終わりの特訓の倍率が下限で効くこと、動かせる能力が無い時に点を貯めて上限で丸めること、動かせる能力が一つの時はその能力へ使うこと。
- 試験で確かめた性質: 同じ種で同じ結果、登録の順に依らない結果、50週ごとに保存して読み直しても 100 週の連続進行と同じ結果、衰えを切った選手の合計が下がらないこと、能力が 0〜5500 に収まること、週の失敗で状態が変わらないこと、潜在能力が高いほど特訓の上がり幅が大きいこと、16歳では早熟の特訓が晩成より大きく 28歳では逆になること、チームのデータが変わらないこと。
- 数値は仮の値です。係数は `growth_curves.json` を変えれば調整できます。

## 疲労・怪我・出場停止（#162）

### 要約

- 目的: 選手の疲労（0〜100）、怪我、黄色・赤のカードによる出場停止を、選手ごとの稼働の状態として保存します。試合の記録・特訓・週の進行で、それぞれ一度だけ更新します。
- 実装: `godot/scripts/game/player/`（`PlayerAvailabilityState`・`FatigueRules`・`FatigueService`・`InjuryService`・`AvailabilityService`・`AvailabilityMatchService`・`AvailabilityWeekPhase`・`FatigueWeekPhase`・`FatigueTrainingHooks`）と `godot/scripts/game/competition/suspension_service.gd`（`SuspensionService`）。
- 係数: `godot/data/game/fatigue_rules.json`。
- 試験: `godot/tests/game/test_player_availability.gd`（実行: `python3 -m scripts.tools.godot_runner test --one run_player_availability_checks --timeout 900`）。
- 試合核の計算は変えません。カードは、既存の判定が出した結果を出来事 `card` として記録するだけです。

### 式

- 試合の疲労の増分: `match_base_gain × clamp(走行距離 ÷ full_match_distance, 0, max_distance_ratio) × (1 + intensity_weight × (1 − 試合終了時の体力の比))`。出場量は走行距離で代用します。走行距離が0の選手は出場していないものとして疲労を変えません。
- 特訓の疲労: 予告の `fatigue_delta` を加えます。
- 週の回復（全選手、週に1回）: `weekly_recovery` を引きます。今週休養を選んだ選手は `rest_bonus` を足して引きます。0未満にはなりません。
- 疲労による能力の下げ: `下げ幅 = max_penalty × clamp((疲労 − start_fatigue) ÷ (100 − start_fatigue), 0, 1)`。試合へ渡す複製の全能力（最大体力 `MaxStamina` を含む）に `(1 − 下げ幅)` を掛けて四捨五入し、能力の範囲に収めます。保存している能力は変えません。
- 怪我の確率: `base + fatigue_weight × 疲労÷100 + load_weight × 出場量の比` に `(1 − resistance_weight × 疲労耐性)` を掛け、`0〜max_probability` に収めます。`base` は試合後が `match_base_probability`、特訓後が `training_base_probability`。疲労耐性は能力 `FatigueResistance` を0〜1に正規化した値（無ければ0.5）。
- 怪我の判定: `CampaignRandomStream` から、`availability/injury/match` か `availability/injury/training` と選手IDで作る流れを使います。流れは季と週から決まるため、選手の処理順や辞書の順には依りません。確率未満なら怪我で、種類は `durations` の重みで選びます。
- 怪我の残り週: 怪我が起きた週の終わりは減らしません。翌週以降の週の終わりに1減らし、0になったら復帰します。怪我中は出場（`AvailabilityService.can_play`）も特訓（`training_blocked`）もできません。
- カード: 黄色は大会ごとに累積します。`yellow_threshold` 枚に達すると `yellow_threshold_suspension_matches` 試合の出場停止を付け、累積を0へ戻します。赤は `red_suspension_matches` 試合です。出場停止は大会ごとに、付いた週を持ちます。その大会の自クラブの公式戦が今週消化された時だけ、週の終わりに1消化します（付いた週には減らさず、試合の無い週は減らしません。別の大会の試合やカードは、他の大会の消化を止めません）。季の終わりに `reset_yellow_at_season_end` の大会の累積を消します（`SuspensionService.reset_for_season_end`）。

### 処理の場所と順番

| 場面 | 処理 | 一回だけにする仕組み |
| --- | --- | --- |
| 公式戦の記録（`CampaignMatchService.record_official_match`） | 作業用の複製で、報酬の後に稼働の反映（カード → 出場）を行い、今週消化した大会（`WeekState.played_competition_ids`）へ入れ、成功時だけ写す | 受け取り済みの試合ID（`rewarded_match_ids`）。二度目は拒否され、状態は変わりません。 |
| 特訓の確定（`TrainingService.commit`） | 疲労の加算（`apply_fatigue`）→ 怪我の判定（`after_training`） | 1選手1週1回の特訓の記録 |
| 週の進行（`advance_week`） | `availability`（怪我の残り週・その大会の試合がある週の出場停止の消化）→ `fatigue_recovery`（回復） | 段階は週に1回だけ呼ばれます。失敗すれば週全体を拒否し、状態を変えません。 |

- 出場の反映は、走行距離が0より大きい選手だけに行います（疲労・直近の出場の週・怪我の判定・キャリアの `weeks_since_last_match` の0化）。相手チームの選手は登録されていないため対象外です。
- `PlayerGrowthWeekPhase` は、今週特訓した選手と今週出場した選手を活動として数えます（#161へ接続）。

### 保存する項目

`player_campaign_states[選手ID]["availability"]` に次の項目を持ちます。

| キー | 内容 |
| --- | --- |
| `fatigue` | 疲労（0〜100、小数第3位まで）。 |
| `injury_id` | 怪我の種類（無しは空）。 |
| `injury_weeks_remaining` | 怪我の残り週。 |
| `injury_week` | 怪我が起きた週（無しは-1）。 |
| `yellow_cards_by_competition` | 大会IDから黄色カードの累積（0の大会は入れない）。 |
| `suspended_matches_by_competition` | 大会IDから出場停止の残り試合数（0の大会は入れない）。 |
| `suspension_weeks_by_competition` | 大会IDから出場停止が付いた週（その大会の消化に使います）。 |
| `last_match_week` | 直近に出場した週（無しは-1）。 |
| `last_match_distance` | 直近の出場の走行距離。 |

- 選手の辞書の `fatigue`（#160の互換の項目）にも、同じ疲労の値を写します（正本は `availability.fatigue`）。
- 項目の無い古い保存は既定値で読みます（`availability` が無ければ `fatigue` の値、それも無ければ0）。未知の項目と型の違う値は拒否します。
- 読み直しで整数が実数になっても同じ結果になるよう、読込で数値を揃え、疲労は小数第3位に丸めて保存します。

### 係数の書き方（fatigue_rules.json）

```json
{
  "format_version": 1,
  "fatigue": {"match_base_gain": 30, "full_match_distance": 37000, "max_distance_ratio": 1.5, "intensity_weight": 0.3, "weekly_recovery": 12, "rest_bonus": 8, "match_penalty": {"start_fatigue": 50, "max_penalty": 0.15}},
  "injury": {"match_base_probability": 0.01, "training_base_probability": 0.002, "fatigue_weight": 0.08, "load_weight": 0.02, "resistance_weight": 0.5, "max_probability": 0.3, "durations": [{"id": "strain", "weeks": 1, "weight": 3}]},
  "cards": {"default": {"yellow_threshold": 5, "yellow_threshold_suspension_matches": 1, "red_suspension_matches": 1, "reset_yellow_at_season_end": true}, "competitions": {"大会ID": {"yellow_threshold": 4}}}
}
```

- `full_match_distance`（既定37000）は仮の値です。実測で後から決めます。
- `competitions` の項目は `default` の規則の上に重ねます。`durations` は1件以上必要で、週は1以上、重みは正です。

### Issueからの置き換え

- 状態の置き場所: Issueの独立した状態ではなく、キャンペーンの `player_campaign_states` の選手ごとの辞書に保存します。元のチームデータは書き換えません。
- `last_match_minutes` は `last_match_distance` に置き換えました。出場の分数が試合の結果に無いため、走行距離（`stamina` の `distance`）で出場量を代用します。
- `condition`（体調）は今回の対象外のため保存していません。
- 初期体力は試合核が直接受け取らないため、疲労による下げ幅を全能力（`MaxStamina` を含む）に掛けて代用します。
- カード: 試合核の `foul_system` が決めたカードを、出来事 `card`（`metadata.card` は YELLOW か RED）として記録します。判定は変えていません。
- 大会ID: 公式戦の `league` の値を使います（無ければ `competition_state_id`）。
- ラインナップの検証: 既存のラインナップ検証は無いため、共通の参照として `AvailabilityService.can_play(state, player_id, competition_id)` を用意しました。画面（#171）からの呼び出しは未接続です。
- 出場停止の消化: Issueの「weekly tick で消化」の形（週の進行の段階）は保ちますが、減らすのは、その大会の自クラブの公式戦が今週消化された時だけです（大会ごとの窓口）。今週消化した大会は `WeekState.played_competition_ids`（週の記録。保存は任意の項目で、無い古い保存は空として読みます）に持ちます。
- 季の境界: `SuspensionService.reset_for_season_end` は用意しましたが、季を進める処理がまだ無いため呼び出し元は未接続です。

### 試験

| 試験 | 内容 |
| --- | --- |
| 1 | 係数データの検証（版・範囲外・怪我の種類が空・カードの閾値）。 |
| 2 | 90分相当の疲労が30分相当より大きい。連戦で積もる。休養で回復が大きい。疲労が低い時は能力が変わらず、高い時は最大体力を含めて下がる。 |
| 3 | 怪我の確率は、高い疲労で増える（2000回の試行で数える）。疲労耐性が高いと下がる。 |
| 4 | 健康な選手は特訓でき、疲労が予告どおり加わる。怪我中の選手は特訓の予告・確定で拒否され、出場もできない。 |
| 5 | 怪我の残り週と出場停止を保存して読み直しても保たれる。付いた週の終わりは減らさず、その大会の試合がある翌週の終わりに1減る。 |
| 12 | 出場停止の消化は大会ごと。試合の無い週は減らさず、同じ週に受けた停止も減らさず、別の大会のカードは他の大会の消化を止めない（`_check_suspension_by_competition`）。 |
| 6 | 黄色5枚で1試合の出場停止（累積は0へ戻る）。赤で出場停止。大会ごとに独立。週の終わりに消化。季の終わりの扱い。大会の規則の上書き。 |
| 7 | 保存の前後で1週の結果が同じ。同じ種と入力で同じ。選手の処理順を変えても同じ。回復は1週1回だけ効く。 |
| 8 | 壊れた選手の状態があると週の進行は拒否され、状態は変わらない。 |
| 9 | 項目の無い古い保存を既定値で読める。未知の項目は拒否する。 |
| 10 | 試合の記録から、出場した選手の疲労・直近の出場・カード・活動の空白が反映される。同じ試合の再記録は拒否され、状態は変わらない。出来事の順を変えても結果は同じ。壊れた選手がいると記録を拒否し、状態は変わらない。 |
| 11 | 疲労の差し込み口と伸びしろの差し込み口を一つにまとめられる。疲労は稼働の状態と互換の項目の両方に入る。 |

- 既存の検査（`run_player_growth_checks`・`run_training_service_checks`・`run_campaign_week_checks`・`run_campaign_match_checks`・`run_match_action_checks`）も通ることを確かめます。


## 経営（支持率・クラブ規模・年間予算・年俸）（#165）

### 要約

- 目的: 公式戦の結果が支持率に返り、支持率と季の成績がクラブ規模と翌季の予算へ返る、軽量な経営の循環を保存します。年俸とオファーの確保は予算を超えて契約できないように制限します。
- 実装: `godot/scripts/game/club/`（`ClubEconomyRules`・`ClubState`・`SupporterService`・`ClubEconomyService`）。係数は `godot/data/game/club_economy_rules.json`。
- 接続: 公式戦の反映は `CampaignMatchService`（第4引数の `club`）から呼ばれます。季の締めは `ClubEconomyService.close_season_in_campaign` で行えますが、季を進める処理（#167）はまだ無いため、呼び出し元は未接続です。
- 試験: `godot/tests/game/test_club_economy.gd`（実行: `python3 -m scripts.tools.godot_runner test --one run_club_economy_checks --timeout 900`）。
- 経営の状態の正本は `CampaignState.club_state` の `club_economy` の項目だけです。GUIは残額を独自に計算しません（`available_budget()` を使います）。

### 式

- 支持率の変化（公式戦の1試合）: 勝ち `delta_win`（1.0）、分け `delta_draw`（0.1）、負け `delta_loss`（−0.8）を基本とします。
- 強さの比: `r = clamp((相手の強さ − 自分の強さ) ÷ 自分の強さ, −0.5, 0.5)`。自分の強さが0以下なら `r = 0`（同格）。
- 勝ち: `変化 = delta_win + win_bonus_max × max(r, 0) ÷ 0.5`（格上に勝つほど最大+0.8の加算。格下に勝っても加算しない）。
- 負け: `変化 = delta_loss − loss_penalty_max × max(−r, 0) ÷ 0.5`（格下に負けるほど最大−0.8の減点。格上に負けた時は同格と同じ）。
- 分け: `変化 = delta_draw`（強さの比は使いません）。
- 重要度: 変化に `event_multipliers[event_kind]` を掛けます（既定の `normal` は1.0）。練習試合は変化0で、収入も記録もありません。
- 支持率: `clamp(現在 + 変化, 0, 100)` を小数6桁に丸めます（保存と読み直しで値がずれないようにするため）。
- 試合の収入（今季に加算）: `round(income_base_by_scale[規模] × lerp(0.8, 1.2, 試合の前の支持率 ÷ 100))`。整数。
- 年間予算（季の締めの後に求め直す）: `round(budget_base_by_scale[規模] × lerp(0.85, 1.15, 支持率 ÷ 100))`。整数。
- 規模（季の締めのみ。1季に最大 `max_step_per_season`（1）だけ動き、範囲は1〜5）: 目標を達成（最終順位 ≤ 目標順位）かつ支持率 ≥ `up_rating`（75）なら+1。目標未達かつ支持率 ≤ `down_rating`（20）なら−1。それ以外は変えません。
- 契約と確保: 使える予算 `available_budget = annual_budget − committed_salary − cash_reserved_for_offers`。契約と確保は使える予算以下の時だけ受け付けます（負の予算になる操作は拒否）。確保はオファーIDごとに持ち、取り消すと予算が戻ります。
- 季の締め（一度だけ）: 規模と予算を更新し、今季の収入を締めます。年俸（`committed_salary`）の合計を、その季の支払い（`season_expense`）として1回だけ数えます。収支は `収入 − 年俸`。締めた後、今季の収入と支出を0に戻し、反映済みの試合IDを空にします。

### 係数の書き方（club_economy_rules.json）

| 項目 | 意味 | 検証 |
| --- | --- | --- |
| `format_version` | 版（現行 1） | 1と一致 |
| `supporter.initial_rating`・`min_rating`・`max_rating` | 支持率の初期値と範囲 | 最小 < 最大、初期値は範囲内 |
| `supporter.base_delta.win`・`draw`・`loss` | 勝ち・分け・負けの基本の変化 | 勝ちは正、負けは負 |
| `supporter.opponent_ratio_limit` | 強さの比の範囲（±） | 正 |
| `supporter.win_bonus_max`・`loss_penalty_max` | 格上に勝つ・格下に負ける時の最大加算 | 0以上 |
| `supporter.event_multipliers` | 重要度ごとの倍率。`normal` が必須 | 全て正 |
| `scale.min`・`max`・`initial` | クラブ規模の範囲と初期値（整数） | 1以上、初期値は範囲内 |
| `scale.up_rating`・`down_rating` | 規模を上げる・下げる支持率の境目 | 下の境目 < 上の境目 |
| `scale.max_step_per_season` | 1季に動く規模の上限 | 1以上、範囲の幅以下 |
| `budget.base_by_scale` | 規模ごとの基本予算（`"1"`〜`"5"` の鍵） | 範囲の全規模があり、0以上の整数 |
| `budget.multiplier_min`・`multiplier_max` | 支持率による予算の倍率の範囲 | 0より大きく、下限 ≤ 上限 |
| `income.per_official_match_by_scale` | 規模ごとの公式戦1試合の収入（整数） | 範囲の全規模があり、0以上の整数 |
| `income.multiplier_min`・`multiplier_max` | 支持率による収入の倍率の範囲 | 0より大きく、下限 ≤ 上限 |
| `target_finish_rank` | 目標順位の既定値 | 1以上の整数 |

値が不正な時は読込を失敗にし、経営の処理を始めません。お金は全て整数で扱います（予算・収入・契約・確保・収支）。

### 保存する項目

`club_state` の `club_economy` の辞書に次を保存します（他の項目は触りません）。

| 項目 | 型 | 既定値（項目が無い古い保存） |
| --- | --- | --- |
| `format_version` | 整数（1） | 1 |
| `club_id` | 文字列（キャンペーンのクラブと一致） | キャンペーンのクラブID |
| `supporter_rating` | 実数（0〜100） | `initial_rating` |
| `club_scale` | 整数（1〜5） | `scale.initial` |
| `annual_budget` | 整数 | 規模と支持率から求めた予算 |
| `committed_salary` | 整数 | 0 |
| `cash_reserved_for_offers` | 整数（`offer_reserves` の合計と一致が必要） | 0 |
| `offer_reserves` | オファーIDから正の整数への辞書 | 空 |
| `season_income`・`season_expense` | 整数 | 0 |
| `target_finish_rank` | 整数（1以上） | `default_target_finish_rank` |
| `applied_match_ids` | 文字列の一覧（今季に反映した公式戦のID。重複は不可） | 空 |
| `last_closed_season` | 整数（締めた最後の季。0は未締め） | 0 |

数値は、読み直しで実数になっても整数の項目は整数として読みます（`12.0` は `12`）。小数の部分がある整数の項目は拒否します。

### 二重に効かない仕組み

- 公式戦の反映: 同じ試合は、キャンペーンの受け取り済みの試合ID（`rewarded_match_ids`）で記録が拒否されるため、反映も一度だけになります。クラブ側も `applied_match_ids` で同じ季内の二重を拒否します（季の締めで空に戻ります）。
- 季の締め: `last_closed_season` より新しい季だけ締められます。同じ季の二度目は拒否し、年俸は一度だけ数えられます。締めは状態の季（`CampaignState.season`）と一致する時だけ行えます（`close_season_in_campaign`）。
- 失敗: 反映・締め・契約・確保は、検証が全て済んでから書き換えます。失敗した時は `club_state` を変えません。

### 数シーズンの例

前提: 1季30試合、全て同格（自分の強さ100、相手100）。季の初めに予算の8割を契約（`annual_budget × 0.8` の整数）。最終順位は、勝ち続けるは1位、負け続けるは10位、五分は5位（目標順位8）。収入・年俸・収支は季の締めの値です。

| 場合 | 季 | 支持率 | 規模 | 予算 | 収入 | 年俸 | 収支 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 勝ち続ける | 1 | 80.0 | 3→4 | 3815 | 2539 | 1920 | 619 |
| 勝ち続ける | 2 | 100.0 | 4→5 | 5750 | 3868 | 3052 | 816 |
| 勝ち続ける | 3〜5 | 100.0 | 5 | 5750 | 5760 | 4600 | 1160 |
| 負け続ける | 1 | 26.0 | 3 | 2227 | 2288 | 1920 | 368 |
| 負け続ける | 2 | 2.0 | 3→2 | 1370 | 2058 | 1781 | 277 |
| 負け続ける | 3 | 0.0 | 2→1 | 850 | 1200 | 1096 | 104 |
| 負け続ける | 4〜5 | 0.0 | 1 | 850 | 720 | 680 | 40 |
| 五分（勝ちと負けを交互） | 1〜5 | 53.0・56.0・59.0・62.0・65.0 | 3 | 2422〜2508 | 2419〜2533 | 1920〜1988 | 499〜545 |

読み取り:

- お金: 収支は 40〜1160 の範囲に収まり、予算は 850〜5750 の表の範囲に留まります。残高は繰り越さないため、収支が累積して膨らむことはありません。
- 支持率: 範囲（0〜100）の中に収まります。ただし、勝ち続ける・負け続けるクラブは季2〜3で上限・下限に届き、その後は動きません（固着）。仕様の基本の変化（勝ち+1.0、負け−0.8、強さの加算を含む）では、同格の相手に対して勝率が約44%（0.8 ÷ 1.8）を超えると上がり、下回ると下がります。五分（勝率50%）は1季に+3で緩やかに上がり続けます。
- 規模: 1季に最大1だけ動きます。上限・下限で止まります。

### Issueからの置き換え

- 引数の型: `MatchResult` と `StrengthContext` は既存の定義に合わせ、試合は `LeagueSeasonState` の公式戦の辞書（`id`・`home_id`・`away_id`・`home_score`・`away_score`・`played`）、強さと公式戦の区別は `RewardContext` を使います。
- `apply_official_result` の戻り値: `SupporterChange` は作らず、辞書（`ok`・`error`・`official`・`supporter_before`・`supporter_after`・`delta`・`income`）で返します（既存の `record_official_match` と同じ形）。
- `close_season` の引数: `SeasonSummary` は作らず、辞書（`season`・`final_rank`）を受けます。戻り値は `ClubSeasonResult` の代わりの辞書です。
- 「ClubState正本化」: `ClubState` は `club_state` の中の項目を読み書きする型で、別の保存ファイルは作りません。
- 年俸の支払い: Issueは時期を指定していないため、季の締めに1回だけ数えます。試合ごとの支払いは行いません。
- 現金の残高: Issueのモデルに残高が無いため、作りません。収支は季の締めで表示するだけです。
- `release_offer_reserve(...)` の引数: `(club, offer_id)` です。
- 目標順位の設定: 設定する処理は無く、`default_target_finish_rank` と保存の値で決めます（#166・#167で設定します）。

### 試験

| 試験 | 内容 |
| --- | --- |
| 1 | 係数の検証（版・規模の予算の欠落・倍率0・normalの欠落・境目の順）。 |
| 2 | 同格の勝ち分け負け（+1.0・+0.1・−0.8）。格上に勝つ変化が同格の勝ちより大きい（1.8）。格下に負ける変化が同格の負けより小さい（−1.6）。格上に負けた時は同格と同じ。重要度の倍率（1.5）。 |
| 3 | 練習試合は変化0で、収入も記録も増えない。支持率は範囲（0〜100）で止まる。 |
| 4 | 予算の式の正解（2400・2580・850・5750・1456・3500）。収入の正解（80・192）。 |
| 5 | 規模は1季に最大1だけ上下し、上限・下限で止まる。条件が揃わない時は変えない。 |
| 6 | 予算を超える契約は拒否され、状態が変わらない。予算ちょうどは受け付ける。オファーの確保で使える予算が減り、取り消しで戻る。同じIDと超過の確保は拒否する。 |
| 7 | 同じ試合の二度目の反映は拒否され、状態が変わらない。季の締めは二度目が拒否され、年俸は一度だけ数えられる。過去の季の締めと季0を拒否する。 |
| 8 | キャンペーンの公式戦の記録に経営の反映を含め、支持率が1回だけ変わる。二度目の記録は拒否され、状態が変わらない（`CampaignMatchService` の第4引数）。 |
| 9 | 保存して読み直した経営の項目が元と同じ。読み直した状態で次の反映を行った結果が元と同じ。読み直した状態でも同じ試合は拒否される。 |
| 10 | 項目の無い古い保存（`club_state` が null）は既定値で読む。他の項目がある保存では他の項目を残す。一部の項目だけの保存は無い項目を既定値にする（予算は読んだ支持率から求める）。整数が実数で来ても整数として読む。範囲外・確保の合計の不一致・同じ試合IDの重複・クラブIDの不一致は拒否する。 |
| 11 | 勝ち続ける・負け続ける・五分の数シーズン（上の例）。支持率・規模・予算・収支が範囲に収まる。 |

- 既存の検査（`run_campaign_week_checks`・`run_campaign_match_checks`）も通ることを確かめます。

### 未解決

- 季を進める処理（#167）はまだ無いため、`close_season_in_campaign` は呼ばれません。呼び出しの接続は残ります。
- 公式戦の反映の入口（`CampaignMatchService` の第4引数）を、連携（#163）の組立てで渡す必要があります。未指定の時は反映しません。
- 勝ち続ける・負け続けるクラブが上限・下限に固着する性質は、Issueの式どおりです。回帰や上限の設計は、仕様の見直しとして決めてください。
- 一度予算が下がって契約が超過した時は、新しい契約だけ拒否されます。超過した契約の解除は #166・#167 で扱います。
- 試合の収入の係数（`income`）と目標順位の既定値（8）は、Issueに無かったため仮の値です。
- 試合の重要度（`event_kind`）は、公式戦の辞書の `event_kind` の値を読みます（無ければ `normal`）。大会の設定からの入力は #163 以降です。

## 移籍市場・オファー・25人枠・契約（#166）

### 要約

キャンペーンの中に移籍市場を持ちます。候補（自由契約と他クラブの選手）を週ごとに決まった乱数で作り、オファーは返答の週に相手の返答を決めます。受諾した時だけ、選手を複製の上で移し、予算の予約を確定へ移します。契約は1年（既定）で、季の終わりは `TransferService.close_season` の一つの窓口だけで処理します。係数は `godot/data/game/transfer_rules.json` に置き、読込時に検証します。

### 流れ

1. 季の初めに、自クラブのチームを `TransferService.register_team_contracts` で登録します。選手のIDは `クラブID/元のID` に付け直した複製で扱います（元のチームデータは書き換えません）。年俸は能力・伸びしろ・実績の倍率から `TransferPricing.suggested_salary` で求めます。
2. 週の交渉の段階（`TransferWeekPhase`）で、返答の週になったオファーを解決し、次の週の候補を作ります（`resolve_week` と `refresh_pool`）。
3. オファーは `submit_offer` で出します。自由契約は同じ週に決まります（提示が基準年俸の `free_agent_min_ratio` 倍以上で受諾）。他クラブの選手は予算を予約し、返答の週を決めます。
4. 返答は、その週の最初の状態で全オファーの受諾率と乱数を求めてから、受諾率の高い順（同点はオファーIDの順）に成立させます。25人枠を超える成立は拒否します。オファーIDの並びは結果に影響しません。
5. 季の終わりは `close_season(state, {season, final_rank})` を一度呼びます。切れる契約（今季末の有効な契約）は、更改されていなければ自由契約へ戻し、保留のオファーは期限切れにして予約を解放し、切れた年俸の合計を契約の一覧から求めて経営の締め（`ClubEconomyService.close_season_in_campaign`）に渡します。先発が最低人数を割る締めは拒否します。締めた季は二度と締めず、締めの後の更改・解雇も拒否するため、年俸を二重に引きません。

取引は全て `_transact` で複製の上で行い、成功し、移籍市場の保存の形が整合している時だけ反映します。

### 式

- 基準年俸: `max(minimum, roundi(roundi(base + overall × overall_weight + potential × potential_weight) × 倍率))`（整数）。倍率は記録が無い選手が1.0、記録がある選手は `performance_min`〜`performance_max` の範囲。
- 実績の倍率: 今季の記録（出場時間の分数と得点）から、`score = minutes_weight × min(1, 分数 / full_minutes) + goal_weight × min(1, 得点 / full_goals)` を求め、`lerp(performance_min, performance_max, score)` にする。分数は体力の出来事（`stamina`）の `minutes` の合計です。分数の無い古い記録は、出場1回を90分として代用します（`TransferPricing.LEGACY_MINUTES_PER_APPEARANCE`）。季の終わり（`begin_season_end` と締め）で市場の記録へ反映します。
- 受諾の確率: `base + salary_ratio × salary_ratio_weight + club_scale × club_scale_weight + opportunity × opportunity_weight` を `min`〜`max` に収める。
- 乱数は `CampaignRandomStream` だけを使います（`transfer/pool/free`、`transfer/pool/contracted`、`transfer/offer/<オファーID>`）。候補は ID の並びを整列してから選ぶので、辞書の並びでは結果が変わりません。オファーIDは `offer-<選手ID>-w<週>` で、同じ週の二度目は拒否されるので乱数を引き直せません。

### 選手IDと先発の扱い

- 選手IDは `クラブID/元のID`（区切りは `/`。`:` は #163 の組のキーが使うため使いません）。`TransferPlayerIds.scope_choice` と `scope_record` で付けます。既に付いていれば付け直さないので、何度通しても同じです。元のIDは raw の `元のID` に残します。
- 先発の印は市場の記録にあり、獲得した選手は自クラブでは控えになります（印は偽）。試合用のチームは `build_club_team_choice` が作り、先発の印の選手を先発（元のチームの順）、残りを控えにします。先発が `min_starters` に足りない時は控えから補います（GKが先発に居なければ控えのGKを先に、残りは IDの順）。解雇と締めも同じ補いを使うので、数え方は試合用のチームと一致します。

### 予算の扱い

- 開始時の登録は予算を超えても行います（超えたクラブは新しい契約だけ拒否されます）。
- 更改は、年俸を上げる時だけ予算に収まる必要があります。年俸を下げる更改は予算の超過中でも許され、予算内へ戻せます（`ClubEconomyService.change_committed_salary`）。
- 開始時の年俸の確認（`_check_starting_payroll_fits`）: 配布版の全40チームを、三つの種（`CAMPAIGN_SEED+30`〜`+32`）で登録したときの年俸合計の最大は 1879・2050・1989 で、規模3の予算 2400 に収まります。`potential_weight` は 120 だと最大 2800 で超えたため、60 にしました。伸びしろ 0.5・倍率 1.0 で数えた最大は 1900 です。

### データの書き方（transfer_rules.json）

- `format_version`: 1。
- `roster`: `max_players`（25）、`min_starters`（7）、`max_starters`（11）、`min_goalkeepers`（1）、`goalkeeper_position_y`（11）。
- `salary`: `base`、`overall_weight`、`potential_weight`（60）、`performance_min`（0.85）、`performance_max`（1.2）、`minimum`（1以上）、`overall_max`（能力の上限、1以上）。
- `performance`: `full_minutes`（900。満点の出場時間の分数、1以上の整数）、`full_goals`（10。1以上の整数）、`minutes_weight`（0.6）、`goal_weight`（0.4）（重みは0〜1で、合計が1）。
- `pool`: `free_agent_max`、`contracted_max`（候補の上限、1以上）。
- `window`: `deadline_week`（移籍期限の週）。
- `negotiation`: `resolve_min_weeks`、`resolve_max_weeks`（返答までの週、1以上かつ最小以下でない）、`free_agent_min_ratio`（0より大きい）、`acceptance`（`base`、`salary_ratio_weight`、`club_scale_weight`、`opportunity_weight`、`min`、`max`。確率は0〜1）。
- `contract`: `length_seasons`（1のみ）。

読込（`TransferRules.from_payload`）で範囲を確かめ、外れた値は `ok: false` と `error` を返します。

### 保存する項目

`CampaignState.transfer_market`（省略可能。空の時は保存に書きません）。中身は `TransferMarketState.to_section` の形です。

- `window_open`、`deadline_week`、`pool_week`、`free_agent_ids`、`visible_player_ids`、`contract_settled_season`。
- `contracts`: 選手ID → `PlayerContract`（`player_id`、`club_id`、`salary`、`start_season`、`end_season`、`status`）。
- `records`: 選手ID → 選手の記録（能力・伸びしろ・倍率・先発の印）。契約と記録は一対一で、読込時に確かめます。
- `pending_offers`、`settled_offers`。
- 選手の状態（`player_campaign_states`）の中に `season_record`（`{season, appearances, goals, minutes}`。`minutes` は体力の出来事の分数があった時だけ持ち、実数で積みます）を持ちます（`PlayerSeasonRecord`）。公式戦の記録の反映で1試合1回だけ増えます（`CampaignMatchService.record_official_match` の差し込み）。

古い保存（キーが無い）はそのまま読めます。版が合わない市場や、契約と記録が対応しない保存は読込を拒否します。保存の前後で内容は同じです（JSONの読込で実数になる数値は値として同じです）。

### 契約成立と連携（#163）の接続

- 開始時点に在籍する選手は、`TransferService.register_team_contracts` の中で `PlayerTacticalFamiliarity.register(…, false)`（既存）として慣れを登録します。登録済みの慣れは変えません。
- 契約が成立したら `_on_contract_signed` が `PlayerTacticalFamiliarity.register(…, true)`（新加入）を呼びます。自由契約の獲得と、既契約の受諾の両方で呼ばれます。
- 退団（解雇・締めで切れて自由契約へ戻す時）は `_forget_cohesion` で、選手の慣れの項目を外し、その選手を含むクラブの連携の組の値（`pair_values`）も外します。戻ってきた選手は新加入として数え直します。組の値は残りの選手の組だけが残ります。
- 選手IDは、キャンペーンの一意のID（`クラブID/元のID`、区切りは `/`）で統一します。連携の組・`judgement_input`・試合の記録・疲労・成長・特訓・移籍が同じIDを使います。試合へ渡すチームデータは `TransferPlayerIds.scope_choice` で付け直してから作ります。
- 公式戦の反映の順番（`CampaignMatchService.record_official_match`、作業用の複製の中）: 試合の完了の記録 → 報酬（課題の在庫） → 支持率と収入（`club`） → 稼働（疲労・怪我・出場停止、`availability`） → 連携と戦術の慣れ（`cohesion`） → 今季の出場時間・出場数・得点（`PlayerSeasonRecord`） → 今週の大会の消化 → 受け取り済みの印。どれか一つでも失敗すると、複製を捨てて元の状態のままにします。
- 記録の前の確認: 結果に `fixture_id`・`home_id`・`away_id` が揃っている時だけ、リーグの試合（ID・両チーム）と一致するかを確かめます。違えば何も変えずに失敗します。揃っていない結果は従来どおり通します。
- 自クラブの出来事だけを使います（稼働・出場時間・得点・連携）。相手チームが同じ選手IDを持っていても数えません（`team_id` が自クラブのIDと一致する出来事だけ）。
- 出場時間は丸めずに実数で積みます。分数が0の体力の出来事は出場に数えません（疲労・直近の出場・出場数のどれも増やさない）。
- 刻み上限で終わった試合（`finish_reason` が `step_limit`）の分数は、試合の時計（`game_time`）で止めた時点までの経過です。時計は `match_seconds` で止まり、ロスタイムは無いため、時計の分数を超えません（試験: `test_campaign_flow.gd` の `_check_cut_match_clock`）。
- 通しの試験（`godot/tests/game/test_campaign_flow.gd`、`KADOCALCIO_CAMPAIGN_FLOW_TESTS:`、`run_campaign_flow_checks`）は、新しいキャンペーン → 実際のチーム2つの登録 → 記録つきの公式戦 → 特訓 → 自由契約の獲得と保留のオファー → 週の進行 → 保存と読み直し → 次の試合のチームデータ（能力・疲労・連携の係数・獲得した選手）を通し、同じ種で2回行って同じ結果になることを確かめます。

### 試験

`godot/tests/game/test_transfer_market.gd`（`KADOCALCIO_TRANSFER_MARKET_TESTS:`）。`run_transfer_market_checks` から実行します。人数（24→25で受諾・25で拒否）、予算不足の拒否、自由契約の経路、返答の週と結果の順、期限と取り消し、全経路の後の予約と確定の一致、更改・解雇・控えからの補い、締めの窓口（未処理の拒否・切れた年俸の求め方・締めの後の二重の引き落としの防止）、予約から確定への一操作、選手IDの付け直し（同じ元のIDの別クラブ登録）、保存の整合（契約と記録の欠落の拒否）、季の集計と実績の倍率、開始時の予算の超過、開始時の年俸の確認、候補と保存（古い保存の読込を含む）、同じ種で同じ結果、試合用のチームと選手の状態の反映です。

### 未解決

- 季を進める処理（#167）はまだ無いため、`TransferService.close_season` は呼ばれません。#167 はこの窓口だけを呼べば、切れる契約・オファー・経営の締めが一度に行われます。
- 配布の試合の組（リーグの `choices_by_id`）は、まだ元のIDのままです。キャンペーンの試合で選手IDを統一するには、呼び出し側（リーグ側）がクラブのチームを `TransferPlayerIds.scope_choice` で付け直してから使う必要があります。通しの試験は付け直したチームで行っています。
- 係数（満点の分数 900・得点 10、分数の重み 0.6、倍率 0.85〜1.20、`potential_weight` 60）は仮の値です。
- 保存の中の `club_state` の数値は、JSONの読込で実数になります（#165 の既存の仕様）。試験は値の比較で確かめます。
- ラインナップの画面（#171）は作っていません。

## 連携・戦術理解・プレイパターン成長（#163）

### 要約

公式戦の出場を記録し、クラブの連携（チーム全体と選手の組）と選手の戦術の慣れ（役割・ゾーン・戦術）を育てます。育った値は試合の判断（パスの受け手・サポートの動き・守備のカバー）へ係数として掛けられます。能力値は書き換えません。係数は試合を始める時の任意の入力で、入力が無い試合は今までと1ビットも変わりません。判断の係数は、パスは出し手と受け手の組ごと、サポートとカバーは選手ごとに決まります。

### 式

- 係数の変換: `factor(v, s) = clamp(1 + s × (clamp(v, 0, 100) − 50) / 50, 1 − s, 1 + s)`。`v = 50` は必ず 1.0。
- 判断の材料の重みつき平均 `v` に上の変換を掛けます。幅 `s` は判断ごとに決まります（下表）。

| 判断 | 幅 | 材料と重み | 係数を作る単位 |
| --- | --- | --- | --- |
| パスの受け手（`pass_receive`） | ±8% | 出し手と受け手の組 0.5・受け手の役割 0.25・戦術 0.25 | 出し手 → 受け手の組ごと |
| サポートの動き（`support_move`） | ±10% | 先発との組の平均 0.5・役割 0.25・ゾーン 0.25 | 選手ごと |
| 守備のカバー（`defensive_cover`） | ±10% | 先発との組の平均 0.5・役割 0.25・ゾーン 0.25 | 選手ごと |

- 「先発との組の平均」は、その選手と先発（試合の開始時の先発11人）の他の選手との組の値の平均です。途中出場の選手も、先発との組の平均で係数を持ちます。
- 連携の上がり（1試合）: 直近の先発の並びと共通する先発の割合を `continuity` とすると、チームの値 += `team_gain_per_match × continuity`。同じ先発の並びが続くと `continuity_bonus` を加えます。初回は直近の並びが無いので上がりは 0 です。
- 組の上がり: 同時に出た分数 `overlap`（分）で、組の値 += `pair_gain_per_match × overlap / full_match_minutes`。
- 役割・ゾーンの慣れ: 出た分数で `familiarity_gain_per_match × 分数 / full_match_minutes` を増やします（上限 100）。
- 週の低下（`cohesion_decay` 段階、1週1回）: 出場の週を1進めます。全選手の在籍週と未出場週を 1 増やします。両方が `idle_weeks` 以上出ていない組は、値 × (1 − `weekly_rate`)。クラブの未試合週が `idle_weeks` 以上の時、チームの値も同じ率で下がります。

### データの書き方（cohesion_rules.json）

- `format_version`: 1 固定。
- `initial`: 既存の選手の初期値（`team_value`・`pair_value`・`role_value`・`zone_value`・`tactic_value`）と、新加入の初期値（`new_member_pair_value`・`new_member_role_value`・`new_member_zone_value`）。既存の選手は組 10・役割 20・ゾーン 20、新加入は組 0・役割 10・ゾーン 10 です。
- `limits`: 値の下限・上限（0〜100）。
- `match`: `full_match_minutes`（90）・`pair_gain_per_match`・`team_gain_per_match`・`continuity_bonus`・`familiarity_gain_per_match`。
- `decay`: `idle_weeks`（4）・`weekly_rate`（0.005）。
- `judgement`: 上の表の判断ごとに `strength`（幅と同じ値を書く）と `weights`（材料の重み。名前は pair・role・tactic・zone）。`strength` が許容幅（`JudgementMultipliers.LIMITS`）を超えると、読込の時点で拒否します。幅はコードの定数だけが持ちます。
- 係数の読込は `CohesionRules`（`load_from_path`・`from_payload`）で行い、版・範囲・成分名・幅を検査します。

### 保存する項目

- `club_state` の `team_cohesion`: `team_id`・`team_value`・`pair_values`・`tactic_values`・`last_lineup_signature`・`weeks_since_match`。組のキーは、小さい方の選手IDの長さ・`:`・二人の選手IDを続けた形です（IDに `:` が入っても読み分けられます。`TeamCohesionState.pair_ids` で二人に戻せます）。
- 選手の辞書の `tactical_familiarity`: `established`（既存の選手か）・`role_values`・`zone_values`・`weeks_at_club`・`weeks_since_played`。
- 記録の無い古い保存の選手は、開始時点から在籍していた既存の選手として読みます（役割 20）。開始後に入った選手は `PlayerTacticalFamiliarity.register(entry, id, true)` で新加入として登録します（#166 の契約成立の時に呼ぶ）。既に記録がある選手は変えません。
- 週の数値は保存時に実数（`float`）へそろえるため、保存の前後で同じ内容になります。

### 試合への渡し方

- 入力: チーム選択の辞書の `judgement_multipliers`。項目が無いチームは係数 1 です。両チームに別々に渡せます（裏試合の計算用プロセスも同じ項目を受けます）。
- 入力の形（どれも任意。空の辞書は係数なしと同じ結果）:
  - `pass_receive`: 出し手の選手ID → {受け手の選手ID: 係数}。
  - `support_move`: 選手ID → 係数。
  - `defensive_cover`: 選手ID → 係数。
  - `player_ids`: `{"starters": [...], "bench": [...]}`。先発と控えの記録と同じ順の選手IDです（係数の入力がある時に必須）。選手IDは記録の `raw` の `ID`（無ければ `選手ID`、さらに無ければ背番号）と同じものにします。
- 係数の幅の外・未知の名前・数でない値・形の違い・選手IDの数の不一致は、試合の開始時に拒否します（試合の入力の検査）。
- 表は試合の開始時に一度だけ作り、選手の辞書（メタ情報）に選手IDを付けます。試合中は表を引くだけで、入力は読み直しません。
- 試合側の掛け方: `PassDecisionSystem`（候補ごとの受け手の評価）・`OffBallSystem`（動く選手の評価）・`DefensiveActionSystem`（カバーの評価）で、係数が 1 でない時だけ掛けます。能力値は変わりません。
- 交代で入った選手は、控えの記録に付けた選手ID（`reset_roster` が `judgement_player_id` として控えの記録ごとに付けたもの）を引き継ぎます（`TeamState.bind_judgement_id`）。控えの並びの番号では引かないため、交代で控えが詰まっても他の選手の係数を引きません。
- 出場の区間: `MatchActionRecorder` が先発（入った時刻 0）・交代（`record_substitution`）・退場（赤）を記録し、`stamina` の metadata に `entry`・`exit`・`minutes`・`role`・`zone`・`tactic` を入れます。出来事の上限を超えても、出場の記録・得点・カードは残します（`MatchActionLog.KEPT_KINDS`）。
- 出場の分数は疲労にも使います。`last_match_minutes` を選手の稼働の状態へ保存します。分数の項目がある記録は分数だけで判断し（0分なら出場していない）、項目が無い古い記録だけ走行距離で代用します。

### Issueからの置き換え

- 状態の置き場所: Issueの独立した状態の型ではなく、`club_state` と `player_campaign_states` の辞書（`TeamCohesionState`・`PlayerTacticalFamiliarity` が読み書きする形）にしました。
- 役割の名前: 既存の `GK`・`DF`・`MF`・`FW` をそのまま使います。
- ゾーンの名前: 既存の `zone_near`・`zone_far` を使います。DF・GKは `zone_near`、MF・FWは `zone_far` としました（試合側に細かいゾーン定義が無いため）。
- 戦術の名前: チームデータの `tactic`（無ければ `BALANCE`）をそのまま使います。
- 判断の係数: 先発の組の平均を一つにまとめるのではなく、パスは組ごと、サポートとカバーは選手ごとに作ります。ただし、係数の表は入力（`judgement_multipliers`）として外から渡し、作るのは `CohesionService.judgement_input` です。選手別の能力の係数は #164 の対象です。
- 分数: 出場の分数は試合の記録（区間）から取ります。`last_match_distance` は分数が取れた時に置き換えます。

### 試験

`godot/tests/game/test_team_cohesion.gd`（`run_team_cohesion_checks`）で、係数の変換、判断の掛け方、入力の検査（幅・未知の名前・形・選手IDの数）、出場の記録の増減と上限、並びの順による変化の無さ、週の低下（1週1回・4週以上）、保存の往復、古い保存の既定値と新加入の登録、失敗時の状態の不変、試合の区間からの分数、分数による疲労（0分は距離で代用しない）、係数データの幅の検査、出来事の上限（出場・得点・カードは残る）、`:` を含むIDの組と係数、途中出場の選手の表、入力なしの試合と空の係数の試合の同一性、係数を渡した試合の再現、同じ局面の受け手の選ばれ方（係数なし・一人目を高くした表・二人目を高くした表で、同じ種で6000刻みの局面を3通りの係数の配置で進め、受け手の選ばれ方を数える）を確かめます。

性能と結果の同一性: `tests/match_kernel_bench.gd` の `--mode hash --pair 1 2 --matches 2 --hash-steps 3000` で、入力なしの124値が変更前と一致します。`--mode time`（交互に3回、最小値）で、入力なしの速さは変更前（8b83774）からの増減を測りました（下の数値）。入力ありの速さは `--judgement` を付けて測りました。

## 監督の戦術（#164）

- 目的: 監督が試合前に相手へ合わせて戦術を設定し、試合中は許可された窓だけ変更できるようにします。GUIは試合の内部の変数を直接変えず、`MatchKernel.apply_tactics`（または操作 `TACTICS`）の命令（SET_TACTICS・SET_MARK_TARGET・SET_ROLE）だけを通します。
- 状態: 効果・窓・版・記録と再生・係数の検査を実装済みです。画面（HUD・入力・保存）は #171、最終の係数の調整は #172 です。
- 係数: `godot/data/game/tactics_rules.json`（読込時に幅を検査します）。

### 項目と効き方

| 項目 | 水準 | 効き方（試合の中） |
|---|---|---|
| 攻撃の姿勢（attack_mentality） | -2..2 | シュートの効用を 1 ± 0.1 × 水準で掛け、パス・ドリブルの危険を 1 ∓ 0.12 × 水準で掛けます。前へのパスの効用へ 0.05 × 水準を足します（位置は変えません）。 |
| 守備ライン（defensive_line） | -2..2 | 全員のゾーン上の前後（進行）を 0.02 × 水準だけずらします。 |
| 横幅（width） | -2..2 | 陣形の横の広がりを 1 ± 0.07 × 水準で掛けます。 |
| プレス（pressing） | -2..2 | プレスの効用へ 0.05 × 水準を足し、プレスの疲労を 1 + 0.12 × 水準で掛けます。 |
| テンポ（tempo） | -2..2 | 判断の間隔（再判断）を 1 - 0.2 × 水準で掛けます。パスの速さは変えません（下の逸脱）。 |
| 重点のマーク（marking_mode・key_opponent_player_id） | none / close / deny_space | 指定の相手（要注意選手）に、近い順の `marking.max_markers`（2）人だけが寄ります。マークの効用を加えます（close 0.18・deny_space 0.08）。 |
| 役割（role_overrides） | FW / MF / DF | 先発の役割を前後へずらします（FW +0.03、DF -0.03。陣形の役割との差で計算）。 |
| 陣形（formation_id） | 既存の雛形の名前・空 | 先発の配置を雛形へ並べ直します（エディタの割り当てと同じ）。空は試合の初めの配置のままです。 |

- 全項目が 0（標準）の戦術、または戦術の入力が無い試合は、表を作らず今と同じ計算になります（ハッシュで確認）。
- 係数は `MatchTacticsTable`（表）に一度だけ作ります。試合中は表の数値を読むだけで、判断ごとに辞書を検査しません。

### 変更できる窓と版

| 窓 | 変えられる項目 | 開く条件 |
|---|---|---|
| 試合前（PRE_MATCH） | 全項目 | 試合の開始前 |
| 前半終了の案内（HALF_TIME） | 全項目 | 前半終了の案内の間（既定は2.4秒で自動再開。入力の任意設定 `hold_half_time` が真の時は、続ける入力 RESUME まで止まります） |
| 交代の停止（STOPPAGE_SUBSTITUTION） | 攻撃の姿勢・プレス・役割（マークは拒否） | 交代が成立し、次の再開がスローイン・ゴールキック・コーナーキックの時だけ |
| プレー中・試合終了・フリーキック・PK・得点後の再開 | 拒否 | — |

- 交代の停止の窓は、ボールが場外へ出た再開（スローイン・ゴールキック・コーナーキック）に限ります。ファウルによる停止（フリーキック・PK）では交代があっても開きません（試験済み）。得点後は再開待ちにならないため開きません。
- 版（revision）が一致しない命令は古い更新として拒否し、何も変えません。受理された時だけ版を一つ上げます。
- 拒否された命令は状態を変えず、記録にも残りません。

### 記録と再生

- 受理した監督の変更は、試合の操作列に `{"kind":"TACTICS","request":...}` として残ります（開始の前の変更は、START の前に置きます）。`MatchKernel.enable_operation_record()` で記録を始め、`recorded_input()` で再生できる入力を得ます。
- 試験: 試合前・前半終了の窓の変更を受理した試合を、記録から再生すると最後の状態の観測（`observe()`）が元の試合と一致します（種 2 つ）。
- 未検査: 交代の停止の変更を含む再生は、検査の試合で交代が前半に集中し、後半の停止の窓が開かなかったため、まだ確かめていません（窓の受理と停止の条件は単体で確かめています）。
- 参照実装（Python の `match_session`）は TACTICS を扱わず、受け取ると明確に拒否します。

### 交代と要注意選手

- 交代で入る選手は、退く選手の役割の加算を引き継ぎます（`MatchTacticsTable.inherit_role`）。陣形を変えた後の交代では、入る選手は退く選手の席の配置と役割も受け継ぎます（`TeamState.seat_cell_list`）。
- 席の配置は、陣形を変えた後だけ `TeamState` のメタ情報に置きます（ハッシュの対象にしないため、変数は足していません）。
- 陣形の計画と役割は、今ピッチにいる選手の席から計算します（`TeamState.seat_roles_for_cells`・`on_pitch_ids`）。退場者も席に残るため、10人の時も計画は 11 席のままです。
- 役割の指定と重点の相手は、今使える選手（ピッチの選手と控え。`TeamState.live_roster_ids`）に限ります。交代で退いた選手のIDは拒否します。
- 要注意選手が退場した時、マークの特別扱いは外れ、通常の守備に戻ります（`DefensiveActionSystem._key_opponent`）。

### 陣形（formation_id）の決まり

- 陣形の雛形と割り当ては既存のエディタの仕組み（`TeamEditorFormation.apply_formation`）を使い、GKは元の配置のままにします。先発は GK 一人と GK 以外の 10 人です（`TacticsFormation.plan`）。
- 役割は変更後の配置から決まります。役割の指定（role_overrides）は変更後の役割との差で効くため、差が無くなれば加算は 0 になります（拒否はしません）。
- 陣形を変えるのは試合前と前半終了の案内の間だけです。計画が失敗した時（既存にない陣形・GK が一人でない）は変更を拒否し、配置は変えません。
- 試合前の保存（`TacticsService.apply_pre_match`）も、命令名・項目の組・窓・陣形の計画・役割の検査を試合中と同じ規則で通します。

### 測った数値（home のみ変える、8 種の平均 ± 標準誤差）

計測は `godot/tests/match_tactics_bench.gd`（10800 刻み、away は標準、種 8 つ）。交代は試合の計測の設定に控えが無いため 0 です（交代の効果は計っていません）。

| 項目 | -2 | 0（標準） | +2 | 指標（向き） |
|---|---|---|---|---|
| 守備ライン | 守備の進行 0.203±0.008 | 0.240±0.006 | 0.272±0.006 | 正しい（守備の平均進行） |
| 守備ライン | 攻撃側の平均進行 0.310±0.009 | 0.329±0.008 | 0.353±0.005 | 正しい |
| 横幅 | 間隔 318±1 | 356±1 | 388±1 | 正しい |
| プレス | 刻み数 194±30 | 961±79 | 1381±150 | 正しい |
| プレス | 試合の平均の体力 0.422±0.005 | 0.419±0.009 | 0.417±0.006 | ほぼ変わらない（下の注） |
| テンポ | 判断 8454±160 | 11900±370 | 17680±450 | 正しい（単調） |
| マーク | 刻み数（deny_space）4531±220 | 4025±220 | 3813±360（close） | 向きは不確か（差は約1.6標準誤差） |
| 攻撃の姿勢 | 前への効用の割合 0.595±0.027 | 0.653±0.038 | 0.650±0.020 | 向きは正しいが差は小さい |
| 攻撃の姿勢 | 攻撃側の平均進行 0.336±0.006 | 0.329±0.008 | 0.335±0.005 | 効果なし（位置の指標には出ない） |
| 陣形 | 4-3-3 進行 0.357±0.012（後ろは 5.5 人） | 0.329 | 5-4-1 0.321±0.008（後ろは 7.1 人） | 正しい |
| 役割 | FW→DF（-2）進行 0.422±0.006 | — | DF→FW（+2）進行 0.271±0.006 | 変えた選手の平均。同じ選手の標準との比較は未計測 |

- 全項目 ±2（両チーム、3 種の平均の旧測定）: 守備の前後 0.21 → 0.28、横の間隔 314 → 388、プレス 223 → 1561、判断 9405 → 15763。得点・シュート・パス成功（約 71〜76%）は現実的な範囲です。
- 攻撃の姿勢の残課題: 前への効用の割合は 0.595 → 0.650 で向きは合いますが、攻撃側の位置・敵陣での保持・敵陣への深い侵入・後ろに残る人数・ボールを失う回数（34〜39 回）の差は、標準誤差の中に埋もれています。係数（forward_pass_per_level 0.05）を 0.15 に上げる案を検討しましたが、数値の再測定は未実施です（次の作業）。
- プレス +2 の体力: 試合の平均の体力は 0.422 → 0.417（差は 1 標準誤差以内）。プレス中の刻みごとの減りは 1.8 倍（単体試験 0.031 → 0.056）ですが、プレスをしない刻みで回復するため、試合の平均にはほとんど出ません。前回の「試合の終わりの比率が上がる」は 3 種の終点での値で、今回の平均では見えません。係数は変えていません。
- テンポの単調性は判断の回数で確かめています（8454 → 11900 → 17680）。

### 計算の時間とハッシュ

- ハッシュ（`--mode hash --pair 1 2 --matches 2 --hash-steps 3000`）: 戦術なし・全項目 0 の標準の戦術（`--standard-tactics`）とも、9cbc8ec の検査点（2 試合 × 61 点）と RNG の状態が一致します。
- 時間（`--mode time --pair 1 2 --matches 2`、交互に 8 回、最小値）: 9cbc8ec 1680.0 µs/刻み、実装後 1720.0 µs/刻み（+2.4%。上限 3%）。個々の実行の差は約 5% あるため、最初の 3 回の比較（+1.5〜4.8%）は参考です。

### 項目の満たし方（Issue #164）

- 満たす: 型付きの戦術（MatchTactics）、Match Command 経由だけの変更（SET_TACTICS・SET_MARK_TARGET・SET_ROLE、操作 TACTICS として記録）、#130・#131 への効果の接続、窓・版・名簿・係数の向き・保存の分離・画面無しの命令の試験。
- 満たさない: HUD は Snapshot から表示すること（画面は #171）。攻撃の姿勢の位置への効果（残課題）。

### 既知の逸脱と残課題

- テンポはパスの速さを変えず、判断の間隔だけです（Issue の「pass speed preference」は未実装）。
- 判断の間隔は 0.05 秒の刻みで切り上がるため、係数が小さいと水準が隣で同じ回数になります。係数は 0.2 にしました（0.08 では +2 の効果が消え、0.15 では単調になりませんでした）。
- 役割の指定は先発だけ（交代で入った後は、退く選手の加算を引き継ぐ）。FW +0.03 は小さく、同じ選手の前後の差は計っていません。
- 攻撃の姿勢は位置を変えません（Issue の割り当てどおり、効用だけ）。
- 試合の計測は交代が起きない設定です。交代の停止の窓・交代後の陣形は試験で確かめ、記録の再生は後半の交代を含めて未確認です。
- 判断のたびの「変えた回数」（反事実の数え方）は未計測です。
- 保存は `club_state` の自分の項目の形だけです。画面と保存の接続は #171、最終の係数は #172 です。

## 未解決

- 位置取り（`positioning`）は出来事が無いため、候補を作っていません。
- 自クラブの公式戦を裏で計算する親の仕事の組立てはまだ `record_actions` を指定していません（記録の入口は用意済み）。
- 練習試合は課題の対象外です（`CampaignMatchService` は公式戦だけを扱います）。
- 交代で退場した選手の体力は、試合の終わりに追跡中の選手として1件だけ記録します。
- 刻み上限で終わった試合は、体力の記録を試合の終わりの状態で作ります。
- 走行距離の品質の係数（90000）は仮の値です。
- `club_state` と `player_campaign_states` の中の数値は、JSONの読込で実数に戻ります（Godotの辞書の比較では `100` と `100.0` が別の値になります）。型の確定は#165・#161で行います。
- 交渉の中身は、差し込み口が既定で何もしません。
- 季の進行と季の境界の呼び出し、ラインナップの画面への接続は残課題です（#162・#171）。
- 衰えの点が、動かせる能力が無い間に貯まると、上限（−4）まで負の端数として残り、その後の成長の週に先に使われます（能力が下限に届いた選手の例）。衰えの点を捨てるかどうかは、設計で決めてください。
