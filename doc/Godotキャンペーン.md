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
- 交代で入った選手は、控えの並びの番号の選手IDを付けます（`TeamState.bind_judgement_id`）。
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
