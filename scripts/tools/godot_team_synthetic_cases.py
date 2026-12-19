from __future__ import annotations

from copy import deepcopy

from scripts.core.stat_scale import current_scale_metadata
from scripts.tools.godot_team_reference_builder import GodotTeamReferenceBuilder


# {
#   責務: [GodotTeamSyntheticCases: 能力境界・別名・自由編成・不正入力の合成ケースを同じ順序で構築します]
#   フィールド: [_reference_builder: 同じ生成単位の期待値変換器; _stat_keys: テストへ埋める能力名; _skill_names: 旧名と現行名を含むスキル入力一覧]
# }
class GodotTeamSyntheticCases:
    # {
    #   責務: [__init__: 合成入力に必要な定義と期待値変換器を保持します]
    #   処理: [1: 能力名とスキル名を変更できない配列として保持します; 2: 一生成単位の変換器へ接続します]
    #   引数: [contract: 今回の導出契約; reference_builder: 同じ契約で初期化した期待値変換器]
    #   戻り値: [None: 次回生成へ持ち越す共有キャッシュを作らず初期化します]
    # }
    def __init__(self, contract: dict, reference_builder: GodotTeamReferenceBuilder):
        # 名前の一覧だけを固定し、呼び出し元の辞書・リストとは共有しません。
        self._stat_keys = tuple(contract["stat_keys"])
        self._skill_names = tuple(contract["skill_aliases"]) + tuple(contract["skills"]) + ("unknown",)
        self._reference_builder = reference_builder

    # {
    #   責務: [build_cases: 合成ケース群の構築順を指揮します]
    #   処理: [1: 既定値ケースを構築します; 2: 能力境界・日本語優先・編成・不正入力を順に追加します]
    #   引数: [seed: 長文・拡張項目の試験に使う有効な元チーム]
    #   戻り値: [list: 従来と同じ107ケース。入力の元チームは変更しません]
    # }
    def build_cases(self, seed: dict) -> list[dict]:
        # sourceの連番と比較順を維持し、検証件数を減らして高速化しません。
        base = self._default_payload()
        cases = [self._reference_builder.build_case(base, "synthetic/defaults.json")]
        self._append_scale_cases(cases, base)
        cases.append(self._reference_builder.build_case(self._japanese_payload(seed), "synthetic/japanese-precedence.json"))
        self._append_formation_cases(cases, base)
        self._append_invalid_cases(cases, base)
        return cases

    # {
    #   責務: [_default_payload: 既定能力値と自由編成の比較に使うチーム入力を作ります]
    #   処理: [1: 現行スケールとGK一人・DF十人の最小項目を組み立てます]
    #   引数: []
    #   戻り値: [dict: 能力を明示しない新しいチーム入力です]
    # }
    @staticmethod
    def _default_payload() -> dict:
        # FW/MFが0人でも有効という既存契約を比較の基礎にします。
        return {
            "能力値スケール": current_scale_metadata(),
            "チーム情報": {"チーム名": "互換テスト", "戦術への忠実さ": 30},
            "選手一覧": [
                {"Name": f"選手{index}", "PositionX": index + 1, "PositionY": 11 if index == 0 else 8}
                for index in range(11)
            ],
        }

    # {
    #   責務: [_append_scale_cases: 旧・現行・小数・不正スケールと各入力値の組合せを追加します]
    #   処理: [1: 各境界と値の組合せを独立した入力へ設定します; 2: 既存の連番sourceで期待値変換へ渡します]
    #   引数: [cases: 追加先のケース配列; base: 複製する最小チーム]
    #   戻り値: [None: 元のbaseを保ち、84ケースを末尾へ追加します]
    # }
    def _append_scale_cases(self, cases: list[dict], base: dict) -> None:
        # 真偽・null・文字列nanも残し、正本の既定値とクランプの差を検査します。
        bounds_cases = (None, current_scale_metadata(), {"最小": -25.125, "最大": 1500.625}, {"最小": "bad", "最大": 100}, {"最小": 2, "最大": 2}, {})
        values = (0, 50, 100, 200, 500, 650, 1250, 5500, -10, 6000, "bad", None, True, "nan")
        for bounds in bounds_cases:
            for value in values:
                payload = deepcopy(base)
                if bounds is None:
                    payload.pop("能力値スケール")
                else:
                    payload["能力値スケール"] = bounds
                player = payload["選手一覧"][1]
                for key in self._stat_keys:
                    player[key] = value
                payload["チーム情報"].update({"戦術変更への積極性": value, "インテリジェンス": value})
                cases.append(self._reference_builder.build_case(payload, f"synthetic/scale-{len(cases)}.json"))

    # {
    #   責務: [_japanese_payload: 日本語優先・長文・スキル別名・未知項目の試験入力を作ります]
    #   処理: [1: 有効な種チームを複製します; 2: チームと選手へ競合別名・長文・拡張項目を設定します]
    #   引数: [seed: 有効な元チーム]
    #   戻り値: [dict: 元チームと入れ子の値を共有しない合成入力です]
    # }
    def _japanese_payload(self, seed: dict) -> dict:
        payload = deepcopy(seed)
        # 競合キーの優先順位と不正ユニフォーム要素の補正を同じ入力で確認します。
        payload["チーム情報"].update({
            "チーム紹介": "長文\n🙂" * 3000, "チーム説明": "not selected", "戦術への忠実さ": 80,
            "ユニフォーム": {"ユニフォーム": {"パーツ": {"胸": [["p", "s", "#abcdef", "bad", None]]}}},
        })
        payload["選手一覧"][0].update({
            "Name": "English ignored", "名前": "日本語優先", "ダッシュ速度": 2000, "ダッシュ時のスピード": 4000,
            "スキル": list(self._skill_names), "プレイヤータイプ": "プレイメーカー", "戦術への忠実さ": 30,
            "拡張": {"保管": [None, False, "🙂"]},
        })
        payload["カスタム情報"] = {"never_drop": "保持"}
        return payload

    # {
    #   責務: [_append_formation_cases: 出場人数とGK数の境界を控え付きで追加します]
    #   処理: [1: 各先発人数・GK人数で編成入力を作ります; 2: 固定の出所名で期待値変換へ渡します]
    #   引数: [cases: 追加先; base: 複製する最小チーム]
    #   戻り値: [None: 有効・無効を含む七ケースを順に追加します]
    # }
    def _append_formation_cases(self, cases: list[dict], base: dict) -> None:
        # 複数GK・GKのみ・人数不足・人数超過・GKなしを省略しません。
        for starters, keepers in ((7, 1), (7, 2), (7, 7), (11, 1), (6, 1), (12, 1), (7, 0)):
            payload = deepcopy(base)
            payload["選手一覧"] = [
                {"PositionX": 0 if index < keepers else (index % 15 + 1), "PositionY": 11 if index < keepers else 8}
                for index in range(starters)
            ] + [{"PositionY": 0, "PositionX": 0}]
            cases.append(self._reference_builder.build_case(payload, f"synthetic/formation-{starters}-{keepers}.json"))

    # {
    #   責務: [_append_invalid_cases: チーム・選手・ルートの不正入力を追加します]
    #   処理: [1: 入力階層ごとの不正値を設定して変換します; 2: 辞書でないルート二例を追加します]
    #   引数: [cases: 追加先; base: 複製する最小チーム]
    #   戻り値: [None: 既存のsource連番と順序で十四ケースを追加します]
    # }
    def _append_invalid_cases(self, cases: list[dict], base: dict) -> None:
        # 階層だけをパスで表し、不正値のルールや判定自体は共通化しません。
        invalid_groups = (
            ((), (("選手一覧", {}), ("選手一覧", [None]), ("チーム情報", None), ("チームID", "bad"))),
            (("チーム情報",), (("戦術", "unknown"), ("ゾーン手前", "1.0"), ("ゾーン手前", 10), ("ゾーン奥", 11))),
            (("選手一覧", 1), (("PositionX", 16), ("PositionY", 12), ("PositionY", "1.0"), ("JerseyNumber", "1.0"))),
        )
        for target_path, invalid_fields in invalid_groups:
            for key, value in invalid_fields:
                payload = deepcopy(base)
                target = payload
                for part in target_path:
                    target = target[part]
                target[key] = value
                cases.append(self._reference_builder.build_case(payload, f"synthetic/invalid-{len(cases)}.json"))
        for root_value in ([], None):
            cases.append(self._reference_builder.build_case(root_value, "synthetic/root.json"))
