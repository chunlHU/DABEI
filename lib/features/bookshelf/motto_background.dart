import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import '../notes/card_styles.dart' show CardPalette, cardPalettes;
import 'widgets/book_cover.dart' show fadeInFrame;

/// 书架语录的背景：远山（默认）、素色、几款双色（和笔记卡片同一套配色），或者自己选的图片（淡淡地铺在底下）。
/// 都是代码画的（不用图片文件）。双色的名字和笔记卡片的配色编号一样（见 [cardPalettes]）。
enum MottoBackground {
  plain,
  mountain,
  photo,
  maple,
  burgundy,
  straw,
  forest,
  mist,
  ink,
  cocoa,
  berry,
}

extension MottoBackgroundX on MottoBackground {
  String get label => switch (this) {
    MottoBackground.plain => S.mottoBgPlain,
    MottoBackground.mountain => S.mottoBgMountain,
    MottoBackground.photo => S.mottoBgPhoto,
    _ => palette!.label,
  };

  /// 双色背景的配色；素色、远山、图片为 null
  CardPalette? get palette =>
      cardPalettes.where((c) => c.id == name).firstOrNull;

  /// 选背景时的排列：远山、素色、几款双色，最后是自己的图片
  static List<MottoBackground> get choices => [
    MottoBackground.mountain,
    MottoBackground.plain,
    for (final b in MottoBackground.values)
      if (b.palette != null) b,
    MottoBackground.photo,
  ];

  /// 以前的宣纸、亚麻、稿纸、青海波已经去掉了：换成远山
  static MottoBackground of(String? name) =>
      MottoBackground.values.where((b) => b.name == name).firstOrNull ??
      MottoBackground.mountain;
}

/// 自选图片铺在底下时默认的不透明度（看得出是什么，但不抢字）；书架语录里可以调
const mottoPhotoOpacity = 0.32;

/// 素色、远山的底色和山的颜色
({Color base, Color line}) _tones(MottoBackground b) =>
    b == MottoBackground.mountain
    ? (base: const Color(0xFFC3CCC2), line: const Color(0xFF5F7569))
    : (base: const Color(0xFFC9A863), line: const Color(0xFF8A7448));

/// 背景的底色（叠在卡片底色上）
Color mottoBaseColor(BuildContext context, MottoBackground b) {
  final p = context.palette;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return Color.alphaBlend(
    _tones(b).base.withValues(alpha: dark ? 0.10 : 0.22),
    p.surface,
  );
}

/// 语录文字的颜色：双色背景用配色的深色（夜晚用浅色），其他跟着主题
Color mottoInk(BuildContext context, MottoBackground b) {
  final c = b.palette;
  if (c == null) return context.palette.ink;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return dark ? c.light.withValues(alpha: 0.92) : c.ink;
}

/// 铺满的背景层
class MottoBackdrop extends ConsumerWidget {
  const MottoBackdrop({
    super.key,
    required this.background,
    this.photos = const [],
    this.clear = false,
    this.opacity = mottoPhotoOpacity,
    this.interval,
  });

  final MottoBackground background;

  /// 自选图片（App 私有目录里的相对路径）；几张时每 [interval] 秒换一张（null 只显示第一张）
  final List<String> photos;
  final int? interval;

  /// 图片原样显示（不显示语录、只放照片时）；否则按 [opacity] 淡淡地铺在底下，不抢字
  final bool clear;
  final double opacity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = mottoBaseColor(context, background);
    final paths = ref.watch(appPathsProvider);
    final files = background == MottoBackground.photo
        ? [
            for (final rel in photos)
              if (File(paths.abs(rel)) case final f when f.existsSync()) f,
          ]
        : const <File>[];
    if (background.palette case final c?) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: MottoDuoPainter(c, dark: dark),
          child: const SizedBox.expand(),
        ),
      );
    }
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: base),
          if (files.isNotEmpty)
            _Slides(
              files: files,
              interval: interval,
              clear: clear,
              opacity: opacity,
            )
          else if (background == MottoBackground.mountain)
            CustomPaint(
              painter: MottoMountainPainter(
                _tones(background).line.withValues(alpha: dark ? 0.22 : 0.16),
              ),
            ),
        ],
      ),
    );
  }
}

/// 自己的照片：一张时就铺着；几张时按间隔淡入淡出地轮流换
class _Slides extends StatefulWidget {
  const _Slides({
    required this.files,
    required this.interval,
    required this.clear,
    required this.opacity,
  });

  final List<File> files;
  final int? interval;
  final bool clear;
  final double opacity;

  @override
  State<_Slides> createState() => _SlidesState();
}

class _SlidesState extends State<_Slides> {
  var _index = 0;
  Timer? _timer;

  /// 在前台（build 时从 TickerMode 读）
  var _active = true;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(_Slides old) {
    super.didUpdateWidget(old);
    if (old.interval != widget.interval ||
        old.files.length != widget.files.length) {
      _restart();
    }
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (_index >= widget.files.length) _index = 0;
    final s = widget.interval;
    if (s == null || widget.files.length < 2) return;
    _timer = Timer.periodic(Duration(seconds: s), (_) {
      if (!mounted) return;
      // 书架不在眼前（切到了别的页）时不换，回来时接着换
      if (!_active) return;
      setState(() => _index = (_index + 1) % widget.files.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _active = TickerMode.valuesOf(context).enabled;
    final file = widget.files[_index % widget.files.length];
    final dark = Theme.of(context).brightness == Brightness.dark;
    final Widget image = Image.file(
      file,
      key: ValueKey(file.path),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: widget.clear ? 900 : 600,
      frameBuilder: fadeInFrame,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 800),
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: widget.clear
          ? image
          : Opacity(
              key: ValueKey(file.path),
              // 夜晚底色深，同样的不透明度看着更亮：压一点
              opacity: dark ? widget.opacity * 0.8 : widget.opacity,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 1.2, sigmaY: 1.2),
                child: image,
              ),
            ),
    );
  }
}

/// 远山：下半截几层淡淡的山影，越远越淡，右上角一轮淡淡的月亮
class MottoMountainPainter extends CustomPainter {
  const MottoMountainPainter(this.line);

  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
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
      canvas.drawPath(
        path,
        Paint()..color = line.withValues(alpha: line.a * l.alpha * 1.4),
      );
    }
    canvas.drawCircle(
      Offset(w * 0.8, h * 0.22),
      h * 0.08,
      Paint()..color = line.withValues(alpha: line.a * 0.5),
    );
  }

  @override
  bool shouldRepaint(MottoMountainPainter old) => old.line != line;
}

/// 双色（参考双色色卡）：上面浅色，下面一道缓缓起伏的深色；交界处右边立着一枚圆牌（带投影，看着是凸起来的），
/// 左上方斜斜地透进一点光。夜晚整体压暗，深浅反过来用（字用浅色）。
class MottoDuoPainter extends CustomPainter {
  const MottoDuoPainter(this.palette, {required this.dark});

  final CardPalette palette;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.clipRect(Offset.zero & size);
    final light = palette.light, deep = palette.deep;
    final base = dark ? Color.lerp(deep, Colors.black, 0.5)! : light;
    final band = dark ? Color.lerp(deep, Colors.black, 0.2)! : deep;
    final coin = dark
        ? Color.lerp(light, Colors.black, 0.55)!
        : Color.lerp(light, Colors.white, 0.25)!;
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    // 下面的深色：左边低、右边高一点的缓坡
    final y0 = h * 0.74, y1 = h * 0.62;
    final bandPath = Path()
      ..moveTo(0, y0)
      ..cubicTo(w * 0.35, y0 + h * 0.02, w * 0.6, y1 - h * 0.02, w, y1)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(bandPath, Paint()..color = band);
    // 交界处的圆牌：先画投影，再画牌子，左上一道亮边
    final r = h * 0.27;
    final c = Offset(w * 0.78, y1 + r * 0.15);
    canvas.drawShadow(
      Path()..addOval(Rect.fromCircle(center: c, radius: r)),
      Colors.black,
      6,
      false,
    );
    canvas.drawCircle(c, r, Paint()..color = coin);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r - 1),
      pi * 0.95,
      pi * 0.7,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: dark ? 0.12 : 0.6),
    );
    // 斜着透进来的光
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.04 : 0.18),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(MottoDuoPainter old) =>
      old.palette.id != palette.id || old.dark != dark;
}
