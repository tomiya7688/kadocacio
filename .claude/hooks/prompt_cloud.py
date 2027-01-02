"""クラウド用UserPromptSubmitフック: 単独の「次」を共通の読み替え指示に展開し、文脈が大きい時は引き継ぎを促す（個人情報・E:依存なし）。"""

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
# 文脈の大きさ(トークン)の上限。これを超えたら引き継ぎを促す。
CONTEXT_LIMIT_TOKENS = 300_000
# 引き継ぎ案内の文。{n} には文脈の大きさを、{limit} には上限をk単位で入れる。
HANDOFF_TEMPLATE = (
    "[引き継ぎ] 1回の応答で約{n}kトークンを読み直しています（上限{limit}k）。"
    "新しい作業を始めず、区切りの良い所で .claude/cloud-rules/HANDOFF.md に従い、"
    "確認なしで新しい会話（題は「リポジトリ名 Cloud 連番」、ローカルは Local）へ引き継いでください。"
)
# 末尾から一度に読む塊の大きさ(バイト)と、読む上限(バイト)。
TAIL_CHUNK_BYTES = 1024 * 1024
TAIL_MAX_BYTES = 8 * 1024 * 1024
# 文脈の大きさを表す usage の欄名。
USAGE_KEYS = ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")


# {"責務":{"main":"毎回の入力に常時ルールを添え、「次」だけの入力には読み替え指示も添え、文脈が上限を超えたら引き継ぎ案内を添える"},
#  "処理":["入力JSONを読む（空・不正なJSONは何も出力せず終了）","promptが「次」類なら NEXT_TEXT と ALWAYS_TEXT を続けて追加文脈に入れる","それ以外の入力は ALWAYS_TEXT だけを追加文脈に入れる","transcript_path から文脈の大きさを求め、上限を超えたら HANDOFF_TEMPLATE を追加文脈の末尾に足す","追加文脈のJSONを出力する"],
#  "引数":[],"戻り値":[],"副作用":{"stdout":"追加文脈のJSON"},"エラー":"文脈の大きさが求められない時は案内を足さず、入力は止めない"}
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
    tokens = context_tokens(data.get("transcript_path"))
    if tokens is not None and tokens > CONTEXT_LIMIT_TOKENS:
        context += HANDOFF_TEMPLATE.format(n=tokens // 1000, limit=CONTEXT_LIMIT_TOKENS // 1000)
    out = {
        "hookSpecificOutput": {
            "hookEventName": "UserPromptSubmit",
            "additionalContext": context,
        }
    }
    # Windowsの標準出力がUTF-8でなくても書けるよう、ASCIIのJSONで出す
    print(json.dumps(out, ensure_ascii=True))


# {"責務":{"main":"会話記録(JSONL)の末尾から、サブエージェント以外の最後の assistant の usage で文脈の大きさを求める"},
#  "処理":["パスが文字列でなければ None を返す","iter_tail_lines で末尾から新しい順に完全な行を受け取る","usage_tokens で各行の文脈の大きさを調べ、最初に得られた値を返す","読み取りで OSError・ValueError・TypeError が起きたら None を返す"],
#  "引数":[{"transcript_path":"会話記録(JSONL)のパス。無い・空・文字列以外は None 扱い"}],
#  "戻り値":[{"文脈の大きさ":"入力・キャッシュ読込・キャッシュ作成のトークン合計。求められない時は None"}],
#  "副作用":{"file":"読み取りのみ"},"エラー":"ファイル無し・壊れた行・欄無しは None（例外は外へ出さない）"}
def context_tokens(transcript_path):
    if not isinstance(transcript_path, str) or not transcript_path:
        return None
    try:
        for line in iter_tail_lines(transcript_path):
            tokens = usage_tokens(line)
            if tokens is not None:
                return tokens
    except (OSError, ValueError, TypeError):
        return None
    return None


# {"責務":{"main":"ファイル末尾から最大 TAIL_MAX_BYTES まで TAIL_CHUNK_BYTES ずつ読み、途中から始まる行を除いた完全な行を新しい順に返す"},
#  "処理":["末尾から塊ごとに読み、塊の中の改行で行を区切る","先頭側に残った途中の断片は次の塊と連結する","読み取り上限に達して先頭が残った場合は、その途中の断片を捨てる","ファイル先頭まで読めた時だけ先頭の断片を行として返す"],
#  "引数":[{"path":"会話記録(JSONL)のパス"}],
#  "戻り値":[{"行":"bytes の行を新しい順に yield する（完全な行だけ）"}],
#  "副作用":{"file":"読み取りのみ、ファイルは閉じる"},"エラー":"OSError はそのまま呼び出し元へ送る","補足":"8MB を越える1行だけの場合は、途中の断片しか無いので1行も返さない"}
def iter_tail_lines(path):
    with open(path, "rb") as handle:
        handle.seek(0, 2)
        pos = handle.tell()
        read_total = 0
        tail = b""
        while pos > 0 and read_total < TAIL_MAX_BYTES:
            size = min(TAIL_CHUNK_BYTES, pos, TAIL_MAX_BYTES - read_total)
            pos -= size
            handle.seek(pos)
            chunk = handle.read(size)
            read_total += size
            pieces = chunk.split(b"\n")
            # 最後の断片は右側の既読部分と連結して完全な行になる
            pieces[-1] += tail
            tail = pieces[0]
            for complete in reversed(pieces[1:]):
                yield complete
        if pos == 0:
            yield tail


# {"責務":{"main":"1行のJSONから、サブエージェント以外の assistant の usage 欄の合計トークンを求める"},
#  "処理":["JSONとして読めない行は None","type が assistant 以外・isSidechain が真の行は None","message.usage の3欄が整数で揃っていない行は None","3欄の合計を返す"],
#  "引数":[{"line":"1行分の bytes"}],
#  "戻り値":[{"合計":"整数。対象外の行は None"}],
#  "副作用":"なし","エラー":"壊れた行は None（例外は外へ出さない）"}
def usage_tokens(line):
    try:
        obj = json.loads(line)
    except ValueError:
        return None
    if not isinstance(obj, dict) or obj.get("type") != "assistant" or obj.get("isSidechain"):
        return None
    message = obj.get("message")
    if not isinstance(message, dict):
        return None
    usage = message.get("usage")
    if not isinstance(usage, dict):
        return None
    total = 0
    for key in USAGE_KEYS:
        value = usage.get(key)
        if isinstance(value, bool) or not isinstance(value, int):
            return None
        total += value
    return total


main()
