"""全40スキルの効果がGodotの試合処理（skill_rules.gd等の表を除く）に接続されていることを検査する。"""

import re
import unittest
from pathlib import Path

from scripts.match.skill_system import ALL_SKILLS, SKILL_COMMAND

ROOT = Path(__file__).resolve().parents[1]
MATCH_DIR = ROOT / "godot" / "scripts" / "match"
# 表そのもの（名前とコマンドの対応・確率・コスト）は効果ではないため数えません。
TABLE_FILES = {"skill_rules.gd", "command_specs.gd", "stamina_rules.gd"}
# 未接続のスキルを理由つきで列挙します。今は空で、空でなければ検査が失敗します。
KNOWN_UNCONNECTED: dict[str, str] = {}


# {
#   責務: [code_lines: 効果を置くGDScriptのコード行を、コメントを除いて返します]
#   処理: [1: 表のファイルを除外; 2: 各行を#より前で切る; 3: 空行を除く]
#   引数: [path: GDScriptファイル]
#   戻り値: [list[str]: コメントを除いたコード行]
# }
def code_lines(path: Path) -> list[str]:
    lines = []
    for line in path.read_text(encoding="utf-8").splitlines():
        code = line.split("#", 1)[0]
        if code.strip():
            lines.append(code)
    return lines


# {
#   責務: [connected_skills: コードの引用符つき文字列として参照されているスキルを返します]
#   処理: [1: 試合処理のGDScriptを読む; 2: 日本語名かコマンド名を引用符で探す; 3: 一致したスキル名を集める]
#   引数: []
#   戻り値: [set[str]: 参照のあるスキル名]
# }
def connected_skills() -> set[str]:
    texts = []
    for path in sorted(MATCH_DIR.glob("*.gd")):
        if path.name not in TABLE_FILES:
            texts.extend(code_lines(path))
    body = "\n".join(texts)
    found = set()
    for skill in ALL_SKILLS:
        names = [skill, SKILL_COMMAND[skill].name]
        if any(re.search(r'"' + re.escape(name) + r'"', body) for name in names):
            found.add(skill)
    return found


class GodotSkillCoverageTests(unittest.TestCase):
    """スキル効果の接続を、一覧と実コードの両方から照合する。"""

    def test_all_forty_skills_are_listed(self) -> None:
        self.assertEqual(len(ALL_SKILLS), 40)

    def test_unconnected_list_matches_code(self) -> None:
        connected = connected_skills()
        missing = {skill for skill in ALL_SKILLS if skill not in connected}
        listed = set(KNOWN_UNCONNECTED)
        unlisted = sorted(missing - listed)
        already_connected = sorted(listed & connected)
        self.assertEqual(unlisted, [], "一覧に無い未接続のスキル")
        self.assertEqual(already_connected, [], "一覧にあるのに接続済みのスキル（一覧から外す）")
        self.assertEqual(sorted(missing), sorted(listed))


if __name__ == "__main__":
    unittest.main()
