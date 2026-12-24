"""書込み系CLIの処理位置と変更対象の記録。"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable


# {
#   責務: [_file_identity: ファイルが置き換わったかを比べるための識別情報を返す]
#   処理: [1: ファイルの番号・更新時刻・大きさを読む; 2: 無いか読めなければNoneにする]
#   引数: [path: 対象ファイル]
#   戻り値: [tuple | None: 識別情報]
# }
def _file_identity(path: Path) -> tuple[int, int, int] | None:
    try:
        stat = path.stat()
    except OSError:
        return None
    return stat.st_ino, stat.st_mtime_ns, stat.st_size


# {
#   責務: [CliProgress: 途中で失敗しても変更済みの対象と失敗位置を特定できるようにする]
#   フィールド: [current: 処理中のファイル; changed: 書き換えたファイル（dry-runでは予定）;
#     skipped: 対象外として読み飛ばしたファイル; details: 結果のsummaryへ足す補足（バックアップの場所など）;
#     output_checked: --outputが全ての変更対象と重ならないことを確かめ終えたか]
# }
@dataclass
class CliProgress:
    current: Path | None = None
    changed: list[Path] = field(default_factory=list)
    skipped: list[Path] = field(default_factory=list)
    details: dict = field(default_factory=dict)
    output_checked: bool = False

    # {
    #   責務: [record_write: 書込みを実行し、置換が終わった対象だけを変更として記録する]
    #   処理: [1: 書込み前の識別情報を控える; 2: 書込みを呼び、成功したら記録する; 3: 例外や中断の時は、置き換わっていれば記録して再送出する]
    #   引数: [path: 書込み先; write: 書込みを行う引数なしの関数（Falseを返せば変更なし）]
    #   戻り値: [None: self.changedへ追記する。書込みの例外はそのまま送出]
    # }
    def record_write(self, path: Path, write: Callable[[], object]) -> None:
        before = _file_identity(path)
        recorded = len(self.changed)
        try:
            if write() is not False:
                self.changed.append(path)
        except BaseException:
            # 置換の直後の中断でも、実際に変わった対象は報告へ残す。
            if len(self.changed) == recorded and _file_identity(path) != before:
                self.changed.append(path)
            raise
