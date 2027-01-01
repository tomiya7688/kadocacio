"""Godot参照fixture生成器が、Python実装から参照値を実際に生成できることを検査する。"""

import copy
import json
import tempfile
import unittest
from pathlib import Path

# 生成器ごとに一度だけ作ったfixtureの内容と、その生成中の実発動回数（同じ実行の中で使い回す）。
_GENERATED: dict[str, tuple[dict, dict[str, int]]] = {}


# {
#   責務: [generated_fixture: 生成器を一度だけ実行し、fixtureの内容と実発動回数を返します]
#   処理: [1: 生成器の識別名で既存の結果を探す; 2: 無ければ生成中だけPlayer.activate_skillの真の戻り値を数えて一時場所へ書き、読み直す; 3: 内容は複製して返す]
#   引数: [writer: fixture生成器（一時フォルダを受け取る）]
#   戻り値: [tuple[dict, dict[str, int]]: fixtureの内容と、スキル名から実発動回数（複製）]
#   副作用: [初回だけPlayer.activate_skillを一時的に包み、終わると元に戻します]
# }
def generated_fixture(writer) -> tuple[dict, dict[str, int]]:
    from scripts.match.player import Player

    key = f"{writer.__module__}.{writer.__name__}"
    if key not in _GENERATED:
        counts: dict[str, int] = {}
        original = Player.activate_skill

        def counting(self, skill: str, duration: float | None = None) -> bool:
            result = original(self, skill, duration)
            if result:
                counts[skill] = counts.get(skill, 0) + 1
            return result

        Player.activate_skill = counting
        try:
            with tempfile.TemporaryDirectory() as directory:
                result = writer(Path(directory))
                path = result[0] if isinstance(result, tuple) else result
                document = json.loads(Path(path).read_text(encoding="utf-8"))
        finally:
            Player.activate_skill = original
        _GENERATED[key] = (document, counts)
    document, counts = _GENERATED[key]
    return copy.deepcopy(document), dict(counts)


class GodotFixtureGeneratorTests(unittest.TestCase):
    """各fixture生成器を実行し、ケースと期待値の形を確認する。"""

    def check(self, writer, section: str) -> list:
        """fixtureを一時場所へ書き出し（同じ実行では一度だけ）、指定区画のケース一覧を返す。"""
        document, _ = generated_fixture(writer)
        if section not in document:
            return [document]
        return document[section]["cases"] if isinstance(document[section], dict) and "cases" in document[section] else document[section]

    def test_release_fixture(self) -> None:
        from scripts.tools.godot_release_fixture import write_release_fixture
        cases = self.check(write_release_fixture, "release")
        self.assertEqual({"pass", "shot", "clear"}, {case["kind"] for case in cases})
        self.assertTrue(all("expected" in case for case in cases))

    def test_pass_decision_fixture(self) -> None:
        from scripts.tools.godot_pass_decision_fixture import write_pass_decision_fixture
        cases = self.check(write_pass_decision_fixture, "pass_decision")
        self.assertGreaterEqual(len({case["kind"] for case in cases}), 10)
        self.assertTrue(all("expected" in case for case in cases))

    def test_skill_fixture(self) -> None:
        from scripts.tools.godot_skill_fixture import write_skill_fixture
        cases = self.check(write_skill_fixture, "skill")
        self.assertEqual({"activate", "tick"}, {case["kind"] for case in cases})
        self.assertTrue(any(case["expected"].get("result") for case in cases if case["kind"] == "activate"))

    def test_skill_fixture_covers_refusal_reasons_probability_and_aliases(self) -> None:
        from scripts.match.skill_system import ALL_SKILLS, LEGACY_SKILL_ALIASES
        from scripts.tools.godot_skill_fixture import write_skill_fixture
        with tempfile.TemporaryDirectory() as directory:
            path, _ = write_skill_fixture(Path(directory))
            section = json.loads(Path(path).read_text(encoding="utf-8"))["skill"]
        reasons = {"未保有", "クールダウン中", "連続発動の検討間隔", "実行中", "スタミナ不足", "判定失敗", "GK専用スキルの非GK"}
        self.assertEqual(reasons, set(section["refusal_counts"]))
        self.assertTrue(all(count >= 1 for count in section["refusal_counts"].values()))
        refused = [case for case in section["cases"] if "reason" in case]
        self.assertEqual(sum(section["refusal_counts"].values()), len(refused))
        self.assertTrue(all(case["expected"]["result"] is False for case in refused))
        # 各却下理由には、その条件だけを外して発動する対照ケースが1つずつあることを確かめる。
        controls = {case["control_for"]: case for case in section["cases"] if "control_for" in case}
        self.assertEqual(reasons, set(controls))
        self.assertTrue(all(case["expected"]["result"] is True for case in controls.values()))
        refusal_by_reason = {case["reason"]: case for case in refused}
        self.assertTrue(all(controls[reason]["seed"] == refusal_by_reason[reason]["seed"] for reason in reasons))
        self.assertEqual(section["aliases"], LEGACY_SKILL_ALIASES)
        self.assertEqual(len(section["probability"]), 18)
        self.assertEqual(set(section["probability"][0]["weighted"]), set(ALL_SKILLS))

    def test_tackle_fixture_covers_tackle_and_slide_kick_branches(self) -> None:
        from scripts.tools.godot_tackle_fixture import write_tackle_fixture
        cases = self.check(write_tackle_fixture, "tackle")
        self.assertEqual({"tackle", "slide_kick"}, {case["kind"] for case in cases})
        events = " ".join(" ".join(case["expected"]["events"]) for case in cases)
        for text in ("がボール奪取", "スライディングで奪取", "のファウル", "足元へ飛び込みボールを確保", "スライドフィニッシュ！", "スライディングからパス"):
            self.assertIn(text, events)
        self.assertTrue(any(case["expected"]["restart"][0] == "PENALTY_KICK" for case in cases))
        self.assertTrue(any(case["expected"]["skills"]["activation"].get("パワースライド") for case in cases))
        self.assertTrue(any(case["expected"]["skills"]["failure"] for case in cases))
        self.assertTrue(any(case["expected"]["slide_attempts"] for case in cases))

    def test_owner_decision_fixture_covers_decision_carry_and_cutback_branches(self) -> None:
        from scripts.tools.godot_owner_decision_fixture import write_owner_decision_fixture
        cases = self.check(write_owner_decision_fixture, "owner_decision")
        self.assertEqual({"owner_decision", "carry", "cutback"}, {case["kind"] for case in cases})
        commands = {case["expected"]["pending"][1] for case in cases}
        self.assertTrue({"SHOOT", "PASS", "THROUGH_PASS", "CROSS", "CLEAR", "KEEPER_PUNT"} <= commands)
        carried = {case["outcome"][2][0] for case in cases if case["kind"] == "carry" and case["outcome"][2]}
        self.assertTrue({"DRIBBLE", "SKILL_ILLUSION_STEP", "SKILL_HEEL_REVERSE_TURN", "SKILL_PIVOT_KEEP", "SKILL_TIGHT_TOUCH"} <= carried)
        activated = {skill for case in cases for skill in case["expected"]["skills"]["activation"]}
        self.assertTrue({"フューチャーリード", "ラストチャンス砲", "キャリーショット", "ブラインドフィード"} <= activated)
        self.assertTrue(any(case["expected"]["skills"]["failure"] for case in cases))
        self.assertTrue(any(case["begun"] for case in cases))

    # {
    #   責務: [移動系fixtureの生成器が全種別・全分岐（保持者の有無・相手配置の指定・順位表・キャッシュ・交代・予約キック）を通ることを確認します]
    #   処理: [1: 生成して種別を確認; 2: 各条件の両側が出ることを確認; 3: 重みの小さいスキルの試行が出ることを確認]
    #   引数: []
    #   戻り値: [None: 失敗時は例外]
    # }
    def test_movement_fixture_covers_every_kind_and_branch(self) -> None:
        from scripts.tools.godot_movement_fixture import ACTIONS_BY_KIND, write_movement_fixture
        cases = self.check(write_movement_fixture, "movement")
        self.assertEqual(set(ACTIONS_BY_KIND), {case["kind"] for case in cases})
        self.assertEqual({True, False}, {case["owner"] is None for case in cases})
        self.assertEqual({True, False}, {case["cache"] for case in cases if case["kind"] == "support_context"})
        ranks = [case["outcome"]["rank"] for case in cases if case["kind"] == "defensive"]
        self.assertEqual({True, False}, {rank is None for rank in ranks})
        self.assertTrue(any(case["executed"] for case in cases) and any(case["begun"] for case in cases))
        chains = [holder for case in cases if case["kind"] == "stagnation" for holder, _, _ in case["chain"]]
        self.assertTrue(None in chains and any(chains))
        attempted = {skill for case in cases for skill in case["expected"]["skills"]["attempt"]}
        self.assertTrue({"クールダウン休息", "不屈の心", "スピンターン", "空白カバー"} <= attempted)

    def test_ball_contact_fixture_covers_every_outcome(self) -> None:
        from scripts.tools.godot_ball_contact_fixture import OUTCOMES, write_ball_contact_fixture
        cases = self.check(write_ball_contact_fixture, "ball_contact")
        self.assertEqual(set(OUTCOMES), {case["expected"]["outcome"] for case in cases})
        self.assertTrue(all("rng_next" in case["expected"] for case in cases))

    def test_loose_ball_fixture_covers_every_branch(self) -> None:
        from scripts.tools.godot_loose_ball_fixture import MODES, write_loose_ball_fixture
        cases = self.check(write_loose_ball_fixture, "loose_ball")
        self.assertEqual(set(MODES), {case["mode"] for case in cases})
        outcomes = {case["expected"]["outcome"] for case in cases}
        self.assertTrue({"FLYING", "OWNED", "GOAL", "POST", "THROW_IN", "GOAL_KICK", "CORNER_KICK"} <= outcomes)
        texts = " ".join(text for case in cases for text in case["expected"]["events"])
        self.assertIn("ゴールの外", texts)
        self.assertIn("バーの上", texts)
        self.assertTrue(all("rng_next" in case["expected"] and case["expected"]["steps"] for case in cases))

    def test_slide_identity_rejects_outside_player(self) -> None:
        from scripts.tools.godot_slide_fixture import identity_of
        match = type("Match", (), {})()
        match.home = type("Team", (), {"players": []})()
        match.away = type("Team", (), {"players": []})()
        self.assertIsNone(identity_of(match, None))
        with self.assertRaises(ValueError):
            identity_of(match, object())

    def test_contact_fixture_covers_stable_core_and_turnover_branches(self) -> None:
        """不動の体幹と奪取カウンターの、発動・外れ・未保有・例外の各分岐がPython参照で実際に通ることを確かめる。"""
        from scripts.tools.godot_contact_fixture import write_contact_fixture
        with tempfile.TemporaryDirectory() as directory:
            path, _ = write_contact_fixture(Path(directory))
            contact = json.loads(Path(path).read_text(encoding="utf-8"))["contact"]
        cases = {case["name"]: case for case in contact["cases"]}
        turnover = {case["name"]: case for case in contact["turnover"]}

        def counts(frame: dict, kind: str) -> dict:
            return frame["skill_counts"][kind]

        resist = cases["stable_core_resists"]
        self.assertEqual(sum(counts(resist["frames"][-1], "activation").values()), 1)
        self.assertEqual(resist["frames"][-1]["count"], 0)
        self.assertEqual(resist["frames"][0]["cooldowns"], {"AWAY:2|HOME:1": 1.6})
        self.assertEqual(resist["frames"][0]["contacts"], ["AWAY:2|HOME:1"])

        failed = cases["stable_core_roll_failed"]
        self.assertGreaterEqual(sum(counts(failed["frames"][-1], "failure").values()), 1)
        self.assertEqual(failed["frames"][-1]["count"], 1)

        not_attempted = cases["stable_core_held_both"]
        self.assertEqual(counts(not_attempted["frames"][-1], "attempt"), {})
        self.assertEqual(not_attempted["frames"][-1]["count"], 1)

        busy = cases["stable_core_busy_skill"]
        self.assertEqual(counts(busy["frames"][-1], "attempt"), {})
        self.assertEqual(busy["frames"][-1]["count"], 1)

        self.assertEqual(turnover["turnover_activates"]["after"]["counterattack"]["HOME"], 4.6)
        self.assertEqual(sum(turnover["turnover_activates"]["after"]["skill_counts"]["activation"].values()), 1)
        self.assertEqual(sum(turnover["turnover_roll_failed"]["after"]["skill_counts"]["failure"].values()), 1)
        self.assertEqual(turnover["turnover_roll_failed"]["after"]["counterattack"], {"HOME": 0.0, "AWAY": 0.0})
        for name in ("turnover_not_held", "turnover_same_team", "turnover_no_previous"):
            with self.subTest(name=name):
                self.assertEqual(turnover[name]["after"]["skill_counts"]["attempt"], {})
                self.assertEqual(turnover[name]["after"]["counterattack"], {"HOME": 0.0, "AWAY": 0.0})

    def test_kick_contact_body_fixtures(self) -> None:
        from scripts.tools.godot_body_fixture import write_body_fixture
        from scripts.tools.godot_body_state_fixture import write_body_state_fixture
        from scripts.tools.godot_contact_fixture import write_contact_fixture
        from scripts.tools.godot_kick_fixture import write_kick_fixture
        from scripts.tools.godot_slide_fixture import write_slide_fixture
        from scripts.tools.godot_keeper_contact_fixture import write_keeper_contact_fixture
        from scripts.tools.godot_keeper_save_fixture import write_keeper_save_fixture
        from scripts.tools.godot_corner_phase_fixture import write_corner_phase_fixture
        from scripts.tools.godot_positioning_fixture import write_positioning_fixture
        from scripts.tools.godot_set_piece_fixture import write_set_piece_fixture
        from scripts.tools.godot_set_piece_kick_fixture import write_set_piece_kick_fixture
        from scripts.tools.godot_throw_in_fixture import write_throw_in_fixture
        from scripts.tools.godot_boundary_restart_fixture import write_boundary_restart_fixture
        from scripts.tools.godot_aerial_fixture import write_aerial_fixture
        from scripts.tools.godot_ball_contact_fixture import write_ball_contact_fixture
        from scripts.tools.godot_foul_fixture import write_foul_fixture
        from scripts.tools.godot_goal_fixture import write_goal_fixture
        from scripts.tools.godot_manager_fixture import write_manager_fixture
        for writer, section in (
            (write_body_fixture, "body"), (write_body_state_fixture, "body_state"),
            (write_contact_fixture, "contact"), (write_kick_fixture, "kick"), (write_slide_fixture, "slide"),
            (write_keeper_contact_fixture, "keeper"), (write_keeper_save_fixture, "keeper_save"),
            (write_corner_phase_fixture, "corner_phase"),
            (write_positioning_fixture, "positioning"),
            (write_set_piece_fixture, "set_piece"),
            (write_set_piece_kick_fixture, "set_piece_kick"),
            (write_throw_in_fixture, "throw_in"),
            (write_boundary_restart_fixture, "boundary_restart"),
            (write_aerial_fixture, "aerial"),
            (write_ball_contact_fixture, "ball_contact"),
            (write_goal_fixture, "goal"),
            (write_foul_fixture, "foul"),
            (write_manager_fixture, "manager"),
        ):
            with self.subTest(section=section):
                self.assertTrue(self.check(writer, section))


class GodotSkillActivationCoverageTests(unittest.TestCase):
    """全40スキルが照合用fixtureの生成中に一度は実際に発動していることを検査する。"""

    def test_every_skill_is_really_activated_in_comparison_fixtures(self) -> None:
        from scripts.match.skill_system import ALL_SKILLS
        from scripts.tools.godot_aerial_fixture import write_aerial_fixture
        from scripts.tools.godot_ball_contact_fixture import write_ball_contact_fixture
        from scripts.tools.godot_contact_fixture import write_contact_fixture
        from scripts.tools.godot_keeper_save_fixture import write_keeper_save_fixture
        from scripts.tools.godot_movement_fixture import write_movement_fixture
        from scripts.tools.godot_owner_decision_fixture import write_owner_decision_fixture
        from scripts.tools.godot_set_piece_kick_fixture import write_set_piece_kick_fixture
        from scripts.tools.godot_tackle_fixture import write_tackle_fixture

        # 効果を比べる照合用の生成器だけを数えます（godot_skill_fixtureは発動判定だけの検査なので含めません）。
        writers = (write_owner_decision_fixture, write_movement_fixture, write_ball_contact_fixture, write_tackle_fixture,
                   write_aerial_fixture, write_contact_fixture, write_keeper_save_fixture, write_set_piece_kick_fixture)
        activated: dict[str, int] = {}
        for writer in writers:
            _, counts = generated_fixture(writer)
            for skill, count in counts.items():
                activated[skill] = activated.get(skill, 0) + count
        never = [skill for skill in ALL_SKILLS if not activated.get(skill)]
        self.assertEqual(never, [], "照合用fixtureで一度も実発動していないスキル: " + "、".join(never))


if __name__ == "__main__":
    unittest.main()
