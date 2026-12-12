# 大备书库

「书库」标签页里的书是大备读书自己排的公版书。几本内置在安装包里（`assets/library/`），点「加入书架」走和导入 EPUB 一样的流程；其余放在官网的在线书库里，点「下载」才下（见下面「在线书库」）。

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
@ 一之一           章号（只用来数"凡几章"，不进书里）
子曰：“……”         一行一段
! 注释             大备注释（小字）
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
| `db-title` | 篇名（"第一篇　学而"）：和别的书一样，按这本书的标题样式装饰 |
| `db-sub` | 篇名下的小字（"凡十六章"） |
| `db-note` | 注释 |
| `db-big`、`db-line`、`db-small` | 扉页、结尾页的大字、一行字、小字 |
| `db-seal` | 放印章图片的段落，印章宽 3 个字 |
| `db-ni`、`db-right`、`db-center` | 不缩进的段落（引文、书信开头）、靠右（署名、日期）、居中 |
| `db-h` | 章内小标题（居中） |
| `db-stanza`、`db-verse` | 诗：一行一段，`db-stanza` 是一节的第一行（前面空一点）；后面加数字 1–6 表示往里缩几个字（`db-verse2`） |
| `db-fig`、`db-fig-half`、`db-caption` | 插图（整宽 / 10 个字宽）和图注 |
| `db-en-title`、`db-en-line` | 扉页上的英文书名、英文小字 |

行内：`db-spk`（说话人）、`db-key`（强调色加粗）、`db-accent`、`db-faint`。

旧版书里的 `db-cn`（章号）、`db-motto-head` / `db-motto`（篇末寄语）App 不再显示。

其他：`<body class="db-page">` 让这一页上下居中（扉页、结尾页）；`<hr class="db-rule"/>` 是居中的一小段细线。

段落放在 `<blockquote>` 里时，`db-` 的段落跟着引文往里缩（书信、引诗）。

## 英文原版书

书库里的英文书（标签"英文原版书"）用的是同一套 `db-` 样式，正文保持原文，只改版式。App 对它们有两点不同：

- 整段都是西文的段落不做中西文间距和引号补全角，首行缩进约 1.2 个字宽（中文是 2 个字）。
- 章节标题 "Chapter I. ……""Letter IV""Adventure III. ……" 能拆出序号，按标题样式装饰。

书名、作者写中文（`dc:title`、`dc:creator`），原文书名放在 `<meta property="dabei:original-title">` 里；`dc:language` 写 `en`。底本的出处和许可写在「关于本书」和 `dc:rights` 里。

## 在线书库

官网上的书不进这个仓库，在网站的书库后台（`https://dabeidushu.com/admin/`，网站仓库 `server/admin/`）上传。服务器上的文件：

| 位置 | 内容 |
| --- | --- |
| `/library/catalog.json` | 书目，字段和 `assets/library/catalog.json` 一样，另加 `size`、`sha256`、`updatedAt` |
| `/library/books/<编号>.epub` | 书 |
| `/library/covers/<编号>.jpg`（或 `.png`） | 封面 |

App 这边（`lib/features/library/library_remote.dart`）：

- 打开书库页时，离上次读书目超过 6 小时才去读（下拉马上读）；书目和封面存在 `cache/library/`，没网也能看。
- 只认合规矩的条目：编号只有小写字母、数字和 `-`；`file` 必须是 `books/<编号>.epub`，并且带上大小和 64 位小写的 SHA-256，否则当作「即将上架」；`cover` 必须是 `covers/<编号>.jpg|png`。
- 下载用断点续传，下完核对大小和 SHA-256，对不上就删掉；对上了按导入 EPUB 的流程放进书架，记下文件指纹（设置项 `library.downloaded`），用来认出书架上已经有这本书。
- 和内置的书编号相同时用内置的；内置的还没上架、在线的已经上架时用在线的。

## 版权

原文属于公有领域。注释和排版由大备读书制作，保留权利（写在每本书的「关于本书」和 OPF 的 `dc:rights` 里）。
