# Godotリーグ進行（#136）

## 要約

- 目的: Python版 `LeagueManager` のリーグ進行を、表示と分けた型付きGDScriptへ段階的に移します。
- 状態: 第一段（日程と順位表の純粋計算）を移植済みです。トーナメント・入替戦の実施・日付進行・セーブ互換・年度履歴は未移植です。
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

## 検証

- 参照データ: `scripts/tools/godot_league_schedule_fixture.py` が、`LeagueManager` を実体化せず必要な属性だけのスタブで未束縛メソッドを呼び、結果を利用者ログ配下の `godot/league_schedule` へ書き出します。
- Godot側: `godot/tests/league_schedule_tests.gd` を `python -m scripts.tools.godot_runner test` の中で実行し、全ケースを照合します。
- Python側: `tests/test_godot_league_schedule.py` が、生成の決定性と実クラスとの一致を検査します。

## 未移植（後続の段）

- トーナメントの組合せと進行（`_make_tournament_round` / `_advance_tournament_if_ready`）
- 入替戦の作成と結果処理（`ensure_promotion_playoffs` / `_resolve_promotion_playoff`）
- 日付進行・試合の実行と結果記録（`advance_day` / `record_result` / `apply_headless_results`）
- セーブの保存・読込・旧形式の移行（`save_migrations.py`）と年度履歴
