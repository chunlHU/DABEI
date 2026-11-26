import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/zip_writer.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/device_id.dart';
import 'package:dabeidushu/features/epub/zip_reader.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/settings/data_storage/backup_service.dart';
import 'package:dabeidushu/features/settings/data_storage/storage_usage.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// 完整备份和从备份恢复

const _anchor = NoteAnchor(
  start: ParaPosition(10, 0, 20),
  end: ParaPosition(10, 8, 20),
);

/// 一台"手机"：App 私有文件夹 + 里面的数据库文件
class _Phone {
  _Phone(String name)
    : dir = Directory.systemTemp.createTempSync('dabei_$name') {
    open();
  }

  final Directory dir;
  late AppDatabase db;

  AppPaths get paths => AppPaths(dir.path);

  void open() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(
      NativeDatabase(File(p.join(dir.path, AppDatabase.fileName))),
    );
  }

  File file(String rel) => File(paths.abs(rel));

  Future<String> deviceId() => ensureDeviceId(db);

  void dispose() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

String _readme(BackupInfo i) => '说明：${i.notes} 条笔记';

void main() {
  late _Phone a;
  late _Phone b;
  late Directory out;

  setUp(() async {
    a = _Phone('a');
    b = _Phone('b');
    out = Directory.systemTemp.createTempSync('dabei_backup_out');
    // 手机 A：一本书（文件在）、一条文字笔记、一条语音笔记、封面、头像
    a.file('books/b1.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('正文');
    a.file('covers/b1.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    a.file('profile/avatar_1')
      ..createSync(recursive: true)
      ..writeAsBytesSync([4, 5]);
    await a.db
        .into(a.db.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            fingerprint: 'fp1',
            format: 'txt',
            title: '青石镇旧事',
            author: const Value('林远'),
            fileSize: 6,
            addedAt: 1,
            updatedAt: 1,
            filePath: const Value('books/b1.txt'),
            coverPath: const Value('covers/b1.png'),
          ),
        );
    final repo = NoteRepository(a.db, a.paths);
    await repo.add(
      id: 'n1',
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '石桥下的水',
      body: '写得真安静',
    );
    final audio = repo.audioPathFor('n2');
    a.file(audio)
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(1000, 7));
    await repo.add(
      id: 'n2',
      bookId: 'b1',
      kind: NoteKind.voice,
      anchor: _anchor,
      quote: '月亮升起来',
      audioPath: audio,
      audioMs: 3000,
    );
  });

  tearDown(() async {
    await a.db.closeOnce();
    await b.db.closeOnce();
    a.dispose();
    b.dispose();
    out.deleteSync(recursive: true);
  });

  test('备份：数据库快照、录音、图片、说明和全部笔记的 Markdown 都在一个 zip 里', () async {
    final zipPath = p.join(out.path, 'backup.zip');
    final info = await BackupService(
      db: a.db,
      paths: a.paths,
    ).create(zipPath, appVersion: '0.1.0', readme: _readme);
    expect(info.books, 1);
    expect(info.notes, 2);
    expect(info.voices, 1);

    final zip = ZipReader.openSync(zipPath);
    addTearDown(zip.closeSync);
    final names = zip.entries.keys.toSet();
    expect(
      names,
      containsAll([
        'manifest.json',
        '说明.txt',
        'data/dabeidushu.sqlite',
        'data/notes/n2.m4a',
        'data/covers/b1.png',
        'data/profile/avatar_1',
      ]),
    );
    expect(
      names.any((n) => n.startsWith('data/books')),
      isFalse,
      reason: '书的文件不进备份',
    );
    final manifest = jsonDecode(
      utf8.decode(zip.read('manifest.json')!),
    ) as Map<String, dynamic>;
    expect(manifest['app'], 'dabeidushu');
    expect(manifest['schema'], AppDatabase.currentSchema);
    expect(utf8.decode(zip.read('说明.txt')!), '说明：2 条笔记');
    // Markdown：没有 App 也能看
    final md = [
      for (final n in names)
        if (n.endsWith('.md')) utf8.decode(zip.read(n)!),
    ].join('\n');
    expect(md, contains('石桥下的水'));
    expect(md, contains('写得真安静'));
    expect(md, contains('青石镇旧事'));
    // 录音原样
    expect(zip.read('data/notes/n2.m4a'), List.filled(1000, 7));
  });

  test('换到新手机恢复：笔记、录音、封面回来；设备编号用新手机自己的；书的文件要重新导入', () async {
    final zipPath = p.join(out.path, 'backup.zip');
    await BackupService(
      db: a.db,
      paths: a.paths,
    ).create(zipPath, appVersion: '0.1.0', readme: _readme);

    final idB = await b.deviceId();
    expect(idB, isNot(await a.deviceId()));
    final info = await BackupService(
      db: b.db,
      paths: b.paths,
    ).prepareRestore(zipPath);
    expect(info.notes, 2);
    // 第一步不动现在的数据
    expect(await b.db.select(b.db.notes).get(), isEmpty);

    await b.db.closeOnce();
    BackupService.commitRestore(b.paths);
    b.open();

    final notes = await NoteRepository(b.db, b.paths).watchSearch('').first;
    expect({for (final n in notes) n.note.id}, {'n1', 'n2'});
    expect(b.file('notes/n2.m4a').readAsBytesSync(), List.filled(1000, 7));
    expect(b.file('covers/b1.png').existsSync(), isTrue);
    expect(b.file('profile/avatar_1').existsSync(), isTrue);
    expect(await b.deviceId(), idB, reason: '设备编号是这台手机自己的');
    expect(await b.db.select(b.db.outbox).get(), isEmpty);
    expect(Directory(b.paths.abs('.restore')).existsSync(), isFalse);
    // 书架上有这本书，但这台手机上没有文件：显示"本机还没有导入"，重新导入同一个文件就接上
    final book = (await b.db.select(b.db.books).get()).single;
    expect(book.title, '青石镇旧事');
    expect(b.file(book.filePath!).existsSync(), isFalse);
  });

  test('同一台手机恢复旧备份：备份之后加的笔记没有了，书的文件还在', () async {
    final zipPath = p.join(out.path, 'backup.zip');
    final service = BackupService(db: a.db, paths: a.paths);
    await service.create(zipPath, appVersion: '0.1.0', readme: _readme);
    final repo = NoteRepository(a.db, a.paths);
    await repo.add(
      id: 'n3',
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '备份之后写的',
    );
    await repo.delete('n1');

    await service.prepareRestore(zipPath);
    await a.db.closeOnce();
    BackupService.commitRestore(a.paths);
    a.open();

    final ids = {
      for (final n in await NoteRepository(a.db, a.paths).watchSearch('').first)
        n.note.id,
    };
    expect(ids, {'n1', 'n2'});
    expect(a.file('books/b1.txt').readAsStringSync(), '正文');
  });

  test('不是备份、比 App 新、文件坏了：给出原因，现在的数据不动', () async {
    Future<BackupProblem?> problem(String path) async {
      try {
        await BackupService(db: b.db, paths: b.paths).prepareRestore(path);
        return null;
      } on BackupError catch (e) {
        return e.problem;
      }
    }

    // 随便一个文件
    final txt = File(p.join(out.path, 'a.txt'))..writeAsStringSync('你好');
    expect(await problem(txt.path), BackupProblem.notBackup);
    // 别的 zip（比如导出的笔记）
    final other = File(p.join(out.path, 'notes.zip'))
      ..writeAsBytesSync(zipFiles({'大备读书笔记/a.md': utf8.encode('# a')}));
    expect(await problem(other.path), BackupProblem.notBackup);

    // 新版本 App 做的备份
    final zipPath = p.join(out.path, 'backup.zip');
    await BackupService(
      db: a.db,
      paths: a.paths,
    ).create(zipPath, appVersion: '0.1.0', readme: _readme);
    final good = ZipReader.openSync(zipPath);
    final entries = <String, List<int>>{
      for (final n in good.entries.keys) n: good.read(n)!,
    };
    good.closeSync();
    final m = jsonDecode(
      utf8.decode(entries['manifest.json']!),
    ) as Map<String, dynamic>;
    m['schema'] = AppDatabase.currentSchema + 1;
    final newer = File(p.join(out.path, 'newer.zip'))
      ..writeAsBytesSync(
        zipFiles({...entries, 'manifest.json': utf8.encode(jsonEncode(m))}),
      );
    expect(await problem(newer.path), BackupProblem.tooNew);

    // 数据库那一项坏了（传输出错）：CRC 对不上
    final db = entries['data/dabeidushu.sqlite']!.toList();
    db[db.length ~/ 2] ^= 0xFF;
    final broken = File(p.join(out.path, 'broken.zip'))
      ..writeAsBytesSync(zipFiles({...entries, 'data/dabeidushu.sqlite': db}));
    // zipFiles 会按坏掉的内容重新算 CRC，所以再把目录里的 CRC 改回原来的
    final bytes = broken.readAsBytesSync();
    final good2 = zipFiles(entries);
    _copyCrc(from: good2, to: bytes, name: 'data/dabeidushu.sqlite');
    broken.writeAsBytesSync(bytes);
    expect(await problem(broken.path), BackupProblem.corrupt);

    // 都没动现在的数据，也没留下暂存文件夹
    expect(Directory(b.paths.abs('.restore')).existsSync(), isFalse);
    expect(await b.db.select(b.db.books).get(), isEmpty);
  });

  test('备份里的文件名不能带路径（"../" 写到别处）', () {
    expect(BackupService.mediaEntry('data/notes/n1.m4a'), 'notes/n1.m4a');
    expect(BackupService.mediaEntry('data/covers/b1.png'), 'covers/b1.png');
    expect(
      BackupService.mediaEntry('data/profile/avatar_1'),
      'profile/avatar_1',
    );
    for (final bad in [
      'data/notes/../../evil',
      'data/notes/..',
      'data/../notes/x',
      'data/books/b1.txt',
      'data/notes/a/b.m4a',
      'data/notes/.hidden',
      'notes/n1.m4a',
      r'data/notes/..\evil',
      'data/dabeidushu.sqlite',
    ]) {
      expect(BackupService.mediaEntry(bad), isNull, reason: bad);
    }
  });

  test('占用空间：书、数据库、录音、图片分开算', () async {
    final u = await measureStorage(a.paths);
    expect(u.books, 6);
    expect(u.bookFiles, 1);
    expect(u.voice, 1000);
    expect(u.voiceFiles, 1);
    expect(u.images, 5);
    expect(u.database, greaterThan(0));
    expect(u.total, u.books + u.database + u.voice + u.images + u.fonts);
  });
}

/// 把 [from] 里 [name] 这一项的 CRC 抄到 [to] 的中央目录里
void _copyCrc({
  required List<int> from,
  required List<int> to,
  required String name,
}) {
  int crcAt(List<int> zip) {
    final n = utf8.encode(name);
    for (var i = 0; i + 46 < zip.length; i++) {
      if (zip[i] == 0x50 &&
          zip[i + 1] == 0x4b &&
          zip[i + 2] == 1 &&
          zip[i + 3] == 2) {
        final len = zip[i + 28] | (zip[i + 29] << 8);
        if (len == n.length &&
            utf8.decode(zip.sublist(i + 46, i + 46 + len)) == name) {
          return i + 16;
        }
      }
    }
    throw StateError('找不到 $name');
  }

  final f = crcAt(from);
  final t = crcAt(to);
  for (var k = 0; k < 4; k++) {
    to[t + k] = from[f + k];
  }
}
