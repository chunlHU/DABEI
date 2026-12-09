import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'engine/pdf_engine.dart';

/// 涂鸦的一笔：颜色、粗细（占页面宽度的比例）、经过的点（0–1 的比例坐标）。
/// 按比例存，放大缩小、换手机屏幕都对得上。
class InkStroke {
  const InkStroke(this.color, this.width, this.points);

  final Color color;

  /// 笔的粗细：页面宽度的多少
  final double width;
  final List<Offset> points;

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
  };

  static InkStroke? fromJson(Object? j) {
    if (j is! Map) return null;
    final c = j['c'], w = j['w'], p = j['p'];
    if (c is! num || w is! num || p is! List || p.length < 2) return null;
    final points = <Offset>[
      for (var i = 0; i + 1 < p.length; i += 2)
        Offset((p[i] as num) / 10000, (p[i + 1] as num) / 10000),
    ];
    return InkStroke(Color(c.toInt()), w / 10000, points);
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
