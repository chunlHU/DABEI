import 'dart:math';

import 'package:flutter/painting.dart' show Rect;

import 'engine/pdf_engine.dart';
import 'pdf_surface.dart';

/// 双栏切分：一页切成左右两栏，一栏一栏地看（每本书记一个，不同步）。
///
/// 左栏是 [left]–[leftEnd]，右栏是 [rightStart]–[right]（页宽的比例）；上下是 [top]–[bottom]
/// （去掉页面上下的空白）。找到了栏间空白时两栏在空白中间分开；找不到（扫描件没有文字层）时从页面正中分开，
/// 两栏各多留一点（[fallbackOverlap]），切口上的字两边都看得到。
class PdfSplit {
  const PdfSplit({
    required this.left,
    required this.leftEnd,
    required this.rightStart,
    required this.right,
    this.top = 0,
    this.bottom = 1,
  });

  /// 找不到栏间空白时，从正中分开、两栏各多留多少
  static const fallbackOverlap = 0.03;

  /// 找不到栏间空白时用的
  static const fallback = PdfSplit(
    left: 0,
    leftEnd: 0.5 + fallbackOverlap,
    rightStart: 0.5 - fallbackOverlap,
    right: 1,
  );

  final double left;
  final double leftEnd;
  final double rightStart;
  final double right;
  final double top;
  final double bottom;

  Rect get leftRegion => Rect.fromLTRB(left, top, leftEnd, bottom);
  Rect get rightRegion => Rect.fromLTRB(rightStart, top, right, bottom);

  /// 每页两块：先左栏、再右栏
  List<PdfSlice> slices(int pageCount) => [
    for (var i = 0; i < pageCount; i++) ...[
      PdfSlice(i, leftRegion),
      PdfSlice(i, rightRegion),
    ],
  ];

  Map<String, Object?> toJson() => {
    for (final (k, v) in [
      ('l', left),
      ('le', leftEnd),
      ('rs', rightStart),
      ('r', right),
      ('t', top),
      ('b', bottom),
    ])
      k: (v * 10000).round(),
  };

  static PdfSplit? fromJson(Object? j) {
    if (j is! Map) return null;
    double? v(String k) {
      final x = j[k];
      return x is num ? (x / 10000).clamp(0.0, 1.0).toDouble() : null;
    }

    final l = v('l'), le = v('le'), rs = v('rs'), r = v('r');
    if (l == null || le == null || rs == null || r == null) return null;
    final t = v('t') ?? 0, b = v('b') ?? 1;
    // 太窄、太矮的不算（数据坏了）
    if (le - l < 0.15 || r - rs < 0.15 || b - t < 0.3) return null;
    return PdfSplit(
      left: l,
      leftEnd: le,
      rightStart: rs,
      right: r,
      top: t,
      bottom: b,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PdfSplit &&
      other.left == left &&
      other.leftEnd == leftEnd &&
      other.rightStart == rightStart &&
      other.right == right &&
      other.top == top &&
      other.bottom == bottom;

  @override
  int get hashCode =>
      Object.hash(left, leftEnd, rightStart, right, top, bottom);

  @override
  String toString() =>
      'PdfSplit($left–$leftEnd | $rightStart–$right, $top–$bottom)';
}

/// 栏间空白最窄多宽（页宽的比例；一般论文的栏间是 4%–6%）
const _minGutter = 0.012;

/// 页边留多少（页宽、页高的比例）：字的外框以外再留一点，栏看着不顶边
const _pad = 0.015;

/// 一页上栏间空白从哪儿到哪儿（页宽的比例）：左栏的字到 start 为止，右栏的字从 end 开始；
/// 这一页不是左右两栏（单栏、没有字）时返回 null。
///
/// 把页面横着分成 400 格，数每一格被几个字盖住：两栏正文之间的空白几乎没有字盖住
/// （只有通栏的标题、图注、页码会横穿过去，盖住的很少）。在页面中间那一段（0.3–0.7）里找最宽的这种空白。
({double start, double end})? gutterOf(PdfPageText text) {
  const bins = 400;
  final cover = List<int>.filled(bins, 0);
  var chars = 0;
  for (var i = 0; i < text.boxes.length && i < text.text.length; i++) {
    final b = text.boxes[i];
    if (b == Rect.zero || b.width <= 0) continue;
    if (text.text[i].trim().isEmpty) continue;
    chars++;
    final from = (b.left * bins).floor().clamp(0, bins - 1);
    final to = (b.right * bins).ceil().clamp(0, bins);
    for (var k = from; k < to; k++) {
      cover[k]++;
    }
  }
  if (chars < 80) return null;
  // 有字的格子里一般盖住多少；空白的标准：不到它的 8%
  final used = [
    for (final c in cover)
      if (c > 0) c,
  ]..sort();
  if (used.isEmpty) return null;
  final typical = used[used.length ~/ 2];
  final limit = max(1, (typical * 0.08).floor());
  // 两边都要有正文：空白左右各至少 15% 的页宽有字
  (int, int)? best;
  var bestWidth = 0.0;
  var k = (bins * 0.3).floor();
  final end = (bins * 0.7).ceil();
  while (k < end) {
    if (cover[k] > limit) {
      k++;
      continue;
    }
    var e = k;
    while (e < bins && cover[e] <= limit) {
      e++;
    }
    final width = (e - k) / bins;
    if (width >= _minGutter && width > bestWidth) {
      bestWidth = width;
      best = (k, e);
    }
    k = e;
  }
  if (best == null) return null;
  var (from, to) = best;
  final leftText = cover.take(from).where((c) => c > limit);
  final rightText = cover.skip(to).where((c) => c > limit);
  if (leftText.length < bins * 0.15 || rightText.length < bins * 0.15) {
    return null;
  }
  // 左栏不是两端对齐时行尾参差不齐：空白的左边再往右收到几乎没有字的地方
  final tiny = max(1, (typical * 0.02).floor());
  while (from < to - 1 && cover[from] > tiny) {
    from++;
  }
  return (start: from / bins, end: to / bins);
}

/// 按文字层算出这本书怎么切：抽几页看栏间空白在哪儿（取中位数，个别单栏的页不影响）。
/// 左栏一直到右栏的字开始的地方、右栏从左栏的字结束的地方开始：栏间空白两栏都带上，哪一栏的字都不会被切掉。
/// 左右、上下去掉页边空白（按抽到的页里字最靠外的位置，再留一点）。
/// 抽到的页都没有两栏的样子（扫描件、单栏的书）时从正中分开（[PdfSplit.fallback]）。
PdfSplit detectSplit(List<PdfPageText?> samples) {
  final starts = <double>[], ends = <double>[];
  var l = 1.0, r = 0.0, t = 1.0, b = 0.0;
  for (final s in samples) {
    if (s == null || s.isEmpty) continue;
    if (gutterOf(s) case final g?) {
      starts.add(g.start);
      ends.add(g.end);
    }
    for (var i = 0; i < s.boxes.length && i < s.text.length; i++) {
      final box = s.boxes[i];
      if (box == Rect.zero || s.text[i].trim().isEmpty) continue;
      l = min(l, box.left);
      r = max(r, box.right);
      t = min(t, box.top);
      b = max(b, box.bottom);
    }
  }
  if (starts.isEmpty) return PdfSplit.fallback;
  double median(List<double> v) => (v..sort())[v.length ~/ 2];
  final gs = median(starts), ge = max(gs, median(ends));
  final left = max(0.0, min(l - _pad, gs - 0.2));
  final right = min(1.0, max(r + _pad, ge + 0.2));
  final top = max(0.0, t - _pad);
  final bottom = min(1.0, b + _pad);
  return PdfSplit(
    left: left,
    leftEnd: ge,
    rightStart: gs,
    right: right,
    top: bottom - top < 0.3 ? 0 : top,
    bottom: bottom - top < 0.3 ? 1 : bottom,
  );
}

/// 抽哪几页看：最多 [count] 页，均匀分布（页数多时跳过第一页：常是通栏的标题、摘要）
List<int> splitSamplePages(int pageCount, {int count = 12}) {
  if (pageCount <= 0) return const [];
  final from = pageCount > 3 ? 1 : 0;
  final n = min(count, pageCount - from);
  return [
    ...{
      for (var i = 0; i < n; i++)
        from + ((pageCount - from - 1) * (n == 1 ? 0 : i / (n - 1))).round(),
    },
  ];
}
