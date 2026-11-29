import 'package:flutter/painting.dart';

import 'layout.dart';
import 'pager.dart';

// 上下自动阅读时的"聚焦"：屏幕上有一条看不见的聚焦线，滚到这条线上的那一整段亮着，上下其余的字暗下去，
// 眼睛跟着亮的那段走就行。按段落而不是固定几行亮，读到哪段一目了然，段落换了亮的地方平滑地挪过去。

/// 聚焦线在正文区域里的高度（从上往下 42%：比正中稍高，下面留出接下来要读的几行）
const spotlightFocus = 0.42;

/// 暗下去的字留多少（0–1）
const spotlightDim = 0.3;

/// 聚焦线 [focus]（正文区域坐标）落在哪一段，返回这一段在正文区域里的上下边。
///
/// [slots] 是正在显示的几页和它们顶部在正文区域里的位置（上下滚动时前后页都可能露出来）；
/// 一段跨两页时把两页上的部分合起来。聚焦线正好落在段间空白里时取离得最近的那段。
(double, double)? paragraphBand(List<(PageRef, double)> slots, double focus) {
  SectionLayout? layout;
  var para = -1;
  var best = double.infinity;
  for (final (ref, top) in slots) {
    for (final f in ref.page.fragments) {
      final (y0, y1) = _extent(ref, f, top);
      final d = focus < y0 ? y0 - focus : (focus > y1 ? focus - y1 : 0.0);
      if (d < best) {
        best = d;
        layout = ref.layout;
        para = f.para;
      }
    }
  }
  if (layout == null) return null;
  var a = double.infinity, b = double.negativeInfinity;
  for (final (ref, top) in slots) {
    if (!identical(ref.layout, layout)) continue;
    for (final f in ref.page.fragments) {
      if (f.para != para) continue;
      final (y0, y1) = _extent(ref, f, top);
      if (y0 < a) a = y0;
      if (y1 > b) b = y1;
    }
  }
  return (a, b);
}

(double, double) _extent(PageRef ref, PageFragment f, double top) {
  final p = ref.layout.paragraphs[f.para];
  final y0 = top + f.y;
  return (y0, y0 + p.lineBottoms[f.lastLine] - p.lineTops[f.firstLine]);
}

/// 聚焦用的遮罩：[band] 里不透明，往外 [fade] 的距离渐变到 [spotlightDim]。
/// 用 dstIn 盖在透明底的页面上，只让字变淡，纸纹不受影响。
Shader spotlightShader(Rect rect, (double, double) band, double fade) {
  final h = rect.height <= 0 ? 1.0 : rect.height;
  final raw = [
    0.0,
    (band.$1 - fade) / h,
    band.$1 / h,
    band.$2 / h,
    (band.$2 + fade) / h,
    1.0,
  ];
  final stops = <double>[];
  var last = 0.0;
  for (final s in raw) {
    last = s.clamp(last, 1.0);
    stops.add(last);
  }
  const dim = Color.fromRGBO(0, 0, 0, spotlightDim);
  const full = Color(0xFF000000);
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: const [dim, dim, full, full, dim, dim],
    stops: stops,
  ).createShader(rect);
}
