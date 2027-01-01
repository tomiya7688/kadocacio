# Godot配布（#143 前半）

## 要約

- 目的: Godot版（型付きGDScript、Godot 4.7.2）を、Windows向けの単体の配布物（`Kadocacio.exe` と同梱データ）として書き出し、CIで実際のEXEを自己検査できるようにします。
- 範囲: 保存先の決め方、旧データの扱い、書き出しの道具、EXEの自己検査、CI（`godot-distribution.yml`）です。通常の入口（`run_game.bat`）はまだPython版のままで、切替は行いません。
- 書き出し: `python -m scripts.tools.godot_distribution build --target windows` で、テンプレートの取得（SHA-512を固定値と照合）・書き出し・同梱データの配置・検査・zip作成を行い、出力は `dist/` に入ります（git無視）。
- 保存先: 配布版はEXEの隣の `user_data/` を使います。EXEの隣に書けない場所（Program Files など）では、ユーザーフォルダの `user_data/` へ退避し、設定画面に場所を示します。環境変数 `KADOCALCIO_DATA_ROOT` を指定すると、その下を使います。
- 自己検査: `-- --kadocalcio-smoke` で起動した時だけ、チームの読込・試合の刻み・チームの保存と再読込・リーグの作成と再開・ユニフォームの書出し・各画面の表示を行い、結果を `user_data/logs/distribution_smoke.json` に書いて終了コードで返します。通常の起動には影響しません。
- 書けない場所の検査: `-- --kadocalcio-smoke --kadocalcio-smoke-unwritable` で、EXEの隣に書けない扱いで起動します（検査専用の指定で、自己検査の指定と一緒の時だけ効きます）。利用者データはユーザーフォルダへ行き（Linuxの `smoke` は `XDG_DATA_HOME` を一時フォルダへ向けます）、EXEの隣に何も作られず、チーム・リーグ・ユニフォームの保存の検査が通ることを確かめます。検査で作ったものは消し、利用者の本当のユーザーフォルダには残しません。Windowsの `smoke` は、利用者データの場所を一時フォルダへ分けられないため、この検査を SKIP と表示し、CI（`godot-distribution.yml`）のWindows手順で行います。
- 状態: ローカルのLinux環境では書き出しと自己検査を確かめる予定です（下の「確認状況」を参照）。Windows EXEの実行は、この環境では確かめられず、CIで確かめます。

## 対象と範囲

| 項目 | 内容 |
| --- | --- |
| 版 | `doc/versions.md` の最新の版（0.7.147）。zipの名前とEXEの版情報に使います |
| Godot | `godot/engine_version.txt` の 4.7.2（固定） |
| 書き出しの設定 | `godot/export_presets.cfg`（`Windows Desktop`、CI試験用の `Linux (CI smoke)`） |
| 作者表記 | Tomiya（EXEの会社名・著作権の表記） |
| 署名・アイコン | 既存の素材が無いため未設定です |

## テンプレートの取得

- 配布元は公式のGitHubリリース（HTTPS）で、`Godot_v4.7.2-stable_export_templates.tpz` を取得します。
- tpzのSHA-512は公式の `SHA512-SUMS.txt` の値を `scripts/tools/godot_distribution.py` に固定しています。一致しなければ書き出しません。
- tpzから必要なファイル（`version.txt`、`windows_release_x86_64.exe`、`linux_release.x86_64`）だけを取り出し、各ファイルのSHA-256も固定値と照合します。
- Windowsでは利用者のAPPDATAの下（Godotが標準で見る場所）に置きます。Linuxでは取得用のフォルダ（既定は `build/godot-templates/`）の下に置き、`XDG_DATA_HOME` で見せます。

## 書き出し方

1. 編集用のGodot 4.7.2 の実行ファイルを `GODOT_BIN` に指定します（`--engine` でも可）。
2. 手順を確かめるだけなら `python -m scripts.tools.godot_distribution build --dry-run` を実行します（取得も書き出しもしません）。
3. 実行します。

```text
python -m scripts.tools.godot_distribution build --target windows --out dist
python -m scripts.tools.godot_distribution smoke dist/Kadocacio-windows
```

- 出力: `dist/Kadocacio-windows/`（展開後の配布フォルダ）と `dist/Kadocacio-0.7.147-windows.zip`（zipの中は `Kadocacio/` の一つの階層）です。
- 検査で問題が一つでもあれば、zipは作らず終了コード1で止まります。
- `--out`・`--cache`・`smoke` の配布フォルダは、今のフォルダを基準に絶対パスへ直してから使います（Godotは `--path` の下を基準に読むため）。表示と `--help` は、標準出力の文字コードが cp1252 でも日本語で落ちません（Windows の CI も同じです）。

## 配布フォルダの中身

```text
Kadocacio/
├─ Kadocacio.exe      （データを埋め込んだ単体のEXE）
├─ teams/             （同梱のチーム。カルチョビット/ は除外）
├─ assets/            （同梱の素材）
└─ leagues.json       （同梱のリーグのテンプレート）
```

- 利用者のデータ（`user_data/`）は配布物に含めず、初回の保存で作られます。
- 公開してはいけない物は、検査で見つかれば失敗にします。対象は `user_data/`、`league_save/`、`カルチョビット/`、`.godot/`、`.git/`、ログ（`*.log`）、キャッシュ、`.env`、鍵・証明書（`*.key`、`*.pem`、`*.p12`）、`export.cfg`、`export_credentials.cfg`、`*.bak` です。
- `tests/` と `*.md` は書き出し時に除外します（`exclude_filter`）。`*.json` は `include_filter` で含めます。

## 保存先

| 物 | 場所（配布版） |
| --- | --- |
| 表示設定 | `user_data/config/godot_ui_settings.json` |
| チーム | `user_data/teams/`（同梱の `teams/` は読み取り専用） |
| リーグのセーブ | `user_data/saves/`（自動セーブと手動の枠） |
| リーグのテンプレート | `user_data/config/leagues.json` と `user_data/config/league_templates/` |

- 基準の決め方は `godot/scripts/data/distribution_roots.gd`（判定）と `godot/scripts/data/migration_paths.gd`（値の取得）にあります。
- EXEの隣に書けない時は、同梱データは EXE の隣のまま、利用者データだけ `%APPDATA%\Godot\app_userdata\カドカルチョ\user_data\` に置きます（`user://`）。設定画面の案内欄に場所を示します。
- 編集用（Godotエディタでの実行）は今のままで、プロジェクトの親の `user_data/` を使います。

## 旧データの扱い

- リーグのセーブ: Python版のセーブを読んで形式を変える時は、移行の前に `<枠名>.json.v<旧版>.bak` の控えを作ります。控えは同じ版の間は1度だけ作り、既にある控えは上書きしません（`godot/tests/run_league_save_checks.gd` で確かめています）。
- チーム: 起動時の読込は読み取りだけで、ファイルを書き換えません。チームエディタで保存した時は、従来どおり一時ファイルで置き換えます。
- 表示設定: Godot版の独自ファイルだけを読みます。Python版の `performance_settings.json` は読みません。
- 未接続: Python版の単独セーブ（`league_state.json`）を自動セーブへ取り込む `LeagueSaveStore.adopt_legacy_state` は、まだどこからも呼ばれていません。配布版でPython版のセーブを引き継ぐには、取り込みの接続が別途必要です。

## 更新の手順

1. `godot/` の変更と、`doc/versions.md` への版の追記を行います。
2. `godot/export_presets.cfg` の `application/file_version` と `product_version` を新しい版（末尾に `.0`）に合わせます（試験 `test_export_presets_match_the_latest_version_and_author` が不一致を見つけます）。
3. `python -m scripts.tools.godot_distribution build` と `smoke` を実行するか、CI（`godot-distribution.yml`）の結果を確かめます。
4. Godotの版を上げる時は、`engine_version.txt`、テンプレートのSHA-512（`TEMPLATE_SHA512`）、各ファイルのSHA-256（`TEMPLATE_MEMBERS`）、CIの固定のGodot（`godot-distribution.yml` のSHA-256）を同じ作業で更新します。

## 旧版へ戻す方法

- 今回は入口を切り替えていません。`run_game.bat` は従来どおりPython版を起動します。
- Godot版の配布フォルダ（`Kadocacio/`）を削除または別の場所へ移しても、Python版には影響しません。Godot版の利用者データ（`user_data/`）はGodot版のフォルダの下にあり、Python版のデータとは共有しません。
- 戻す時は、Python版の配布フォルダを使います。Godot版で作ったセーブは、Python版からは読めない場合があります。

## 確認状況

- ローカル（Linux）: 公式テンプレートで `build --target linux` を実行し、終了コード0で書き出せました（tpzのSHA-512は公式の値と一致）。日本語と空白を含むフォルダへ展開したEXEを `-- --kadocalcio-smoke` で起動すると、終了コード0・`ok: true`・検査12件で通りました。`KADOCALCIO_DATA_ROOT` を指定した場合も `smoke` で通りました。
- 試験: `godot/tests/distribution_roots_tests.gd`（保存先の判定・書込み確認・チームとリーグの場所・自己検査の指定）を実Godotで確かめ、`scripts/tools/godot_runner.py` の検査に登録しています。
- 道具: `tests/test_godot_distribution.py` で、取得・検証・書き出し・配置・検査・zip・自己検査の全分岐を確かめています（通信とGodotは使いません）。
- 未確認（CIで確かめる予定）: Windows EXEの書き出しと実行、日本語と空白を含むフォルダでのWindows版の起動、Windows版の自己検査。この環境ではWindows EXEを実行できません。
- 未確認（手動）: 手入力とIME、全画面、Program Files への配置と退避の実際の動作。
- 未対応: アイコン・署名（素材が無いため）、Python版セーブの自動取り込み（上の「未接続」）、レア観客の画像（Godot版はまだ読み込んでいません）。
