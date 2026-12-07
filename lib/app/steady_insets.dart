import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

// 阅读页沉浸式全屏时系统把状态栏、手势条藏起来，MediaQuery 的边距跟着变成 0；
// 阅读页滑进滑出的那一下底下的书架还看得见，它的标题栏、底部导航和 AI 按钮会跟着上下挪一下
// （平板上整个外框一起挪）。阅读页开着时把整个 App 看到的系统栏边距定住，退出后等系统栏回来了再放开。

/// 阅读页进来时 [hold]、离开时 [release]
abstract final class SteadyInsets {
  static final held = ValueNotifier(false);

  static void hold() => held.value = true;
  static void release() => held.value = false;
}

/// 包在整个 App 外面：[SteadyInsets.held] 时边距用进阅读页前的
class SteadyInsetsScope extends StatefulWidget {
  const SteadyInsetsScope({super.key, required this.child});

  final Widget child;

  /// 退出阅读页后系统栏一直没回来（比如这期间转了屏，边距本来就变了）时最多等多久
  static const releaseTimeout = Duration(milliseconds: 1200);

  @override
  State<SteadyInsetsScope> createState() => _SteadyInsetsScopeState();
}

class _SteadyInsetsScopeState extends State<SteadyInsetsScope> {
  /// 上一次没定住时的边距和窗口大小
  ({EdgeInsets padding, EdgeInsets view, Size size})? _last;

  /// 已经放开但系统栏还没回来：还定着，最多到 [SteadyInsetsScope.releaseTimeout]
  Timer? _releasing;

  @override
  void initState() {
    super.initState();
    SteadyInsets.held.addListener(_changed);
  }

  @override
  void dispose() {
    SteadyInsets.held.removeListener(_changed);
    _releasing?.cancel();
    super.dispose();
  }

  void _changed() {
    _releasing?.cancel();
    _releasing = SteadyInsets.held.value
        ? null
        : Timer(SteadyInsetsScope.releaseTimeout, () {
            if (mounted) setState(() => _releasing = null);
          });
    // 阅读页是在 dispose 里放开的，那时树是锁着的，不能马上 setState
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // 不管定没定住都包一层 MediaQuery：树的结构不变，底下的页面不会因此重建
    return MediaQuery(data: _steady(mq), child: widget.child);
  }

  MediaQueryData _steady(MediaQueryData mq) {
    final last = _last;
    final p = mq.padding;
    final holding = SteadyInsets.held.value || (_releasing?.isActive ?? false);
    final back =
        last != null &&
        !SteadyInsets.held.value &&
        p.top >= last.padding.top &&
        p.bottom >= last.padding.bottom &&
        p.left >= last.padding.left &&
        p.right >= last.padding.right;
    // 没定住、系统栏已经回来了（不用再等）、转了屏（横竖屏的边距本来就不一样）：用现在的
    if (!holding || last == null || back || last.size != mq.size) {
      if (back) _releasing?.cancel();
      _last = (padding: mq.padding, view: mq.viewPadding, size: mq.size);
      return mq;
    }
    return mq.copyWith(padding: last.padding, viewPadding: last.view);
  }
}
