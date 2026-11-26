import 'dart:io';

import 'package:path/path.dart' as p;

import 'database.dart';

/// 新版本第一次启动时、打开数据库之前，先把数据库复制一份。
///
/// 覆盖安装不会动 App 里的数据，新版本只会在第一次打开数据库时按需升级表结构（只加不删）。
/// 万一某次升级有问题，这份复制还在，可以找回升级前的笔记和进度。只保留最近 [keep] 份。
abstract final class UpdateGuard {
  /// 记录"上次运行的构建号"的文件
  static const marker = '.app_build';

  /// 复制出来的数据库放在这里
  static const dir = 'pre_update';

  static const keep = 2;

  /// [base] 是 App 私有文件夹，[build] 是现在的构建号。出任何错都不影响启动。
  static void run(String base, int build) {
    try {
      final markerFile = File(p.join(base, marker));
      final last = markerFile.existsSync()
          ? int.tryParse(markerFile.readAsStringSync().trim())
          : null;
      final db = File(p.join(base, AppDatabase.fileName));
      if (db.existsSync() && (last == null || last < build)) {
        final d = Directory(p.join(base, dir))..createSync(recursive: true);
        final name = 'dabeidushu-${last ?? 0}-to-$build.sqlite';
        db.copySync(p.join(d.path, name));
        _prune(d);
      }
      if (last != build) markerFile.writeAsStringSync('$build');
    } on FileSystemException {
      // 空间不够等：这次不复制，照常启动
    }
  }

  /// 只留最新的 [keep] 份
  static void _prune(Directory d) {
    final files = d.listSync().whereType<File>().toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final f in files.skip(keep)) {
      f.deleteSync();
    }
  }
}
