import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/zip_writer.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../platform/import_channel.dart';
import '../../platform/share_channel.dart';
import '../notes/obsidian_export.dart' show safeFileName;

/// 要交出去的一本书的文件：App 里的路径和导出时用的文件名（书名 - 作者.扩展名）
typedef BookFile = ({String path, String name, String mime});

/// 选中的书里本机有文件的那些，配上导出用的文件名（重名时加序号）。
/// 纸质书、其他设备同步过来还没导入的书没有文件，跳过（数量见返回值的 skipped）。
({List<BookFile> files, int skipped}) bookFilesOf(
  List<ShelfItem> chosen,
  AppPaths paths,
) {
  final files = <BookFile>[];
  final used = <String>{};
  var skipped = 0;
  for (final item in chosen) {
    final rel = item.book.filePath;
    if (rel == null || item.missingFile) {
      skipped++;
      continue;
    }
    final path = paths.abs(rel);
    final ext = p.extension(path).toLowerCase();
    final author = item.book.author?.trim() ?? '';
    final base = safeFileName(
      author.isEmpty ? item.book.title : '${item.book.title} - $author',
    );
    var name = '$base$ext';
    for (var k = 2; !used.add(name.toLowerCase()); k++) {
      name = '$base ($k)$ext';
    }
    files.add((path: path, name: name, mime: mimeOfBook(ext)));
  }
  return (files: files, skipped: skipped);
}

String mimeOfBook(String ext) => switch (ext) {
  '.epub' => 'application/epub+zip',
  '.txt' => 'text/plain',
  '.pdf' => 'application/pdf',
  '.mobi' => 'application/x-mobipocket-ebook',
  '.azw3' => 'application/vnd.amazon.mobi8-ebook',
  _ => 'application/octet-stream',
};

/// 导出到用户选的文件夹。返回导出了几本；用户取消时返回 null。
/// 安卓：系统的文件夹选择器选一个文件夹，原样复制进去。
/// iOS：系统的"存储到"面板（可以选"文件"里的任意位置、iCloud 云盘）。
Future<int?> exportBookFiles(List<BookFile> files) async {
  if (files.isEmpty) return 0;
  if (Platform.isIOS) {
    // iOS 的面板用文件本身的名字：先按导出名复制一份到临时文件夹
    final dir = await _shareDir();
    try {
      final paths = <String>[];
      for (final f in files) {
        final dest = p.join(dir.path, f.name);
        await File(f.path).copy(dest);
        paths.add(dest);
      }
      return await SharePlatform.exportFiles(paths);
    } finally {
      unawaited(_clean(dir));
    }
  }
  final tree = await ImportChannel.pickFolder();
  if (tree == null) return null;
  return SharePlatform.writeToFolder(tree, files);
}

/// 用系统分享面板发出去：一本书直接发文件，几本书打包成一个 zip（只打包不压缩，书本身已经是压缩过的）。
/// [zipName] 是打包时 zip 的文件名（不含扩展名）。
Future<void> shareBookFiles(
  List<BookFile> files, {
  required String zipName,
  required String title,
}) async {
  if (files.isEmpty) return;
  final dir = await _shareDir();
  try {
    final String path;
    final String mime;
    if (files.length == 1) {
      final f = files.single;
      path = p.join(dir.path, f.name);
      await File(f.path).copy(path);
      mime = f.mime;
    } else {
      path = p.join(dir.path, '${safeFileName(zipName)}.zip');
      final entries = [for (final f in files) (f.name, f.path)];
      // 几本书加起来可能有几百 MB：在后台 isolate 里边读边写，不卡界面
      await Isolate.run(() {
        final zip = ZipFileWriter(path);
        try {
          for (final (name, from) in entries) {
            zip.addFile(name, from);
          }
          zip.close();
        } catch (_) {
          zip.abort();
          rethrow;
        }
      });
      mime = 'application/zip';
    }
    await SharePlatform.shareFile(path, mime: mime, title: title);
  } finally {
    // iOS 上分享面板关掉后才返回，这时可以删；安卓的分享是异步的，对方 App 可能还在读，
    // 留到下次分享或导出时再清（见 _shareDir）
    if (Platform.isIOS) unawaited(_clean(dir));
  }
}

/// 分享用的临时文件夹：缓存目录下的 share/（安卓的 SharedFileProvider 只开放这个文件夹）。
/// 每次用之前清空，上次分享留下的文件不会越积越多。
Future<Directory> _shareDir() async {
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'share'));
  await _clean(dir);
  await dir.create(recursive: true);
  return dir;
}

Future<void> _clean(Directory dir) async {
  try {
    await dir.delete(recursive: true);
  } on FileSystemException {
    // 不存在，或清不掉（正在被读）就留着，下次再清
  }
}
