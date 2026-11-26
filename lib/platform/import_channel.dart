import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../features/bookshelf/import/import_service.dart';

/// 书籍导入的平台通道（安卓见 android/.../ImportChannel.kt，iOS 见 ios/Runner/AppDelegate.swift）。
///
/// 安卓给的是 content:// 地址，读写都通过原生代码；iOS 的文件选择器和"用其他应用打开"
/// 由原生代码先复制到 App 的临时文件夹，给 Dart 的是本地文件路径（iOS 测试准备）。
abstract final class ImportChannel {
  static const _ch = MethodChannel('dabeidushu/import');
  static final _incoming = StreamController<List<String>>.broadcast();
  static final _progress = <String, void Function(int, int)>{};
  static bool _initialized = false;
  static int _seq = 0;

  static bool get supported => Platform.isAndroid || Platform.isIOS;

  static void _init() {
    if (_initialized) return;
    _initialized = true;
    _ch.setMethodCallHandler((call) async {
      final args = call.arguments;
      switch (call.method) {
        case 'incomingUris':
          _incoming.add([for (final u in args as List<dynamic>) '$u']);
        case 'copyProgress':
          final m = Map<String, dynamic>.from(args as Map);
          _progress[m['taskId']]?.call(
            (m['copied'] as num).toInt(),
            (m['total'] as num).toInt(),
          );
      }
    });
  }

  /// 打开系统文件选择器（可多选），返回选中文件的 URI；取消时为空列表。
  static Future<List<String>> pickFiles() async {
    _init();
    final r = await _ch.invokeListMethod<String>('pickFiles');
    return r ?? const [];
  }

  /// 选一张图片（头像），复制到 [path]。取消、不支持时返回 false。
  /// 安卓 13 起是系统照片选择器，iOS 是系统的照片选择器（PHPicker），都不需要权限。
  static Future<bool> pickImageTo(String path) async {
    if (!supported) return false;
    _init();
    if (Platform.isIOS) {
      // iOS：原生代码直接写到 [path]
      final ok = await _ch.invokeMethod<bool>('pickImage', {'path': path});
      return (ok ?? false) && File(path).existsSync();
    }
    final uri = await _ch.invokeMethod<String>('pickImage');
    if (uri == null) return false;
    await _ch.invokeMethod<int>('copyTo', {
      'uri': uri,
      'path': path,
      'taskId': 'avatar${_seq++}',
    });
    return File(path).existsSync();
  }

  /// 选一个备份文件（我的 → 数据与存储 → 从备份恢复）：返回地址，取消时为 null。
  /// 之后用 [open] 读大小、复制。只做了安卓（TODO(iOS)：iOS 用文件选择器）。
  static Future<String?> pickBackup() async {
    if (!Platform.isAndroid) return null;
    _init();
    return _ch.invokeMethod<String>('pickBackup');
  }

  /// 启动前收到的"用其他应用打开"的文件（只返回一次）。
  static Future<List<String>> takePendingUris() async {
    if (!supported) return const [];
    _init();
    return await _ch.invokeListMethod<String>('takePendingUris') ?? const [];
  }

  /// App 运行期间收到的"用其他应用打开"的文件。
  static Stream<List<String>> get incomingUris {
    _init();
    return _incoming.stream;
  }

  /// 打开一个待导入的文件：安卓是 content:// 地址，iOS 是本地文件路径
  static Future<ImportSource> open(String uri) async {
    if (Platform.isIOS) return FileImportSource(uri);
    _init();
    final m = await _ch.invokeMapMethod<String, dynamic>('queryMeta', {
      'uri': uri,
    });
    return UriImportSource._(
      uri,
      '${m?['name'] ?? '未命名'}',
      (m?['size'] as num?)?.toInt() ?? -1,
    );
  }
}

/// content:// URI 指向的文件。
class UriImportSource implements ImportSource {
  UriImportSource._(this.uri, this.name, this.size);

  final String uri;
  @override
  final String name;
  @override
  final int size;

  @override
  Future<Uint8List> read(int offset, int length) async =>
      await ImportChannel._ch.invokeMethod<Uint8List>('readRange', {
        'uri': uri,
        'offset': offset,
        'length': length,
      }) ??
      Uint8List(0);

  @override
  Future<void> copyTo(
    String path, {
    void Function(int copied, int total)? onProgress,
  }) async {
    final id = 'copy${ImportChannel._seq++}';
    if (onProgress != null) ImportChannel._progress[id] = onProgress;
    try {
      final copied = await ImportChannel._ch.invokeMethod<int>('copyTo', {
        'uri': uri,
        'path': path,
        'taskId': id,
      });
      onProgress?.call(copied ?? size, size);
    } finally {
      ImportChannel._progress.remove(id);
    }
  }
}
