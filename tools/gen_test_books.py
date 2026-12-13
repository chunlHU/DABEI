#!/usr/bin/env python3
"""大备读书 · 测试书生成器

所有正文都是用词库随机拼出来的合成文本，不含任何受版权保护的内容。
同一个参数多次运行生成的文件完全相同（固定随机种子），方便复现问题。

用法（在仓库根目录执行，需要 Python 3.9+，不依赖第三方库）：

  python3 tools/gen_test_books.py fixtures
      生成单元测试用的小样本到 test/fixtures/txt 和 test/fixtures/epub（提交到仓库）。
      每个样本旁边有一个 .expected.json，记录期望的编码、章节、广告行等。

  python3 tools/gen_test_books.py perf [--sizes 1,10,100,200,500] [--encodings gbk]
      生成性能测试用的大 TXT 到 build/test_books/（不提交到仓库）。

  python3 tools/gen_test_books.py epub [--image-sizes 50,100]
      生成性能测试用的大 EPUB（大量图片、3000 章）到 build/test_books/。

  python3 tools/gen_test_books.py pdf [--pdf-pages 12,300]
      生成英文双栏论文样式的 PDF（标题、摘要通栏，正文左右两栏，有跨栏的图框）到 build/test_books/，
      测 PDF 缩放、双栏切分用。文字用 PDF 自带的 Times 字体（不嵌入字体文件）。

  python3 tools/gen_test_books.py all
      以上全部。

把大文件放到手机上（需要 Android SDK 的 adb），再在书架点"导入书籍"从"下载"文件夹选择：
  adb push build/test_books/. /sdcard/Download/大备测试/
打开耗时、翻页帧率记录在 App 的"技术验证"页（书架右上角菜单）。
"""
from __future__ import annotations

import argparse
import json
import random
import struct
import sys
import time
import zipfile
import zlib
from pathlib import Path
from typing import Callable

ROOT = Path(__file__).resolve().parent.parent
FIXTURE_TXT_DIR = ROOT / "test" / "fixtures" / "txt"
FIXTURE_EPUB_DIR = ROOT / "test" / "fixtures" / "epub"
PERF_DIR = ROOT / "build" / "test_books"

# 编码键 → (Python 编解码器, BOM, 期望识别结果)
# GBK 文件期望识别为 gb18030（GB18030 兼容 GBK）。
ENCODINGS = {
    "utf-8": ("utf-8", b"", "utf-8"),
    "utf-8-bom": ("utf-8", b"\xef\xbb\xbf", "utf-8"),
    "utf-16le": ("utf-16-le", b"\xff\xfe", "utf-16le"),
    "utf-16be": ("utf-16-be", b"\xfe\xff", "utf-16be"),
    "gbk": ("gbk", b"", "gb18030"),
    "gb18030": ("gb18030", b"", "gb18030"),
    "big5": ("big5", b"", "big5"),
}

# ---------------------------------------------------------------------------
# 词库
# ---------------------------------------------------------------------------

SIMP = dict(
    names=["林远", "苏晚", "陈默", "叶知秋", "周明", "沈青禾", "顾长风", "许念", "江屿",
           "孟川", "白露", "程野", "秦歌", "温言"],
    places=["青石镇", "云岚山", "落霞城", "北境", "东海之滨", "书院", "客栈", "山门", "长街",
            "渡口", "旧宅", "药铺", "城隍庙", "码头"],
    nouns=["长剑", "灯火", "细雨", "古卷", "铜钱", "茶盏", "山风", "木门", "残阳", "月色",
           "石阶", "竹林", "马车", "信笺", "药炉", "棋局", "油纸伞", "旧书", "铜铃", "河水"],
    adjs=["远处的", "昏黄的", "冰冷的", "古老的", "安静的", "斑驳的", "熟悉的", "陌生的",
          "微凉的", "细碎的", "沉重的", "温热的"],
    verbs=["缓缓走过", "抬头望向", "轻轻放下", "默默看着", "握紧了", "推开了", "想起了",
           "收起了", "绕过了", "拾起了"],
    states=["沉默不语", "渐渐暗了下来", "没有一点声响", "像是在等什么人", "被风吹得摇晃",
            "慢慢冷了下去", "映着微弱的光"],
    connectors=["然而", "于是", "这时", "不久", "片刻之后", "不知过了多久", "忽然", "原来",
                "第二天清晨", "入夜以后"],
    says=["说道", "低声问道", "笑了笑说", "皱眉道", "叹了口气", "轻声道"],
    speeches=["这件事，你怎么看", "明天一早就出发", "我在这里等你", "你听，好像下雨了",
              "先别急，再等一等", "那封信还在吗", "走吧，天快黑了", "你还记得那年的事吗"],
    title_words=["风起", "夜雨", "旧信", "归途", "初雪", "故人", "惊变", "灯火", "残局", "离别",
                 "重逢", "暗流", "破晓", "长夜", "雾散", "回声", "远行", "心事", "余温", "入局"],
    stand="站在",
    book="青石镇旧事", author="大备读书测试", intro_label="内容简介：",
)

TRAD = dict(
    names=["林遠", "蘇晚", "陳默", "葉知秋", "周明", "沈青禾", "顧長風", "許念", "江嶼",
           "孟川", "白露", "程野", "秦歌", "溫言"],
    places=["青石鎮", "雲嵐山", "落霞城", "北境", "東海之濱", "書院", "客棧", "山門", "長街",
            "渡口", "舊宅", "藥鋪", "城隍廟", "碼頭"],
    nouns=["長劍", "燈火", "細雨", "古卷", "銅錢", "茶盞", "山風", "木門", "殘陽", "月色",
           "石階", "竹林", "馬車", "信箋", "藥爐", "棋局", "油紙傘", "舊書", "銅鈴", "河水"],
    adjs=["遠處的", "昏黃的", "冰冷的", "古老的", "安靜的", "斑駁的", "熟悉的", "陌生的",
          "微涼的", "細碎的", "沉重的", "溫熱的"],
    verbs=["緩緩走過", "抬頭望向", "輕輕放下", "默默看著", "握緊了", "推開了", "想起了",
           "收起了", "繞過了", "拾起了"],
    states=["沉默不語", "漸漸暗了下來", "沒有一點聲響", "像是在等什麼人", "被風吹得搖晃",
            "慢慢冷了下去", "映著微弱的光"],
    connectors=["然而", "於是", "這時", "不久", "片刻之後", "不知過了多久", "忽然", "原來",
                "第二天清晨", "入夜以後"],
    says=["說道", "低聲問道", "笑了笑說", "皺眉道", "嘆了口氣", "輕聲道"],
    speeches=["這件事，你怎麼看", "明天一早就出發", "我在這裡等你", "你聽，好像下雨了",
              "先別急，再等一等", "那封信還在嗎", "走吧，天快黑了", "你還記得那年的事嗎"],
    title_words=["風起", "夜雨", "舊信", "歸途", "初雪", "故人", "驚變", "燈火", "殘局", "離別",
                 "重逢", "暗流", "破曉", "長夜", "霧散", "回聲", "遠行", "心事", "餘溫", "入局"],
    stand="站在",
    book="青石鎮舊事", author="大備讀書測試", intro_label="內容簡介：",
)

EN = dict(
    subjects=["Anna", "The old man", "Tom", "The captain", "Mira", "A stranger", "The boy",
              "Her sister"],
    verbs=["walked toward", "looked at", "remembered", "opened", "waited by", "listened to",
           "closed", "followed"],
    objects=["the gate", "the river", "an old letter", "the lamp", "the quiet road",
             "the window", "a faded map", "the harbor"],
    tails=["in the rain.", "before dawn.", "without a word.", "for a long time.", "once again.",
           "as the bells rang.", "and smiled."],
    titles=["The River", "Old Letters", "The Harbor", "First Snow", "Night Rain", "The Road Home",
            "Echoes", "Daybreak"],
)

# 以 GB18030 四字节编码的字符（GBK 无法编码）：CJK 扩展 A 区汉字、欧元符号、表情
GB18030_ONLY = ["䶮", "㐀", "䴓", "€", "😀"]

CN_DIGITS = "零一二三四五六七八九"
FULLWIDTH = str.maketrans("0123456789", "０１２３４５６７８９")


def cn_num(n: int, zero: str = "零") -> str:
    """阿拉伯数字 → 中文数字：11→十一，101→一百零一，10010→一万零一十。"""
    if n == 0:
        return zero

    def below_10000(x: int, leading: bool) -> str:
        s = ""
        need_zero = False
        for power, unit in ((3, "千"), (2, "百"), (1, "十"), (0, "")):
            d = x // 10 ** power % 10
            if d == 0:
                if s:
                    need_zero = True
                continue
            if need_zero:
                s += zero
                need_zero = False
            digit = CN_DIGITS[d]
            if power == 1 and d == 1 and not s and leading:
                digit = ""
            s += digit + unit
        return s

    if n >= 10000:
        hi, lo = divmod(n, 10000)
        s = below_10000(hi, True) + "万"
        if lo:
            if lo < 1000:
                s += zero
            s += below_10000(lo, False)
        return s
    return below_10000(n, True)


# ---------------------------------------------------------------------------
# 文本生成
# ---------------------------------------------------------------------------

class TextGen:
    def __init__(self, rng: random.Random, lex: dict):
        self.r = rng
        self.lex = lex

    def _p(self, key: str) -> str:
        return self.r.choice(self.lex[key])

    def sentence(self) -> str:
        p = self._p
        k = self.r.randrange(6)
        if k == 0:
            return f"{p('names')}{p('verbs')}{p('adjs')}{p('nouns')}。"
        if k == 1:
            return f"{p('connectors')}，{p('names')}{p('verbs')}{p('places')}的{p('nouns')}。"
        if k == 2:
            return f"{p('adjs')}{p('nouns')}{p('states')}。"
        if k == 3:
            end = self.r.choice("。？！")
            return f"“{p('speeches')}{end}”{p('names')}{p('says')}。"
        if k == 4:
            return (f"{p('names')}{self.lex['stand']}{p('places')}，{p('verbs')}"
                    f"{p('adjs')}{p('nouns')}，{p('states')}。")
        return f"{p('places')}的{p('nouns')}{p('states')}，{p('names')}{p('verbs')}{p('nouns')}。"

    def paragraph(self, lo: int = 2, hi: int = 6) -> str:
        return "".join(self.sentence() for _ in range(self.r.randint(lo, hi)))

    def paragraphs(self, chars: int) -> list[str]:
        out, n = [], 0
        while n < chars:
            p = self.paragraph()
            out.append(p)
            n += len(p)
        return out

    def chapter_title(self) -> str:
        w = self._p("title_words")
        k = self.r.randrange(4)
        if k == 0:
            return f"{self._p('places')}{w}"
        if k == 1:
            return f"{w}（{self.r.choice('上中下')}）"
        return w


class EnTextGen:
    def __init__(self, rng: random.Random):
        self.r = rng

    def sentence(self) -> str:
        p = lambda k: self.r.choice(EN[k])  # noqa: E731
        return f"{p('subjects')} {p('verbs')} {p('objects')} {p('tails')}"

    def paragraph(self) -> str:
        return " ".join(self.sentence() for _ in range(self.r.randint(2, 5)))

    def paragraphs(self, chars: int) -> list[str]:
        out, n = [], 0
        while n < chars:
            p = self.paragraph()
            out.append(p)
            n += len(p)
        return out


# ---------------------------------------------------------------------------
# 广告与诱饵
# ---------------------------------------------------------------------------

def fake_domain(r: random.Random) -> str:
    letters = "".join(r.choice("abcdefghjkmnpqrstuvwxyz") for _ in range(r.randint(5, 8)))
    if r.random() < 0.4:
        letters += str(r.randint(1, 99))
    return letters


def ad_line(r: random.Random) -> tuple[str, str]:
    """返回 (广告文字, 规则类别)。规则类别：url / keyword。"""
    d = fake_domain(r)
    tld = r.choice(["com", "net", "cc", "org", "la", "info", "me"])
    qq = r.randint(10000000, 999999999)
    templates = [
        (f"最新章节请访问：www.{d}.{tld}", "url"),
        (f"天才一秒记住本站地址：{d}.{tld}", "url"),
        (f"手机用户请浏览 m.{d}.{tld} 阅读，更优质的阅读体验。", "url"),
        (f"本书由{r.choice(['云间', '墨香', '拾页'])}书屋整理，更多好书请访问 {d}.{tld}", "url"),
        (f"www点{d}点com 最快更新，无弹窗广告", "url"),
        (f"加入书友QQ群：{qq}，获取最新更新", "keyword"),
        (f"关注微信公众号【{r.choice(['书荒救星', '夜读小站', '好书推送'])}】，回复书名免费阅读全本", "keyword"),
        ("最新章节请百度搜索本书书名+小说网", "keyword"),
    ]
    return r.choice(templates)


def inline_ad(r: random.Random) -> str:
    d = fake_domain(r)
    return r.choice([
        f"（最新章节请访问 www.{d}.com）",
        f"【手机阅读 m.{d}.cc】",
        f"一秒记住【{d}.net】，精彩小说无弹窗免费阅读！",
    ])


# 看起来像广告、但属于正文的句子，净化时必须保留
KEEP_TRAPS = [
    "“你把网址发给我。”苏晚说。",
    "他打开手机，看到了“最新章节”四个字，却没有点进去。",
    "书院新开了一个公众号，每天推送一篇旧文章，林远偶尔会翻一翻。",
    "那一年，QQ还是最流行的聊天工具，他在群里认识了很多朋友。",
    "她把那张月票夹在书页之间，说是留个纪念。",
    "“求推荐？”程野笑着摇头，“我可不求人。”",
    "书架上整理好的旧书，按年份一字排开。",
    "他在信里写道：请访问城东的药铺，那里有人等你。",
]


# ---------------------------------------------------------------------------
# TXT 构建器
# ---------------------------------------------------------------------------

class TxtBuilder:
    def __init__(self, enc_key: str, newline: str = "\r\n", trailing_newline: bool = True):
        self.enc_key = enc_key
        self.codec, self.bom, self.detect = ENCODINGS[enc_key]
        self.nl = newline
        self.trailing_newline = trailing_newline
        self.lines: list[str] = []
        self.tags: list[dict] = []

    def add(self, text: str = "", **tag) -> int:
        self.lines.append(text)
        self.tags.append(tag)
        return len(self.lines)

    def blank(self, n: int = 1) -> None:
        for _ in range(n):
            self.add("")

    def paragraph(self, text: str, indent: str = "　　", wrap: int | None = None,
                  clean: str | None = None, **tag) -> None:
        """添加一个段落。clean 为整理排版后期望得到的段落文字（默认等于 text）。"""
        full = indent + text
        para = text if clean is None else clean
        if not wrap:
            self.add(full, para=para, **tag)
            return
        chunks = [full[i:i + wrap] for i in range(0, len(full), wrap)]
        self.add(chunks[0], para=para, **tag)
        for c in chunks[1:]:
            self.add(c)

    def body(self, gen, chars: int, indent: str = "　　", blank_between: bool = False,
             wrap: int | None = None) -> None:
        for p in gen.paragraphs(chars):
            self.paragraph(p, indent=indent, wrap=wrap)
            if blank_between:
                self.blank()

    def header(self, lex: dict) -> None:
        """书名、作者、简介——出现在第一章之前，不属于任何章节。"""
        self.add(f"《{lex['book']}》")
        self.add(f"作者：{lex['author']}")
        self.add(lex["intro_label"])
        self.blank()

    def build(self) -> tuple[bytes, list[int]]:
        out = [self.bom]
        offsets = []
        pos = len(self.bom)
        last = len(self.lines) - 1
        for i, line in enumerate(self.lines):
            offsets.append(pos)
            nl = self.nl if (i < last or self.trailing_newline) else ""
            b = (line + nl).encode(self.codec)  # strict：词库中不能出现目标编码无法表示的字
            out.append(b)
            pos += len(b)
        return b"".join(out), offsets


def collect_expected(b: TxtBuilder, data: bytes, offsets: list[int]) -> dict:
    chapters, ads, keep, distractors, paras = [], [], [], [], []
    for i, (line, tag) in enumerate(zip(b.lines, b.tags)):
        if not tag:
            continue
        no, off = i + 1, offsets[i]
        if "chapter" in tag:
            title = line.strip()
            chapters.append({"title": title, "level": tag["chapter"], "line": no, "offset": off})
            # 自检：偏移量处解码出来的确实是标题
            seg = data[off:off + len(line.encode(b.codec))].decode(b.codec)
            assert seg.strip() == title, (seg, title)
        if "ad" in tag:
            ads.append({"line": no, "offset": off, "length": len(line.encode(b.codec)),
                        "text": line.strip(), "kind": "line", "rule": tag["ad"]})
        if "ad_inline" in tag:
            ad = tag["ad_inline"]
            ads.append({"line": no, "offset": off, "text": ad, "kind": "inline", "rule": "url",
                        "clean": line.replace(ad, "").strip()})
        if "keep" in tag:
            keep.append({"line": no, "text": line.strip()})
        if "distractor" in tag:
            distractors.append({"line": no, "text": line.strip()})
        if "para" in tag:
            paras.append(tag["para"])
    return {"chapters": chapters, "ads": ads, "keep": keep, "distractors": distractors,
            "paragraphs": paras}


# ---------------------------------------------------------------------------
# TXT 单元测试样本
# ---------------------------------------------------------------------------

FIXTURES: list[tuple[str, str, str, Callable]] = []


def fixture(name: str, enc: str, newline: str = "\r\n"):
    def deco(fn):
        FIXTURES.append((name, enc, newline, fn))
        return fn
    return deco


def std_book(b: TxtBuilder, gen, n: int, number: Callable[[int], str], unit: str = "章",
             lo: int = 250, hi: int = 700, blank_after_title: bool = True,
             title_indent: str = "", blank_between: bool = False) -> None:
    for i in range(1, n + 1):
        b.add(f"{title_indent}第{number(i)}{unit} {gen.chapter_title()}", chapter=2)
        if blank_after_title:
            b.blank()
        b.body(gen, gen.r.randint(lo, hi), blank_between=blank_between)
        b.blank()


@fixture("std_arabic_utf8", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    b.paragraph(gen.paragraph())
    b.blank()
    std_book(b, gen, 60, str)
    return "标准“第N章 标题”（阿拉伯数字），UTF-8 无 BOM，LF 换行，开头有书名/作者/简介", {}


@fixture("std_chinese_gbk", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    std_book(b, gen, 130, cn_num, lo=200, hi=500)
    return "标准“第一章”中文数字（含十一、一百零一、一百一十等），GBK，CRLF 换行", {}


@fixture("std_chinese_utf8_bom", "utf-8-bom")
def _(b, r):
    gen = TextGen(r, SIMP)
    std_book(b, gen, 40, cn_num, title_indent="　　")
    return "中文数字章节、标题前带全角缩进，UTF-8 带 BOM", {}


@fixture("gb18030_ext_chars", "gb18030")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    for i in range(1, 31):
        b.add(f"第{cn_num(i)}章 {gen.chapter_title()}", chapter=2)
        b.blank()
        paras = gen.paragraphs(r.randint(250, 600))
        # 插入只有 GB18030 能编码的字符（GBK 编不了）
        paras[0] = f"刘{r.choice(GB18030_ONLY)}{paras[0]}"
        for p in paras:
            b.paragraph(p)
        b.blank()
    return "GB18030 独有字符（扩展 A 区汉字、€、表情），用 GBK 解码会出错", {}


@fixture("utf16le_bom", "utf-16le")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    std_book(b, gen, 30, cn_num)
    return "UTF-16LE 带 BOM", {}


@fixture("utf16be_bom", "utf-16be")
def _(b, r):
    gen = TextGen(r, SIMP)
    std_book(b, gen, 30, str)
    return "UTF-16BE 带 BOM", {}


@fixture("big5_traditional", "big5")
def _(b, r):
    gen = TextGen(r, TRAD)
    b.header(TRAD)
    std_book(b, gen, 30, cn_num)
    return "繁体中文，Big5 编码", {}


@fixture("volumes_continuous", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    n = 0
    for v in range(1, 5):
        b.add(f"第{cn_num(v)}卷 {gen.chapter_title()}", chapter=1)
        b.blank()
        for _ in range(15):
            n += 1
            b.add(f"第{cn_num(n)}章 {gen.chapter_title()}", chapter=2)
            b.blank()
            b.body(gen, r.randint(250, 600))
            b.blank()
    return "卷 / 章两级目录（第X卷 + 第X章），章节序号跨卷连续", {}


@fixture("volumes_restart", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    for v in range(1, 4):
        b.add(f"第{cn_num(v)}部 {gen.chapter_title()}", chapter=1)
        b.blank()
        for i in range(1, 13):
            b.add(f"第{cn_num(i)}节 {gen.chapter_title()}", chapter=2)
            b.blank()
            b.body(gen, r.randint(250, 600))
            b.blank()
    return "两级目录（第X部 + 第X节），每部重新从第一节开始编号（序号连续性检查不能误删）", {}


@fixture("hui_classic", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(1, 41):
        a = f"{r.choice(SIMP['names'])}{r.choice(['夜访', '独守', '初到', '辞别'])}{r.choice(SIMP['places'])}"
        c = f"{r.choice(SIMP['names'])}{r.choice(['巧解', '误入', '重返', '智破'])}{r.choice(SIMP['places'])}"
        b.add(f"第{cn_num(i)}回　{a}　{c}", chapter=2)
        b.body(gen, r.randint(300, 700))
        b.blank()
    return "章回体“第X回　上联　下联”，标题内含全角空格，标题后无空行", {}


@fixture("special_sections_a", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.add("楔子", chapter=2)
    b.body(gen, 400)
    b.blank()
    std_book(b, gen, 20, cn_num)
    for t in ["尾声", f"番外一 {gen.chapter_title()}", f"番外二 {gen.chapter_title()}", "后记", "完本感言"]:
        b.add(t, chapter=2)
        b.blank()
        b.body(gen, r.randint(200, 500))
        b.blank()
    return "特殊章节：楔子、尾声、番外一/二、后记、完本感言", {}


@fixture("special_sections_b", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    for t in ["前言", f"序章 {gen.chapter_title()}"]:
        b.add(t, chapter=2)
        b.blank()
        b.body(gen, r.randint(200, 500))
        b.blank()
    std_book(b, gen, 20, str)
    b.add(f"终章 {gen.chapter_title()}", chapter=2)
    b.blank()
    b.body(gen, 400)
    return "特殊章节：前言、序章、终章；文件末尾没有换行符", {"_no_trailing_newline": True}


@fixture("english_chapters", "utf-8", "\n")
def _(b, r):
    gen = EnTextGen(r)
    b.add("The Quiet Road")
    b.add("by Test Author")
    b.blank()
    for i in range(1, 26):
        k = i % 3
        title = f"Chapter {i}" if k == 0 else (f"Chapter {i}: {r.choice(EN['titles'])}" if k == 1 else f"CHAPTER {i}")
        b.add(title, chapter=2)
        b.blank()
        b.body(gen, r.randint(600, 1500), indent="", blank_between=True)
    return "英文书：Chapter N / Chapter N: Title / CHAPTER N", {}


@fixture("no_chapters", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.body(gen, 60000)
    return "完全没有章节标题（约 6 万字），应按约 1 万字切成“第 N 节”", {"_fallback": True}


@fixture("few_chapters_long", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in (1, 2):
        b.add(f"第{cn_num(i)}章 {gen.chapter_title()}", title_line=True)
        b.body(gen, 35000)
    return "只识别出 2 个章节（少于 3 个），应走兜底：按约 1 万字切分", {"_fallback": True}


@fixture("tiny_gbk", "gbk", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.paragraph(gen.paragraph(4, 6))
    return "极短的 GBK 文件（一段话），编码识别的样本很少", {"_fallback": True}


@fixture("empty_file", "utf-8", "\n")
def _(b, r):
    return "空文件（0 字节），导入和打开都不能崩溃", {"_fallback": True, "_empty": True}


@fixture("hard_wrap_30", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(1, 26):
        b.add(f"第{cn_num(i)}章 {gen.chapter_title()}", chapter=2)
        b.body(gen, r.randint(400, 900), wrap=30)
        b.blank()
    return "每行固定 30 字硬换行（段首有全角缩进），应合并成正常段落", {"_hard_wrap": 30}


@fixture("hard_wrap_35_noindent", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(1, 21):
        b.add(f"第{i}章 {gen.chapter_title()}", chapter=2)
        b.blank()
        b.body(gen, r.randint(400, 900), indent="", wrap=35, blank_between=True)
    return "每行固定 35 字硬换行、段首无缩进、段落之间用空行分隔", {"_hard_wrap": 35}


@fixture("messy_whitespace", "utf-8", "\r\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    indents = ["", "  ", "    ", "　　", "\t", " 　"]
    for i in range(1, 21):
        b.add(f"{r.choice(['', '  ', '　'])}第{cn_num(i)}章 {gen.chapter_title()}{r.choice(['', '  ', '　'])}",
              chapter=2)
        b.blank(r.randint(0, 3))
        for p in gen.paragraphs(r.randint(300, 700)):
            b.paragraph(p + r.choice(["", " ", "  ", "　"]), indent=r.choice(indents), clean=p)
            b.blank(r.choice([0, 0, 1, 2, 3]))
    return "空行数量混乱、缩进混用（半角空格/全角空格/Tab/无缩进）、行尾多余空格", {}


@fixture("title_variants", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    fmts = [
        lambda n, t: f"第{n:03d}章 {t}",
        lambda n, t: f"第{str(n).translate(FULLWIDTH)}章 {t}",
        lambda n, t: f"第{cn_num(n)}章：{t}",
        lambda n, t: f"第{cn_num(n)}章{t}",
        lambda n, t: f"第{n}章　{t}",
        lambda n, t: f"第{cn_num(n)}章 {t}！",
        lambda n, t: f"第{n}章 {t}？",
        lambda n, t: f"第{cn_num(n)}章",
    ]
    for i in range(1, 33):
        b.add(fmts[(i - 1) % len(fmts)](i, gen.chapter_title()), chapter=2)
        b.blank()
        b.body(gen, r.randint(250, 600))
        b.blank()
    return ("标题格式混用：第001章、全角数字第１２章、冒号、无空格、全角空格、"
            "以！？结尾（不能被当成正文过滤掉）、只有“第X章”没有标题名"), {}


@fixture("volumes_side_named", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    b.add("　　内容标签：古代 架空")
    b.blank(3)
    n = 0
    for side in ("上", "下"):
        b.add(f"{side}卷·{gen.chapter_title()}", chapter=1)
        b.blank(4)
        for _ in range(14):
            n += 1
            t = gen.chapter_title()
            # 句号结尾、对白式（后引号结尾）的章名：序号后面有空格，照样是标题
            title = [f"第{n}章 {t}", f"第{n}章 {t}。", f"第{n}章 “{t}，{t}。”"][n % 3]
            b.add(title, chapter=2)
            b.blank()
            b.body(gen, r.randint(250, 600), blank_between=True)
            b.blank()
    n += 1
    b.add(f"第{n}章 番外 新年1-3", chapter=2)
    b.blank()
    for k in range(1, 4):
        b.add(str(k), chapter=3)  # 番外里单独一行的 1、2、3：这一章的小节
        b.blank()
        b.body(gen, r.randint(200, 400), blank_between=True)
    b.add("　　他把要买的东西写在纸上：")
    for k, w in enumerate(["米", "面", "灯油"], 1):
        b.add(f"{k} {w}", distractor=True)  # 一行挨一行的编号列表，不是小节
    b.body(gen, 200)
    return ("“上卷·名称”“下卷·名称”两卷；章名以句号、后引号结尾；"
            "番外一章里单独一行的 1、2、3 是小节，紧挨着的编号列表不是"), {}


@fixture("prologue_volumes", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    b.blank(2)
    # 引子下一行紧跟“第1章 名称”：引子是前几章的总题，当作卷
    b.add(f"引子 {gen.chapter_title()}", chapter=1)
    n = 0

    def chapters(k: int) -> None:
        nonlocal n
        for _ in range(k):
            n += 1
            b.add(f"第{n}章 {gen.chapter_title()}", chapter=2)
            b.body(gen, r.randint(250, 600))
            b.blank()

    chapters(4)
    for v in range(1, 3):
        b.add(f"卷{cn_num(v)} {gen.chapter_title()}", chapter=1)
        b.blank()
        chapters(5)
    b.add("　　番外不定期更新=w=", distractor=True)
    # “尾声 名称”下一行是光秃秃的“第N章”：合成一章，标题取尾声
    b.add(f"尾声 {gen.chapter_title()}", chapter=2)
    n += 1
    b.add(f"第{n}章", distractor=True)
    b.body(gen, r.randint(250, 600))
    b.blank()
    n += 1
    b.add(f"第{n}章 新番外一 {gen.chapter_title()}", chapter=2)
    for k in range(1, 4):
        b.add(f"（{cn_num(k)}）", chapter=3)
        b.body(gen, r.randint(200, 400))
    b.add("番外完=w=下一篇文见", distractor=True)
    b.blank()
    return ("“引子 名称”紧跟第1章时当作卷；“卷一 名称”；尾声下面一行光秃秃的“第N章”合并；"
            "番外章里的（一）（二）（三）是小节；“番外不定期更新”“番外完”不是标题"), {}


@fixture("bare_volumes_sandwich", "utf-8-bom")
def _(b, r):
    gen = TextGen(r, SIMP)
    b.header(SIMP)
    b.blank(4)
    b.add("第1章 序章", chapter=2)
    b.blank()
    b.body(gen, r.randint(250, 600), blank_between=True)
    n = 1
    for v in range(1, 4):
        b.add(f"卷{cn_num(v)}", chapter=1)  # 单独一行的“卷一”
        b.blank(3)
        for _ in range(6):
            n += 1
            b.add(f"第{n}章 {gen.chapter_title()}", chapter=2)
            b.blank()
            b.body(gen, r.randint(250, 600), blank_between=True)
            b.blank()
    n += 1
    b.add(f"第{n}章 番外一+番外二", chapter=2)
    b.blank()
    b.body(gen, r.randint(300, 500), blank_between=True)
    b.add("番外二", chapter=3)  # 夹在第 N 章和第 N+1 章中间：是这一章里的一节
    b.blank()
    b.body(gen, r.randint(300, 500), blank_between=True)
    n += 1
    b.add(f"第{n}章 番外三", chapter=2)
    b.blank()
    b.body(gen, r.randint(300, 500), blank_between=True)
    return "单独一行的“卷一”“卷二”；两章之间的“番外二”是上一章的小节", {}


@fixture("bare_numbers", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    n = 0
    for v in range(1, 3):
        b.add(f"卷{cn_num(v)}", chapter=1)
        b.blank()
        for _ in range(8):
            n += 1
            b.add(f"{n:03d}" if v == 1 else str(n), chapter=2)  # 只有数字的章节标题
            b.blank()
            b.body(gen, r.randint(250, 600), blank_between=True)
            b.blank()
    return "章节标题只有数字（001、002……9、10），外面套着“卷一”“卷二”", {}


@fixture("numbers_large", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(995, 1013):
        num = cn_num(i, zero="〇" if i % 2 else "零")
        b.add(f"第{num}章 {gen.chapter_title()}", chapter=2)
        b.blank()
        b.body(gen, r.randint(250, 600))
        b.blank()
    for i in range(1013, 1021):
        b.add(f"第{i}章 {gen.chapter_title()}", chapter=2)
        b.blank()
        b.body(gen, r.randint(250, 600))
        b.blank()
    return "从第九百九十五章开始（分卷下载的后半部），零/〇 混用，后半段改用阿拉伯数字", {}


@fixture("numbered_only", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(1, 26):
        b.add(f"{i}{r.choice(['、', '. ', ' '])}{gen.chapter_title()}", chapter=2)
        b.blank()
        b.body(gen, r.randint(300, 700))
        b.blank()
    return "只有纯数字标题（1、标题 / 2. 标题 / 3 标题），低置信度的兜底规则", {}


@fixture("distractors", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    traps = [
        "　　第三章讲的是一个关于渡口的故事，他读了很多遍，却始终没有读懂结尾。",
        "　　第二节课结束后，林远一个人去了书院。",
        "　　他翻到第五章，那里夹着一片干枯的叶子。",
        "　　“第五章呢？”苏晚问。",
        "　　第一集的内容他早就忘了，只记得开头下着雨。",
    ]
    for i in range(1, 41):
        b.add(f"第{cn_num(i)}章 {gen.chapter_title()}", chapter=2)
        b.blank()
        paras = gen.paragraphs(r.randint(300, 700))
        for j, p in enumerate(paras):
            b.paragraph(p)
            if j == 0 and i % 4 == 0:
                b.add(traps[(i // 4) % len(traps)], distractor=True)
        if i == 25:
            b.add("第三章", distractor=True)  # 正文里单独一行的“第三章”，序号倒退
            b.body(gen, 200)
        if i == 12:
            b.add("第一百章 终局", distractor=True)  # 序号突然跳到一百
            b.body(gen, 200)
        b.blank()
    return "正文中出现“第三章”等字样的干扰行（行首、行内、单独成行、序号跳跃），都不能当成章节", {}


@fixture("toc_at_start", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    titles = [f"第{cn_num(i)}章 {gen.chapter_title()}" for i in range(1, 31)]
    b.header(SIMP)
    b.add("目录")
    for t in titles:
        b.add(t, distractor=True)
    b.blank(2)
    for t in titles:
        b.add(t, chapter=2)
        b.blank()
        b.body(gen, r.randint(250, 600))
        b.blank()
    return "开头有一份目录页（列出全部章节标题），目录页的标题不能当成章节", {}


@fixture("duplicate_titles", "utf-8", "\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(1, 31):
        t = f"第{cn_num(i)}章 {gen.chapter_title()}"
        b.add(t, chapter=2)
        b.blank()
        b.add(t, distractor=True)  # 重复的标题行，应合并到同一章
        b.blank()
        b.body(gen, r.randint(250, 600))
        b.blank()
    return "每章标题重复出现两次（常见于网文 TXT），应合并为一章，章节起点取第一次出现的位置", {}


@fixture("ads_injected", "utf-8", "\r\n")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(1, 41):
        b.add(f"第{cn_num(i)}章 {gen.chapter_title()}", chapter=2)
        b.blank()
        paras = gen.paragraphs(r.randint(400, 800))
        ad_slots = set(r.sample(range(len(paras)), min(2, len(paras))))
        for j, p in enumerate(paras):
            if i % 8 == 0 and j == 1:
                ad = inline_ad(r)
                b.paragraph(p + ad, ad_inline=ad)
            else:
                b.paragraph(p)
            if j in ad_slots:
                text, rule = ad_line(r)
                b.add(text, ad=rule)
            if i % 5 == 0 and j == 0:
                b.paragraph(KEEP_TRAPS[(i // 5) % len(KEEP_TRAPS)], keep=True)
        b.blank()
    return "注入广告行（网址、中文写法的网址、QQ 群、公众号等）和段尾广告，以及必须保留的诱饵句", {}


@fixture("ads_repeat", "gbk")
def _(b, r):
    gen = TextGen(r, SIMP)
    for i in range(1, 41):
        b.add(f"第{cn_num(i)}章 {gen.chapter_title()}", chapter=2)
        b.blank()
        paras = gen.paragraphs(r.randint(300, 600))
        for j, p in enumerate(paras):
            b.paragraph(p)
            if j == 0 and i % 5 < 3:
                b.add("　　“嗯。”", keep=True)  # 高频短对话，不是广告
            if j == 1 and i % 5 < 2:
                b.add("　　“是。”", keep=True)
        if i % 2 == 0:
            b.add("本书首发云间书屋，请支持正版阅读！", ad="repeat")
        b.add("求月票！求推荐票！感谢各位书友的支持！", ad="repeat")
        b.blank()
    return ("每章末尾重复出现的“求月票”（100% 章节）和“本书首发”（50% 章节）应被自动识别；"
            "高频短对话“嗯。”“是。”不能误删"), {}


def _pad_until_split(build_fn, codec: str, boundary: int = 65536):
    """在开头加 0~3 个 ASCII 空格，直到第 boundary 个字节正好落在一个多字节字符中间。"""
    for pad in range(4):
        b = build_fn(pad)
        data, offsets = b.build()
        try:
            data[:boundary].decode(codec)
        except UnicodeDecodeError:
            return b, data, offsets
    raise RuntimeError("无法构造跨边界的样本")


def _boundary_builder(enc: str, newline: str, seed: int):
    def build(pad: int) -> TxtBuilder:
        r = random.Random(seed)
        gen = TextGen(r, SIMP)
        b = TxtBuilder(enc, newline)
        b.add(" " * pad + f"《{SIMP['book']}》")
        b.blank()
        std_book(b, gen, 40, cn_num, lo=1000, hi=1400)
        return b
    return build


SPECIAL_FIXTURES = {
    "utf8_boundary_64k": ("utf-8", "\n", "UTF-8 文件第 65536 字节落在一个汉字中间（编码识别只读前 64KB 时要容忍半个字符）"),
    "gbk_boundary_64k": ("gbk", "\r\n", "GBK 文件第 65536 字节落在一个双字节汉字中间"),
}


def write_fixture(name: str, b: TxtBuilder, desc: str, extra: dict, data=None, offsets=None) -> dict:
    if data is None:
        data, offsets = b.build()
    if extra.get("_empty"):
        data, offsets = b"", []
    exp = collect_expected(b, data, offsets)
    body_chars = sum(len(p) for p in exp["paragraphs"])
    result = {
        "file": f"{name}.txt",
        "description": desc,
        "encoding": b.enc_key,
        "detect": b.detect,
        "newline": {"\r\n": "CRLF", "\n": "LF"}[b.nl],
        "size": len(data),
        "fallback": bool(extra.get("_fallback")),
        "chapters": [] if extra.get("_fallback") else exp["chapters"],
    }
    if extra.get("_fallback"):
        result["approx_sections"] = round(body_chars / 10000) if body_chars else 0
        result["title_lines"] = [b.lines[i].strip() for i, t in enumerate(b.tags) if t.get("title_line")]
    first = exp["chapters"][0]["line"] if exp["chapters"] else len(b.lines) + 1
    result["preamble_lines"] = sum(1 for line in b.lines[:first - 1] if line.strip()) if not extra.get("_fallback") else 0
    if extra.get("_hard_wrap"):
        result["hard_wrap"] = extra["_hard_wrap"]
    if extra.get("_hard_wrap") or name == "messy_whitespace":
        result["paragraph_count"] = len(exp["paragraphs"])
        result["sample_paragraphs"] = exp["paragraphs"][:10]
    for key in ("ads", "keep", "distractors"):
        if exp[key]:
            result[key] = exp[key]
    if name.endswith("_boundary_64k"):
        result["split_at"] = 65536

    (FIXTURE_TXT_DIR / f"{name}.txt").write_bytes(data)
    (FIXTURE_TXT_DIR / f"{name}.expected.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return result


def gen_txt_fixtures() -> None:
    FIXTURE_TXT_DIR.mkdir(parents=True, exist_ok=True)
    summary = []
    for name, enc, nl, fn in FIXTURES:
        r = random.Random(zlib.crc32(name.encode()))
        b = TxtBuilder(enc, nl)
        desc, extra = fn(b, r)
        if extra.get("_no_trailing_newline"):
            b.trailing_newline = False
        res = write_fixture(name, b, desc, extra)
        summary.append(res)
    for name, (enc, nl, desc) in SPECIAL_FIXTURES.items():
        codec = ENCODINGS[enc][0]
        b, data, offsets = _pad_until_split(_boundary_builder(enc, nl, zlib.crc32(name.encode())), codec)
        summary.append(write_fixture(name, b, desc, {}, data, offsets))

    index = [{"file": s["file"], "encoding": s["encoding"], "chapters": len(s["chapters"]),
              "fallback": s["fallback"], "description": s["description"]} for s in summary]
    (FIXTURE_TXT_DIR / "index.json").write_text(
        json.dumps(index, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    total = sum(s["size"] for s in summary)
    print(f"TXT 样本：{len(summary)} 个，共 {total / 1024:.0f} KB → {FIXTURE_TXT_DIR.relative_to(ROOT)}")


# ---------------------------------------------------------------------------
# 性能测试用大 TXT
# ---------------------------------------------------------------------------

def gen_perf_txt(size_mb: int, enc: str, out_dir: Path) -> None:
    codec, bom, detect = ENCODINGS[enc]
    nl = "\r\n"
    r = random.Random(size_mb * 1000 + zlib.crc32(enc.encode()))
    gen = TextGen(r, SIMP)
    pool = [("　　" + gen.paragraph(2, 7) + nl).encode(codec) for _ in range(4000)]
    ads = [(ad_line(r)[0] + nl).encode(codec) for _ in range(200)]
    monthly = ("求月票！求推荐票！感谢各位书友的支持！" + nl).encode(codec)
    target = size_mb * 1024 * 1024
    name = f"perf_{size_mb}mb_{enc.replace('-', '')}"
    path = out_dir / f"{name}.txt"
    chapters = []
    t0 = time.time()
    with open(path, "wb") as f:
        f.write(bom)
        pos = len(bom)
        head = (f"《{SIMP['book']}》{nl}作者：{SIMP['author']}{nl}{nl}").encode(codec)
        f.write(head)
        pos += len(head)
        n = vol = 0
        while pos < target:
            if n % 300 == 0:
                vol += 1
                t = f"第{cn_num(vol)}卷 {gen.chapter_title()}"
                chapters.append({"title": t, "level": 1, "offset": pos})
                lb = (t + nl + nl).encode(codec)
                f.write(lb)
                pos += len(lb)
            n += 1
            t = f"第{cn_num(n)}章 {gen.chapter_title()}"
            chapters.append({"title": t, "level": 2, "offset": pos})
            parts = [(t + nl + nl).encode(codec)]
            parts += r.choices(pool, k=r.randint(15, 35))
            if r.random() < 0.05:
                parts.insert(r.randint(2, len(parts) - 1), r.choice(ads))
            if r.random() < 0.4:
                parts.append(monthly)
            parts.append(nl.encode(codec))
            chunk = b"".join(parts)
            f.write(chunk)
            pos += len(chunk)
    meta = {"file": path.name, "encoding": enc, "detect": detect, "size": pos,
            "chapter_count": sum(1 for c in chapters if c["level"] == 2),
            "volume_count": vol, "chapters": chapters}
    (out_dir / f"{name}.expected.json").write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")
    print(f"  {path.name:<28} {pos / 1048576:7.1f} MB  {meta['chapter_count']:>6} 章  {time.time() - t0:5.1f} s")


def gen_long_chapter(out_dir: Path) -> None:
    """单章超过 512KB 的情况（超长章节保护）。

    前后各有 30 个正常章节，平均章长不超过 5 万字，不会触发兜底分节。
    """
    r = random.Random(42)
    gen = TextGen(r, SIMP)
    b = TxtBuilder("utf-8", "\n")
    for i in range(1, 62):
        title = f"第{cn_num(i)}章 {'很长的一章（约 2 MB）' if i == 31 else gen.chapter_title()}"
        b.add(title, chapter=2)
        b.blank()
        b.body(gen, 700000 if i == 31 else r.randint(2500, 4000))
        b.blank()
    data, offsets = b.build()
    exp = collect_expected(b, data, offsets)
    path = out_dir / "perf_long_chapter_utf8.txt"
    path.write_bytes(data)
    (out_dir / "perf_long_chapter_utf8.expected.json").write_text(json.dumps(
        {"file": path.name, "encoding": "utf-8", "detect": "utf-8", "size": len(data),
         "chapters": exp["chapters"]}, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"  {path.name:<28} {len(data) / 1048576:7.1f} MB  （第三十一章约 2 MB）")


# ---------------------------------------------------------------------------
# EPUB
# ---------------------------------------------------------------------------

def make_png(w: int, h: int, r: random.Random | None = None, top=(180, 120, 70), bottom=(60, 40, 30)) -> bytes:
    """不依赖第三方库生成 PNG。传入 r 时生成随机噪点图（几乎无法压缩，用来撑大文件体积）。"""
    if r is not None:
        raw = b"".join(b"\x00" + r.randbytes(w * 3) for _ in range(h))
        level = 1
    else:
        rows = []
        for y in range(h):
            t = y / max(1, h - 1)
            c = bytes(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
            rows.append(b"\x00" + c * w)
        raw = b"".join(rows)
        level = 9

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, level)) + chunk(b"IEND", b""))


def esc(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


class Epub:
    """最小的 EPUB 2 / 3 写入器。chapters: [(标题, [段落], 图片文件名或 None)]。"""

    def __init__(self, version: int, title: str, author: str, lang: str = "zh-CN"):
        self.version = version
        self.title = title
        self.author = author
        self.lang = lang
        self.chapters: list[tuple[str, list[str], str | None]] = []
        self.images: dict[str, bytes] = {}
        self.cover: bytes | None = None
        self.vertical = False
        self.toc_groups: list[tuple[str, list[int]]] | None = None  # 两级目录：[(部名, [章节下标])]

    def write(self, path: Path) -> dict:
        v3 = self.version == 3
        uid = f"urn:uuid:{zlib.crc32(path.name.encode()):08x}-0000-4000-8000-000000000000"
        files: list[tuple[str, bytes, bool]] = []  # (路径, 内容, 是否压缩)
        files.append(("mimetype", b"application/epub+zip", False))
        files.append(("META-INF/container.xml", (
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n'
            '  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>\n'
            '</container>\n').encode(), True))

        css = "body { margin: 0 5%; line-height: 1.8; }\np { text-indent: 2em; margin: 0.4em 0; }\nh2 { text-align: center; }\nimg { max-width: 100%; }\n"
        if self.vertical:
            css = "html { writing-mode: vertical-rl; -epub-writing-mode: vertical-rl; -webkit-writing-mode: vertical-rl; }\n" + css
        files.append(("OEBPS/styles.css", css.encode(), True))

        manifest = ['<item id="css" href="styles.css" media-type="text/css"/>']
        spine = []
        if v3:
            manifest.append('<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>')
        manifest.append('<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>')
        if self.cover:
            prop = ' properties="cover-image"' if v3 else ""
            manifest.append(f'<item id="cover-image" href="images/cover.png" media-type="image/png"{prop}/>')
            files.append(("OEBPS/images/cover.png", self.cover, False))
        for name, data in self.images.items():
            manifest.append(f'<item id="img-{name[:-4]}" href="images/{name}" media-type="image/png"/>')
            files.append((f"OEBPS/images/{name}", data, False))

        for i, (title, paras, img) in enumerate(self.chapters, 1):
            href = f"text/ch{i:04d}.xhtml"
            body = f"<h2>{esc(title)}</h2>\n" + "".join(f"<p>{esc(p)}</p>\n" for p in paras)
            if img:
                body = body.replace("</h2>\n", f'</h2>\n<div><img src="../images/{img}" alt=""/></div>\n', 1)
            files.append((f"OEBPS/{href}", self._xhtml(title, body).encode(), True))
            manifest.append(f'<item id="ch{i:04d}" href="{href}" media-type="application/xhtml+xml"/>')
            spine.append(f'<itemref idref="ch{i:04d}"/>')

        files.append(("OEBPS/toc.ncx", self._ncx(uid).encode(), True))
        if v3:
            files.append(("OEBPS/nav.xhtml", self._nav().encode(), True))

        meta = [f"<dc:identifier id=\"uid\">{uid}</dc:identifier>",
                f"<dc:title>{esc(self.title)}</dc:title>",
                f"<dc:creator>{esc(self.author)}</dc:creator>",
                f"<dc:language>{self.lang}</dc:language>"]
        if v3:
            meta.append('<meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>')
        if self.cover:
            meta.append('<meta name="cover" content="cover-image"/>')
        ppd = ' page-progression-direction="rtl"' if self.vertical else ""
        opf = ('<?xml version="1.0" encoding="utf-8"?>\n'
               f'<package xmlns="http://www.idpf.org/2007/opf" version="{"3.0" if v3 else "2.0"}" unique-identifier="uid">\n'
               '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">\n'
               + "\n".join(meta) + "\n</metadata>\n<manifest>\n" + "\n".join(manifest)
               + f'\n</manifest>\n<spine toc="ncx"{ppd}>\n' + "\n".join(spine) + "\n</spine>\n</package>\n")
        files.append(("OEBPS/content.opf", opf.encode(), True))

        with zipfile.ZipFile(path, "w") as z:
            for name, data, compress in files:
                info = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED if compress else zipfile.ZIP_STORED
                z.writestr(info, data)

        return {"file": path.name, "version": f"{self.version}.0", "title": self.title,
                "author": self.author, "language": self.lang, "has_cover": self.cover is not None,
                "vertical": self.vertical, "spine_count": len(self.chapters),
                "image_count": len(self.images), "toc": self._toc_tree(), "size": path.stat().st_size}

    def _xhtml(self, title: str, body: str) -> str:
        if self.version == 3:
            return ('<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n'
                    f'<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="{self.lang}" xml:lang="{self.lang}">\n'
                    f'<head><meta charset="utf-8"/><title>{esc(title)}</title><link rel="stylesheet" type="text/css" href="../styles.css"/></head>\n'
                    f'<body><section epub:type="chapter">\n{body}</section></body>\n</html>\n')
        return ('<?xml version="1.0" encoding="utf-8"?>\n'
                '<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">\n'
                f'<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{self.lang}">\n'
                f'<head><title>{esc(title)}</title><link rel="stylesheet" type="text/css" href="../styles.css"/></head>\n'
                f'<body>\n{body}</body>\n</html>\n')

    def _toc_tree(self) -> list[dict]:
        if not self.toc_groups:
            return [{"title": t, "href": f"text/ch{i:04d}.xhtml"} for i, (t, _, _) in enumerate(self.chapters, 1)]
        tree = []
        for name, idxs in self.toc_groups:
            tree.append({"title": name, "href": f"text/ch{idxs[0] + 1:04d}.xhtml",
                         "children": [{"title": self.chapters[i][0], "href": f"text/ch{i + 1:04d}.xhtml"} for i in idxs]})
        return tree

    def _nav(self) -> str:
        def render(items: list[dict]) -> str:
            out = "<ol>\n"
            for it in items:
                out += f'<li><a href="{it["href"]}">{esc(it["title"])}</a>'
                if it.get("children"):
                    out += "\n" + render(it["children"])
                out += "</li>\n"
            return out + "</ol>\n"
        body = f'<nav epub:type="toc" id="toc"><h1>目录</h1>\n{render(self._toc_tree())}</nav>\n'
        return ('<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n'
                f'<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="{self.lang}" xml:lang="{self.lang}">\n'
                f'<head><meta charset="utf-8"/><title>目录</title></head>\n<body>\n{body}</body>\n</html>\n')

    def _ncx(self, uid: str) -> str:
        counter = [0]

        def render(items: list[dict]) -> str:
            out = ""
            for it in items:
                counter[0] += 1
                n = counter[0]
                out += (f'<navPoint id="np{n}" playOrder="{n}"><navLabel><text>{esc(it["title"])}</text></navLabel>'
                        f'<content src="{it["href"]}"/>\n')
                if it.get("children"):
                    out += render(it["children"])
                out += "</navPoint>\n"
            return out
        return ('<?xml version="1.0" encoding="utf-8"?>\n'
                '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">\n'
                f'<head><meta name="dtb:uid" content="{uid}"/></head>\n'
                f'<docTitle><text>{esc(self.title)}</text></docTitle>\n<navMap>\n{render(self._toc_tree())}</navMap>\n</ncx>\n')


def _chapters(gen: TextGen, n: int, lo: int, hi: int, numbering=cn_num) -> list[tuple[str, list[str], None]]:
    return [(f"第{numbering(i)}章 {gen.chapter_title()}", gen.paragraphs(gen.r.randint(lo, hi)), None)
            for i in range(1, n + 1)]


def gen_epub_fixtures() -> None:
    FIXTURE_EPUB_DIR.mkdir(parents=True, exist_ok=True)
    results = []

    r = random.Random(2)
    e = Epub(2, "青石镇旧事（EPUB2）", "大备读书测试")
    e.chapters = _chapters(TextGen(r, SIMP), 10, 800, 1500)
    e.cover = make_png(300, 400)
    results.append(dict(e.write(FIXTURE_EPUB_DIR / "epub2_basic.epub"),
                        description="EPUB 2.0：OPF + NCX 目录，带封面"))

    r = random.Random(3)
    e = Epub(3, "云岚山记（EPUB3）", "大备读书测试")
    e.chapters = _chapters(TextGen(r, SIMP), 12, 800, 1500)
    e.cover = make_png(300, 400, top=(70, 120, 180), bottom=(30, 40, 60))
    e.toc_groups = [(f"第{cn_num(i + 1)}部", list(range(i * 4, i * 4 + 4))) for i in range(3)]
    results.append(dict(e.write(FIXTURE_EPUB_DIR / "epub3_basic.epub"),
                        description="EPUB 3.0：nav.xhtml + NCX 两级目录（部 / 章），带封面"))

    r = random.Random(4)
    e = Epub(3, "落霞城誌（直排）", "大備讀書測試", lang="zh-Hant")
    e.chapters = _chapters(TextGen(r, TRAD), 6, 800, 1500)
    e.vertical = True
    results.append(dict(e.write(FIXTURE_EPUB_DIR / "epub3_vertical.epub"),
                        description="EPUB 3.0 繁体直排（vertical-rl，从右往左翻页），无封面"))

    for res in results:
        (FIXTURE_EPUB_DIR / res["file"].replace(".epub", ".expected.json")).write_text(
            json.dumps(res, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"EPUB 样本：{len(results)} 个 → {FIXTURE_EPUB_DIR.relative_to(ROOT)}")


def gen_epub_perf(image_sizes: list[int], out_dir: Path) -> None:
    for mb in image_sizes:
        t0 = time.time()
        r = random.Random(mb)
        gen = TextGen(r, SIMP)
        e = Epub(3, f"图片很多的书（约 {mb} MB）", "大备读书测试")
        e.cover = make_png(600, 800)
        n_img = max(1, round(mb * 1024 * 1024 / (800 * 450 * 3)))
        e.chapters = []
        for i in range(1, n_img + 1):
            name = f"img{i:04d}.png"
            e.images[name] = make_png(800, 450, r)
            e.chapters.append((f"第{cn_num(i)}章 {gen.chapter_title()}", gen.paragraphs(r.randint(1500, 3000)), name))
        path = out_dir / f"epub3_images_{mb}mb.epub"
        res = e.write(path)
        (out_dir / f"epub3_images_{mb}mb.expected.json").write_text(json.dumps(res, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"  {path.name:<28} {res['size'] / 1048576:7.1f} MB  {n_img:>6} 张图  {time.time() - t0:5.1f} s")

    t0 = time.time()
    r = random.Random(3000)
    e = Epub(3, "三千章的书", "大备读书测试")
    e.chapters = _chapters(TextGen(r, SIMP), 3000, 200, 500)
    path = out_dir / "epub3_3000ch.epub"
    res = e.write(path)
    res.pop("toc")
    (out_dir / "epub3_3000ch.expected.json").write_text(json.dumps(res, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"  {path.name:<28} {res['size'] / 1048576:7.1f} MB  {3000:>6} 章  {time.time() - t0:5.1f} s")


# ---------------------------------------------------------------------------


# ---------------------------------------------------------------------------
# 双栏论文 PDF
# ---------------------------------------------------------------------------

def _pdf_escape(t: str) -> str:
    return t.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def _wrap(text: str, width_chars: int) -> list[str]:
    lines, cur = [], ""
    for w in text.split():
        if cur and len(cur) + 1 + len(w) > width_chars:
            lines.append(cur)
            cur = w
        else:
            cur = f"{cur} {w}" if cur else w
    if cur:
        lines.append(cur)
    return lines


def gen_paper_pdf(pages: int, out: Path) -> Path:
    """英文双栏论文：Letter 纸，左右两栏（栏宽 243 点、栏间 18 点），第一页通栏的标题和摘要，
    每隔几页有一个跨两栏的图框。只用 PDF 标准字体，文件很小、渲染起来和真论文差不多复杂。"""
    r = random.Random(20251210 + pages)
    gen = EnTextGen(r)
    W, H, M, GAP = 612, 792, 54, 18
    col_w = (W - 2 * M - GAP) / 2
    size, lead = 9.5, 11.6
    chars = int(col_w / (size * 0.46))
    streams = []
    for n in range(pages):
        ops = []

        def text(x, y, t, font="F1", sz=size):
            ops.append(f"BT /{font} {sz} Tf {x:.1f} {y:.1f} Td ({_pdf_escape(t)}) Tj ET")

        text(M, H - 34, f"Synthetic Two-Column Paper  -  page {n + 1}", "F1", 8)
        text(W / 2 - 6, 30, str(n + 1), "F1", 8)
        top = H - M
        if n == 0:
            text(M, top - 14, "On the Quiet Mechanics of Reading Machines", "F2", 18)
            text(M, top - 34, "A. Writer, B. Reader, C. Editor", "F1", 10)
            y = top - 56
            text(M, y, "Abstract", "F2", 10)
            for line in _wrap(" ".join(gen.sentence() for _ in range(6)), int((W - 2 * M) / (size * 0.46))):
                y -= lead
                text(M, y, line)
            top = y - 20
        elif n % 4 == 2:
            # 跨两栏的图（框 + 图注）：切成两栏时会被切开
            fig_h = 170
            ops.append(f"0.6 G 1 w {M} {top - fig_h} {W - 2 * M} {fig_h} re S")
            ops.append(f"0.85 g {M + 20} {top - fig_h + 20} {W - 2 * M - 40} {fig_h - 40} re f 0 g")
            text(M, top - fig_h - 14, f"Figure {n // 4 + 1}: " + gen.sentence(), "F1", 8.5)
            top = top - fig_h - 32
        for col in range(2):
            x = M + col * (col_w + GAP)
            y = top
            while y > M + lead:
                if r.random() < 0.08:
                    y -= lead * 0.6
                    text(x, y, f"{r.randint(1, 9)}.{r.randint(1, 9)} " + " ".join(gen.sentence().split()[:4]).title(), "F2", 10)
                    y -= lead
                for line in _wrap(gen.paragraph(), chars):
                    if y <= M + lead:
                        break
                    y -= lead
                    text(x, y, line)
                y -= lead * 0.4
        streams.append("\n".join(ops).encode("latin-1", "replace"))

    objs: list[bytes] = []
    # 1 目录、2 页面树、3 4 字体，之后每页两个对象（页面、内容）
    kids = " ".join(f"{5 + 2 * i} 0 R" for i in range(pages))
    objs.append(b"<< /Type /Catalog /Pages 2 0 R >>")
    objs.append(f"<< /Type /Pages /Kids [{kids}] /Count {pages} >>".encode())
    objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman >>")
    objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Times-Bold >>")
    for i, st in enumerate(streams):
        objs.append(
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {W} {H}] "
            f"/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents {6 + 2 * i} 0 R >>".encode()
        )
        objs.append(f"<< /Length {len(st)} >>\nstream\n".encode() + st + b"\nendstream")
    data = bytearray(b"%PDF-1.4\n")
    offsets = []
    for i, o in enumerate(objs):
        offsets.append(len(data))
        data += f"{i + 1} 0 obj\n".encode() + o + b"\nendobj\n"
    xref = len(data)
    data += f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode()
    for off in offsets:
        data += f"{off:010d} 00000 n \n".encode()
    data += f"trailer\n<< /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    path = out / f"paper_2col_en_{pages}p.pdf"
    path.write_bytes(bytes(data))
    print(f"  {path.name}  {len(data) / 1024:.0f} KB")
    return path


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("what", choices=["fixtures", "perf", "epub", "pdf", "all"])
    ap.add_argument("--sizes", default="1,10,100,200,500", help="大 TXT 的体积（MB），逗号分隔")
    ap.add_argument("--encodings", default="gbk", help=f"大 TXT 的编码，逗号分隔，可选：{','.join(ENCODINGS)}")
    ap.add_argument("--image-sizes", default="50,100", help="图片 EPUB 的体积（MB），逗号分隔")
    ap.add_argument("--pdf-pages", default="12,300", help="双栏 PDF 的页数，逗号分隔")
    ap.add_argument("--out", default=str(PERF_DIR), help="大文件输出目录")
    args = ap.parse_args()

    out = Path(args.out)
    if args.what in ("fixtures", "all"):
        gen_txt_fixtures()
        gen_epub_fixtures()
    if args.what in ("perf", "all"):
        out.mkdir(parents=True, exist_ok=True)
        print(f"性能测试 TXT → {out}")
        for enc in args.encodings.split(","):
            if enc not in ENCODINGS:
                sys.exit(f"不支持的编码：{enc}")
            for mb in (int(s) for s in args.sizes.split(",")):
                gen_perf_txt(mb, enc, out)
        gen_long_chapter(out)
    if args.what in ("epub", "all"):
        out.mkdir(parents=True, exist_ok=True)
        print(f"性能测试 EPUB → {out}")
        gen_epub_perf([int(s) for s in args.image_sizes.split(",")], out)
    if args.what in ("pdf", "all"):
        out.mkdir(parents=True, exist_ok=True)
        print(f"双栏 PDF → {out}")
        for n in (int(s) for s in args.pdf_pages.split(",")):
            gen_paper_pdf(n, out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
