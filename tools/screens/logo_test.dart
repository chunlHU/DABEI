import 'package:dabeidushu/app/logo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shot.dart';

/// 标志预览：圆角和圆形图标、浅色和深色底上的标志、App 里的小尺寸。
void main() {
  testWidgets('logo', (tester) async {
    await loadShotFonts(tester);
    Widget icon(double r) => ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: const CustomPaint(
        size: Size.square(160),
        painter: LogoPainter(background: BrandColors.paper, scale: 0.6),
      ),
    );
    await shot(
      tester,
      'logo',
      Container(
        color: const Color(0xFFE9E5DA),
        padding: const EdgeInsets.all(24),
        child: Wrap(
          spacing: 24,
          runSpacing: 24,
          children: [
            icon(36),
            icon(80),
            Container(
              color: BrandColors.paper,
              child: const CustomPaint(
                size: Size.square(160),
                painter: LogoPainter(scale: 0.8),
              ),
            ),
            Container(
              color: BrandColors.night,
              child: const CustomPaint(
                size: Size.square(160),
                painter: LogoPainter(colors: LogoColors.dark, scale: 0.8),
              ),
            ),
            Container(
              color: const Color(0xFF3F6D55),
              child: const CustomPaint(
                size: Size.square(160),
                painter: LogoPainter(colors: LogoColors.mono, scale: 0.5),
              ),
            ),
            for (final s in [48.0, 32.0, 20.0])
              ClipRRect(
                borderRadius: BorderRadius.circular(s * 0.24),
                child: CustomPaint(
                  size: Size.square(s),
                  painter: const LogoPainter(background: BrandColors.paper),
                ),
              ),
          ],
        ),
      ),
      size: const Size(420, 520),
    );
  });
}
