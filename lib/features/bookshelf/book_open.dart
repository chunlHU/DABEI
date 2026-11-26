import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/reader_settings.dart';

/// 从书架打开书时，书在屏幕上的位置和样子（翻书动画从这里开始）。
class BookOrigin {
  const BookOrigin({required this.rect, required this.cover});

  /// 书在屏幕上的位置（全局坐标）
  final Rect rect;

  /// 封面（书脊视图里点的是书脊，动画里转成封面）
  final Widget cover;

  /// 从 [context] 所在的组件取位置
  static BookOrigin? of(BuildContext context, Widget cover) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return BookOrigin(
      rect: box.localToGlobal(Offset.zero) & box.size,
      cover: cover,
    );
  }
}

/// 阅读页的路由页面：从书架带着 [BookOrigin] 打开时用翻书动画，其他地方（笔记、导入后自动打开）用默认的。
Page<void> readerRoutePage(GoRouterState state, Widget child) {
  final origin = state.extra;
  if (origin is! BookOrigin) {
    return MaterialPage<void>(key: state.pageKey, child: child);
  }
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 680),
    reverseTransitionDuration: const Duration(milliseconds: 520),
    transitionsBuilder: (context, animation, secondary, child) =>
        BookOpenTransition(animation: animation, origin: origin, child: child),
  );
}

/// 翻书动画：书从书架上的位置放大到整个屏幕，同时封面以左边为轴向外翻开，露出书页（阅读页）；
/// 返回时反过来，书合上、落回原处。
class BookOpenTransition extends ConsumerWidget {
  const BookOpenTransition({
    super.key,
    required this.animation,
    required this.origin,
    required this.child,
  });

  final Animation<double> animation;
  final BookOrigin origin;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 书页底色用阅读设置里的主题，深色主题不会闪一下白
    final s = ref.watch(readerSettingsProvider).value ?? const ReaderSettings();
    final paper = s.effectiveTheme(Theme.of(context).brightness).background;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        if (t >= 1) return child!;
        final size = MediaQuery.sizeOf(context);
        // 三段：放大（全程）、翻开封面（中段）、书页内容浮现（后段）
        final grow = Curves.easeInOutCubic.transform(t);
        final open = Curves.easeInOutSine.transform(
          ((t - 0.18) / 0.72).clamp(0.0, 1.0),
        );
        final reveal = Curves.easeOut.transform(
          ((t - 0.5) / 0.5).clamp(0.0, 1.0),
        );
        final rect = Rect.lerp(origin.rect, Offset.zero & size, grow)!;
        final radius = Radius.circular(3 * (1 - grow));
        // 封面转过 90° 后就看不见了
        final angle = open * math.pi / 2;
        final shade = (open * 0.35).clamp(0.0, 0.35);
        return Stack(
          children: [
            // 书页：跟着书一起放大，里面是阅读页
            Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.all(radius),
                child: ColoredBox(
                  color: paper,
                  child: Opacity(
                    opacity: reveal,
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: size.width,
                      maxWidth: size.width,
                      minHeight: size.height,
                      maxHeight: size.height,
                      // 阅读页不缩放，像透过一扇越开越大的窗看到它
                      child: Transform.translate(
                        offset: -rect.topLeft,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // 封面：以左边为轴翻开（带透视），越翻越暗
            if (angle < math.pi / 2 - 0.01)
              Positioned.fromRect(
                rect: rect,
                child: Transform(
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0011)
                    ..rotateY(-angle),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      origin.cover,
                      IgnorePointer(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: shade),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
