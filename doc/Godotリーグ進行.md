# Godotリーグ進行（#136）

## 要約

- 目的: Python版 `LeagueManager` のリーグ進行を、表示と分けた型付きGDScriptへ段階的に移します。
- 状態: 第一段（日程と順位表の純粋計算）と第二段（トーナメント・入替戦・日付進行・結果記録・年度切替）を移植済みです。セーブの保存・読込・旧形式の移行、リーグ編集、`simulate_fixture` は未移植です。
- 最終確認日: 2026-12-24
- 関連文書: [Godot移行](Godot移行.md)、[Godot移行の対応表](../godot/README.md)、対象Issue [#136](https://github.com/tomiya7688/kadocacio/issues/136)

## 適用範囲

この文書は、Godot側のリーグ進行の演算（Node無し）を扱います。リーグ画面・観戦画面・裏試合の並列処理（#137）・リーグエディタ（#139）は対象外です。通常の入口はPythonのままです。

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
- Pythonの `sorted` は安定ソートです。Godotの `sort_custom` は安定ではないため、元の順番を最後の比較キーにして同じ並びにしています。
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

- PK決着は2種類あります。トーナメントは試合IDのSHA-256の先頭2バイト（big-endian）を2で割った余りで決め、入替戦は先頭1バイトの最下位ビットで決めます。
- `last_results` は `(リーグ, 回戦, ホーム名)` で並べます。Godotの `sort_custom` は安定ではないため、元の順番を最後の比較キーにします。
- 年度履歴へ入れる値は複製します。後から元の状態を変えても履歴は変わりません。
- `fulltime` が厳密に `true` でない結果は無視します。同じ試合への二重の結果は、最初の一件だけを適用します。
- 保存は行いません。変更の有無は `save_requests`（代用品の保存回数）で比べ、実ファイルへは触れません。

## 検証

- 参照データ: `scripts/tools/godot_league_season_fixture.py` が、実際の `LeagueManager` の未束縛メソッドを代用品へ束縛し、24シナリオ・752操作の結果と状態を書き出します。実セーブは読まず、`save()` は代用品の回数に置き換えます。
- 被覆: 不戦勝、複数回戦からの優勝、両側のPK、前年順位（履歴ありとなし）、空き日の前後探索、入替戦の昇格・残留・同点、2チーム未満の下位、観戦の有無、年末の切替、連続する年度、`fulltime` が偽の結果、二重適用を含みます。
- Godot側: `godot/tests/league_season_tests.gd` が2620検査で照合します（失敗0）。PK判定を反転させると15件の失敗になり、元に戻すと0件に戻ることを確認しました。
- 文字列の並び: `string_order_cases` の169組で、Godotの `<` がPythonの比較と一致することを確かめます。ダイジェストは142件で確かめます。

## 検証（第一段）

- 参照データ: `scripts/tools/godot_league_schedule_fixture.py` が、`LeagueManager` を実体化せず必要な属性だけのスタブで未束縛メソッドを呼び、結果を利用者ログ配下の `godot/league_schedule` へ書き出します。
- Godot側: `godot/tests/league_schedule_tests.gd` を `python -m scripts.tools.godot_runner test` の中で実行し、全ケースを照合します。
- Python側: `tests/test_godot_league_schedule.py` が、生成の決定性と実クラスとの一致を検査します。

## 未移植（後続の段）

- `LeagueManager.save()` と、セーブの読込・旧形式の移行（`save_migrations.py`）
- `simulate_fixture`（試合の実行。結果の入力は移植済みの `apply_headless_results` / `record_result` で受けます）
- リーグとトーナメントの編集
