import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../app/zip_writer.dart';
import '../../../data/app_paths.dart';
import '../../../data/database.dart';
import '../../epub/zip_reader.dart';
import '../../notes/note_export.dart';
import '../../notes/note_links.dart';
import '../../notes/note_repository.dart';
import 'storage_usage.dart';

/// 完整备份和从备份恢复（我的 → 数据与存储）。
///
/// 备份是一个 zip，只在手机上生成、存进"下载/大备读书"，不联网：
/// - `manifest.json`：备份时间、版本、书和笔记的数量
/// - `说明.txt`：没有 App 时怎么看这些数据
/// - `data/dabeidushu.sqlite`：数据库（笔记、划线、进度、书单、设置……），SQLite 是公开格式
/// - `data/notes/`、`data/covers/`、`data/profile/`：录音、封面、头像和语录背景
/// - `大备读书笔记/`：全部笔记的 Markdown（和"导出笔记"一样，Obsidian 能直接打开）
///
/// 书的文件本身不在备份里（太大；手机里原来那份还在）。恢复后，这台手机上没有的书显示为
/// "本机还没有导入"，重新导入同一个文件就接上进度和笔记。
class BackupService {
  BackupService({required this.db, required this.paths});

  final AppDatabase db;
  final AppPaths paths;

  /// 备份格式的版本：以后格式变了加一，旧 App 遇到新格式会提示先升级
  static const formatVersion = 1;
  static const manifestName = 'manifest.json';
  static const dbEntry = 'data/${AppDatabase.fileName}';

  /// 跟着数据库一起备份的文件夹
  static const mediaDirs = [AppPaths.notesDir, AppPaths.coversDir, profileDir];

  /// 恢复时的暂存文件夹（和数据库在同一个文件夹里，换的时候是一步改名，不用再复制一遍）
  static const stagingDir = '.restore';

  // ---------------- 备份 ----------------

  /// 估算备份有多大（数据库 + 录音 + 图片），用来先看看手机空间够不够
  Future<int> estimateSize() async {
    final u = await measureStorage(paths);
    return u.database + u.voice + u.images;
  }

  /// 生成备份文件，写到 [outPath]（一个 zip）。[readme] 是放进去的说明文字。
  Future<BackupInfo> create(
    String outPath, {
    required String appVersion,
    required String Function(BackupInfo info) readme,
    DateTime? now,
  }) async {
    final t = now ?? DateTime.now();
    final work = Directory(paths.abs('.backup'));
    if (work.existsSync()) work.deleteSync(recursive: true);
    work.createSync(recursive: true);
    try {
      // 数据库的一份完整快照（SQLite 自带的 VACUUM INTO：开着数据库也能拿到一致的一份）
      final snapshot = p.join(work.path, AppDatabase.fileName);
      await db.customStatement('VACUUM INTO ?', [snapshot]);

      final info = BackupInfo(
        format: formatVersion,
        schema: AppDatabase.currentSchema,
        appVersion: appVersion,
        createdAt: t,
        books: await _count('books'),
        notes: await _count('notes'),
        voices: await _count('notes', extra: 'AND audio_path IS NOT NULL'),
      );

      // 全部笔记的 Markdown：没有 App 也能看（Obsidian 能直接打开这个文件夹）
      final repo = NoteRepository(db, paths);
      final all = await repo.watchSearch('').first;
      final vault = await collectVault(
        db: db,
        notes: all,
        everything: {for (final n in all) n.note.id: n},
        links: await NoteLinkRepository(db).activeLinks(),
        now: t,
      );

      final media = <(String, String)>[
        for (final dir in mediaDirs)
          for (final f in _files(paths.abs(dir)))
            ('data/$dir/${p.basename(f)}', f),
      ];
      final manifest = const JsonEncoder.withIndent('  ')
          .convert(info.toJson());
      final notesText = [for (final f in vault.files) (f.path, f.content)];
      final readmeText = readme(info);
      await Isolate.run(
        () => _writeZip(
          outPath,
          time: t,
          manifest: manifest,
          readme: readmeText,
          snapshot: snapshot,
          media: media,
          notes: notesText,
        ),
      );
      return info;
    } finally {
      if (work.existsSync()) work.deleteSync(recursive: true);
    }
  }

  Future<int> _count(String table, {String extra = ''}) async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS c FROM $table WHERE deleted_at IS NULL $extra',
        )
        .getSingle();
    return row.read<int>('c');
  }

  /// 文件夹里的文件（不含子文件夹、不含"."开头的临时文件），按名字排好
  static List<String> _files(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return const [];
    return [
      for (final e in d.listSync(followLinks: false))
        if (e is File && mediaName(p.basename(e.path))) e.path,
    ]..sort();
  }

  static void _writeZip(
    String outPath, {
    required DateTime time,
    required String manifest,
    required String readme,
    required String snapshot,
    required List<(String, String)> media,
    required List<(String, String)> notes,
  }) {
    final zip = ZipFileWriter(outPath, time: time);
    try {
      zip
        ..addBytes(manifestName, utf8.encode(manifest))
        ..addBytes(readmeName, utf8.encode(readme))
        ..addFile(dbEntry, snapshot);
      for (final (name, path) in media) {
        zip.addFile(name, path);
      }
      for (final (name, text) in notes) {
        zip.addBytes(name, utf8.encode(text));
      }
      zip.close();
    } catch (_) {
      zip.abort();
      final f = File(outPath);
      if (f.existsSync()) f.deleteSync();
      rethrow;
    }
  }

  static const readmeName = '说明.txt';

  // ---------------- 恢复 ----------------

  /// 读出备份里的说明；不是大备读书的备份、比这个 App 新、文件坏了时报 [BackupError]
  static Future<BackupInfo> inspect(String zipPath) =>
      Isolate.run(() => _inspect(zipPath));

  static BackupInfo _inspect(String zipPath) {
    final ZipReader zip;
    try {
      zip = ZipReader.openSync(zipPath);
    } on FormatException {
      throw const BackupError(BackupProblem.notBackup);
    } on FileSystemException {
      throw const BackupError(BackupProblem.notBackup);
    }
    try {
      final raw = zip.read(manifestName);
      if (raw == null || !zip.entries.containsKey(dbEntry)) {
        throw const BackupError(BackupProblem.notBackup);
      }
      final BackupInfo info;
      try {
        info = BackupInfo.fromJson(
          jsonDecode(utf8.decode(raw)) as Map<String, dynamic>,
        );
      } on Object {
        throw const BackupError(BackupProblem.notBackup);
      }
      if (info.format > formatVersion ||
          info.schema > AppDatabase.currentSchema) {
        throw const BackupError(BackupProblem.tooNew);
      }
      return info;
    } on FormatException {
      throw const BackupError(BackupProblem.corrupt);
    } finally {
      zip.closeSync();
    }
  }

  /// 恢复第一步（数据库还开着，现在的数据不动）：把备份解压到暂存文件夹，检查数据库没坏，
  /// 升级到现在的版本，换上这台手机自己的设备编号和同步状态。出错时暂存文件夹删掉。
  Future<BackupInfo> prepareRestore(String zipPath) async {
    final info = await inspect(zipPath);
    final stage = paths.abs(stagingDir);
    discardRestore(paths);
    Directory(stage).createSync(recursive: true);
    try {
      await Isolate.run(() => _extract(zipPath, stage));
      final staged = AppDatabase(
        NativeDatabase.createInBackground(
          File(p.join(stage, AppDatabase.fileName)),
        ),
      );
      try {
        final check = await staged.customSelect('PRAGMA quick_check').get();
        if (check.isEmpty || check.first.data.values.first != 'ok') {
          throw const BackupError(BackupProblem.corrupt);
        }
        // 第一次查询时自动升级到现在的版本（旧备份只加新表、新列，和升级 App 一样）
        await staged.customSelect('SELECT COUNT(*) FROM books').get();
        // 设备编号、同步开关、登录信息都是这台手机自己的（sync_meta），不用备份里的；
        // 备份里还没上传的改动（outbox）也不要
        final mine = await db
            .customSelect('SELECT key, value FROM sync_meta')
            .get();
        await staged.transaction(() async {
          await staged.customStatement('DELETE FROM sync_meta');
          for (final r in mine) {
            await staged.customStatement(
              'INSERT INTO sync_meta (key, value) VALUES (?, ?)',
              [r.read<String>('key'), r.read<String>('value')],
            );
          }
          await staged.customStatement('DELETE FROM outbox');
        });
      } finally {
        await staged.close();
      }
    } on BackupError {
      discardRestore(paths);
      rethrow;
    } on FormatException {
      discardRestore(paths);
      throw const BackupError(BackupProblem.corrupt);
    } on SqliteException {
      discardRestore(paths);
      throw const BackupError(BackupProblem.corrupt);
    } catch (_) {
      discardRestore(paths);
      rethrow;
    }
    return info;
  }

  static void _extract(String zipPath, String stage) {
    final zip = ZipReader.openSync(zipPath);
    try {
      zip.extractTo(dbEntry, p.join(stage, AppDatabase.fileName));
      for (final name in zip.entries.keys) {
        final rel = mediaEntry(name);
        if (rel == null) continue;
        final dest = p.join(stage, rel);
        Directory(p.dirname(dest)).createSync(recursive: true);
        zip.extractTo(name, dest, maxBytes: 512 << 20);
      }
    } finally {
      zip.closeSync();
    }
  }

  /// 恢复第二步（数据库已经关掉）：换上暂存的录音、图片，最后一步改名换上数据库。
  static void commitRestore(AppPaths paths) {
    final stage = Directory(paths.abs(stagingDir));
    final staged = File(p.join(stage.path, AppDatabase.fileName));
    if (!staged.existsSync()) {
      throw const BackupError(BackupProblem.corrupt);
    }
    // 录音、封面、头像：同名的换成备份里的，其他的不动
    for (final dir in mediaDirs) {
      final src = Directory(p.join(stage.path, dir));
      if (!src.existsSync()) continue;
      final dest = Directory(paths.abs(dir))..createSync(recursive: true);
      for (final f in src.listSync()) {
        if (f is! File) continue;
        f.renameSync(p.join(dest.path, p.basename(f.path)));
      }
    }
    // 数据库最后换：同一个文件夹里改名是一步完成的，不会出现"换了一半"
    final live = paths.abs(AppDatabase.fileName);
    for (final suffix in databaseSuffixes.skip(1)) {
      final f = File('$live$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    staged.renameSync(live);
    stage.deleteSync(recursive: true);
  }

  /// 删掉暂存文件夹（取消、出错、上次恢复到一半 App 被关掉时）
  static void discardRestore(AppPaths paths) {
    final d = Directory(paths.abs(stagingDir));
    if (d.existsSync()) d.deleteSync(recursive: true);
  }

  /// 备份里的录音、封面、头像：只认 `data/<notes|covers|profile>/<文件名>`。
  /// 文件名里不能带路径（防止"../"把文件写到别处），不认的条目直接跳过。
  @visibleForTesting
  static String? mediaEntry(String name) {
    final parts = name.split('/');
    if (parts.length != 3 || parts[0] != 'data') return null;
    if (!mediaDirs.contains(parts[1]) || !mediaName(parts[2])) return null;
    return '${parts[1]}/${parts[2]}';
  }

  /// 能放进备份的文件名：字母、数字、"_"、"-"、"."，不以"."开头，不含".."
  static bool mediaName(String name) =>
      RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]*$').hasMatch(name) &&
      !name.contains('..');
}

/// 备份里的说明（manifest.json）
class BackupInfo {
  const BackupInfo({
    required this.format,
    required this.schema,
    required this.appVersion,
    required this.createdAt,
    required this.books,
    required this.notes,
    required this.voices,
  });

  factory BackupInfo.fromJson(Map<String, dynamic> j) {
    if (j['app'] != 'dabeidushu' || j['kind'] != 'backup') {
      throw const FormatException('不是大备读书的备份');
    }
    return BackupInfo(
      format: (j['format'] as num).toInt(),
      schema: (j['schema'] as num).toInt(),
      appVersion: '${j['appVersion'] ?? ''}',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (j['createdAtMs'] as num).toInt(),
      ),
      books: (j['books'] as num?)?.toInt() ?? 0,
      notes: (j['notes'] as num?)?.toInt() ?? 0,
      voices: (j['voices'] as num?)?.toInt() ?? 0,
    );
  }

  final int format;

  /// 备份时的数据库版本
  final int schema;
  final String appVersion;
  final DateTime createdAt;
  final int books;
  final int notes;
  final int voices;

  Map<String, Object> toJson() => {
    'app': 'dabeidushu',
    'kind': 'backup',
    'format': format,
    'schema': schema,
    'appVersion': appVersion,
    'createdAt': createdAt.toIso8601String(),
    'createdAtMs': createdAt.millisecondsSinceEpoch,
    'books': books,
    'notes': notes,
    'voices': voices,
  };
}

enum BackupProblem {
  /// 选的不是大备读书的备份
  notBackup,

  /// 备份来自更新版本的大备读书
  tooNew,

  /// 文件坏了（没下载完、传输出错）
  corrupt,
}

class BackupError implements Exception {
  const BackupError(this.problem);

  final BackupProblem problem;

  @override
  String toString() => 'BackupError(${problem.name})';
}
