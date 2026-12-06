# 大备书库

「书库」标签页里的书是大备读书自己排的公版书，内置在安装包里（`assets/library/`），点「加入书架」走和导入 EPUB 一样的流程。

## 文件

| 位置 | 内容 |
| --- | --- |
| `library/<书>/text.txt` | 正文源文件 |
| `library/<书>/book.json` | 书的信息、「关于本书」、结尾页文字 |
| `library/<书>/cover.jpg` | 封面（1200×1800） |
| `library/common/style.css`、`seal.png` | 所有书共用的样式表和印章 |
| `assets/library/catalog.json` | 书库页面的书目 |
| `assets/library/<书>.epub` | 打包好的书 |
| `assets/library/covers/<书>.jpg` | 书库页面用的封面 |

书目里没有 `file` 的书显示「即将上架」。`lang` 是正文的语言（`zh` / `en`，不写就是中文），`tags` 是分类，书库页的筛选按这两项和上架状态来。

## text.txt 的写法

```
// 说明，不进书里
# 学而|第一        新的一篇：篇名|篇序
@ 一之一           章号
子曰：“……”         一行一段
! 注释             大备注释（小字）
> 寄语             篇末的大备寄语
```

说话人（`子曰：“`、`曾子曰：“` 这种）会自动标出来，用强调色显示。

## 打包

```bash
python3 tools/library/build_book.py library/lunyu assets/library/lunyu.epub
```

同样的源文件每次打出来的 EPUB 一模一样（zip 里的时间是固定的）。书架按文件指纹认书，所以只要改了内容，用户书架上的旧版和新版就是两本不同的书。

封面和印章：

```bash
python3 tools/library/make_cover.py --fonts 字体文件夹 --title 论语 --author 孔子及其弟子 --bg 1f6e8c,134b61 --out library/lunyu/cover.jpg
```

```bash
python3 tools/library/make_cover.py --fonts 字体文件夹 --seal library/common/seal.png
```

字体文件夹里要有思源宋体 `SourceHanSerifSC-Heavy.otf` 和 `SourceHanSerifSC-Light.otf`（SIL OFL 1.1）。

## db- 样式约定

App 认 `db-` 开头的 class，「统一排版」和「原书样式」两种模式都照样显示，不受书里 CSS 的影响；`style.css` 只给别的阅读器看。字号是正文字号的倍数，颜色跟着阅读主题走（强调色、浅色），夜间模式也看得清。

段落：

| class | 用途 |
| --- | --- |
| `db-title` | 篇名：大字、居中、字距拉开，不套用户选的标题样式 |
| `db-sub` | 篇名下的小字（"第一篇 · 凡十六章"） |
| `db-cn` | 章号 |
| `db-motto-head`、`db-motto` | 篇末寄语的小标题和正文（强调色） |
| `db-note` | 注释 |
| `db-big`、`db-line`、`db-small` | 扉页、结尾页的大字、一行字、小字 |
| `db-seal` | 放印章图片的段落，印章宽 3 个字 |

行内：`db-spk`（说话人）、`db-key`（强调色加粗）、`db-accent`、`db-faint`。

其他：`<body class="db-page">` 让这一页上下居中（扉页、结尾页）；`<hr class="db-rule"/>` 是居中的一小段细线。

## 版权

原文属于公有领域。寄语、注释和排版由大备读书制作，保留权利（写在每本书的「关于本书」和 OPF 的 `dc:rights` 里）。
