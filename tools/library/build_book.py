"""把 library/<书> 里的源文件打包成大备书库的 EPUB（EPUB 3，带 EPUB 2 的目录，别的阅读器也能看）。

用法：python3 tools/library/build_book.py library/lunyu assets/library/lunyu.epub

源文件：
  book.json   书的信息、"关于本书"、结尾页的文字
  text.txt    正文："//"开头的是说明，"# 篇名|篇序"开始新的一篇，"@ "章号，"> "篇末寄语，"! "大备注释，其余每行一段
  cover.jpg   封面（tools/library/make_cover.py 生成）
共用：library/common/style.css、seal.png。

段落的 class 见 docs/library.md：大备读书 App 按 db- 开头的 class 显示，style.css 只给别的阅读器看。
同样的源文件打出来的 EPUB 每次都一模一样（zip 里的时间固定），书架用文件指纹认书，不会当成两本。
"""

import html
import json
import re
import sys
import zipfile
from pathlib import Path

NUM = "零一二三四五六七八九"


def cn_number(n):
    if n < 10:
        return NUM[n]
    if n < 20:
        return "十" + (NUM[n % 10] if n % 10 else "")
    return NUM[n // 10] + "十" + (NUM[n % 10] if n % 10 else "")


def esc(s):
    return html.escape(s, quote=False)


# 说话人："子曰：""曾子曰："这类，在句首或上一句结束之后，紧跟引号
SPEAKER = re.compile(r"(^|[。”？！；])([^，。“”：；？！‘’]{1,8}?曰)：(?=“)")


def mark_speakers(text):
    out, last = [], 0
    for m in SPEAKER.finditer(text):
        start = m.start(2)
        out.append(esc(text[last:start]))
        out.append(f'<span class="db-spk">{esc(m.group(2))}：</span>')
        last = m.end()
    out.append(esc(text[last:]))
    return "".join(out)


def page(title, body, body_class=""):
    cls = f' class="{body_class}"' if body_class else ""
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN" lang="zh-CN">
<head>
<meta charset="utf-8"/>
<title>{esc(title)}</title>
<link rel="stylesheet" type="text/css" href="../style.css"/>
</head>
<body{cls}>
{body}
</body>
</html>
"""


def parse_text(path):
    parts = []
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        line = line.rstrip()
        if not line or line.startswith("//"):
            continue
        if line.startswith("# "):
            name, order = line[2:].split("|", 1)
            parts.append({"name": name.strip(), "order": order.strip(), "items": []})
        elif line.startswith("@ "):
            parts[-1]["items"].append(("cn", line[2:].strip()))
        elif line.startswith("> "):
            parts[-1]["items"].append(("motto", line[2:].strip()))
        elif line.startswith("! "):
            parts[-1]["items"].append(("note", line[2:].strip()))
        else:
            parts[-1]["items"].append(("p", line.strip()))
    return parts


def build(src, out):
    src = Path(src)
    common = src.parent / "common"
    book = json.loads((src / "book.json").read_text(encoding="utf-8"))
    parts = parse_text(src / "text.txt")
    unit = book.get("unit", "篇")
    title, author = book["title"], book["author"]
    total = sum(1 for p in parts for k, _ in p["items"] if k == "cn")

    files = {}  # zip 里的路径 → 内容
    files["OEBPS/text/cover.xhtml"] = page(
        title, f'<p><img src="../images/cover.jpg" alt="{esc(title)}"/></p>', "cover"
    )
    files["OEBPS/text/title.xhtml"] = page(
        title,
        "\n".join([
            '<p class="db-small">大备读书　·　公版书库</p>',
            f'<p class="db-big">{esc(title)}</p>',
            f'<p class="db-line">{esc(author)}</p>',
            '<p class="db-seal"><img src="../images/seal.png" alt="大备"/></p>',
        ]),
        "db-page",
    )
    about = ['<h1 class="db-title">关于本书</h1>', '<p class="db-sub">大备读书　·　公版书库</p>']
    for head, paras in book["about"]:
        if head:
            about.append(f"<h2>{esc(head)}</h2>")
        about += [f"<p>{esc(p)}</p>" for p in paras]
    files["OEBPS/text/about.xhtml"] = page("关于本书", "\n".join(about))

    toc = [("text/about.xhtml", "关于本书")]
    for i, part in enumerate(parts, 1):
        n_items = sum(1 for k, _ in part["items"] if k == "cn")
        body = [
            f'<h1 class="db-title">{esc(part["name"])}</h1>',
            f'<p class="db-sub">{esc(part["order"])}{unit}　·　凡{cn_number(n_items)}章</p>',
        ]
        k = 0
        for kind, text in part["items"]:
            if kind == "cn":
                k += 1
                body.append(f'<p class="db-cn" id="n{i:03d}-{k}">{esc(text)}</p>')
            elif kind == "p":
                inner = mark_speakers(text) if book.get("speakers") else esc(text)
                body.append(f'<p class="c" id="c{i:03d}-{k}">{inner}</p>')
            elif kind == "note":
                body.append(f'<p class="db-note">{esc(text)}</p>')
            elif kind == "motto":
                body.append('<p class="db-motto-head">大备　·　寄语</p>')
                body.append(f'<p class="db-motto">{esc(text)}</p>')
        name = f"text/p{i:03d}.xhtml"
        label = f'{part["name"]}{part["order"]}'
        files["OEBPS/" + name] = page(label, "\n".join(body))
        toc.append((name, label))

    end = book["end"]
    files["OEBPS/text/end.xhtml"] = page(
        "终",
        "\n".join([
            '<p class="db-big">终</p>',
            '<hr class="db-rule"/>',
            f'<p class="db-line">{esc(end["summary"])}</p>',
            '<p class="db-small">大备读书　·　公版书库</p>',
            '<p class="db-seal"><img src="../images/seal.png" alt="大备"/></p>',
            *[f'<p class="db-small">{esc(x)}</p>' for x in end["notes"]],
        ]),
        "db-page",
    )

    spine = ["cover", "title", "about"] + [f"p{i:03d}" for i in range(1, len(parts) + 1)] + ["end"]
    manifest = "\n".join(
        [f'<item id="{s}" href="text/{s}.xhtml" media-type="application/xhtml+xml"/>' for s in spine]
        + [
            '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
            '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
            '<item id="css" href="style.css" media-type="text/css"/>',
            '<item id="cover-image" href="images/cover.jpg" media-type="image/jpeg" properties="cover-image"/>',
            '<item id="seal" href="images/seal.png" media-type="image/png"/>',
        ]
    )
    subjects = "\n".join(f"<dc:subject>{esc(s)}</dc:subject>" for s in book.get("subjects", []))
    files["OEBPS/content.opf"] = f"""<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid" xml:lang="zh-CN">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="bookid">{book["id"]}</dc:identifier>
<dc:title>{esc(title)}</dc:title>
<dc:creator>{esc(author)}</dc:creator>
<dc:language>zh-CN</dc:language>
<dc:publisher>大备读书</dc:publisher>
<dc:description>{esc(book["description"])}</dc:description>
{subjects}
<dc:rights>原文属公有领域；寄语、注释与排版 © 大备读书</dc:rights>
<meta property="dcterms:modified">2026-12-01T00:00:00Z</meta>
<meta property="belongs-to-collection">大备读书公版书库</meta>
<meta name="dabei:version" content="{book["version"]}"/>
<meta name="cover" content="cover-image"/>
</metadata>
<manifest>
{manifest}
</manifest>
<spine toc="ncx">
{chr(10).join(f'<itemref idref="{s}"/>' for s in spine)}
</spine>
</package>
"""
    nav = "\n".join(f'<li><a href="{h}">{esc(t)}</a></li>' for h, t in toc)
    files["OEBPS/nav.xhtml"] = f"""<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN" lang="zh-CN">
<head><meta charset="utf-8"/><title>目录</title></head>
<body>
<nav epub:type="toc" id="toc"><h1>目录</h1>
<ol>
{nav}
</ol>
</nav>
</body>
</html>
"""
    points = "\n".join(
        f'<navPoint id="n{i}" playOrder="{i}"><navLabel><text>{esc(t)}</text></navLabel><content src="{h}"/></navPoint>'
        for i, (h, t) in enumerate(toc, 1)
    )
    files["OEBPS/toc.ncx"] = f"""<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
<head><meta name="dtb:uid" content="{book["id"]}"/></head>
<docTitle><text>{esc(title)}</text></docTitle>
<navMap>
{points}
</navMap>
</ncx>
"""
    files["OEBPS/style.css"] = (common / "style.css").read_text(encoding="utf-8")
    files["META-INF/container.xml"] = """<?xml version="1.0" encoding="utf-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>
"""
    binaries = {
        "OEBPS/images/cover.jpg": (src / "cover.jpg").read_bytes(),
        "OEBPS/images/seal.png": (common / "seal.png").read_bytes(),
    }

    def info(name, compress):
        z = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
        z.compress_type = compress
        z.external_attr = 0o644 << 16
        return z

    Path(out).parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w") as z:
        z.writestr(info("mimetype", zipfile.ZIP_STORED), "application/epub+zip")
        for name in sorted(files):
            z.writestr(info(name, zipfile.ZIP_DEFLATED), files[name].encode("utf-8"), compresslevel=9)
        for name in sorted(binaries):
            z.writestr(info(name, zipfile.ZIP_STORED), binaries[name])
    print(f"{out}：{len(parts)} {unit}、{total} 章")


if __name__ == "__main__":
    build(sys.argv[1], sys.argv[2])
