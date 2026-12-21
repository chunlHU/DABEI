import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// 竖排（直排）用到的字形规则和画法。
///
/// 竖排不另起一套排版：每一段照样用 TextPainter 横着排（行宽 = 正文区域的高），
/// 整页顺时针转 90° 画上去——横排时从左往右的字变成从上往下，从上往下的行变成从右往左的列。
/// 这样分页、阅读位置、点字、选中、划线的计算都和横排共用。
///
/// 转过来以后英文、数字正好是竖排时"躺着"的样子；汉字、假名、全角标点要立着，
/// 排版时把它们设成透明（只占位置），画页面时一个一个逆时针转回来、立着画在原来的位置上。
/// 逗号句号挪到字格右上角；括号、书名号、破折号、省略号跟着整页转过来，正好是竖排的样子；
/// 弯引号换成直角引号再转。

/// 竖排时立着画的字（不跟着整页转）：汉字、假名、谚文、全角字母数字、全角标点（括号类除外）、表情等。
bool isUprightInVertical(int c) {
  if (c < 0x1100) return false;
  if (c <= 0x11FF) return true; // 谚文字母
  if (c >= 0x2E80 && c <= 0x2FFF) return true; // 部首
  if (c >= 0x3000 && c <= 0x303F) {
    // 括号、书名号、波浪线跟着转
    if (c >= 0x3008 && c <= 0x3011) return false;
    if (c >= 0x3014 && c <= 0x301B) return false;
    if (c == 0x301C || c == 0x3030) return false;
    return true;
  }
  if (c >= 0x3040 && c <= 0x30FF) return c != 0x30FC; // 假名（长音符号跟着转）
  if (c >= 0x3100 && c <= 0x9FFF) return true; // 注音、汉字、扩展A、带圈字符等
  if (c >= 0xA960 && c <= 0xA97F) return true;
  if (c >= 0xAC00 && c <= 0xD7FF) return true; // 谚文音节
  if (c >= 0xD800 && c <= 0xDBFF) return true; // 扩展区汉字、表情（代理对的前半）
  if (c >= 0xF900 && c <= 0xFAFF) return true;
  if (c >= 0xFE10 && c <= 0xFE1F) return true; // 竖排标点
  if (c >= 0xFE30 && c <= 0xFE4F) return true; // 竖排括号等
  if (c >= 0xFF01 && c <= 0xFF60) {
    return !_fullwidthTurned.contains(c);
  }
  if (c >= 0xFFE0 && c <= 0xFFE6) return true;
  return false;
}

/// 全角里跟着整页转的：括号、横线、波浪线、下划线、竖线
const _fullwidthTurned = {
  0xFF08, 0xFF09, 0xFF3B, 0xFF3D, 0xFF5B, 0xFF5D, 0xFF5F, 0xFF60, //
  0xFF1C, 0xFF1E, 0xFF0D, 0xFF5E, 0xFF3F, 0xFF5C, 0xFF1D,
};

/// 立着画、但要挪个位置的标点（字号的倍数，页面方向：右、下为正）。
/// 简体中文字体里逗号、句号、顿号在字格左下角，竖排要在右上角；冒号、分号、叹号、问号靠左，竖排要居中。
/// 不用 Unicode 的竖排标点（U+FE10 起）：不少字体没有这几个字，显示成方框
const _punctShift = {
  0xFF0C: Offset(0.5, -0.5), // ，
  0x3001: Offset(0.5, -0.5), // 、
  0x3002: Offset(0.5, -0.5), // 。
  0xFF0E: Offset(0.5, -0.5), // ．
  0xFF1A: Offset(0.25, 0), // ：
  0xFF1B: Offset(0.25, 0), // ；
  0xFF01: Offset(0.25, 0), // ！
  0xFF1F: Offset(0.25, 0), // ？
};

/// 弯引号在竖排里换成直角引号，跟着整页转过来（转过来正好是竖排引号的样子）
const _quoteAs = {0x201C: '「', 0x201D: '」', 0x2018: '『', 0x2019: '』'};

/// 弯引号：用在中文里时换成竖排的直角引号立着画；夹在英文字母中间（撇号）时跟着英文转
bool _isCurlyQuote(int c) =>
    c == 0x201C || c == 0x201D || c == 0x2018 || c == 0x2019;

bool _isLetter(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0xC0 && c <= 0x24F);

/// [text] 里每个字（UTF-16 下标）竖排时是否立着画。代理对两半都标上。
List<bool> uprightMask(String text) {
  final units = text.codeUnits;
  final out = List<bool>.filled(units.length, false);
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xDC00 && c <= 0xDFFF) {
      // 代理对的后半跟着前半
      out[i] = i > 0 && out[i - 1];
      continue;
    }
    if (_isCurlyQuote(c)) {
      final prev = i > 0 ? units[i - 1] : 0;
      final next = i + 1 < units.length ? units[i + 1] : 0;
      out[i] = !(_isLetter(prev) && _isLetter(next));
      continue;
    }
    out[i] = isUprightInVertical(c);
  }
  return out;
}

/// 一段里立着画的字：在显示文本（含缩进占位 [prefix]）里的下标、样式。
/// 字框第一次画的时候才量（排版时不用，排一章不多花时间）。
/// 一章可能有几十万字，只记下标和样式的序号，字本身画的时候再从 [text] 里取。
class UprightGlyphs {
  UprightGlyphs(
    this.text,
    this.prefix,
    List<int> starts,
    List<int> styleOf,
    this.styles,
  ) : starts = Int32List.fromList(starts),
      _styleOf = Uint16List.fromList(styleOf);

  final String text;
  final int prefix;
  final Int32List starts;
  final Uint16List _styleOf;
  final List<TextStyle> styles;

  bool get isEmpty => starts.isEmpty;

  /// 第 [i] 个立着画的字（扩展区汉字、表情是两个 UTF-16 单元）
  String charAt(int i) {
    final at = starts[i] - prefix;
    final c = text.codeUnitAt(at);
    final n = c >= 0xD800 && c <= 0xDBFF && at + 1 < text.length ? 2 : 1;
    return text.substring(at, at + n);
  }

  TextStyle styleAt(int i) => styles[_styleOf[i]];

  /// 量过的字框（段落排版坐标）和那一行的基线；没量过的为 null
  List<(Rect, double)?>? _boxes;

  /// 显示文本里 [from] 到 [to]（不含）之间立着画的字：第几个、字框、基线。
  /// 第一次用到时才量（一段很长时只量这一页上的几行）。[baselineOf]：字框所在那一行的基线。
  Iterable<(int, Rect, double)> boxesIn(
    TextPainter painter,
    int from,
    int to,
    double Function(double y) baselineOf,
  ) sync* {
    final boxes = _boxes ??= List.filled(starts.length, null);
    // 二分找到第一个不在 [from] 前面的字
    var lo = 0, hi = starts.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (starts[mid] < from) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < starts.length && starts[i] < to; i++) {
      var b = boxes[i];
      if (b == null) {
        final r = painter.getBoxesForSelection(
          TextSelection(
            baseOffset: starts[i],
            extentOffset: starts[i] + charAt(i).length,
          ),
        );
        if (r.isEmpty) {
          b = (Rect.zero, 0.0);
        } else {
          final box = r.first.toRect();
          b = (box, baselineOf(box.center.dy));
        }
        boxes[i] = b;
      }
      yield (i, b.$1, b.$2);
    }
  }
}

/// 立着画的单个字：同一个字、同一种样式只排一次（一本书常用的字就几千个）
class GlyphCache {
  GlyphCache._();

  static const _max = 4000;
  static final _cache = <(String, TextStyle), ui.Paragraph>{};

  static ui.Paragraph of(String ch, TextStyle style) {
    final key = (ch, style);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    final b =
        ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: TextDirection.ltr))
          ..pushStyle(style.getTextStyle())
          ..addText(ch);
    final p = b.build()..layout(const ui.ParagraphConstraints(width: 1e6));
    _cache[key] = p;
    if (_cache.length > _max) {
      final old = _cache.keys.first;
      _cache.remove(old)?.dispose();
    }
    return p;
  }

  /// 测试用
  static int get length => _cache.length;
}

/// 立着画的字的样式：去掉字距、行高（单个字排成一个小段落，按基线对齐）
TextStyle uprightStyle(TextStyle s) => TextStyle(
  color: s.color,
  fontSize: s.fontSize,
  fontWeight: s.fontWeight,
  fontStyle: s.fontStyle,
  fontFamily: s.fontFamily,
  fontFamilyFallback: s.fontFamilyFallback,
  locale: s.locale,
  decoration: s.decoration,
  decorationColor: s.decorationColor,
  fontVariations: s.fontVariations,
);

/// 汉字字面的中心在基线上方多少（字号的倍数）：中文字体的字面大约在基线上 0.88、基线下 0.12
const _emCenter = 0.38;

/// 在（转过 90° 的）排版坐标里把一个字逆时针转回来、立着画：
/// 字格 [box]（排版坐标），这一行的基线 [baseline]，[origin] 是段落在画布上的位置。
/// 弯引号换成直角引号、不转回来（跟着整页转）：前引号靠后贴着下一个字，后引号靠前贴着上一个字。
void paintUprightGlyph(
  Canvas canvas,
  String ch,
  TextStyle style,
  Rect box,
  double baseline,
  Offset origin, {
  List<Offset> extra = const [],
}) {
  final fs = style.fontSize ?? 16;
  final code = ch.codeUnitAt(0);
  final quote = ch.length == 1 ? _quoteAs[code] : null;
  if (quote != null) {
    final p = GlyphCache.of(quote, style);
    final opening = code == 0x201C || code == 0x2018;
    final x = opening ? box.right - p.maxIntrinsicWidth : box.left;
    final at = origin + Offset(x, baseline - p.alphabeticBaseline);
    canvas.drawParagraph(p, at);
    for (final o in extra) {
      canvas.drawParagraph(p, at + o);
    }
    return;
  }
  final p = GlyphCache.of(ch, style);
  final cx = origin.dx + box.center.dx;
  final cy = origin.dy + baseline - fs * _emCenter;
  canvas
    ..save()
    ..translate(cx, cy)
    ..rotate(-pi / 2);
  final shift = ch.length == 1 ? _punctShift[code] : null;
  var at = Offset(
    -p.maxIntrinsicWidth / 2,
    fs * _emCenter - p.alphabeticBaseline,
  );
  if (shift != null) at += shift * fs;
  canvas.drawParagraph(p, at);
  for (final o in extra) {
    canvas.drawParagraph(p, at + o);
  }
  canvas.restore();
}

/// 画一小段竖排文字（章末的说明等）：从 [top] 往下，[centerX] 是这一列的中线，最长 [maxHeight]。
/// 汉字立着、英文数字躺着。返回画了多高。
double paintVerticalText(
  Canvas canvas,
  String text,
  TextStyle style,
  double centerX,
  double top,
  double maxHeight,
) {
  final mask = uprightMask(text);
  final fs = style.fontSize ?? 16;
  final plain = uprightStyle(style);
  var y = top;
  var i = 0;
  while (i < text.length && y < top + maxHeight) {
    final up = mask[i];
    var e = i + 1;
    while (e < text.length && mask[e] == up) {
      e++;
    }
    final seg = text.substring(i, e);
    if (up) {
      for (final ch in seg.runes) {
        final s = String.fromCharCode(ch);
        final p = GlyphCache.of(s, plain);
        final adv = max(fs, p.maxIntrinsicWidth);
        if (y + adv > top + maxHeight + 0.5) return y - top;
        final shift = (_punctShift[ch] ?? Offset.zero) * fs;
        canvas.drawParagraph(
          p,
          Offset(centerX - p.maxIntrinsicWidth / 2, y + (adv - p.height) / 2) +
              shift,
        );
        y += adv;
      }
    } else {
      final p = GlyphCache.of(seg, plain);
      final w = p.maxIntrinsicWidth;
      if (y + w > top + maxHeight + 0.5) return y - top;
      canvas
        ..save()
        ..translate(centerX + p.height / 2, y)
        ..rotate(pi / 2);
      canvas.drawParagraph(p, Offset.zero);
      canvas.restore();
      y += w;
    }
    i = e;
  }
  return y - top;
}
