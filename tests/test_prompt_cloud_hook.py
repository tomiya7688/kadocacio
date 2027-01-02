import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
HOOK = PROJECT_ROOT / ".claude" / "hooks" / "prompt_cloud.py"
HANDOFF_MARK = "[引き継ぎ]"
NEXT_MARK = "[自動読み替え]"
ALWAYS_MARK = "[常時ルール]"
MB = 1024 * 1024


def assistant_line(total_cache_read: int, sidechain: bool = False) -> str:
    """文脈の大きさ(合計)を指定してassistantの1行JSONを作る。"""
    return json.dumps(
        {
            "type": "assistant",
            "isSidechain": sidechain,
            "message": {
                "usage": {
                    "input_tokens": 0,
                    "cache_read_input_tokens": total_cache_read,
                    "cache_creation_input_tokens": 0,
                }
            },
        },
        ensure_ascii=False,
    )


def filler_line(size: int) -> str:
    """対象外の userの行を約 size バイトで作る。"""
    return json.dumps({"type": "user", "message": "x" * size}, ensure_ascii=False)


def run_hook(payload: object, env: dict | None = None) -> str:
    """フックを subprocess で起動し、標準出力の追加文脈を返す。env を渡すと子プロセスの環境変数にする。"""
    raw = payload if isinstance(payload, bytes) else json.dumps(payload, ensure_ascii=False).encode("utf-8")
    result = subprocess.run(
        [sys.executable, str(HOOK)],
        input=raw,
        capture_output=True,
        check=False,
        env=env,
    )
    if result.returncode != 0:
        raise AssertionError(result.stderr.decode("utf-8", "replace"))
    if not result.stdout.strip():
        return ""
    out = json.loads(result.stdout.decode("utf-8"))
    return out["hookSpecificOutput"]["additionalContext"]


class PromptCloudHookTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def write_transcript(self, lines: list[str], name: str = "session.jsonl") -> str:
        """行のリストを改行で繋いで会話記録を書き、そのパスを返す。"""
        path = self.dir / name
        path.write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
        return str(path)

    def test_over_limit_adds_handoff(self) -> None:
        path = self.write_transcript([assistant_line(300_001)])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertIn(ALWAYS_MARK, context)
        self.assertIn(HANDOFF_MARK, context)
        self.assertIn("約300kトークン", context)
        self.assertIn("上限300k", context)
        self.assertIn("リポジトリ名 Cloud 連番", context)

    def test_exact_limit_does_not_add_handoff(self) -> None:
        path = self.write_transcript([assistant_line(300_000)])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertIn(ALWAYS_MARK, context)
        self.assertNotIn(HANDOFF_MARK, context)

    def test_under_limit_does_not_add_handoff(self) -> None:
        path = self.write_transcript([assistant_line(100_000)])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertEqual(ALWAYS_MARK, context[: len(ALWAYS_MARK)])
        self.assertNotIn(HANDOFF_MARK, context)

    def test_sidechain_line_is_ignored(self) -> None:
        path = self.write_transcript([assistant_line(300_001), assistant_line(400_000, sidechain=True)])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertIn(HANDOFF_MARK, context)
        self.assertIn("約300kトークン", context)

    def test_sidechain_only_does_not_add_handoff(self) -> None:
        path = self.write_transcript([assistant_line(400_000, sidechain=True)])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertNotIn(HANDOFF_MARK, context)

    def test_broken_last_line_falls_back_to_previous(self) -> None:
        path = self.write_transcript([assistant_line(310_000), '{"type": "assistant", "message": {"usa'])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertIn(HANDOFF_MARK, context)
        self.assertIn("約310kトークン", context)

    def test_missing_usage_field_is_skipped(self) -> None:
        no_usage = json.dumps({"type": "assistant", "message": {"content": "hi"}})
        path = self.write_transcript([assistant_line(310_000), no_usage])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertIn("約310kトークン", context)

    def test_missing_file_is_ignored(self) -> None:
        missing = str(self.dir / "not-found.jsonl")
        context = run_hook({"prompt": "作業を続けて", "transcript_path": missing})
        self.assertIn(ALWAYS_MARK, context)
        self.assertNotIn(HANDOFF_MARK, context)

    def test_no_transcript_path_is_ignored(self) -> None:
        context = run_hook({"prompt": "作業を続けて"})
        self.assertIn(ALWAYS_MARK, context)
        self.assertNotIn(HANDOFF_MARK, context)

    def test_invalid_stdin_outputs_nothing(self) -> None:
        self.assertEqual("", run_hook(b"{not json"))

    def test_line_over_8mb_only_is_ignored(self) -> None:
        padding = "p" * (9 * MB)
        big = json.dumps(
            {
                "type": "assistant",
                "message": {
                    "note": padding,
                    "usage": {
                        "input_tokens": 1,
                        "cache_read_input_tokens": 400_000,
                        "cache_creation_input_tokens": 0,
                    },
                },
            }
        )
        path = self.write_transcript([big])
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertIn(ALWAYS_MARK, context)
        self.assertNotIn(HANDOFF_MARK, context)

    def test_match_beyond_first_chunk_is_found(self) -> None:
        # 末尾から約2MBの対象外行の手前に、大きい文脈の assistant 行を置く
        lines = [assistant_line(305_000)] + [filler_line(1000) for _ in range(2000)]
        path = self.write_transcript(lines)
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertIn(HANDOFF_MARK, context)
        self.assertIn("約305kトークン", context)

    def test_match_older_than_8mb_window_is_not_found(self) -> None:
        # 末尾の8MBより前にだけ大きい値がある場合は案内しない
        lines = [assistant_line(305_000)] + [filler_line(1000) for _ in range(9000)]
        path = self.write_transcript(lines)
        context = run_hook({"prompt": "作業を続けて", "transcript_path": path})
        self.assertNotIn(HANDOFF_MARK, context)

    def test_next_word_with_over_limit_adds_both(self) -> None:
        path = self.write_transcript([assistant_line(301_000)])
        context = run_hook({"prompt": "次", "transcript_path": path})
        self.assertIn(NEXT_MARK, context)
        self.assertIn(ALWAYS_MARK, context)
        self.assertIn(HANDOFF_MARK, context)

    def test_next_word_under_limit_adds_only_next(self) -> None:
        path = self.write_transcript([assistant_line(1_000)])
        context = run_hook({"prompt": "次", "transcript_path": path})
        self.assertIn(NEXT_MARK, context)
        self.assertNotIn(HANDOFF_MARK, context)

    def test_cp1252_stdout_still_outputs_japanese_json(self) -> None:
        """PYTHONIOENCODING=cp1252 で起動しても終了コード0で、JSONの追加文脈に日本語の案内が入ることを確かめる。"""
        path = self.write_transcript([assistant_line(301_000)])
        env = {**os.environ, "PYTHONIOENCODING": "cp1252"}
        context = run_hook({"prompt": "次", "transcript_path": path}, env=env)
        self.assertIn(NEXT_MARK, context)
        self.assertIn("次の指示を意味する", context)
        self.assertIn(HANDOFF_MARK, context)


if __name__ == "__main__":
    unittest.main()
