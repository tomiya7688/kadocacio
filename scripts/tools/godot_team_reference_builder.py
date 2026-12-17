from __future__ import annotations

from copy import deepcopy

from scripts.core.settings import grid_role, player_stat
from scripts.core.stat_scale import denormalize_player_stat
from scripts.match.player_style_system import normalize_player_type, type_preference
from scripts.match.skill_system import normalized_skills
from scripts.team.team_data import percentage_value, team_choice_from_payload
from scripts.team.team_identity import legacy_team_id, normalize_team_id, team_id_aliases


# {
#   責務: [GodotTeamReferenceBuilder: 読込済みチームをPython正本で変換し、Godot照合用の期待値を作ります]
#   フィールド: [_contract: この生成単位で固定した能力・旧キー・タイプの独立スナップショットです]
# }
class GodotTeamReferenceBuilder:
    # {
    #   責務: [__init__: 一回の生成で使用する契約を独立した状態として保持します]
    #   処理: [1: 入れ子の定義を複製し、呼び出し元の編集から切り離します]
    #   引数: [contract: Python正本から導出済みの契約]
    #   戻り値: [None: ファイル読込やプロセス全体のキャッシュを作らず初期化します]
    # }
    def __init__(self, contract: dict):
        # 同じ生成内の再読込は避けますが、次回生成には古い定義を持ち越しません。
        self._contract = deepcopy(contract)

    # {
    #   責務: [build_case: 元入力を保持した一ケースの読込成否と正規化期待値を作ります]
    #   処理: [1: 元入力を複製します; 2: チーム変換へ渡し入力不正を無効ケースへ変換します; 3: 正常な選手の能力期待値を付けます]
    #   引数: [payload: 外部JSON値; source: teams内相対パスまたは合成ケース識別子]
    #   戻り値: [dict: validと元入力を持つ独立ケース。正常時はchoiceとparametersも保持します]
    # }
    def build_case(self, payload: object, source: str) -> dict:
        result = {"source": source, "payload": deepcopy(payload)}
        try:
            # 不正入力は比較対象として残し、I/Oや能力計算の障害は握りつぶしません。
            choice = self._decode_choice(payload, source)
        except (ValueError, TypeError, AttributeError):
            return {**result, "valid": False}
        parameters = [self._player_parameters(record, choice["tactical_discipline"]) for record in choice["starters"] + choice["bench"]]
        return {**result, "valid": True, "choice": choice, "parameters": parameters}

    # {
    #   責務: [_decode_choice: Python正本の変換結果にチーム識別子と旧パス別名を補います]
    #   処理: [1: 元入力のコピーを正本の読込関数へ渡します; 2: 正式IDとパス由来の互換IDを復元します]
    #   引数: [payload: チーム入力; source: チームの出所識別子]
    #   戻り値: [dict: 正規化チーム選択値。不正な入力の例外は呼び出し元へ伝播します]
    # }
    @staticmethod
    def _decode_choice(payload: object, source: str) -> dict:
        # 日本語優先・旧スケール・フォーメーション検証を別式で再実装しません。
        choice = team_choice_from_payload(deepcopy(payload), source)
        team_id = normalize_team_id(payload.get("チームID", "")) or legacy_team_id(source)
        aliases = team_id_aliases(payload)
        path_id = legacy_team_id(source)
        if path_id != team_id and path_id not in aliases:
            aliases.append(path_id)
        choice.update(id=team_id, legacy_ids=aliases)
        return choice

    # {
    #   責務: [_player_parameters: 換算済み選手から能力・タイプ・スキル・忠実さの期待値を計算します]
    #   処理: [1: タイプ依存の行動既定値を得ます; 2: 正本の能力関数と旧キーで各能力を計算します; 3: スキルと忠実さを正規化します]
    #   引数: [record: Pythonで変換済みの選手レコード; team_discipline: チームの忠実さ0..1]
    #   戻り値: [dict: 一選手のparameters値。契約や元レコードを変更しません]
    # }
    def _player_parameters(self, record: dict, team_discipline: float) -> dict:
        raw = record["raw"]
        player_type = normalize_player_type(raw.get("PlayerType"), grid_role(record["position_y"]))
        style_defaults = {
            field: denormalize_player_stat(type_preference(player_type, behavior))
            for behavior, field in self._contract["style_fields"].items()
        }
        # 忠実さの0..100と能力スケールを混同せず、既存の換算規則を呼び出します。
        stats = {
            key: player_stat(
                raw, key, default=style_defaults.get(key, self._contract["scale"]["player_default"]),
                legacy_key=self._contract["stat_fallbacks"][key],
            )
            for key in self._contract["stat_keys"]
        }
        return {
            "stats": stats, "player_type": player_type,
            "skills": sorted(normalized_skills(raw.get("Skills"))),
            "tactical_discipline": percentage_value(raw.get("TacticalDiscipline"), team_discipline * 100.0),
        }
