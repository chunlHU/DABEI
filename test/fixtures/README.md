# 测试样本

由 `python3 tools/gen_test_books.py fixtures` 生成，**不要手改**：要改样本就改生成器后重新生成。
同一个生成器多次运行，产出的文件逐字节相同。

## txt/

每个 `xxx.txt` 旁边有一个 `xxx.expected.json`，`index.json` 是全部样本的一览。

| 字段 | 含义 |
|---|---|
| `encoding` | 文件真实编码：`utf-8` / `utf-8-bom` / `utf-16le` / `utf-16be` / `gbk` / `gb18030` / `big5` |
| `detect` | 编码识别应得到的结果（GBK 文件识别为 `gb18030` 即可，GB18030 兼容 GBK） |
| `newline` | `CRLF` 或 `LF` |
| `chapters` | 期望的章节：`title`（去掉首尾空白的标题行）、`level`（1 = 卷 / 部，2 = 章 / 回 / 节）、`line`（从 1 开始的行号）、`offset`（标题行起点的**字节偏移量**，含 BOM） |
| `preamble_lines` | 第一章之前的非空行数（书名、作者、简介、目录页等） |
| `fallback` | 为 `true` 时应走兜底分章（按约 1 万字切成“第 N 节”），`approx_sections` 为大约的节数 |
| `title_lines` | 兜底样本里虽然存在、但不足以构成目录的标题行 |
| `distractors` | 看起来像章节标题、但**不是**章节的行 |
| `ads` | 应被净化的广告：`kind=line` 是整行广告；`kind=inline` 是段尾广告，`clean` 为去掉广告后的段落 |
| `keep` | 看起来像广告、但**必须保留**的正文（误删即失败） |
| `hard_wrap` | 硬换行的固定宽度（字数） |
| `paragraph_count` / `sample_paragraphs` | 段落整理后应得到的段落数和前 10 段（不含缩进） |
| `split_at` | 该字节位置正好落在一个多字节字符中间（测试只读前 64KB 时的编码识别） |

## epub/

`epub2_basic`（EPUB 2，带封面）、`epub3_basic`（EPUB 3，两级目录，带封面）、`epub3_vertical`（繁体直排，无封面），
`.expected.json` 记录书名、作者、目录树、章节数等。

## pdf/

PDF 卡片阅读的切分测试用的页面图像，由 `python3 tools/gen_pdf_fixtures.py` 生成（需要 reportlab 和 poppler 的 `pdftoppm`，只在开发时用）。
内容是随机拼出来的拉丁文假字。

| 文件 | 内容 |
|---|---|
| `paper_p1.png` | 合成论文的首页：通栏标题、作者、摘要；两栏正文，左栏一张图（带图注），右栏一张三线表（带表题）；页眉、页码 |
| `paper_p2.png` | 第二页：两栏正文，页眉、页码 |
| `scan_p2.png` | 第二页模拟扫描件：发灰、轻微模糊、零星污点 |
