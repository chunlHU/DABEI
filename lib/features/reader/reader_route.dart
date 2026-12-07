import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../tablet/reader_cover.dart';

/// 阅读页的路由页面：从右边滑进来、退出时滑回右边，底下的页面不动。
/// 不用翻书那样的放大加翻转（整屏的变换容易掉帧），也不用系统默认的切换（安卓上是缩放淡入），
/// 和左右翻页的阅读页更搭。
///
/// 滑动当中阅读页只画一张纸：排版、切换沉浸式全屏都等滑完了再做（[afterReaderEntered]），
/// 放在滑动当中会卡一下。
Page<void> readerRoutePage(LocalKey key, Widget child) =>
    CustomTransitionPage<void>(
      key: key,
      // 平板上滑进滑出时侧栏还在，书页的宽度从头到尾不变（见 TabletReaderBox）
      child: TabletReaderBox(child: child),
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      transitionsBuilder: (context, animation, secondary, child) =>
          ReaderRouteAnimation(
            animation: animation,
            child: SlideTransition(
              position: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              ).drive(Tween(begin: const Offset(1, 0), end: Offset.zero)),
              child: child,
            ),
          ),
    );

/// 阅读页这一页的进出动画（0 = 在屏幕外，1 = 铺满）
class ReaderRouteAnimation extends InheritedWidget {
  const ReaderRouteAnimation({
    super.key,
    required this.animation,
    required super.child,
  });

  final Animation<double> animation;

  /// 不登记依赖：页面里只在开头看一眼，路由的其他变化不用让阅读页重建
  static Animation<double>? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ReaderRouteAnimation>()?.animation;

  @override
  bool updateShouldNotify(ReaderRouteAnimation old) =>
      animation != old.animation;
}

/// 阅读页滑进来以后调用 [then]（不是滑进来的，比如测试里直接放的，下一帧就调用）。没滑完就退出了不调用。
///
/// 新页面的第一帧是在屏幕外先搭一遍（给 Hero 量位置用），那时动画看起来已经"走完了"，
/// 下一帧才真正开始滑：所以看到"走完了"也等一帧再确认
void afterReaderEntered(BuildContext context, VoidCallback then) {
  final anim = ReaderRouteAnimation.of(context);
  if (anim == null) {
    then();
    return;
  }
  void check(AnimationStatus st) {
    if (st == AnimationStatus.forward) return;
    anim.removeStatusListener(check);
    if (st == AnimationStatus.completed && context.mounted) then();
  }

  if (anim.status != AnimationStatus.completed) {
    anim.addStatusListener(check);
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    if (anim.status == AnimationStatus.completed) {
      then();
    } else {
      anim.addStatusListener(check);
    }
  });
}
