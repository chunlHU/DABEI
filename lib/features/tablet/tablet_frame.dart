import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../ai/ai_dock.dart';
import 'reader_cover.dart';
import 'tablet_prefs.dart';
import 'tablet_sidebar.dart';

/// 页面这一栏至少留多宽（比大一点的手机宽一些）
const minPaneWidth = 420.0;

/// 平板布局的外框（包在 App 的页面导航外面，见 `MaterialApp.builder`）：
/// 左边侧栏，右边是原来的页面；AI 对话框停靠在两栏中间或最右边。
/// 阅读页全屏：不显示侧栏；开着 AI 对话框时书页让出它的位置、在剩下的地方重新排版
/// （页首还是同一个字），书页和对话框不重叠。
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

  /// AI 对话框也一样：从中间搬到右边时，输入了一半的字、滚动位置都还在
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
    // 阅读页（全屏，见 reader_cover.dart）：在屏幕上（滑进滑出当中或铺满）时，页面这一栏从屏幕最左边开始，
    // 盖在侧栏上面；阅读页底下的页面往右让出侧栏的宽度，位置、大小和平时一样，不重排也不跳
    final reading = location.startsWith('/reader/');
    final cover = ref.watch(readerCoverProvider);
    final present = reading || cover != ReaderCover.none;
    final covered = reading && cover == ReaderCover.open;
    final size = MediaQuery.sizeOf(context);
    final dockW = aiDockWidth(size.width);
    // 竖着拿平板时同时开着侧栏和 AI 对话框，页面会挤得比手机还窄：这时侧栏先收成一窄条
    final open =
        prefs.sidebarOpen &&
        (!docked || size.width - sidebarWidth - dockW >= minPaneWidth);
    final sideW = open ? sidebarWidth : sidebarRailWidth;
    final middle = prefs.aiDock == AiDockSide.middle;
    final dockMiddleW = docked && middle ? dockW : 0.0;
    final dockRightW = docked && !middle ? dockW : 0.0;
    // 页面这一栏的左边：平时在侧栏、中间的对话框右边；阅读页铺满时对话框挪到最左边，书页紧挨着它；
    // 滑进滑出当中从最左边开始（阅读页盖住侧栏）
    final paneLeft = !present
        ? sideW + dockMiddleW
        : covered
        ? dockMiddleW
        : 0.0;
    // 停在中间的对话框往左（侧栏那边）滑关掉，停在右边的往右滑
    Widget dock() => AiDockPane(key: _dockKey, closeToLeft: middle);
    // 几块一直按同样的顺序放着（宽度为 0 时不显示），页面导航那一栏不会被重建；后放的盖在先放的上面
    return ColoredBox(
      color: context.palette.paper,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: sideW,
            // 阅读页盖着时不接受点按、读屏也跳过它
            child: IgnorePointer(
              ignoring: present,
              child: ExcludeSemantics(
                excluding: present,
                // 侧栏在页面导航外面：自己带一层 Overlay，按键的提示文字（Tooltip）才有地方显示
                child: Overlay.wrap(
                  child: TabletSidebar(
                    location: location,
                    open: open,
                    onToggle: () => _toggleSidebar(open),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: covered ? 0 : sideW,
            top: 0,
            bottom: 0,
            width: dockMiddleW,
            child: dockMiddleW == 0 ? const SizedBox() : dock(),
          ),
          Positioned(
            left: paneLeft,
            top: 0,
            bottom: 0,
            right: dockRightW,
            child: _Pane(
              left: paneLeft > 0,
              right: dockRightW > 0,
              child: PaneInsets(
                beneath: present ? sideW + dockMiddleW - paneLeft : 0,
                reader: present ? dockMiddleW - paneLeft : 0,
                child: pages,
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: dockRightW,
            child: dockRightW == 0 ? const SizedBox() : dock(),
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
