"""大备书库的封面和印章（Pillow 生成）。

用法：
  python3 tools/library/make_cover.py --fonts 字体文件夹 --title 论语 --author 孔子及其弟子 \
      --bg 1f6e8c,134b61 --out library/lunyu/cover.jpg
  python3 tools/library/make_cover.py --fonts 字体文件夹 --seal library/common/seal.png

字体文件夹里要有思源宋体（SourceHanSerifSC-Heavy.otf、-Light.otf，SIL OFL 1.1），
或者一个可变字体 SourceHanSerifSC-VF.ttf（同一个字体的可变版本，按字重取 Heavy、Light）。
同一套版式：上方"大备读书 · 公版书库"，竖排大字书名、竖排作者、红色"大备"印章、右下一道金色的光。
"""

import argparse
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 1200, 1800
SEAL_RED = (156, 43, 31)
CREAM = (239, 230, 210)


def hex_rgb(s):
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    """a、b 两个颜色按 t 混合（t=0 是 a）"""
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def font(fonts, weight, size):
    static = f"{fonts}/SourceHanSerifSC-{weight}.otf"
    if os.path.exists(static):
        return ImageFont.truetype(static, size)
    f = ImageFont.truetype(f"{fonts}/SourceHanSerifSC-VF.ttf", size)
    f.set_variation_by_name(weight)
    return f


def background(top, bottom, seed):
    rnd = random.Random(seed)
    img = Image.new("RGB", (W, H))
    px = img.load()
    for y in range(H):
        t = y / (H - 1)
        row = tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        for x in range(W):
            # 细密的织物纹理：竖线、横线各一层，加一点颗粒
            n = rnd.uniform(-5, 5)
            if x % 3 == 0:
                n += 2.2
            if y % 4 == 0:
                n -= 1.6
            px[x, y] = tuple(max(0, min(255, round(c + n))) for c in row)
    # 四周压暗
    vignette = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(vignette)
    for i in range(60):
        a = round(150 * (i / 60) ** 2)
        d.rectangle([i * 6, i * 9, W - i * 6, H - i * 9], outline=255 - a)
    vignette = vignette.filter(ImageFilter.GaussianBlur(80))
    # 压暗用底色本身的深色（不是黑）：亮色封面四周也是同一个色相，不发灰
    dark = Image.new("RGB", (W, H), tuple(round(c * 0.55) for c in bottom))
    return Image.composite(img, dark, vignette.point(lambda v: 200 + v * 55 // 255))


def gold_light(img):
    """右下角一道斜着的金色细光"""
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x0, y0, x1, y1 = W + 40, 1180, 560, H + 60
    steps = 400
    for i in range(steps):
        t = i / steps
        x = x0 + (x1 - x0) * t
        y = y0 + (y1 - y0) * t
        a = math.sin(math.pi * t) ** 1.5
        d.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(222, 186, 112, round(245 * a)))
    glow = layer.filter(ImageFilter.GaussianBlur(9))
    out = Image.alpha_composite(img.convert("RGBA"), glow)
    return Image.alpha_composite(out, layer)


def seal(size, fonts, text="大备", rough=True, seed=3):
    """红色方印，字是奶白色"""
    s = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(s)
    r = size * 0.06
    d.rounded_rectangle([0, 0, size - 1, size - 1], radius=r, fill=SEAL_RED + (255,))
    f = font(fonts, "Heavy", round(size * 0.36))
    bbox = d.textbbox((0, 0), text, font=f)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    d.text(((size - tw) / 2 - bbox[0], (size - th) / 2 - bbox[1]), text, font=f, fill=CREAM + (255,))
    if rough:
        # 印泥不均：边上随机缺几处，像盖出来的
        rnd = random.Random(seed)
        px = s.load()
        edge = max(2, size // 14)
        for _ in range(size * 3):
            x, y = rnd.randrange(size), rnd.randrange(size)
            if edge <= x < size - edge and edge <= y < size - edge:
                continue
            rr = rnd.choice([0, 1, 1, 2])
            for dx in range(-rr, rr + 1):
                for dy in range(-rr, rr + 1):
                    if 0 <= x + dx < size and 0 <= y + dy < size:
                        p = px[x + dx, y + dy]
                        px[x + dx, y + dy] = p[:3] + (round(p[3] * 0.15),)
    return s


def spaced(d, xy, text, f, fill, gap):
    x, y = xy
    for ch in text:
        d.text((x, y), ch, font=f, fill=fill)
        x += d.textlength(ch, font=f) + gap
    return x


def vertical(d, x, y, text, f, fill, gap):
    for ch in text:
        bbox = d.textbbox((0, 0), ch, font=f)
        w = bbox[2] - bbox[0]
        d.text((x - w / 2 - bbox[0], y - bbox[1]), ch, font=f, fill=fill)
        y += (bbox[3] - bbox[1]) + gap
    return y


def cover(args):
    top, bottom = (hex_rgb(c) for c in args.bg.split(","))
    img = background(top, bottom, seed=len(args.title))
    img = gold_light(img)
    d = ImageDraw.Draw(img)
    # 上方：大备读书 · 公版书库
    f = font(args.fonts, "Light", 30)
    label = "大备读书　·　公版书库"
    gap = 14
    width = sum(d.textlength(c, font=f) + gap for c in label) - gap
    spaced(d, ((W - width) / 2, 150), label, f, mix(CREAM, top, 0.35) + (255,), gap)
    # 竖排书名
    big = font(args.fonts, "Heavy", 236)
    end = vertical(d, 300, 430, args.title, big, CREAM + (255,), 36)
    # 竖排作者
    small = font(args.fonts, "Light", 46)
    vertical(d, 560, 470, args.author, small, mix(CREAM, top, 0.22) + (255,), 18)
    # 印章；底色本身偏红时印章会融进去：外面加一圈米白的边
    s = seal(132, args.fonts)
    x, y = 300 - 66, round(end + 40)
    if sum(abs(a - b) for a, b in zip(top, SEAL_RED)) < 120:
        ImageDraw.Draw(img).rounded_rectangle(
            [x - 7, y - 7, x + 132 + 6, y + 132 + 6], radius=12, outline=CREAM + (235,), width=3
        )
    img.alpha_composite(s, (x, y))
    img.convert("RGB").save(args.out, quality=86, optimize=True, progressive=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--fonts", required=True)
    ap.add_argument("--title")
    ap.add_argument("--author")
    ap.add_argument("--bg", default="1f6e8c,134b61")
    ap.add_argument("--out")
    ap.add_argument("--seal", help="只生成印章图片（PNG）")
    args = ap.parse_args()
    if args.seal:
        seal(240, args.fonts).save(args.seal, optimize=True)
    else:
        cover(args)


if __name__ == "__main__":
    main()
