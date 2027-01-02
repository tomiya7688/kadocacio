# Godotキャンペーン（#158）

## 要約

- 目的: 1週間をキャンペーンの唯一の進行単位にし、公式戦・特訓・休養・交渉・出場停止・自主練の更新順を1か所（`CampaignService.advance_week`）に固定します。
- 状態: 実装済み（第一段。週の骨組み・保存・試験。週の中身の処理は後続Issueが差し込みます）。特訓（#160）は、課題1〜3個の予告・確定・試合の能力への反映まで実装済みです（画面は #171）。
- 最終確認日: 2027-01-02
- 親ページ: [設計書の目次](../docs/README.md)
- 関連: 対象Issue [#158](https://github.com/tomiya7688/kadocacio/issues/158)、依存 [#121](https://github.com/tomiya7688/kadocacio/issues/121)・[#136](https://github.com/tomiya7688/kadocacio/issues/136)（リーグ日程とセーブ）、後続 [#159](https://github.com/tomiya7688/kadocacio/issues/159)〜[#166](https://github.com/tomiya7688/kadocacio/issues/166)

## 適用範囲

- 対象: 週の状態、公式戦と特訓の記録、`advance_week` の拒否と固定順、週の乱数の流れ、キャンペーンの保存と読込、リーグ日程からの公式戦の読み取り。
- 対象外: 課題の生成（#159）、特訓の効果（#160）、選手の成長（#161）、疲労・怪我・出場停止の計算（#162）、交渉・移籍（#166）、クラブ経営（#165）、UI。これらは後続Issueで差し込み口に入れます。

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
| 3 | 出場停止・怪我の残り週を減らす | `availability` | #162 |
| 4 | 疲労の回復 | `fatigue_recovery` | #162 |
| 5 | 自主練と成長 | `autonomous_training` | #161 |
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
| `fatigue_delta` | 疲労の加算（-100〜100の整数）。今は値を記録するだけです（#162）。 |
| `skill_chance` | 技（`skills` の正準名）と確率（0〜1）の配列。技の抽選に使います。 |
| `type_shift` | 型（`player_types` の正準名）から確率（0〜1）の辞書。型の抽選に使います。 |

- 読み込みは起動時に行い、存在しない能力キー・技・型・課題、範囲外の数値、汎用の欠落、同じ課題の組み合わせの重複は拒否します。
- 配布版には特別なレシピを14件入れています（汎用1〜3個とは別）。上がり幅は35と10を基本にしています。
- 数値は仮の値で、#161（伸びしろ）と #162（疲労・怪我）で調整します。

### 処理の順番

1. 前提の検証（`TrainingService.preview` と `commit` で同じ）: 選手の状態の存在と形式、課題が1〜3個、全ての課題が存在し在庫が必要な個数以上、今週まだ特訓していない。
2. 予告（`preview`）: 状態の照合用ハッシュを作り、レシピを選び（並びに依らない多重集合の一致。無ければ汎用）、上がり幅に倍率（#161の窓口。既定は1）を掛けて、0〜5500に収めた後の値を計算します。状態は変えません。
3. 確定（`commit`）: 予告の検証、予告のハッシュと現在の状態の一致（古い予告は拒否）、予告を作り直して内容の一致を確かめてから、作業用の複製で次を行います。
   1. 課題の消費（`consume` が真の時。由来のtokenと在庫を個数どおりに外す）
   2. 能力の値を予告の後の値へ写す
   3. 技と型の抽選（`CampaignRandomStream`。同じ状態なら同じ結果。当たりでも外れでも毎回一回ずつ抽選する）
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
| `fatigue` | 疲労の値（今は記録のみ。#162）。 |

- 今週の特訓済みは `week.trained_player_ids` に入ります（既存の項目）。課題の在庫は `training_inventory` と `training_tokens` に入ります（既存の項目）。

### 数値の照合

- JSONで保存して読み直すと整数が実数になります。照合のハッシュ（`TrainingService.state_fingerprint`）は、整数と同じ値の実数を同じ文字列にする `canonical_text` で作るため、保存の前後で変わりません。

### 差し込み口（#161・#162）

- `TrainingHooks.growth_multiplier(player_id, stat_key)`: 既定は1.0。#161の伸びしろの倍率はここで差し替えます。
- `TrainingHooks.apply_fatigue(player_state, delta)`: 既定は疲労の値へ加算して OK を返します。#162はここで疲労の計算に置き換え、失敗を返せます。
- 差し込み口は `TrainingService` の `_init` で渡します（省略時は既定）。

### 未解決

- Issueの例のうち `movement_basic`（課題にない）・`direct_shot`（技にない）・`attacking`（型にない）は、既存の定義へ置き換えて使っています（`passing_clean`・`ダイレクトボレー`・`アタッカー`）。
- 汎用1〜3個の上がり幅は仮の値で、能力の種類は課題に依りません。
- 疲労の値は記録のみです（#162）。伸びしろの倍率は1のままです（#161）。
- 画面からの特訓の操作と、選手の状態の登録の呼び出し場所は #171 で接続します。

## 未解決

- 位置取り（`positioning`）は出来事が無いため、候補を作っていません。
- 自クラブの公式戦を裏で計算する親の仕事の組立てはまだ `record_actions` を指定していません（記録の入口は用意済み）。
- 練習試合は課題の対象外です（`CampaignMatchService` は公式戦だけを扱います）。
- 交代で退場した選手の体力は、試合の終わりに追跡中の選手として1件だけ記録します。
- 刻み上限で終わった試合は、体力の記録を試合の終わりの状態で作ります。
- 走行距離の品質の係数（90000）は仮の値です。
- `club_state` と `player_campaign_states` の中の数値は、JSONの読込で実数に戻ります（Godotの辞書の比較では `100` と `100.0` が別の値になります）。型の確定は#165・#161で行います。
- 交渉・怪我・出場停止などの中身は、差し込み口が既定で何もしません。
