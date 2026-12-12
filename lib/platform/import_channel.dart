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

  /// 一次选几张图片（最多 [max] 张），依次复制到 [pathFor] 给的位置（第几张 → 路径）；
  /// 返回复制好的路径，取消时为空列表。安卓和 iOS 都用系统照片选择器多选。
  static Future<List<String>> pickImagesTo(
    String Function(int i) pathFor, {
    int max = 9,
  }) async {
    if (!supported || max < 1) return const [];
    _init();
    if (Platform.isIOS) {
      // iOS：原生代码按顺序直接写到这些路径，返回写好的那些
      final paths = [for (var i = 0; i < max; i++) pathFor(i)];
      final got =
          await _ch.invokeListMethod<String>('pickImages', {'paths': paths}) ??
          const [];
      return [
        for (final path in got)
          if (File(path).existsSync()) path,
      ];
    }
    final uris =
        await _ch.invokeListMethod<String>('pickImages', {'max': max}) ??
        const [];
    final out = <String>[];
    for (final (i, uri) in uris.take(max).indexed) {
      final path = pathFor(i);
      await _ch.invokeMethod<int>('copyTo', {
        'uri': uri,
        'path': path,
        'taskId': 'images${_seq++}',
      });
      if (File(path).existsSync()) out.add(path);
    }
    return out;
  }

  /// 选一个备份文件（我的 → 数据与存储 → 从备份恢复）：返回地址，取消时为 null。
  /// 之后用 [open] 读大小、复制，用完交给 [discardPicked]。
  static Future<String?> pickBackup() async {
    if (!supported) return null;
    _init();
    return _ch.invokeMethod<String>('pickBackup');
  }

  /// 选一个字体文件（正文字体 → 添加字体）：返回地址，取消时为 null。
  /// 之后用 [open] 复制，用完交给 [discardPicked]。
  static Future<String?> pickFont() async {
    if (!supported) return null;
    _init();
    return _ch.invokeMethod<String>('pickFont');
  }

  // ---------------- 扫描导入 ----------------

  /// 扫描导入只做了安卓（TODO(iOS)：iOS 的 App 看不到别的 App 的文件，以后用文件选择器选文件夹）
  static bool get scanSupported => debugScanSupported ?? Platform.isAndroid;

  /// 测试里打开扫描入口（截图、界面测试）
  static bool? debugScanSupported;

  /// 能不能直接读手机存储（"所有文件访问权限"），和手机存储的根目录
  static Future<({bool granted, String? root})> storageAccess() async {
    if (!scanSupported) return (granted: false, root: null);
    _init();
    final m = await _ch.invokeMapMethod<String, dynamic>('storageAccess');
    return (granted: m?['granted'] == true, root: m?['root'] as String?);
  }

  /// 现在上网用的是不是 Wi-Fi（或网线）：网盘同步只在 Wi-Fi 下传书籍文件。拿不到时当作不是。
  static Future<bool> onWifi() async {
    if (!supported) return false;
    _init();
    try {
      return await _ch.invokeMethod<bool>('onWifi') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Wi-Fi（或网线）网络上的 IPv4 地址，由系统按网络类型给出（安卓）；拿不到时为空。
  /// iOS 不需要：网卡名字固定（Wi-Fi 是 en0），Dart 自己列出的网卡就够了（见 lanAddresses）。
  static Future<List<String>> wifiAddresses() async {
    if (!Platform.isAndroid) return const [];
    _init();
    try {
      final list =
          await _ch.invokeListMethod<Map<dynamic, dynamic>>('lanAddresses') ??
          const [];
      return [for (final m in list) '${m['address']}'];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// 申请读手机存储（打开系统设置里的开关页，用户回来时返回结果）
  static Future<bool> requestStorageAccess() async {
    if (!scanSupported) return false;
    _init();
    return await _ch.invokeMethod<bool>('requestStorageAccess') ?? false;
  }

  /// 用系统的文件夹选择器选一个文件夹，返回它的地址；取消时为 null
  static Future<String?> pickFolder() async {
    if (!scanSupported) return null;
    _init();
    return _ch.invokeMethod<String>('pickFolder');
  }

  /// 列出 [pickFolder] 选的文件夹（含子文件夹）里扩展名在 [extensions] 里的文件
  static Future<List<FolderEntry>> listFolder(
    String uri,
    Set<String> extensions,
  ) async {
    _init();
    final list =
        await _ch.invokeListMethod<Map<dynamic, dynamic>>('listFolder', {
          'uri': uri,
          'extensions': extensions.toList(),
        }) ??
        const [];
    return [
      for (final m in list)
        FolderEntry(
          uri: '${m['uri']}',
          name: '${m['name']}',
          path: '${m['path']}',
          size: (m['size'] as num?)?.toInt() ?? -1,
          modified: DateTime.fromMillisecondsSinceEpoch(
            (m['modified'] as num?)?.toInt() ?? 0,
          ),
        ),
    ];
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

  /// [pickBackup]、[pickFont] 选的文件复制好以后调用：iOS 上那是系统复制进临时文件夹的一份
  /// （备份可能有几百 MB），马上删掉；安卓是别的 App 的文件，不动。
  static void discardPicked(String uri) {
    if (!Platform.isIOS) return;
    try {
      File(uri).deleteSync();
    } on FileSystemException {
      // 已经不在了；剩下的启动时也会清掉
    }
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

/// 选的文件夹里的一个文件（[listFolder] 的结果）
class FolderEntry {
  const FolderEntry({
    required this.uri,
    required this.name,
    required this.path,
    required this.size,
    required this.modified,
  });

  final String uri;
  final String name;

  /// 在选的文件夹里的相对路径
  final String path;
  final int size;
  final DateTime modified;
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
