# Godotリーグエディタ（#139）

## 要約

- 目的: Python版のリーグ・トーナメント編集（`scripts/league/league_rendering.py` の構成画面と `scripts/app/game_app.py` の `handle_league_action`）を、Godotの画面で行えるようにします。
- 状態: テンプレートの一覧・新規（複製）・改名・削除・保存・読込・切替、リーグの追加・改名・削除・上位リーグ、チームの配置・優先・詳細、トーナメントの追加・改名・削除・参加元・参加方式・前年順位・開始希望日、日程の試合日の変更を移しました。
- テンプレート編集の結果は、操作のたびにテンプレートへ保存します。保存の失敗で残った変更は「未保存」として扱い、閉じる・切替・読込の前に確認します。
- 進行中のセーブは、進行画面の「リーグ戦編集」タブから同じ部品で編集できます。この編集はセーブだけを書き、テンプレートは書きません（Python版との差は既知の差を参照）。
- 最終確認日: 2027-01-01
- 関連文書: [Godot移行](Godot移行.md)、[Godot移行の対応表](../godot/README.md)、[Godotチームエディタ](Godotチームエディタ.md)、[Godotリーグ進行](Godotリーグ進行.md)

## 構成

画面は表示とシグナルの中継だけを行い、状態と操作は画面ノードを持たない `RefCounted` に置きます。編集の計算（重複・開幕後の拒否・日程の作り直し）は既存の `LeagueEditing`、テンプレートの読み書きは既存の `LeagueTemplateFiles` に任せます。

| ファイル（`godot/scripts/app/league_editor/`） | 責務 |
|---|---|
| `league_editor_locations.gd` | 標準テンプレートの読込先（利用者の設定が無ければ同梱）と保存先（常に利用者の設定）、個別テンプレートの場所 |
| `league_editor_focus.gd` | 行を作り直しても、キーボードのフォーカスを同じ操作の部品へ戻す補助（`LeagueEditorFocus`） |
| `league_editor_session.gd` | テンプレートの一覧・開く・保存・複製・改名・削除、未保存の確認、表示中のリーグとトーナメント、チームの絞込、日程の頁、案内文 |
| `league_editor_actions.gd` | リーグ・トーナメント・配置・優先・試合日の操作を `LeagueEditing` へ中継し、案内を出す |
| `league_editor_rows.gd` | チーム配置の行（フォルダ見出しと2人ずつ）と、表示する窓の範囲の計算（表示を作りません） |
| `league_editor_body.gd` | リーグとトーナメントの切替と、4つの表示（リーグ・チーム配置・日程・トーナメント）をまとめる部品。テンプレート編集と進行中の編集の両方で使います |
| `league_editor_view.gd` | 画面の外枠（見出し・メニューへ戻る（1行目の右端）・案内・Esc）。`GodotLeagueEditorView` |
| `league_editor_template_bar.gd` | テンプレートの帯（一覧・保存・読込・名前・複製・改名・削除） |
| `league_editor_league_panel.gd` | リーグの選択・名前欄・追加・改名・削除・上位リーグ・チーム配置と日程の切替 |
| `league_editor_team_panel.gd` | フォルダとチーム名の絞込、999件に対応する縦の一覧（窓の行だけを作る）、詳細 |
| `league_editor_schedule_panel.gd` | 表示中のリーグの通常の試合（8件ずつの頁）と試合日の変更 |
| `league_editor_tournament_panel.gd` | トーナメントの選択・名前・参加方式・前年順位・開始希望日・参加予定の人数、参加元の格子（残りの高さを使います）。トーナメントが無い時は案内を出し、効かないボタンを無効にします |

進行中の編集は `godot/scripts/app/league_progress/league_progress_edit_tab.gd`（`GodotLeagueProgressEditTab`）が開きます。進行画面（`league_progress_view.gd`）はタブを1つ足すだけで、中身は新しいファイルに置きます。タブは `LeagueEditorSession.attach_season` で進行中の状態を編集対象にし、`LeagueEditing` をテンプレートへの保存を止めた形（`persist_template` を偽）で使います。

画面は `godot/scenes/app/league_editor.tscn` から開き、`bootstrap.gd` の `ROUTES["league_editor"]` に接続します。画面の中の行は `LeagueEditorRows.ROW_HEIGHT`（44px）の固定高さで、表示位置から求めた窓の範囲だけを作り直します。

## Python との対応

| Python（`game_app.py` の操作、`league_rendering.py` の表示） | Godot | 状態の関数 |
|---|---|---|
| `template_cycle` / テンプレートの一覧 | テンプレートの一覧（OptionButton） | `select_template` |
| `template_input` と `template_duplicate` | 名前欄と「複製して新規作成」（名前が空なら「○○ のコピー」） | `duplicate_template` |
| `template_rename` | 「名前変更」 | `rename_template` |
| `template_delete`（二度押し） | 「削除」（二度押しで確認） | `delete_template` |
| 操作ごとの自動保存 | 操作の結果を即時保存。失敗時は未保存の印と「保存」 | `save_template` |
| （Python版に無い） | 「読込（保存済みへ戻す）」 | `reload_template` |
| `save_back` | 「メニューへ戻る」（未保存なら二度目で閉じる） | `request_close` |
| `editor_add`（リーグ追加） | 「新規追加」 | `LeagueEditorActions.add_league` |
| `editor_rename` | 「名前変更」 | `rename_league` |
| `editor_delete`（二度押し） | 「削除」→「削除する」（二度押し） | `delete_league` |
| `league_cycle` | リーグの ◀ ▶ と一覧 | `cycle_league` / `select_league` |
| `upper|league|±1` | 上位リーグの ◀ ▶ | `cycle_upper` |
| `editor_mode|teams` / `schedule` | 「チーム配置」「試合日程編集」 | `set_mode` |
| `structure_kind|tournament` | 「トーナメント編集」 | `set_kind` |
| `assign_team|id` | 「追加」「外す」 | `assign_team` |
| `priority_team|id` | 「優先」（参加中で優先でないチームのみ。テンプレートでは出さず、理由の注記を出します） | `priority_team`（テンプレートでは拒否） |
| `team_detail|id` / `team_detail_close` | 「詳細」と「閉じる」、Esc | `open_detail` |
| `team_scroll|±n` | 縦の一覧（スクロールバーと、一覧にフォーカスがある時の ↑↓ PageUp PageDown） | 表示だけ |
| `fixture_day|id|±n` | 試合ごとの -7 -1 +1 +7 | `LeagueEditorActions.shift_fixture` |
| `schedule_page|±1` | 「前へ」「次へ」 | `set_schedule_page` |
| `tournament_add` / `tournament_rename` / `tournament_delete` | 「新規追加」「名前変更」「削除」（二度押し） | `add_tournament` / `rename_tournament` / `delete_tournament` |
| `tournament_cycle` / `tournament_view` | トーナメントの ◀ ▶ と一覧 | `cycle_tournament` / `select_tournament` |
| `tournament_source_toggle|league` | 参加元リーグの切替（複数選択） | `toggle_source` |
| `tournament_source_page` | 参加元の格子のスクロール | 表示だけ |
| `tournament_mode` | 「参加方式」（リーグ全体と前年順位を切替） | `toggle_mode` |
| `tournament_rank|±1` | 前年順位の「−」「＋」（前年順位の時だけ表示） | `shift_rank` |
| `tournament_day|±n` | 開始希望日の -7 -1 +1 +7 | `shift_day` |

Python版の `league_tabs` と `competition_scroll`（リーグの横送りとトーナメント一覧の送り）は、一覧（OptionButton）と格子のスクロールに置き換えました。

## 画面の流れ

1. 開くと標準テンプレートを読み、リーグ編集の「チーム配置」を表示します。テンプレート一覧から別のテンプレートを選ぶと切り替わります（未保存なら二度目の操作で破棄して切り替えます）。標準テンプレートが壊れていても一覧と切替は使えます。編集と保存は止め、理由を案内に出します。壊れたファイルは上書きしません。
2. リーグとトーナメントの切替は上段の「リーグ編集」「トーナメント編集」で行います。リーグの下では「チーム配置」と「試合日程編集」を切り替えます。
3. 「メニューへ戻る」とウィンドウを閉じる操作は、未保存なら一度目に確認を出して止め、二度目で保存せずに閉じます。Escは、開いたチームの詳細があれば詳細だけを閉じます。無ければ設定を開きます（`bootstrap.gd` の `_input` が、今の画面の `close_on_escape` に尋ねてから決めます）。
4. リーグ戦を開始する画面には、編集画面と同じテンプレート欄（◀ ▶、複製作成、名前変更、削除）があり、選んだテンプレートから新規セーブを作ります。既定の選択は、編集画面で最後に開いたテンプレートです。編集中の内容は実行中のセーブとは別です。
5. 進行画面の「リーグ戦編集」では、計算中かオート中は本体を隠して理由を出します（進行の操作ボタンを無効にする条件と同じです）。編集の後はセーブへ書き、順位表と日程を読み直します。書けなかった時は、反映した内容と保存の理由を案内に出します。
6. テンプレートの日程で変えた試合日は確認用です。テンプレートに保存欄が無いため、開き直すと消えます。その旨を日程の画面に明示しています。

## 既知の差

- 「複製して新規作成」は、未保存の変更を含む内容から複製し、複製したテンプレートを開きます（未保存の変更は、元のテンプレートには残りません）。
- 「チーム配置」には、フォルダと名前の絞込を加えました（Python版には無い）。
- 999件の一覧は表示の窓だけを作るため、スクロールの速さは行の数に比例しません。
- 参加元リーグの格子は、残りの高さを使い、リーグが多い時はスクロールします（格子は設定の並びの後ろに置きます）。
- 進行中の編集は、Python版の `_save_definitions` と違い、テンプレートのファイルを書き換えません（進行中のセーブだけを変えます）。これは「編集テンプレートと実行中のセーブを混同しない」ためです。テンプレートの変更は、テンプレート編集の画面でだけ行います。
- 進行中の編集で試合日を変えても、観戦予約は試合IDで保持されるため解除しません。予約の表示は読み直して、変わった日を示します。
- 対戦名とチーム名は、幅いっぱいまで出し、入りきらない時だけ省略記号にします。全文はツールチップで見られます。
- 名前の入力は Godot の LineEdit を使うため、IME の確定は OS の入力に従います。
- 優先リーグはテンプレートに保存されません。テンプレートには優先の欄が無く、Python版でも保存されない（定義の保存で失われる）ためです。テンプレートでは「優先」を出さず、注記で進行中のリーグの「リーグ戦編集」へ案内します。
- テンプレートを編集すると、成功した時点で書き込みます（Python版と同じ）。未保存になるのは書き込みが失敗した時だけで、その時は未保存の印と確認が残ります。
- 進行中の編集（季節編集）の未保存は、保存が失敗した時の印で表します。試合日の変更は照合の文字に入らないためです。
- 標準テンプレートの読込先は、利用者の設定（`user_data/config/leagues.json`）があればそれ、無ければ同梱の `leagues.json` です。保存は常に利用者の設定へ書き、同梱の中身は変えません。

## 試験

- `godot/tests/league_editor_session_tests.gd`: 状態と操作（リーグ・トーナメント・配置・日程・テンプレート）、未保存の二段確認、編集したテンプレートでの新規セーブ、999件の行と窓、進行中の編集（試合日がセーブに残り、テンプレートは変わらず、保存の失敗と開幕後の理由が出る）。一時フォルダだけを読み書きします。
- `godot/tests/league_editor_screen_tests.gd`: 表示の切替、空名の案内、戻るとEscの確認、999件の窓とキー操作、1280x720と800x600での重なりと横のはみ出し、1280x720での一覧の高さ、トーナメントが無い時の案内、テンプレートの日程の注意、進行画面のタブ（オート中は隠す・試合日の保存・テンプレートが変わらない）。
- `godot/tests/run_tests.gd`: 未保存の編集がある時に設定を開いたまま閉じると、設定を閉じて編集画面に残ることを確かめます。実際のEsc入力で、詳細だけを閉じ、次に設定を開いて閉じることを確かめます。
- 保存の失敗後の編集で未保存の印が消えないこと、同梱の `leagues.json` の中身が変わらないこと、二度押しの確認が別の操作で消えること、複製の同名で提案名を使うこと、開けない標準テンプレートで編集が止まること、開始画面が選んだテンプレートから作ること（session試験）。進行画面で保存の失敗後の編集で離脱の確認が消えること、行を作り直した後のフォーカス、優先の注記、「第N節」と前年順位の1行表示（screen試験）。
- `scripts/tools/godot_runner.py` の `run_league_editor_screen_checks` が両方を実行します。`tests/test_godot_runner.py` で実行の順と終了コードを確かめます。
- 既存の `run_league_editor_checks.gd`（Python参照の照合）は変更していません。
