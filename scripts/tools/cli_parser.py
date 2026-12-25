"""引数の誤りもJSONで返せる共通引数解析器。"""

from __future__ import annotations

import argparse
import sys

from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_render import emit, to_console_text
from scripts.tools.cli_result import CliResult


# {
#   責務: [ContractArgumentParser: 開発者CLI共通の引数を持ち、JSON指定時の引数誤りもJSONにする]
#   フィールド: [command: 結果に記録するコマンド名; json_requested: 解析前の引数列にJSON指定があるか]
# }
class ContractArgumentParser(argparse.ArgumentParser):
    # {
    #   責務: [__init__: 書込み系CLIの共通引数を登録する]
    #   処理: [1: コマンド名を保持; 2: jsonを追加する; 3: write_optionsが真なら書込み系の引数を追加する]
    #   引数: [command: コマンド名; dry_run_help: dry-runの説明; overwrite_help: --overwriteの説明;
    #     write_options: 書込み系（dry-run・output・overwrite・debug）を足すか（既定は真）; kwargs: ArgumentParserの引数]
    #   戻り値: [None: 解析器を初期化する]
    # }
    def __init__(
        self,
        command: str,
        *,
        dry_run_help: str = "何も書かずに変更予定を表示",
        overwrite_help: str = "--outputの既存ファイルを上書きする",
        write_options: bool = True,
        **kwargs,
    ) -> None:
        super().__init__(**kwargs)
        self.command = command
        self.json_requested = False
        self.add_argument("--json", action="store_true", help="結果を一つのJSONとして標準出力へ書く")
        # 読取り専用のCLIは書込み系の引数を持たせない（契約に無い引数を増やさない）。
        if write_options:
            self.add_argument("--dry-run", action="store_true", help=dry_run_help)
            self.add_argument("--output", help="結果JSONを書き出すファイル（dry-runでは書かない）")
            self.add_argument("--overwrite", action="store_true", help=overwrite_help)
            self.add_argument("--debug", action="store_true", help="失敗時にstack traceを標準エラーへ表示")

    # {
    #   責務: [parse_args: 解析に失敗してもJSON指定を判別できるようにする]
    #   処理: [1: 区切り--より前にjsonの指定または省略形があるか記録; 2: 通常の解析を行う]
    #   引数: [args: 引数列。Noneならsys.argv; namespace: 格納先]
    #   戻り値: [Namespace: 解析結果。誤りは終了コード2で終了]
    # }
    def parse_args(self, args=None, namespace=None):
        raw = list(sys.argv[1:] if args is None else args)
        if "--" in raw:
            raw = raw[: raw.index("--")]
        self.json_requested = any(len(item) > 2 and "--json".startswith(item) for item in raw)
        return super().parse_args(args, namespace)

    # {
    #   責務: [_print_message: --helpと引数誤りの文面を、出力先の文字コードで表せる形にして書く]
    #   処理: [1: 出力先がNoneなら標準エラーにする（argparseと同じ）; 2: 出力先で表せない文字だけをbackslashreplaceにして書く]
    #   引数: [message: 書く文面; file: 出力先のストリーム。Noneなら標準エラー]
    #   戻り値: [None: 出力先へ書く。空の文面なら何もしない]
    # }
    def _print_message(self, message, file=None):
        if not message:
            return
        stream = sys.stderr if file is None else file
        stream.write(to_console_text(message, getattr(stream, "encoding", None)))

    # {
    #   責務: [error: 引数誤りを指定の形式で報告する]
    #   処理: [1: JSON指定がなければargparseの既定表示にする; 2: 指定があれば失敗結果を出力して終了する]
    #   引数: [message: argparseの誤り内容]
    #   戻り値: [NoReturn: 終了コード2で終了する]
    # }
    def error(self, message: str):
        if not self.json_requested:
            super().error(message)
        result = CliResult(
            command=self.command,
            exit_code=ExitCode.USAGE,
            summary={"message": "引数に誤りがあります"},
            errors=[CliIssue("argument", "", "invalid-usage", message)],
        )
        emit(result, json_mode=True)
        raise SystemExit(int(ExitCode.USAGE))
