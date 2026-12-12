import 'dart:io';

import 'package:flutter/services.dart';

/// 保存和分享（安卓侧见 ShareChannel.kt，iOS 见 ios/Runner/AppDelegate.swift）：
/// 图片存进相册，文件存进"下载"，再用系统分享发给微信等。安卓 10 以前的系统不能保存。
///
/// iOS 没有安卓那样的"下载"文件夹（[shareSheetOnly]）：图片照样存进相册，
/// 导出、备份的文件不保存，直接弹系统分享面板，由用户选"存储到文件"、微信、隔空投送等。
abstract final class SharePlatform {
  static const _ch = MethodChannel('dabeidushu/share');

  /// 保存、分享、打开网址：安卓和 iOS 都有
  static bool get supported => Platform.isAndroid || Platform.isIOS;

  /// 文件只能用分享面板交出去（iOS）：[save] 只存图片，文件要直接 [share] 本地路径
  static bool get shareSheetOnly => Platform.isIOS;

  /// 翻译：安卓交给翻译应用，iOS 用系统自带的翻译面板（iOS 17.4 起；更早的系统 [translate] 返回 false）
  static bool get translateSupported => supported;

  /// 存一个文件；返回 content:// 地址（iOS 存进相册的图片返回原路径），存不了返回 null。
  /// iOS 上只存图片（[image]），文件返回 null；用户不允许添加照片时抛 [PlatformException]（code 为 denied）。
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

  /// 交给手机里的翻译应用：系统"处理文字"（小米、有道、谷歌翻译等都支持）或"翻译"；
  /// iOS 是系统自带的翻译面板。不接任何 SDK，只是把选中的这段字交给系统或用户自己选的应用。
  /// 没有能翻译的应用（iOS 17.4 以前）时返回 false。
  static Future<bool> translate(String text, {required String title}) async {
    if (!translateSupported) return false;
    return await _ch.invokeMethod<bool>('translate', {
          'text': text,
          'title': title,
        }) ??
        false;
  }

  /// 用浏览器（或接管这个链接的 App）打开一个 https 地址：下载新版本的安装包、"我的"页的官网和反馈入口。
  /// 打不开时返回 false
  static Future<bool> openUrl(String url) async {
    if (!supported || !url.startsWith('https://')) return false;
    return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
  }

  /// 系统分享面板（微信、QQ、邮件……）：[uri] 是 [save] 给的地址，iOS 上是本地文件路径。
  /// iOS 上面板关掉后才返回，这时可以删掉临时文件。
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

  /// 分享一个本地文件（[path] 是 App 自己的文件）。
  /// 安卓：文件要放在缓存目录的 share/ 文件夹里，经 SharedFileProvider 交给对方 App（不另存一份到"下载"）；
  /// iOS：和 [share] 一样，面板关掉后才返回。
  static Future<void> shareFile(
    String path, {
    required String mime,
    String? title,
  }) async {
    if (!supported) return;
    if (Platform.isIOS) return share(path, mime: mime, title: title);
    await _ch.invokeMethod<void>('shareFile', {
      'path': path,
      'mime': mime,
      'title': ?title,
    });
  }

  /// 安卓：把 [files] 复制进用户用文件夹选择器选的文件夹 [tree]（content:// 地址）。
  /// 返回复制成功了几个；重名时系统会自动在文件名后面加序号。
  static Future<int> writeToFolder(
    String tree,
    List<({String path, String name, String mime})> files,
  ) async {
    if (!Platform.isAndroid) return 0;
    return await _ch.invokeMethod<int>('writeToFolder', {
          'tree': tree,
          'files': [
            for (final f in files)
              {'path': f.path, 'name': f.name, 'mime': f.mime},
          ],
        }) ??
        0;
  }

  /// iOS：系统的"存储到"面板，用户选一个位置把 [paths] 存过去。返回存了几个，取消时返回 null。
  static Future<int?> exportFiles(List<String> paths) async {
    if (!Platform.isIOS) return null;
    final n = await _ch.invokeMethod<int>('exportFiles', {'paths': paths});
    return n == null || n < 0 ? null : n;
  }
}
