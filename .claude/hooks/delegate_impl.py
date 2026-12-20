"""PreToolUse フック: 実装はサブエージェントに任せる方針を強制する。
  1) 主担当(agent_id なし)がソースコードを Edit / Write / NotebookEdit するのを拒否する
  2) Agent / Task の呼び出しで、使うモデルが決まらないものを拒否する
  3) Agent / Task の呼び出しで、モデル別の割合上限(haiku 70% / sonnet 25% / opus 5%)を超えるものを拒否する（haiku は拒否しない）
拒否は permissionDecision "deny" の JSON を返す。通す時と例外・不正な入力は、何も出力せず終了コード0。
"""

import json
import os
import re
import sys
import tempfile

EDIT_TOOLS = ("Edit", "Write", "NotebookEdit")
AGENT_TOOLS = ("Agent", "Task")
# モデル別の割合上限(プロジェクト全体の累計に対する、呼び出し後の割合。目安)
BUDGET_SHARES = {"haiku": 0.70, "sonnet": 0.25, "opus": 0.05}
# 累計ファイルが無い時の初期値(これまでの実使用回数)
BUDGET_BASE = {"haiku": 8, "sonnet": 20, "opus": 2}
# 累計を保存するファイル。環境変数では変えられない（迂回防止）
BUDGET_FILE = os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "user_data", "agent_budget.json"
)
SOURCE_EXTENSIONS = tuple(
    ".py .gd .js .jsx .ts .tsx .mjs .cjs .cs .cpp .cc .c .h .hpp .rs .go .java .kt .swift .rb .php "
    ".lua .sh .ps1 .psm1 .bat .cmd .html .css .scss .vue .svelte .sql .shader .glsl .gdshader .ipynb".split()
)
# model の指定が必須になる汎用の型(None は subagent_type の省略)
GENERIC_TYPES = (None, "", "general-purpose", "claude")
# 端末固有の作業用フォルダは配布版では持たない
SCRATCH_DIR = None

EDIT_REASON = (
    "[delegate_impl] 主担当はソースコードを直接編集できません。"
    'Agent ツールで subagent_type="implementer"(haiku、基本)、難しい実装は "implementer-sonnet"、'
    '設計をまたぐ難所は "implementer-opus" に、対象ファイル・変更内容・検証コマンドを渡して書かせてください。'
    "Bash などで回り込んで書かないでください。"
    '呼び出し例: Agent(subagent_type="implementer", description="…", prompt="対象ファイル: … / 変更内容: … / 検証コマンド: …")'
)
BUDGET_READ_REASON = "[delegate_impl] 累計ファイルが読めません。user_data/agent_budget.json を確認してください。"
AGENT_REASON = (
    "[delegate_impl] サブエージェントのモデルが指定されていません。model を指定して呼び直してください。"
    '基本は "haiku"、高度な作業は "sonnet" か "opus" です。'
    '呼び出し例: Agent(subagent_type="general-purpose", model="haiku", …)'
)


# {
#   "責務": {"normalize": "パスを比較できる形にそろえる"},
#   "処理": ["相対パスを基準フォルダに結合する", "区切り文字と .. を整理する", "実体パスに直し、大文字小文字をそろえる"],
#   "引数": {"path": "対象のパス", "cwd": "相対パスの基準フォルダ"},
#   "戻り値": {"normalized": "正規化した絶対パス"}
# }
def normalize(path, cwd=""):
    joined = path if os.path.isabs(path) else os.path.join(cwd, path)
    return os.path.normcase(os.path.realpath(os.path.normpath(joined)))


# {
#   "責務": {"relative_inside": "パスがフォルダの下にある場合に、そこからの相対部分を返す"},
#   "処理": ["基準フォルダを正規化する", "前方一致を区切り文字込みで判定する"],
#   "引数": {"target": "正規化済みの対象パス", "base": "基準フォルダ"},
#   "戻り値": {"relative": "フォルダの下なら相対パス、違えば None"}
# }
def relative_inside(target, base):
    prefix = normalize(base).rstrip(os.sep) + os.sep
    return target[len(prefix) :] if target.startswith(prefix) else None


# {
#   "責務": {"home_dir": "利用者のホームフォルダを返す"},
#   "処理": ["USERPROFILE を優先し、無ければ ~ を展開する"],
#   "引数": {},
#   "戻り値": {"home": "ホームフォルダのパス"}
# }
def home_dir():
    return os.environ.get("USERPROFILE") or os.path.expanduser("~")


# {
#   "責務": {"is_exempt": "主担当でも編集してよい場所かを判定する"},
#   "処理": ["プロジェクト外の一時フォルダの下なら許可する", "ホームの .claude の下なら許可する", ".claude/worktrees の下は許可しない"],
#   "引数": {"target": "正規化済みの対象パス"},
#   "戻り値": {"exempt": "許可する場所なら True"}
# }
def is_exempt(target):
    scratch = [SCRATCH_DIR, os.environ.get("TEMP"), os.environ.get("TMP")]
    # Linux は TEMP/TMP が無いことが多いため、TMPDIR と標準の一時フォルダも除外する
    scratch += [os.environ.get("TMPDIR"), tempfile.gettempdir()]
    local = os.environ.get("LOCALAPPDATA")
    if local:
        scratch.append(os.path.join(local, "Temp"))
    # プロジェクト自体が一時フォルダの下にある場合は、その中を一時ファイル扱いにしない
    project = os.environ.get("CLAUDE_PROJECT_DIR")
    in_project = bool(project) and relative_inside(target, project) is not None
    if not in_project and any(base and relative_inside(target, base) is not None for base in scratch):
        return True

    relative = relative_inside(target, os.path.join(home_dir(), ".claude"))
    if relative is None:
        return False
    # worktree の中身はプロジェクトのソースなので、設定フォルダ扱いにしない
    parts = relative.split(os.sep)
    in_worktree = parts[0] == "worktrees" or any(pair == (".claude", "worktrees") for pair in zip(parts, parts[1:]))
    return not in_worktree


# {
#   "責務": {"check_edit": "規則1(主担当のソースコード編集)を判定する"},
#   "処理": ["サブエージェントの呼び出しは通す", "対象パスの拡張子を確かめる", "除外する場所でなければ拒否する"],
#   "引数": {"data": "フックの入力全体", "tool_input": "ツールの入力"},
#   "戻り値": {"reason": "拒否する場合は理由、通す場合は None"}
# }
def check_edit(data, tool_input):
    if data.get("agent_id"):
        return None
    path = tool_input.get("file_path") or tool_input.get("notebook_path")
    if not path:
        return None
    target = normalize(path, data.get("cwd") or "")
    # Windows は末尾の空白とピリオドを無視して保存するため、取り除いて判定する
    if not target.rstrip(" .").lower().endswith(SOURCE_EXTENSIONS):
        return None
    return None if is_exempt(target) else EDIT_REASON


# {
#   "責務": {"read_frontmatter": "エージェント定義の frontmatter を読む"},
#   "処理": ["先頭の --- から次の --- までを取り出す", "字下げのない key: value を辞書にする"],
#   "引数": {"path": "定義ファイルのパス"},
#   "戻り値": {"fields": "frontmatter の項目。無ければ空の辞書"}
# }
def read_frontmatter(path):
    with open(path, encoding="utf-8-sig", errors="replace") as handle:
        lines = handle.read().splitlines()
    fields = {}
    if not lines or lines[0].strip() != "---":
        return fields
    for line in lines[1:]:
        if line.strip() == "---":
            break
        match = re.match(r"([A-Za-z][\w-]*)\s*:(.*)$", line)
        if match:
            fields[match.group(1)] = match.group(2).strip().strip("\"'").strip()
    return fields


# {
#   "責務": {"find_definition": "指定した型のエージェント定義を探す"},
#   "処理": ["プロジェクト、利用者の順に agents フォルダを調べる", "frontmatter の name の一致を優先し、次にファイル名の一致を使う"],
#   "引数": {"name": "subagent_type の値", "cwd": "プロジェクトのフォルダ"},
#   "戻り値": {"fields": "見つかった定義の frontmatter。無ければ None"}
# }
def find_definition(name, cwd):
    roots = ([cwd] if cwd else []) + [home_dir()]
    for root in roots:
        folder = os.path.join(root, ".claude", "agents")
        if not os.path.isdir(folder):
            continue
        by_file = None
        for entry in sorted(os.listdir(folder)):
            if not entry.lower().endswith(".md"):
                continue
            fields = read_frontmatter(os.path.join(folder, entry))
            if fields.get("name") == name:
                return fields
            if entry[:-3].lower() == name.lower():
                by_file = fields
        if by_file is not None:
            return by_file
    return None


# {
#   "責務": {"check_agent": "規則2(サブエージェントのモデル指定)を判定する"},
#   "処理": ["model 指定、fork、プラグインの型は通す", "汎用の型は拒否する", "定義ファイルがあって model が無ければ拒否する"],
#   "引数": {"data": "フックの入力全体", "tool_input": "ツールの入力"},
#   "戻り値": {"reason": "拒否する場合は理由、通す場合は None"}
# }
def check_agent(data, tool_input):
    if tool_input.get("model"):
        return None
    name = tool_input.get("subagent_type")
    if name in GENERIC_TYPES:
        return AGENT_REASON
    if name == "fork" or ":" in name:
        return None
    fields = find_definition(name, data.get("cwd") or "")
    # 定義ファイルが無い型は組み込みとみなして通す
    if fields is None or fields.get("model"):
        return None
    return AGENT_REASON


# {
#   "責務": {"budget_model": "呼び出しを数えるモデル名を決める"},
#   "処理": ["implementer-sonnet は sonnet、implementer-opus は opus とする", "implementer で model が未指定なら haiku とする（既定が haiku のため）", "それ以外は model の文字列に含まれるモデル名を使う", "当てはまらなければ None"],
#   "引数": {"subagent_type": "サブエージェントの型", "model": "呼び出しで指定されたモデル"},
#   "戻り値": {"name": "haiku / sonnet / opus のいずれか。数えない場合は None"}
# }
def budget_model(subagent_type, model):
    if subagent_type == "implementer-sonnet":
        return "sonnet"
    if subagent_type == "implementer-opus":
        return "opus"
    text = str(model or "").lower()
    # 明示された model が無い implementer は既定の haiku として数える
    if subagent_type == "implementer" and not text:
        return "haiku"
    for name in BUDGET_SHARES:
        if name in text:
            return name
    return None


# {
#   "責務": {"load_budget": "モデル別の累計を読む"},
#   "処理": ["ファイルが無ければ基準値を返す", "JSON の辞書として読む", "足りないモデルは基準値で補う"],
#   "引数": {"path": "累計ファイルのパス"},
#   "戻り値": {"counts": "モデル名から累計回数への辞書"},
#   "エラー": "読めない・JSON として不正な場合は例外を送出する(呼び出し側で通す)"
# }
def load_budget(path):
    if not os.path.exists(path):
        return dict(BUDGET_BASE)
    with open(path, encoding="utf-8") as handle:
        stored = json.load(handle)
    if not isinstance(stored, dict):
        raise ValueError("累計ファイルの形式が不正です")
    counts = dict(BUDGET_BASE)
    for name in BUDGET_SHARES:
        if name in stored:
            counts[name] = int(stored[name])
    return counts


# {
#   "責務": {"save_budget": "モデル別の累計を原子的に保存する"},
#   "処理": ["保存先のフォルダを作る", "同じフォルダに一時ファイルを書いて fsync する", "os.replace で置き換える"],
#   "引数": {"path": "累計ファイルのパス", "counts": "モデル名から累計回数への辞書"},
#   "戻り値": {},
#   "副作用": {"file": "累計ファイルを置き換える"},
#   "エラー": "書けない場合は例外を送出する(一時ファイルは削除する)"
# }
def save_budget(path, counts):
    folder = os.path.dirname(path)
    os.makedirs(folder, exist_ok=True)
    fd, temp_path = tempfile.mkstemp(dir=folder, prefix=".agent_budget-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(counts, handle, ensure_ascii=False, indent=2)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp_path, path)
    except Exception:
        if os.path.exists(temp_path):
            os.remove(temp_path)
        raise


# {
#   "責務": {"check_budget": "規則3(モデル別の割合上限)を判定し、通す場合は累計を1増やす"},
#   "処理": ["数えないモデルは通す", "累計を読む（存在しない時は基準値）", "累計が読めなければ拒否する", "呼び出し後の割合 (used+1)/(total+1) を求める", "haiku は割合を超えても通す", "sonnet・opus は割合が上限を超えれば拒否する", "通す場合は累計を1増やして保存する", "保存に失敗したら通す"],
#   "引数": {"tool_input": "ツールの入力"},
#   "戻り値": {"reason": "拒否する場合は理由、通す場合は None"}
# }
def check_budget(tool_input):
    model = budget_model(tool_input.get("subagent_type"), tool_input.get("model"))
    if model is None:
        return None
    try:
        counts = load_budget(BUDGET_FILE)
    except (OSError, ValueError, TypeError):
        # 壊れた・読めない累計では上限を確かめられないため通さない
        return BUDGET_READ_REASON
    try:
        used = counts[model]
        # 合計は全モデルの累計。呼び出しを通した後の割合で判定する
        total = sum(counts[name] for name in BUDGET_SHARES)
        share = (used + 1) / (total + 1)
        target = BUDGET_SHARES[model]
        # haiku は既定の安いモデルのため、割合の超過があっても拒否しない
        if model != "haiku" and share > target:
            return (
                f"[delegate_impl] 割合超過: {model} の呼び出しを通すと割合が {share:.0%} になり、目安 {target:.0%} を超えます。"
                "haiku で実施してください（基本は haiku）。"
            )
        counts[model] = used + 1
        save_budget(BUDGET_FILE, counts)
    except Exception:
        # 累計の保存に失敗しても作業を止めない
        return None
    return None


# {
#   "責務": {"main": "フックの入力を読み、拒否する場合だけ JSON を出力する"},
#   "処理": ["利用者の逃げ道の環境変数を確認する", "利用者側に同じフックがあれば任せる", "stdin を UTF-8 の JSON として読む", "ツールに応じた規則で判定する", "拒否の理由があれば出力する"],
#   "引数": {},
#   "戻り値": [],
#   "副作用": {"stdout": "拒否する場合に permissionDecision の JSON を書く"}
# }
def main():
    if os.environ.get("CLAUDE_ALLOW_DIRECT_IMPL") == "1":
        return
    # 利用者の端末に同じフックがある場合はそちらに任せる（端末固有の除外を保ち、二重に拒否しない）
    user_hook = os.path.join(home_dir(), ".claude", "hooks", "delegate_impl.py")
    if os.path.isfile(user_hook) and not os.path.samefile(user_hook, __file__):
        return
    data = json.loads(sys.stdin.buffer.read().decode("utf-8-sig", "replace"))
    tool = data.get("tool_name")
    tool_input = data.get("tool_input")
    if not isinstance(tool_input, dict):
        return

    reason = None
    if tool in EDIT_TOOLS:
        reason = check_edit(data, tool_input)
    elif tool in AGENT_TOOLS:
        reason = check_agent(data, tool_input) or check_budget(tool_input)

    if reason:
        output = {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": reason,
            }
        }
        sys.stdout.write(json.dumps(output, ensure_ascii=True))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        # フック自体の不具合で作業を止めない
        pass
