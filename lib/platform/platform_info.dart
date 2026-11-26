import 'dart:io';

import 'package:flutter/services.dart';

/// 平台相关的信息（Android 实现见 android/app/src/main/kotlin/.../MainActivity.kt）。
abstract final class PlatformInfo {
  static const _channel = MethodChannel('dabeidushu/platform');

  /// [path] 所在的存储还剩多少字节（导入前检查空间）；拿不到时为 null（不检查）。
  // TODO(iOS): iOS 实现（volumeAvailableCapacityForImportantUsage）。
  static Future<int?> freeSpace(String path) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<int>('freeSpace', path);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// 手机系统现在用多粗的字：原生代码按系统的方式画一行字、比墨量测出来的。
  /// 返回原生侧的结果（weight 为测出的字重，测不出时没有；其余几项只用来排查）；不是安卓或出错时为 null。
  // TODO(iOS): iOS 实现（UIFont.preferredFont 的字重、"粗体文本"）。
  static Future<Map<String, Object?>?> systemFontWeight() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMapMethod<String, Object?>(
        'systemFontWeight',
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
