import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'engine/pdf_engine.dart';

/// 涂鸦的一笔：颜色、粗细（占页面宽度的比例）、经过的点（0–1 的比例坐标）。
/// 按比例存，放大缩小、换手机屏幕都对得上。
///
/// 白板上的钢笔另有每个点的笔压 [pressures]（0–1），画的时候粗细跟着变；
/// 白板的坐标都按白板宽度算（往下可以超过 1）。
class InkStroke {
  const InkStroke(this.color, this.width, this.points, [this.pressures]);

  final Color color;

  /// 笔的粗细：页面宽度的多少（钢笔是笔压正好一半时的粗细）
  final double width;
  final List<Offset> points;

  /// 每个点的笔压（和 [points] 一样多）；null：粗细不变（涂鸦笔）
  final List<double>? pressures;

  bool get isPen => pressures != null;

  /// 存成整数（万分之一），一页几十笔也只有几 KB
  Map<String, Object?> toJson() => {
    'c': color.toARGB32(),
    'w': (width * 10000).round(),
    'p': [
      for (final p in points) ...[
        (p.dx * 10000).round(),
        (p.dy * 10000).round(),
      ],
    ],
    // 笔压按百分之一存；旧版 App 不认这一项，照样按固定粗细画
    if (pressures case final q?) 'q': [for (final v in q) (v * 100).round()],
  };

  static InkStroke? fromJson(Object? j) {
    if (j is! Map) return null;
    final c = j['c'], w = j['w'], p = j['p'];
    if (c is! num || w is! num || p is! List || p.length < 2) return null;
    final points = <Offset>[
      for (var i = 0; i + 1 < p.length; i += 2)
        Offset((p[i] as num) / 10000, (p[i + 1] as num) / 10000),
    ];
    final q = j['q'];
    final pressures = q is List && q.length == points.length
        ? [for (final v in q) ((v as num) / 100).clamp(0.0, 1.0).toDouble()]
        : null;
    return InkStroke(Color(c.toInt()), w / 10000, points, pressures);
  }

  /// 这一笔有没有碰到以 [at] 为圆心、[radius] 为半径的圆（橡皮）。
  /// [aspect] = 页面高 ÷ 宽：比例坐标里横竖的单位不一样长，按页面的实际比例算距离
  bool hits(Offset at, double radius, double aspect) {
    Offset s(Offset o) => Offset(o.dx, o.dy * aspect);
    final c = s(at);
    final r = radius + width / 2;
    if (points.length == 1) return (s(points.first) - c).distance <= r;
    for (var i = 0; i + 1 < points.length; i++) {
      if (_segDist(c, s(points[i]), s(points[i + 1])) <= r) return true;
    }
    return false;
  }

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(
      0.0,
      1.0,
    );
    return (p - (a + ab * t)).distance;
  }
}

/// 涂鸦笔的颜色（红、蓝、黑、绿、黄）和粗细
abstract final class InkPens {
  /// 红、蓝、黑三种就够了（旧笔迹里的其他颜色照样显示）
  static const colors = [
    Color(0xFFD9534F),
    Color(0xFF3D7FC6),
    Color(0xFF222222),
  ];

  /// 细、中、粗（页面宽度的比例）
  static const widths = [0.002, 0.004, 0.008];

  /// 橡皮的半径（页面宽度的比例）
  static const eraser = 0.012;
}

List<InkStroke> decodeInk(Object? list) => [
  if (list is List)
    for (final s in list) ?InkStroke.fromJson(s),
];

List<Object?> encodeInk(List<InkStroke> strokes) => [
  for (final s in strokes) s.toJson(),
];

/// 在 [size] 大小的页面上画笔迹
void paintInk(Canvas canvas, Size size, Iterable<InkStroke> strokes) {
  for (final s in strokes) {
    if (s.isPen) {
      _paintPen(canvas, size, s);
      continue;
    }
    final paint = Paint()
      ..color = s.color
      ..strokeWidth = max(0.5, s.width * size.width)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final pts = [
      for (final p in s.points) Offset(p.dx * size.width, p.dy * size.height),
    ];
    if (pts.length == 1) {
      canvas.drawCircle(
        pts.first,
        paint.strokeWidth / 2,
        paint..style = PaintingStyle.fill,
      );
      continue;
    }
    // 相邻两点的中点连成二次曲线：手指画得快、点稀时也圆滑
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = (pts[i] + pts[i + 1]) / 2;
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    canvas.drawPath(path, paint);
  }
}

/// 钢笔的粗细：笔压 0 时是基准的 [penThin] 倍，1 时是 [penThick] 倍
const penThin = 0.45, penThick = 1.5;

/// 笔压 [p] 时的粗细（相对基准粗细的倍数）
double penScale(double p) => penThin + (penThick - penThin) * p.clamp(0.0, 1.0);

/// 钢笔：沿着平滑后的笔画一小段一小段画，每段粗细按两头的笔压插值。墨水不透明，
/// 段和段的圆头叠在一起看不出接缝
void _paintPen(Canvas canvas, Size size, InkStroke s) {
  final q = s.pressures!;
  final base = s.width * size.width;
  final paint = Paint()
    ..color = s.color
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  final pts = [
    for (final p in s.points) Offset(p.dx * size.width, p.dy * size.height),
  ];
  if (pts.length == 1) {
    canvas.drawCircle(
      pts.first,
      max(0.4, base * penScale(q.first) / 2),
      Paint()..color = s.color,
    );
    return;
  }
  // 和涂鸦笔一样用中点连二次曲线，再把每段曲线细分成几小段
  var from = pts.first;
  var fromQ = q.first;
  void segment(Offset to, double toQ) {
    paint.strokeWidth = max(0.5, base * penScale((fromQ + toQ) / 2));
    canvas.drawLine(from, to, paint);
    from = to;
    fromQ = toQ;
  }

  void curve(Offset a, Offset c, Offset b, double qa, double qb) {
    final len = (c - a).distance + (b - c).distance;
    final steps = (len / 3).ceil().clamp(1, 12);
    for (var k = 1; k <= steps; k++) {
      final t = k / steps;
      final u = 1 - t;
      segment(a * (u * u) + c * (2 * u * t) + b * (t * t), qa + (qb - qa) * t);
    }
  }

  for (var i = 1; i < pts.length - 1; i++) {
    final mid = (pts[i] + pts[i + 1]) / 2;
    curve(from, pts[i], mid, fromQ, (q[i] + q[i + 1]) / 2);
  }
  segment(pts.last, q.last);
}

class InkPainter extends CustomPainter {
  InkPainter(this.strokes, {super.repaint});

  final List<InkStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) => paintInk(canvas, size, strokes);

  @override
  bool shouldRepaint(InkPainter old) => true;
}

/// 涂鸦那一页的截图：整页加上笔迹，宽 [width] 像素，PNG
Future<Uint8List?> composeInkPng(
  PdfEngine engine,
  int page,
  List<InkStroke> strokes, {
  int width = 1080,
}) async {
  final img = await engine.renderPage(page, width);
  try {
    final size = Size(img.width.toDouble(), img.height.toDouble());
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawImage(img, Offset.zero, Paint());
    paintInk(canvas, size, strokes);
    final out = await rec.endRecording().toImage(img.width, img.height);
    try {
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      out.dispose();
    }
  } finally {
    img.dispose();
  }
}

/// 框选摘录的图片：框住的那一块，按大约 2.5 倍屏幕密度渲染（放大看也清楚），PNG。
/// 套索摘录时 [lasso] 是圈出的形状（页面上 0–1 的点），形状外面留成透明
Future<Uint8List?> regionPng(
  PdfEngine engine,
  int page,
  Rect region, {
  List<Offset>? lasso,
}) async {
  final pageW = engine.pageSizes[page].width;
  // 页面宽按点算，×3 约 216 dpi；限制在 300–2400 像素之间
  final width = (pageW * region.width * 3).round().clamp(300, 2400);
  var img = await engine.renderRegion(page, region, width);
  try {
    if (lasso != null && lasso.length >= 3) {
      final size = Size(img.width.toDouble(), img.height.toDouble());
      final rec = ui.PictureRecorder();
      Canvas(rec)
        ..clipPath(lassoPath(lasso, region, size))
        ..drawImage(img, Offset.zero, Paint());
      final masked = await rec.endRecording().toImage(img.width, img.height);
      img.dispose();
      img = masked;
    }
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    img.dispose();
  }
}

/// 套索的点（页面上 0–1）换成 [region] 这一块画成 [size] 大时的封闭路径
Path lassoPath(List<Offset> points, Rect region, Size size) {
  Offset map(Offset o) => Offset(
    (o.dx - region.left) / region.width * size.width,
    (o.dy - region.top) / region.height * size.height,
  );
  final path = Path()..fillType = PathFillType.nonZero;
  if (points.isEmpty) return path;
  path.moveTo(map(points.first).dx, map(points.first).dy);
  for (final o in points.skip(1)) {
    final m = map(o);
    path.lineTo(m.dx, m.dy);
  }
  return path..close();
}

/// 白板的纸色：不跟主题变（夜间也是浅色纸），黑墨水在哪儿都看得清；笔记图片也用它
const boardPaper = Color(0xFFFBFAF5);

/// 白板笔迹最下面到哪里（白板坐标，按宽度算）；没有笔迹是 0
double boardBottom(Iterable<InkStroke> strokes) {
  var bottom = 0.0;
  for (final s in strokes) {
    for (final p in s.points) {
      if (p.dy > bottom) bottom = p.dy;
    }
  }
  return bottom;
}

/// 白板笔记的图片：从白板顶上画到最下面一笔再往下留一点，宽 [width] 像素（PNG）。
/// 白板写得很长时整体缩小，高不超过 [maxHeight] 像素
Future<Uint8List?> composeBoardPng(
  List<InkStroke> strokes, {
  int width = 1080,
  int maxHeight = 4320,
}) async {
  // 至少留出半个宽度那么高（空白板、只写了一两行时卡片上不会是一条细缝）
  final contentH = max(0.5, boardBottom(strokes) + 0.06);
  var w = width.toDouble();
  if (w * contentH > maxHeight) w = maxHeight / contentH;
  final pw = max(1, w.round()), ph = max(1, (w * contentH).round());
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)
    ..drawRect(
      Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()),
      Paint()..color = boardPaper,
    );
  paintInk(canvas, Size(pw.toDouble(), pw.toDouble()), strokes);
  final img = await rec.endRecording().toImage(pw, ph);
  try {
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    img.dispose();
  }
}
