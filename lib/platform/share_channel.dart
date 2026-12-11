import 'dart:io';

import 'package:flutter/services.dart';

/// 保存和分享（安卓侧见 ShareChannel.kt，iOS 见 ios/Runner/AppDelegate.swift）：
/// 图片存进相册，文件存进"下载"，再用系统分享发给微信等。
/// 安卓 10 以前的系统暂不支持；iOS 现在只能打开网址（TODO(iOS)：保存、分享、翻译用系统分享面板）。
abstract final class SharePlatform {
  static const _ch = MethodChannel('dabeidushu/share');

  /// 保存、分享、翻译：只有安卓
  static bool get supported => Platform.isAndroid;

  /// 打开网址：安卓和 iOS 都有
  static bool get _canOpenUrl => Platform.isAndroid || Platform.isIOS;

  /// 存一个文件；返回 content:// 地址，存不了返回 null
  static Future<String?> save(
    String path,
    String name, {
    required String mime,
    bool image = false,
  }) async {
    if (!supported) return null;
    return _ch.invokeMethod<String>('save', {
      'path': path,
      'name': name,
      'mime': mime,
      'image': image,
    });
  }

  /// 交给手机里的翻译应用：系统"处理文字"（小米、有道、谷歌翻译等都支持）或"翻译"。
  /// 不联网、不接任何 SDK，只是把选中的这段字交给用户自己选的应用。没有能翻译的应用时返回 false。
  static Future<bool> translate(String text, {required String title}) async {
    if (!supported) return false;
    return await _ch.invokeMethod<bool>('translate', {
          'text': text,
          'title': title,
        }) ??
        false;
  }

  /// 用浏览器（或接管这个链接的 App）打开一个 https 地址：下载新版本的安装包、"我的"页的官网和反馈入口。
  /// 打不开时返回 false
  static Future<bool> openUrl(String url) async {
    if (!_canOpenUrl || !url.startsWith('https://')) return false;
    return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
  }

  /// 系统分享面板（微信、QQ、邮件……）
  static Future<void> share(
    String uri, {
    required String mime,
    String? title,
  }) async {
    if (!supported) return;
    await _ch.invokeMethod<void>('share', {
      'uri': uri,
      'mime': mime,
      'title': ?title,
    });
  }
}
