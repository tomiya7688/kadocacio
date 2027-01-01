"""保存処理が一時ファイルを固定名にせず、既存の同名ファイルを壊さないことを確かめる試験。"""

import json
import os
import stat
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts.core.atomic_file import _attach_note, atomic_write_bytes, atomic_write_text
from scripts.league.league_manager import LeagueManager
from scripts.league.league_templates import DEFAULT_TEMPLATE_ID, save_template_payload
from scripts.team.team_data import discover_team_choices
from scripts.team.team_editor_data import save_editor_payload, update_team_file_references
from scripts.team.uniform_data import (
    UNIFORM_FORMAT,
    UNIFORM_VERSION,
    default_uniform,
    export_uniform,
    normalize_uniform,
)


# {
#   責務: [temporary_files: フォルダ内で一時ファイルとして残っている名前を返す]
#   処理: [1: 再帰的に.tmpで終わるファイルを集める; 2: 名前を並べて返す]
#   引数: [folder: 調べるフォルダ]
#   戻り値: [list[str]: 残っている一時ファイル名。無ければ空]
# }
def temporary_files(folder: Path) -> list[str]:
    return sorted(item.name for item in folder.rglob("*.tmp"))


# {
#   責務: [text_mode_bytes: 既定の改行変換を通ったときのバイト列を作る]
#   処理: [1: 改行をOSの改行へ置き換える; 2: UTF-8で符号化する]
#   引数: [text: 書く文字列]
#   戻り値: [bytes: 期待するバイト列]
# }
def text_mode_bytes(text: str) -> bytes:
    return text.replace("\n", os.linesep).encode("utf-8")


# {
#   責務: [AtomicFileCoreTests: 共通の置換処理が元の内容と権限を守ることを検証する]
#   フィールド: []
# }
class AtomicFileCoreTests(unittest.TestCase):
    # {
    #   責務: [setUp: 一時フォルダを作り終了時に削除する]
    #   処理: [1: 一時フォルダを作る; 2: 終了時の削除を登録する]
    #   引数: []
    #   戻り値: [None: folderを設定する]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    # {
    #   責務: [test_writes_new_file_with_plain_open_permission: 新規ファイルは普通のopenと同じ権限になる]
    #   処理: [1: 普通のopenで基準のファイルを作る; 2: 原子的な書込みで新規ファイルを作る; 3: 権限の数値を比べる]
    #   引数: []
    #   戻り値: [None: 権限が一致しないと失敗する]
    # }
    def test_writes_new_file_with_plain_open_permission(self):
        plain = self.folder / "plain.txt"
        with plain.open("w", encoding="utf-8"):
            pass
        target = self.folder / "new.txt"
        atomic_write_text(target, "内容")
        self.assertEqual(target.stat().st_mode & 0o777, plain.stat().st_mode & 0o777)
        self.assertEqual(temporary_files(self.folder), [])

    # {
    #   責務: [test_keeps_existing_mode: 既存ファイルの権限を置換後も保つ]
    #   処理: [1: 権限を640にした既存ファイルを作る; 2: 置換する; 3: 権限が640のままか確かめる]
    #   引数: []
    #   戻り値: [None: POSIXでのみ確かめる。Windowsでは飛ばす]
    # }
    @unittest.skipIf(os.name == "nt", "WindowsはPOSIXの権限ビットを持たない")
    def test_keeps_existing_mode(self):
        target = self.folder / "mode.txt"
        target.write_text("古い", encoding="utf-8")
        os.chmod(target, 0o640)
        atomic_write_bytes(target, b"new")
        self.assertEqual(target.stat().st_mode & 0o777, 0o640)

    # {
    #   責務: [test_failed_write_keeps_original_and_removes_temporary: 書込みの途中で失敗しても元の内容と一時ファイルを残さない]
    #   処理: [1: 既存ファイルを作る; 2: 書込み関数を途中で失敗させる; 3: 元の内容と一時ファイルの有無を確かめる]
    #   引数: []
    #   戻り値: [None: 例外の型と内容を確かめる]
    # }
    def test_failed_write_keeps_original_and_removes_temporary(self):
        target = self.folder / "keep.json"
        target.write_text("元の内容", encoding="utf-8")

        # {
        #   責務: [broken_writer: 書込みの途中で失敗させる差し替え]
        #   処理: [1: 半分だけ書く; 2: OSErrorを出す]
        #   引数: [handle: 書込み先; content: 書く内容]
        #   戻り値: [None: 失敗はOSError]
        # }
        def broken_writer(handle, content):
            handle.write(content[: len(content) // 2])
            raise OSError("書込みに失敗")

        with self.assertRaises(OSError):
            atomic_write_text(target, "新しい内容です", writer=broken_writer)
        self.assertEqual(target.read_text(encoding="utf-8"), "元の内容")
        self.assertEqual(temporary_files(self.folder), [])

    # {
    #   責務: [test_existing_fixed_temporary_name_is_not_overwritten: 固定名の.tmpの既存ファイルを壊さない]
    #   処理: [1: 同じ名前の.tmpに別の内容を置く; 2: 置換する; 3: .tmpの内容が残ることを確かめる]
    #   引数: []
    #   戻り値: [None: 内容が変わると失敗する]
    # }
    def test_existing_fixed_temporary_name_is_not_overwritten(self):
        target = self.folder / "data.json"
        decoy = self.folder / "data.json.tmp"
        decoy.write_text("残すべき内容", encoding="utf-8")
        atomic_write_text(target, "新しい内容")
        self.assertEqual(decoy.read_text(encoding="utf-8"), "残すべき内容")
        self.assertEqual(target.read_text(encoding="utf-8"), "新しい内容")

    # {
    #   責務: [test_skips_temporary_names_already_taken: 一意な名前が既に使われていても別の名前で一時ファイルを作る]
    #   処理: [1: 乱数の名前を固定して先頭の候補に既存ファイルを置く; 2: 書き込む; 3: 既存ファイルが残り対象が新しい内容になることを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_skips_temporary_names_already_taken(self):
        target = self.folder / "taken.txt"
        taken = self.folder / ".aaaa.tmp"
        taken.write_text("残すべき内容", encoding="utf-8")
        with patch("scripts.core.atomic_file.secrets.token_hex", side_effect=["aaaa", "bbbb"]):
            atomic_write_text(target, "新しい内容")
        self.assertEqual(taken.read_text(encoding="utf-8"), "残すべき内容")
        self.assertEqual(target.read_text(encoding="utf-8"), "新しい内容")

    # {
    #   責務: [test_temporary_name_is_shorter_than_long_target_name: 日本語80字の保存先名でも一時名が保存先名より短い]
    #   処理: [1: 日本語80字に.jsonを付けた保存先を用意する; 2: 書込み中にフォルダの名前を記録する; 3: 一時名が保存先名より短く、保存先名が255バイト以内であることを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_temporary_name_is_shorter_than_long_target_name(self):
        target = self.folder / ("あ" * 80 + ".json")
        seen: list[str] = []

        # {
        #   責務: [record_and_write: 書込み中の一時ファイル名を記録してから書く]
        #   処理: [1: 保存先以外のフォルダの名前を記録する; 2: 内容を書く]
        #   引数: [handle: 書込み先; content: 書く内容]
        #   戻り値: [None: 書込みを行う]
        # }
        def record_and_write(handle, content):
            seen.extend(item.name for item in self.folder.iterdir() if item != target)
            handle.write(content)

        atomic_write_text(target, "内容", writer=record_and_write)
        self.assertEqual(len(seen), 1)
        self.assertLess(len(seen[0].encode("utf-8")), len(target.name.encode("utf-8")))
        self.assertLessEqual(len(target.name.encode("utf-8")), 255)

    # {
    #   責務: [test_read_only_target_follows_os_rules: 読取専用の保存先への保存は、Windowsでは失敗しLinuxでは成功する]
    #   処理: [1: 読取専用の保存先を作り終了時に属性を戻す; 2: 保存する; 3: Windowsは元の例外と元の内容、Linuxは新しい内容を確かめ、一時ファイルが残らないことを確かめる]
    #   引数: []
    #   戻り値: [None: OSごとの期待と違えば失敗する]
    # }
    def test_read_only_target_follows_os_rules(self):
        target = self.folder / "readonly.txt"
        target.write_text("元の内容", encoding="utf-8")
        os.chmod(target, stat.S_IREAD)
        self.addCleanup(os.chmod, target, stat.S_IREAD | stat.S_IWRITE)
        if os.name == "nt":
            with self.assertRaises(PermissionError):
                atomic_write_text(target, "新しい内容")
            self.assertEqual(target.read_text(encoding="utf-8"), "元の内容")
        else:
            atomic_write_text(target, "新しい内容")
            self.assertEqual(target.read_text(encoding="utf-8"), "新しい内容")
        self.assertEqual(temporary_files(self.folder), [])

    # {
    #   責務: [test_original_exception_survives_failed_cleanup: 一時ファイルの後始末が失敗しても元の例外と元の内容を残す]
    #   処理: [1: 置換と一時ファイルの削除をそれぞれ失敗させる; 2: 保存する; 3: 元の例外が出ること、注記に残った一時ファイルの場所があること、元の内容が残ることを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_original_exception_survives_failed_cleanup(self):
        target = self.folder / "keep.txt"
        target.write_text("元の内容", encoding="utf-8")
        with (
            patch("os.replace", side_effect=PermissionError("元の例外")),
            patch.object(Path, "unlink", side_effect=OSError("後始末失敗")),
        ):
            with self.assertRaises(PermissionError) as caught:
                atomic_write_text(target, "新しい内容")
        self.assertEqual(str(caught.exception), "元の例外")
        # 注記はadd_noteがある版（3.11以降）でだけ付く。無い版でも元の例外が出ることは上の確認で保証する。
        if hasattr(caught.exception, "add_note"):
            self.assertIn("一時ファイルを消せませんでした", "\n".join(caught.exception.__notes__))
        self.assertEqual(target.read_text(encoding="utf-8"), "元の内容")

    # {
    #   責務: [test_exception_without_add_note_keeps_original: add_noteが無い例外でも元の例外を隠さない]
    #   処理: [1: add_noteを無効にした例外型で置換を失敗させる; 2: 後始末も失敗させる; 3: 元の例外型と内容が残ることを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_exception_without_add_note_keeps_original(self):
        class WithoutNote(PermissionError):
            add_note = None

        target = self.folder / "plain.txt"
        target.write_text("元の内容", encoding="utf-8")
        with (
            patch("os.replace", side_effect=WithoutNote("元の例外")),
            patch.object(Path, "unlink", side_effect=OSError("後始末失敗")),
        ):
            with self.assertRaises(WithoutNote) as caught:
                atomic_write_text(target, "新しい内容")
        self.assertEqual(str(caught.exception), "元の例外")
        self.assertEqual(target.read_text(encoding="utf-8"), "元の内容")

    # {
    #   責務: [test_attach_note_skips_when_add_note_missing: add_noteが無いオブジェクトへ注記を付けても失敗しない]
    #   処理: [1: add_noteを持たないオブジェクトへ注記を付ける; 2: 例外が出ないことを確かめる]
    #   引数: []
    #   戻り値: [None: 例外が出れば失敗する]
    # }
    def test_attach_note_skips_when_add_note_missing(self):
        _attach_note(object(), "注記")


# {
#   責務: [LeagueSaveAtomicTests: リーグのセーブ保存が固定名の一時ファイルを使わないことを検証する]
#   フィールド: []
# }
class LeagueSaveAtomicTests(unittest.TestCase):
    # {
    #   責務: [setUp: セーブ先とリーグ状態を一時フォルダへ向ける]
    #   処理: [1: 一時フォルダを作る; 2: セーブ先と状態ファイルを差し替える; 3: 終了時に元へ戻す]
    #   引数: []
    #   戻り値: [None: managerとsave_dirを設定する]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.save_dir = root / "league_save"
        for name, value in (
            ("scripts.league.league_manager.LEAGUE_STATE_PATH", root / "league_state.json"),
            ("scripts.league.league_manager.LEAGUE_SAVE_DIR", self.save_dir),
        ):
            patcher = patch(name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.manager = LeagueManager(discover_team_choices())
        self.target = self.manager.create_new_save("保存試験")
        self.manager.save_path = self.target

    # {
    #   責務: [test_fixed_temporary_name_is_not_overwritten: 既存のsave.json.tmpを消さずに保存する]
    #   処理: [1: 固定名の.tmpに別の内容を置く; 2: 保存する; 3: .tmpの内容が残ることを確かめる]
    #   引数: []
    #   戻り値: [None: 内容が変わると失敗する]
    # }
    def test_fixed_temporary_name_is_not_overwritten(self):
        decoy = self.target.with_suffix(".json.tmp")
        decoy.write_text("残すべき内容", encoding="utf-8")
        self.manager.save()
        self.assertEqual(self.manager.last_save_error, "")
        self.assertEqual(decoy.read_text(encoding="utf-8"), "残すべき内容")

    # {
    #   責務: [test_failed_replace_keeps_original_and_removes_temporary: 置換に失敗しても元のセーブと一時ファイルを残さない]
    #   処理: [1: 元の内容を読む; 2: 置換だけを失敗させる; 3: 保存エラーの記録と元の内容、一時ファイルの有無を確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_failed_replace_keeps_original_and_removes_temporary(self):
        original = self.target.read_bytes()
        self.manager.day = 999
        with patch("os.replace", side_effect=OSError("置換に失敗")):
            self.manager.save()
        self.assertIn("置換に失敗", self.manager.last_save_error)
        self.assertEqual(self.target.read_bytes(), original)
        self.assertEqual(temporary_files(self.save_dir), [])

    # {
    #   責務: [test_bytes_match_text_mode_output: 保存バイト列が既定の改行と末尾無しの従来形式と一致する]
    #   処理: [1: 保存後の状態から期待するバイト列を作る; 2: 実際のファイルと比べる]
    #   引数: []
    #   戻り値: [None: 一致しないと失敗する]
    # }
    def test_bytes_match_text_mode_output(self):
        self.manager.save()
        written = self.target.read_bytes()
        # 保存時刻などの値は毎回変わるため、読み直した内容を従来の書式で作り直して形式だけを比べる。
        expected = text_mode_bytes(json.dumps(json.loads(written.decode("utf-8")), ensure_ascii=False, indent=2))
        self.assertEqual(written, expected)


# {
#   責務: [TemplateAndUniformAtomicTests: テンプレートとユニフォームの保存を検証する]
#   フィールド: []
# }
class TemplateAndUniformAtomicTests(unittest.TestCase):
    # {
    #   責務: [setUp: 保存先を一時フォルダへ向ける]
    #   処理: [1: 一時フォルダを作る; 2: 終了時に削除を登録する]
    #   引数: []
    #   戻り値: [None: folderを設定する]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    # {
    #   責務: [test_template_fixed_temporary_name_and_bytes: テンプレートの固定名の.tmpを残し、バイト列を従来どおりにする]
    #   処理: [1: 既定テンプレートの.tmpに内容を置く; 2: 保存する; 3: .tmpが残りバイト列が一致することを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_template_fixed_temporary_name_and_bytes(self):
        target = self.folder / "default.json"
        decoy = self.folder / "default.json.tmp"
        decoy.write_text("残すべき内容", encoding="utf-8")
        save_template_payload(DEFAULT_TEMPLATE_ID, "試験", [], [], target, self.folder)
        self.assertEqual(decoy.read_text(encoding="utf-8"), "残すべき内容")
        expected = text_mode_bytes(
            json.dumps({"テンプレート名": "試験", "リーグ一覧": [], "トーナメント一覧": []}, ensure_ascii=False, indent=2)
        )
        self.assertEqual(target.read_bytes(), expected)

    # {
    #   責務: [test_template_failed_replace_leaves_no_temporary: テンプレートの置換失敗で一時ファイルを残さない]
    #   処理: [1: 置換だけを失敗させる; 2: 例外を確かめる; 3: 一時ファイルが無いことを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_template_failed_replace_leaves_no_temporary(self):
        target = self.folder / "default.json"
        with patch("os.replace", side_effect=OSError("置換に失敗")):
            with self.assertRaises(OSError):
                save_template_payload(DEFAULT_TEMPLATE_ID, "試験", [], [], target, self.folder)
        self.assertFalse(target.exists())
        self.assertEqual(temporary_files(self.folder), [])

    # {
    #   責務: [test_uniform_fixed_temporary_name_and_bytes: ユニフォームの固定名の.tmpを残し、バイト列を従来どおりにする]
    #   処理: [1: 出力先の.tmpに内容を置く; 2: 書き出す; 3: .tmpが残り、既定改行とJSON末尾を従来どおりにすることを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_uniform_fixed_temporary_name_and_bytes(self):
        uniform = default_uniform()
        with patch("scripts.team.uniform_data.UNIFORMS_DIR", self.folder):
            decoy = self.folder / "テスト.uniform.json.tmp"
            decoy.write_text("残すべき内容", encoding="utf-8")
            path = export_uniform(uniform, "テスト")
        self.assertEqual(decoy.read_text(encoding="utf-8"), "残すべき内容")
        payload = {"形式": UNIFORM_FORMAT, "バージョン": UNIFORM_VERSION, "ユニフォーム": normalize_uniform(uniform)}
        self.assertEqual(path.read_bytes(), text_mode_bytes(json.dumps(payload, ensure_ascii=False, indent=2) + "\n"))

    # {
    #   責務: [test_uniform_failed_replace_keeps_original: 既存のユニフォームへの置換が失敗しても元の内容と一時ファイルを残さない]
    #   処理: [1: 既存のユニフォームを書き出して元の内容を保存する; 2: 別の内容の置換だけを失敗させる; 3: 元の内容と一時ファイルの有無を確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_uniform_failed_replace_keeps_original(self):
        with patch("scripts.team.uniform_data.UNIFORMS_DIR", self.folder):
            path = export_uniform(default_uniform(), "テスト")
            original = path.read_bytes()
            changed = default_uniform()
            changed["パーツ"]["胸"][2][3] = "#ABCDEF"
            with patch("os.replace", side_effect=OSError("置換に失敗")):
                with self.assertRaises(OSError):
                    export_uniform(changed, "テスト")
        self.assertEqual(path.read_bytes(), original)
        self.assertEqual(temporary_files(self.folder), [])

    # {
    #   責務: [test_template_failed_replace_keeps_original: 既存のテンプレートへの置換が失敗しても元の内容と一時ファイルを残さない]
    #   処理: [1: 既存のテンプレートを保存して元の内容を控える; 2: 置換だけを失敗させて別の名前で保存する; 3: 元の内容と一時ファイルの有無を確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_template_failed_replace_keeps_original(self):
        target = self.folder / "default.json"
        save_template_payload(DEFAULT_TEMPLATE_ID, "試験", [], [], target, self.folder)
        original = target.read_bytes()
        with patch("os.replace", side_effect=OSError("置換に失敗")):
            with self.assertRaises(OSError):
                save_template_payload(DEFAULT_TEMPLATE_ID, "別の名前", [], [], target, self.folder)
        self.assertEqual(target.read_bytes(), original)
        self.assertEqual(temporary_files(self.folder), [])


# {
#   責務: [TeamFileAtomicTests: チームファイルの保存と参照更新が固定名の一時ファイルを使わないことを検証する]
#   フィールド: []
# }
class TeamFileAtomicTests(unittest.TestCase):
    # {
    #   責務: [setUp: チームとリーグの保存先を一時フォルダへ向ける]
    #   処理: [1: 一時フォルダを作る; 2: 対象の保存先を差し替える; 3: 終了時に元へ戻す]
    #   引数: []
    #   戻り値: [None: folderとteamsを設定する]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)
        self.teams = self.folder / "teams"
        self.teams.mkdir()
        names = {
            "TEAMS_DIR": self.teams,
            "LEAGUES_PATH": self.folder / "leagues.json",
            "LEAGUE_STATE_PATH": self.folder / "league_state.json",
            "LEAGUE_TEMPLATE_DIR": self.folder / "league_templates",
            "LEAGUE_SAVE_DIR": self.folder / "league_save",
        }
        for key, value in names.items():
            patcher = patch(f"scripts.team.team_editor_data.{key}", value)
            patcher.start()
            self.addCleanup(patcher.stop)
        # チームIDの採番がteam_dataのフォルダを読むため、そちらも一時フォルダへ向ける。
        patcher = patch("scripts.team.team_data.TEAMS_DIR", self.teams)
        patcher.start()
        self.addCleanup(patcher.stop)

    # {
    #   責務: [test_reference_update_keeps_fixed_temporary_and_writes_lf: 参照更新で固定名の.tmpを残し、LFと末尾改行で書く]
    #   処理: [1: leagues.jsonとその.tmpを置く; 2: 参照を更新する; 3: .tmpの内容とLFの末尾改行を確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_reference_update_keeps_fixed_temporary_and_writes_lf(self):
        target = self.folder / "leagues.json"
        target.write_text('{"id": "OLD"}', encoding="utf-8")
        decoy = self.folder / "leagues.json.tmp"
        decoy.write_text("残すべき内容", encoding="utf-8")
        update_team_file_references("OLD", "NEW")
        self.assertEqual(decoy.read_text(encoding="utf-8"), "残すべき内容")
        self.assertEqual(target.read_bytes(), b'{\n  "id": "NEW"\n}\n')

    # {
    #   責務: [test_reference_update_failure_keeps_original: 参照更新の置換が失敗しても元の内容と一時ファイルを残さない]
    #   処理: [1: 置換だけを失敗させる; 2: 元の内容が残るか確かめる; 3: 一時ファイルが無いことを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_reference_update_failure_keeps_original(self):
        target = self.folder / "leagues.json"
        target.write_text('{"id": "OLD"}', encoding="utf-8")
        with patch("os.replace", side_effect=OSError("置換に失敗")):
            update_team_file_references("OLD", "NEW")
        self.assertEqual(target.read_text(encoding="utf-8"), '{"id": "OLD"}')
        self.assertEqual(temporary_files(self.folder), [])

    # {
    #   責務: [test_editor_save_keeps_fixed_temporary_and_writes_lf: チーム保存で固定名の.tmpを残し、LFと末尾改行で書く]
    #   処理: [1: 保存先の名前の.tmpを置く; 2: 保存する; 3: .tmpの内容とLFの末尾改行を確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_editor_save_keeps_fixed_temporary_and_writes_lf(self):
        payload = {"チーム情報": {"チーム名": "テスト"}}
        decoy = self.teams / "テスト.json.tmp"
        decoy.write_text("残すべき内容", encoding="utf-8")
        path = save_editor_payload(payload)
        self.assertEqual(decoy.read_text(encoding="utf-8"), "残すべき内容")
        self.assertEqual(path.read_bytes(), (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))

    # {
    #   責務: [test_editor_save_failure_leaves_no_file: チーム保存の置換が失敗しても対象と一時ファイルを残さない]
    #   処理: [1: 置換だけを失敗させる; 2: 例外を確かめる; 3: 対象と一時ファイルが無いことを確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_editor_save_failure_leaves_no_file(self):
        payload = {"チーム情報": {"チーム名": "テスト"}}
        with patch("os.replace", side_effect=OSError("置換に失敗")):
            with self.assertRaises(OSError):
                save_editor_payload(payload)
        self.assertEqual(list(self.teams.iterdir()), [])

    # {
    #   責務: [test_editor_failed_replace_keeps_original: 既存のチームファイルへの上書きが失敗しても元の内容と一時ファイルを残さない]
    #   処理: [1: チームを1件保存して元の内容を控える; 2: 同じファイルへの上書きで置換だけを失敗させる; 3: 元の内容と一時ファイルの有無を確かめる]
    #   引数: []
    #   戻り値: [None: 条件を満たさないと失敗する]
    # }
    def test_editor_failed_replace_keeps_original(self):
        path = save_editor_payload({"チーム情報": {"チーム名": "テスト"}})
        original = path.read_bytes()
        changed = {"チーム情報": {"チーム名": "テスト", "監督名": "別の監督"}}
        with patch("os.replace", side_effect=OSError("置換に失敗")):
            with self.assertRaises(OSError):
                save_editor_payload(changed, source_path=path)
        self.assertEqual(path.read_bytes(), original)
        self.assertEqual(temporary_files(self.teams), [])


if __name__ == "__main__":
    unittest.main()
