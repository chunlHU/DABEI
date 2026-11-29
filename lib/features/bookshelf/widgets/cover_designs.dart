import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../reader/render/cjk_spacing.dart' show isHan;
import '../title_keywords.dart';
import 'book_cover.dart';

/// 内置封面的风格：书没有封面时随机用一种（按书固定），也可以在设置里统一成一种、给某本书单独换。
///
/// 都是现画的（底纹、图形用画笔画，书名用文字排），不是图片：任何尺寸都清楚，不占安装包。
/// 编织、牛皮纸、布面、墨夜几种带纹理（浮雕线、纸的颗粒和纤维、布纹、颗粒），看着有质感。
enum CoverStyle {
  /// 原来的文字封面：沉静的底色、书名、细线、作者
  classic,

  /// 编织浮雕：亮色卡纸上压出的编织纹，大号粗体书名
  weave,

  /// 牛皮纸：带颗粒和纤维的纸，双色衬线书名
  kraft,

  /// 布面精装：细密的布纹，居中的白字和小方框
  cloth,

  /// 几何色块：白纸上两块大圆，竖排书名
  geometric,

  /// 墨夜：黑色磨砂纸，一点暖光，竖排浅色书名
  ink,

  /// 大字：浅灰底上浮雕的一个大字，左下角小标题
  initial,

  /// 山水：淡彩的天、雪山、海和沙滩
  landscape,

  /// 立方纹样：亮底上一片黑白立方体图案
  pattern,
}

/// 按 [seed]（书的 id）随机选的风格：同一本书每次一样
CoverStyle randomCoverStyle(String seed) =>
    CoverStyle.values[_mix(BookTones.hashOf('$seed#cover')) %
        CoverStyle.values.length];

int _variant(String seed, int n) => _mix(BookTones.hashOf('$seed#tone')) % n;

/// 把字符串散列再搅匀一次：只差最后一个字的 id（a、b、c……）散列值也只差一点，直接取余会扎堆在同一种风格上
int _mix(int h) {
  var x = h & 0xffffffff;
  x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff;
  x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff;
  return (x ^ (x >> 16)) & 0x7fffffff;
}

/// 每种风格的几套配色（按书选一套）
const _weaveTones = [
  Color(0xFFE2663E),
  Color(0xFFD9A142),
  Color(0xFF5E8C82),
  Color(0xFFB9534B),
  Color(0xFF8E9459),
];
const _kraftTones = [
  Color(0xFFE4B83E),
  Color(0xFFC8A26A),
  Color(0xFFD8C3A0),
  Color(0xFFA9BC8F),
];
const _clothTones = [
  Color(0xFFC6524C),
  Color(0xFF2F4B6E),
  Color(0xFF3E5F4B),
  Color(0xFF6E4B3B),
  Color(0xFF555A62),
];
const _geoTones = [
  (Color(0xFF3B5BA5), Color(0xFFE27D7D)),
  (Color(0xFF2E7D6B), Color(0xFFF0B44C)),
  (Color(0xFFD9543E), Color(0xFF3B4A6B)),
  (Color(0xFF7A5AA6), Color(0xFFF2C14E)),
];
const _initialAccents = [
  Color(0xFFE0453A),
  Color(0xFF2F6FD6),
  Color(0xFF2E9E6A),
  Color(0xFFE0A33A),
];
const _patternTones = [
  Color(0xFFF2D02F),
  Color(0xFFEDE6D6),
  Color(0xFFE86A4A),
  Color(0xFF9CC3D5),
];

/// （天顶、地平线、远山、近山、海、沙、草）
const _landscapeTones = [
  (
    Color(0xFFBFE2E4),
    Color(0xFFEEF3EA),
    Color(0xFF9FCFCF),
    Color(0xFF7DB8B4),
    Color(0xFFA6D6D6),
    Color(0xFFF1DACD),
    Color(0xFFD8E26A),
  ),
  (
    Color(0xFFF3C9B5),
    Color(0xFFFBEADF),
    Color(0xFFC9A7B8),
    Color(0xFFA0849A),
    Color(0xFFE6B9A6),
    Color(0xFFF6E2C8),
    Color(0xFFE9C46A),
  ),
  (
    Color(0xFFCAD7E8),
    Color(0xFFF1F1EC),
    Color(0xFFA9B9CF),
    Color(0xFF8399B5),
    Color(0xFFB7C9DD),
    Color(0xFFEFE3D3),
    Color(0xFFB8CF8B),
  ),
];

/// 书脊的颜色（书脊上是浅色字，所以浅色风格取一个深一点的颜色）
Color coverSpineColor(CoverStyle style, String seed) => switch (style) {
  CoverStyle.classic => BookTones.of(seed),
  CoverStyle.weave => _darken(_weaveTones[_variant(seed, 5)], 0.08),
  CoverStyle.kraft => _darken(_kraftTones[_variant(seed, 4)], 0.3),
  CoverStyle.cloth => _clothTones[_variant(seed, 5)],
  CoverStyle.geometric => _geoTones[_variant(seed, 4)].$1,
  CoverStyle.ink => const Color(0xFF26272A),
  CoverStyle.initial => const Color(0xFF55534E),
  CoverStyle.landscape => _landscapeTones[_variant(seed, 3)].$4,
  CoverStyle.pattern => const Color(0xFF2A2A2A),
};

Color _darken(Color c, double t) => Color.lerp(c, Colors.black, t)!;
Color _lighten(Color c, double t) => Color.lerp(c, Colors.white, t)!;

bool _cjk(String s) => s.runes.any(isHan);

/// 竖排时一列显示的字（去掉空白和标点里的书名号）
List<String> _verticalChars(String title, int room) {
  final chars = title.characters
      .where((c) => c.trim().isNotEmpty && c != '《' && c != '》')
      .toList();
  if (chars.length <= room) return chars;
  return [...chars.take(max(1, room - 1)), '︙'];
}

/// 一种风格的封面（没有图片时显示）。[seed] 决定配色和随机的细节，通常是书的 id。
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.style,
    required this.title,
    required this.seed,
    this.author,
    this.format,
  });

  final CoverStyle style;
  final String title;
  final String seed;
  final String? author;
  final String? format;

  @override
  Widget build(BuildContext context) {
    if (style == CoverStyle.classic) {
      return TextCover(title: title, author: author, format: format);
    }
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth.isFinite ? c.maxWidth : 100.0;
        final h = c.maxHeight.isFinite ? c.maxHeight : w / 0.7;
        final tiny = w < 60;
        return Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: CustomPaint(painter: _CoverPainter(style, seed, title)),
            ),
            ..._texts(context, w, h, tiny),
          ],
        );
      },
    );
  }

  List<Widget> _texts(BuildContext context, double w, double h, bool tiny) {
    final serif = context.titleFont;
    final who = tiny ? null : author;
    Widget vertical(
      Color color, {
      required double size,
      required double top,
      required double bottom,
      double? left,
      double? right,
      String? family,
      FontWeight weight = FontWeight.w600,
    }) {
      // 竖排放不下时先取书名的关键部分（去掉"（精校版）"之类），再把字缩小一点（最多到 7 成），最后才截断
      final chars = _verticalChars(spineTitle(title), 99);
      final avail = h - top - bottom;
      size = max(size * 0.7, min(size, avail / (chars.length * 1.12)));
      final room = (avail / (size * 1.12)).floor().clamp(1, 40);
      return Positioned(
        left: left,
        right: right,
        top: top,
        child: Column(
          children: [
            for (final ch in _verticalChars(spineTitle(title), room))
              SizedBox(
                height: size * 1.12,
                child: Text(
                  ch,
                  style: TextStyle(
                    fontFamily: family,
                    fontSize: size,
                    height: 1,
                    fontWeight: weight,
                    color: color,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    Widget small(
      String text,
      Color color, {
      double? left,
      double? right,
      double? top,
      double? bottom,
      TextAlign align = TextAlign.left,
      double scale = 0.06,
      double spacing = 0.4,
      FontWeight weight = FontWeight.w500,
    }) => Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: TextStyle(
          fontSize: (w * scale).clamp(5.5, 12),
          letterSpacing: spacing,
          fontWeight: weight,
          color: color,
        ),
      ),
    );

    final cjk = _cjk(title);
    switch (style) {
      case CoverStyle.classic:
        return const [];
      case CoverStyle.weave:
        const ink = Color(0xFF1D1D1B);
        return [
          if (who != null)
            small(
              who,
              ink,
              left: w * 0.09,
              right: w * 0.09,
              top: h * 0.05,
              weight: FontWeight.w800,
              spacing: 1,
            ),
          Positioned(
            left: w * 0.08,
            right: w * 0.06,
            bottom: h * 0.05,
            child: Text(
              title,
              maxLines: tiny ? 2 : 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: (w * 0.16).clamp(8, 30),
                height: 1.05,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: ink,
              ),
            ),
          ),
        ];
      case CoverStyle.kraft:
        final chars = title.characters.toList();
        final cut = (chars.length / 2).ceil();
        final accent = _variant(seed, 4) == 3
            ? const Color(0xFF8C3B2A)
            : const Color(0xFFE2553A);
        return [
          Positioned(
            left: w * 0.08,
            right: w * 0.08,
            top: h * 0.14,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: chars.take(cut).join(),
                    style: const TextStyle(color: Color(0xFFFFFCF4)),
                  ),
                  TextSpan(
                    text: chars.skip(cut).join(),
                    style: TextStyle(color: accent),
                  ),
                ],
              ),
              maxLines: tiny ? 3 : 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: serif,
                fontSize: (w * 0.17).clamp(8, 32),
                height: 1.15,
                fontWeight: FontWeight.w900,
                shadows: const [
                  Shadow(color: Color(0x22000000), offset: Offset(0.5, 0.8)),
                ],
              ),
            ),
          ),
          if (who != null)
            small(
              who,
              const Color(0xFF5E5544),
              left: w * 0.1,
              right: w * 0.1,
              bottom: h * 0.08,
              align: TextAlign.center,
              weight: FontWeight.w700,
              spacing: 0.8,
            ),
        ];
      case CoverStyle.cloth:
        const white = Color(0xFFF7F2E8);
        final first = title.characters.firstWhere(
          (c) => c.trim().isNotEmpty,
          orElse: () => '·',
        );
        final box = w * 0.2;
        return [
          if (who != null)
            small(
              who,
              white.withValues(alpha: 0.7),
              left: w * 0.15,
              right: w * 0.08,
              top: h * 0.07,
              align: TextAlign.center,
              scale: 0.05,
              spacing: 1.5,
            ),
          if (!tiny)
            Positioned(
              left: (w - box) / 2 + w * 0.035,
              top: h * 0.24,
              width: box,
              height: box,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: white, width: max(0.8, w * 0.008)),
                ),
                child: Center(
                  child: Text(
                    first,
                    style: TextStyle(
                      fontFamily: serif,
                      fontSize: box * 0.5,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: white,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: w * 0.14,
            right: w * 0.07,
            top: h * (tiny ? 0.3 : 0.46),
            child: Text(
              title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: (w * 0.13).clamp(7, 24),
                height: 1.2,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: white,
              ),
            ),
          ),
        ];
      case CoverStyle.geometric:
        const ink = Color(0xFF1E1E1E);
        return [
          if (who != null)
            small(who, ink, left: w * 0.1, right: w * 0.4, top: h * 0.07),
          if (cjk)
            vertical(
              ink,
              size: (w * 0.15).clamp(7, 28),
              top: h * 0.42,
              bottom: h * 0.05,
              right: w * 0.08,
              weight: FontWeight.w800,
            )
          else
            Positioned(
              left: w * 0.1,
              right: w * 0.1,
              bottom: h * 0.07,
              child: Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: (w * 0.13).clamp(7, 24),
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ),
        ];
      case CoverStyle.ink:
        const light = Color(0xFFECE6D8);
        return [
          if (cjk)
            vertical(
              light,
              size: (w * 0.15).clamp(7, 28),
              top: h * 0.14,
              bottom: h * 0.3,
              right: w * 0.12,
              family: serif,
              weight: FontWeight.w500,
            )
          else
            Positioned(
              left: w * 0.1,
              right: w * 0.1,
              top: h * 0.16,
              child: Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: serif,
                  fontSize: (w * 0.12).clamp(7, 24),
                  height: 1.25,
                  color: light,
                ),
              ),
            ),
          if (who != null)
            small(
              who,
              light.withValues(alpha: 0.6),
              left: w * 0.1,
              right: w * 0.1,
              bottom: h * 0.06,
              align: TextAlign.center,
              scale: 0.05,
              spacing: 1.2,
            ),
        ];
      case CoverStyle.initial:
        final accent = _initialAccents[_variant(seed, 4)];
        const ink = Color(0xFF1B1B1B);
        final first = title.characters.firstWhere(
          (c) => c.trim().isNotEmpty,
          orElse: () => '·',
        );
        return [
          // 浮雕的大字：一层白色高光，一层比底色深一点的字
          for (final (dx, color) in [
            (-1.0, const Color(0xB3FFFFFF)),
            (0.0, const Color(0xFFD5D2CB)),
          ])
            Positioned(
              right: -w * 0.12 + dx,
              top: -h * 0.04 + dx,
              child: Text(
                first,
                style: TextStyle(
                  fontFamily: serif,
                  fontSize: w * 1.05,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          Positioned(
            left: w * 0.1,
            right: w * 0.1,
            bottom: h * 0.07,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first,
                      style: TextStyle(
                        fontSize: (w * 0.22).clamp(9, 40),
                        height: 1,
                        fontWeight: FontWeight.w900,
                        color: ink,
                      ),
                    ),
                    SizedBox(width: w * 0.02),
                    Container(
                      width: w * 0.07,
                      height: w * 0.07,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: w * 0.04),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: (w * 0.08).clamp(6, 15),
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                if (who != null)
                  Text(
                    who,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: (w * 0.055).clamp(5.5, 11),
                      color: const Color(0xFF6B6963),
                    ),
                  ),
              ],
            ),
          ),
        ];
      case CoverStyle.landscape:
        const ink = Color(0xFF34464E);
        return [
          if (cjk)
            vertical(
              ink,
              size: (w * 0.14).clamp(7, 26),
              top: h * 0.08,
              bottom: h * 0.45,
              left: w * 0.1,
              family: serif,
            )
          else
            Positioned(
              left: w * 0.1,
              right: w * 0.2,
              top: h * 0.08,
              child: Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: serif,
                  fontSize: (w * 0.12).clamp(7, 22),
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
          // 作者放在沙滩上（顶上留给书名，横排的长书名不会和它撞上）
          if (who != null)
            small(
              who,
              ink.withValues(alpha: 0.75),
              right: w * 0.08,
              left: w * 0.3,
              bottom: h * 0.05,
              align: TextAlign.right,
              scale: 0.05,
            ),
        ];
      case CoverStyle.pattern:
        const ink = Color(0xFF151515);
        return [
          if (who != null)
            small(
              who,
              ink,
              left: w * 0.1,
              right: w * 0.1,
              top: h * 0.06,
              weight: FontWeight.w700,
            ),
          Positioned(
            left: w * 0.1,
            right: w * 0.1,
            bottom: h * 0.06,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: (w * 0.12).clamp(7, 22),
                height: 1.15,
                fontWeight: FontWeight.w900,
                color: ink,
              ),
            ),
          ),
        ];
    }
  }
}

/// 画底色、纹理和图形
class _CoverPainter extends CustomPainter {
  _CoverPainter(this.style, this.seed, this.title);

  final CoverStyle style;
  final String seed;
  final String title;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = Random(BookTones.hashOf('$seed#paint'));
    switch (style) {
      case CoverStyle.classic:
        break;
      case CoverStyle.weave:
        _weave(canvas, size, rnd);
      case CoverStyle.kraft:
        _kraft(canvas, size, rnd);
      case CoverStyle.cloth:
        _cloth(canvas, size, rnd);
      case CoverStyle.geometric:
        _geometric(canvas, size);
      case CoverStyle.ink:
        _ink(canvas, size, rnd);
      case CoverStyle.initial:
        _initial(canvas, size, rnd);
      case CoverStyle.landscape:
        _landscape(canvas, size, rnd);
      case CoverStyle.pattern:
        _pattern(canvas, size, rnd);
    }
  }

  void _fill(Canvas canvas, Size size, Color c) =>
      canvas.drawRect(Offset.zero & size, Paint()..color = c);

  /// 纸面颗粒：深浅两种小点（一次画完，很省）
  void _grain(
    Canvas canvas,
    Size size,
    Random rnd, {
    required double density,
    Color dark = const Color(0x14000000),
    Color light = const Color(0x1FFFFFFF),
    double dot = 0.7,
  }) {
    final n = (size.width * size.height * density).round().clamp(0, 6000);
    List<Offset> pts() => [
      for (var i = 0; i < n; i++)
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
    ];
    final p = Paint()
      ..strokeWidth = dot
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawPoints(ui.PointMode.points, pts(), p..color = dark)
      ..drawPoints(ui.PointMode.points, pts(), p..color = light);
  }

  void _weave(Canvas canvas, Size size, Random rnd) {
    final w = size.width, h = size.height;
    final base = _weaveTones[_variant(seed, 5)];
    _fill(canvas, size, base);
    _grain(canvas, size, rnd, density: 0.03);
    // 编织纹：一格三道线，横竖交替；每道线画一道高光、一道阴影，像压出来的浮雕
    final region = Rect.fromLTRB(w * 0.08, h * 0.13, w * 0.92, h * 0.62);
    const cols = 7;
    final cell = region.width / cols;
    final rows = (region.height / cell).floor();
    final stroke = max(0.6, w * 0.011);
    final hi = Paint()
      ..color = _lighten(base, 0.22).withValues(alpha: 0.9)
      ..strokeWidth = stroke;
    final lo = Paint()
      ..color = _darken(base, 0.22).withValues(alpha: 0.85)
      ..strokeWidth = stroke;
    final mid = Paint()
      ..color = _darken(base, 0.04)
      ..strokeWidth = stroke;
    final d = stroke * 0.7;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final x0 = region.left + c * cell, y0 = region.top + r * cell;
        final horizontal = (r + c).isEven;
        for (var k = 1; k <= 3; k++) {
          final t = k / 4 * cell;
          final (a, b) = horizontal
              ? (
                  Offset(x0 + cell * 0.12, y0 + t),
                  Offset(x0 + cell * 0.88, y0 + t),
                )
              : (
                  Offset(x0 + t, y0 + cell * 0.12),
                  Offset(x0 + t, y0 + cell * 0.88),
                );
          canvas
            ..drawLine(a.translate(d, d), b.translate(d, d), lo)
            ..drawLine(a.translate(-d, -d), b.translate(-d, -d), hi)
            ..drawLine(a, b, mid);
        }
      }
    }
  }

  void _kraft(Canvas canvas, Size size, Random rnd) {
    final w = size.width, h = size.height;
    final base = _kraftTones[_variant(seed, 4)];
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(w, h), [
          _lighten(base, 0.05),
          _darken(base, 0.06),
        ]),
    );
    _grain(
      canvas,
      size,
      rnd,
      density: 0.09,
      dark: const Color(0x1A3A2A10),
      light: const Color(0x24FFFFFF),
    );
    // 纸的纤维：短短的弯线
    final fiber = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5
      ..color = _darken(base, 0.25).withValues(alpha: 0.18);
    for (var i = 0; i < (w * h / 260).clamp(10, 120); i++) {
      final x = rnd.nextDouble() * w, y = rnd.nextDouble() * h;
      final a = rnd.nextDouble() * pi, len = 3 + rnd.nextDouble() * 6;
      final path = Path()
        ..moveTo(x, y)
        ..quadraticBezierTo(
          x + cos(a) * len / 2 + rnd.nextDouble() * 2 - 1,
          y + sin(a) * len / 2 + rnd.nextDouble() * 2 - 1,
          x + cos(a) * len,
          y + sin(a) * len,
        );
      canvas.drawPath(path, fiber);
    }
  }

  void _cloth(Canvas canvas, Size size, Random rnd) {
    final w = size.width, h = size.height;
    final base = _clothTones[_variant(seed, 5)];
    _fill(canvas, size, base);
    // 布纹：细密的经纬线
    final warp = Paint()
      ..color = const Color(0x12000000)
      ..strokeWidth = 0.6;
    final weft = Paint()
      ..color = const Color(0x0DFFFFFF)
      ..strokeWidth = 0.6;
    for (var y = 0.0; y < h; y += 1.6) {
      canvas.drawLine(Offset(0, y), Offset(w, y), warp);
    }
    for (var x = 0.0; x < w; x += 1.6) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), weft);
    }
    _grain(canvas, size, rnd, density: 0.05, dark: const Color(0x10000000));
    // 精装书封面靠书脊的那道压痕
    final gx = w * 0.07;
    canvas
      ..drawLine(
        Offset(gx, 0),
        Offset(gx, h),
        Paint()
          ..color = const Color(0x33000000)
          ..strokeWidth = 1,
      )
      ..drawLine(
        Offset(gx + 1, 0),
        Offset(gx + 1, h),
        Paint()
          ..color = const Color(0x1AFFFFFF)
          ..strokeWidth = 1,
      );
    // 底下一个小圆章
    if (w >= 60) {
      canvas.drawCircle(
        Offset(w * 0.535, h * 0.86),
        w * 0.055,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(0.7, w * 0.007)
          ..color = const Color(0xB3F7F2E8),
      );
    }
  }

  void _geometric(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final (a, b) = _geoTones[_variant(seed, 4)];
    _fill(canvas, size, const Color(0xFFF3F1EC));
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawCircle(Offset(w * 0.98, h * 0.02), w * 0.66, Paint()..color = a)
      ..drawCircle(
        Offset(w * 0.08, h * 0.56),
        w * 0.3,
        Paint()..color = b.withValues(alpha: 0.92),
      )
      // 一道细线
      ..drawLine(
        Offset(w * 0.1, h * 0.36),
        Offset(w * 0.5, h * 0.36),
        Paint()
          ..color = const Color(0x661E1E1E)
          ..strokeWidth = 0.7,
      )
      ..restore();
  }

  void _ink(Canvas canvas, Size size, Random rnd) {
    final w = size.width, h = size.height;
    _fill(canvas, size, const Color(0xFF1B1C1E));
    // 一点暖光
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.38, h * 0.66),
          w * 0.5,
          const [Color(0x55C98B4A), Color(0x00C98B4A)],
        ),
    );
    canvas.drawLine(
      Offset(w * 0.38, h * 0.6),
      Offset(w * 0.38, h * 0.72),
      Paint()
        ..color = const Color(0xCCF0D9A8)
        ..strokeWidth = max(0.8, w * 0.012)
        ..strokeCap = StrokeCap.round,
    );
    _grain(
      canvas,
      size,
      rnd,
      density: 0.08,
      dark: const Color(0x22000000),
      light: const Color(0x0EFFFFFF),
    );
    final rule = Paint()
      ..color = const Color(0x4DECE6D8)
      ..strokeWidth = 0.6;
    for (final y in [h * 0.08, h * 0.085 + 2]) {
      canvas.drawLine(Offset(w * 0.12, y), Offset(w * 0.88, y), rule);
    }
  }

  void _initial(Canvas canvas, Size size, Random rnd) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          const [Color(0xFFEDECE8), Color(0xFFDDDBD5)],
        ),
    );
    _grain(canvas, size, rnd, density: 0.03, dark: const Color(0x0C000000));
  }

  void _landscape(Canvas canvas, Size size, Random rnd) {
    final w = size.width, h = size.height;
    final (sky, horizon, far, near, sea, sand, grass) =
        _landscapeTones[_variant(seed, 3)];
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h * 0.6), [
          sky,
          horizon,
        ]),
    );
    // 远山（带雪顶）
    final peak = Offset(w * (0.55 + rnd.nextDouble() * 0.12), h * 0.4);
    final mountain = Path()
      ..moveTo(w * 0.2, h * 0.6)
      ..quadraticBezierTo(w * 0.4, h * 0.5, peak.dx, peak.dy)
      ..quadraticBezierTo(w * 0.85, h * 0.5, w * 1.1, h * 0.6)
      ..close();
    canvas.drawPath(mountain, Paint()..color = far);
    final snow = Path()
      ..moveTo(peak.dx - w * 0.1, peak.dy + h * 0.045)
      ..lineTo(peak.dx, peak.dy)
      ..lineTo(peak.dx + w * 0.12, peak.dy + h * 0.05)
      ..lineTo(peak.dx + w * 0.04, peak.dy + h * 0.035)
      ..lineTo(peak.dx - w * 0.02, peak.dy + h * 0.06)
      ..close();
    canvas.drawPath(snow, Paint()..color = const Color(0xF2FFFFFF));
    // 近处的山坡
    final hill = Path()
      ..moveTo(-w * 0.1, h * 0.62)
      ..quadraticBezierTo(w * 0.15, h * 0.5, w * 0.45, h * 0.62)
      ..close();
    canvas.drawPath(hill, Paint()..color = near);
    // 海
    canvas.drawRect(
      Rect.fromLTRB(0, h * 0.6, w, h * 0.68),
      Paint()..color = sea,
    );
    // 沙滩和一条小路
    canvas.drawRect(Rect.fromLTRB(0, h * 0.68, w, h), Paint()..color = sand);
    final road = Path()
      ..moveTo(w * 0.05, h)
      ..quadraticBezierTo(w * 0.3, h * 0.8, w * 0.62, h * 0.68)
      ..lineTo(w * 0.72, h * 0.68)
      ..quadraticBezierTo(w * 0.45, h * 0.82, w * 0.38, h)
      ..close();
    canvas.drawPath(road, Paint()..color = _lighten(sand, 0.45));
    // 右边一片草地
    final field = Path()
      ..moveTo(w * 0.7, h * 0.72)
      ..quadraticBezierTo(w * 0.9, h * 0.68, w * 1.05, h * 0.7)
      ..lineTo(w * 1.05, h * 0.86)
      ..quadraticBezierTo(w * 0.8, h * 0.8, w * 0.7, h * 0.72)
      ..close();
    canvas.drawPath(field, Paint()..color = grass);
    // 几只飞鸟
    final bird = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.5, w * 0.006)
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xCCFFFFFF);
    for (var i = 0; i < 4; i++) {
      final c = Offset(
        w * (0.5 + rnd.nextDouble() * 0.4),
        h * (0.12 + rnd.nextDouble() * 0.15),
      );
      final s = w * (0.018 + rnd.nextDouble() * 0.012);
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - s, c.dy - s * 0.4)
          ..quadraticBezierTo(c.dx - s * 0.4, c.dy - s * 0.6, c.dx, c.dy)
          ..quadraticBezierTo(
            c.dx + s * 0.4,
            c.dy - s * 0.6,
            c.dx + s,
            c.dy - s * 0.4,
          ),
        bird,
      );
    }
  }

  void _pattern(Canvas canvas, Size size, Random rnd) {
    final w = size.width, h = size.height;
    final base = _patternTones[_variant(seed, 4)];
    _fill(canvas, size, base);
    // 一片等轴立方体：顶面浅、左面黑、右面斜线；只画中间一个六边形范围里的
    final s = w * 0.085;
    final center = Offset(w * 0.5, h * 0.44);
    final radius = w * 0.38;
    final dx = s * sqrt(3), dy = s * 1.5;
    final top = Paint()..color = const Color(0xFF151515);
    final left = Paint()..color = _darken(base, 0.55);
    final hatch = Paint()
      ..color = const Color(0xFF151515)
      ..strokeWidth = max(0.4, s * 0.08);
    for (var r = -8; r <= 8; r++) {
      for (var c = -8; c <= 8; c++) {
        final p = Offset(
          center.dx + c * dx + (r.isOdd ? dx / 2 : 0),
          center.dy + r * dy,
        );
        if ((p - center).distance > radius) continue;
        final up = p.translate(0, -s);
        final ur = p.translate(dx / 2, -s / 2);
        final dr = p.translate(dx / 2, s / 2);
        final down = p.translate(0, s);
        final dl = p.translate(-dx / 2, s / 2);
        final ul = p.translate(-dx / 2, -s / 2);
        canvas
          ..drawPath(
            Path()..addPolygon([up, ur, p, ul], true),
            Paint()..color = _lighten(base, 0.35),
          )
          ..drawPath(Path()..addPolygon([ul, p, down, dl], true), left);
        // 右面：几道斜线
        for (var k = 1; k <= 3; k++) {
          final t = k / 4;
          canvas.drawLine(
            Offset.lerp(p, ur, t)!,
            Offset.lerp(down, dr, t)!,
            hatch,
          );
        }
        canvas.drawPath(
          Path()..addPolygon([up, ur, p, ul], true),
          top
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(0.4, s * 0.05),
        );
        top.style = PaintingStyle.fill;
      }
    }
    _grain(canvas, size, rnd, density: 0.02, dark: const Color(0x0F000000));
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.style != style || old.seed != seed || old.title != title;
}
