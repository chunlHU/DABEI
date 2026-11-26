import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import 'widgets/book_cover.dart' show fadeInFrame;

/// 书架语录的背景：素色、宣纸、亚麻、稿纸、青海波、远山，或者自己选的图片（淡淡地铺在底下）。
/// 纹理都是代码画的（不用图片文件），浅色 / 深色主题下都很淡，不抢字。
enum MottoBackground { plain, paper, linen, grid, wave, mountain, photo }

extension MottoBackgroundX on MottoBackground {
  String get label => S.mottoBackgroundNames[index];

  static MottoBackground of(String? name) =>
      MottoBackground.values.where((b) => b.name == name).firstOrNull ??
      MottoBackground.plain;
}

/// 自选图片铺在底下时的不透明度（看得出是什么，但不抢字）
const mottoPhotoOpacity = 0.32;

/// 每种背景的底色和纹路的颜色
({Color base, Color line}) _tones(MottoBackground b) => switch (b) {
  MottoBackground.plain || MottoBackground.photo => (
    base: const Color(0xFFC9A863),
    line: const Color(0xFF8A7448),
  ),
  MottoBackground.paper => (
    base: const Color(0xFFD9C49A),
    line: const Color(0xFF7D6A4A),
  ),
  MottoBackground.linen => (
    base: const Color(0xFFBFB6A3),
    line: const Color(0xFF6E6656),
  ),
  MottoBackground.grid => (
    base: const Color(0xFFC6CDB8),
    line: const Color(0xFF6F8A66),
  ),
  MottoBackground.wave => (
    base: const Color(0xFFAFC3C6),
    line: const Color(0xFF4F7480),
  ),
  MottoBackground.mountain => (
    base: const Color(0xFFC3CCC2),
    line: const Color(0xFF5F7569),
  ),
};

/// 背景的底色（叠在卡片底色上）
Color mottoBaseColor(BuildContext context, MottoBackground b) {
  final p = context.palette;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return Color.alphaBlend(
    _tones(b).base.withValues(alpha: dark ? 0.10 : 0.22),
    p.surface,
  );
}

/// 铺满的背景层
class MottoBackdrop extends ConsumerWidget {
  const MottoBackdrop({super.key, required this.background, this.photo});

  final MottoBackground background;

  /// 自选图片（App 私有目录里的相对路径）
  final String? photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = mottoBaseColor(context, background);
    final file = background == MottoBackground.photo && photo != null
        ? File(ref.watch(appPathsProvider).abs(photo!))
        : null;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: base),
          if (file != null && file.existsSync())
            Opacity(
              opacity: dark ? mottoPhotoOpacity * 0.7 : mottoPhotoOpacity,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 1.2, sigmaY: 1.2),
                child: Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth: 600,
                  frameBuilder: fadeInFrame,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            )
          else if (background != MottoBackground.plain &&
              background != MottoBackground.photo)
            CustomPaint(
              painter: MottoTexturePainter(
                background,
                line: _tones(background).line
                    .withValues(alpha: dark ? 0.22 : 0.16),
                base: base,
              ),
            ),
        ],
      ),
    );
  }
}

/// 纹路：宣纸的纤维、亚麻的经纬、稿纸的格子、青海波、远山
class MottoTexturePainter extends CustomPainter {
  const MottoTexturePainter(
    this.background, {
    required this.line,
    required this.base,
  });

  final MottoBackground background;
  final Color line;

  /// 底色（青海波一层层盖住下面的半圆用）
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    switch (background) {
      case MottoBackground.paper:
        _paper(canvas, size);
      case MottoBackground.linen:
        _linen(canvas, size);
      case MottoBackground.grid:
        _grid(canvas, size);
      case MottoBackground.wave:
        _wave(canvas, size);
      case MottoBackground.mountain:
        _mountain(canvas, size);
      case MottoBackground.plain || MottoBackground.photo:
        break;
    }
  }

  /// 宣纸：随意的细纤维和小斑点
  void _paper(Canvas c, Size size) {
    final rnd = Random(7);
    final fiber = Paint()
      ..color = line.withValues(alpha: line.a * 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..strokeCap = StrokeCap.round;
    final n = (size.width * size.height / 420).round();
    for (var i = 0; i < n; i++) {
      final x = rnd.nextDouble() * size.width;
      final y = rnd.nextDouble() * size.height;
      final a = rnd.nextDouble() * pi;
      final l = 4 + rnd.nextDouble() * 12;
      final bend = (rnd.nextDouble() - 0.5) * 6;
      final end = Offset(x + cos(a) * l, y + sin(a) * l);
      final mid = Offset((x + end.dx) / 2 + bend, (y + end.dy) / 2 - bend);
      c.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(mid.dx, mid.dy, end.dx, end.dy),
        fiber,
      );
    }
    final dot = Paint()..color = line.withValues(alpha: line.a * 0.9);
    for (var i = 0; i < n ~/ 2; i++) {
      c.drawCircle(
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
        0.4 + rnd.nextDouble() * 0.7,
        dot,
      );
    }
  }

  /// 亚麻：细密的经线纬线，粗细、深浅有一点不均
  void _linen(Canvas c, Size size) {
    final rnd = Random(11);
    final paint = Paint()..strokeWidth = 0.6;
    for (var y = 0.0; y < size.height; y += 3) {
      paint.color = line.withValues(
        alpha: line.a * (0.25 + rnd.nextDouble() * 0.6),
      );
      c.drawLine(Offset(0, y), Offset(size.width, y + rnd.nextDouble()), paint);
    }
    for (var x = 0.0; x < size.width; x += 2.4) {
      paint.color = line.withValues(
        alpha: line.a * (0.3 + rnd.nextDouble() * 0.8),
      );
      c.drawLine(
        Offset(x, 0),
        Offset(x + rnd.nextDouble(), size.height),
        paint,
      );
    }
  }

  /// 稿纸：方格，四边留一圈
  void _grid(Canvas c, Size size) {
    const cell = 15.0;
    final paint = Paint()
      ..color = line
      ..strokeWidth = 0.6
      ..style = PaintingStyle.stroke;
    final cols = ((size.width - 12) / cell).floor();
    final rows = ((size.height - 12) / cell).floor();
    final left = (size.width - cols * cell) / 2;
    final top = (size.height - rows * cell) / 2;
    for (var i = 0; i <= cols; i++) {
      c.drawLine(
        Offset(left + i * cell, top),
        Offset(left + i * cell, top + rows * cell),
        paint,
      );
    }
    for (var j = 0; j <= rows; j++) {
      c.drawLine(
        Offset(left, top + j * cell),
        Offset(left + cols * cell, top + j * cell),
        paint,
      );
    }
    c.drawRect(
      Rect.fromLTWH(left - 3, top - 3, cols * cell + 6, rows * cell + 6),
      paint..strokeWidth = 0.9,
    );
  }

  /// 青海波：一排排叠着的鳞片（同心半圆），下一排盖住上一排
  void _wave(Canvas c, Size size) {
    const r = 13.0;
    final paint = Paint()
      ..color = line
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    final cover = Paint()..color = base;
    var row = 0;
    for (var y = 0.0; y < size.height + r * 1.5; y += r * 0.5) {
      final shift = row.isOdd ? r : 0.0;
      for (var x = -r + shift; x < size.width + r * 2; x += r * 2) {
        final center = Offset(x, y);
        final rect = Rect.fromCircle(center: center, radius: r);
        c.drawPath(
          Path()
            ..moveTo(x - r, y)
            ..arcTo(rect, pi, pi, false)
            ..close(),
          cover,
        );
        for (final k in [1.0, 0.68, 0.36]) {
          c.drawArc(
            Rect.fromCircle(center: center, radius: r * k),
            pi,
            pi,
            false,
            paint,
          );
        }
      }
      row++;
    }
  }

  /// 远山：下半截几层淡淡的山影，越远越淡
  void _mountain(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final layers = [
      (base: 0.58, amp: 0.16, alpha: 0.35, seed: 3),
      (base: 0.7, amp: 0.13, alpha: 0.6, seed: 5),
      (base: 0.84, amp: 0.1, alpha: 1.0, seed: 9),
    ];
    for (final l in layers) {
      final rnd = Random(l.seed);
      final path = Path()..moveTo(0, h);
      var x = 0.0;
      path.lineTo(0, h * l.base);
      while (x < w) {
        final step = w * (0.18 + rnd.nextDouble() * 0.2);
        final peak = h * (l.base - l.amp * (0.4 + rnd.nextDouble() * 0.6));
        path.quadraticBezierTo(x + step / 2, peak, x + step, h * l.base);
        x += step;
      }
      path
        ..lineTo(w, h)
        ..close();
      c.drawPath(
        path,
        Paint()..color = line.withValues(alpha: line.a * l.alpha * 1.4),
      );
    }
    // 一轮淡淡的月亮
    c.drawCircle(
      Offset(w * 0.8, h * 0.22),
      h * 0.08,
      Paint()..color = line.withValues(alpha: line.a * 0.5),
    );
  }

  @override
  bool shouldRepaint(MottoTexturePainter old) =>
      old.background != background || old.line != line || old.base != base;
}
