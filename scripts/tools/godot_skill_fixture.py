"""スキルの発動判定・クールダウン・タイマー更新をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from collections import Counter
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.match import skill_system
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

KEEPER_ONLY_SKILLS = (
    skill_system.SAVING_AURA,
    skill_system.EARLY_READ_SAVE,
    skill_system.SWEEPER_KEEPER,
)
DEFAULT_OUTPUT = USER_LOG_DIR / "godot/skill"
TIMERS = (
    "roulette_timer",
    "cruyff_timer",
    "razor_dribble_timer",
    "high_speed_dribble_timer",
    "post_play_timer",
    "shadow_striker_timer",
    "chasing_timer",
    "one_side_cut_timer",
    "tricky_feint_timer",
    "demon_press_timer",
    "simulation_timer",
    "one_trap_shot_timer",
    "super_save_timer",
    "keeper_attack_timer",
    "combination_timer",
)


# {
#   責務: [make_cases: 発動判定と時間経過の条件を乱数で振ります]
#   処理: [1: 発動は選手・所持スキル・対象・状況・実行・疲労・クールダウン・実行中を振る; 2: 時間経過は全タイマーとクールダウンを振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(23)
    cases = []
    for index in range(900):
        held = rng.sample(list(skill_system.ALL_SKILLS), rng.randint(1, 10))
        skill = (
            rng.choice(held)
            if held and rng.random() < 0.95
            else rng.choice(list(skill_system.ALL_SKILLS))
        )
        cases.append(
            {
                "kind": "activate",
                "seed": 5000 + index,
                "player": f"{rng.choice(['HOME', 'AWAY'])}:{rng.choice([0, 1, 3, 6, 9])}",
                "held": held,
                "skill": skill,
                "situation": rng.uniform(0.7, 1.0)
                if rng.random() < 0.7
                else rng.random(),
                "execution": rng.uniform(0.5, 1.0)
                if rng.random() < 0.7
                else rng.random(),
                "ratio": rng.choice([1.0, 1.0, 0.5, 0.12, 0.02]),
                "cooldown": rng.choice([0.0, 0.0, 0.0, 2.0]),
                "consider": rng.choice([0.0, 0.0, 0.0, 0.0, 0.3]),
                "busy": rng.random() < 0.05,
                "duration": rng.choice([None, None, 0.4, 1.2]),
                "force": rng.random() < 0.2,
            }
        )
    for index in range(60):
        cases.append(
            {
                "kind": "tick",
                "player": f"HOME:{rng.choice([1, 4])}",
                "held": rng.sample(list(skill_system.ALL_SKILLS), 5),
                "cooldowns": [rng.choice([0.0, rng.uniform(0, 3)]) for _ in range(5)],
                "consider": [rng.choice([0.0, rng.uniform(0, 1)]) for _ in range(5)],
                "timers": {
                    name: rng.choice([0.0, rng.uniform(0, 1.5)]) for name in TIMERS
                },
                "skill_timer": rng.choice([0.0, 0.2, 0.9]),
                "steps": rng.randint(1, 8),
                "dt": rng.choice([1 / 60, 0.05, 0.2]),
            }
        )
    cases.extend(make_keeper_only_cases())
    return cases


# {
#   責務: [make_keeper_only_cases: GK専用スキルをGKと非GKへ同じ条件で発動させる決定的なケースを作ります]
#   処理: [1: GK専用スキルごとに、GKと選手一覧の指定位置を割り当てる; 2: 所持はそのスキル1つ・状況と実行は最大・疲労なし・強制判断にする]
#   引数: []
#   戻り値: [list: 発動ケースの定義（乱数列を使わないため既存ケースの並びを変えない）]
# }
def make_keeper_only_cases() -> list[dict]:
    cases = []
    index = 0
    for skill in KEEPER_ONLY_SKILLS:
        for player in (
            "HOME:GK",
            "AWAY:GK",
            "HOME:OUTFIELD0",
            "HOME:OUTFIELD1",
            "AWAY:OUTFIELD0",
        ):
            cases.append(
                {
                    "kind": "activate",
                    "seed": 6000 + index,
                    "player": player,
                    "held": [skill],
                    "skill": skill,
                    "situation": 1.0,
                    "execution": 1.0,
                    "ratio": 1.0,
                    "cooldown": 0.0,
                    "consider": 0.0,
                    "busy": False,
                    "duration": None,
                    "force": True,
                    "keeper_only": True,
                }
            )
            index += 1
    return cases


# 理由ごとの却下ケースと対照ケースが共有する乱数の種です。
# 値は、7000から順に試して最初に「対照は発動し、却下ケースは却下のまま」になった種です（実行時に探索しません）。
# スタミナ不足だけは、スタミナ判定を外した変異でも却下ケースが発動する種（7014）を選びました。
# 変異でも発動する種を選ばないと、スタミナ判定が壊れた時に抽選の外れで検査が通ってしまうためです。
# 順序は make_refusal_cases の specs と同じで、未保有・クールダウン中・連続発動の検討間隔・実行中・スタミナ不足・判定失敗・GK専用スキルの非GK です。
REFUSAL_SEEDS = (7000, 7000, 7000, 7000, 7014, 7000, 7001)


# {
#   責務: [make_refusal_cases: 効果が発生しない各理由の却下ケースと、その理由だけを外した対照ケースを決定的に作ります]
#   処理: [1: 理由ごとに必ず却下される却下ケース（reason付き）を作る; 2: 同じ種・同じ選手・同じ状況で妨げている条件だけを外した対照ケース（control_for付き）を作る; 3: 乱数を使わず既存ケースの並びを変えない]
#   引数: []
#   戻り値: [list: 却下ケース（reason付き）と対照ケース（control_for付き）の発動ケース定義]
# }
def make_refusal_cases() -> list[dict]:
    base = {
        "kind": "activate",
        "seed": 7000,
        "player": "HOME:OUTFIELD0",
        "held": [skill_system.SPIN_TURN],
        "skill": skill_system.SPIN_TURN,
        "situation": 1.0,
        "execution": 1.0,
        "ratio": 1.0,
        "cooldown": 0.0,
        "consider": 0.0,
        "busy": False,
        "duration": None,
        "force": False,
    }
    # 各対照は、却下ケースから妨げている条件だけを外したものです。
    # 「GK専用」だけは選手が変わります（非GKからGKへ変える。スキルと乱数の種は同じ）。
    specs = [
        (
            "未保有",
            {"held": [skill_system.AERIAL_HEADER], "skill": skill_system.SLIDE_FINISH},
            {
                "held": [skill_system.AERIAL_HEADER, skill_system.SLIDE_FINISH],
                "skill": skill_system.SLIDE_FINISH,
            },
        ),
        ("クールダウン中", {"cooldown": 3.0}, {"cooldown": 0.0}),
        ("連続発動の検討間隔", {"consider": 0.3}, {"consider": 0.0}),
        ("実行中", {"busy": True}, {"busy": False}),
        (
            "スタミナ不足",
            {"ratio": 0.0, "situation": 0.5},
            {"ratio": 1.0, "situation": 0.5},
        ),
        (
            "判定失敗",
            {"situation": 0.0, "execution": 0.0, "force": True},
            {"situation": 1.0, "execution": 1.0, "force": True},
        ),
        (
            "GK専用スキルの非GK",
            {
                "held": [skill_system.SAVING_AURA],
                "skill": skill_system.SAVING_AURA,
                "force": True,
            },
            {
                "player": "HOME:GK",
                "held": [skill_system.SAVING_AURA],
                "skill": skill_system.SAVING_AURA,
                "force": True,
            },
        ),
    ]
    cases = []
    for index, (reason, change, control_change) in enumerate(specs):
        seed = REFUSAL_SEEDS[index]
        cases.append({**base, **change, "seed": seed, "reason": reason})
        cases.append({**base, **control_change, "seed": seed, "control_for": reason})
    return cases


# {
#   責務: [make_probability_cases: 知性・状況・実行の組ごとに基礎確率と発動重み付き確率の参照値を作ります]
#   処理: [1: 知性・状況・実行を3・3・2段で組み合わせる; 2: 全スキルの重み付き確率を基礎確率×重みで作る]
#   引数: []
#   戻り値: [list: 確率の参照ケース]
# }
def make_probability_cases() -> list[dict]:
    cases = []
    for intelligence in (0.0, 0.5, 1.0):
        for situation in (0.2, 0.5, 0.95):
            for execution in (0.5, 1.0):
                base = skill_system.activation_probability(
                    intelligence, situation, execution
                )
                cases.append(
                    {
                        "intelligence": intelligence,
                        "situation": situation,
                        "execution": execution,
                        "probability": base,
                        "weighted": {
                            skill: base * skill_system.SKILL_ACTIVATION_WEIGHT[skill]
                            for skill in skill_system.ALL_SKILLS
                        },
                    }
                )
    return cases


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、観測を返します]
#   処理: [1: 選手の所持スキルと状態を設定; 2: 種別ごとに実行; 3: スキル状態と集計を返す]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {
        side + ":" + str(i): p
        for side, team in (("HOME", match.home), ("AWAY", match.away))
        for i, p in enumerate(team.players)
    }
    players.update({"HOME:GK": match.home.keeper, "AWAY:GK": match.away.keeper})
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        for index, outfield in enumerate(p for p in team.players if not p.is_keeper):
            players[f"{side}:OUTFIELD{index}"] = outfield
    player = players[case["player"]]
    identity = next(
        key
        for key, value in players.items()
        if value is player and key.split(":")[1].isdigit()
    )
    case = {**case, "player": identity}
    player.skills = frozenset(case["held"])
    player.skill_cooldowns = {skill: 0.0 for skill in case["held"]}
    player.skill_consider_cooldowns = {skill: 0.0 for skill in case["held"]}
    player._active_skill_cooldowns.clear()
    player._active_skill_consider_cooldowns.clear()
    player.skill_command, player.skill_timer = PlayerCommand.IDLE, 0.0
    player.technique_command = PlayerCommand.IDLE
    (
        match.skill_attempt_counts,
        match.skill_failure_counts,
        match.skill_activation_counts,
    ) = {}, {}, {}
    if case["kind"] == "tick":
        for skill, cooldown, consider in zip(
            case["held"], case["cooldowns"], case["consider"]
        ):
            player.skill_cooldowns[skill] = cooldown
            player.skill_consider_cooldowns[skill] = consider
            if cooldown > 0.0:
                player._active_skill_cooldowns.add(skill)
            if consider > 0.0:
                player._active_skill_consider_cooldowns.add(skill)
        for name, value in case["timers"].items():
            setattr(player, name, value)
        player.skill_timer = case["skill_timer"]
        if case["skill_timer"] > 0.0:
            player.skill_command = PlayerCommand.SKILL_SPIN_TURN
        for _ in range(case["steps"]):
            player.tick_commands(case["dt"])
        expected = {
            "timers": {name: getattr(player, name) for name in TIMERS},
            "skill_timer": player.skill_timer,
            "skill_command": player.skill_command.name,
            "cooldowns": dict(player.skill_cooldowns),
            "consider": dict(player.skill_consider_cooldowns),
        }
        return {**case, "expected": expected}
    player.stamina = case["ratio"] * player.stamina_max
    if case["cooldown"] > 0.0 and case["skill"] in player.skill_cooldowns:
        player.skill_cooldowns[case["skill"]] = case["cooldown"]
    if case["consider"] > 0.0 and case["skill"] in player.skill_consider_cooldowns:
        player.skill_consider_cooldowns[case["skill"]] = case["consider"]
    if case["busy"]:
        player.skill_command, player.skill_timer = PlayerCommand.SKILL_SPIN_TURN, 0.5
    match.rng = random.Random(case["seed"])
    result = match.try_activate_player_skill(
        player,
        case["skill"],
        case["situation"],
        case["execution"],
        case["duration"],
        case["force"],
    )
    expected = {
        "result": result,
        "skill_command": player.skill_command.name,
        "skill_timer": player.skill_timer,
        "stamina": player.stamina,
        "cooldowns": dict(player.skill_cooldowns),
        "consider": dict(player.skill_consider_cooldowns),
        "attempts": dict(match.skill_attempt_counts),
        "failures": dict(match.skill_failure_counts),
        "activations": dict(match.skill_activation_counts),
        "rng_next": match.rng.random(),
    }
    return {**case, "expected": expected}


# {
#   責務: [write_skill_fixture: 全ケースを実行し参照値付きのfixtureを保存します]
#   処理: [1: 通常の試合入力を生成; 2: 却下ケースが発動しないこと・対照ケースが発動することを確かめ、違えば理由名つきで失敗させる; 3: 全ケースを実行して書込み、書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_skill_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        results = [run_case(home, away, case) for case in make_refusal_cases()]
        refusals = [result for result in results if "reason" in result]
        controls = [result for result in results if "control_for" in result]
        for refused in refusals:
            if refused["expected"]["result"]:
                raise ValueError(
                    "却下理由 %s のケースが発動してしまいました" % refused["reason"]
                )
        for control in controls:
            if not control["expected"]["result"]:
                raise ValueError(
                    "却下理由 %s の対照ケースが発動しませんでした"
                    % control["control_for"]
                )
        document["skill"] = {
            "cases": [run_case(home, away, case) for case in make_cases()]
            + refusals
            + controls,
            "refusal_counts": dict(Counter(case["reason"] for case in refusals)),
            "probability": make_probability_cases(),
            "aliases": dict(skill_system.LEGACY_SKILL_ALIASES),
            "table": {
                name: [
                    skill_system.SKILL_COMMAND[name].name,
                    skill_system.SKILL_COOLDOWN[name],
                    skill_system.SKILL_ACTIVATION_WEIGHT[name],
                ]
                for name in skill_system.ALL_SKILLS
            },
        }
        path.write_text(
            json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8"
        )
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
