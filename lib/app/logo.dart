import 'package:material_ui/material_ui.dart';

/// 大备读书的标志：三张错落叠放的卡片（书和读书笔记），最前面一张夹着书签。
///
/// 设计稿单位：每张卡 340 × 450、圆角 28，后一张比前一张往左下错开 80、115；
/// 整个标志 500 × 680。应用图标、启动页、官网图标都由 `tools/gen_app_icon_test.dart`
/// 用这里的画法生成，App 里也用它，保证处处一致。
class LogoPainter extends CustomPainter {
  const LogoPainter({
    this.colors = LogoColors.light,
    this.background,
    this.scale = 0.62,
  });

  final LogoColors colors;

  /// 底色（为 null 时透明）
  final Color? background;

  /// 标志的高度占方格短边的比例
  final double scale;

  static const _cardW = 340.0;
  static const _cardH = 450.0;
  static const _radius = 28.0;
  static const _dx = 80.0;
  static const _dy = 115.0;

  /// 整个标志的宽和高（设计稿单位）
  static const markWidth = _cardW + 2 * _dx;
  static const markHeight = _cardH + 2 * _dy;

  @override
  void paint(Canvas c, Size size) {
    if (background != null) {
      c.drawRect(Offset.zero & size, Paint()..color = background!);
    }
    final k = size.shortestSide * scale / markHeight;
    c
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(k)
      ..translate(-markWidth / 2, -markHeight / 2);
    paintMark(c, colors);
    c.restore();
  }

  /// 在设计稿坐标里画标志（左上角是原点）。
  ///
  /// 后画的卡片直接替换下面的像素（不叠加透明度），书签是挖空还是上色由 [LogoColors.ribbon] 决定，
  /// 这样单色主题图标（只看透明度）也能分出三层。
  static void paintMark(Canvas c, LogoColors colors) {
    c.saveLayer(const Rect.fromLTWH(0, 0, markWidth, markHeight), Paint());
    void card(double left, double top, Color color) => c.drawRRect(
      RRect.fromLTRBR(
        left,
        top,
        left + _cardW,
        top + _cardH,
        const Radius.circular(_radius),
      ),
      Paint()
        ..color = color
        ..blendMode = BlendMode.src,
    );
    card(0, 2 * _dy, colors.back);
    card(_dx, _dy, colors.middle);
    card(2 * _dx, 0, colors.front);
    // 书签：在最前面那张卡的右上角，下端剪成燕尾
    const left = 2 * _dx + 274;
    const right = 2 * _dx + 320;
    final ribbon = Path()
      ..moveTo(left, 4)
      ..lineTo(right, 4)
      ..lineTo(right, 154)
      ..lineTo((left + right) / 2, 131)
      ..lineTo(left, 154)
      ..close();
    c
      ..drawPath(
        ribbon,
        Paint()
          ..color = colors.ribbon
          ..blendMode = BlendMode.src,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(LogoPainter old) =>
      old.colors != colors ||
      old.background != background ||
      old.scale != scale;
}

/// 标志的一套颜色：后、中、前三张卡和书签。
@immutable
class LogoColors {
  const LogoColors({
    required this.back,
    required this.middle,
    required this.front,
    required this.ribbon,
  });

  final Color back;
  final Color middle;
  final Color front;
  final Color ribbon;

  /// 浅色底（米白纸色）上
  static const light = LogoColors(
    back: Color(0xFFC6D2BC),
    middle: Color(0xFF3F6D55),
    front: Color(0xFF1E3A2F),
    ribbon: Color(0xFFD5DECC),
  );

  /// 深色底上：明暗反过来，最前面一张最亮
  static const dark = LogoColors(
    back: Color(0xFF33473C),
    middle: Color(0xFF5F8A70),
    front: Color(0xFFC6D2BC),
    ribbon: Color(0xFF3F6D55),
  );

  /// 安卓 13 主题图标：系统只看透明度再按壁纸上色，三层用不同的透明度，书签挖空
  static const mono = LogoColors(
    back: Color(0x66FFFFFF),
    middle: Color(0xB3FFFFFF),
    front: Color(0xFFFFFFFF),
    ribbon: Color(0x00000000),
  );

  @override
  bool operator ==(Object other) =>
      other is LogoColors &&
      other.back == back &&
      other.middle == middle &&
      other.front == front &&
      other.ribbon == ribbon;

  @override
  int get hashCode => Object.hash(back, middle, front, ribbon);
}

/// App 里用的标志：米白圆角方块 + 标志（和应用图标一样），或者只有标志（跟着浅色 / 深色）。
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 40, this.plain = false});

  final double size;

  /// 不要底色方块，只画标志
  final bool plain;

  @override
  Widget build(BuildContext context) {
    if (plain) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return CustomPaint(
        size: Size.square(size),
        painter: LogoPainter(
          colors: dark ? LogoColors.dark : LogoColors.light,
          scale: 0.92,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.24),
      child: CustomPaint(
        size: Size.square(size),
        painter: const LogoPainter(background: BrandColors.paper),
      ),
    );
  }
}

/// 品牌色（应用图标、启动页、官网）。
abstract final class BrandColors {
  /// 米白纸色（图标底色、启动页底色）
  static const paper = Color(0xFFF6F1E5);

  /// 深墨绿（官网主色，和标志最前面那张卡一样）
  static const ink = Color(0xFF1E3A2F);

  /// 深色模式启动页底色
  static const night = Color(0xFF161A17);
}
