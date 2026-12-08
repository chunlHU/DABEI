import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../../../data/app_paths.dart';
import '../../../data/database.dart';
import '../../../data/update_guard.dart';

/// App 私有文件夹里各类数据占的空间（我的 → 数据与存储）。
class StorageUsage {
  const StorageUsage({
    required this.books,
    required this.bookFiles,
    required this.database,
    required this.voice,
    required this.voiceFiles,
    required this.images,
    required this.fonts,
  });

  /// 导入的书（books/）
  final int books;
  final int bookFiles;

  /// 笔记、划线、进度、书单、设置（数据库文件）
  final int database;

  /// 语音笔记的录音、文字笔记合成的语音（notes/）
  final int voice;
  final int voiceFiles;

  /// 封面、头像、语录背景（covers/、profile/）
  final int images;

  /// 下载的正文字体（fonts/）
  final int fonts;

  int get total => books + database + voice + images + fonts;
}

/// 统计各类数据的大小（在后台 isolate 里遍历文件夹，不卡界面）
Future<StorageUsage> measureStorage(AppPaths paths) {
  final base = paths.base;
  return Isolate.run(() => measureStorageSync(base));
}

StorageUsage measureStorageSync(String base) {
  final (books, bookFiles) = _dir(p.join(base, AppPaths.booksDir));
  // notes/ 里的 .png 是 PDF 摘录、涂鸦的截图：算在图片里，录音的条数不数它们
  bool isImage(String path) => path.endsWith('.png');
  final (voice, voiceFiles) = _dir(
    p.join(base, AppPaths.notesDir),
    skip: isImage,
  );
  final (noteImages, _) = _dir(p.join(base, AppPaths.notesDir), only: isImage);
  final (covers, _) = _dir(p.join(base, AppPaths.coversDir));
  final (profile, _) = _dir(p.join(base, profileDir));
  final (fonts, _) = _dir(p.join(base, 'fonts'));
  // 升级前自动复制的数据库也算在"笔记、进度和设置"里
  var (db, _) = _dir(p.join(base, UpdateGuard.dir));
  for (final suffix in databaseSuffixes) {
    final f = File(p.join(base, '${AppDatabase.fileName}$suffix'));
    if (f.existsSync()) db += f.lengthSync();
  }
  return StorageUsage(
    books: books,
    bookFiles: bookFiles,
    database: db,
    voice: voice,
    voiceFiles: voiceFiles,
    images: covers + profile + noteImages,
    fonts: fonts,
  );
}

/// 头像、语录背景所在的文件夹（我的形象、书架语录）
const profileDir = 'profile';

/// 数据库文件和它旁边 SQLite 的临时文件
const databaseSuffixes = ['', '-journal', '-wal', '-shm'];

/// 文件夹里（含子文件夹）所有文件的总大小和个数；以"."开头的临时文件不算个数
(int, int) _dir(
  String path, {
  bool Function(String path)? skip,
  bool Function(String path)? only,
}) {
  final d = Directory(path);
  if (!d.existsSync()) return (0, 0);
  var size = 0;
  var count = 0;
  for (final e in d.listSync(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    if (skip != null && skip(e.path)) continue;
    if (only != null && !only(e.path)) continue;
    try {
      size += e.lengthSync();
      if (!p.basename(e.path).startsWith('.')) count++;
    } on FileSystemException {
      // 统计途中被删掉的文件：不算
    }
  }
  return (size, count);
}
