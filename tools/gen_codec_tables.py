#!/usr/bin/env python3
"""生成 GB18030 / Big5(CP950) 解码表 → lib/features/txt/codec/tables.g.dart

Dart 标准库没有 GBK / Big5 解码器。这里用 Python 自带的编解码器导出码表，
在 Dart 里做查表解码（可以在后台 Isolate 里运行，不依赖第三方包）。

用法：python3 tools/gen_codec_tables.py
"""
from __future__ import annotations

import base64
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "lib" / "features" / "txt" / "codec" / "tables.g.dart"

REPLACEMENT = 0xFFFD


def gb18030_two_byte() -> list[int]:
    """lead 0x81–0xFE × trail 0x40–0x7E, 0x80–0xFE（每个 lead 190 个），值为 UTF-16 码元。"""
    out = []
    for lead in range(0x81, 0xFF):
        for trail in list(range(0x40, 0x7F)) + list(range(0x80, 0xFF)):
            try:
                s = bytes([lead, trail]).decode("gb18030")
            except UnicodeDecodeError:
                s = "�"
            assert len(s) == 1 and ord(s) <= 0xFFFF, (lead, trail, s)
            out.append(ord(s))
    assert len(out) == 126 * 190
    return out


def gb18030_four_byte_ranges() -> list[tuple[int, int]]:
    """BMP 范围的四字节码：线性序号 0–39419 → Unicode，压缩成 (起始序号, 起始码点) 的连续段。"""
    ranges: list[tuple[int, int]] = []
    prev_cp = None
    linear = 0
    for b1 in range(0x81, 0x85):
        for b2 in range(0x30, 0x3A):
            for b3 in range(0x81, 0xFF):
                for b4 in range(0x30, 0x3A):
                    if linear >= 39420:
                        break
                    s = bytes([b1, b2, b3, b4]).decode("gb18030")
                    cp = ord(s)
                    if prev_cp is None or cp != prev_cp + 1:
                        ranges.append((linear, cp))
                    prev_cp = cp
                    linear += 1
    assert linear == 39420
    return ranges


def cp950_two_byte() -> list[int]:
    """lead 0x81–0xFE × trail 0x40–0x7E, 0xA1–0xFE（每个 lead 157 个）。CP950 是 Windows 上的 Big5。"""
    out = []
    for lead in range(0x81, 0xFF):
        for trail in list(range(0x40, 0x7F)) + list(range(0xA1, 0xFF)):
            try:
                s = bytes([lead, trail]).decode("cp950")
            except UnicodeDecodeError:
                s = "�"
            if len(s) != 1 or ord(s) > 0xFFFF:
                s = "�"
            out.append(ord(s))
    assert len(out) == 126 * 157
    return out


def b64_u16(values: list[int]) -> str:
    return base64.b64encode(struct.pack(f"<{len(values)}H", *values)).decode()


def b64_u32(values: list[int]) -> str:
    return base64.b64encode(struct.pack(f"<{len(values)}I", *values)).decode()


def chunk(s: str, width: int = 100) -> str:
    return "\n".join(f"  '{s[i:i + width]}'" for i in range(0, len(s), width))


def main() -> None:
    gb2 = gb18030_two_byte()
    gb4 = gb18030_four_byte_ranges()
    b5 = cp950_two_byte()
    flat = [v for pair in gb4 for v in pair]
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(f"""// 由 tools/gen_codec_tables.py 生成，不要手改。
// 数据来源：Python 标准库的 gb18030 / cp950 编解码器。

/// GB18030 双字节表：lead 0x81–0xFE × trail 0x40–0x7E,0x80–0xFE，UTF-16 码元，小端 base64。
const gb18030TwoByteB64 =
{chunk(b64_u16(gb2))};

/// GB18030 四字节（BMP 部分）连续段：[线性序号, 起始码点] × {len(gb4)}，uint32 小端 base64。
const gb18030FourByteRangesB64 =
{chunk(b64_u32(flat))};

/// CP950（Big5）双字节表：lead 0x81–0xFE × trail 0x40–0x7E,0xA1–0xFE。
const cp950TwoByteB64 =
{chunk(b64_u16(b5))};
""", encoding="utf-8")
    print(f"GB18030 双字节 {len(gb2)} 项，四字节段 {len(gb4)} 段；CP950 {len(b5)} 项 → {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
