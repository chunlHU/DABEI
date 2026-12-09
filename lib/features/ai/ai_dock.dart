import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'ai_chat_sheet.dart';

// 平板上的 AI 对话框：不从底部弹出，停靠在侧栏和页面之间（或页面右边），像浏览器侧边的助手。
// 停靠的对话框在页面导航外面（换页面时它不关），所以自己带一个 Navigator：
// 对话框里的确认框、菜单弹在对话框这一栏里。

/// 停靠着的一段对话
class AiDock {
  const AiDock(this.request, {this.book, this.quote, required this.serial});

  final AiChatRequest request;

  /// 带进来的引用（阅读时选中文字问 AI）
  final String? quote;

  /// 在阅读页里打开的：这本书的对话（阅读页关掉时对话框跟着关，见 [AiDockController.closeBook]）
  final AiChatRequest? book;

  /// 每打开一次加一：再打开一次就换成新的对话框（不接着上一个的输入框、滚动位置）
  final int serial;
}

class AiDockController extends Notifier<AiDock?> {
  var _serial = 0;

  @override
  AiDock? build() => null;

  void open(AiChatRequest request, {AiChatRequest? book, String? quote}) =>
      state = AiDock(request, book: book, quote: quote, serial: ++_serial);

  void close() {
    if (ref.mounted) state = null;
  }

  /// 阅读页关掉了：这本书的对话要从阅读页取已读的内容，阅读页不在了就问不了，对话框一起关掉
  void closeBook(String bookId) {
    if (!ref.mounted) return;
    if (state?.book?.bookId == bookId) state = null;
  }
}

final aiDockProvider = NotifierProvider<AiDockController, AiDock?>(
  AiDockController.new,
);

/// 停靠的对话框这一栏多宽：约 330（横屏），窗口窄时少一些，给页面留够地方
double aiDockWidth(double windowWidth) =>
    (windowWidth * 0.257).clamp(300.0, 350.0);

/// 停靠的对话框（没有打开的对话时什么都不画）。
/// 往屏幕边上（[closeToLeft] 为 true 时往左，否则往右）一滑就关掉，跟着手指走，松手没滑够就弹回来
class AiDockPane extends ConsumerStatefulWidget {
  const AiDockPane({super.key, this.closeToLeft = false});

  final bool closeToLeft;

  @override
  ConsumerState<AiDockPane> createState() => _AiDockPaneState();
}

class _AiDockPaneState extends ConsumerState<AiDockPane>
    with SingleTickerProviderStateMixin {
  /// 滑动的距离（往关掉的方向为正）
  late final _slide = AnimationController.unbounded(vsync: this);

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  double get _sign => widget.closeToLeft ? -1 : 1;

  void _onUpdate(DragUpdateDetails d) {
    // 往回拉（往页面那边）不动
    _slide.value = max(0, _slide.value + d.delta.dx * _sign);
  }

  void _onEnd(DragEndDetails d, double width) {
    final v = d.velocity.pixelsPerSecond.dx * _sign;
    if (_slide.value > width * 0.3 || v > 600) {
      unawaited(
        _slide
            .animateTo(
              width,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
            )
            .then((_) {
              if (!mounted) return;
              ref.read(aiDockProvider.notifier).close();
              _slide.value = 0;
            }),
      );
    } else {
      unawaited(
        _slide.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dock = ref.watch(aiDockProvider);
    if (dock == null) return const SizedBox.shrink();
    final pal = context.palette;
    // App 的页面导航已经用着 MaterialApp 的 HeroController，一个不能给两个 Navigator 共用
    final panel = HeroControllerScope.none(
      child: Navigator(
        pages: [
          MaterialPage<void>(
            key: ValueKey(dock.serial),
            child: AiChatPanel(
              key: ValueKey(dock.serial),
              request: dock.request,
              book: dock.book,
              quote: dock.quote,
              onClose: ref.read(aiDockProvider.notifier).close,
            ),
          ),
        ],
        onDidRemovePage: (_) {},
      ),
    );
    return LayoutBuilder(
      builder: (context, c) => GestureDetector(
        onHorizontalDragUpdate: _onUpdate,
        onHorizontalDragEnd: (d) => _onEnd(d, c.maxWidth),
        onHorizontalDragCancel: () => _slide.value = 0,
        child: AnimatedBuilder(
          animation: _slide,
          builder: (context, child) => Transform.translate(
            offset: Offset(_slide.value * _sign, 0),
            child: child,
          ),
          child: Material(
            color: pal.surface,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border.symmetric(
                  vertical: BorderSide(
                    color: pal.hairline,
                    width: hairlineWidth,
                  ),
                ),
              ),
              child: panel,
            ),
          ),
        ),
      ),
    );
  }
}
