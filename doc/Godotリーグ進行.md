# Godotリーグ進行（#136）

## 要約

- 目的: Python版 `LeagueManager` のリーグ進行を、表示と分けた型付きGDScriptへ段階的に移します。
- 状態: 第一段（日程と順位表の純粋計算）、第二段（トーナメント・入替戦・日付進行・結果記録・年度切替）、第三段（セーブの保存・読込・旧形式の移行）、第四段（リーグ編集とテンプレート）、第五段（描画なしの1試合の計算と結果の記録）、第六段（リーグ戦を開始の画面でのセーブの一覧・新規開始・再開・削除）、第七段（リーグを進める画面）、第八段（観戦予約と3D観戦の接続）、第九段（チーム別の戦績の読み出しと表示）、第十段（オート進行）を移植済みです。並列処理・時計同期・進捗キュー・CPU制限・telemetry（#137）は未移植です。
- 最終確認日: 2026-12-28
- 関連文書: [Godot移行](Godot移行.md)、[Godot移行の対応表](../godot/README.md)、対象Issue [#136](https://github.com/tomiya7688/kadocacio/issues/136)

## 適用範囲

この文書は、Godot側のリーグ進行の演算（Node無し）、セーブを選ぶ画面（第六段）、リーグを進める画面（第七段）、観戦との接続（第八段）、オート進行（第十段）を扱います。観戦画面そのもの・裏試合の並列処理（#137）は対象外です。進行中のセーブの編集（「リーグ戦編集」タブ）は[Godotリーグエディタ](Godotリーグエディタ.md)にあります。通常の入口はPythonのままです。

## 第一段: 日程と順位表

| Python参照（`scripts/league/league_manager.py`） | Godot側 | 責務 |
|---|---|---|
| `LeagueManager._round_robin_rounds` | `godot/scripts/league/league_schedule_rules.gd`（`round_robin_rounds`） | ホーム/アウェーの総当り。奇数は休みを入れ、後半は前半のホームとアウェーを入れ替えます。 |
| `LeagueManager.promotion_playoff_day` | 同（`promotion_playoff_day`） | 入替戦の日（12月の第2土曜、342〜348日目）を返します。 |
| `LeagueManager._build_all_schedules`（レギュラーシーズン部分） | 同（`build_regular_fixtures`） | 開幕日（旧キー開始日、既定14）から最終節日（既定330、入替戦の7日前まで）へ節を均等に割り当てます。 |
| `LeagueManager._resolve_multi_league_conflicts` | 同（`resolve_multi_league_conflicts`） | 優先所属リーグの日程を保ち、同じ日に重なった下位の試合を後ろ、無ければ前の空き日へ移します。 |
| `LeagueManager._calculate_standings` | `godot/scripts/league/league_standings_rules.gd`（`calculate`） | レギュラーの消化済み試合だけを集計し、勝点・得失点差・得点・勝利数・名前の順に並べます。 |

### 一致させた細部

- 節日の計算はPythonの `round()` と同じ偶数丸め（0.5は偶数側）にしています。
- Pythonの `sorted` は安定ソートです。Godotの `sort_custom` は安定でないため、元の順番を最後の比較キーにして同じ並びにしています。
- 名前の比較は、Pythonの `casefold()` の代わりに `to_lower()` を使います。照合データは両者が一致する名前（英字と日本語）に限ります。`ß` などを含む名前では、同点時の並びがPythonと異なる場合があります。
- 開幕日・最終節日に `"14.5"` などの数値でない文字列があると、Pythonは例外で止まりますが、Godotは数値として読みます。通常の定義データは整数なので、照合の対象外です。

## 第二段: トーナメント・入替戦・日付進行

| Python参照（`scripts/league/league_manager.py`） | Godot側 | 責務 |
|---|---|---|
| `_tournament_participants` / `_next_free_competition_day` / `_make_tournament_round` / `_advance_tournament_if_ready` | `godot/scripts/league/league_tournament_rules.gd` | 参加者の選び方（前年順位を含む）、空き日の探索、1回戦の組合せ・不戦勝、次の回戦への進行を計算します。 |
| `ensure_promotion_playoffs` / `_resolve_promotion_playoff` | `godot/scripts/league/league_promotion_rules.gd` | 入替戦の作成（今季の順位表を一度だけ保存）と、結果による昇格・残留・同点の決着を行います。 |
| `_build_all_schedules`（トーナメント部分）/ `fixtures_on_day` / `next_matchday` / `_process_day` / `advance_day` / `advance_to_next_matchday` / `apply_headless_results` / `record_result` / `result_from_fixture` / `complete_watched_fixture` / `_start_next_year` | `godot/scripts/league/league_season_progress.gd` | 日付進行、結果の適用、結果記録、年度切替を行います。 |
| 状態 | `godot/scripts/league/league_season_state.gd` | 年・日・試合・履歴・所属・選択・進行の値だけを持ちます。 |

### 一致させた細部

- PK決着は2種類あります。トーナメントは試合IDのSHA-256の先頭2バイト（big-endian）を2で割った余りから決めます。入替戦は先頭1バイトの最下位ビットで決めます。
- `last_results` を `(リーグ, 回戦, ホーム名)` で並べます。Godotの `sort_custom` は安定でないため、元の順番を最後の比較キーにします。
- 年度履歴へ入れる値は複製します。後から元の状態を変えても履歴は変わりません。
- `fulltime` が厳密に `true` でない結果は無視します。同じ試合への二重の結果は、最初の一件だけを適用します。
- 進行の処理は保存しません。変更の有無は `save_requests`（代用品の保存回数）で比べます。保存は第三段の `LeagueSaveStore` を呼出し元が使います。

## 検証

- 参照データ: `scripts/tools/godot_league_season_fixture.py` が、実際の `LeagueManager` の未束縛メソッドを代用品へ束縛し、24シナリオ・752操作の結果と状態を書き出します。実セーブは読まず、`save()` は代用品の回数に置き換えます。
- 被覆: 不戦勝、複数回戦からの優勝、両側のPK、前年順位（履歴ありとなし）、空き日の前後探索、入替戦の昇格・残留・同点、2チーム未満の下位、観戦の有無、年末の切替、連続する年度、`fulltime` が偽の結果、二重適用を含みます。
- Godot側: `godot/tests/league_season_tests.gd` が2620検査で照合します（失敗0）。PK判定を反転させると15件の失敗になり、元に戻すと0件に戻ることを確認しました。
- 文字列の並び: `string_order_cases` の169組で、Godotの `<` がPythonの比較と一致することを確かめます。ダイジェストは142件で確かめます。

## 検証（第一段）

- 参照データ: `scripts/tools/godot_league_schedule_fixture.py` が、`LeagueManager` を実体化せず必要な属性だけのスタブで未束縛メソッドを呼びます。結果は利用者ログ配下の `godot/league_schedule` へ書き出します。
- Godot側: `godot/tests/league_schedule_tests.gd` を `python -m scripts.tools.godot_runner test` の中で実行し、全ケースを照合します。
- Python側: `tests/test_godot_league_schedule.py` が、生成の決定性と実クラスとの一致を検査します。

## 第三段: セーブ

| Python参照 | Godot側（`godot/scripts/league/`） | 責務 |
|---|---|---|
| `save_migrations.py` | `league_save_format.gd` | 形式版の判定・検証・v0からv1への移行。ファイルに触れず、入力を変えません。 |
| `_apply_state` / `_state_payload` | `league_save_codec.gd` | セーブ辞書と `LeagueSeasonState` の相互変換。既定値・丸め・型の選別を合わせます。 |
| `refresh_teams` / `_migrate_stale_team_ids` / `_update_team_snapshots` / `create_new_save`（状態の部分） | `league_team_refresh.gd` | 保存チームの優先、旧IDの置換、所属の補正、日程の作り直し、新規枠の初期状態。 |
| `team_snapshot_from_choice` / `team_choice_from_snapshot` | `league_team_snapshot.gd` | チームスナップショットの作成と復元。 |
| `_safe_save_stem` / `_backup_before_migration` / JSON読込 | `league_save_files.gd` | 名前の整形、範囲とリンクの検査、厳密な読込、上書きしない複製。 |
| `list_saves` の診断 | `league_save_diagnostics.gd` | 一覧の表示値と読み込めない理由。 |
| `_prepare_save_directory` / `_load_state` / `save` / `load_save` / `create_new_save` / `delete_save` | `league_save_store.gd` | 置き場の操作と、使用中の枠の管理。 |

`LeagueSaveStore` は、置き場のフォルダ、既定のテンプレート、外部のチーム選択肢を引数で受け取ります。置き場の既定値はなく、実データを勝手に指しません。テンプレートファイルの読み書き（`league_templates.py`）は移植していないため、旧IDを置き換えてもテンプレートファイルは書き換えません。

### 流れ

```mermaid
flowchart TD
    A[読込] --> B{読めて形式が正しいか}
    B -- いいえ --> F[failed_save_pathだけを記録]
    B -- はい --> C{旧形式か}
    C -- はい --> D[自動セーブ.json.v0.bak を作る]
    D -- 失敗 --> F
    C -- いいえ --> E[状態へ変換]
    D --> E
    E -- 失敗 --> F
    E --> G[save_pathを切替え、チームを結び付けて保存]
```

### 安全の条件

- 読込に失敗した時の `state` は `null` です。呼出し元は、今の状態を保ちます。
- 読めない・不正・未来の版のセーブは `save_path` を変えません。使用中の枠そのものが壊れた場合も、`save_path` と `failed_save_path` が同じ間は書きません。
- バックアップは、既にあれば上書きしません。作れない場合は、移行と保存をしません。
- 使用中の枠を削除すると保存先が空になり、次の保存で復活しません。
- 読込と削除は置き場直下の `.json` の名前だけを受け付けます。`..`・区切り・絶対パス・ドライブ指定・リンクを拒否します。
- 新規作成は既存の名前を上書きせず、`_2` から番号を付けます。
- 書込みは `TeamFileStore.write_json_atomic` を使います。失敗すると元のセーブが残り、`last_save_error` に理由が入ります。

### Python参照との意図した違い

- セーブの未知の最上位キーは、捨てずに書き戻します。
- 保存済みのチームスナップショットは作り直さず、そのまま書き戻します。無い参加チームの分だけを作ります。Pythonは毎回作り直すため、知らない項目が落ちます。
- 相対パスや置き場内の絶対パスは、Pythonと違いファイル名へ切り詰めず拒否します。
- 進行処理が扱えない形（定義や所属の型の違い）、不正なUTF-8、NUL、`NaN` などの非標準JSONは、壊れたセーブとして扱います。
- JSONの整数値の実数は整数と区別できません。`format_version` の `1.0` は受け付け、保存時は `50.0` を `50` と書きます。2の53乗を超える整数は精度が落ちます。
- チームの復元はGodotのチーム入力の検証を使います。データ内のチームIDの形式はPythonより厳しく拒否し、一覧に「保存チームを復元できません」と出します。
- 一覧は、状態へ変換できない枠も読み込めない理由に含めます。更新時刻は秒単位で、同じ時刻は名前順です。

### 性能

2026-12-25の第三段の時点では、`StrictJsonReader` の字句検査と `TeamFileStore.to_json_text` がGDScriptで1文字ずつ処理していたため、大きなセーブで時間がかかっていました。

- 読込: `StrictJsonReader._fast_accept` が、正規表現（PCRE2）の置換で全文が正しい字句だけでできているか、文字列の外に末尾カンマが無いかを先に確かめます。通れば遅い1文字ずつの検査を省きます。通らない時だけ従来の検査で、エラーの位置と行を求めます。受け付ける範囲は従来と同じです。
- `RegEx.sub` は照合エラーの時に空文字列を返すため、末尾に番兵の制御文字を付け、番兵が残った時だけ成功とみなします。
- 書出し: 断片を一つの `PackedStringArray` へ足して最後に1回だけ連結します。段下げは深さごとに使い回し、書き換えの要らない文字列はそのまま囲みます。出力のバイト列は変えていません。

同じ計測（約7.3MB、999リーグ・30年×1000件の結果、Linuxのヘッドレス実行）で、変更前と後は次のとおりです。

| 処理 | 変更前 | 変更後 |
|---|---|---|
| `TeamFileStore.to_json_text` | 1720ms | 618ms |
| `StrictJsonReader.read_file` | 4190ms | 531ms |
| `LeagueSaveStore.load_save` | 13110ms | 4655ms |

`load_save` には、JSON以外（形式の移行と状態への変換）の時間がまだ残っています。一覧は全枠を読むため、大きなセーブが多いほど時間がかかります。

### 検証（第三段）

- 参照データ: `scripts/tools/godot_league_save_fixture.py` が、実際の `LeagueManager` を一時フォルダへ差し替えて実行します。実データは、旧形式の `league_state.json` の複製だけを読みます。
- Godot側: `godot/tests/run_league_save_checks.gd` が値で照合し、守る条件を試験します。ファイルのリンクを作れない環境（Windowsの権限）では、その検査を飛ばして件数を出します。
- Pythonから: 参照の `save` が書いた字面のままのファイルを、Godotが読んで照合します。
- 逆方向: Godotが書いた3種のセーブを、`verify_godot_saves` がPythonで読み直して比べます。
- Python側: `tests/test_godot_league_saves.py` が参照データの生成と読み直しの失敗分岐を検査します。

## 第四段: リーグ編集とテンプレート

画面から呼ぶ編集操作を、表示と分けて置きます。失敗は理由の文字列、成功は空文字で返すので、画面は返った文をそのまま表示できます。

| Python参照 | Godot側 | 責務 |
|---|---|---|
| `LeagueManager` のリーグ・大会・所属・上下関係・試合日の編集 | `godot/scripts/league/league_editing.gd`（`LeagueEditing`） | 開幕前だけ許す編集を検査し、定義の保存、日程の作り直し、セーブの順に行います。 |
| `scripts/league/league_templates.py` | `godot/scripts/league/league_template_files.gd`（`LeagueTemplateFiles`） | テンプレートの一覧・読込み・保存・作成・改名・削除を行います。 |

- 保存先は、IDから英数字と `_`・`-` 以外を除いた名前にします。フォルダの外は指せません。標準テンプレートは削除できません。
- 書込みは `TeamFileStore.write_text_atomic` で一時ファイルから置き換えます。改行はPythonと同じく、Windowsでは `CRLF`、末尾の改行は無しです。
- 編集の途中で定義の保存に失敗すると、理由を返して止まります。それまでの変更はメモリ上に残ります（Pythonの例外時と同じです）。
- 照合の方法と、Pythonと同じにした注意点は[Godot移行](Godot移行.md)の「#136 の進捗」にあります。

## 第五段: 描画なしの1試合と結果の記録

Pythonの `LeagueManager.simulate_fixture` の同期経路（`_run_headless_league_match` を通る部分）を、Node無しの `league_match_simulator.gd`（`LeagueMatchSimulator`）へ移します。描画・並列処理・時計同期・進捗キュー・CPU制限・telemetryは#137の範囲で、入れていません。

| Python参照 | Godot側 | 責務 |
|---|---|---|
| `scripts/core/match_seed.py` の `league_fixture_seed` | `LeagueMatchSimulator.fixture_seed_text` | 「試合ID:ホーム名:アウェイ名」のSHA256の先頭8バイトを大端の符号なし64bitとして、桁あふれせず10進文字列にします。 |
| `scripts/league/league_manager.py` の `simulate_fixture` | `LeagueMatchSimulator.simulate_fixture` | 消化済みなら計算せず結果を返し、チームが無ければ0-0、それ以外は1試合を計算して `LeagueSeasonProgress.apply_headless_results` で記録します。 |
| `scripts/league/league_simulation_workers.py` の `_run_headless_league_match` | `LeagueMatchSimulator.play_match` | 試合入力（会場HOME・固定刻み・刻み上限・文字列の種）を作り、`MatchKernel` の START・刻み表の登録・STEP を、FULLTIMEか刻み上限まで行います。 |

- 試合入力は `MatchKernel.from_input` に渡します。拒否された時は `play_match` の戻り値の `finish_reason` が `rejected` になり、理由は `failure` に入ります。この試合は記録しません。
- `simulate_fixture` の戻り値は記録後の試合の結果で、`finish_reason` と `failure` を含みません。計算が完了しなかったことは、試合が未消化のまま（`played` が偽）かで判断し、理由が必要な時は `play_match` を呼びます。
- 刻み上限は既定で18000（Pythonの `MAX_FULL_MATCH_STEPS`）です。引数で変えられ、カーネルの上限も同じ値にします。
- `play_match` は中止の確認（`should_stop`）を受け取れます。毎刻み確かめ、中止された時は `finish_reason` が `cancelled` の未完了を返します。既定（確認なし）の結果は変わりません。
- 完了していない試合（刻み上限）は `LeagueSeasonProgress.apply_headless_results` が記録しません（Pythonの `fulltime` の判定と同じです）。

### 結果の値

| キー | 取得元 |
|---|---|
| `home_score` / `away_score` / `home_shots` / `away_shots` / `home_possession` / `away_possession` / `game_time` / `fulltime` | 観測（`MatchKernel.observe` の `snapshot`） |
| `goal_scorers` | `MatchKernel._state` の `goal_scorers`（公開観測に無いため、読むだけです。試合側は変更しません） |
| `engine_steps` | 呼出し側の刻み数 |
| `finish_reason` | `fulltime` または `step_limit`。拒否時は `rejected`（理由は `failure`）、中止時は `cancelled` です |

### 既知の差

- `game_time` を結果に加えています（Pythonの試合結果に含まれる値のため）。
- `goal_scorers` は `_state` を読んで取得します。公開観測に無いための例外です。
- 得点・統計がPythonの同じ試合と一致することは検査していません（試合全体のPython照合はまだありません）。

### 検証

- `scripts/tools/godot_league_match_fixture.py` が、Pythonの `league_fixture_seed` で種の期待値（日本語名・空文字・2^63以上の値を含む）を作ります。`godot/tests/league_match_simulator_tests.gd` が照合します。
- 同じ試合を刻み上限400で2回計算して結果が一致すること、消化済みは再計算しないこと、チーム欠落は0-0になること、刻み上限では記録されないこと、壊れたチームの試合は理由つきで拒否して記録しないこと、会場がHOMEで渡ることを確かめます。
- 通し1試合を1回だけ計算し、記録・試合統計・直近の結果が入ることを確かめます（同じ試合は再計算しないことも確かめます）。
- 実行はgodot_runnerの `run_league_match_simulator_checks` です。

## 第六段: セーブを選ぶ画面

メインメニューの「リーグ戦を開始」を、移行待ちの案内からセーブの選択画面へ置き換えました。Pythonの `game_app.py` の `new_save` / `resume\|` / `delete\|` と、`league_rendering.py` のセーブ一覧の表示を移しています。

| Python参照 | Godot側 | 責務 |
|---|---|---|
| `GameApp` の `new_save` / `resume\|` / `delete\|` の操作 | `godot/scripts/app/league_start/league_start_session.gd`（`LeagueStartSession`） | Node無し。置き場とテンプレートを決め、`LeagueSaveStore` の一覧・新規作成・読込・削除を呼び、画面の文言と読み込んだ状態の要約を返します。 |
| `league_rendering.py` のセーブ一覧 | `godot/scripts/app/league_start/league_start_view.gd`（`GodotLeagueStartView`） | 名前の入力・新規開始・一覧・途中から再開・削除・メッセージ・要約・戻るの表示と操作だけを受け持ちます。 |

- 置き場は `user_data/saves`、テンプレートは `user_data/config/leagues.json`（無ければ同梱の `leagues.json` を読むだけ）と `user_data/config/league_templates` です。データ基準は `MigrationPaths.data_root()` で、検査では `KADOCALCIO_DATA_ROOT` で一時フォルダへ切り替えます。
- チームの選択肢は、起動時に読み込んだチーム一覧（`TeamCatalog`）から作ります。
- 画面を開いて一覧するだけではファイルを書きません。書くのは「新規開始」「途中から再開」（読込後の保存）「削除」の操作の時だけです。
- 読み込めない枠は一覧にエラーを出し、「途中から再開」を押せません。
- 削除は、同じ枠で「削除」を2回押した時だけ行います（Pythonと同じ確認です）。
- 新規開始・再開の後は、読み込んだ状態の要約（年・日目・テンプレート・リーグ数・参加チーム数・消化試合数）を表示し、「リーグを進める」ボタン（第七段）を使えるようにします。

### Python参照との意図した違い

- 旧単独セーブ（ルートの `league_state.json`）は、自動セーブが無い時に限り、リーグ開始の画面を開いた時に自動セーブへ複製します。元のファイルは変えません。
- 引き継ぎの印: 一度引き継いだ（または確認した）旧ファイルは、`user_data/config/legacy_adoption.json` に大きさとSHA-256を書いて覚えます。利用者が自動セーブを消しても、旧ファイルが同じなら複製し直しません。旧ファイルの中身が変わった時だけ、自動セーブが無ければもう一度引き継ぎます。印はセーブ一覧に出ません。

- 同時に動くPython版とGodot版が同じ枠を書く場合（片方で削除した直後にもう片方が保存する、確認と削除の間にもう片方が保存する、同じ名前を同時に新規作成するなど）は、版の照合やロックをしていないため、後から書いた側が残ります。Python版どうしでも同じ前提で、両版を同時に起動して同じセーブを扱う使い方は想定していません。
- 再開の後の書き戻しに失敗した時は、読込には成功した旨と保存に失敗した理由を並べて表示します。

### 検証（第六段）

- `godot/tests/league_start_screen_tests.gd` が、一時フォルダだけを使い、空の一覧・新規作成・同名の番号付け・壊れたセーブのエラー表示・再開・2回押しの削除・戻る操作を画面から確かめます。実行はgodot_runnerの `run_league_start_checks` です。
- `godot/tests/run_tests.gd` が、メニューからこの画面を開き、戻れることを確かめます。

## 第七段: リーグを進める画面

「リーグ戦を開始」で新規開始か再開に成功すると、「リーグを進める」で進行画面へ移れます。Pythonの `game_app.py` の `advance_day` / `advance_matchday` / `toggle` / `toggle_tournament` / 裏試合の反映と、`league_rendering.py` の大会の選択・順位表・日程・直近の結果を移しています。

| Python参照 | Godot側 | 責務 |
|---|---|---|
| `GameApp` の進行・切替の操作、`start_league_simulations` / `update_league_simulations` | `godot/scripts/app/league_progress/league_progress_session.gd`（`LeagueProgressSession`） | Node無し。日付進行・切替・記録・保存を扱います。 |
| 同（順番と集計） | 同 `league_match_batch.gd`（`LeagueMatchBatch`） | Node無し。1試合ずつの順番、進み具合、中止、失敗の集計を扱います。 |
| `league_simulation_workers.py`（1試合分） | 同 `league_match_task.gd`（`LeagueMatchTask`） | 裏の1スレッドで1試合を計算します。並列化は#137です。 |
| `draw_league_screen` | 同 `league_progress_view.gd` | 日付・大会の切替・進行・進み具合と中止・途中保存・セーブ選択へ戻る操作。 |
| `_draw_league_table` / `_draw_league_schedule` | 同 `league_standings_panel.gd` / `league_schedule_panel.gd` | 順位表（リーグと年の切替・入替戦の結果）、次の試合日の日程、直近の同日結果（PKを含む）。 |
| `toggle_league` / `toggle_tournament` | `godot/scripts/league/league_selection_rules.gd` | 追加した時は、現在日までの未消化の試合を返し、画面が計算します。 |
| `available_years` / `standings_for_year` / `promotion_events_for_year` | `godot/scripts/league/league_season_history.gd` | 過去の年度の読み出し。 |

```mermaid
flowchart TD
    A[進行・大会の追加・残りの計算] --> B[日付と選択を変えて保存]
    B --> C{未消化の試合}
    C -- なし --> H[結果を表示]
    C -- あり --> D[入力の複製を裏のスレッドへ渡す]
    D --> E[主スレッドで結果を受け取る]
    E --> F{完了した結果か}
    F -- はい --> G[記録して保存]
    F -- いいえ --> I[失敗として控える]
    G --> C
    I --> C
```

### 計算と保存

- 計算へは試合と2チームの深い複製を渡し、状態の書換えは主スレッドの `apply_headless_results` だけが行います。1試合ごとに記録して保存します。
- チームが欠けた試合は、`simulate_fixture` と同じ `missing_team_result` で0-0にします。
- 計算中は、進行・大会の切替・残りの計算・途中保存・戻る操作を無効にします。順位表の年とリーグの切替は読むだけなので使えます。
- 中止すると未着手の試合を捨て、計算中の試合を次の刻みで止めます。計算し終えた試合は反映し、残りは未消化のままです。
- 画面を外す時（`_exit_tree`）とウィンドウを閉じる時は、中止してスレッドを待ち合わせてから進みます。
- 保存に失敗した時は `last_save_error` を画面に出します。「保存してセーブ選択へ」は、失敗した1回目は留まり、2回目は保存せずに戻ります。

### 中止・失敗した試合の扱い

次の試合日の検索（`next_matchday`）は現在日より後だけを見るため、当日に残った試合は「次の試合日まで進める」では計算されません（Pythonも同じです）。そのため次のようにします。

- 「未消化の試合を計算」は、選択中の大会の今年の試合のうち、現在日以下の日で未消化のものを計算します。
- 未消化が残る状態で進行を押すと、1回目は件数を示して止まり、同じボタンの2回目で残したまま進みます。何度も失敗する試合があっても進行できます。
- 年末に残したまま翌年へ進むと、残った試合は翌年の日程に引き継ぎません。

### Python参照との意図した違い

- 結果は全試合の終了後にまとめてではなく、1試合ごとに反映します。大会の追加で計算した過去の試合も、直近の結果に残します。
- 未消化を残して進む時の確認と、「未消化の試合を計算」を追加しています。
- 「観戦する」を追加しています。観戦の途中で戻ると何も記録せず、キックオフから見直せます。現在日より前に残った予約の試合も観戦できます。
- Pythonは観戦を始めた時点で、同じ日の他の試合を並行して計算します。Godotは観戦の結果を記録した後に計算します。
- 観戦の結果は、進行画面へ戻る時（または終了する時）に記録します。Pythonは試合終了の時点で記録します。
- リーグ編集タブは移していません。成績のチーム別表示は第九段、オート進行は第十段で移しています。

### 検証（第七段）

- `godot/tests/league_progress_screen_tests.gd` が、一時フォルダと短い偽の計算で、進行・中止・失敗・再計算・大会の切替・年度またぎ・保存の失敗・戻る・スレッドの後始末・3つの窓の大きさの配置を確かめます。実際の `play_match` は刻み上限2で1回だけ通します。
- 実行はgodot_runnerの `run_league_progress_checks` です。
- 実際の長さの試合を画面から計算した場合の所要時間と、実機の読み上げは検査していません。

## 第八段: 観戦予約と3D観戦

進行画面で次の試合日の試合を1件予約し、その日に3D観戦画面で最後まで見た結果をリーグへ記録します。順番は「観戦、記録、同じ日の残りを裏で計算」です。

| Python参照 | Godot側 | 責務 |
|---|---|---|
| `LeagueManager.toggle_watch` | `LeagueSelectionRules.toggle_watch` | 試合が無い・消化済み・大会が未選択なら無視します。同じ試合で解除し、予約は常に1件です。 |
| `LeagueManager._process_day` / `GameApp.start_league_fixture` | `LeagueProgressSession`（`watch_payload`）と `bootstrap.gd` | 予約の試合の日は裏計算を始めず、観戦画面へ移ります。 |
| `GameApp.finalize_league_match` / `LeagueManager.complete_watched_fixture` | `LeagueProgressSession.finish_watch` | 試合核がFULLTIMEの時だけ得点を記録して保存し、残りを計算します。 |

```mermaid
flowchart TD
    A[予約して日付を進める] --> B{予約の試合の日で両チームがある}
    B -- いいえ --> C[その日の試合を裏で計算]
    B -- はい --> D[観戦画面]
    D --> E{FULLTIMEで戻る}
    E -- いいえ --> F[記録しない。予約は残る]
    E -- はい --> G[記録して保存] --> H[同じ日の残りを裏で計算]
```

- 予約は日程欄の一覧で選び「観戦予約」で切り替えます。予約中の行は「【観戦予約】」で示します。
- リーグの選択を外して予約の試合が対象外になると予約を解除します。トーナメントの選択を外しても予約は残ります（Pythonの `toggle_tournament` と同じです）。予約の試合の日が現在日以下の時に選び直すと、過去の試合として裏で計算し、予約を解除します。
- 観戦の試合入力は裏計算と同じです（種は `fixture_seed_text`、会場HOME、刻み上限 `DEFAULT_STEP_LIMIT`、`choices_by_id` の選択データ）。
- 「観戦する」は、予約の試合が現在日までの未消化にあり、計算中でない時だけ押せます。
- 途中で戻る・進行が止まる・開始できない場合は記録せず、予約を残します。「未消化の試合を計算」を押すと予約の試合も裏で計算して解除します。
- チームが欠けた予約の試合は観戦せず、0-0にします。
- 試合が最後まで進んだ状態でウィンドウを閉じると、結果だけを記録し、残りは未消化のままにします。
- 閉じる時の保存に失敗した場合は終了せず、進行画面（設定画面が開いていれば閉じてから）に保存の失敗と「もう一度閉じると保存せずに終了します」の案内を出します。結果はメモリ上の状態に残るので、「途中保存」で再試行できます。案内を見せた後の次の閉じる操作は、保存せずに終了します。設定画面を閉じられない時（設定の保存に失敗する時）は、設定の案内欄に理由を出して観戦に留まり、設定を直してから「戻る」で進行画面に理由を見せます。別のリーグやメニューへ移ると、残っている理由は消えます。保存できた時は1回で終了します。途中で閉じた時は記録せず、1回で終了します。
- 観戦の結果を記録する時は、同じ日に記録済みの結果を残し、観戦した試合を重複なく足します（リーグ・回戦・ホーム名の順に並べます）。別の日の結果は外します。Pythonの `complete_watched_fixture` も同じ規則です。
- 進行画面は入るたびに作り直すため、観戦中の試合IDと試合核は `bootstrap.gd` が持ちます。

### 検証（第八段）

- `godot/tests/league_progress_screen_tests.gd` が、予約の操作と保存・再開、観戦前に裏計算が始まらないこと、途中で戻る・最後まで見る・二重記録・PK・入替戦・開始失敗・終了操作・チーム欠けを確かめます。閉じる時の保存の成否（1回で終了、失敗時の案内と結果の保持、次に閉じると終了、設定画面を開いたままの場合、途中保存での再試行）と、設定もセーブも保存できない時の扱い（設定の案内欄、「戻る」での再表示、案内の後の閉じる操作、途中で閉じた時、別の画面へ移った後の理由の消去）も確かめます。設定の保存失敗は、設定の保存先の親を書けないファイルにして起こします。実行はgodot_runnerの `run_league_progress_checks` です。
- 観戦の記録で同じ日の結果を残すことは、`tests/test_league_manager.py` の `test_watch_keeps_same_day_results_and_drops_other_days` と、照合資料の事象 `watched_with_same_day_results` で確かめます。実行はgodot_runnerの `_run_league_season_check` です。
- 観戦の最後は、得点と後半終了直前の時計を設定して短く進めます。
- 裏計算との一致は、試合入力の比較で確かめます。両方を最後まで進める比較は、通し1試合に約200秒かかるため常設の検査には入れていません。手元で2試合を最後まで進めて比べ、得点と進めたSTEP数が一致しました（2-0・12410 STEP、2-0・12235 STEP）。

## 第九段: チーム別の戦績

Python版のリーグ画面の「チーム別の戦績」（チームごとの年度別の順位と試合結果）を、進行画面の「成績」タブで見られるようにしています。読み取りだけで、リーグの状態もセーブも変えません。

| Python参照 | Godot側 | 責務 |
|---|---|---|
| `historical_teams` / `league_names_for_year` / `team_standings_for_year` / `team_results_for_year` / `all_results_for_year` | `godot/scripts/league/league_team_history.gd`（`LeagueTeamHistory`） | チームの一覧、年のリーグ名、チームの年度別の順位行、チームの試合結果、年の全結果を、Python参照と同じ規則で返します。返す値は複製です。 |
| `available_years` / `standings_for_year` | `godot/scripts/league/league_season_history.gd`（`LeagueSeasonHistory`） | 既存の読み出し。履歴の1年分を読むための `entry_for_year` を足しています。 |
| `_draw_team_history` / `_draw_team_year_ranks` / `_draw_team_year_results` / `_draw_team_result_row` | `godot/scripts/app/league_progress/league_team_history_panel.gd`（`GodotLeagueTeamHistoryPanel`） | 年度の選択、チームの前へ・次へ（末尾から先頭へ回る）、年度の順位（全行）、試合結果の一覧（勝敗は文字でも示す）。 |
| 「リーグ順位」と「チーム別」の切替（`history_mode`） | `godot/scripts/app/league_progress/league_progress_view.gd` の `history_button` | 成績タブの中で順位表とチーム別の戦績を切り替えます。計算中も閲覧できます。戦績は「成績」タブで見えている時だけ読み直し、開く時と成績タブへ戻る時に最新の状態で読みます。 |

### 規則

- チームの一覧: 選択肢のチームを名前付きで先に登録し、新しい年から順に、順位表と試合結果に出るチームを未登録の時だけ足します。同じチームの名前は先に登録されたもの（選択肢、次に新しい年）を採ります。並びは名前の小文字の順で、同じ名前は登録の順です。
- 試合結果: IDが一致するものを採ります。IDが両方とも空の古い結果は、その年の名前（選択肢の名前と順位表の名前）に一致した時だけ採ります。所属側（home・away）を加えます。並びは日、回戦、試合IDの文字列の順で、同じ時は元の順です。
- 今季の結果は消化済みの試合だけです。過去の年は保存された結果の一覧を複製します。結果の一覧が無い古いセーブは、リーグごとの結果と入替戦の結果から、試合IDが空でないものだけ重複を除いて復元します。
- 年度の選択は、今年を選んだ時は今年に追従し、過去の年を選んだ時はその年を覚えます。チームは年度を変えても保ちます。既定のチームは、順位表で選んでいるリーグの首位です。
- チームは「前のチーム」「次のチーム」と、一覧の選択（OptionButton）のどちらでも選べます。一覧の選択は、前へ・次への結果と常に同じ位置を示します。
- 年度の選択とチームの一覧は、中身（年の並び、チームの行の文字とID）が同じなら作り直しません。作り直さないため、開いた一覧は閉じず、フォーカスも移りません。
- 行の文字を作る時、名前がnullのチームは名前の代わりにIDを使い、IDがnullの行は読み飛ばします。表示に `<null>` は出しません。

### 読み直しと性能

- チーム一覧は、Python版の `_historical_teams_cache` と同じ条件（履歴の件数、今年、選択肢のIDと名前）が変わった時だけ作り直します。今季の試合が進むだけでは作り直しません。
- 一覧を作る処理は、履歴の結果と順位表を複製せずに読みます。公開の関数（`historical_teams` など）だけが複製を返します。
- 戦績は、戦績を表示する設定で「成績」タブが選ばれている間だけ読み直します（`_team_history_visible`）。日程タブを開いている間や、戦績を隠している間は、試合が進んでも読み直しません。開く時と「成績」タブへ戻る時（`_on_tab_changed`）に最新の状態で読みます。
- 計測（Godot 4.7.2、100チーム・過去20年・各年2000試合の結果・今季2000試合（1000試合消化済み）、`godot/tests/league_team_history_bench.gd` を一時的に実行。コミットしていません）:
  - 一覧の作成（条件が変わった時）: 約598ms（1回）
  - 表示中の読み直しで一覧を作り直す時（初回）: 約587ms
  - 試合が1件進んだ後の表示中の読み直し（一覧は作り直さない）: 約6.4ms
  - 表示中の読み直しの平均（20回）: 約6.0ms
  - 隠れている時の読み直し: 0回（処理なし）
- 計測は1つの機械の1回の実行です。機械の差で数字は変わります。

### Python参照との意図した違い

- 名前の小文字化は、Pythonの `casefold` の代わりに GDScript の `to_lower` を使います。そのため `ß` など一部の文字の並びがPythonと異なる可能性があります。文字列の大小の比較そのものは符号位置順で、Pythonと一致することを検査しています。
- Pythonが例外で止まる壊れた値（辞書でない履歴、数値にできない年、辞書でない順位行、数値にできない日）は、読み飛ばすか0として扱います。Pythonが読み飛ばせる値（文字列の年、小数の年、辞書でないリーグ、リストでない結果）は、Pythonと同じ結果にします。
- 試合が消化済みかは、Pythonの真偽の判定（0、空文字、空の配列と辞書は偽）に合わせます。
- 名前やIDがnull（JSONの `null`）の時、Pythonは `str(None)` で「None」と出すか、並べ替えで例外になります。Godotは名前の代わりにIDを使い、IDが空の行は読み飛ばし、表示に `<null>` を出しません。
- 年度の順位は、Pythonが3行までしか描かない制限を外し、全行を表に出します。

### 検証（第九段）

- 参照: `scripts/tools/godot_league_team_history_fixture.py` が、`LeagueManager` の戦績メソッドを必要な属性だけのスタブに束縛して、5つの場合（標準、古い保存の復元、読み飛ばせる壊れた値、初年度、結果の無い年度）の参照を作ります。文字列の大小の組は11件です。実行はgodot_runnerの `_run_league_team_history_check` で、`godot/tests/league_team_history_tests.gd` が293検査で照合します（失敗0）。Pythonが例外で止まる壊れた値と、nullの名前・IDは、Godot側だけで検査します。
- `tests/test_godot_league_team_history.py` が16件で、参照の決定性、今季の消化済みの判定、同日の並び（同じチーム・同じ日・同じ回戦で試合IDだけが違う R9・R10 を、入力順 R9 → R10 で置き、Pythonの並び（日、回戦、試合IDの文字列）で R10 が先になることを確かめます）、名前だけの結果、復元の重複除去、読み飛ばし、初年度、空の年度、新しい名前の採用、選択肢の名前の優先、文字列の大小、複製、隔離した書き出しを確かめます。fixtureモジュールは文・分岐とも100%です。
- `godot/tests/league_progress_screen_tests.gd` の `_check_team_history` が、切替、既定のチーム、前後の循環、一覧の選択と前後の一致、`<null>` の無い文字、過去の年でのチームの保持、今季の結果の記録による表の更新と年度・チームの保持、試合の記録で一覧を作り直さないこと、隠れている間は読まないこと、日程タブを開いている間は読まないこと、成績タブへ戻った時の最新化、開いた時の最新化、同じ一覧の時のフォーカスと一覧の保持、960×540と1280×720の配置、順位表が成績タブの残りの高さいっぱいに広がること、Enterでの戻りを確かめます。実行はgodot_runnerの `run_league_progress_checks`（ok 1797）です。
- 順位表の先頭の行が辞書でない・IDが空の時は、`GodotLeagueTeamHistoryPanel.first_team_id` が読み飛ばして次の行を使います。

## 第十段: オート進行

進行画面の「オート進行…」で設定欄を開き、「この設定で開始」で、試合日の消化と年度の切替を繰り返します。デバッグ用の機能で、設定はセーブに書かず、アプリを終えるまで保持します。

| Python参照 | Godot側 | 責務 |
|---|---|---|
| `LeagueAutoProgressConfig` | `godot/scripts/league/league_auto_config.gd` | 観戦の方法（ランダム観戦・観戦なし・指定チームだけ）、速さ、指定チーム。 |
| `choose_auto_watch_fixture` / `league_auto_focus_choices` | 同 `league_auto_rules.gd` | 観戦の候補と指定できるチーム。乱数は関数として注入します。 |
| `start` / `stop` / `advance` / `update_league_auto_progress` | `godot/scripts/app/league_progress/league_auto_progress.gd` | 画面に依存しない状態の管理。1回の更新で1段階だけ進めます。 |
| `_begin_league_auto_matchday` / 年末の処理 | `LeagueProgressSession.auto_begin` / `start_next_season` | 日付の進行・記録・保存は、手動と同じ規則を使います。 |
| `_draw_league_auto_config` | 同 `league_auto_dialog.gd` | 設定欄。 |

```mermaid
flowchart TD
    A[開始] --> B{未消化の試合がある}
    B -- はい --> C[その試合を観戦か計算]
    B -- いいえ --> D{次の試合日がある}
    D -- はい --> E[その日へ進めて観戦か計算]
    D -- いいえ --> F[年末にして翌年へ]
    F --> B
    C --> G{消化できたか}
    E --> G
    G -- はい --> B
    G -- いいえ --> H[理由を出して停止]
```

### 操作

- 「オート進行…」は計算していない時に押せます。設定欄の間は通常の表示を隠すので、Tabは設定欄の中だけを回ります。キャンセルしても選んだ値は残ります。
- オート中は同じボタンが「オート進行を停止」になり、計算中も押せます。日付の進行、残りの計算、観戦、予約、大会の切替、途中保存、戻るは無効です。
- 観戦中は、Escで開く設定画面の「オート進行を停止」で止めます。
- 観戦した試合は指定の速さで再生します。試合終了の表示を1.5秒見せた後、進行画面へ戻って記録し、同じ日の残りを計算して次へ進みます。

### 停止の条件

| 状況 | 動き |
|---|---|
| 停止の操作 | 「オート進行を停止しました（進行中の試合は最後まで処理します）」。計算は続け、記録します。 |
| 「中止」 | 計算を中止し、オートも止めます。 |
| 計算の失敗・チームが欠けた試合 | 他の試合を反映し、残りを未消化にして理由を出します。同じ日は繰り返しません。 |
| 保存の失敗 | すぐ止めて理由を出します。結果はメモリに残るので「途中保存」で再試行できます。 |
| 観戦を途中でやめる・開始できない | 記録せず止めます。 |
| 試合の進行が拒否された | 止めて、理由を観戦画面に残します。 |
| 翌年へ進めない・翌年にも試合が無い | Pythonと同じ文言で止めます。 |
| セーブ選択やメニューへ移る・閉じる | 止めます。閉じる時に試合終了していれば、従来どおり1回だけ記録します。 |

### Python参照との意図した違い

- 観戦の候補と条件はPythonと同じですが、乱数が違うため、選ばれる試合は一致しません。
- 消化済みの判定は、Pythonは真と扱える値すべて、Godotは真偽値の `true` だけです。読込時の形では真偽値です。
- 現在日より前に残った未消化の試合も、先に観戦の候補にして消化します。観戦の後に計算するのは現在日の試合だけで、過去の日の残りは次の段階で改めて観戦か計算をし、残りが無くなるまで日付を進めません。Pythonは当日の試合だけを扱い、古い試合は残したまま進みます。
- Pythonは観戦中に同じ日の他の試合を並行して計算します。Godotは観戦の後に計算します。
- 観戦の結果は、1.5秒見せた後に進行画面へ戻る時に記録します。Pythonは試合終了で記録して残りを待ち、その後1.5秒で戻ります。
- チームが欠けた試合は、手動の進行では0-0にしますが（第七段）、オート中はPythonの一括計算と同じく未消化で残して止めます。欠けた試合は観戦の候補にしません（Pythonは開始できないまま選び直します）。
- 指定チームは前後ボタンではなく一覧から選びます。

### 検証（第十段）

- 参照: `scripts/tools/godot_league_auto_fixture.py` が、Pythonの選択と指定チームの実コードから参照値を作ります。`tests/test_godot_league_auto.py` が決定性と各分岐を確かめます（fixtureモジュールは文・分岐とも100%）。
- `godot/tests/league_auto_tests.gd` が、参照の照合、設定欄のキーボード操作と配置、停止・中止・失敗・保存の失敗・チーム欠け・年度の切替、3つの観戦の方法、途中の離脱・終了を一時フォルダで確かめます。実行はgodot_runnerの `run_league_auto_checks` です。
- 通しは4チーム1リーグと杯を、観戦なしと短い偽の計算（2-1）で1年以上動かし、レギュラー12試合が順位表の試合数の合計（24）の半分と一致することを確かめます。
- 同じ試験で、現在日以前に2試合が残った場面（停止も同じ試合の繰り返しも無いこと）と、計算中・観戦中のメニューへの移動も確かめます。
- 実際の試合計算の通し（4チーム1リーグ、2026-12-28に手元で実施、常設の試験ではありません）は、観戦なしと観戦あり（速さ×5、刻みをまとめて進行）のそれぞれで2試合日・4試合を記録し、順位表の試合数（合計8、4試合分）と一致しました。所要は487秒と477秒です。
- 実時間で再生する観戦と、実機の読み上げは検査していません。

## 未移植（後続の段）

- 並列処理・独立時計・進捗キュー・CPU制限・telemetry（#137）
- 通常の入口の切替え
