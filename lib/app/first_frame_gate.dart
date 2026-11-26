import 'dart:async';

import 'package:flutter/widgets.dart';

/// 冷启动时先把颜色模式、界面语言从本机设置里读出来再画第一帧，
/// 免得选了"夜晚"的人打开 App 先看到一下白色再变黑。
///
/// 只在 main() 里打开；最多等 [maxWait]，读不出来也照常显示。测试里没打开，不影响。
abstract final class FirstFrameGate {
  static const maxWait = Duration(milliseconds: 400);

  static int _pending = 0;
  static bool _held = false;
  static VoidCallback? _then;
  static Timer? _timer;

  /// 推迟第一帧，等 [waitFor] 次 [done]（或超时）后再画。[then] 在放行时调用。
  static void hold({required int waitFor, VoidCallback? then}) {
    if (_held) return;
    _held = true;
    _pending = waitFor;
    _then = then;
    WidgetsBinding.instance.deferFirstFrame();
    _timer = Timer(maxWait, _release);
  }

  /// 一项设置读完了（读失败也要调用）
  static void done() {
    if (!_held) return;
    if (--_pending <= 0) _release();
  }

  static void _release() {
    if (!_held) return;
    _held = false;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.allowFirstFrame();
    _then?.call();
    _then = null;
  }
}
