import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'engine/pdf_engine.dart';

/// PDF 文字层里选中的一段：第几页、第 [start]–[end] 个字（止点不含）。一次只在一页里选
typedef PdfTextSpan = ({int page, int start, int end});

/// 长按选字用到的文字层几何：哪个字在手指下面、选中的字按行合成的框、两头的竖条。
/// 坐标都是页面上 0–1 的比例（和 [PdfPageText.boxes] 一样）。
extension PdfTextGeometry on PdfPageText {
  int get _n => min(text.length, boxes.length);

  bool _placed(int i) => boxes[i] != Rect.zero;

  /// 页面上 [pos] 处的字：落在某个字的框里（框四周放宽一点，字缝也算）就是它；
  /// 否则在同一行（上下和这一行重叠）里、左右离得不远（[slop]，页宽的比例）的最近的字。都没有返回 null
  int? charAt(Offset pos, {double slop = 0.03}) {
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < _n; i++) {
      if (!_placed(i)) continue;
      final b = boxes[i];
      final pad = b.height * 0.15;
      if (b.inflate(pad).contains(pos)) {
        final d = (b.center - pos).distanceSquared;
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      }
    }
    if (best != null) return best;
    bestD = double.infinity;
    for (var i = 0; i < _n; i++) {
      if (!_placed(i)) continue;
      final b = boxes[i];
      if (pos.dy < b.top || pos.dy > b.bottom) continue;
      final dx = pos.dx < b.left
          ? b.left - pos.dx
          : (pos.dx > b.right ? pos.dx - b.right : 0.0);
      if (dx <= slop && dx < bestD) {
        bestD = dx;
        best = i;
      }
    }
    return best;
  }

  /// 拖动时手指（或拖柄）对准的字：离 [pos] 最近的字（不要求在框里，手指在两行之间、页边上也行）。
  /// 上下的距离算得重一些：手指在一行的右边空白处时选到这一行的末尾，不会跳到下一行
  int? nearestChar(Offset pos) {
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < _n; i++) {
      if (!_placed(i)) continue;
      final b = boxes[i];
      final dx = pos.dx < b.left
          ? b.left - pos.dx
          : (pos.dx > b.right ? pos.dx - b.right : 0.0);
      final dy = pos.dy < b.top
          ? b.top - pos.dy
          : (pos.dy > b.bottom ? pos.dy - b.bottom : 0.0);
      final d = dx * dx + 9 * dy * dy;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  /// 第 [i] 个字所在的词（止点不含）：中文按系统的分词；太长的（超过 [maxWord] 个字，
  /// 英文单词放宽到 [maxLatin]）、标点和空白只选这一个字
  (int, int) wordAt(int i, {int maxWord = 6, int maxLatin = 24}) {
    final single = (i, i + 1);
    if (i < 0 || i >= text.length) return single;
    // 只看这一行（到换行为止）前后一段，不排整页
    var lo = i, hi = i + 1;
    while (lo > 0 && i - lo < 48 && !_breakAt(lo - 1)) {
      lo--;
    }
    while (hi < text.length && hi - i < 48 && !_breakAt(hi)) {
      hi++;
    }
    final painter = TextPainter(
      text: TextSpan(text: text.substring(lo, hi)),
      textDirection: TextDirection.ltr,
    )..layout();
    final r = painter.getWordBoundary(TextPosition(offset: i - lo));
    painter.dispose();
    final s = r.start + lo, e = r.end + lo;
    if (s > i || e <= i) return single;
    final word = text.substring(s, e);
    final latin = RegExp(r"^[A-Za-z0-9\u00C0-\u024F\-’']+$").hasMatch(word);
    if (e - s > (latin ? maxLatin : maxWord)) return single;
    if (word.trim().isEmpty) return single;
    return (s, e);
  }

  bool _breakAt(int i) => text[i] == '\n' || text[i] == '\r';

  /// [start]–[end] 的字按行合成的框（同一行里连着的字合成一个；两栏排版时两栏分开）。
  /// 划线、高亮、选中的底色都按这些框画
  List<Rect> rectsOf(int start, int end) {
    final out = <Rect>[];
    Rect? cur;
    for (var i = max(0, start); i < min(end, _n); i++) {
      if (!_placed(i)) continue;
      final b = boxes[i];
      final c = cur;
      if (c != null && _sameLine(c, b)) {
        cur = c.expandToInclude(b);
      } else {
        if (c != null) out.add(c);
        cur = b;
      }
    }
    if (cur != null) out.add(cur);
    return out;
  }

  /// [b] 接在 [line] 后面、在同一行（或者竖排的同一列）里
  static bool _sameLine(Rect line, Rect b) {
    final h = min(line.height, b.height);
    final w = min(line.width, b.width);
    final overlapY = min(line.bottom, b.bottom) - max(line.top, b.top);
    final overlapX = min(line.right, b.right) - max(line.left, b.left);
    // 横排：上下重叠一半以上，在右边、隔得不远（两栏之间的空白比几个字宽）
    if (overlapY >= h * 0.5 &&
        b.left >= line.right - h * 0.6 &&
        b.left - line.right < h * 2.5) {
      return true;
    }
    // 竖排：左右重叠一半以上，紧挨着在下面（横排的行距比这大，上下两行不会连起来）
    return line.height >= line.width * 0.8 &&
        overlapX >= w * 0.5 &&
        b.top >= line.bottom - w * 0.6 &&
        b.top - line.bottom < w * 0.4;
  }

  /// [start]–[end] 的字的外框（存笔记的位置、跳过去时闪一下的框）
  Rect? boundsOf(int start, int end) {
    Rect? r;
    for (final l in rectsOf(start, end)) {
      r = r?.expandToInclude(l) ?? l;
    }
    return r;
  }

  /// 选区头尾的竖条（宽度为 0，上下是那个字的高）：起点在第一个字左边，终点在最后一个字右边
  (Rect, Rect)? caretsOf(int start, int end) {
    int? first, last;
    for (var i = max(0, start); i < min(end, _n); i++) {
      if (!_placed(i)) continue;
      first ??= i;
      last = i;
    }
    if (first == null || last == null) return null;
    final a = boxes[first], b = boxes[last];
    return (
      Rect.fromLTRB(a.left, a.top, a.left, a.bottom),
      Rect.fromLTRB(b.right, b.top, b.right, b.bottom),
    );
  }

  /// [start]–[end] 的字（整理过：去掉行尾空白，行末连字符断开的英文单词接回去）
  String textOf(int start, int end) {
    final s = max(0, start), e = min(end, text.length);
    if (e <= s) return '';
    return tidyPdfText(text.substring(s, e));
  }
}

/// 长按选中一个词（[word]）后手指接着拖到第 [at] 个字：选区从那个词一直到手指处（往前往后都行）
(int, int) extendSpan((int, int) word, int at) {
  final (ws, we) = word;
  if (at < ws) return (at, we);
  return (ws, max(we, at + 1));
}

/// 拖拖柄：[which] 0 起点、1 终点，拖到第 [at] 个字。至少留一个字，拖过了头就停在另一头
(int, int) dragHandle((int, int) span, int which, int at) {
  final (s, e) = span;
  if (which == 0) return (min(at, e - 1), e);
  return (s, max(at + 1, s + 1));
}

/// [r] 去掉和 [cut] 重叠的部分后剩下的几截（换样式、清除划线时，选中范围以外的划线留着）
List<(int, int)> cutRange((int, int) r, (int, int) cut) {
  final (a, b) = r;
  final (cs, ce) = cut;
  return [
    if (a < cs) (a, min(b, cs)),
    if (b > ce) (max(a, ce), b),
  ].where((x) => x.$2 > x.$1).toList();
}

/// 页面上 0–1 的框换成屏幕上的（[page] 是这一页在屏幕上的位置）
Rect pageToView(Rect r, Rect page) => Rect.fromLTRB(
  page.left + r.left * page.width,
  page.top + r.top * page.height,
  page.left + r.right * page.width,
  page.top + r.bottom * page.height,
);

/// 屏幕上的点换成页面上 0–1 的位置
Offset viewToPage(Offset p, Rect page) =>
    Offset((p.dx - page.left) / page.width, (p.dy - page.top) / page.height);
