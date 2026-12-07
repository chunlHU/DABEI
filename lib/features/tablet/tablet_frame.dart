import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../ai/ai_dock.dart';
import 'tablet_prefs.dart';
import 'tablet_sidebar.dart';

/// 页面这一栏至少留多宽（比大一点的手机宽一些）
const minPaneWidth = 420.0;

/// 平板布局的外框（包在 App 的页面导航外面，见 `MaterialApp.builder`）：
/// 左边侧栏，右边是原来的页面；AI 对话框停靠在两栏中间或最右边。
/// 阅读页全屏：不显示侧栏，AI 对话框浮在书页上（不挤窄书页，免得重新排版）。
/// 手机上什么都不加，原样显示页面。
class TabletFrame extends ConsumerStatefulWidget {
  const TabletFrame({super.key, required this.child});

  /// App 的页面导航
  final Widget child;

  @override
  ConsumerState<TabletFrame> createState() => _TabletFrameState();
}

class _TabletFrameState extends ConsumerState<TabletFrame> {
  /// 手机 ⇄ 平板布局切换时（平板分屏、转屏）页面导航换了位置：用同一个 key 搬过去，
  /// 打开着的页面、滚动位置都不丢
  final _pagesKey = GlobalKey();

  /// AI 对话框也一样：从侧边搬到浮在书页上时，输入了一半的字、滚动位置都还在
  final _dockKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final tablet = isTabletSize(MediaQuery.sizeOf(context));
    final pages = TabletScope(
      tablet: tablet,
      child: KeyedSubtree(key: _pagesKey, child: widget.child),
    );
    if (!tablet) return pages;
    final router = ref.watch(routerProvider);
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) => _layout(pages, currentLocation(router)),
    );
  }

  /// 侧栏顶上的收起 / 展开。侧栏是给 AI 对话框让地方才收起来的（[open] 和设置不一样）：
  /// 要展开就先关掉对话框
  void _toggleSidebar(bool open) {
    final prefs = ref.read(tabletPrefsProvider);
    if (!open && prefs.sidebarOpen) {
      ref.read(aiDockProvider.notifier).close();
    } else {
      unawaited(
        ref
            .read(tabletPrefsProvider.notifier)
            .setSidebarOpen(!prefs.sidebarOpen),
      );
    }
  }

  Widget _layout(Widget pages, String location) {
    final prefs = ref.watch(tabletPrefsProvider);
    final docked = ref.watch(aiDockProvider) != null;
    final reading = location.startsWith('/reader/');
    final size = MediaQuery.sizeOf(context);
    final dockW = aiDockWidth(size.width);
    // 竖着拿平板时同时开着侧栏和 AI 对话框，页面会挤得比手机还窄：这时侧栏先收成一窄条
    final open =
        prefs.sidebarOpen &&
        (!docked ||
            reading ||
            size.width - sidebarWidth - dockW >= minPaneWidth);
    final sideW = reading ? 0.0 : (open ? sidebarWidth : sidebarRailWidth);
    final middle = prefs.aiDock == AiDockSide.middle;
    // 几栏一直按同样的顺序放着（宽度为 0 时不显示），页面导航那一栏的位置不变，不会被重建
    final dockMiddleW = docked && !reading && middle ? dockW : 0.0;
    final dockRightW = docked && !reading && !middle ? dockW : 0.0;
    return ColoredBox(
      color: context.palette.paper,
      child: Stack(
        children: [
          Positioned.fill(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: sideW,
                  child: sideW == 0
                      ? null
                      // 侧栏在页面导航外面：自己带一层 Overlay，按键的提示文字（Tooltip）才有地方显示
                      : Overlay.wrap(
                          child: TabletSidebar(
                            location: location,
                            open: open,
                            onToggle: () => _toggleSidebar(open),
                          ),
                        ),
                ),
                SizedBox(
                  width: dockMiddleW,
                  child: dockMiddleW == 0 ? null : AiDockPane(key: _dockKey),
                ),
                Expanded(
                  child: _Pane(
                    left: sideW + dockMiddleW > 0,
                    right: dockRightW > 0,
                    child: pages,
                  ),
                ),
                SizedBox(
                  width: dockRightW,
                  child: dockRightW == 0 ? null : AiDockPane(key: _dockKey),
                ),
              ],
            ),
          ),
          if (docked && reading)
            Positioned(
              top: 0,
              bottom: 0,
              width: dockW,
              left: middle ? 0 : null,
              right: middle ? null : 0,
              child: AiDockPane(key: _dockKey, floating: true),
            ),
        ],
      ),
    );
  }
}

/// 页面这一栏：窗口尺寸、系统栏的边距换成这一栏自己的（页面按 MediaQuery 量尺寸的地方才对）
class _Pane extends StatelessWidget {
  const _Pane({required this.left, required this.right, required this.child});

  /// 左边、右边还有别的栏（那边的系统边距由它们自己让，这一栏不用再让）
  final bool left;
  final bool right;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final mq = MediaQuery.of(context);
      EdgeInsets trim(EdgeInsets e) =>
          e.copyWith(left: left ? 0 : e.left, right: right ? 0 : e.right);
      return MediaQuery(
        data: mq.copyWith(
          size: c.biggest,
          padding: trim(mq.padding),
          viewPadding: trim(mq.viewPadding),
          viewInsets: trim(mq.viewInsets),
        ),
        child: ClipRect(child: child),
      );
    },
  );
}
