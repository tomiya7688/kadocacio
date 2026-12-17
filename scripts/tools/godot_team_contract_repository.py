from __future__ import annotations

import os
import tempfile
from pathlib import Path


# {
#   責務: [GodotTeamContractRepository: 選手ソースと導出契約の入出力を担当し、保存失敗時に既存契約を保護します]
#   フィールド: [player_source_path: 読み取り専用のPython正本; contract_path: 開発者が明示した導出JSONの保存・比較先]
# }
class GodotTeamContractRepository:
    # {
    #   責務: [__init__: 読込元と導出先を保持します]
    #   処理: [1: 呼び出し元が指定した二つのパスを設定します]
    #   引数: [player_source_path: Python選手ソース; contract_path: 導出JSONの保存・比較先]
    #   戻り値: [None: パスだけを保持し、この時点ではファイルを作成・変更しません]
    # }
    def __init__(self, player_source_path: Path, contract_path: Path):
        # teamsやセーブの探索先は持たず、明示した開発用ファイルだけを扱います。
        self.player_source_path = player_source_path
        self.contract_path = contract_path

    # {
    #   責務: [read_player_source: Python正本の本文を読みます]
    #   処理: [1: 指定ソースをUTF-8で読み取ります]
    #   引数: []
    #   戻り値: [str: ソース本文。読込・文字コードの失敗は呼び出し元へ伝播します]
    # }
    def read_player_source(self) -> str:
        # 解析・キャッシュ・正本の書換えは行わず、現在の本文を返します。
        return self.player_source_path.read_text(encoding="utf-8")

    # {
    #   責務: [read_contract_text: 比較対象の保存済み契約を読みます]
    #   処理: [1: ファイルでなければ未保存を返します; 2: ファイルならUTF-8本文を読みます]
    #   引数: []
    #   戻り値: [strまたはNone: 本文または未保存。読込失敗は正常な未保存へ置き換えず伝播します]
    # }
    def read_contract_text(self) -> str | None:
        # 欠落した契約を検査時に生成しない契約を維持します。
        if not self.contract_path.is_file():
            return None
        return self.contract_path.read_text(encoding="utf-8")

    # {
    #   責務: [write_contract_text: 本文の書込が完了した後だけ、導出契約を置き換えます]
    #   処理: [1: 同一フォルダへ完全な一時本文を用意します; 2: 導出先を原子的に置き換えます; 3: 未使用の一時ファイルだけを片付けます]
    #   引数: [text: 生成・直列化済みの契約本文]
    #   戻り値: [None: 保存成功。書込・置換失敗は伝播し、既存本文を切り詰めません。電源断時の永続性までは保証しません]
    # }
    def write_contract_text(self, text: str) -> None:
        # 呼び出し元が明示した保存時だけ実行し、途中のJSONを本来の名前で公開しません。
        temporary = self._write_temporary_text(text)
        try:
            os.replace(temporary, self.contract_path)
        finally:
            # 自分が作成した一ファイルだけを削除し、フォルダや未知ファイルへ広げません。
            temporary.unlink(missing_ok=True)

    # {
    #   責務: [_write_temporary_text: 導出先と同じフォルダへ、途中状態を公開しない一時本文を書きます]
    #   処理: [1: 保存先フォルダと固有一時ファイルを作ります; 2: 閉じた一時ファイルへUTF-8本文を書きます; 3: 失敗時は一時ファイルだけを削除します]
    #   引数: [text: 導出済みの本文]
    #   戻り値: [Path: 書込完了した一時ファイル。失敗時は例外を伝播し、途中のファイルを返しません]
    # }
    def _write_temporary_text(self, text: str) -> Path:
        # 同一ファイルシステムに置き、Windowsでも開いたハンドルで置換しないようにします。
        self.contract_path.parent.mkdir(parents=True, exist_ok=True)
        descriptor, name = tempfile.mkstemp(
            dir=self.contract_path.parent, prefix=f".{self.contract_path.name}.", suffix=".tmp",
        )
        os.close(descriptor)
        temporary = Path(name)
        try:
            temporary.write_text(text, encoding="utf-8")
        except BaseException:
            # 本文書込中の例外・割り込みでは、自分の途中ファイルを片付けて失敗を伝えます。
            temporary.unlink(missing_ok=True)
            raise
        return temporary
