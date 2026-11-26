import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 顶部提示（"已复制""已摘录到笔记"等，统一放在顶部）。
///
/// - 显示在屏幕顶部（状态栏下面），不挡底部的操作栏、导航栏
/// - 到时间自动消失；带按钮（如"撤销"）的也会自动消失（默认 4 秒）
/// - 只有提示本身能点，点页面其他地方照常操作
/// - 同一时间只显示一条，新的替换旧的
///
/// 返回的 Future 在提示消失时完成。
Future<void> showToast(
  BuildContext context,
  String text, {
  String? action,
  VoidCallback? onAction,
  Duration? duration,
}) =>
    Toaster.of(context)
        .show(text, action: action, onAction: onAction, duration: duration);

/// 先拿到、等异步操作做完再显示（像 `ScaffoldMessenger.of(context)` 那样，不用在 await 之后再用 context）。
class Toaster {
  Toaster._(this._overlay);

  factory Toaster.of(BuildContext context) =>
      Toaster._(Overlay.maybeOf(context, rootOverlay: true));

  /// 不在某个页面里的提示（导入结果等）：显示在最外层导航的 [overlay] 上
  factory Toaster.on(OverlayState? overlay) => Toaster._(overlay);

  final OverlayState? _overlay;

  Future<void> show(
    String text, {
    String? action,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    final overlay = _overlay;
    if (overlay == null || !overlay.mounted) return Future.value();
    return _show(overlay, text, action, onAction, duration);
  }
}

Future<void> _show(
  OverlayState overlay,
  String text,
  String? action,
  VoidCallback? onAction,
  Duration? duration,
) {
  hideToast();
  final done = Completer<void>();
  late final OverlayEntry entry;
  var closed = false;
  void close() {
    if (closed) return;
    closed = true;
    if (identical(_current?.entry, entry)) _current = null;
    entry
      ..remove()
      ..dispose();
    done.complete();
  }

  entry = OverlayEntry(
    builder: (_) => _ToastView(
      text: text,
      action: action,
      onAction: onAction,
      duration:
          duration ??
          (action == null
              ? const Duration(seconds: 2)
              : const Duration(seconds: 4)),
      onDone: close,
    ),
  );
  _current = (entry: entry, close: close);
  overlay.insert(entry);
  return done.future;
}

/// 收起正在显示的顶部提示（进入选文字、弹出面板时用）。
void hideToast() => _current?.close();

({OverlayEntry entry, VoidCallback close})? _current;

class _ToastView extends StatefulWidget {
  const _ToastView({
    required this.text,
    required this.action,
    required this.onAction,
    required this.duration,
    required this.onDone,
  });

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final Duration duration;
  final VoidCallback onDone;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..forward();
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    // 计时器跟着这个组件：页面关掉（组件销毁）时一起取消
    _timer = Timer(widget.duration, _close);
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    await _anim.reverse();
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.viewPaddingOf(context).top;
    final action = widget.action;
    return Positioned(
      left: 16,
      right: 16,
      top: (top < 24 ? 24 : top) + 10,
      child: Center(
        child: FadeTransition(
          opacity: _anim,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, -0.4),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut)),
            child: Material(
              color: const Color(0xEB2F332F),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 9, action == null ? 16 : 6, 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        widget.text,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          height: 1.3,
                        ),
                      ),
                    ),
                    if (action != null) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          widget.onAction?.call();
                          unawaited(_close());
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 2,
                          ),
                          child: Text(
                            action,
                            style: TextStyle(
                              color: const Color(0xFFB9DDB8),
                              fontSize: 13.5,
                              fontWeight: AppWeights.semibold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
