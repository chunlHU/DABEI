import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../reader/reader_route.dart';

// 平板上阅读页全屏：侧栏让开，阅读页铺满整个宽度。
// 侧栏什么时候让开要跟着阅读页的动画走：一打开就让开，底下的书架会在阅读页滑进来时跳一下；
// 侧栏一回来阅读页就窄了，正在滑出去的阅读页会重新排版（先闪一下别的内容）。
// 所以侧栏等阅读页完全铺满了才让开、阅读页一开始退出就回来（书架马上是退出后的样子）；
// 滑动当中阅读页还按整个宽度排，左边多出来的一条藏在侧栏底下（[TabletReaderBox]），书页的宽度从头到尾不变。
// （藏在底下而不是盖住侧栏：页面导航会把页面裁在它这一栏里）

/// 阅读页现在的样子
enum ReaderCover {
  /// 没有阅读页
  none,

  /// 正在滑进来或滑出去
  moving,

  /// 铺满了
  open,
}

class ReaderCoverController extends Notifier<ReaderCover> {
  @override
  ReaderCover build() => ReaderCover.none;

  void set(ReaderCover c) {
    if (ref.mounted && state != c) state = c;
  }
}

final readerCoverProvider =
    NotifierProvider<ReaderCoverController, ReaderCover>(
      ReaderCoverController.new,
    );

/// 外框告诉阅读页：侧栏还占着位置时，阅读页要往左多铺多宽（藏在侧栏底下）
class ReaderGap extends InheritedWidget {
  const ReaderGap({super.key, required this.width, required super.child});

  final double width;

  @override
  bool updateShouldNotify(ReaderGap old) => width != old.width;
}

/// 包在阅读页外面：记下阅读页的动画走到哪了（[readerCoverProvider]），
/// 侧栏还占着位置时往左多铺出 [ReaderGap] 那么宽（右边对齐）。手机上什么都不改
class TabletReaderBox extends ConsumerStatefulWidget {
  const TabletReaderBox({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<TabletReaderBox> createState() => _TabletReaderBoxState();
}

class _TabletReaderBoxState extends ConsumerState<TabletReaderBox> {
  // dispose 里不能再用 ref：先拿着
  late final _cover = ref.read(readerCoverProvider.notifier);
  Animation<double>? _anim;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = ReaderRouteAnimation.of(context);
    if (a == _anim) return;
    _anim?.removeStatusListener(_status);
    _anim = a;
    a?.addStatusListener(_status);
    // 正在构建，不能马上改 provider
    final st = a?.status ?? AnimationStatus.completed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _anim == a) _status(a?.status ?? st);
    });
  }

  void _status(AnimationStatus st) => _cover.set(switch (st) {
    AnimationStatus.completed => ReaderCover.open,
    AnimationStatus.dismissed => ReaderCover.none,
    _ => ReaderCover.moving,
  });

  @override
  void dispose() {
    _anim?.removeStatusListener(_status);
    // 树还锁着：等一下再改
    final cover = _cover;
    scheduleMicrotask(() => cover.set(ReaderCover.none));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gap =
        context.dependOnInheritedWidgetOfExactType<ReaderGap>()?.width ?? 0;
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth + gap, c.maxHeight);
        // 不管有没有多铺都是同样的结构：侧栏让开的那一下阅读页不重建
        return OverflowBox(
          alignment: Alignment.centerRight,
          minWidth: size.width,
          maxWidth: size.width,
          minHeight: size.height,
          maxHeight: size.height,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(size: size),
            child: widget.child,
          ),
        );
      },
    );
  }
}
