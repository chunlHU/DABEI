import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'paper_texture.dart';

/// 自动阅读左右翻页时的折页：当前页从右上角掀起，折痕慢慢扫到左边，露出下面的下一页。
///
/// 做法是纸张折叠的几何：右上角 C 被拉到点 P，折痕就是 C、P 连线的垂直平分线；
/// 折痕靠 C 一侧的那块纸翻过去（沿折痕镜像），盖在当前页剩下的部分上，原来的位置露出下一页。
/// P 从 C 出发，往左、往下走一条弧线，最后到页面左边外面一个页宽处：
/// 一开始折痕斜着，只折起右上角；越往后折痕越接近竖直，整页翻过去。
///
/// 只算多边形、不画文字：当前页和下一页还是原来那两个画好的图层，这里只决定当前页露出哪一块（裁剪），
/// 另外画折过去的纸背和阴影。
class CurlFrame {
  CurlFrame._(this.size, this.corner, this.point);

  /// 进度 [t]（0–1）时的折页。[t] 太小（还没折起来）时返回 null。
  /// [fromLeft]：从左上角掀起、往右翻（阅读方向从右往左时），几何左右镜像
  static CurlFrame? at(Size size, double t, {bool fromLeft = false}) {
    if (t <= 0) return null;
    final w = size.width, h = size.height;
    final e = t.clamp(0.0, 1.0);
    final corner = Offset(fromLeft ? 0 : w, 0);
    // 往左走两个页宽（最后折痕在页面左边），开头往下沉得多、后面收回来：
    // 一开始折痕是斜的（掀起一个角），越往后越直（整页翻过去）
    final x = w - 2 * w * e;
    final point = Offset(
      fromLeft ? w - x : x,
      h * 0.25 * sin(pi * e) * (1 - e),
    );
    if ((corner - point).distance < 0.5) return null;
    return CurlFrame._(size, corner, point);
  }

  final Size size;

  /// 被拉起的角（右上角）
  final Offset corner;

  /// 这个角现在被拉到的地方
  final Offset point;

  /// 折痕上的一点（C、P 的中点）
  Offset get mid => (corner + point) / 2;

  /// 折痕的法向（单位向量，指向被掀起的一侧）
  Offset get normal {
    final d = corner - point;
    return d / d.distance;
  }

  List<Offset> get _page => [
    Offset.zero,
    Offset(size.width, 0),
    Offset(size.width, size.height),
    Offset(0, size.height),
  ];

  /// 当前页还平铺着的那一块（折痕靠 P 一侧）
  List<Offset> get remaining => clipHalfPlane(_page, mid, normal);

  /// 掀起来、露出下一页的那一块（折痕靠 C 一侧）
  List<Offset> get lifted => clipHalfPlane(_page, mid, -normal);

  /// 折过去的纸背：[lifted] 沿折痕镜像（可能伸出页面，画的时候裁到页面里）
  List<Offset> get flap => [for (final p in lifted) reflect(p, mid, normal)];
}

/// 多边形和半平面 (X − [m])·[n] ≤ 0 的交（Sutherland–Hodgman，凸多边形够用）。
List<Offset> clipHalfPlane(List<Offset> poly, Offset m, Offset n) {
  double side(Offset p) => (p.dx - m.dx) * n.dx + (p.dy - m.dy) * n.dy;
  final out = <Offset>[];
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], b = poly[(i + 1) % poly.length];
    final sa = side(a), sb = side(b);
    if (sa <= 0) out.add(a);
    if ((sa < 0 && sb > 0) || (sa > 0 && sb < 0)) {
      final k = sa / (sa - sb);
      out.add(Offset.lerp(a, b, k)!);
    }
  }
  return out;
}

/// 点 [p] 沿过 [m]、法向为 [n]（单位向量）的直线镜像
Offset reflect(Offset p, Offset m, Offset n) {
  final d = (p.dx - m.dx) * n.dx + (p.dy - m.dy) * n.dy;
  return p - n * (2 * d);
}

Path polygonPath(List<Offset> poly) => Path()..addPolygon(poly, true);

/// 当前页只露出还平铺着的那一块
class CurlClipper extends CustomClipper<Path> {
  CurlClipper(this.frame);

  final CurlFrame frame;

  @override
  Path getClip(Size size) => polygonPath(frame.remaining);

  @override
  bool shouldReclip(CurlClipper old) => old.frame.point != frame.point;
}

/// 画折过去的纸背、纸背投在当前页上的影子、折痕边上下一页上的阴影。
class CurlPainter extends CustomPainter {
  CurlPainter({
    required this.frame,
    required this.paper,
    this.texture,
    required this.dark,
  });

  final CurlFrame frame;

  /// 纸的颜色（主题底色）；有背景图时纸背也画背景图
  final Color paper;
  final ui.Image? texture;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final n = frame.normal, m = frame.mid;
    canvas
      ..save()
      ..clipRect(page);

    // 1. 折痕边上、刚露出来的下一页上的一道阴影（掀起来的纸挡住了光）
    final lifted = frame.lifted;
    if (lifted.length >= 3) {
      canvas
        ..save()
        ..clipPath(polygonPath(lifted))
        ..drawPaint(
          Paint()
            ..shader = ui.Gradient.linear(m, m + n * 36, const [
              Color(0x38000000),
              Color(0x00000000),
            ]),
        )
        ..restore();
    }

    // 2. 纸背：先画投在当前页上的影子，再画纸
    final flap = frame.flap;
    if (flap.length >= 3) {
      final path = polygonPath(flap);
      canvas.drawShadow(path, const Color(0xFF000000), 6, false);
      canvas
        ..save()
        ..clipPath(path);
      final t = texture;
      if (t != null) {
        paintPaper(canvas, page, t);
      } else {
        canvas.drawRect(page, Paint()..color = paper);
      }
      // 纸背比正面淡一点（像透着光），靠折痕的地方暗一些，看得出是弯过去的
      canvas
        ..drawRect(
          page,
          Paint()
            ..color = const Color(0xFFFFFFFF)
                .withValues(alpha: dark ? 0.06 : 0.28),
        )
        ..drawPaint(
          Paint()
            ..shader = ui.Gradient.linear(
              m,
              m - n * max(48.0, size.width * 0.35),
              const [Color(0x2A000000), Color(0x00000000), Color(0x0F000000)],
              const [0, 0.35, 1],
            ),
        )
        ..restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CurlPainter old) =>
      old.frame.point != frame.point ||
      old.paper != paper ||
      !identical(old.texture, texture) ||
      old.dark != dark;
}
