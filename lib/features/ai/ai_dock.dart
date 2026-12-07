import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'ai_chat_sheet.dart';

// 平板上的 AI 对话框：不从底部弹出，停靠在侧栏和页面之间（或页面右边），像浏览器侧边的助手。
// 停靠的对话框在页面导航外面（换页面时它不关），所以自己带一个 Navigator：
// 对话框里的确认框、菜单弹在对话框这一栏里。

/// 停靠着的一段对话
class AiDock {
  const AiDock(this.request, {this.book, required this.serial});

  final AiChatRequest request;

  /// 在阅读页里打开的：这本书的对话（阅读页关掉时对话框跟着关，见 [AiDockController.closeBook]）
  final AiChatRequest? book;

  /// 每打开一次加一：再打开一次就换成新的对话框（不接着上一个的输入框、滚动位置）
  final int serial;
}

class AiDockController extends Notifier<AiDock?> {
  var _serial = 0;

  @override
  AiDock? build() => null;

  void open(AiChatRequest request, {AiChatRequest? book}) =>
      state = AiDock(request, book: book, serial: ++_serial);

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

/// 停靠的对话框这一栏多宽：约 400，窗口窄时少一些，给页面留够地方
double aiDockWidth(double windowWidth) =>
    (windowWidth * 0.36).clamp(320.0, 420.0);

/// 停靠的对话框（没有打开的对话时什么都不画）
class AiDockPane extends ConsumerWidget {
  const AiDockPane({super.key, this.floating = false});

  /// 浮在页面上（阅读页里：不挤窄书页，免得重新排版）
  final bool floating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
              onClose: ref.read(aiDockProvider.notifier).close,
            ),
          ),
        ],
        onDidRemovePage: (_) {},
      ),
    );
    return Material(
      color: pal.surface,
      elevation: floating ? 8 : 0,
      shadowColor: Colors.black38,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: floating
              ? null
              : Border.symmetric(
                  vertical: BorderSide(
                    color: pal.hairline,
                    width: hairlineWidth,
                  ),
                ),
        ),
        child: panel,
      ),
    );
  }
}
