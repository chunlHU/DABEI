import 'dart:async';

import 'package:flutter/widgets.dart';

import 'router.dart';
import 'toast.dart';

/// 让整个 App 重新来过（不用退出再打开）：从备份恢复时，先拆掉整个界面（数据库随之关闭），
/// 换好数据库文件，再重新搭起来（重新打开数据库、回到书架）。
class AppRestart extends StatefulWidget {
  const AppRestart({super.key, required this.builder});

  /// 搭整个 App（每次重新来过 [key] 都不一样，里面的状态全部重建）
  final Widget Function(Key key) builder;

  /// 没有包在 [AppRestart] 里（测试）时为 null
  static AppRestartState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<AppRestartState>();

  @override
  State<AppRestart> createState() => AppRestartState();
}

class AppRestartState extends State<AppRestart> {
  var _generation = 0;
  String? _busy;

  /// 拆掉整个 App、执行 [work]、再搭起来；之后在新界面上提示 [message]（出错时提示 [failed]）。
  /// [work] 运行时界面已经没了：用到的东西要事先拿好，不能再用页面的 context 和 ref。
  Future<void> run({
    required String busyText,
    required Future<void> Function() work,
    required String Function() message,
    required String Function() failed,
  }) async {
    setState(() => _busy = busyText);
    // 等这一帧画完：旧的界面拆掉，数据库开始关闭
    await WidgetsBinding.instance.endOfFrame;
    var ok = true;
    try {
      await work();
    } catch (e, s) {
      ok = false;
      FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s));
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _generation++;
    });
    // 新界面画出来以后再提示
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    unawaited(
      Toaster.on(
        rootNavigatorKey.currentState?.overlay,
      ).show(ok ? message() : failed(), duration: const Duration(seconds: 4)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = _busy;
    if (busy == null) return widget.builder(ValueKey(_generation));
    // 过渡页：没有主题、没有路由，只显示正在做什么
    final dark =
        MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: dark ? const Color(0xFF1E1F1E) : const Color(0xFFF7F5F0),
        child: Center(
          child: Text(
            busy,
            style: TextStyle(
              fontSize: 16,
              decoration: TextDecoration.none,
              color: dark ? const Color(0xFFD8D8D4) : const Color(0xFF333333),
            ),
          ),
        ),
      ),
    );
  }
}
