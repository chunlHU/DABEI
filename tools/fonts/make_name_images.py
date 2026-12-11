#!/usr/bin/env python3
"""给"正文字体"页生成字体名小图：每种可下载的字体，用它自己写出它的名字。

字体还没下载时，页面上用这张图显示名字的样子；下载后改用真字体。
只是名字的图片，不含字体文件本身，安装包里多出来的只有几十 KB。

用法（需要 Pillow）：
    python3 tools/fonts/make_name_images.py <放字体文件的文件夹>

字体文件夹里放 lib/features/settings/reader_fonts.dart 里列的那些文件（文件名一致；
英文字体只要常规体，包里的子文件夹不要）；输出到 assets/fonts/names/<id>.png。
加了新字体后重新跑一次，没放进文件夹的字体跳过。
"""
import os
import re
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LIST = os.path.join(ROOT, 'lib/features/settings/reader_fonts.dart')
OUT = os.path.join(ROOT, 'assets/fonts/names')

# 页面上按 20 逻辑像素高显示：画成 3 倍，高分屏上也清楚
SIZE = 46
HEIGHT = 60


def fonts():
    src = open(LIST, encoding='utf-8').read()
    for m in re.finditer(
        r"ReaderFont\(\s*id: '(\w+)',\s*name: '([^']+)',.*?file: '([^']+)'", src, re.S
    ):
        yield m.groups()


def render(font_path, text):
    font = ImageFont.truetype(font_path, SIZE)
    left, top, right, bottom = font.getbbox(text)
    w = right - left + 4
    img = Image.new('LA', (w, HEIGHT), (0, 0))
    draw = ImageDraw.Draw(img)
    # 按字的实际墨迹上下居中：各字体的上下留白差得多，按基线对齐时有的偏上有的偏下
    y = (HEIGHT - (bottom - top)) / 2 - top
    draw.text((2 - left, y), text, font=font, fill=(0, 255))
    return img


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    font_dir = sys.argv[1]
    os.makedirs(OUT, exist_ok=True)
    for fid, name, file in fonts():
        path = os.path.join(font_dir, os.path.basename(file))
        if not os.path.exists(path):
            print(f'缺 {file}（{name}），跳过')
            continue
        out = os.path.join(OUT, f'{fid}.png')
        render(path, name).save(out, optimize=True)
        print(f'{name} → {os.path.relpath(out, ROOT)} {os.path.getsize(out)} B')


if __name__ == '__main__':
    main()
