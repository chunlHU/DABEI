import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/features/sync/sync_backend.dart';

/// 内存里的"网盘"：几台测试设备共用一个，模拟 WebDAV / S3 的列出、读、写、删。
class MemoryBackend implements SyncBackend {
  final files = <String, Uint8List>{};

  /// 发过的请求（看同步一次要发几个请求）
  final calls = <String>[];

  /// 设了就让下一次写入失败（模拟断网）
  SyncFailure? failNextPut;

  DateTime? clock;

  String _norm(String p) => pathSegments(p).join('/');

  @override
  Future<List<RemoteEntry>> list(String dir) async {
    calls.add('LIST $dir');
    final prefix = _norm(dir).isEmpty ? '' : '${_norm(dir)}/';
    final out = <String, RemoteEntry>{};
    for (final e in files.entries) {
      if (!e.key.startsWith(prefix)) continue;
      final rest = e.key.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (slash < 0) {
        out[rest] = RemoteEntry(rest, size: e.value.length);
      } else {
        final name = rest.substring(0, slash);
        out[name] = RemoteEntry(name, isDir: true);
      }
    }
    return out.values.toList();
  }

  @override
  Future<Uint8List?> get(String path) async {
    calls.add('GET $path');
    return files[_norm(path)];
  }

  @override
  Future<void> put(String path, Uint8List bytes) async {
    calls.add('PUT $path');
    final f = failNextPut;
    if (f != null) {
      failNextPut = null;
      throw f;
    }
    files[_norm(path)] = Uint8List.fromList(bytes);
  }

  @override
  Future<void> delete(String path) async {
    calls.add('DELETE $path');
    files.remove(_norm(path));
  }

  @override
  Future<void> putFile(
    String path,
    File file, {
    void Function(int)? onBytes,
  }) async => put(path, await file.readAsBytes());

  @override
  Future<bool> getToFile(
    String path,
    File to, {
    void Function(int)? onBytes,
  }) async {
    final b = await get(path);
    if (b == null) return false;
    await to.writeAsBytes(b);
    return true;
  }

  @override
  DateTime? get serverTime => clock;

  @override
  DateTime? get serverTimeAt => clock == null ? null : DateTime.now();

  @override
  void close() {}
}
