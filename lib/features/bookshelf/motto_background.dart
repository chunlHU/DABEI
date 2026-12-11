import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import 'widgets/book_cover.dart' show fadeInFrame;

/// 书架语录的背景：内置的四张插画（默认油画女孩），或者自己选的图片。
/// 不显示语录时图片原样铺满；显示语录时淡淡地铺在底下（不透明度可调），不抢字。
enum MottoBackground { girl, boardwalk, windmill, cottage, photo }

extension MottoBackgroundX on MottoBackground {
  String get label => switch (this) {
    MottoBackground.girl => S.mottoBgGirl,
    MottoBackground.boardwalk => S.mottoBgBoardwalk,
    MottoBackground.windmill => S.mottoBgWindmill,
    MottoBackground.cottage => S.mottoBgCottage,
    MottoBackground.photo => S.mottoBgPhoto,
  };

  /// 内置插画的图片（`assets/motto/`，来自 Pixabay，见 THIRD_PARTY_NOTICES.md）；我的图片为 null
  String? get asset =>
      this == MottoBackground.photo ? null : 'assets/motto/$name.jpg';

  /// 铺满一块横长的卡片时裁哪里：留住画面的主体（人物、房子、风车）
  Alignment get focus => switch (this) {
    MottoBackground.girl => const Alignment(0, 0.35),
    MottoBackground.boardwalk => const Alignment(0.2, 0.2),
    MottoBackground.windmill => const Alignment(-0.3, -0.1),
    MottoBackground.cottage => const Alignment(0, 0.55),
    MottoBackground.photo => Alignment.center,
  };

  /// 选背景时的排列：四张插画，最后是自己的图片
  static List<MottoBackground> get choices => MottoBackground.values;

  /// 以前的远山、素色、几款双色（0.9.10 及以前）都去掉了：换成油画女孩
  static MottoBackground of(String? name) =>
      MottoBackground.values.where((b) => b.name == name).firstOrNull ??
      MottoBackground.girl;
}

/// 图片淡淡铺在底下时默认的不透明度（看得出是什么，但不抢字）；书架语录里可以调
const mottoPhotoOpacity = 0.32;

/// 语录文字的颜色：跟着主题
Color mottoInk(BuildContext context, MottoBackground b) => context.palette.ink;

/// 铺满的背景层
class MottoBackdrop extends ConsumerWidget {
  const MottoBackdrop({
    super.key,
    required this.background,
    this.photos = const [],
    this.clear = false,
    this.opacity = mottoPhotoOpacity,
    this.interval,
    this.cacheWidth,
  });

  final MottoBackground background;

  /// 自选图片（App 私有目录里的相对路径）；几张时每 [interval] 秒换一张（null 只显示第一张）
  final List<String> photos;
  final int? interval;

  /// 图片原样显示（不显示语录、只放照片时）；否则按 [opacity] 淡淡地铺在底下，不抢字
  final bool clear;
  final double opacity;

  /// 解码成多宽（选背景的小方块用小图）；null 按 [clear] 定
  final int? cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paths = ref.watch(appPathsProvider);
    final width = cacheWidth ?? (clear ? 900 : 600);
    final images = <ImageProvider<Object>>[
      if (background.asset case final a?)
        ResizeImage(AssetImage(a), width: width, policy: ResizeImagePolicy.fit)
      else
        for (final rel in photos)
          if (File(paths.abs(rel)) case final f when f.existsSync())
            ResizeImage(FileImage(f), width: width),
    ];
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: context.palette.surface),
          if (images.isNotEmpty)
            _Slides(
              images: images,
              focus: background.focus,
              interval: interval,
              clear: clear,
              opacity: opacity,
            ),
        ],
      ),
    );
  }
}

/// 背景图：一张时就铺着；几张时按间隔淡入淡出地轮流换
class _Slides extends StatefulWidget {
  const _Slides({
    required this.images,
    required this.focus,
    required this.interval,
    required this.clear,
    required this.opacity,
  });

  final List<ImageProvider<Object>> images;
  final Alignment focus;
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
        old.images.length != widget.images.length) {
      _restart();
    }
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (_index >= widget.images.length) _index = 0;
    final s = widget.interval;
    if (s == null || widget.images.length < 2) return;
    _timer = Timer.periodic(Duration(seconds: s), (_) {
      if (!mounted) return;
      // 书架不在眼前（切到了别的页）时不换，回来时接着换
      if (!_active) return;
      setState(() => _index = (_index + 1) % widget.images.length);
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
    final provider = widget.images[_index % widget.images.length];
    final dark = Theme.of(context).brightness == Brightness.dark;
    final Widget image = Image(
      image: provider,
      key: ValueKey(provider),
      fit: BoxFit.cover,
      alignment: widget.focus,
      width: double.infinity,
      height: double.infinity,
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
              key: ValueKey(provider),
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
