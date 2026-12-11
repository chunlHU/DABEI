import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// 听书用的耳机图标（自己画的）：Material 的耳机棱角分明、耳罩方方的，和 App 里圆润的线条图标不搭。
/// 这里头梁是一段圆弧、耳罩是两头圆的胶囊，笔画都是圆头。
///
/// [filled]：耳罩涂实（正在听书）；[paused]：两个耳罩中间画两道暂停的短竖线（听书暂停了）。
class HeadphonesIcon extends StatelessWidget {
  const HeadphonesIcon({
    super.key,
    this.size = 24,
    this.color,
    this.filled = false,
    this.paused = false,
  });

  final double size;
  final Color? color;
  final bool filled;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? const Color(0xFF000000);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: HeadphonesPainter(color: c, filled: filled, paused: paused),
      ),
    );
  }
}

class HeadphonesPainter extends CustomPainter {
  const HeadphonesPainter({
    required this.color,
    this.filled = false,
    this.paused = false,
  });

  final Color color;
  final bool filled;
  final bool paused;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    // 和 Material 图标一样在 24 格里留 2 格边
    final stroke = s * 0.085;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // 头梁：从左耳罩的顶上绕过头顶到右耳罩，圆弧略大于半圆，两头往下伸一点
    final r = s * 0.36;
    final center = Offset(s / 2, s * 0.54);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      pi * 1.02,
      pi * 0.96,
      false,
      line,
    );
    // 耳罩：两头圆的胶囊
    final cupW = s * 0.2, cupH = s * 0.34, top = s * 0.52;
    for (final x in [
      center.dx - r - stroke * 0.1,
      center.dx + r + stroke * 0.1,
    ]) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, top + cupH / 2),
          width: cupW,
          height: cupH,
        ),
        Radius.circular(cupW / 2),
      );
      if (filled) {
        canvas.drawRRect(rect.inflate(stroke / 2), Paint()..color = color);
      } else {
        canvas.drawRRect(rect, line);
      }
    }
    if (paused) {
      final y0 = s * 0.6, y1 = s * 0.8;
      for (final dx in [-s * 0.065, s * 0.065]) {
        canvas.drawLine(
          Offset(s / 2 + dx, y0),
          Offset(s / 2 + dx, y1),
          line..strokeWidth = stroke * 0.9,
        );
      }
    }
  }

  @override
  bool shouldRepaint(HeadphonesPainter old) =>
      old.color != color || old.filled != filled || old.paused != paused;
}
