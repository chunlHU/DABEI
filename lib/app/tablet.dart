import 'dart:math';

import 'package:material_ui/material_ui.dart';

// 平板布局：屏幕短边够宽时换成左右两栏（左边侧栏、右边页面），底部导航不显示。
// 只看窗口尺寸，不看是什么设备：手机横屏短边不到 600，不会进平板布局；
// 平板分屏把窗口缩窄了，也会自动回到手机布局。

/// 短边至少这么宽（逻辑像素）算平板：和安卓区分平板资源的 sw600dp 一样
const tabletMinShortestSide = 600.0;

/// 测试用：强制平板（true）或手机（false）布局；null 按窗口尺寸判断。
/// 测试环境默认的窗口是 800×600，短边正好 600：
/// 已有的测试都是按手机布局写的，所以测试里默认设成 false（见 test/flutter_test_config.dart）
@visibleForTesting
bool? debugTabletLayout;

/// 这个窗口尺寸用不用平板布局
bool isTabletSize(Size size) =>
    debugTabletLayout ?? size.shortestSide >= tabletMinShortestSide;

/// 当前用不用平板布局。
/// 页面在平板外框（TabletFrame）里时以外框为准：页面那一栏的 MediaQuery 尺寸换成了这一栏自己的，
/// 竖着拿平板又开着侧栏时可能不到 600 宽，不能拿它判断（不然底部导航又出来了）
bool isTabletLayout(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<TabletScope>()?.tablet ??
    isTabletSize(MediaQuery.sizeOf(context));

/// 平板外框告诉里面的页面：现在是不是平板布局
class TabletScope extends InheritedWidget {
  const TabletScope({super.key, required this.tablet, required super.child});

  final bool tablet;

  @override
  bool updateShouldNotify(TabletScope old) => old.tablet != tablet;
}

/// 平板上一行文字、一张表单最宽多少：再宽读起来费眼，设置、统计等页面在右栏里居中
const tabletReadableWidth = 720.0;

/// 平板上把内容限制在 [maxWidth] 宽、居中；手机上原样返回
class TabletWidth extends StatelessWidget {
  const TabletWidth({
    super.key,
    required this.child,
    this.maxWidth = tabletReadableWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!isTabletLayout(context)) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// 网格每排放几个：每个大约 [tile] 宽，至少 [min] 个。
/// 平板上卡片大小和手机上差不多，排数多一些，而不是把每张卡片放大
int gridColumns(
  double width, {
  required double tile,
  double gap = 8,
  int min = 3,
}) => max(min, ((width + gap) / (tile + gap)).floor());

/// 列表的内边距：平板上左右多留白，内容最宽 [maxWidth]、居中（手机上原样返回 [base]）。
/// 用内边距而不是把列表整个缩窄：两边留白的地方也能上下滑
EdgeInsets tabletListPadding(
  BuildContext context,
  EdgeInsets base, {
  double maxWidth = tabletReadableWidth,
}) {
  if (!isTabletLayout(context)) return base;
  final extra = (MediaQuery.sizeOf(context).width - maxWidth) / 2;
  if (extra <= 0) return base;
  return base.copyWith(left: base.left + extra, right: base.right + extra);
}

/// 一栏里的页面：MediaQuery 的尺寸换成这一栏自己的
/// （页面按 MediaQuery 算留白、网格每排几个，放在分栏里时要按这一栏算）
class ColumnSize extends StatelessWidget {
  const ColumnSize({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => MediaQuery(
      data: MediaQuery.of(context).copyWith(size: c.biggest),
      child: child,
    ),
  );
}
