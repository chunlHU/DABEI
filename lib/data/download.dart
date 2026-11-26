import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

/// 下载出错。[message] 可以直接给用户看。
class DownloadError implements Exception {
  const DownloadError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 断点续传下载到 [part]（已经下了一部分就接着下），按顺序试 [urls]，直到下够 [expectedBytes]。
///
/// - [onProgress]：已下载的字节数（大约每 0.25 秒一次）
/// - [cancelled]：返回 true 时停下（已下载的部分留着）
///
/// 下完或被取消时正常返回；所有地址都失败时抛 [DownloadError]。
Future<void> downloadResumable({
  required List<String> urls,
  required File part,
  required int expectedBytes,
  required HttpClient Function() client,
  required void Function(int received) onProgress,
  required bool Function() cancelled,
}) async {
  Object? lastError;
  for (final url in urls) {
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > expectedBytes) {
      part.deleteSync();
      have = 0;
    }
    if (have == expectedBytes) return;
    final http = client()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'dabeidushu';
    try {
      final req = await http.getUrl(Uri.parse(url));
      if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final res = await req.close();
      if (res.statusCode == HttpStatus.ok) {
        have = 0; // 服务器不支持续传：从头下
      } else if (res.statusCode != HttpStatus.partialContent) {
        throw DownloadError('下载失败（${res.statusCode}）');
      }
      final sink = part.openWrite(
        mode: have > 0 ? FileMode.append : FileMode.write,
      );
      var lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          if (cancelled()) break;
          sink.add(chunk);
          have += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastNotify) > const Duration(milliseconds: 250)) {
            lastNotify = now;
            onProgress(have);
          }
        }
      } finally {
        await sink.close();
      }
      if (cancelled() || have == expectedBytes) return;
      throw const DownloadError('下载中断了，请重试（已下载的部分会保留）');
    } catch (e) {
      lastError = e;
    } finally {
      http.close(force: true);
    }
  }
  if (lastError is DownloadError) throw lastError;
  throw DownloadError('连不上下载服务器，请检查网络后重试（$lastError）');
}

/// 在后台算文件的 SHA-256（大文件不卡界面）。
Future<String> sha256OfFile(String path) => Isolate.run(() async {
  final d = await sha256.bind(File(path).openRead()).first;
  return d.toString();
});
