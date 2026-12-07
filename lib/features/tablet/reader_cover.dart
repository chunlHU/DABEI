import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../reader/reader_route.dart';

// 平板上阅读页全屏：盖住侧栏，铺满整个宽度（开着 AI 对话框时让出对话框）。
// 页面导航会把页面裁在它这一栏里，阅读页没法画到侧栏上去，所以反过来：阅读页在屏幕上
// （滑进滑出当中或铺满）时，页面这一栏从屏幕最左边开始、盖在侧栏上面；阅读页底下的页面往右让出侧栏的宽度
// （[BeneathReader]），位置、大小都和平时一样。这样：
// - 阅读页从头到尾按同样的宽度排版，滑进来、滑出去都盖着侧栏，退出当中不会被挤窄重排；
// - 底下的书架等页面一直是平时的样子，不跳、不重排。
// 侧栏、AI 对话框什么时候挪跟着阅读页的动画走（[readerCoverProvider]）。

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

/// 外框告诉页面这一栏里的页面：阅读页在屏幕上时各自往右让多少
class PaneInsets extends InheritedWidget {
  const PaneInsets({
    super.key,
    required this.beneath,
    required this.reader,
    required super.child,
  });

  /// 阅读页底下的页面（侧栏、中间的对话框原来占着的宽度）
  final double beneath;

  /// 阅读页自己（滑动当中让出中间的对话框；铺满时为 0）
  final double reader;

  static PaneInsets? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneInsets>();

  @override
  bool updateShouldNotify(PaneInsets old) =>
      beneath != old.beneath || reader != old.reader;
}

/// 往左边让出 [width]，页面量到的窗口尺寸也换成剩下的大小。
/// 不管让不让都是同样的结构：开始、停止让的那一下页面不重建
class _Inset extends StatelessWidget {
  const _Inset({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: width),
    child: LayoutBuilder(
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: c.biggest),
        child: child,
      ),
    ),
  );
}

/// 包在阅读页以外的页面外面（router.dart）：阅读页在屏幕上时让出侧栏的位置，看起来和平时一样
class BeneathReader extends StatelessWidget {
  const BeneathReader({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _Inset(width: PaneInsets._of(context)?.beneath ?? 0, child: child);
}

/// 包在阅读页外面：记下阅读页的动画走到哪了（[readerCoverProvider]），
/// 滑动当中让出中间的对话框（[PaneInsets.reader]）。手机上什么都不改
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
  Widget build(BuildContext context) =>
      _Inset(width: PaneInsets._of(context)?.reader ?? 0, child: widget.child);
}
