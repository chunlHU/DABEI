import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/steady_insets.dart';
import '../../app/strings.dart';
import '../../platform/reader_platform.dart';
import '../settings/reader_settings.dart';

/// 阅读页对系统的设置：屏幕常亮、音量键翻页、沉浸式全屏、状态栏图标颜色。
/// 进入阅读页时 [apply]，菜单开关时 [setMenuOpen]，离开时 [exit]。
class ReaderSystemUi {
  ReaderSettings? _settings;
  bool _menu = false;

  /// 自动阅读时不管"屏幕常亮"开没开都常亮（不然读着读着屏幕黑了）
  bool _autoReading = false;
  void Function(int dir)? _onVolume;

  /// 请求刷新率的方式（0 = 系统默认，实测效果最稳）
  static int frameRateMode = 0;

  void apply(ReaderSettings s, {required void Function(int dir) onVolumeKey}) {
    final old = _settings;
    _settings = s;
    _onVolume = onVolumeKey;
    if (old == null) SteadyInsets.hold();
    if (old == null || old.keepScreenOn != s.keepScreenOn) {
      unawaited(ReaderPlatform.setKeepScreenOn(s.keepScreenOn || _autoReading));
    }
    if (old == null || old.volumeKeys != s.volumeKeys) {
      unawaited(
        ReaderPlatform.setVolumePaging(
          s.volumeKeys ? (d) => _onVolume?.call(d) : null,
        ),
      );
    }
    if (old == null && frameRateMode != 0) {
      unawaited(ReaderPlatform.setFrameRateMode(frameRateMode));
    }
    if (old == null || old.immersive != s.immersive) _bars();
  }

  void setAutoReading(bool on) {
    if (on == _autoReading) return;
    _autoReading = on;
    final s = _settings;
    if (s == null) return;
    unawaited(ReaderPlatform.setKeepScreenOn(s.keepScreenOn || on));
  }

  void setMenuOpen(bool open) {
    if (open == _menu) return;
    _menu = open;
    _bars();
  }

  /// 沉浸式：阅读时隐藏状态栏和导航栏，呼出菜单时也不显示（页面排版不变，见 [ReaderInsets]）
  void _bars() {
    final s = _settings;
    if (s == null) return;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        // 呼出菜单时也不显示状态栏
        s.immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  void exit() {
    if (_settings == null) return;
    _settings = null;
    _onVolume = null;
    unawaited(ReaderPlatform.setKeepScreenOn(false));
    unawaited(ReaderPlatform.setVolumePaging(null));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    SteadyInsets.release();
  }
}

/// 状态栏、手势条的高度：记住见过的最大值。
///
/// 沉浸式全屏时系统栏隐藏，安全区会变成 0；如果直接拿来算页面，每次呼出菜单（系统栏出现）都会重新排版。
/// 用记住的最大值算页面，系统栏显示与否页面都不变（书架页先记一次，进阅读页时已经知道）。
abstract final class ReaderInsets {
  static double _top = 0;
  static double _bottom = 0;

  static void observe(EdgeInsets padding) {
    _top = max(_top, padding.top);
    _bottom = max(_bottom, padding.bottom);
  }

  static EdgeInsets stable(EdgeInsets padding) {
    observe(padding);
    return EdgeInsets.only(top: _top, bottom: _bottom);
  }
}

/// 页面左下角的时间和电量，每分钟更新一次。
class ReaderClock extends ChangeNotifier {
  ReaderClock() {
    _tick();
  }

  Timer? _timer;
  String _text = '';
  bool _disposed = false;

  String get text => _text;

  Future<void> _tick() async {
    final now = DateTime.now();
    final hh = '${now.hour}'.padLeft(2, '0'),
        mm = '${now.minute}'.padLeft(2, '0');
    final b = await ReaderPlatform.battery();
    if (_disposed) return;
    final next = b == null
        ? '$hh:$mm'
        : '$hh:$mm  ${S.readerBattery(b.level, b.charging)}';
    if (next != _text) {
      _text = next;
      notifyListeners();
    }
    // 下一分钟开始时再更新
    _timer = Timer(Duration(seconds: 61 - now.second), _tick);
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// 状态栏图标颜色跟着主题（深色主题用浅色图标）。
SystemUiOverlayStyle overlayStyleFor(ReaderTheme theme) =>
    theme.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
