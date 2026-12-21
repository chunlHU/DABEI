import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show SizedBox, WidgetSpan;

import '../../../app/strings.dart';
import 'cjk_spacing.dart';
import 'content.dart';
import 'title_style.dart';
import 'vertical.dart';

export 'title_style.dart'
    show ChapterEnd, TitleLook, TitleStyle, titleLookForBook, titleTones;

/// 阅读排版参数（来自用户的阅读设置）。
class ReaderTypography {
  const ReaderTypography({
    this.fontSize = 19,
    this.lineHeight = 1.8,
    this.paragraphSpacing = 0.5,
    this.titleScale = 1.3,
    this.textColor = const Color(0xFF2B2B2B),
    this.secondaryColor = const Color(0xFF8A8580),
    this.background = const Color(0xFFFBFAF7),
    this.texture,
    this.fontFamily,
    this.latinFamily,
    this.latinScale = 1,
    this.uiFontFamily,
    this.indent = 2,
    this.justify = true,
    this.dimImages = false,
    this.fontWeight = 330,
    this.fakeBold = 0,
    this.letterSpacing = 0.02,
    this.titleStyle = TitleStyle.classic,
    this.titleTone = 0,
    this.chapterEnd = ChapterEnd.none,
    this.vertical = false,
  });

  /// 竖排：从上往下、从右往左（见 vertical.dart）
  final bool vertical;

  /// 章节标题的样式、章末的样式
  final TitleStyle titleStyle;
  final ChapterEnd chapterEnd;

  /// 标题配色（[titleTones] 里的第几种）
  final int titleTone;

  bool get _darkPaper => background.computeLuminance() < 0.25;

  /// 标题色条、印章、标题字的颜色：暗深的一种颜色，深色背景上换成浅一些的同色系
  Color get titleColor {
    final tone = titleTones[titleTone % titleTones.length];
    return _darkPaper ? tone.dark : tone.light;
  }

  /// 印章里的字：浅色背景上是米白（像印泥里留出的纸色），深色背景上印章浅、字用背景色
  Color get sealInk => _darkPaper ? background : const Color(0xFFF7F0E1);

  /// 标题装饰用的强调色：浅色背景上是深酒红，深色背景上是浅一些的玫瑰色
  Color get accent => background.computeLuminance() < 0.25
      ? const Color(0xFFC98A90)
      : const Color(0xFF6E1E2C);

  final double fontSize;

  /// 正文字重（300 细 – 700 粗）；标题、加粗的字在这个基础上再粗一档。
  /// 默认 330：小米的系统字体 MiSans 是可变字体，系统界面用的是它的默认粗细 330；
  /// Flutter 的"常规"是 400，同一个字墨量多 17%，看着粗一圈。字体只有常规体时照样显示常规体
  final int fontWeight;

  FontWeight get _bodyWeight => FontWeight(fontWeight.clamp(100, 900));

  /// 下载的字体只有常规体一个字重：引擎只在要 600 以上时整体加粗一次，细、标准、粗之间看不出差别。
  /// 这时画页面时把正文再错开一点点叠画几遍（[boldPasses]）加粗：1–3 档，
  /// 大致对应同一款字体的 Medium、SemiBold、Bold（按思源宋体几个字重的墨量比过）；0 不加粗。
  final int fakeBold;

  /// 叠画的几遍相对原位置错开多少（字号的倍数）
  static const _boldPasses = [
    <Offset>[],
    [Offset(0.005, 0)],
    [Offset(0.023, 0)],
    [Offset(0.026, 0), Offset(0, 0.026)],
  ];

  /// 正文要再叠画的几遍（像素）
  List<Offset> get boldPasses => [
    for (final o in _boldPasses[fakeBold.clamp(0, 3)]) o * fontSize,
  ];

  /// 标题、加粗：比正文粗两档（至少 600）
  FontWeight get boldWeight =>
      FontWeight(max(fontWeight + 200, 600).clamp(100, 900));

  /// 字间距（字号的倍数）
  final double letterSpacing;

  /// 行高（字号的倍数）
  final double lineHeight;

  /// 段落间距（字号的倍数）
  final double paragraphSpacing;
  final double titleScale;
  final Color textColor;

  /// 页眉页脚等次要文字
  final Color secondaryColor;
  final Color background;

  /// 背景图（纸纹）：铺满整页，盖住 [background]；纯色主题为 null。
  /// 只影响画页面，不影响排版——但和颜色一样算在排版参数里，换了背景整章重画
  final ui.Image? texture;
  final String? fontFamily;

  /// 英文字母、数字用的字体（null = 跟着 [fontFamily]）
  final String? latinFamily;

  /// 英文字母、数字的字号是正文字号的几倍（中英文字体放在一起时的大小微调）
  final double latinScale;

  /// 英文要单独排（换了英文字体或调了英文字号）
  bool get splitsLatin => latinFamily != null || latinScale != 1;

  /// 只给截图自查工具用（tools/screens）：测试环境的默认字体没有中文，指定一个；App 里始终为 null
  static String? debugFontFamily;

  /// 页眉页脚（章节名、页码、时间）用的界面字体：书正文以外的字都跟界面字体走
  final String? uiFontFamily;

  /// 正文首行缩进（字数）
  final int indent;

  /// 正文两端对齐
  final bool justify;

  /// 深色主题下图片稍微调暗，不刺眼
  final bool dimImages;

  @override
  bool operator ==(Object other) =>
      other is ReaderTypography &&
      other.fontSize == fontSize &&
      other.lineHeight == lineHeight &&
      other.paragraphSpacing == paragraphSpacing &&
      other.titleScale == titleScale &&
      other.textColor == textColor &&
      other.secondaryColor == secondaryColor &&
      other.background == background &&
      identical(other.texture, texture) &&
      other.fontFamily == fontFamily &&
      other.latinFamily == latinFamily &&
      other.latinScale == latinScale &&
      other.uiFontFamily == uiFontFamily &&
      other.indent == indent &&
      other.justify == justify &&
      other.dimImages == dimImages &&
      other.fontWeight == fontWeight &&
      other.fakeBold == fakeBold &&
      other.letterSpacing == letterSpacing &&
      other.titleStyle == titleStyle &&
      other.titleTone == titleTone &&
      other.chapterEnd == chapterEnd &&
      other.vertical == vertical;

  @override
  int get hashCode => Object.hash(
    fontSize,
    lineHeight,
    paragraphSpacing,
    titleScale,
    textColor,
    secondaryColor,
    background,
    texture,
    fontFamily,
    Object.hash(latinFamily, latinScale),
    uiFontFamily,
    indent,
    justify,
    dimImages,
    fontWeight,
    fakeBold,
    letterSpacing,
    titleStyle,
    titleTone,
    Object.hash(chapterEnd, vertical),
  );

  static const _locale = Locale('zh', 'CN');

  // 行距上下平分（像网页的 line-height）：默认按字体的上下比例分，中文字体上面留得多，
  // 字在行里偏下，页面最上面一行离页眉也显得远
  TextStyle get body => TextStyle(
    fontSize: fontSize,
    height: lineHeight,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: fontSize * letterSpacing,
    color: textColor,
    fontFamily: fontFamily ?? debugFontFamily,
    fontWeight: _bodyWeight,
    locale: _locale,
  );

  TextStyle get title => TextStyle(
    fontSize: fontSize * titleScale,
    height: 1.5,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: fontSize * titleScale * letterSpacing,
    color: textColor,
    fontFamily: fontFamily ?? debugFontFamily,
    fontWeight: boldWeight,
    locale: _locale,
  );

  /// 段落的 strut：每一行都是同样的高度（见 [_layoutText]）。
  StrutStyle strutFor(TextStyle style, {required bool force}) => StrutStyle(
    fontFamily: style.fontFamily,
    fontSize: style.fontSize,
    height: style.height,
    leadingDistribution: TextLeadingDistribution.even,
    forceStrutHeight: force,
  );

  static final _punctCache =
      <(String?, double, int, FontStyle?), Map<int, double>>{};

  static final _decoCache = <(String?, double, double, int), double>{};

  /// 从一行的中线往下多远，是"这一行字的底和下一行字的顶"正中间（划线、波浪线、笔记小点画在这里）。
  ///
  /// 中文字的墨迹大约在基线上 0.88、基线下 0.12 个字号；字体自己报的上下高度常常比这大、而且上下不均
  /// （下面留得多），所以行框的底边往往离下一行的字更近，直接画在行框底边会贴到下一行。
  double get decoBelowCenter => _decoCache.putIfAbsent(
    (fontFamily ?? debugFontFamily, fontSize, lineHeight, _bodyWeight.value),
    () {
      final style = body;
      final painter = TextPainter(
        text: TextSpan(text: '国', style: style),
        strutStyle: strutFor(style, force: true),
        textDirection: TextDirection.ltr,
      )..layout();
      final m = painter.computeLineMetrics().first;
      painter.dispose();
      // 行中线在 height / 2；墨迹中间在基线上 0.38 个字号；两行墨迹之间的正中间再往下半行
      return m.baseline - fontSize * 0.38;
    },
  );

  /// 上下两行字之间的空隙大约多高（像素）：波浪线的起伏不超过它
  double get inkGap => max(0, fontSize * (lineHeight - 1));

  /// 引号、省略号、破折号在这个字体里实际有多宽（像素）。系统字体里它们常常是西文的窄引号。
  Map<int, double> punctWidths(TextStyle style) {
    final key = (
      style.fontFamily,
      style.fontSize ?? fontSize,
      style.fontWeight?.value ?? 400,
      style.fontStyle,
    );
    return _punctCache[key] ??= () {
      if (_punctCache.length > 64) _punctCache.clear();
      final out = <int, double>{};
      for (final c in ambiguousPunct) {
        final p = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(c),
            style: TextStyle(
              fontFamily: style.fontFamily,
              fontSize: style.fontSize ?? fontSize,
              fontWeight: style.fontWeight,
              fontStyle: style.fontStyle,
              locale: _locale,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        out[c] = p.width;
        p.dispose();
      }
      return out;
    }();
  }

  TextStyle get small => TextStyle(
    fontSize: 12,
    color: secondaryColor,
    fontFamily: uiFontFamily ?? debugFontFamily,
    // 和界面一样的字重
    fontWeight: const FontWeight(330),
    locale: _locale,
  );

  /// 段落的文字样式：样式里没写的按段落类型取默认值。
  TextStyle blockStyle(BlockStyle s) {
    final base = s.role == BlockRole.title ? title : body;
    final scale =
        s.fontScale ??
        switch (s.role) {
          BlockRole.title => titleScale,
          BlockRole.heading => 1.1,
          BlockRole.body => 1.0,
        };
    return base.copyWith(
      fontSize: fontSize * scale,
      letterSpacing: fontSize * scale * (letterSpacing + s.tracking),
      fontWeight: s.bold || s.role != BlockRole.body ? boldWeight : _bodyWeight,
      fontStyle: s.italic ? FontStyle.italic : FontStyle.normal,
      color: toneColor(s.tone),
    );
  }

  /// 文字颜色用途对应的颜色
  Color toneColor(TextTone tone) => switch (tone) {
    TextTone.plain => textColor,
    TextTone.accent => accent,
    TextTone.faint => secondaryColor,
  };

  /// 段前、段后间距（像素）。
  (double, double) blockSpacing(BlockStyle s) {
    final (before, after) = switch (s.role) {
      BlockRole.title => (1.0, 1.4),
      BlockRole.heading => (0.8, 0.6),
      BlockRole.body => (0.0, paragraphSpacing),
    };
    return ((s.before ?? before) * fontSize, (s.after ?? after) * fontSize);
  }
}

/// 页面尺寸与正文区域（正文区域之外是页眉、页脚和边距）。
class PageGeometry {
  const PageGeometry({
    required this.size,
    required this.body,
    this.spread = false,
  });

  /// 根据屏幕尺寸、安全区（刘海、手势条）和左右页边距 [side] 算出正文区域。
  /// [maxBodyWidth]：正文最宽多少（平板横屏时一行太长不好读，多出来的宽度留作两边的空白）。
  /// [spread]：左右两页并排，每页占一半宽（[size] 是一页的尺寸）。
  factory PageGeometry.forScreen(
    Size size,
    EdgeInsets safe, {
    double side = 24,
    double? maxBodyWidth,
    bool spread = false,
  }) {
    if (spread) {
      size = Size(size.width / 2, size.height);
      // 两页并排时每页左右多留些白（外侧和中间书缝都是），一行不会贴着书缝
      side = max(side, size.width * spreadMargin);
    }
    if (maxBodyWidth != null && size.width - side * 2 > maxBodyWidth) {
      side = (size.width - maxBodyWidth) / 2;
    }
    const headerH = 36.0, footerH = 32.0;
    final top = safe.top + headerH;
    final bottom = safe.bottom + footerH;
    return PageGeometry(
      size: size,
      spread: spread,
      body: Rect.fromLTRB(
        side,
        top,
        size.width - side,
        max(top + 1, size.height - bottom),
      ),
    );
  }

  /// 两页并排时每页左右至少留出页宽的多少
  static const spreadMargin = 0.065;

  /// 屏幕至少多宽、而且横着时才两页并排（每页约 450 宽，和大一点的手机竖屏差不多）
  static const spreadMinWidth = 900.0;

  /// 这么大的地方能不能两页并排
  static bool canSpread(Size size) =>
      size.width >= spreadMinWidth && size.width > size.height;

  /// 一页的尺寸（两页并排时是半个屏幕）
  final Size size;
  final Rect body;

  /// 左右两页并排：翻页一次翻两页
  final bool spread;

  /// 竖排时排版用的几何：正文区域转 90°（宽高对调、从原点开始），按横排排好再转回来画
  PageGeometry get turned => PageGeometry(
    size: Size(size.height, size.width),
    body: Rect.fromLTWH(0, 0, body.height, body.width),
    spread: spread,
  );

  @override
  bool operator ==(Object other) =>
      other is PageGeometry &&
      other.size == size &&
      other.body == body &&
      other.spread == spread;

  @override
  int get hashCode => Object.hash(size, body, spread);
}

/// 排好版的一个内容块（段落、图片或分隔线）。
class LaidOutParagraph {
  LaidOutParagraph({
    required this.offset,
    required this.text,
    required this.painter,
    required this.indent,
    this.prefixLength = 0,
    required this.lineTops,
    required this.lineBottoms,
    required this.lineStarts,
    required this.isTitle,
    required this.generated,
    required this.spacingBefore,
    required this.spacingAfter,
    this.left = 0,
    this.width = 0,
    this.image,
    this.imageSize,
    this.isRule = false,
    this.ruleLength,
    this.inlines = const [],
    this.hidden,
    this.decor,
    this.upright,
    this.lineBaselines = const [],
  });

  /// 竖排：立着画的字（排版时透明占位）；横排、没有这样的字时为 null
  final UprightGlyphs? upright;

  /// 竖排：每一行的基线（段落排版坐标），立着画字时对齐用
  final List<double> lineBaselines;

  /// 段落排版坐标里纵坐标 [y] 所在那一行的基线
  double baselineAt(double y) {
    var line = 0;
    while (line < lineBottoms.length - 1 && y >= lineBottoms[line]) {
      line++;
    }
    return line < lineBaselines.length ? lineBaselines[line] : y;
  }

  /// 章节开头的标题（标题样式不是默认时）：画色条、细线、大序号等装饰
  final TitleDecor? decor;

  /// 位置（见 [ParaPosition.offset]）
  final int offset;

  /// 段落原文（不含缩进）；图片和分隔线为空
  final String text;

  /// 文字段落的排版结果；图片和分隔线为 null
  final TextPainter? painter;

  /// 首行缩进（字数）
  final int indent;

  /// 显示文本里段首多出来的字符数：有缩进时是 1（缩进是段首一个占位，宽度 = 缩进的字数，
  /// 不用全角空格——两端对齐时段首的空格会被压成 0 宽，缩进就没了）
  final int prefixLength;
  final List<double> lineTops;
  final List<double> lineBottoms;

  /// 每一行第一个字在显示文本（含缩进）中的下标
  final List<int> lineStarts;
  final bool isTitle;

  /// 原文里没有、补出来的标题
  final bool generated;
  final double spacingBefore;
  final double spacingAfter;

  /// 相对正文区域左边的缩进（像素）和可用宽度
  final double left;
  final double width;

  /// 图片块：图片和显示尺寸
  final ImageRef? image;
  final Size? imageSize;
  final bool isRule;

  /// 分隔线的长度（像素）；null 时为段落宽度的三分之一
  final double? ruleLength;

  /// 整段被净化隐藏（画一个"广"字标记）
  final HiddenText? hidden;

  /// 行内的占位：图片（[ImageRef]）、被隐藏的一截（[HiddenText]）或注释标记（[FootnoteRef]），
  /// 顺序与 [TextPainter.inlinePlaceholderBoxes] 一致
  final List<Object> inlines;

  Iterable<ImageRef> get inlineImages => inlines.whereType<ImageRef>();

  int get lineCount => lineTops.length;

  /// 原文第 [char] 个字所在的行。
  int lineOfChar(int char) {
    final c = char + prefixLength;
    var line = 0;
    for (var i = 0; i < lineStarts.length; i++) {
      if (lineStarts[i] <= c) line = i;
    }
    return line;
  }

  /// 第 [line] 行第一个字是原文的第几个字。
  int charOfLine(int line) => max(0, lineStarts[line] - prefixLength);

  void dispose() => painter?.dispose();
}

/// 页面上的一段连续的行（来自同一个段落）。
class PageFragment {
  const PageFragment(this.para, this.firstLine, this.lastLine, this.y);

  final int para;
  final int firstLine;
  final int lastLine;

  /// 这段第一行在正文区域内的纵坐标
  final double y;
}

class LayoutPage {
  const LayoutPage({
    required this.index,
    required this.fragments,
    required this.startOffset,
    required this.startChar,
    this.endMark,
  });

  /// 章末装饰画在哪里（正文区域里的纵坐标，装饰的中线）；这一页不是章末、或者放不下时为 null
  final double? endMark;

  /// 在本章中是第几页
  final int index;
  final List<PageFragment> fragments;

  /// 页首第一个字：所在段落的位置、是这段的第几个字（用于记住阅读位置）
  final int startOffset;
  final int startChar;
}

/// 一个章节排版后的结果。
class SectionLayout {
  SectionLayout(
    this.content,
    this.paragraphs,
    this.pages,
    this.geometry,
    this.typography,
  );

  final SectionContent content;
  final List<LaidOutParagraph> paragraphs;
  final List<LayoutPage> pages;
  final PageGeometry geometry;
  final ReaderTypography typography;

  int get pageCount => pages.length;

  /// 竖排（见 vertical.dart）：段落、分页都按转过 90° 的正文区域排，页面坐标和排版坐标要换算
  bool get vertical => typography.vertical;

  /// 排版坐标里的正文区域：横排就是页面上的正文区域；竖排是转过来的（从原点开始，宽高对调）
  Rect get _body => vertical ? geometry.turned.body : geometry.body;

  /// 页面坐标 → 排版坐标（竖排：页面上从上往下是排版的从左往右，从右往左是排版的从上往下）
  Offset toLayout(Offset p) {
    if (!vertical) return p;
    final b = geometry.body;
    return Offset(p.dy - b.top, b.right - p.dx);
  }

  /// 排版坐标里的方框 → 页面坐标
  Rect toPage(Rect r) {
    if (!vertical) return r;
    final b = geometry.body;
    return Rect.fromLTRB(
      b.right - r.bottom,
      b.top + r.left,
      b.right - r.top,
      b.top + r.right,
    );
  }

  Rect _rectToLayout(Rect r) =>
      Rect.fromPoints(toLayout(r.topLeft), toLayout(r.bottomRight));

  /// 阅读位置所在的页：段落位置 [offset]、这段第 [char] 个字（这段共 [len] 个字，
  /// 用于换编码后按比例换算）。[offset] 落在段落中间时取这段的开头。
  int pageOf(int offset, [int char = 0, int len = 0]) {
    final at = locateLine(paragraphs, offset, char, len);
    if (at == null) return 0;
    final (k, line) = at;
    for (final page in pages) {
      for (final f in page.fragments) {
        if (f.para == k && line >= f.firstLine && line <= f.lastLine) {
          return page.index;
        }
      }
    }
    return 0;
  }

  /// 阅读位置是不是正好在某一页的页首（是的话重新打开时不需要按这个位置重新分页）。
  bool startsPageAt(int offset, [int char = 0, int len = 0]) {
    final at = locateLine(paragraphs, offset, char, len);
    if (at == null) return true;
    final page = pages[pageOf(offset, char, len)];
    for (final f in page.fragments) {
      if (paragraphs[f.para].generated) continue;
      return f.para == at.$1 && f.firstLine == at.$2;
    }
    return false;
  }

  /// 页面上 [point]（页面坐标）处是哪一段（下标）的第几个字；点在空白处、图片上时返回 null。
  /// 给的是离手指最近的两个字之间的位置（光标位置），拖选的两端用它。
  (int, int)? hitTest(LayoutPage page, Offset point) {
    final hit = _positionAt(page, point);
    if (hit == null) return null;
    final (k, pos) = hit;
    final p = paragraphs[k];
    return (k, (pos.offset - p.prefixLength).clamp(0, p.text.length));
  }

  /// 手指压着的那个字：哪一段（下标）的第几个字（[hitTest] 给的是字与字之间的位置；
  /// 按在一个字的右半边时那里是下一个字的前面，这里还是这个字）。长按选词用。
  (int, int)? charAt(LayoutPage page, Offset point) {
    final hit = _positionAt(page, point);
    if (hit == null) return null;
    final (k, pos) = hit;
    final p = paragraphs[k];
    if (p.text.isEmpty) return null;
    final at = pos.affinity == TextAffinity.upstream
        ? pos.offset - 1
        : pos.offset;
    return (k, (at - p.prefixLength).clamp(0, p.text.length - 1));
  }

  (int, TextPosition)? _positionAt(LayoutPage page, Offset at) {
    final body = _body;
    final point = toLayout(at);
    for (final f in page.fragments) {
      final p = paragraphs[f.para];
      final top = body.top + f.y;
      final bottom = top + p.lineBottoms[f.lastLine] - p.lineTops[f.firstLine];
      if (point.dy < top || point.dy > bottom) continue;
      final painter = p.painter;
      if (painter == null || p.generated) return null;
      final local = Offset(
        point.dx - body.left - p.left,
        point.dy - top + p.lineTops[f.firstLine],
      );
      return (f.para, painter.getPositionForOffset(local));
    }
    return null;
  }

  /// 第 [k] 段第 [char] 个字所在的词（段内的字的范围，止点不含）：中文按系统的分词，
  /// 太长的（超过 [maxWord] 个字）、标点和空白只选这一个字。长按拖选刚按下去时选中的就是它。
  (int, int) wordAt(int k, int char, {int maxWord = 6}) {
    final p = paragraphs[k];
    final text = p.text;
    if (text.isEmpty) return (0, 0);
    final c = char.clamp(0, text.length - 1);
    final single = (c, c + 1);
    final painter = p.painter;
    if (painter == null) return single;
    final r = painter.getWordBoundary(TextPosition(offset: c + p.prefixLength));
    final s = r.start - p.prefixLength, e = r.end - p.prefixLength;
    if (s < 0 || e > text.length || s > c || e <= c || e - s > maxWord) {
      return single;
    }
    if (text.substring(s, e).trim().isEmpty) return single;
    return (s, e);
  }

  /// [page] 上纵向 [top]–[bottom]（页面坐标）碰到的文字段落（下标，从上到下；图片、标题占位等不算）。拖动选段落用。
  /// 竖排时给的是横向的范围（页面坐标的左右）。
  List<int> paragraphsIn(LayoutPage page, double top, double bottom) {
    final body = _body;
    if (vertical) {
      final b = geometry.body;
      (top, bottom) = (b.right - bottom, b.right - top);
    }
    return [
      for (final f in page.fragments)
        if (paragraphs[f.para] case final p
            when p.painter != null && !p.generated && p.text.trim().isNotEmpty)
          if (body.top + f.y <= bottom &&
              body.top +
                      f.y +
                      p.lineBottoms[f.lastLine] -
                      p.lineTops[f.firstLine] >=
                  top)
            f.para,
    ];
  }

  /// 框住的文字（[r] 是页面坐标里的矩形，框选笔记用）：从框住的第一行的左边到最后一行的右边。
  /// 返回起止（段落下标, 段内第几个字），止点不含；没框到文字时返回 null。
  ({(int, int) start, (int, int) end})? textIn(LayoutPage page, Rect box) {
    final body = _body;
    final r = _rectToLayout(box);
    final lines = <(int, int, double, double)>[]; // 段落、行、行顶、行底（页面坐标）
    for (final f in page.fragments) {
      final p = paragraphs[f.para];
      if (p.painter == null || p.generated) continue;
      for (var line = f.firstLine; line <= f.lastLine; line++) {
        final top = body.top + f.y + p.lineTops[line] - p.lineTops[f.firstLine];
        final bottom = top + p.lineBottoms[line] - p.lineTops[line];
        // 这一行有三成以上在框里才算
        final overlap = min(bottom, r.bottom) - max(top, r.top);
        if (overlap >= (bottom - top) * 0.3) {
          lines.add((f.para, line, top, bottom));
        }
      }
    }
    if (lines.isEmpty) return null;
    int charAt((int, int, double, double) l, double x) {
      final (k, line, _, _) = l;
      final p = paragraphs[k];
      // 这一行的竖直中点（段落排版坐标）
      final local = Offset(
        x - body.left - p.left,
        (p.lineTops[line] + p.lineBottoms[line]) / 2,
      );
      final i = p.painter!.getPositionForOffset(local).offset - p.prefixLength;
      final lineStart = p.charOfLine(line);
      final lineEnd = line + 1 < p.lineCount
          ? p.charOfLine(line + 1)
          : p.text.length;
      return i.clamp(lineStart, lineEnd);
    }

    final first = lines.first, last = lines.last;
    final s = charAt(first, r.left), e = charAt(last, r.right);
    if (first.$1 == last.$1 && e <= s) return null;
    return (start: (first.$1, s), end: (last.$1, e));
  }

  /// 选中范围（[textIn] / [sentenceAt] 的结果）在 [page] 上的高亮方框（页面坐标，框选笔记时显示框住了哪些字）。
  ///
  /// 字框按字体的上下沿算，中文字体的字框比字号高三成；行距小的时候上下两行的框会叠在一起，
  /// 半透明的高亮叠出一道深色的条。所以每个框都收在自己那一行的范围里，上下两行之间留一道缝。
  List<Rect> selectionBoxes(
    LayoutPage page,
    ({(int, int) start, (int, int) end}) range,
  ) {
    final body = _body;
    final (k1, c1) = range.start;
    final (k2, c2) = range.end;
    final out = <Rect>[];
    for (final f in page.fragments) {
      if (f.para < k1 || f.para > k2) continue;
      final p = paragraphs[f.para];
      final painter = p.painter;
      if (painter == null || p.generated) continue;
      final s = f.para == k1 ? c1 : 0;
      final e = f.para == k2 ? c2 : p.text.length;
      if (e <= s) continue;
      final top = p.lineTops[f.firstLine], bottom = p.lineBottoms[f.lastLine];
      final origin = Offset(body.left + p.left, body.top + f.y - top);
      for (final b in painter.getBoxesForSelection(
        TextSelection(
          baseOffset: s + p.prefixLength,
          extentOffset: e + p.prefixLength,
        ),
      )) {
        // 只要这一页上显示的那几行
        if (b.bottom <= top + 0.5 || b.top >= bottom - 0.5) continue;
        out.add(toPage(_withinLine(p, f, b.toRect()).shift(origin)));
      }
    }
    return out;
  }

  /// 把字框 [box]（段落排版坐标）收进它所在那一行的上下范围（上下各让出半个像素）
  static Rect _withinLine(LaidOutParagraph p, PageFragment f, Rect box) {
    final cy = box.center.dy;
    var line = f.firstLine;
    while (line < f.lastLine && cy >= p.lineBottoms[line]) {
      line++;
    }
    final top = max(box.top, p.lineTops[line] + selectionLineGap / 2);
    final bottom = min(box.bottom, p.lineBottoms[line] - selectionLineGap / 2);
    return bottom > top ? Rect.fromLTRB(box.left, top, box.right, bottom) : box;
  }

  /// [point] 处那一句（框很小、只点了一下时用）。
  ({(int, int) start, (int, int) end})? sentenceAt(
    LayoutPage page,
    Offset point,
  ) {
    final hit = hitTest(page, point);
    if (hit == null) return null;
    final (k, c) = hit;
    final (s, e) = sentenceRange(paragraphs[k].text, c);
    if (e <= s) return null;
    return (start: (k, s), end: (k, e));
  }

  /// 页面上 [point] 附近（[slop] 像素内）的"广"字标记；没有时返回 null。
  HiddenText? markerAt(LayoutPage page, Offset at, {double slop = 16}) {
    final body = _body;
    final point = toLayout(at);
    for (final f in page.fragments) {
      final p = paragraphs[f.para];
      final h = p.hidden;
      if (h == null) continue;
      final d = typography.fontSize * markerEm;
      final rect = Rect.fromLTWH(body.left + p.left, body.top + f.y, d, d);
      if (rect.inflate(slop).contains(point)) return h;
    }
    return _inlineAt<HiddenText>(page, at, slop)?.$1;
  }

  /// 页面上 [point] 附近的注释标记和它的位置（页面坐标）；没有时返回 null。
  /// 几个挨着的取最近的那个。
  (FootnoteRef, Rect)? footnoteAt(
    LayoutPage page,
    Offset point, {
    double slop = 12,
  }) => _inlineAt<FootnoteRef>(page, point, slop);

  (T, Rect)? _inlineAt<T>(LayoutPage page, Offset at, double slop) {
    final body = _body;
    final point = toLayout(at);
    (T, Rect)? best;
    var bestDist = double.infinity;
    for (final f in page.fragments) {
      final p = paragraphs[f.para];
      final painter = p.painter;
      if (painter == null || p.inlines.every((x) => x is! T)) continue;
      final top = body.top + f.y;
      final origin = Offset(body.left + p.left, top - p.lineTops[f.firstLine]);
      final boxes = painter.inlinePlaceholderBoxes ?? const <TextBox>[];
      for (var i = 0; i < boxes.length && i < p.inlines.length; i++) {
        final item = p.inlines[i];
        if (item is! T) continue;
        final hit = item as T;
        final rect = boxes[i].toRect().shift(origin);
        // 只看这一页上显示的行
        if (rect.top < top - 1 ||
            rect.bottom >
                top + p.lineBottoms[f.lastLine] - p.lineTops[f.firstLine] + 1) {
          continue;
        }
        if (!rect.inflate(slop).contains(point)) continue;
        final dist = (rect.center - point).distanceSquared;
        if (dist < bestDist) {
          bestDist = dist;
          best = (hit, toPage(rect));
        }
      }
    }
    return best;
  }

  /// 这一章用到的全部图片（预先解码用）
  Iterable<ImageRef> imagesOn(LayoutPage page) sync* {
    for (final f in page.fragments) {
      final p = paragraphs[f.para];
      if (p.image != null) yield p.image!;
      yield* p.inlineImages;
    }
  }

  void dispose() {
    for (final p in paragraphs) {
      p.dispose();
    }
  }
}

/// 阅读位置落在哪个段落（下标）的哪一行；章节里没有原文段落时为 null。
(int, int)? locateLine(
  List<LaidOutParagraph> paragraphs,
  int offset, [
  int char = 0,
  int len = 0,
]) {
  var k = -1;
  for (var i = 0; i < paragraphs.length; i++) {
    final p = paragraphs[i];
    if (p.generated) continue;
    if (p.offset <= offset) {
      k = i;
    } else {
      break;
    }
  }
  if (k < 0) return null;
  final p = paragraphs[k];
  var c = 0;
  if (p.offset == offset && char > 0) {
    c = len > 0 && len != p.text.length
        ? (char * p.text.length / len).round()
        : char;
    c = c.clamp(0, max(0, p.text.length - 1));
  }
  return (k, p.lineOfChar(c));
}

/// 行内图片的显示高度上限（字号的倍数）：生僻字、表情等小图跟文字一样大。
const _inlineImageMaxEm = 1.2;

/// "广"字标记的直径（字号的倍数）
const markerEm = 0.95;

/// 注释标记（彩色"注"字圆圈）的直径（字号的倍数）
const footnoteMarkEm = 0.82;

/// 排版一个章节：每个文字段落用 TextPainter 排版（首行缩进、两端对齐、标题样式等按段落样式），
/// 图片按页面宽度缩放，再按行分页。
///
/// 同样的内容、排版参数和页面尺寸，结果完全一样——所以记住"页首是哪个字"就能精确回到同一页。
///
/// [anchor] 是要打开的阅读位置：分页时在这一行强制换页，保证它正好是某一页的页首。
/// 这样即使上次是在临时首屏或别的分页方式下读的，重新打开时页面也一字不差
/// （代价是它前面可能有一页没排满，只有往回翻才看得到）。
SectionLayout layoutSection(
  SectionContent content,
  ReaderTypography t,
  PageGeometry g, {
  ParaPosition? anchor,
}) {
  final head = _titleHead(content, t);
  // 竖排按转过来的正文区域排（见 vertical.dart）
  final lg = t.vertical ? g.turned : g;
  return _paginate(
    content,
    [
      for (var i = 0; i < content.blocks.length; i++)
        _layoutBlockSafe(content.blocks[i], t, lg, head[i]),
    ],
    t,
    g,
    anchor,
  );
}

/// 排一段；这一段排不出来（书里有不规范的地方）时换成一句说明，整章照样能看、能往后翻。
LaidOutParagraph _layoutBlockSafe(
  ContentBlock b,
  ReaderTypography t,
  PageGeometry g, [
  _Head? head,
]) {
  try {
    if (head != null && b is TextBlock) {
      return _layoutTitle(b, head, t, g);
    }
    return _layoutBlock(b, t, g);
  } catch (e) {
    debugPrint('排版出错（偏移 ${b.offset}）：$e');
    return _layoutBlock(
      TextBlock(
        offset: b.offset,
        text: S.readerBlockBroken,
        style: const BlockStyle(align: TextAlign.center, indent: 0),
      ),
      t,
      g,
    );
  }
}

/// 分片排版：每片最多 [slice]，片与片之间让出主线程；翻页动画进行时等动画结束再排，
/// 所以后台排版相邻章节不会挤占动画的帧。结果和 [layoutSection] 完全一样。
///
/// [cancelled] 返回 true 时放弃（释放已排好的段落）并返回 null。[cpuMs] 记录实际排版耗时（不含等待）。
Future<SectionLayout?> layoutSectionSliced(
  SectionContent content,
  ReaderTypography t,
  PageGeometry g, {
  ParaPosition? anchor,
  Duration slice = const Duration(milliseconds: 4),
  bool Function()? cancelled,
  void Function(int cpuMs)? cpuMs,
}) async {
  final blocks = content.blocks;
  final head = _titleHead(content, t);
  final lg = t.vertical ? g.turned : g;
  final paras = <LaidOutParagraph>[];
  var i = 0;
  var cpu = 0;
  while (i < blocks.length) {
    await waitForNoAnimation();
    if (cancelled?.call() ?? false) {
      for (final p in paras) {
        p.dispose();
      }
      return null;
    }
    final sw = Stopwatch()..start();
    while (i < blocks.length && sw.elapsed < slice) {
      paras.add(_layoutBlockSafe(blocks[i], t, lg, head[i]));
      i++;
    }
    cpu += sw.elapsedMilliseconds;
    // 让出主线程：排队的触摸事件、下一帧先处理
    await Future<void>.delayed(Duration.zero);
  }
  final sw = Stopwatch()..start();
  final layout = _paginate(content, paras, t, g, anchor);
  cpuMs?.call(cpu + sw.elapsedMilliseconds);
  return layout;
}

/// 有动画在跑（动画每帧都会登记下一帧的回调）就等这一帧画完再看。
/// 不用调度器的空闲任务：它在动画期间会不停地重新检查，白白占 CPU。
/// 最多等 [limit]：有一直不停的动画时也不能让后面的章节永远排不出来。
Future<void> waitForNoAnimation({
  Duration limit = const Duration(milliseconds: 1500),
}) async {
  final b = SchedulerBinding.instance;
  final sw = Stopwatch()..start();
  while (b.transientCallbackCount > 0 && sw.elapsed < limit) {
    await b.endOfFrame;
  }
}

SectionLayout _paginate(
  SectionContent content,
  List<LaidOutParagraph> paras,
  ReaderTypography t,
  PageGeometry g,
  ParaPosition? anchor,
) {
  final anchorAt = anchor == null
      ? null
      : locateLine(paras, anchor.offset, anchor.char, anchor.len);

  // 分页（竖排时按转过来的正文区域：一页能放几列）
  final bodyH = t.vertical ? g.body.width : g.body.height;
  final pages = <LayoutPage>[];
  var frags = <PageFragment>[];
  var y = 0.0;
  // 上一段的段后间距（和下一段的段前间距取较大的，跟网页一样）
  var gap = 0.0;

  double? endMark;

  void flush() {
    if (frags.isEmpty) return;
    var start = content.start, startChar = 0;
    for (final f in frags) {
      final p = paras[f.para];
      if (p.generated) continue;
      start = p.offset;
      startChar = p.charOfLine(f.firstLine);
      break;
    }
    if (frags.every((f) => paras[f.para].generated)) {
      // 这一页只有补出来的标题：位置记为下一段的开头
      final next = paras.indexWhere((p) => !p.generated);
      if (next >= 0) start = paras[next].offset;
    }
    // 扉页、结尾页（大备书库）：整页上下居中
    if (frags.isNotEmpty &&
        frags.every((f) {
          final b = f.para < content.blocks.length
              ? content.blocks[f.para]
              : null;
          return b != null && b.style.centerPage;
        })) {
      final shift = max(0.0, (bodyH - y) / 2);
      frags = [
        for (final f in frags)
          PageFragment(f.para, f.firstLine, f.lastLine, f.y + shift),
      ];
    }
    // 一页只有一张图（插图页、扉页）：上下居中
    else if (frags.length == 1 && paras[frags.first.para].image != null) {
      final f = frags.first;
      final h = paras[f.para].lineBottoms.last;
      frags = [
        PageFragment(f.para, f.firstLine, f.lastLine, max(0, (bodyH - h) / 2)),
      ];
    }
    pages.add(
      LayoutPage(
        index: pages.length,
        fragments: frags,
        startOffset: start,
        startChar: startChar,
        endMark: endMark,
      ),
    );
    frags = <PageFragment>[];
    y = 0;
    gap = 0;
  }

  for (var k = 0; k < paras.length; k++) {
    final p = paras[k];
    if (p.lineCount == 0) continue;
    // 文件中间的下一章：从新的一页开始
    final b = k < content.blocks.length ? content.blocks[k] : null;
    if (y > 0 && b is TextBlock && b.style.breakBefore) flush();
    final space = y > 0 ? max(gap, p.spacingBefore) : 0.0;
    // 标题不要孤零零地留在页底：放不下标题加正文第一行，就换到下一页
    if (p.isTitle && y > 0 && k + 1 < paras.length) {
      final next = paras[k + 1];
      final need =
          space +
          (p.lineBottoms.last - p.lineTops.first) +
          max(p.spacingAfter, next.spacingBefore) +
          (next.lineCount > 0
              ? next.lineBottoms.first - next.lineTops.first
              : 0);
      if (y + need > bodyH) flush();
    }
    if (y > 0) y += max(gap, p.spacingBefore);
    var fragStart = 0;
    var fragY = y;
    for (var line = 0; line < p.lineCount; line++) {
      final h = p.lineBottoms[line] - p.lineTops[line];
      // 打开位置：这一页上已经有原文（不只是补出来的标题）就在这里换页
      final forced =
          anchorAt != null &&
          anchorAt.$1 == k &&
          anchorAt.$2 == line &&
          (line > fragStart || frags.any((f) => !paras[f.para].generated));
      if ((forced || y + h > bodyH + 0.5) && (y > 0 || line > fragStart)) {
        if (line > fragStart) {
          frags.add(PageFragment(k, fragStart, line - 1, fragY));
        }
        flush();
        fragStart = line;
        fragY = 0;
      }
      y += h;
    }
    frags.add(PageFragment(k, fragStart, p.lineCount - 1, fragY));
    gap = p.spacingAfter;
  }
  // 章末：画在最后一页正文下面；记的是它的顶边。
  // 最后一页写满了、放不下时，单独放到下一页的上部——不然下一页就是新的一章，读者看不出这一章已经完了。
  if (t.chapterEnd != ChapterEnd.none && content.endsChapter && y > 0) {
    final at = y + max(gap, t.fontSize * chapterEndGapEm);
    if (at + t.fontSize * chapterEndHeightEm <= bodyH) {
      endMark = at;
      flush();
    } else {
      final last = frags.isEmpty ? null : frags.last;
      flush();
      // 这一页没有正文：位置记成上一页最后一行（存进度、跳转都回到正文那一页）
      final p = last == null ? null : paras[last.para];
      pages.add(
        LayoutPage(
          index: pages.length,
          fragments: const [],
          startOffset: p?.offset ?? content.start,
          startChar: p == null ? 0 : p.charOfLine(last!.lastLine),
          endMark: t.fontSize * chapterEndGapEm,
        ),
      );
    }
  }
  flush();
  if (pages.isEmpty) {
    pages.add(
      LayoutPage(
        index: 0,
        fragments: const [],
        startOffset: content.start,
        startChar: 0,
      ),
    );
  }
  return SectionLayout(content, paras, pages, g, t);
}

LaidOutParagraph _layoutBlock(
  ContentBlock b,
  ReaderTypography t,
  PageGeometry g,
) {
  final s = b.style;
  final (before, after) = t.blockSpacing(s);
  final left = min(s.left * t.fontSize, g.body.width / 3);
  final width = g.body.width - left;

  switch (b) {
    case ImageBlock(:final image):
      // 图片按 1 个原始像素 = 1 个逻辑像素显示，太宽缩到页宽，太高缩到一页；
      // 指定了宽度（印章这种小图，按字号缩放）时按指定的宽度。
      // 竖排时图片照样立着画：在转过来的排版坐标里宽高对调
      final w0 = max(1.0, image.size.width), h0 = max(1.0, image.size.height);
      final (w, h) = t.vertical ? (h0, w0) : (w0, h0);
      final fixed = s.imageWidth;
      final scale = fixed != null
          ? min(fixed * t.fontSize / w0, min(width / w, g.body.height / h))
          : min(1.0, min(width / w, g.body.height / h));
      final size = Size(w * scale, h * scale);
      return LaidOutParagraph(
        offset: b.offset,
        text: '',
        painter: null,
        indent: 0,
        lineTops: const [0],
        lineBottoms: [size.height],
        lineStarts: const [0],
        isTitle: false,
        generated: false,
        spacingBefore: before,
        spacingAfter: after,
        left: left,
        width: width,
        image: image,
        imageSize: size,
      );
    case HiddenBlock(:final hidden):
      return LaidOutParagraph(
        offset: b.offset,
        text: '',
        painter: null,
        indent: 0,
        lineTops: const [0],
        lineBottoms: [t.fontSize * markerEm],
        lineStarts: const [0],
        isTitle: false,
        generated: false,
        spacingBefore: t.fontSize * t.paragraphSpacing,
        spacingAfter: t.fontSize * t.paragraphSpacing,
        left: left,
        width: width,
        hidden: hidden,
      );
    case RuleBlock():
      return LaidOutParagraph(
        offset: b.offset,
        text: '',
        painter: null,
        indent: 0,
        lineTops: const [0],
        lineBottoms: [t.fontSize],
        lineStarts: const [0],
        isTitle: false,
        generated: false,
        spacingBefore: before,
        spacingAfter: after,
        left: left,
        width: width,
        isRule: true,
        ruleLength: s.imageWidth == null ? null : s.imageWidth! * t.fontSize,
      );
    case TextBlock():
      return _layoutText(b, t, left, width, before, after);
  }
}

LaidOutParagraph _layoutText(
  TextBlock b,
  ReaderTypography t,
  double left,
  double width,
  double before,
  double after, {
  String? display,
  TitleDecor? decor,
  Map<int, double> extraAfter = const {},
}) {
  final s = b.style;
  final isTitle = s.role != BlockRole.body;
  final indent = (s.indent ?? (isTitle ? 0 : t.indent)).round().clamp(0, 4);
  final align =
      s.align ?? (isTitle || !t.justify ? TextAlign.start : TextAlign.justify);
  final style = t.blockStyle(s);
  final em = style.fontSize ?? t.fontSize;
  final ls = style.letterSpacing ?? 0;
  // 排版用的文字（标题拆成两行时中间的分隔换成了换行，字数不变）；段落里记的还是原文
  final text = display ?? b.text;

  // 中文排版的字间微调：中西文间距、引号补成全角、标点挤压。
  // 整段都是西文（英文原版书）时不做：英文的引号、破折号本来就是窄的，补成全角反而难看
  final western = isWesternText(text);
  final widths = t.punctWidths(style);
  final spacing = western
      ? (after: const <int, double>{}, indentExtra: 0.0)
      : cjkSpacing(text, em: em, widthOf: (c) => widths[c] ?? em);
  final extra = extraAfter.isEmpty
      ? spacing.after
      : {
          ...spacing.after,
          for (final e in extraAfter.entries)
            e.key: (spacing.after[e.key] ?? 0) + e.value,
        };
  // 换了英文字体、调了英文字号：英文字母、数字（和夹在它们中间的空格、西文标点）单独一种样式
  final latin = t.splitsLatin ? latinMask(text) : null;

  // 带样式的片段、行内图片和被隐藏的一截
  final inlines = <Object>[];
  final dims = <PlaceholderDimensions>[];
  var scaled = false;

  // 首行缩进：段首一个占位（不用全角空格：两端对齐时段首空格会被压没）
  final prefixLength = indent > 0 ? 1 : 0;
  if (indent > 0) {
    inlines.add(const _IndentSlot());
    dims.add(
      PlaceholderDimensions(
        // 西文段落缩进短一些：两个汉字宽的缩进放在英文里太空，按英文书的习惯约 1.2 个字宽
        size: Size(
          indent * (em + ls) * (western ? 0.6 : 1) + spacing.indentExtra,
          1,
        ),
        alignment: PlaceholderAlignment.middle,
      ),
    );
  }
  for (final r in b.runs) {
    final img = r.image;
    final hidden = r.hidden;
    if (img != null) {
      final h = min(img.size.height, em * _inlineImageMaxEm);
      final w = min(width, img.size.width * h / max(1, img.size.height));
      inlines.add(img);
      dims.add(
        PlaceholderDimensions(
          // 竖排时立着画：占的地方宽高对调
          size: t.vertical ? Size(h, w) : Size(w, h),
          alignment: PlaceholderAlignment.middle,
        ),
      );
    } else if (hidden != null) {
      inlines.add(hidden);
      dims.add(
        PlaceholderDimensions(
          size: Size.square(t.fontSize * markerEm),
          alignment: PlaceholderAlignment.middle,
        ),
      );
    } else if (r.note != null) {
      inlines.add(r.note!);
      final d = em * footnoteMarkEm;
      dims.add(
        PlaceholderDimensions(
          // 左右各留一点空，圆圈不贴着前后的字
          size: Size(d * 1.2, d),
          alignment: PlaceholderAlignment.middle,
        ),
      );
    } else if (r.style.scale != 1 || r.style.script != 0) {
      scaled = true;
    }
  }

  // 行高统一：中文、英文、数字常常来自不同的字体，各自的上下留白不一样，
  // 混排的行会比纯中文的行高一点，一页里行距忽大忽小。用 strut 把每一行固定成同样的高度；
  // 有行内图片、放大缩小的字时只把它当最小行高（强制的话会和上下行叠在一起）。
  final forceStrut = dims.length == prefixLength && !scaled;
  final strut = t.strutFor(style, force: forceStrut);

  // 竖排：立着画的字排版时透明（只占位置），记下它们的位置和样式，画页面时一个一个立着画
  final upright = t.vertical ? uprightMask(text) : null;
  UprightGlyphs? glyphs;
  const clear = Color(0x00000000);

  /// 排一遍；[skip]：这些字不加额外的空
  TextPainter build(Set<int> skip) {
    final children = <InlineSpan>[if (indent > 0) _placeholder];
    // 每一遍排出来的立着的字都一样（只有字距不同），记第一遍的
    final record = upright != null && glyphs == null;
    final starts = <int>[], styleIdx = <int>[], styles = <TextStyle>[];
    final styleOf = <TextStyle?, int>{};

    /// 一截文字（同一种样式）：竖排时立着的字单独成段、透明
    void push(int from, int to, TextStyle? runStyle) {
      if (upright == null) {
        children.add(TextSpan(text: text.substring(from, to), style: runStyle));
        return;
      }
      var a = from;
      while (a < to) {
        final up = upright[a];
        var e = a + 1;
        while (e < to && upright[e] == up) {
          e++;
        }
        if (!up) {
          children.add(TextSpan(text: text.substring(a, e), style: runStyle));
        } else {
          final k = styleOf[runStyle] ??= () {
            styles.add(uprightStyle(style.merge(runStyle)));
            return styles.length - 1;
          }();
          final shown = styles[k];
          children.add(
            TextSpan(
              text: text.substring(a, e),
              style: (runStyle ?? const TextStyle()).copyWith(
                color: clear,
                decorationColor: shown.color,
              ),
            ),
          );
          if (record) {
            var i = a;
            while (i < e) {
              final c = text.codeUnitAt(i);
              starts.add(prefixLength + i);
              styleIdx.add(k);
              i += c >= 0xD800 && c <= 0xDBFF && i + 1 < e ? 2 : 1;
            }
          }
        }
        a = e;
      }
    }

    /// 一段文字：需要多留空的字单独成一小段（加字距）
    void addSpaced(int from, int to, TextStyle? runStyle) {
      var a = from;
      for (var i = from; i < to; i++) {
        final x = extra[i];
        if (x == null || skip.contains(i)) continue;
        if (i > a) push(a, i, runStyle);
        push(
          i,
          i + 1,
          (runStyle ?? const TextStyle()).copyWith(letterSpacing: ls + x),
        );
        a = i + 1;
      }
      if (to > a) push(a, to, runStyle);
    }

    /// 一段文字：英文的部分换成英文字体、英文字号
    void addText(int from, int to, TextStyle? runStyle) {
      if (latin == null) return addSpaced(from, to, runStyle);
      var a = from;
      while (a < to) {
        final on = latin[a];
        var e = a + 1;
        while (e < to && latin[e] == on) {
          e++;
        }
        addSpaced(a, e, on ? _latinStyle(runStyle, style, em, t) : runStyle);
        a = e;
      }
    }

    var pos = 0;
    for (final r in b.runs) {
      if (r.start > pos) addText(pos, r.start, null);
      if (r.image != null || r.hidden != null) {
        children.add(_placeholder);
      } else if (r.note != null) {
        // 注释号的第一个字换成圆圈，其余的字照样排（下标对得上原文），但不占地方、不显示
        children.add(_placeholder);
        if (r.end - r.start > 1) {
          children.add(
            TextSpan(text: text.substring(r.start + 1, r.end), style: _unseen),
          );
        }
      } else if (r.style.invisible) {
        children.add(
          TextSpan(text: text.substring(r.start, r.end), style: _unseen),
        );
      } else {
        addText(r.start, r.end, _runStyle(r.style, em, t));
      }
      pos = r.end;
    }
    if (pos < text.length) addText(pos, text.length, null);
    if (record) {
      glyphs = UprightGlyphs(text, prefixLength, starts, styleIdx, styles);
    }
    final painter = TextPainter(
      text: TextSpan(style: style, children: children),
      textAlign: align,
      textDirection: TextDirection.ltr,
      strutStyle: strut,
    );
    if (dims.isNotEmpty) painter.setPlaceholderDimensions(dims);
    return painter;
  }

  /// 按宽度排版。行首、行尾的字不加额外的空：行首的字加了字距整行会往右错开半个空
  /// （Flutter 把行首那个字的字距分一半放在它前面），行尾的空没有意义、还让右边不齐
  // 居中、靠右的段落占满给定的宽度：TextPainter 默认缩到最长一行那么宽，只有一行的字就不居中了
  // （装饰过的标题自己按排出来的宽度放，不用占满）
  final fill =
      display == null &&
      (align == TextAlign.center ||
          align == TextAlign.right ||
          align == TextAlign.end);
  TextPainter layoutAt(double maxWidth) {
    final skip = <int>{};
    var painter = build(skip)
      ..layout(minWidth: fill ? maxWidth : 0, maxWidth: maxWidth);
    for (var pass = 0; pass < 3 && extra.isNotEmpty; pass++) {
      final edges = _lineEdgeChars(painter, prefixLength, text.length);
      // 调用方指定要留的空（[extraAfter]）照留：标题靠它把名称挤到下一行
      final more = edges.where(
        (i) =>
            extra.containsKey(i) &&
            !skip.contains(i) &&
            !extraAfter.containsKey(i),
      );
      if (more.isEmpty) break;
      skip.addAll(more);
      painter.dispose();
      painter = build(skip)
        ..layout(minWidth: fill ? maxWidth : 0, maxWidth: maxWidth);
    }
    return painter;
  }

  var painter = layoutAt(width);

  // 标题、居中的段落折行时几行尽量一样长，不要最后一行孤零零一两个字（像网页的 text-wrap: balance）
  var paraLeft = left, paraWidth = width;
  if ((isTitle || align == TextAlign.center) &&
      display == null &&
      painter.computeLineMetrics().length > 1) {
    final balanced = _balancedWidth(painter, width);
    if (balanced < width - 1) {
      paraLeft += switch (align) {
        TextAlign.center => (width - balanced) / 2,
        TextAlign.right || TextAlign.end => width - balanced,
        _ => 0.0,
      };
      paraWidth = balanced;
    }
    painter.dispose();
    painter = layoutAt(paraWidth);
  }

  // 装饰过的标题（序号、名称分两行）居中时，按实际排出来的宽度放在中间
  if (display != null && align == TextAlign.center) {
    paraLeft = left + max(0.0, (width - painter.width) / 2);
    paraWidth = painter.width;
  }

  final shownLength = prefixLength + text.length;
  final metrics = painter.computeLineMetrics();
  final tops = <double>[], bottoms = <double>[], starts = <int>[];
  if (forceStrut && metrics.isNotEmpty) {
    // 强制 strut 时每一行都按 strut 的高度排，但每行报上来的上下高度是这一行实际用到的字体的
    // （英文字号调小了的一行报得矮、调大了的报得高）。按报上来的算，分页时段落的高度就和画出来的对不上，
    // 下一段会压到这一段上（或者隔得太开）。所以行框按基线和 strut 的行高算：每行一样高，首尾接上。
    final ascent = metrics.first.baseline;
    final lineH = painter.height / metrics.length;
    for (final m in metrics) {
      tops.add(m.baseline - ascent);
      bottoms.add(m.baseline - ascent + lineH);
    }
  } else {
    for (final m in metrics) {
      tops.add(m.baseline - m.ascent);
      bottoms.add(m.baseline + m.descent);
    }
  }
  var at = 0;
  while (at < shownLength && starts.length < metrics.length) {
    final lb = painter.getLineBoundary(TextPosition(offset: at));
    // 换行符本身算在上一行里（标题拆成两行时）：不重复记
    if (starts.isEmpty || lb.start > starts.last) starts.add(lb.start);
    at = lb.end > at ? lb.end : at + 1;
  }
  while (starts.length < metrics.length) {
    starts.add(shownLength);
  }
  return LaidOutParagraph(
    offset: b.offset,
    text: b.text,
    painter: painter,
    indent: indent,
    prefixLength: prefixLength,
    lineTops: tops,
    lineBottoms: bottoms,
    lineStarts: starts,
    isTitle: isTitle,
    generated: b.generated,
    spacingBefore: before,
    spacingAfter: after,
    left: paraLeft,
    width: paraWidth,
    inlines: inlines,
    decor: decor,
    upright: glyphs == null || glyphs!.isEmpty ? null : glyphs,
    lineBaselines: upright == null
        ? const []
        : [for (final m in metrics) m.baseline],
  );
}

/// 选中、高亮的框：上下两行之间至少留这么宽的缝（像素）
const selectionLineGap = 2.0;

/// 章末离正文最后一行多远、占多高（字号的倍数）：
/// "本章已读完"一行小字、细线、印章（[chapterEndSealEm] 见方）
const chapterEndGapEm = 1.6;
const chapterEndHeightEm = 4.6;
const chapterEndSealEm = 2.3;

/// 印章样式：序号那一行的行高（序号字号的倍数）。上下平分，印章下面留出画细线的地方
const sealLineHeight = 3.4;

/// 竖线样式：色条的宽度、色条到字的距离（字号的倍数）
const titleBarWidthEm = 0.52;
const titleBarPadEm = 1.1;

/// 标题的装饰（画页面时用）：[first]、[last] 是不是章节开头标题里的第一段、最后一段；
/// 印章样式时 [numberEnd] 是序号在这一段里到哪（盖在印章里的字），没有序号时为 null。
class TitleDecor {
  const TitleDecor(
    this.style, {
    this.first = false,
    this.last = false,
    this.numberEnd,
    this.numberGap = 0,
  });

  final TitleStyle style;
  final bool first;
  final bool last;
  final int? numberEnd;

  /// 序号和名称挨着时，序号最后一个字后面多留的空（像素）：量印章时要去掉，不然印章跟着变宽
  final double numberGap;
}

/// 印章样式：序号的字框（段落里的坐标，不含后面多留的空）；不是印章样式或没有序号时为 null
Rect? sealGlyphRect(LaidOutParagraph p) {
  final d = p.decor;
  final n = d?.numberEnd;
  final painter = p.painter;
  if (d == null || n == null || painter == null) return null;
  final boxes = painter.getBoxesForSelection(
    TextSelection(baseOffset: p.prefixLength, extentOffset: p.prefixLength + n),
  );
  if (boxes.isEmpty) return null;
  var r = boxes.first.toRect();
  for (final b in boxes.skip(1)) {
    r = r.expandToInclude(b.toRect());
  }
  return Rect.fromLTRB(r.left, r.top, r.right - d.numberGap, r.bottom);
}

/// 章节开头标题里的一段：只有序号、只有名称、或者序号加名称
enum _HeadKind { number, name, both }

typedef _Head = ({
  _HeadKind kind,
  TitleParts? parts,
  bool first,
  bool last,
  TitleStyle style,
});

/// 章节开头连着的几段标题（最多 3 段）怎么装饰；标题样式是原样时为空。
/// 章节开头 = 这一节的开头，或者目录指向的、文件中间的章节标题（[BlockStyle.chapterHead]）。
/// 带行内图片、注释等的标题段落不改样式（按默认显示）。
List<_Head?> _titleHead(SectionContent c, ReaderTypography t) {
  final out = List<_Head?>.filled(c.blocks.length, null);
  if (t.titleStyle == TitleStyle.classic) return out;
  _markHead(c.blocks, 0, out, t.titleStyle);
  for (var i = 1; i < c.blocks.length; i++) {
    final b = c.blocks[i];
    if (out[i] == null && b is TextBlock && b.style.chapterHead) {
      _markHead(c.blocks, i, out, t.titleStyle);
    }
  }
  return out;
}

/// 从 [from] 开始连着的标题段落（最多 3 段）记为一组章节标题。
/// 印章样式要有序号盖进印章：整组都没有序号（只有名称）时这一章用竖线样式。
void _markHead(
  List<ContentBlock> blocks,
  int from,
  List<_Head?> out,
  TitleStyle style,
) {
  final idx = <int>[];
  for (var i = from; i < blocks.length && idx.length < 3; i++) {
    final b = blocks[i];
    if (b is! TextBlock || b.style.role != BlockRole.title) break;
    if (b.runs.any(
      (r) => r.image != null || r.note != null || r.hidden != null,
    )) {
      break;
    }
    // 下一章的标题紧跟着时不并进来
    if (idx.isNotEmpty && b.style.chapterHead) break;
    // 书自己定了版式（大备书库）
    if (b.style.fixed) break;
    idx.add(i);
  }
  if (idx.isEmpty) return;
  final parts = [
    for (final i in idx) splitTitle((blocks[i] as TextBlock).text),
  ];
  final groupStyle = style == TitleStyle.seal && parts.every((p) => p == null)
      ? TitleStyle.bar
      : style;
  // 印章只盖一次：第一个有序号的那段
  var sealed = false;
  for (var n = 0; n < idx.length; n++) {
    final b = blocks[idx[n]] as TextBlock;
    var p = parts[n];
    if (groupStyle == TitleStyle.seal && p != null && sealed) p = null;
    if (p != null) sealed = true;
    final numberOnly = p != null && p.nameStart >= b.text.length;
    final kind = p == null
        ? _HeadKind.name
        : numberOnly
        ? _HeadKind.number
        : _HeadKind.both;
    out[idx[n]] = (
      kind: kind,
      parts: p,
      first: n == 0,
      last: n == idx.length - 1,
      style: groupStyle,
    );
  }
}

/// 排一段装饰过的标题：序号和名称分别用不同的字号、颜色，序号和名称中间的分隔换成换行。
LaidOutParagraph _layoutTitle(
  TextBlock b,
  _Head h,
  ReaderTypography t,
  PageGeometry g,
) {
  final style = h.style;
  final em = t.fontSize;
  final color = t.titleColor;
  // 各样式：名称的字号（正文字号的倍数）、序号相对名称的大小、颜色
  final (nameScale, numberRel, nameColor, numberColor) = switch (style) {
    TitleStyle.bar => (1.5, 0.78, color, color),
    TitleStyle.seal => (1.5, 0.6, t.textColor, t.sealInk),
    TitleStyle.classic => (1.4, 0.6, t.textColor, t.secondaryColor),
  };
  const align = TextAlign.start;
  final pad = style == TitleStyle.bar ? titleBarPadEm : 0.0;
  final seal = style == TitleStyle.seal;
  final text = b.text;
  var display = text;
  final runs = <StyledRun>[];
  var scale = nameScale;
  switch (h.kind) {
    case _HeadKind.number:
      scale = nameScale * numberRel;
      runs.add(StyledRun(0, text.length, RunStyle(color: numberColor)));
    case _HeadKind.name:
      runs.add(StyledRun(0, text.length, RunStyle(color: nameColor)));
    case _HeadKind.both:
      final p = h.parts!;
      runs.add(
        StyledRun(
          0,
          p.numEnd,
          RunStyle(
            scale: numberRel,
            color: numberColor,
            lineHeight: seal ? sealLineHeight : null,
          ),
        ),
      );
      if (p.nameStart > p.numEnd) {
        // 分隔的第一个字换成换行，其余的照样排、不显示（字数不变）
        display =
            '${text.substring(0, p.numEnd)}\n${text.substring(p.numEnd + 1)}';
        if (p.nameStart > p.numEnd + 1) {
          runs.add(
            StyledRun(
              p.numEnd + 1,
              p.nameStart,
              const RunStyle(invisible: true),
            ),
          );
        }
      }
      runs.add(StyledRun(p.nameStart, text.length, RunStyle(color: nameColor)));
  }
  const after = 1.8;
  // 印章样式里只有序号的一段（名称在下一段）：段后多留，中间画细线
  final between = seal && h.kind == _HeadKind.number ? 1.6 : 0.3;
  final block = TextBlock(
    offset: b.offset,
    text: text,
    generated: b.generated,
    runs: runs,
    style: BlockStyle(
      role: BlockRole.title,
      align: align,
      indent: 0,
      fontScale: scale,
      before: h.first ? 1.0 : 0.3,
      after: h.last ? after : between,
      left: b.style.left + pad,
    ),
  );
  final s = block.style;
  final (before, afterPx) = t.blockSpacing(s);
  final left = min(s.left * em, g.body.width / 3);
  LaidOutParagraph lay([Map<int, double> extraAfter = const {}]) => _layoutText(
    block,
    t,
    left,
    g.body.width - left,
    before,
    afterPx,
    display: display,
    decor: TitleDecor(
      style,
      first: h.first,
      last: h.last,
      numberEnd: seal && h.parts != null ? h.parts!.numEnd : null,
      numberGap: extraAfter.values.fold(0.0, (a, b) => a + b),
    ),
    extraAfter: extraAfter,
  );
  final laid = lay();
  // 序号和名称挨着（"第192章磨铁实体番"）：没有分隔可以换成换行（换了字数就变了，阅读位置、划线会错位），
  // 就在序号最后一个字后面留空，正好占满这一行剩下的宽度，名称自己折到下一行，和有分隔的标题一样分两行
  final parts = h.parts;
  if (h.kind == _HeadKind.both &&
      parts != null &&
      parts.nameStart == parts.numEnd &&
      parts.numEnd > 0) {
    final rest = _restOfNumberLine(laid, parts.numEnd, g.body.width - left);
    if (rest > 0) {
      final split = lay({parts.numEnd - 1: rest});
      if (_nameOnNextLine(split, parts.numEnd)) {
        laid.dispose();
        return split;
      }
      split.dispose();
    }
  }
  return laid;
}

/// 序号所在的这一行（[width] 宽），序号后面还剩多宽（留 1 像素余量，免得序号最后一个字也被挤下去）
double _restOfNumberLine(LaidOutParagraph p, int numEnd, double width) {
  final painter = p.painter;
  if (painter == null) return 0;
  final at = p.prefixLength;
  final boxes = painter.getBoxesForSelection(
    TextSelection(baseOffset: at, extentOffset: at + numEnd),
  );
  if (boxes.isEmpty) return 0;
  final right = boxes.map((b) => b.right).reduce(max);
  return width - right - 1;
}

/// 序号整个在第一行、名称从下一行开头
bool _nameOnNextLine(LaidOutParagraph p, int numEnd) {
  final painter = p.painter;
  if (painter == null || numEnd >= p.text.length) return false;
  final at = p.prefixLength;
  final number = painter.getBoxesForSelection(
    TextSelection(baseOffset: at, extentOffset: at + numEnd),
  );
  final name = painter.getBoxesForSelection(
    TextSelection(baseOffset: at + numEnd, extentOffset: at + numEnd + 1),
  );
  if (number.isEmpty || name.isEmpty) return false;
  final top = number.first.top;
  return number.every((b) => (b.top - top).abs() < 0.5) &&
      name.first.top >= number.first.bottom - 0.5;
}

/// 印章样式：序号盖在印章里时，印章的框（字框四周留出印泥的边）。画页面时也用它。
Rect sealRectAround(Rect glyph) {
  final padX = glyph.height * 0.32, padY = glyph.height * 0.16;
  return Rect.fromLTRB(
    glyph.left - padX,
    glyph.top - padY,
    glyph.right + padX,
    glyph.bottom + padY,
  );
}

/// 首行缩进的占位（画页面时跳过）
class _IndentSlot {
  const _IndentSlot();
}

const _unseen = TextStyle(
  fontSize: 0.01,
  letterSpacing: 0,
  color: Color(0x00000000),
);

const _placeholder = WidgetSpan(
  child: SizedBox.shrink(),
  alignment: PlaceholderAlignment.middle,
);

/// 每一行第一个字和最后一个字（原文下标）。
Iterable<int> _lineEdgeChars(
  TextPainter painter,
  int prefix,
  int length,
) sync* {
  final shown = prefix + length;
  var at = 0;
  while (at < shown) {
    final lb = painter.getLineBoundary(TextPosition(offset: at));
    // 第一行的缩进占位不算字
    final first = max(lb.start, prefix) - prefix;
    final last = lb.end - 1 - prefix;
    if (first < length) yield first;
    if (last >= 0 && last < length && last != first) yield last;
    at = lb.end > at ? lb.end : at + 1;
  }
}

/// 行数不变的前提下最窄能排多宽（二分查找）。
double _balancedWidth(TextPainter painter, double width) {
  final lines = painter.computeLineMetrics().length;
  var lo = width / lines, hi = width;
  for (var i = 0; i < 8 && hi - lo > 2; i++) {
    final mid = (lo + hi) / 2;
    painter.layout(maxWidth: mid);
    if (painter.computeLineMetrics().length > lines) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return hi.ceilToDouble();
}

/// 英文部分的样式：英文字体（缺字时用正文字体补）、按比例调过的字号
TextStyle _latinStyle(
  TextStyle? runStyle,
  TextStyle block,
  double em,
  ReaderTypography t,
) {
  final body = block.fontFamily;
  return (runStyle ?? const TextStyle()).copyWith(
    fontFamily: t.latinFamily ?? body,
    fontFamilyFallback: [?body],
    fontSize: (runStyle?.fontSize ?? em) * t.latinScale,
  );
}

TextStyle? _runStyle(RunStyle r, double fontPx, ReaderTypography t) {
  if (r.isPlain) return null;
  if (r.invisible) return _unseen;
  final scale = r.scale * (r.script != 0 ? 0.75 : 1);
  return TextStyle(
    fontWeight: r.bold ? t.boldWeight : null,
    fontStyle: r.italic ? FontStyle.italic : null,
    decoration: r.underline ? TextDecoration.underline : null,
    fontSize: scale == 1 ? null : fontPx * scale,
    color: r.color ?? (r.tone == TextTone.plain ? null : t.toneColor(r.tone)),
    height: r.lineHeight,
  );
}

/// 第 [at] 个字所在的那一句：从上一个句末标点之后到这一句的句末标点（含）。
(int, int) sentenceRange(String text, int at) {
  const ends = '。！？!?；;…';
  if (text.isEmpty) return (0, 0);
  final i = min(max(at, 0), text.length - 1);
  var s = i, e = i;
  while (s > 0 && !ends.contains(text[s - 1])) {
    s--;
  }
  while (e < text.length && !ends.contains(text[e])) {
    e++;
  }
  // 带上句末标点（连着的几个也算，如"！？""……"）
  while (e < text.length && ends.contains(text[e])) {
    e++;
  }
  return (s, e);
}
