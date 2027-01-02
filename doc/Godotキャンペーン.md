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
| 攻撃の姿勢（attack_mentality） | -2..2 | シュートの効用を 1 ± 0.1 × 水準で掛け、パス・ドリブルの危険を 1 ∓ 0.12 × 水準で掛けます。前へのパスの効用へ 0.05 × 水準を足します（位置は変えません）。 保持中は中盤・前線の目標を 0.03 × 水準だけ前後へずらし、相手の保持中は中盤・前線の戻り位置を 0.015 × 水準だけずらします（正は前）。±2 の時に、中央から離れた左右の守備を 2 人（左右に 1 人ずつ）、0.04 押し上げます（+2 は前へ、-2 は後ろへ。保持中と相手の保持中の両方）。退場・交代の後は出場中の守備で付け直します。保持中は、支援・三角の支援・斜めの走りの目標にも同じずらしを加えます（目標の位置がずれ、移動先まで届きます）。守備ラインと合わせた加算は ±0.08 で抑えます（`limits.zone_total_max`）。 |
| 守備ライン（defensive_line） | -2..2 | 全員のゾーン上の前後（進行）を 0.02 × 水準だけずらします。 |
| 横幅（width） | -2..2 | 陣形の横の広がりを 1 ± 0.07 × 水準で掛けます。 |
| プレス（pressing） | -2..2 | プレスの効用へ 0.05 × 水準を足し、プレスの疲労を、上げる時は 1 + 0.5 × 水準、下げる時は 1 + 0.25 × 水準で掛けます（±2 で 2.0 倍・0.5 倍）。 |
| テンポ（tempo） | -2..2 | 判断の間隔（再判断）を 1 - 0.2 × 水準で掛けます。パスの速さは変えません（下の逸脱）。 |
| 重点のマーク（marking_mode・key_opponent_player_id） | none / close / deny_space | 指定の相手（要注意選手）に、近い順の `marking.max_markers`（2）人だけが寄ります。マークの効用を加えます（close 0.18・deny_space 0.08）。 |
| 役割（role_overrides） | FW / MF / DF | 先発の役割を前後へずらします（FW +0.03、DF -0.03。陣形の役割との差で計算）。 |
| 陣形（formation_id） | 既存の雛形の名前・空 | 先発の配置を雛形へ並べ直します（エディタの割り当てと同じ）。空は試合の初めの配置のままです。 |

- 標準の動きの「WAIT_IN_FRONT_OF_GOAL（ゴール前で待つ動き）」は姿勢の影響を受けません。ゴールの前で待つ位置を保つための動きで、ずらすと待つ場所が外れるためです。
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

### 交代の窓（SUBSTITUTE）

| 窓 | 交代 | 開く条件 |
|---|---|---|
| 試合前（PRE_MATCH） | 拒否（理由: 試合前はメンバーの変更で選び直す） | 開始の直後（キックオフの前の案内の間。時計が0の間）。交代の上限は数えない |
| ハーフタイム（HALF_TIME） | 受け付ける | 前半終了の案内の間（続ける RESUME まで） |
| 中断（STOPPAGE） | 受け付ける | 再開待ち（スローイン・ゴールキック・コーナーキック・フリーキック・PKなど） |
| 得点後（STOPPAGE） | 受け付ける | 得点後の案内の間（GOAL の案内。得点の時の AI の交代より先に監督の予約を入れます） |
| 試合中・試合終了・開始前 | 拒否（試合中の予約は窓が開くまで残り、中断が来ないまま試合が終わると理由付きで閉じます） | — |

- 交代の決まり（`SubstitutionGate`）: 1チーム3回まで、退く選手は場に居て退場していないこと、入る選手は控えに居ること、一度退いた選手は戻れないことを確かめ、拒否の理由を返します。GKは既存の処理どおり、退く選手の席の役割を控えが引き継ぎます。
- 予約の番号: 受け付けた命令ごとに番号（`id`）を付けます。結果（`handover_results()`・`submit()` の `applied`）は番号・種類・表示の名前（交代・戦術・陣形）・受理の真偽・理由で読めます。
- 予約の検査: 未適用の予約も数えます。同じ退く選手・同じ入る選手の二重は拒否し、交代済みと予約の合計が3回を超える予約も拒否します（理由は予約番号を含みます）。
- 試合前のメンバー変更: 試合の前は交代を受け付けません。メンバーは、試合を作る前（`CampaignMatchRun.create` の前）に先発を選び直します。作った後に変えたい時は、入力を作り直して試合を作り直します。
- 怪我・出場停止の控え: 控えの記録（入力の `bench` の一件）に項目 `unavailable_reason`（文字列）を入れると、その選手は入れず、理由「怪我・出場停止の選手は入れません」を返します。項目が無い、または空文字の時は入れます。キャンペーンの画面（#171）は、怪我・出場停止の選手を控えに入れないか、この項目に理由を入れて渡します。相手チームの選手は退かせません。
- 投げ手・キッカーの引き継ぎ: 再開の途中で投げ手（スロー）・キッカー（セットプレー）が退く時は、入る選手へ引き継ぎます。
- 戦術・陣形の版: 予約の時の版を予約に書き込みます。後の変更で版が進んでいた予約は、黙って消さず「版が一致しません（古い更新）」の理由で拒否します。
- 中断が来ないまま試合が終わった予約は、試合の終わりに「試合の終わりまで中断がなかったため、適用されませんでした」の理由付きで閉じます。
- 交代で退いた選手の出場の終わり・入った選手の出場の始まりは、交代の時刻で記録します（出場分数の記録と同じ）。
- 監督の交代と AI の交代（`ai_substitution`）: AI の交代を切ったチームは交代の待ちを書きません。監督の交代が入ると、同じチームの AI の交代の待ちは外れます。
- 記録: 受理した交代は操作の列に `{"kind":"SUBSTITUTE","request":...}` として残り、記録から再生すると同じ試合になります。拒否した交代は残りません。

### 記録と再生

- 受理した監督の変更は、試合の操作列に `{"kind":"TACTICS","request":...}` として残ります（開始の前の変更は、START の前に置きます）。`MatchKernel.enable_operation_record()` で記録を始め、`recorded_input()` で再生できる入力を得ます。
- 試験: 試合前・前半終了の窓の変更を受理した試合を、記録から再生すると最後の状態の観測（`observe()`）が元の試合と一致します（種 2 つ）。
- 試験（後半の中断を含む）: `test_manager_handover_match.gd` は、監督の試合でハーフタイムに戦術と二人の交代を適用し、後半の最初の中断で三人目の交代と、窓が許す時だけの戦術を適用したうえで、記録から再生した最後の観測が元の試合と一致することを確かめます。
- 参照実装（Python の `match_session`）は TACTICS と SUBSTITUTE を扱わず、受け取ると「参照実装は未対応」の理由で拒否します（契約の操作 `OPERATION_KINDS` と、参照実装が対応する `REFERENCE_OPERATION_KINDS` を `scripts/core/match_protocol.py` で分けて書きます）。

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
| プレス | 試合の平均の体力 0.430±0.006 | 0.419±0.009 | 0.393±0.006 | -2 は 0 より高い（正）。+2 と 0 の差は 0.026（目標 0.03 に届かず） |
| テンポ | 判断 8454±160 | 11900±370 | 17680±450 | 正しい（単調） |
| マーク | 刻み数（deny_space）4531±220 | 4025±220 | 3813±360（close） | 向きは不確か（差は約1.6標準誤差） |
| 陣形 | 4-3-3 進行 0.357±0.012（後ろは 5.5 人） | 0.329 | 5-4-1 0.321±0.008（後ろは 7.1 人） | 正しい |
| 役割 | FW→DF（-2）進行 0.422±0.006 | — | DF→FW（+2）進行 0.271±0.006 | 変えた選手の平均。同じ選手の標準との比較は未計測 |

### 攻撃の姿勢の手順1（どこで効きが消えるか、改修前・8 種・刻みごとの平均）

計測は `godot/tests/match_posture_probe.gd`（home の攻撃の姿勢 -2/0/+2、10800 刻み）。

| 段階 | -2 | 0 | +2 | 結果 |
|---|---|---|---|---|
| a. 目標のずらし量（中盤・前線、保持中） | -0.060 | 0 | +0.060 | 効く（適用 100%） |
| a. 外側の守備の押し上げ（保持中） | 0 | 0 | +0.040 | 効く（+2 のみ） |
| b. 配置（shape）への加算 | 適用 100% | — | 適用 100% | 効く |
| c. 移動先の目標（中盤の平均 x） | 0.3153 | 0.3139 | 0.3386 | 消える（shape の加算が効く場面は 3〜5%。寄り・斜めの走りは味方・自分・ゴール基準の目標のため） |
| c. 外側の守備の目標（+2） | 守備 0.2742 → 目標 0.2546 | | | 上がらない |
| d. 実際の位置（中盤の平均 x） | 0.3209 | 0.3370 | 0.3626 | 目標に従うため小さい |
| d. 実際の位置（前線の平均 x） | 0.4455 | 0.4664 | 0.5052 | 同上 |

- 消えていた場所は c（移動先の目標）です。直し方は、寄り・三角の支援・斜めの走りの目標へも同じずらしを加えること（`OffBallSystem._posture_dx`）と、外側の守備の押し上げを ±2 の両方・保持中と相手の保持中の両方で行うことです。
- 直した後（種 7 の例）: 中盤の目標は -2 で 0.3235 → 0.2455、+2 で 0.3567 → 0.4212。前線の +2 は 0.462 → 0.515。

### 攻撃の姿勢の手順3（改修後・差の平均 ± 標準誤差）

計測は `godot/tests/match_tactics_bench.gd`（home のみ変える、10800 刻み＝試合の時計で 90 分、8 種 × 3 回＝24 組、同じ種どうしの差）。

| 項目 | +2 − 0 | 0 − (−2) |
|---|---|---|
| 攻撃側の平均進行 | +0.0227 ± 0.0043（比 5.3） | +0.0136 ± 0.0058（比 2.3） |
| 敵陣にいる人数（保持中） | +0.35 ± 0.11（3.3） | +0.03 ± 0.15（0.2、届かず） |
| ボールより後ろの守備（相手の保持中） | −0.07 ± 0.06（1.2、届かず） | −0.23 ± 0.07（3.3） |
| 味方の得点（参考） | −0.13 ± 0.07 | +0.08 ± 0.08 |
| 相手の得点（参考） | −0.29 ± 0.58 | −0.08 ± 0.50 |
| 味方のシュート（参考） | −0.13 ± 0.11 | +0.13 ± 0.11 |
| 相手のシュート（参考） | −0.38 ± 0.74 | +0.21 ± 0.72 |

- 外側の守備の選び方を直した後（中央からの離れで左右に1人ずつ選ぶ）の測り直し（同じ 24 組・10800 刻み＝90 分）です。隣の差が標準誤差の 2 倍を超えたのは、攻撃側の平均進行（両側）・敵陣の人数（+2 側）・後ろの守備（−2 側）です。向きは全て合っています。得点・シュート・失点は極端な値になっていません。
- 直す前の表（+2 側の後ろの守備 −0.12 ± 0.06、0 − (−2) 側の敵陣の人数 +0.38 ± 0.12）より、−2 側の効きが弱くなりました。原因はまだ調べていません（残課題）。
- 全項目 ±2（両チーム、3 種の平均の旧測定）: 守備の前後 0.21 → 0.28、横の間隔 314 → 388、プレス 223 → 1561、判断 9405 → 15763。得点・シュート・パス成功（約 71〜76%）は現実的な範囲です。
- 攻撃の姿勢の位置への効果は、上の手順3の表で確かめました（2 標準誤差を超える）。
- プレス（B）: 同じ種の差（+2 − 0）の平均体力は −0.0215 ± 0.0052（24 組・0.05 の係数）で、目標 0.03 に届きません。疲労の掛け率は上限（factor_max 2.0）に達しています。プレスの効用の係数を 0.08 にしても差は −0.0176 ± 0.0059 で広がらず、0.05 に戻しました。届かせるには疲労の上限か幅の見直し（#172 の調整）が必要です。
- テンポの単調性は判断の回数で確かめています（8454 → 11900 → 17680）。

### 計算の時間とハッシュ

- ハッシュ（`--mode hash --pair 1 2 --matches 2 --hash-steps 3000`、43ca9ad と比べる）: 戦術なし・全項目 0 の標準の戦術（`--standard-tactics`）とも、検査点（2 試合 × 61 点）・最後の状態・RNG の状態が 43ca9ad と一致します（124 値すべて一致）。観測の差は `RefCounted#` の実体番号の表示だけです。
- 時間（`--mode time --pair 1 2 --matches 2`、交互に 6 回、最小値）: 43ca9ad 1806.67 µs/刻み、改修後 1810.00 µs/刻み（+0.2%。上限 +3%）。

### 項目の満たし方（Issue #164）

- 満たす: 型付きの戦術（MatchTactics）、Match Command 経由だけの変更（SET_TACTICS・SET_MARK_TARGET・SET_ROLE、操作 TACTICS として記録）、#130・#131 への効果の接続、窓・版・名簿・係数の向き・保存の分離・画面無しの命令の試験。
- 満たさない: HUD は Snapshot から表示すること（画面は #171）。プレスの体力の差（目標 0.03 に対して 0.0215）。

### 既知の逸脱と残課題

- テンポはパスの速さを変えず、判断の間隔だけです（Issue の「pass speed preference」は未実装）。
- 判断の間隔は 0.05 秒の刻みで切り上がるため、係数が小さいと水準が隣で同じ回数になります。係数は 0.2 にしました（0.08 では +2 の効果が消え、0.15 では単調になりませんでした）。
- 役割の指定は先発だけ（交代で入った後は、退く選手の加算を引き継ぐ）。FW +0.03 は小さく、同じ選手の前後の差は計っていません。
- 攻撃の姿勢は、保持中の中盤・前線の目標と相手の保持中の戻りの位置を動かします（Issue の割り当てに対する拡張。効用の加算もそのまま）。
- 試合の計測は交代が起きない設定です。交代の停止の窓・交代後の陣形は試験で確かめ、記録の再生は前半の交代だけ確かめています。後半の交代の停止での再生は、入力に体力を含められないため、この検査では作れず未確認です（残課題）。
- 試験は二つに分けました: `test_match_tactics.gd`（速い検査、手元で約 56 秒。試合を回すのは 1200 刻みの検査だけ）と `test_match_tactics_match.gd`（試合を回す検査、手元で約 126 秒・並列の負荷下。単独では約 100 秒）。後者は手元 60 秒の目標に届きません。原因は記録の再生（二試合分・約 50 秒）で、試験を減らさずに縮める方法（試合の長さの変更）は採っていません。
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

## 昇降格・入替戦・カップ参加資格・長期記録・次の季へ進む処理（#167）

### 要約

キャンペーンの大会を `godot/data/game/playable_competitions.json` に書き、読込時に検証します。季の終わりは `SeasonAdvanceService.advance_season` の一つの窓口で進めます。順位の確定、昇降格、クラブと契約の締め（足りない先発・GKは緊急更改）、警告と今季の集計のリセット、次の季の日程、季と週の更新の順に行い、複製の上で全部成功した時だけ反映します。同じ季は一度しか締められません（二度目は「締め済み」の理由で拒否し、何も変えません）。

### 流れ（advance_season の順番）

1. 状態の確認: `closing_season`（省略時は今の季）が今の季と一致するか、締め済みでないかを確かめます。`check_pair` が状態とリーグの季のずれを見ます（下の「保存の単位」）。
2. 進めない条件（`_season_gate`）: 今季の公式戦（REGULAR）が全て消化済みであること、入替戦（PLAYOFF）が必要な組に作られていること、カップの各ラウンドが作られていて決勝が消化済みであることを確かめます。1つでも欠ければ理由を返し、何も変えません。
3. 順位の確定: 各リーグの順位を既存の `LeagueStandingsRules` で求めます（同点の決まりは既存のまま）。
4. 直接の昇降格: `PromotionService.resolve_season_membership` が、直接の昇格・降格の枠から所属を変えます。
5. 入替戦の結果: `PromotionService.resolve_playoff_results` が入替戦の勝者で所属を入れ替えます。
6. 次の季の日程: `build_next_season_calendar` が今のリーグと同じ日程の作り方（`LeagueScheduleRules.build_regular_fixtures`）で作ります。種はキャンペーンの種と次の季から決め、カップの1回戦も同時に作ります。カップの参加チームが枠より多い時は「参加枠を超えました」で拒否し、少ない時は順位の高い順（リーグの並び順、同じ順位はリーグ順）で繰り上げて埋めます。
7. 残りの週の処理（締めが季の途中の時だけ）: 未消化の週を `_skip_remaining_weeks` が週ごとに進めます（下の「途中の締め」）。
8. クラブと契約の締め: `TransferService.begin_season_end` と `close_season` を呼びます。切れる選手が足りない時は、先発・GKの不足分だけ緊急更改します（下の「緊急更改」）。
9. 警告と集計のリセット: 怪我・最後の出場・停止の週番号を次の季の基準へ付け替え（下の「週番号の付け替え」）、`SuspensionService.reset_for_season_end` で警告を累積し直し、選手の `season_record` を消します。
10. 長期記録: `CampaignProgress.record_season` で今季の結果を記録します。
11. 季と週: `season` を次の季へ、`week_index` を0へ進めます。次の季の最初の公式戦IDを `WeekState.official_fixture_id` に入れます。
12. リーグ本体: 最後に `LeagueSeasonState` を次の季の状態へ書き換えます（`_apply_league`）。

`begin_league` は最初の季のリーグを作ります。初めの所属は `PromotionService.initial_memberships` が決めます（チームIDの順に並べた順で割り当て、順位がまだ無いため、擬似的な順位として扱います）。

### 緊急更改（締めで先発・GKが足りない時）

- 規則: 締めの時、先発を11人（`max_starters`）まで埋めます。GK1人以上（`min_goalkeepers`）を必ず含めます。
  1. 残る選手（切れない自クラブの選手）の控えから、費用のかからない順に先発へ補います（GKが居なければ控えのGKを先に）。
  2. まだ11人に届かなければ、切れる選手を1季の更改として残します（GKが居なければ切れるGKを先に）。
- 選ぶ順: 控えは今の並び順（IDの順）。切れる選手は今の年俸の低い順、同額はIDの順です。
- 年俸: 今の年俸のまま残します（最低年俸にはしません。最低年俸だと、更改しない方が得になる抜け道になるため）。年俸を変えないので、確定の年俸の増減は無く、超えた分は締めの結果の `overrun`（次の季の確定が年間予算を超えた額）に記録します。
- 予算: 超過中は新しい契約と増額の更改を拒否します（`available_budget` が0以下のため、増額と新規は通らない）。予算が0の季でも、次の季は始められます（締めは予算の確認をしないため止まらない）。
- GKの補い: 先発が11人で埋まっていてGKが控えだけの時は、控えか切れる選手のGKを先発へ入れ、元の先発のフィールド選手のうち総合力が最も低い1人を控えへ回します（締めは失敗しません）。
- 人数の下限: 先発の下限は7人（`min_starters`）。切れる選手を使っても11人に届かない時だけ、7人以上で残します。届かなかった数は締めの結果の `emergency_shortfall`（11人との差）で返します。先発が7人未満、またはGKが0人の時は、不足の人数を書いて全体を失敗させます（何も変えません）。
- 結果: 締めの結果の `emergency_renewals`（緊急更改した選手ID）、`emergency_promoted`（控えから補った選手ID）、`emergency_shortfall`（11人に届かなかった数）、`overrun` を返します。緊急更改した選手は自由契約へ戻しません。

### 週番号の付け替え（季をまたぐ怪我・停止）

- 保存する週番号は、怪我の復帰週（`injury_week`）、最後の出場週（`last_match_week`）、停止の週（`suspension` の大会ごとの週）の3か所です。他は数え上げ（`weeks_since_*`）または情報のみ（`earned_week`）です。
- 季の締めで、3か所の週番号から `weeks_per_season() + 1`（53）を引きます（`PlayerAvailabilityState.shift_weeks`）。`NO_WEEK = -1` の印と衝突しないように52ではなく53にしています。
- 付け替えの後、残りの週は次の季の週0から正しく減り、復帰します。
- 古い保存も読めます（付け替え前の週番号は `MIN_RECORDED_WEEK` の下限の中で受け入れるため、負の値も読み込めます）。

### 途中の締め

- 締めは、今季の公式戦（REGULAR）を全て消化した後なら、最終週より前でも行えます。
- 残りの週は `_skip_remaining_weeks` が週ごとに次を行います: 怪我の経過（`InjuryService.tick`）、疲労の回復（`apply_week_recovery`、出場なし）、年齢（`advance_age`）。
- 年齢は、通常の週でも飛ばした週でも1週ごとに進むため、一季で52週進みます（季の途中で締めても総数は同じです）。
- 飛ばした週では、自律の成長の計算と警告の消化は行いません。

### 保存の単位（#171への約束）

- 状態（`CampaignState`）とリーグ（`LeagueSeasonState`）は、必ず同じ保存単位（キャンペーンの保存を1回で全部書く）で保存します。別々に保存して片方だけ古い時は、`SeasonAdvanceService.check_pair(state, league)` が `{ok, error, older}` を返し、`older` が `"state"` か `"league"` かで古い側を示します。
- 保存と読み直しのずれを #171 で扱います。この季の締めを続ける前に `check_pair` を通すことが前提です。

### データの書き方（playable_competitions.json）

- `format_version`: 1（必須）。
- `leagues`: 大会の配列。各項目は `id`（`^[a-z0-9_]{1,48}$`、重複不可）、`type: "league"`、`tier`（1から始まる連続した階層）、`teams`、`rounds`（`home_away`）、`promotion`（`direct`・`playoff`・`target_competition_id`）、`relegation`（同じ形式）、`calendar_weeks`（`[開始週, 終了週]`）、`yellow_card_threshold`、`supporter_multiplier`。
- `cups`: カップの配列。各項目は `id`、`type: "knockout"`、`qualification`（参加資格の式）、`teams`（参加チーム数）、`rounds`（2: 1回戦と決勝）、`calendar_weeks`、`tie_rule: "single_match"`。
- `schedule`（任意）: `cup_priority`（真偽値、省略時は真）。真ならカップの週を参加チーム全員について先に確保し、リーグの試合を後の週へずらします。偽ならリーグを先に置き、カップを空いている週へ置きます。
- 参加資格の式: `all`・`any`（配列）、`league_rank_at_most`（`{competition_id, rank}`）、`previous_cup_winner`（`{competition_id}`）、`tier_at_most`。存在しない大会やIDを参照すると読込時に拒否します。

読込時の検証（`CampaignCompetitionRules.from_payload`）: 版の確認、IDの形式と重複、階層の連続、最上位の昇格が0、最下位の降格が0、昇格の枠と下位の降格の枠が一致、昇降格の相手が隣の階層、チーム数、カップの参加数と回戦数（全回戦について、各回戦の残り数が偶数で、最後に1になること。参加数は2以上64以下）、`schedule` の形。いずれかが外れると理由付きの失敗を返します。

### 日程のずらし（リーグの最終週）

- リーグの試合をずらす先は、その大会の `calendar_weeks` の最終週（最終節日）までです。収まらない時は「リーグの試合が大会の最終週までに収まりません」で拒否します。
- カップ優先の時にカップの週へ重なった試合は、収まる範囲で後の週へずらします（試験では、カップの週を実際のリーグの試合の週に合わせ、ずれが起きることを確かめます）。

### 大会ごとの係数

- 黄色カードの上限（`yellow_card_threshold`）と支持率の倍率（`supporter_multiplier`）は、`CampaignMatchService` が公式戦の大会IDから設定を引き、`AvailabilityMatchService.apply_match`（`yellow_threshold`）と `ClubEconomyService.apply_official_result_to_campaign`（`supporter_multiplier`）へ渡します。
- 省略時（値が -1 または 1.0）は今の既定の値を使うため、既存の呼び出しは変わりません。

### 同点の決まり

入替戦の勝者は、既存の `LeagueTournamentRules.fixture_digest` の偶奇（`digest[0] & 1` なら低い方の順位が勝つ）で決めます。順位の同点は既存のリーグの決まりに従います。

### 所属と二重所属

`PromotionService.validate_memberships` は、同じチームが二つの大会に入ること、大会のチーム数が違うことを拒否します。カップの参加は所属とは別に、`QualificationService.qualified_teams` が式を評価して決めます。

### 保存する項目

キャンペーンの保存に `campaign_progress` を加えます（任意項目）。記録が空の時は書かないため、古い保存も読めます。読込は `CampaignProgress.from_dict` が厳格に検査し、数値は整数に直し、並び順で結果が変わらないようにします。読み直した数値が実数でも、結果は変わりません。

### Issueからの置き換え

- Issueの「K1〜K9の設定と分けた、遊べる設定」: 既存のK1〜K9の定義は変えず、`playable_competitions.json` を別に置きました。
- 既存の上位リーグの二組の入替戦（`LeaguePromotionRules.ensure_playoffs`）は、キャンペーンの大会では使いません（定義に上位リーグが無いため）。入替戦は `PromotionService.build_playoff` が作ります。
- カップのラウンドは、1回戦は次の季の日程で作り、決勝は `prepare_playoffs` が勝者から作ります。
- 締めの二度目は、Issueにない「締め済み」の理由を新しく定めました（同じ季は一度だけ締めるため）。

### 試験

- `godot/tests/game/test_campaign_competitions.gd`（完了の印 `KADOCALCIO_CAMPAIGN_COMPETITION_TESTS:`）。設定の読込と拒否（カップの参加数と回戦数、全回戦の組、`schedule`）、直接の昇格・降格、入替戦の勝敗、上位・下位の例外、二重所属、参加資格、カップの参加枠の繰り上げ、次の季の日程（カップ優先とずらし、リーグの最終週の拒否）、黄色カードと支持率の大会ごとの係数、長期記録の保存と読み直し。
- 5季以上の連続進行: 保存と読み直し、同じ種で同じ結果、予算0と更改なしの通し（緊急更改で続く）、途中の締め（残りの週の処理と年齢）、怪我と停止の付け替え（3週・1試合が季の終わりに残り、次の季で減って復帰する）、二度目の締めの拒否、人数・年俸の合計・クラブ数・試合数（季ごとの公式戦数）、昇格と降格、更改しないクラブ。
- 登録: `scripts/tools/godot_runner.py` の `run_campaign_competition_checks`。

### 未解決

- 黄色カードと支持率の係数は、試験では直接の関数（`SuspensionService`・`SupporterService`）で確かめています。`CampaignMatchService` の経由（公式戦の記録からの反映）は、コード上の配線だけで、専用の試験はまだありません。
- カップの優勝は決勝の結果だけから求めます。ラウンドごとの記録は `cup_rounds` で今季の分だけを残します。
- 初めての季の所属は、チームIDの順の擬似的な順位で決めます（実際の強さでは決めません）。
- 保存の単位の強制は #171 の担当です。ここでは `check_pair` で検出するまでです。

## 練習試合と、強敵に挑むほど育成材料が得られる報酬設計（#168）

### 要約

公式戦がない週に、練習試合の候補を最大5件（同格2・隣の階層2・強敵1）出し、一つを選べます。1週に選べるのは1試合だけです。練習試合は順位・カップ・支持率・公式の記録・警告と出場停止を変えず、課題の報酬・稼働（疲労と怪我・キャリアの空白）・連携だけを公式戦と同じ部品で反映します。相手の強さが高いほど課題の取得数と疲労の倍率が上がり、同じ相手を4週以内に繰り返すと報酬が逓減します。係数は `godot/data/game/practice_match_rules.json` に置き、読込時に検証します。

### 流れ（1週）

1. 候補を作る: `PracticeMatchService.build_offers(state, teams)`。公式戦が無く、今週まだ選んでおらず、今週の試合を反映していない時だけ作ります。
2. 一つ選ぶ: `select_offer(state, offers, offer_id)`。選んだ候補は週の状態（`week.practice_fixture_id` と `week.practice_offer`）へ書きます。
3. 依頼を作る: `build_match_request(state, offer, lineup)`。自クラブをホーム、相手をアウェイにした試合の辞書と、刻み上限（公式戦の上限 18000 に対する試合時間の割合）を返します。`lineup` は自クラブの先発と控えの選手の記録です。怪我の選手が入っていれば、理由と選手IDを添えて拒否します（出場停止は大会ごとのため、練習試合には出せます）。画面は `eligible_player_ids(state, records)` で出られる選手の一覧を作ります。
4. 試合を計算する: 既存の `LeagueMatchSimulator.play_match` を、記録ありで呼びます（練習試合専用の試合エンジンは作りません）。
5. 反映する: `apply_result(state, result, events)`。完了した結果だけを、作業用の複製で反映します。完了の印は `CampaignService.mark_practice_completed` を通して立てます。

選んだ後で試合をせず週を進めると、選択は `advance_week` の週の作り直しで消えます（報酬も履歴も増えません）。試合の前に取り消すには `cancel_offer(state)` を使います。

### 候補の作り方

- 入力は `teams`（`team_id`・`tier`・`strength` を持つ辞書の一覧。自クラブを含む）です。公式の `TeamSummary` は既存に無いため、辞書で受けます。強さは呼び出し側が渡します（公式戦の `own_strength` と同じ）。
- 内訳は、同じ階層（`same_tier` 2件）、階層の差が1（`adjacent_tier` 2件）、自クラブ以上の強さ（`strong` 1件）の順に選びます。同じチームは一週に一度だけ選びます。
- 抽選は `CampaignRandomStream`（キャンペーンの種・季・週・内訳の名前）から決めます。チームは先に ID の昇順に並べ直すため、辞書の並び順や入力の並び順では結果が変わりません。同じ週に作り直しても同じ候補になります。
- 候補が足りない時は数を減らします（自クラブだけ、相手が一つ、自クラブが無い、自クラブの強さが0以下の時は空）。0除算はしません。
- 試合時間は既定の45分です。係数で選べる時間（45分・90分）を定め、`build_offers(state, teams, duration_minutes)` で90分の候補も作れます。選べない時間の候補は空にします。

### 報酬と疲労の倍率（係数）

相手の強さの比 `ratio = 相手の強さ ÷ 自クラブの強さ`（自クラブが0以下なら1.0。0除算はしません）から、次の二つの倍率を作ります。

| 比 | 報酬の倍率（線形補間） | 疲労と怪我の負荷の倍率（線形補間） |
| --- | --- | --- |
| 0.8以下 | 0.75 | 1.00 |
| 1.0 | 1.00 | 1.00 |
| 1.5以上 | 1.50 | 1.15 |

- 練習試合の課題は、強さの比を二重に効かせないため、`MatchTaskRewardService` へは強さの比を 1.0 として渡します。効きは報酬の倍率（0.75〜1.5。逓減を掛けた後）だけです。公式戦は従来どおり強さの比を使い、倍率は 1.0 のままで、結果は変わりません。
- 課題の数は、基準の数（3）× 練習試合の係数（0.8）× 報酬の倍率 で作ります。端数は、種・季・週・試合IDから決まる抽選で切り上げ・切り捨てるため、多数回の平均が倍率どおりになります（400回の平均で、倍率 1.0・0.8・0.6・0.5 に対して 2.373・1.923・1.423・1.163。期待は 2.40・1.92・1.44・1.20）。練習試合には下限1を置かないため、0個の試合もありえます。公式戦の計算と乱数は変えていません。
- 疲労と怪我の負荷の倍率は、出場の疲労の増える量と怪我の判定の負荷に、一回だけ掛けます（`AvailabilityMatchService.apply_match` の `load_multiplier`）。出場の分数や試合の記録、試合経験は変えません。格上の相手（比1.6）では疲労の増え方が 1.15 倍になることを試験で確かめています。

### 逓減（4週以内・季をまたぐ）

- 同じ相手との練習試合を、今週より前の4週以内に行った回数で報酬の倍率を逓減します（0回・1回・2回・3回以上で 1.0・0.8・0.6・0.5）。
- 週の番号は季の締めで0へ戻るため、季と週から通し番号（`(季-1) × 季の週数 + 週`）を作って差を数えます。季の週数は暦（`CampaignCalendar.weeks_per_season`）から求めます。
- 履歴（`practice_history`）は、今週より古く窓（4週）の外の件を反映の時に捨てます。一週に一試合なので、件数は窓の長さ+1件（最大5件）を超えません。

### 反映の範囲

| 項目 | 練習試合 |
| --- | --- |
| リーグの順位・試合の消化 | 変えない |
| カップ・支持率・収入（経営） | 変えない |
| 今季の出場時間と得点（`PlayerSeasonRecord`） | 変えない |
| 出場停止の消化・警告の累積 | 変えない（カードの出来事は反映に渡さない） |
| 課題の報酬と在庫 | 反映する（`MatchTaskRewardService`） |
| 疲労・怪我・キャリアの空白 | 反映する（`AvailabilityMatchService`。疲労の倍率つき） |
| 連携と戦術の慣れ | 反映する（`CohesionMatchService`） |
| 受け取り済みの試合ID | 練習試合のIDを入れる（同じ試合は二度反映しない） |

反映は作業用の複製で行い、どこかが失敗したら元の状態のまま返します。今週の試合は完了になりますが、公式戦の週にはなりません（`official_fixture_id` は空のまま）。

### 保存する項目

- `practice_history`（季の締めを含む通し番号の材料）: 季・週・相手・試合ID の一覧。空の時は項目を書きません。
- `week.practice_offer`（今週選んだ候補）: 空の時は項目を書きません。読込時は、練習試合のIDと候補のIDが一致することを確かめます。
- どちらも項目が無い古い保存は、空として読みます（新しい項目が無くても読めます）。

### データの書き方（practice_match_rules.json）

- `default_duration_minutes`: 既定の試合時間（45）。`allowed_durations_minutes` に含まれている必要があります。
- `full_match_minutes`: 公式戦の一試合の分数（90）。刻み上限の換算に使います。
- `offer_counts`: 内訳ごとの数（`same_tier`・`adjacent_tier`・`strong`）。
- `strength_reward_curve`・`strength_fatigue_curve`: `[比, 倍率]` の組の一覧。比が昇順で、倍率は正の値です。両端の外は両端の値を使います。
- `repeat`: `window_weeks`（4）と `multipliers`（1.0・0.8・0.6・0.5。1以下で、増えない並び）。

読込時に、版・時間・内訳・折れ線の順・倍率の並びを確かめます。不正な時は読込を失敗にし、練習試合を作りません。

### 疲労と怪我の係数の調整（目標と実測）

週の回復を「一定＋今の疲労に比例」にしました（`FatigueService.apply_week_recovery`）。回復量は `weekly_recovery + weekly_recovery_ratio × 疲労 +（休養の選択なら rest_bonus）` で、上限 0〜100 に収めます。古い係数（`weekly_recovery_ratio` の項目が無い）は比率 0 として読みます。

| 係数（`fatigue_rules.json`） | 旧 | 新 |
| --- | --- | --- |
| `fatigue.match_base_gain` | 30 | 22 |
| `fatigue.weekly_recovery` | 12 | 4 |
| `fatigue.weekly_recovery_ratio`（新規） | なし（0として読む） | 0.25 |
| `fatigue.rest_bonus` | 8 | 8（据え置き） |
| `injury.match_base_probability` | 0.01 | 0.003 |
| `injury.fatigue_weight` | 0.08 | 0.05 |
| `injury.load_weight` | 0.02 | 0.01 |

強敵の疲労の倍率（最大1.15）と報酬の値（`practice_match_rules.json`）は変えていません。怪我の係数は3組（A: 0.002・0.06・0.01、B: 0.003・0.05・0.01、C: 0.001・0.08・0.01）を比べ、B を採りました（A も練習なしの件数は範囲内でしたが、中央に近い B を選びました）。

### 実測（種20・各2通りの記録・12週・実際の `advance_week`）

試合の計算は、相手（最弱・自クラブに最も近い・最強）と時間（90分・45分）と先発の組ごとに2通りです。表の値は種20の平均で、疲労は週末（回復の後）の先発の平均です。

| 進み方 | 6〜11週の平均 | 11週 | 95以上の週の割合 | 課題（練習の試合） | 怪我（件・種の平均±標準誤差。期待値） |
|---|---|---|---|---|---|
| 練習試合なし（公式のみ） | 36.4 | 29.5 | 0% | 0（0） | 2.45±0.32（期待 2.12） |
| 固定の先発・週1試合 | 61.2 | 64.0 | 0% | 40 公式 | 4.45±0.48（期待 4.36） |
| 固定の先発・3週に1回休む | 50.8 | 53.4 | 0% | 40 公式 | 4.05±0.45（期待 2.57。控えの危険は含めない） |
| 弱い相手を毎回違う相手で | 52.0 | 50.1 | 0% | 9.4（4） | 3.90±0.40（期待 3.82） |
| 同じ弱い相手だけ | 49.5 | 47.1 | 0% | 6.1（4） | 3.80±0.40（期待 3.73） |
| 同格の相手 | 53.2 | 52.4 | 0% | 9.2（4） | 3.90±0.40（期待 3.88） |
| 強敵に挑み続ける | 53.2 | 52.3 | 0% | 12.0（4） | 3.95±0.43（期待 3.88） |
| 特訓を毎週続ける（公式の週＋特訓） | 52.9 | 46.7 | 0% | 0 | 2.85±0.39（期待 2.60） |

休ませた選手の推移（固定の先発・3週に1回休む）: 休んだ週の後の疲労は平均 37.8、出た週の後は平均 43.4 です。

### 目標との対応（判定）

| 目標 | 実測 | 判定 |
| --- | --- | --- |
| 固定の先発・週1試合: 6週以降 55〜70 で落ち着く | 6〜11週は 57.2・59.3・61.1・62.3・63.1・64.0（平均 61.2）。95以上なし | 達成（「50を少し超える」より高い位置で止まります） |
| 3週に1回休む: 固定より10以上低い。休んだ後は 50 未満 | 平均 50.8（固定との差 10.4）。休んだ後 37.8 | 達成（差は10台の下限に近い） |
| 公式戦＋空いた週に練習試合: 固定より高い。95以上の週が5%未満 | 強敵 53.2・同格 53.2・弱い相手 49.5〜52.0。95以上 0% | 張り付きは達成。「固定より高い」は不成立（練習の試合は主に45分で、12試合の固定より負荷が小さい）。公式のみ（36.4）よりは高い |
| 怪我: 練習なしで 1〜3 件。強敵が弱い相手より統計的に多い | 練習なし 2.45（1〜3件の範囲）。強敵 3.95±0.43 対 同じ弱い相手 3.80±0.40（差 +0.15、標準誤差 0.59）。期待値でも 3.88 対 3.73（+0.15） | 件数は達成。統計的な差は不成立（方向は期待値のとおり。差を確かめるには種を大幅に増やす必要があります） |
| 特訓を毎週続けても行き詰まらない | 6〜11週の平均 52.9、11週 46.7、95以上 0% | 達成 |

### 主張の判定（数値）

- 主張1（強敵は報酬が多く、疲労と怪我の危険も増える）: 報酬は成立します（強敵 12.0 に対し、同じ弱い相手 6.1）。疲労は成立します（6〜11週 53.2 対 49.5。週2は 31.3 対 28.2）。怪我は成立しません（差 +0.15 は標準誤差の内）。
- 主張2（同じ弱い相手を繰り返すと報酬が最も少ない）: 成立します（同じ弱い相手 6.1 が最少。毎回違う弱い相手 9.6 より少ない）。4週以内の逓減（1.0・0.8・0.6・0.5）が効いています。
- 係数の提案: 報酬の係数（`practice_match_rules.json`）は変えていません。

#### 疲労が100で張り付いていた原因（前の版）

前の版は `match_base_gain` 30 で、1試合の増えが約37、週の回復が12でした。回復が少ないため、週1試合の先発は週6以降に88で止まっていました。回復に比例項を入れ、`match_base_gain` を 22 にした結果、週1試合の先発は 64 で止まり、張り付きは解消しました。

### Issueからの置き換え

- Issueの `TeamSummary` は既存に無いため、候補の入力は `team_id`・`tier`・`strength` の辞書にしました。
- Issueの `MatchRequest` も既存に無いため、依頼は辞書（`fixture`・`step_limit`・`record_actions`・`duration_minutes`）にしました。
- Issueの `apply_result` の戻り値 `PracticeMatchResult` は作らず、公式戦の `record_official_match` と同じ辞書（`ok`・`error`・`token_count`）にしました。
- Issueの「1週に選べる数」は、Issueに無いため決めました: 1週1試合です。
- Issueの「公式戦の週」は、`official_fixture_id` が空の週だけ練習試合を作ります。
- Issueの「季の締めで週が0へ戻る」は、季をまたぐ試験で通し番号により扱いました。
- チームの強さは `PracticeTeamStrength.of_starters` で一つの関数にまとめました。先発の総合値（既存の `TransferPricing.overall_of`）の平均に、選手の疲労の下げ幅（既存の `FatigueService.match_penalty`）を掛けます。自クラブは今の選手の記録と疲労から、相手は記録の総合値から作ります（相手の疲労は、このキャンペーンの状態に無いため0として扱います）。
- 今週の練習試合の完了の印は、`CampaignService.mark_practice_completed`（公式戦の `mark_match_completed` と同じ規則の練習試合版）で立てます。
- 練習試合の反映は `CampaignMatchService` の公式戦の経路を通りません（公式の日程・順位・支持率を使わないため）。同じ部品（課題報酬・稼働・連携）を使い、順序だけを練習試合用に並べました。

### 試験

- `godot/tests/game/test_practice_match.gd`（完了の印 `KADOCALCIO_PRACTICE_MATCH_TESTS:`）。公式戦の後の週で、疲労の倍率（比1.6で1.15倍）・課題の丸め・怪我の拒否と出られる選手の一覧・選択の取り消しと週の進行による消去を確かめます。係数の検証（正常と不正）、倍率の単調性と両端、候補の決定論（作り直し・並び順）、公式戦の週の拒否、実際のチームの45分の1試合（刻み上限9000）の計算と反映、順位・支持率・公式記録・警告の不変、選手の状態と連携の変化、課題の取得、二度目と別の試合の拒否、保存と読み直し（履歴と候補が残る）、同じ相手の次の候補の逓減、相手が少ない時の空・一件、弱い相手と強敵の比較（季をまたぐ4週）、履歴の件数の上限。
- `godot/tests/game/test_practice_balance.gd`（完了の印 `KADOCALCIO_PRACTICE_BALANCE_TESTS:`）。`CampaignService.advance_week` を実際に呼び、公式戦のある週と無い週を含む12週を、五つの進み方（練習試合なし・弱い相手を毎回違う相手で・同じ弱い相手だけ・同格・強敵）と、公式戦だけの疲労の2通り（先発固定・交代）で進めて比べます。登録の検査は `-- --seeds=3 --samples=1 --scenarios=strong` の約90秒です。週の進行には実際の段階（稼働の進み・疲労の回復）を入れます。種の数は `-- --seeds=N`、進み方は `-- --scenarios=a,b` で指定できます（登録されている検査は種1つの簡易版）。
- 登録: `scripts/tools/godot_runner.py` の `run_practice_match_checks`・`run_practice_balance_checks`・`run_fatigue_balance_checks`（疲労の係数の目標を60秒以内で確かめます）。

### 未解決

- 怪我の差（強敵と同じ弱い相手の +0.15）は、種20では統計的に確かめられていません。期待値の差で示しています。
- 試合の記録は、先発の組と相手ごとに2通りを使い回すため、疲労の度合いは試合の結果に入りません（実際の試合の計算は疲労を見ません）。
- 休ませた選手は 3週に1回の組（先発の3人ずつ）です。休みの後の推移は平均で測っています（個人ごとの履歴は出していません）。
- 練習試合の相手の強さは呼び出し側が渡します。チームの強さの算出は既存に無く、この Issue では決めません。
- 数の型: 保存を読み直すと、既存のクラブの経営の数が整数から実数になります（JSONの往復の既存の性質）。練習試合の履歴と候補は整数に戻します。
## 新規クラブ・ホームタウン・初期の弱小スカッド（#170）

### 要約

- 目的: 利用者が監督名・クラブ名・略称・ホームタウン・色を入力すると、最下位の階層に入る新規クラブと、その初期の弱小スカッド（18人・GK2人・先発11人）を作り、最初の季のリーグとキャンペーンの状態を一度に保存する。
- 状態: 実装済み。作成の口は画面（`NewCampaignView`）と画面を使わない CLI（`campaign_create_cli.gd`）と試験で同じ `CampaignFactory.create` を通す。画面はメニューから開かない（`NewCampaignView.open` だけを用意）。作成の後の行き先は #171 で決めるため、画面には出さない。
- 親ページ: [設計書の目次](../docs/README.md)。直前の節: 昇降格（#167）。

### 流れ（CampaignFactory.create の順番）

1. 入力を検査する（`CampaignCreateRequest.copy_normalized` で前後の空白を除いてから `validate`）。問題があれば保存せず、欄ごとの問題を返す。
2. 雛形・名前の候補・係数を読む（`CampaignFactory.load_env`）。どれか一つでも読めなければ止まる。
3. キャンペーンのIDを作る（入力と種の SHA-256 から `camp-` と16進16桁）。保存先に同じフォルダがあれば、番号を進めて別のIDにする。既存のキャンペーンは上書きしない。
4. 配布チームを読む。読む場所は同梱の `data/teams` だけ（利用者が `user_data/teams` に追加したチームは使わないので、結果は利用者の追加に左右されない）。最下位の階層に入れ替えるクラブを決める（`CampaignLeaguePlacement.plan`。下の規則）。
5. 基準の強さ（最下位の階層の配布クラブの選手の総合値の平均）を求め、選手を生成する（`PlayerGenerator.generate_roster`）。
6. チームデータを既存の形式で組み立て（`CampaignTeamBuilder.build`）、既存の検査（`TeamJsonRepository.load_payload`）を通す。通らなければ保存しない。
7. 最初の季のリーグを作る（`SeasonAdvanceService.begin_league_placed`。所属は手順4の決まり。階層ごとのクラブ数が大会の設定と違えば失敗する）。
8. キャンペーンの状態を作り（`CampaignService.create_campaign`）、経営（支持率・規模・予算）を雛形の値にし、選手を登録する（`TransferService.register_team_contracts`。潜在能力と年俸の比率 `starting_salary_ratio` を渡す）。
9. 保存のための一時フォルダに書き、読み直して検査し、最後に名前を変えて置く（`CampaignPackageWriter.write`）。どこかで失敗したら一時フォルダを消し、保存先には何も残さない。

### 弱さの基準（下位の階層の中で弱い）

- 基準は、最下位の階層にいる配布クラブの選手の総合値の平均（`TransferPricing.overall_of` の平均）。
- 生成するクラブの総合値は、基準に `min_ratio`〜`max_ratio`（0.70〜0.90）を掛けた目標になるよう、選手ごとの能力の平均を決める。
- 24種の種での実測（`local_start`、試験 `MEASURE ratio`）: 総合値÷基準 は 最小 0.781・平均 0.799・最大 0.829。全ての種で1.0未満。

### 能力の項目（全項目を生成）

- 能力は契約の全項目（`TeamContract` の `stat_keys` の57項目。ZoneMarking・ManMarking・Support・Triangle・GoalPoaching・RunIntoSpace・Mental を含む）を生成する。以前は項目の群の対応で一部を外していたため、既定の値のままになる項目があった（置き換え）。
- 実測（20通りの種・360人・57項目）: 0 のままの値は 20520 件中 0 件。全選手が全項目を持つ（試験 `MEASURE stats`）。

### 潜在能力（生成値を登録より前に使う）

- 選手の潜在能力は生成値（雛形の `potential` の範囲）を、登録の前に決める。登録の時に `CampaignFactory._potentials_of` の辞書（チームID/選手ID → 潜在能力）を `register_team_contracts` に渡し、キャリア・市場の記録・年俸の計算が同じ値を使う。
- 試験: クラブの18人について、市場の記録の潜在能力とキャリアの潜在能力が全て一致する（`_check_potential_consistency`）。
- 以前は登録の後に上書きしていたため、記録と年俸の計算が既定の式の値を使っていた（置き換え）。

### 初期の予算（行き詰まりが無いこと）

- 年間予算は `ClubEconomyService.budget_for(規模1, 支持率35)` = 955。
- 登録する年俸の合計は、雛形の `starting_salary_ratio`（0.4）を標準の年俸に掛けたもの。24種での実測: 年俸の合計÷予算 は 最小 0.624・平均 0.693・最大 0.739。全ての種で予算の内。
- 比率 0.4 は、標準の年俸（1人あたり約55〜110）では18人が予算（955）を超えるため、雛形で下げた値です（Issueの「予算が足りて行き詰まらない」を満たすための置き換え）。

### 更改の希望額と予算（2季目以降）

- 希望額は `min(適正額, 現在の年俸 × (1 + renewal_raise_limit))`。上限は希望額の算出だけに効き、利用者が希望額より多く払う更改は許します（予算の確認は通常どおり行う）。下限は `salary_minimum`。`renewal_raise_limit` は `data/game/transfer_rules.json` の 0.10（暫定。#172 で調整します。0〜1の範囲を読込時に検査）。低い提示の仕組みは作りません。他のクラブの獲得額と緊急更改（締めで先発11人まで埋める時。今の年俸のまま）は変えない。
- 予算は差額で確かめる。`TransferService._renew_work` は `ClubEconomyService.change_committed_salary(club, 古い年俸, 新しい年俸)` を呼び、増えた分だけが使える予算に収まるかを見る。確定の年俸には古い年俸が既に入っているため、二重には数えない。試験で「確定の年俸 = 市場の契約の年俸の合計」を各季の更改の後に確かめる（不一致 0）。
- 更改は依頼ごとに成否を確かめる。成功と答えた更改は市場で「1季・有効・年俸が新しい値」になっていることを試験で確かめる（不一致 0）。
- 実測（12種。試合は行わず、季の終わりの移籍の処理だけを回す。年俸÷予算は締めの後の確定の年俸÷`annual_budget`。人数は締めの後の自クラブの契約）。

種0（全件更改・上限0.25）の季ごとの表:

| 季 | 依頼 | 成功 | 拒否（理由） | 締めの後の人数 | 緊急更改 | 年俸÷予算 |
|---|---|---|---|---|---|---|
| 1 | 18 | 18 | なし | 18 | 0 | 0.890 |
| 2 | 18 | 9 | 「予算が足りないため、更改できません」9件 | 10 | 1 | 0.543 |
| 3 | 10 | 10 | なし | 10 | 0 | 0.682 |

（種0の優先順・上限0.25も同じ傾向で、2季目に10人が拒否される。）

12種の方針・上限ごとの実測（締めの後の人数・年俸÷予算。最小〜最大、平均）:

| 方針・上限 | 季 | 締めの後の人数 | 年俸÷予算 |
|---|---|---|---|
| 全件・0.25 | 1 | 18 | 0.847〜0.913（0.880） |
| 全件・0.25 | 2 | 7〜13（10.0） | 0.434〜0.731（0.578） |
| 全件・0.25 | 3 | 7〜13（10.0） | 0.543〜0.914（0.724） |
| 優先順・0.25 | 2 | 8〜12（9.8） | 0.407〜0.740（0.574） |
| 優先順・0.25 | 3 | 8〜12（9.8） | 0.510〜0.926（0.719） |
| 優先順・0.10 | 1〜3 | 18（全季） | 0.742〜0.798 / 0.815〜0.880 / 0.899〜0.968（平均 0.771 / 0.849 / 0.936） |
| 優先順・0.00 | 1〜3 | 18（全季） | 0.674〜0.728（平均 0.702） |
| 無更改（締めで11人まで緊急更改・今の年俸） | 1〜3 | 11（全季） | 0.369〜0.412（平均 0.395） |

- 「優先順」は、総合値の高い順に依頼し、予算を超えたものは拒否されて今季末に手放す形。
上の表の「無更改」は、緊急更改の規則（今の年俸のまま、11人まで）を入れた後の測定です。「休んだ方が得か」の確認（12種・3季・総合力の合計は、締めの後に自クラブの自由契約でない選手の総合値を足したもの）:

| 季 | 無更改 | 優先順（上限0.10） | 全件（上限0.10） |
|---|---|---|---|
| 1 | 414.5（人数11・年俸÷予算 0.395） | 682.6（人数18・0.771） | 682.6（人数18・0.771） |
| 2 | 414.5 | 682.6（0.849） | 682.6（0.849） |
| 3 | 414.5 | 682.6（0.936） | 682.6（0.936） |

- 結論（数値の事実）: 無更改は年俸の比率を約0.4に抑えられるが、総合力の合計は約6割に落ちる（414.5 対 682.6）。休む方が得にはならない。
- 結論（数値の事実）: 上限0.25では、全件でも優先順でも、3季続けて18人前後を保てない（2季目から8〜13人に減る）。上限0.10なら3季とも18人を保てるが、3季目は予算の約94%（最大97%）まで使う。上限0.00なら18人を保て、予算の約70%。
- 「更改しない時に希望額より低く提示できる仕組み」は作りません（上限率 0.10 で人数を保つ方針）。

### 最下位の階層への入れ替え規則（クラブの数を保つ）

- 配布版の全チームのIDを昇順に並べ、先頭から大会の合計（18）を取り、大会の順（1部・2部・3部）に所属を割り当てる（既存の割り当てと同じ）。
- 最下位の階層（3部）の中で、IDが最も大きいクラブを入れ替えの相手にし、キャンペーンから外す（配布版のデータは変えない）。
- 新規クラブを最下位の階層へ入れる。これでクラブの数は18のまま。
- 階層ごとのクラブ数が大会の設定と違う時、`begin_league_placed` は失敗する（設定にない大会への所属も拒否する）。
- 外したクラブは、このキャンペーンの中にだけ存在しない。別のキャンペーンでは配布版から読み直すので影響しない。

### 乱数の流れ

- 選手ごとに別の流れを使う（`CampaignRandomStream.create(種, 0, 0, "campaign/generate/player/<番号>/<用途>")`。用途は attributes・potential・age・name）。選手を1人増やしても、他の選手の結果は変わらない。
- 同じ入力と種なら、同じ文書になる（試験で二回作って `players.json` の文字列を比べる）。種を変えると能力が変わる（試験）。
- 時刻やOSの乱数は使わない。画面で種を決めるのは確認の時の1回だけで、作成の時は確認で決めた種をそのまま使う（作り直しは「別の選手で作り直す」の操作だけ）。
- 辞書の並び順に依存しないよう、IDと名前の並びはソートして使う。

### 保存の単位

- 保存先は既存の設計どおり `user_data/saves/campaigns/<campaign_id>/`（`CampaignSaveStore.default_saves_dir`）。Issueの `user://saves` は、既存のキャンペーンの置き場に合わせて置き換えた。
- 中身: `campaign.json`（既存の保存）・`club.json`（入力の値・配置・報告・チームデータ）・`players.json`（選手の要約）・`competition.json`（既存のリーグの保存形式）・`replay/`（空）。
- 一時フォルダは作成ごとに名前を変える（`.creating/creating-<一意の値>/`）。その中に `claim.json`（作成の時刻）の印を書き、キャンペーン（`<campaign_id>/`）を保存の仕組み（`CampaignSaveStore`）で書いて読み直しの検査を通してから、一時フォルダの中の名前を `campaign_id` に変えて一度に置く。失敗時は一時フォルダを消す。
- 作成の前に、自分の印の一時フォルダで作成から24時間を超えたものだけを消す（`CampaignPackageWriter.remove_stale`）。他の名前のフォルダには触らない。
- キャンペーンの一覧（`CampaignSaveStore.list_campaign_ids`）は、名前が「.」で始まるフォルダと `campaign.json` の無いフォルダを数えない。
- 同じIDのフォルダが既にあれば拒否する（上書きしない）。
- 隠しフォルダも含めて消すため、`CampaignPackageWriter._remove_tree` は隠しの項目も列挙する（以前は隠しフォルダが残っていた。修正）。

### 入力の検査

- 監督名・クラブ名・ホームタウン: 前後の空白を除いて 1〜40 文字。制御文字（C0・DEL・C1・ゼロ幅など）は不可。
- 前後の空白は半角・改行・タブと全角の空白（U+3000）を除く（`CampaignCreateRequest.trim`）。全角の空白だけの名前は空として拒否する。
- 略称: 前後の空白を除いて 1〜8 文字。同じ制御文字の検査。
- 色: `#RRGGBB` の形。不透明（アルファ1）。
- 問題の文言は欄の名前つきの日本語で、画面の確認の欄に出す（`NewCampaignSession.problems`）。
- 名前の候補（`data/game/name_pools_ja.json`）は架空の名前だけを使う。実在の選手・クラブの名前は使わない。

### 画面

- `NewCampaignView`（`scenes/app/new_campaign.tscn`）は二段階。入力の段階: 左に4つの文字欄と2つの色（`ColorPickerButton`）、右に色の見本（メインとサブの帯）。確認の段階: 左に入力の内容と種、右に選手の一覧（名前・ポジション・年齢・総合）。
- 下部の固定の欄に操作を置く。入力の段階は「確認する」「戻る」。確認の段階は「入力に戻る」「別の選手で作り直す」「作成する」「戻る」。「作成する」は確認の後だけ表示する。
- 初期フォーカスは監督名。Enterで確認、Escは確認の段階なら入力へ戻り、入力の段階なら戻る要求を出す（Escは入力欄に先に取られないよう `_input` で受ける）。Tabで欄とボタンを移れる。
- 作成の途中は「作成しています」を出し、ボタンを押せなくする（二重押しを防ぐ）。失敗したら理由と問題を出し、押し直せる（確認は保つ）。
- スクロールを使わない。1280x720 で2列に収まることを撮影で確認（`new_campaign_1.png` が入力、`new_campaign_2.png` が確認）。
- メニューからは開かない。`NewCampaignView.open(host, saves_dir)` だけを用意する。作成の後の行き先（#171）は画面に出さない。

### 画面を使わない入口（CLI）

- `godot --headless --path godot --script res://scripts/game/campaign/campaign_create_cli.gd -- --manager 名 --club 名 --short 略称 --town 町 --primary #RRGGBB --secondary #RRGGBB --seed 整数 [--saves-dir 保存先] [--template ID]`。
- 既存の evaluator の CLI と同じ起動の形（`extends SceneTree`、`--` の後が引数）。結果は1行のJSONで表示する。
- 終了コード: 0 は作成できた。1 は工場が失敗した（入力の問題を含む）。2 は引数の誤り（知らない引数・知らない雛形・空の `--saves-dir` を含む）。
- 画面との違い: CLI は `--seed` を必ず指定する（画面は確認の時に種を決め、作り直しができる）。CLI は確認の段階を持たず、作り直しの操作もない。保存先は既定の `user_data/saves/campaigns`（`--saves-dir` で変更）。

### 追加・変更したAPI

- `SeasonAdvanceService.begin_league_placed(seed, season, team_choices, memberships)`: 所属を外から渡して最初の季を作る。階層ごとのクラブ数を検査する。`begin_league` の動きは変えない。
- `TransferService.register_team_contracts(state, choice, salary_ratio = 1.0, potentials = {})`: 年俸に掛ける比率と潜在能力の辞書を渡せるようにした（既定は従来どおり）。
- `TransferService.renewal_ask(state, player_id)`: 更改の希望額と上限を返す（上の規則）。`TransferRules.renewal_raise_limit` を追加（既定 0.10。暫定で、#172 で調整）。
- `CampaignFactory.preview(request)`: 保存せずに選手の一覧（名前・ポジション・背番号・年齢・先発・総合）を作る。確認の段階で使う。作成と同じ手順・同じ種なら同じ選手になる。
- `CampaignSaveStore.list_campaign_ids()`、`CampaignCreateRequest.trim(text)`、`CampaignPackageWriter.remove_stale(root, now_unix)`、`CampaignCreateCli.run(args)` / `parse_args(args)`。

### 試験

- `tests/game/test_campaign_factory.gd`（`KADOCALCIO_CAMPAIGN_FACTORY_TESTS:`）: 入力の検査、既定の作成（18人・GK2・先発11・能力0〜5500・キャリアの有無）、同じ種で同じ文書・種で変わる、既存の非上書き、原子的な失敗（一時フォルダも残らない）、配布版の不変、作成→最初の週→公式戦（18000ステップ）→反映→保存→読み直しの通し、24種の数値、潜在能力の一貫性、能力の全項目、全角の空白の拒否、一覧が一時フォルダを数えないこと、古い一時フォルダの掃除、CLI（成功・引数の不足・色の誤り）、階層のクラブ数の検査と同梱の配布元、3季の更改の実測（12種×全件/無更改）。
- `tests/game/test_campaign_renewal.gd`（`KADOCALCIO_CAMPAIGN_RENEWAL_TESTS:`、約45秒）: 3季の更改の比較（全件・優先順・無更改。上限0.10と0.00）、予算0での増額の拒否、GKの補い（先発11人・GK1人以上）、次の季の最初の公式戦（方針ごとに種0の1件＋予算0で1件）。
- 試験の分け方: 作成の検査は `test_campaign_factory.gd`（約31秒）、更改の比較は `test_campaign_renewal.gd` へ分けた（1ファイル60秒以内）。短い試合は1件約6秒と重いため、種ごとではなく方針ごとに1件へ絞った（36件から4件）。上限0.10の比較は優先順の結果を使い回し、同じ確認を二度回さない。同梱のチームは作成のたびに読まず、プロセス内で一度だけ読む（作成1回は約470msから約155msへ）。
- `tests/new_campaign_screen_tests.gd`（`KADOCALCIO_NEW_CAMPAIGN_SCREEN_TESTS:`）: 初期の表示（初期フォーカス・スクロールなし）、空欄・長さ・制御文字・色の誤りの文言、全角の空白だけの名前の拒否、確認の段階（選手の一覧・種・作成ボタン）、作り直しで種が変わる、二重押しの防止と作成の種の保持（保存した種と確認の種が一致）、Enterの確認、Escの段階の戻り、1280x720の撮影（`KADOCALCIO_NEW_CAMPAIGN_SHOT_INPUT` と `KADOCALCIO_NEW_CAMPAIGN_SHOT_CONFIRM` で保存先を指定した時）。

### Issueからの置き換え

- 保存先: `user://saves` → `user_data/saves/campaigns/`（既存の設計に合わせた）。
- 潜在能力: 登録の前に生成値を使う（#161の既定の式は使わない。置き換え）。
- 年俸: `starting_salary_ratio` 0.4 を導入（標準の年俸では予算に収まらないため）。
- 更改: 希望額の上限を 0.10 にしました（暫定。0.25 では2季目以降に人数が8〜13人へ減るため。低い提示の仕組みは作らない）。
- 能力: 57項目の全てを生成（一部が既定の値のままだった問題の修正）。
- 最下位の入れ替え: 上の規則（ID順で最大のクラブを外す）。
- 配布チーム: 同梱の `data/teams` だけを読む（利用者の追加に左右されないため）。

### 未解決

- 作成の後の行き先（#171）: 未実装。画面からは出さず、メニューにも入れていない。
- 更改の上限率の調整（0.10 は暫定。#172 で決める）。
- 締めの後の squad 条件（25人枠・先発7〜11・GK1以上、`TransferService._check_roster_shape`（公開の窓口は無い。試験から呼ぶ））は全ての季・方針で満たす（試験済み）。ただし次の季の最初の試合の入力を実際に作る試験は未実施（別の作業）。
- 年俸の比率（0.4）と弱さの範囲（0.70〜0.90）は、実測で決めた初期値。ゲームの設計の評価は次の作業で見直す。
- 最下位の入れ替えで外したクラブは、このキャンペーンでは出場しない（配布版のデータには残る）。
