import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../epub/zip_reader.dart';

/// 压缩包里能导入的书（和导入书籍支持的格式一样）
const archiveBookExtensions = {
  '.txt',
  '.epub',
  '.pdf',
  '.mobi',
  '.azw3',
  '.azw',
  '.prc',
};

enum ArchiveKind {
  /// zip：自己读（见 [ZipReader]），一本一本解出来导入
  zip,

  /// RAR、7z、tar.gz 等：不支持。RAR 的解压算法不是宽松协议，7z 要另写解码器
  unsupported,
}

/// 从本机选中的文件是不是压缩包（按扩展名，RAR / 7z 再看文件头）。
/// 只认 `.zip`：EPUB 本身也是 zip，没有扩展名的 zip 照旧按 EPUB 试。
ArchiveKind? archiveKindOf(String name, Uint8List head) {
  final ext = p.extension(name).toLowerCase();
  if (ext == '.zip') return ArchiveKind.zip;
  const others = {'.rar', '.7z', '.tar', '.gz', '.tgz', '.bz2', '.xz', '.cbr'};
  if (others.contains(ext)) return ArchiveKind.unsupported;
  bool starts(List<int> magic) =>
      head.length >= magic.length &&
      [for (var i = 0; i < magic.length; i++) head[i]].join(',') ==
          magic.join(',');
  // "Rar!"、7z 的文件头：扩展名改过的也认出来，免得被当成 TXT 导入一堆乱码
  if (starts(const [0x52, 0x61, 0x72, 0x21]) ||
      starts(const [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])) {
    return ArchiveKind.unsupported;
  }
  return null;
}

/// zip 里的书：子文件夹里的也算；跳过 macOS 打包带的 `__MACOSX/`、`._xxx` 和隐藏文件。
/// 按路径排好（文件名里的数字按大小比，"第2册"排在"第10册"前面）。
List<ZipEntry> booksInZip(ZipReader zip) {
  final books = [
    for (final e in zip.entries.values)
      if (_isBook(e.name)) e,
  ]..sort((a, b) => naturalCompare(a.name, b.name));
  return books;
}

bool _isBook(String path) {
  final parts = path.split(RegExp(r'[/\\]'));
  if (parts.any((s) => s == '__MACOSX')) return false;
  final base = parts.last;
  if (base.isEmpty || base.startsWith('.')) return false;
  return archiveBookExtensions.contains(p.extension(base).toLowerCase());
}

/// 压缩包里一本书的文件名（去掉文件夹）
String archiveEntryBaseName(String path) => path.split(RegExp(r'[/\\]')).last;

/// 字符串比较，连续的数字按数值比
int naturalCompare(String a, String b) {
  final ra = RegExp(r'\d+|\D+');
  final xa = ra.allMatches(a).map((m) => m[0]!).toList();
  final xb = ra.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < xa.length && i < xb.length; i++) {
    final s = xa[i], t = xb[i];
    final ns = int.tryParse(s), nt = int.tryParse(t);
    final c = ns != null && nt != null && ns != nt
        ? ns.compareTo(nt)
        : s.compareTo(t);
    if (c != 0) return c;
  }
  return xa.length.compareTo(xb.length);
}

/// 把 zip 里的一个条目解到 [dest]：在后台 isolate 里做（几百 MB 的 PDF 解压要好几秒，不卡界面）。
/// 解出来超过 [maxBytes]、CRC 不对时抛 [FormatException]，[dest] 已删掉。
Future<void> extractZipEntry(
  String zipPath,
  String name,
  String dest, {
  required int maxBytes,
}) => Isolate.run(() {
  final zip = ZipReader.openSync(zipPath);
  try {
    zip.extractTo(name, dest, maxBytes: maxBytes);
  } catch (_) {
    try {
      File(dest).deleteSync();
    } catch (_) {}
    rethrow;
  } finally {
    zip.closeSync();
  }
});
