from __future__ import annotations

import json
from pathlib import Path

from scripts.core.paths import PROJECT_ROOT
from scripts.tools.cli_atomic_write import atomic_write_bytes
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_runner import ensure_output_separate, run_mutation


TEAMS_ROOT = PROJECT_ROOT / "teams"
TARGET_FOLDERS = ("kadoka_original_A", "kadoka_original_B", "kadoka_original_E")

ABBREVIATIONS = {
    "AOBA UNITED": "AOBA",
    "LOAD SPIn": "LOAD",
    "トルテポルテ": "トルテ",
    "京都パープルズ": "京都パ",
    "仙台フォレスト": "仙台フ",
    "信州アルプス": "信州ア",
    "北海スノーフォックス": "北海ス",
    "千葉マリナーズ": "千葉マ",
    "名古屋シャチホコ": "名古屋",
    "夕張kadoka_japan": "夕張K",
    "川崎ブルーギア": "川崎ブ",
    "広島レッドアロー": "広島レ",
    "東京メトロスター": "東京メ",
    "横浜ベイウイング": "横浜ベ",
    "浦和レッドギア": "浦和レ",
    "甲府グレープス": "甲府グ",
    "神戸ハーバーズ": "神戸ハ",
    "私立蜜柑山学園": "蜜柑山",
    "越後スワンズ": "越後ス",
    "金沢ゴールドリーフ": "金沢ゴ",
    "多摩グリーンズ": "多摩グ",
    "大宮オレンジライン": "大宮オ",
    "奈良ディアーズ": "奈良デ",
    "富山マウンテンズ": "富山マ",
    "山形チェリーズ": "山形チ",
    "岐阜リバーバンク": "岐阜リ",
    "岡山ピーチボーイズ": "岡山ピ",
    "徳島ブルータイド": "徳島ブ",
    "札幌ノースゲート": "札幌ノ",
    "栃木サンダーズ": "栃木サ",
    "水戸レイクサイド": "水戸レ",
    "湘南シーブリーズ": "湘南シ",
    "熊本ファイアーズ": "熊本フ",
    "琉球サンゴ": "琉球サ",
    "盛岡グラナイト": "盛岡グ",
    "相模原スターズ": "相模原",
    "福島ピーチブロッサム": "福島ピ",
    "秋田ライスフィールド": "秋田ラ",
    "群馬ホットスプリング": "群馬ホ",
    "静岡ティーリーフ": "静岡テ",
    "負けチーム": "負け",
}


def default_description(name: str, folder_name: str) -> str:
    if folder_name == "kadoka_original_A":
        return (
            f"{name}は、カドカルチョ・オリジナルAを主戦場とする上位クラブです。"
            "高い基礎能力を土台に、それぞれの選手タイプとチーム戦術を組み合わせて頂点を狙います。"
            "リーグ戦では一つの形に固執せず、対戦相手と試合展開に応じた判断力も見どころです。"
        )
    if folder_name == "kadoka_original_B":
        return (
            f"{name}は、カドカルチョ・オリジナルBから上位カテゴリーを目指すクラブです。"
            "発展途上の部分を抱えながらも、地域色のあるチーム作りと粘り強い試合運びを大切にしています。"
            "選手の成長や補強によって、シーズンごとに戦い方が変わっていく余地を持っています。"
        )
    return (
        f"{name}は、試合バランスやAI挙動の確認に使えるデバッグ向けチームです。"
        "能力差が大きい対戦や特殊なフォーメーションを検証するときの基準として利用できます。"
    )


# {
#   責務: [_save_metadata: 改行の形式を保ち、同じフォルダの一時ファイル経由でチームJSONを置き換える]
#   処理: [1: JSONの本文を作り、改行をline_endingに揃えてUTF-8のバイト列にする; 2: cli_atomic_writeで対象を置き換える（固定名の一時ファイルは使わない）]
#   引数: [path: 対象ファイル; payload: 書く内容; line_ending: 改行の形式]
#   戻り値: [None: 対象を置き換える。失敗はOSError]
# }
def _save_metadata(path: Path, payload: dict, line_ending: str) -> None:
    # JSONの文字列に生の改行は入らないので、置換は本文の改行だけに効く。
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    atomic_write_bytes(path, text.replace("\n", line_ending).encode("utf-8"))


# {
#   責務: [migrate: 対象フォルダのチームへ略称と紹介文を追加する]
#   処理: [1: 対象フォルダのJSONを名前順に読む; 2: 略称と紹介を補う; 3: 変化があれば記録し、dry-runでなければ置き換える]
#   引数: [dry_run: 書かずに計画だけ作る; teams_root: チームの親フォルダ。省略時はリポジトリのteams; progress: 任意の処理位置と対象の記録]
#   戻り値: [list: 変更した、または変更する予定のファイル。不正なJSONはValueError]
# }
def migrate(
    *, dry_run: bool = False, teams_root: Path | None = None, progress: CliProgress | None = None
) -> list[Path]:
    progress = progress or CliProgress()
    changed: list[Path] = []
    for folder_name in TARGET_FOLDERS:
        folder = (teams_root or TEAMS_ROOT) / folder_name
        for path in sorted(folder.glob("*.json"), key=lambda item: item.name.casefold()):
            progress.current = path
            raw = path.read_bytes()
            line_ending = "\r\n" if b"\r\n" in raw else "\n"
            payload = json.loads(raw.decode("utf-8-sig"))
            info = payload.setdefault("チーム情報", {})
            name = str(info.get("チーム名", path.stem))
            before = dict(info)
            info["チームの略称"] = ABBREVIATIONS.get(name, str(info.get("チームの略称", name[:3])))
            info.setdefault("チーム紹介", default_description(name, folder_name))
            if info == before:
                continue
            changed.append(path)
            if dry_run:
                progress.changed.append(path)
                continue
            progress.record_write(path, lambda: _save_metadata(path, payload, line_ending))
    return changed


# {
#   責務: [main: チーム紹介と略称の移行を共通契約で実行する]
#   処理: [1: 引数を解析; 2: 不在フォルダを警告にして移行を実行; 3: 結果を出力する]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [int: 終了コード]
# }
def main(argv: list[str] | None = None) -> int:
    parser = ContractArgumentParser(
        "migrate team-metadata", description="Add team introductions and regional abbreviations."
    )
    parser.add_argument("--teams-root", type=Path, default=TEAMS_ROOT, help="チームの親フォルダ")
    args = parser.parse_args(argv)

    # {
    #   責務: [operation: 移行を実行して要約を作る]
    #   処理: [1: 出力先が対象フォルダの中に無いことを確かめる; 2: 不在の対象フォルダを警告にする; 3: 移行を実行して件数と警告を返す]
    #   引数: [progress: 処理位置と対象の記録]
    #   戻り値: [tuple: 要約・説明・警告]
    # }
    def operation(progress: CliProgress):
        ensure_output_separate(args.output, [], folders=[args.teams_root / name for name in TARGET_FOLDERS])
        progress.output_checked = True
        warnings = [
            CliIssue("argument", str(args.teams_root / name), "missing-folder", "対象フォルダがありません")
            for name in TARGET_FOLDERS
            if not (args.teams_root / name).is_dir()
        ]
        changed = migrate(dry_run=args.dry_run, teams_root=args.teams_root, progress=progress)
        verb = "Would update" if args.dry_run else "Updated"
        return {}, f"{verb} {len(changed)} team files", warnings

    return run_mutation("migrate team-metadata", args, operation)


if __name__ == "__main__":
    raise SystemExit(main())
