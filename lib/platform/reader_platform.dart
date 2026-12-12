import 'dart:io';

import 'package:flutter/services.dart';

/// 阅读页用到的平台功能（安卓实现见 android/.../ReaderChannel.kt）。
///
/// iOS 实现了屏幕常亮、电量和打开本 App 的系统设置（ios/Runner/AppDelegate.swift）；
/// iOS 不允许拦截音量键翻页，设置里在 iOS 上隐藏这一项（[supported] 只在安卓为 true）。
abstract final class ReaderPlatform {
  static const _channel = MethodChannel('dabeidushu/reader');
  static void Function(int dir)? _onVolumeKey;

  /// 音量键翻页、打开系统设置等只有安卓有
  static bool get supported => Platform.isAndroid;

  /// 屏幕常亮、电量、打开本 App 的系统设置：安卓和 iOS 都有
  static bool get _basic => Platform.isAndroid || Platform.isIOS;

  /// 阅读时屏幕常亮。离开阅读页时传 false。
  static Future<void> setKeepScreenOn(bool on) =>
      _call('setKeepScreenOn', on, basic: true);

  /// 音量键翻页：[onKey] 收到 1（音量下，下一页）或 -1（音量上，上一页）。传 null 关闭。
  static Future<void> setVolumePaging(void Function(int dir)? onKey) {
    _onVolumeKey = onKey;
    if (onKey != null) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'volumeKey') {
          _onVolumeKey?.call(call.arguments as int);
        }
      });
    }
    return _call('setVolumePaging', onKey != null);
  }

  /// 电量（0–100）和是否在充电；取不到时为 null。
  static Future<({int level, bool charging})?> battery() async {
    if (!_basic) return null;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('battery');
      final level = m?['level'];
      if (level is! int || level < 0) return null;
      return (level: level, charging: m?['charging'] == true);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// 刷新率实验（开发用）：0 = 只用启动时的请求，1 = Surface.setFrameRate，
  /// 2 = View.setRequestedFrameRate。返回实际做了什么。
  static Future<String?> setFrameRateMode(int mode) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<String>('setFrameRateMode', mode);
    } on PlatformException catch (e) {
      return '失败：${e.message}';
    } on MissingPluginException {
      return null;
    }
  }

  /// 打开本应用的系统设置页（听书后台保活：省电策略、自启动）。打不开返回 false。
  static Future<bool> openAppSettings() =>
      _open('openAppSettings', basic: true);

  /// 打开系统的"文字转语音"设置（没有中文语音时引导）。打不开返回 false。
  /// 只有安卓：iOS 没有公开的办法直接打开"朗读内容"设置。
  static Future<bool> openTtsSettings() => _open('openTtsSettings');

  static Future<bool> _open(String method, {bool basic = false}) async {
    if (!(basic ? _basic : supported)) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> _call(
    String method,
    Object? arg, {
    bool basic = false,
  }) async {
    if (!(basic ? _basic : supported)) return;
    try {
      await _channel.invokeMethod<void>(method, arg);
    } on PlatformException {
      // 不影响阅读
    } on MissingPluginException {
      // 测试环境没有原生实现
    }
  }
}
