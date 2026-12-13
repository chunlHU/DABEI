/// 排版引擎的输入：一个章节的内容（TXT 和 EPUB 共用）。
library;

import 'package:flutter/painting.dart';

/// 提供章节内容的来源（TXT 会话、EPUB 会话）。分页器只认这个接口。
abstract interface class SectionSource {
  /// 章节数量
  int get sectionCount;

  /// 第 [i] 个章节的内容。翻到时才读，可以在后台预读前后章节。
  Future<SectionContent> sectionContent(int i);
}

/// 章节内的阅读位置：段落位置 [offset]，加上当前页第一个字是这一段的第 [char] 个字
/// （这一段共 [len] 个字，换编码后按比例换算）。只记段落的话，段落跨页时会回到上一页。
///
/// [offset] 对 TXT 是段落在原文件中的字节偏移量（全书唯一），
/// 对 EPUB 是段落在本章纯文本中的字符偏移量（配合章节序号使用）。
class ParaPosition {
  const ParaPosition(this.offset, [this.char = 0, this.len = 0]);

  final int offset;
  final int char;
  final int len;

  @override
  bool operator ==(Object other) =>
      other is ParaPosition &&
      other.offset == offset &&
      other.char == char &&
      other.len == len;

  @override
  int get hashCode => Object.hash(offset, char, len);

  @override
  String toString() => 'ParaPosition($offset, $char, $len)';
}

/// 一个章节（或 TXT 的临时首屏、EPUB 超长章节的一部分）的内容。
class SectionContent {
  const SectionContent({
    required this.index,
    required this.start,
    required this.end,
    required this.blocks,
    this.title,
    this.endsChapter = true,
  });

  /// 由 TXT 段落构成的章节：[titles] 是按标题显示的段落下标，
  /// [heading] 是原文里没有标题行时补的标题（不对应原文位置）。
  /// [volume]：这一节是卷首（"第一卷 名称"）：卷名单独占一页、上下居中，卷首语从下一页开始。
  factory SectionContent.txt({
    required int index,
    required int start,
    required int end,
    required List<({int offset, String text})> paragraphs,
    Set<int> titles = const {},
    String? heading,
    String? title,
    bool endsChapter = true,
    bool volume = false,
  }) => SectionContent(
    index: index,
    start: start,
    end: end,
    title: title,
    endsChapter: endsChapter,
    blocks: [
      if (heading != null)
        TextBlock(
          offset: start,
          text: heading,
          style: BlockStyle.title,
          generated: true,
        ),
      for (var i = 0; i < paragraphs.length; i++)
        TextBlock(
          offset: paragraphs[i].offset,
          text: paragraphs[i].text,
          style: titles.contains(i)
              ? (volume ? BlockStyle.volumeTitle : BlockStyle.title)
              : volume && (i == 0 || titles.contains(i - 1))
              ? BlockStyle.afterVolume
              : BlockStyle.body,
        ),
    ],
  );

  /// 章节序号
  final int index;

  /// 位置范围：TXT 为原文件中的字节范围，EPUB 为本章纯文本中的字符范围
  final int start;
  final int end;
  final List<ContentBlock> blocks;

  /// 章节名（页眉显示用）；TXT 临时首屏没有
  final String? title;

  /// 这一节是一章的结尾（画章末装饰）：超长章节拆开的前几节、TXT 的临时首屏、出错的说明页不是
  final bool endsChapter;

  /// 全部文字块（位置、朗读、搜索用）
  Iterable<TextBlock> get textBlocks => blocks.whereType<TextBlock>();
}

/// 内容块：段落 / 标题、图片、分隔线。
sealed class ContentBlock {
  const ContentBlock({required this.offset, this.style = BlockStyle.body});

  /// 位置（见 [ParaPosition.offset]）
  final int offset;
  final BlockStyle style;
}

/// 一段文字。
class TextBlock extends ContentBlock {
  const TextBlock({
    required super.offset,
    required this.text,
    super.style,
    this.runs = const [],
    this.generated = false,
  });

  /// 纯文本（行内图片是一个 U+FFFC）
  final String text;

  /// 带样式的片段（按 [StyledRun.start] 排序、互不重叠）；没有列出的部分用段落样式
  final List<StyledRun> runs;

  /// 原文里没有、补出来的标题（不对应原文位置）
  final bool generated;
}

/// 独占一块的图片。
class ImageBlock extends ContentBlock {
  const ImageBlock({
    required super.offset,
    required this.image,
    super.style = BlockStyle.image,
  });

  final ImageRef image;
}

/// 分隔线（<hr>）。
class RuleBlock extends ContentBlock {
  const RuleBlock({required super.offset, super.style = BlockStyle.rule});
}

/// 图片：[key] 用来找到图片数据（EPUB 里是 zip 条目路径），[size] 是原始像素尺寸。
class ImageRef {
  const ImageRef(this.key, this.size);

  final String key;
  final Size size;

  @override
  bool operator ==(Object other) =>
      other is ImageRef && other.key == key && other.size == size;

  @override
  int get hashCode => Object.hash(key, size);
}

enum BlockRole {
  /// 正文段落
  body,

  /// 章节标题（TXT 的章节名、EPUB 的 h1–h3）
  title,

  /// 小标题（EPUB 的 h4–h6）
  heading,
}

/// 文字的颜色用途：跟着阅读主题取色（深色主题下自动换成浅一些的颜色），不写死颜色。
enum TextTone {
  /// 正文颜色
  plain,

  /// 强调色（和标题装饰同一个颜色）
  accent,

  /// 淡色（和页眉页脚同一个颜色）
  faint,
}

/// 段落样式。为 null 的项按 [role] 取阅读设置里的默认值（统一排版时全部为 null）。
class BlockStyle {
  const BlockStyle({
    this.role = BlockRole.body,
    this.align,
    this.indent,
    this.fontScale,
    this.before,
    this.after,
    this.left = 0,
    this.bold = false,
    this.italic = false,
    this.chapterHead = false,
    this.breakBefore = false,
    this.tone = TextTone.plain,
    this.tracking = 0,
    this.fixed = false,
    this.centerPage = false,
    this.imageWidth,
  });

  static const body = BlockStyle();
  static const title = BlockStyle(role: BlockRole.title);
  static const image = BlockStyle(
    align: TextAlign.center,
    before: 0.5,
    after: 0.5,
  );
  static const rule = BlockStyle(before: 0.5, after: 0.5);

  /// TXT 的卷名：居中的大字，整页上下居中；不套章节标题的竖线 / 印章样式
  static const volumeTitle = BlockStyle(
    role: BlockRole.title,
    align: TextAlign.center,
    indent: 0,
    fontScale: 1.7,
    after: 0.6,
    bold: true,
    tone: TextTone.accent,
    tracking: 0.12,
    fixed: true,
    centerPage: true,
  );

  /// 卷名后面的卷首语：从新的一页开始
  static const afterVolume = BlockStyle(breakBefore: true);

  final BlockRole role;
  final TextAlign? align;

  /// 首行缩进（字数）
  final double? indent;

  /// 字号（相对正文字号的倍数）
  final double? fontScale;

  /// 段前、段后间距（字号的倍数）
  final double? before;
  final double? after;

  /// 左侧缩进（字号的倍数；引用、列表）
  final double left;
  final bool bold;
  final bool italic;

  /// 目录里某一章的标题（一个文件里放了好几章时，章节标题在文件中间）：按章节标题样式装饰
  final bool chapterHead;

  /// 从新的一页开始（一个文件里的第二章、第三章……）
  final bool breakBefore;

  // 以下几项只有大备书库的书会用到（见 xhtml_converter.dart 的 dabeiBlockStyle）

  /// 文字颜色
  final TextTone tone;

  /// 额外的字间距（字号的倍数）：篇名、扉页上疏朗的字
  final double tracking;

  /// 版式由书决定：不套阅读设置里的章节标题样式
  final bool fixed;

  /// 这一页只有这类段落时整页上下居中（扉页、结尾页）
  final bool centerPage;

  /// 图片显示的宽度、分隔线的长度（字号的倍数；印章这种小图按字号缩放，在高分辨率屏上也清楚）
  final double? imageWidth;

  /// 改成标题段落（其他样式不变）
  BlockStyle asTitle({bool chapterHead = false, bool breakBefore = false}) =>
      BlockStyle(
        role: BlockRole.title,
        align: align,
        indent: 0,
        fontScale: fontScale,
        before: before,
        after: after,
        left: left,
        bold: bold,
        italic: italic,
        chapterHead: chapterHead,
        breakBefore: breakBefore,
        tone: tone,
        tracking: tracking,
        fixed: fixed,
        centerPage: centerPage,
        imageWidth: imageWidth,
      );

  /// 左侧缩进再加 [by]（大备书库的段落放在引文、书信里时，跟着往里缩）
  BlockStyle withLeft(double by) => by == 0
      ? this
      : BlockStyle(
          role: role,
          align: align,
          indent: indent,
          fontScale: fontScale,
          before: before,
          after: after,
          left: left + by,
          bold: bold,
          italic: italic,
          chapterHead: chapterHead,
          breakBefore: breakBefore,
          tone: tone,
          tracking: tracking,
          fixed: fixed,
          centerPage: centerPage,
          imageWidth: imageWidth,
        );

  @override
  bool operator ==(Object other) =>
      other is BlockStyle &&
      other.role == role &&
      other.align == align &&
      other.indent == indent &&
      other.fontScale == fontScale &&
      other.before == before &&
      other.after == after &&
      other.left == left &&
      other.bold == bold &&
      other.italic == italic &&
      other.chapterHead == chapterHead &&
      other.breakBefore == breakBefore &&
      other.tone == tone &&
      other.tracking == tracking &&
      other.fixed == fixed &&
      other.centerPage == centerPage &&
      other.imageWidth == imageWidth;

  @override
  int get hashCode => Object.hash(
    role,
    align,
    indent,
    fontScale,
    before,
    after,
    left,
    bold,
    italic,
    chapterHead,
    breakBefore,
    tone,
    tracking,
    fixed,
    centerPage,
    imageWidth,
  );
}

/// 段落里带样式的一段文字，或者一张行内图片（生僻字图片、表情等），或者段内被净化隐藏的一截。
class StyledRun {
  const StyledRun(
    this.start,
    this.end,
    this.style, {
    this.image,
    this.hidden,
    this.note,
  });

  final int start;
  final int end;
  final RunStyle style;

  /// 行内图片（这时 [start]..[end] 是一个 U+FFFC）
  final ImageRef? image;

  /// 段内被净化隐藏的文字，显示成一个"广"字标记（这时 [start]..[end] 是一个 U+FFFC）
  final HiddenText? hidden;

  /// 注释标记：这一截（原文的"[1]""①"或注释小图标）显示成一个彩色的"注"字小圆圈，点开看注释。
  /// 原文的字不删（位置、笔记都按原文算），只是画的时候第一个字换成圆圈、其余的字不占地方
  final FootnoteRef? note;
}

/// 注释：[target] 是注释所在的位置（zip 里的路径#锚点），[text] 是注释内容——
/// 注释和正文在同一个文件里时转换时就取出来了；在别的文件里（书末注释）时为 null，点开时再去读。
class FootnoteRef {
  const FootnoteRef(this.target, [this.text]);

  final String target;
  final String? text;

  @override
  bool operator ==(Object other) =>
      other is FootnoteRef && other.target == target && other.text == text;

  @override
  int get hashCode => Object.hash(target, text);
}

/// 被净化隐藏的文字：显示成灰色"广"字小圆圈，点开可以看原文、恢复显示。
class HiddenText {
  const HiddenText(this.text, this.ruleId);

  /// 原文
  final String text;

  /// 是哪条规则隐藏的
  final String ruleId;
}

/// 整段被净化隐藏：只显示一个"广"字标记（连续几段广告合成一个）。
class HiddenBlock extends ContentBlock {
  const HiddenBlock({required super.offset, required this.hidden});

  final HiddenText hidden;
}

class RunStyle {
  const RunStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.scale = 1,
    this.script = 0,
    this.color,
    this.invisible = false,
    this.tone = TextTone.plain,
    this.lineHeight,
  });

  final bool bold;
  final bool italic;
  final bool underline;

  /// 字号倍数（相对段落）
  final double scale;

  /// 1 = 上标，-1 = 下标
  final int script;

  /// 文字颜色（章节标题的序号、名称用强调色时）；null 用段落的颜色
  final Color? color;

  /// 照样排（下标对得上原文）但不显示、不占地方（标题拆成两行时，序号和名称中间多出来的分隔符）
  final bool invisible;

  /// 颜色用途（[color] 为 null 时用）
  final TextTone tone;

  /// 这几个字所在的行至少多高（这几个字字号的倍数，行距上下平分）；null 照段落的行距。
  /// 印章样式的章节标题用它把序号那一行撑高，印章上下留出地方
  final double? lineHeight;

  bool get isPlain =>
      !bold &&
      !italic &&
      !underline &&
      scale == 1 &&
      script == 0 &&
      color == null &&
      !invisible &&
      tone == TextTone.plain &&
      lineHeight == null;

  @override
  bool operator ==(Object other) =>
      other is RunStyle &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.scale == scale &&
      other.script == script &&
      other.color == color &&
      other.invisible == invisible &&
      other.tone == tone &&
      other.lineHeight == lineHeight;

  @override
  int get hashCode => Object.hash(
    bold,
    italic,
    underline,
    scale,
    script,
    color,
    invisible,
    tone,
    lineHeight,
  );
}
