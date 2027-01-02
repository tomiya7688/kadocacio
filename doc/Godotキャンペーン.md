# Godotキャンペーン（#158）

## 要約

- 目的: 1週間をキャンペーンの唯一の進行単位にし、公式戦・特訓・休養・交渉・出場停止・自主練の更新順を1か所（`CampaignService.advance_week`）に固定します。
- 状態: 実装済み（第一段。週の骨組み・保存・試験。週の中身の処理は後続Issueが差し込みます）。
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

- 実装: `godot/scripts/game/training/`。候補のデータは `godot/data/game/training_tasks.json`（配布版に入る）です。
- 入力は試合側の構造化イベント（`event_type`・`team_id`・`player_id`・`metadata`）です。表示用の文章は解析しません。
- 試合側には構造化イベントがまだ無いため、実際の試合とは接続していません。試験は同じ形の入力で行います。

| カテゴリ | データの候補（`event_type`） | 試合側の現状 |
| --- | --- | --- |
| finishing | `shot`・`shot_on_target`・`goal` | 表示文のみ（`shot_release_system.gd`・`goal_system.gd`）。構造化なし |
| defending | `interception` | 表示文のみ（`ball_contact_system.gd` のパスカット）。構造化なし |
| tackling | `tackle` | 表示文のみ（`tackle_system.gd`）。構造化なし |
| goalkeeping | `save` | 表示文のみ（`keeper_contact_system.gd`）。構造化なし |
| aerial | `aerial_duel` | 表示文のみ（`aerial_system.gd`）。構造化なし |
| set_piece | `set_piece` | 表示文のみ（`set_piece_system.gd`）。構造化なし |
| passing・possession・stamina・positioning | 候補なし | 残課題。対応するイベントが試合側に無い |

- 報酬の数は基準3に、相手÷自クラブの強さ（0.75〜1.75）と係数（公式戦1.0・練習試合0.8）を掛け、1〜6に収めます。一致したイベント数を超えません。
- レア度2以上は、強さの比を `レア度-1` 乗して重みに掛けます（レア度が上がるほど強い相手で出やすくなります）。
- 乱数は `CampaignRandomStream` の試合IDつきの流れを使います。候補はID順に並べます。
- 重みが0以下、または有限でない候補は抽選から除きます。候補が無ければ課題は0個です。
- 取得したtokenの由来は `CampaignState.training_tokens` に保存します。在庫 `training_inventory` はその個数の集計です。保存ファイルで欠けていれば空として読みます。

## 未解決

- 試合側の構造化イベント（`event_type`・`team_id`・`player_id`）が無いため、試合と課題の報酬は接続していません（#123 の後続で出す）。表示用の文章からの変換はしません。
- 位置取り・持久・パス・ボール保持の課題は、対応するイベントが無いため候補を作っていません。
- 同じ試合の報酬を二度適用する防止は、まだありません（呼び出し側が一回だけ適用します）。
- キャンペーンの完了と、リーグ側の `played` の連携は未確認です。連携が無いと繰り越しで同じ試合が返ります。
- `club_state` と `player_campaign_states` の中の数値は、JSONの読込で実数に戻ります（Godotの辞書の比較では `100` と `100.0` が別の値になります）。型の確定は#165・#161で行います。
- 交渉・怪我・出場停止などの中身は、差し込み口が既定で何もしません。
