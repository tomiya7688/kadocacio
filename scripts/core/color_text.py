"""色の文字列を読む処理（pygameに依存しない）。"""

from __future__ import annotations


# {
#   責務: [parse_hex_color: 「#RRGGBB」形式の文字列を RGB の3値へ変換する]
#   処理: [1: 前後の空白と先頭の#を除く; 2: 6文字でなければ既定色にする; 3: 2文字ずつ16進数として読む; 4: 読めなければ既定色にする]
#   引数: [value: 色の文字列（文字列以外は既定色）; fallback: 読めない時に返すRGBの3値]
#   戻り値: [tuple[int, int, int]: 読んだRGB。読めない時はfallback]
# }
def parse_hex_color(value: str, fallback: tuple[int, int, int]) -> tuple[int, int, int]:
    try:
        value = value.strip().lstrip("#")
        if len(value) != 6:
            return fallback
        return tuple(int(value[index : index + 2], 16) for index in (0, 2, 4))
    except (AttributeError, ValueError):
        return fallback
