"""クラウド用UserPromptSubmitフック: 単独の「次」を共通の読み替え指示に展開する（個人情報・E:依存なし）。"""

import json
import sys

NEXT_WORDS = {"次", "つぎ", "次へ", "next", "n"}
NEXT_TEXT = (
    "[自動読み替え] ユーザーの「次」は次の指示を意味する: 現在の目標・Issue・設計書に沿って、設計または実装を"
    "区切りのよい所(関連テスト通過・設計書更新済み・コミット可能な単位)まで確認なしで一気に進める。"
    "コミット・push・PR作成は依頼がある場合だけ行う。迷う時は進める。完了後は結果と次の候補を1回だけ短く報告する。"
    "破壊的操作・課金・秘密・必須レビュー/CIの迂回は従来どおり確認する。"
)
ALWAYS_TEXT = (
    "[常時ルール] 応答・報告・PR/Issue本文・コミットの説明は日本語で書く（コード・固有名詞は原文のまま）。"
    "互いに依存しない作業は同時に起動する（1回の応答に複数の Agent 呼び出しをまとめ、バックグラウンドの検証と別の作業を並べる）。"
    "待つだけの逐次実行をしない。"
)


# {"責務":{"main":"毎回の入力に常時ルールを添え、「次」だけの入力には読み替え指示も添える"},
#  "処理":["入力JSONを読む（空・不正なJSONは何も出力せず終了）","promptが「次」類なら NEXT_TEXT と ALWAYS_TEXT を続けて追加文脈に入れる","それ以外の入力は ALWAYS_TEXT だけを追加文脈に入れる","追加文脈のJSONを出力する"],
#  "引数":[],"戻り値":[],"副作用":{"stdout":"追加文脈のJSON"}}
def main():
    try:
        data = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace"))
    except ValueError:
        return
    if not isinstance(data, dict):
        return
    if str(data.get("prompt", "")).strip().lower() in NEXT_WORDS:
        context = NEXT_TEXT + ALWAYS_TEXT
    else:
        context = ALWAYS_TEXT
    out = {
        "hookSpecificOutput": {
            "hookEventName": "UserPromptSubmit",
            "additionalContext": context,
        }
    }
    print(json.dumps(out, ensure_ascii=False))


main()
