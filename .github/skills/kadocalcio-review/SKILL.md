---
name: kadocalcio-review
description: カドカルチョの変更検証・コードレビュー・PR提出前確認に使う。実base/headのコメント検査とPython/Godotの検証境界を確認する。通常の機能調査だけでは読み込まない。
---

# カドカルチョの検証・レビュー

共有ルールは[AGENTS.md](../../../AGENTS.md)、開始・引継ぎは[作業手順](../../../doc/エージェント作業手順.md)です。依頼の範囲内で検証し、必須チェックが成功し有効な指摘への対応が済んだPRはマージし、削除・強制pushは確認してください。

## 判定前に確認するもの

- [コーディング規約](../../../doc/コーディング規約.md)のR01〜R20と[コメント規約](../../../doc/コメント規約.md)を実装へ照合してください。宣言コメントの説明と通常コメントの処理区切りも確認してください。
- 対象PRの最新base/head、未解決指摘とclosed・Draft状態を確認してください。別headの成功、取消・未実行を今回の成功に置き換えないでください。
- [実装索引](../../../AI_CONTEXT.md)の対象行から関連テストを先に実行し、完了前に全Pythonテストを実行してください。Godot・実画面・性能の検証は影響に応じて追加してください。

## Python・資料の検証

GitルートのPowerShellで実行してください。以下の環境変数は検証用です。

```powershell
$env:SDL_VIDEODRIVER='dummy'
$env:SDL_AUDIODRIVER='dummy'
$env:KADOKA_DISABLE_GPU='1'
.venv/Scripts/python.exe -m unittest discover -s tests -v
.venv/Scripts/python.exe -m compileall -q main.py scripts tests
.venv/Scripts/python.exe -m scripts.tools.context_docs --check
.venv/Scripts/python.exe -m scripts.tools.static_analysis.run_all --report-dir user_data/logs/review
```

資料の入口・リンク・サイズは `python -m unittest discover -s tests -p test_agent_context_guides.py -v`、共有Skillの構造は利用環境のSkill検証ツールで確認してください。生成されたCONTEXTを直す場合は `python -m scripts.tools.context_docs` を実行してください。

宣言コメントは、実際のrevisionを変数へ設定してから検査してください。

```powershell
.venv/Scripts/python.exe -m scripts.tools.static_analysis.json_like_comments --base $baseRevision --head $headRevision --output user_data/logs/review/comments.json
```

この検査は構造の最低確認であり、文章・設計・安全性を合格認定しません。コメントのみの変更も、Pythonは `ast.dump(ast.parse(source), include_attributes=False)`、GDScriptは既存の `scripts.tools.static_analysis.json_like_comments.gdscript_code` で新旧を比較してください。文字列内のハッシュを単純なコメント除去で壊さないでください。

## Godot・互換性・性能に触れる時だけ

- [Godot入口](../../../godot/README.md)に従い固定版エンジンで `run_godot.bat test` と、画面変更時は `run_godot.bat ui-test` を実行してください。模擬プロセスの単体試験と実エンジンの結果を区別してください。
- 能力換算変更は `python -m scripts.tools.migrate_stat_scale --dry-run`、評価ツール変更は `python -m scripts.tools.ai_evaluator --help` と対象試験で確認してください。
- 高速化は同seed・固定ステップ・同条件で実測し、観測差分と性能値を残してください。90試合同時実測前にネイティブ化やGPU化の効果を保証しないでください。

## 結果の残し方

違反は差し戻し、必要な証拠がなければ保留にしてください。`VERIFIED / UNVERIFIED / BLOCKED / NOT_APPLICABLE` を区別し、headlessや起動smokeを実操作E2E、部分照合を全試合互換と呼ばないでください。提出headの適用CIを確認し、証拠のパス・終了コード・未検証事項をTask Capsuleへ短く記録してください。
