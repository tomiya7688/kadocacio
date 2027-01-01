"""Command-line evaluation, generation, migration, and stress tools."""

import os

# どのツールもこのパッケージを先に読むため、pygameの起動文が標準出力のJSONを壊さないよう一括で抑止する。
os.environ.setdefault("PYGAME_HIDE_SUPPORT_PROMPT", "1")
