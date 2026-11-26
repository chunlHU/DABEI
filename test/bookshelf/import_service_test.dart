import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/import/fingerprint.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late Directory tmp;
  late BookRepository repo;
  late ImportService service;
  late AppPaths paths;
  var seq = 0;

  setUp(() {
    db = createTestDatabase();
    tmp = Directory.systemTemp.createTempSync('dabei_import_');
    paths = AppPaths(tmp.path);
    repo = BookRepository(db, paths);
    service = ImportService(
      repo: repo,
      paths: paths,
      newId: () => 'book${++seq}',
    );
  });

  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  /// 把测试样本复制成指定文件名（模拟用户手机里的文件）
  FileImportSource source(String fixture, String name) {
    final f = File(p.join(tmp.path, 'src', name))..createSync(recursive: true);
    File(fixture).copySync(f.path);
    return FileImportSource(f.path);
  }

  test('导入 TXT：识别编码，从文件名解析书名作者，文件复制进 App 私有目录', () async {
    final src = source(
      'test/fixtures/txt/std_chinese_gbk.txt',
      '《青石镇旧事》作者：林远.txt',
    );
    var lastProgress = 0;
    final r = await service.run(src, onProgress: (c, _) => lastProgress = c);

    expect(r, isA<Imported>());
    final book = (await repo.byId(r.bookId))!;
    expect(book.title, '青石镇旧事');
    expect(book.author, '林远');
    expect(book.format, 'txt');
    expect(book.encoding, 'gb18030');
    expect(book.filePath, 'books/${r.bookId}.txt');
    expect(File(paths.abs(book.filePath!)).lengthSync(), src.size);
    expect(book.fingerprint, await fingerprintOfFile(src.path));
    expect(lastProgress, src.size);
    // 没有留下临时文件
    expect(
      Directory(paths.abs('books')).listSync().map((e) => p.basename(e.path)),
      ['${r.bookId}.txt'],
    );
  });

  test('同一个文件再导入一次：提示已在书架，不会出现两本', () async {
    final a = await service.run(
      source('test/fixtures/txt/std_arabic_utf8.txt', 'a.txt'),
    );
    // 文件名不同、内容相同，也算同一本
    final b = await service.run(
      source('test/fixtures/txt/std_arabic_utf8.txt', '另一个名字.txt'),
    );
    expect(b, isA<AlreadyOnShelf>());
    expect(b.bookId, a.bookId);
    expect(await db.select(db.books).get(), hasLength(1));
  });

  test('导入 EPUB：读取书名、作者和内置封面', () async {
    final r = await service.run(
      source('test/fixtures/epub/epub3_basic.epub', 'whatever.epub'),
    );
    final book = (await repo.byId(r.bookId))!;
    expect(book.title, '云岚山记（EPUB3）');
    expect(book.author, '大备读书测试');
    expect(book.coverPath, 'covers/${r.bookId}.png');
    final cover = File(paths.abs(book.coverPath!)).readAsBytesSync();
    expect(String.fromCharCodes(cover.sublist(1, 4)), 'PNG');

    final r2 = await service.run(
      source('test/fixtures/epub/epub2_basic.epub', 'x.epub'),
    );
    expect(
      (await repo.byId(r2.bookId))!.coverPath,
      isNotNull,
    ); // EPUB 2 的 <meta name="cover">

    final r3 = await service.run(
      source('test/fixtures/epub/epub3_vertical.epub', 'y.epub'),
    );
    final noCover = (await repo.byId(r3.bookId))!;
    expect(noCover.coverPath, isNull); // 没有封面：书架显示文字封面
    expect(noCover.title, '落霞城誌（直排）');
  });

  test('删除后再导入同一个文件：恢复原来那本书（进度和笔记都保留）', () async {
    final a = await service.run(
      source('test/fixtures/txt/hui_classic.txt', 'h.txt'),
    );
    await repo.delete(a.bookId, deleteFile: true);
    expect((await repo.byId(a.bookId))!.deletedAt, isNotNull);
    expect(File(paths.abs('books/${a.bookId}.txt')).existsSync(), isFalse);

    final b = await service.run(
      source('test/fixtures/txt/hui_classic.txt', 'h.txt'),
    );
    expect(b, isA<Restored>());
    expect(b.bookId, a.bookId);
    final book = (await repo.byId(a.bookId))!;
    expect(book.deletedAt, isNull);
    expect(File(paths.abs(book.filePath!)).existsSync(), isTrue);
  });

  test('其他设备同步过来、本机没有文件的书：导入同一个文件后自动匹配', () async {
    final src = source('test/fixtures/txt/big5_traditional.txt', 'b.txt');
    await repo.insert(
      BooksCompanion.insert(
        id: 'cloud1',
        fingerprint: await fingerprintOfFile(src.path),
        format: 'txt',
        title: '雲端的書',
        fileSize: src.size,
        addedAt: 1,
        updatedAt: 1,
      ),
    );
    final shelf = await repo.watchShelf().first;
    expect(shelf.single.missingFile, isTrue);

    final r = await service.run(src);
    expect(r, isA<Restored>());
    expect(r.bookId, 'cloud1');
    expect((await repo.watchShelf().first).single.missingFile, isFalse);
  });

  test('导入失败的情况：空文件、损坏的 EPUB、不支持的格式', () async {
    await expectLater(
      service.run(source('test/fixtures/txt/empty_file.txt', 'empty.txt')),
      throwsA(isA<ImportError>()),
    );
    await expectLater(
      service.run(source('test/fixtures/txt/tiny_gbk.txt', '假的.epub')),
      throwsA(isA<ImportError>()),
    );
    final bin = File(p.join(tmp.path, 'src', 'x.doc'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([0xD0, 0xCF, 0x11, 0xE0, 0, 0, 1, 2]);
    await expectLater(
      service.run(FileImportSource(bin.path)),
      throwsA(isA<ImportError>()),
    );
    // 失败后不留下任何文件和记录
    expect(await db.select(db.books).get(), isEmpty);
    final books = Directory(paths.abs('books'));
    expect(
      books.existsSync() ? books.listSync() : const <FileSystemEntity>[],
      isEmpty,
    );
  });

  test('格式判断：没有扩展名时看内容', () {
    expect(
      detectFormat('a', Uint8List.fromList([0x50, 0x4B, 3, 4])),
      BookFormat.epub,
    );
    expect(
      detectFormat(
        'a',
        Uint8List.fromList('你好'.codeUnits.map((c) => c & 0xFF).toList()),
      ),
      BookFormat.txt,
    );
    expect(detectFormat('a.TXT', Uint8List(0)), BookFormat.txt);
    expect(detectFormat('a.bin', Uint8List.fromList([1, 0, 2])), isNull);
  });

  test('快速指纹：内容相同则相同，改一个字节就不同', () async {
    final f1 = File(p.join(tmp.path, 'f1'))
      ..writeAsBytesSync(List.generate(300000, (i) => i % 251));
    final f2 = File(p.join(tmp.path, 'f2'))
      ..writeAsBytesSync(List.generate(300000, (i) => i % 251));
    final bytes = List.generate(300000, (i) => i % 251)..[150000] = 7;
    final f3 = File(p.join(tmp.path, 'f3'))..writeAsBytesSync(bytes);
    expect(await fingerprintOfFile(f1.path), await fingerprintOfFile(f2.path));
    expect(
      await fingerprintOfFile(f1.path),
      isNot(await fingerprintOfFile(f3.path)),
    );
    expect(await fingerprintOfFile(f1.path), startsWith('v1:'));
  });
  // 超过 1 GB 不导入；手机空间不够时先拦下，不写一半
  test('超过 1 GB 的文件直接拒绝，不复制、不建记录', () async {
    final real = source('test/fixtures/txt/std_chinese_gbk.txt', '巨大.txt');
    await expectLater(
      service.run(_SizedSource(real, ImportService.maxBytes + 1)),
      throwsA(
        isA<ImportError>().having(
          (e) => e.message,
          'message',
          S.importErrorTooLarge,
        ),
      ),
    );
    expect(await db.select(db.books).get(), isEmpty);
  });

  test('手机剩余空间不够：提示清理空间，不留下半个文件', () async {
    final tight = ImportService(
      repo: repo,
      paths: paths,
      newId: () => 'book${++seq}',
      freeSpace: () async => 1 << 20, // 只剩 1 MB
    );
    await expectLater(
      tight.run(source('test/fixtures/txt/std_chinese_gbk.txt', 'a.txt')),
      throwsA(
        isA<ImportError>().having(
          (e) => e.message,
          'message',
          S.importErrorNoSpace,
        ),
      ),
    );
    expect(await db.select(db.books).get(), isEmpty);
    final books = Directory(paths.abs('books'));
    expect(
      books.existsSync() ? books.listSync() : const <FileSystemEntity>[],
      isEmpty,
    );

    // 空间够（或者读不到剩余空间）时照常导入
    final roomy = ImportService(
      repo: repo,
      paths: paths,
      newId: () => 'book${++seq}',
      freeSpace: () async => null,
    );
    final r = await roomy.run(
      source('test/fixtures/txt/std_chinese_gbk.txt', 'b.txt'),
    );
    expect(r, isA<Imported>());
  });
}

/// 假装文件很大（不真的生成 1 GB 文件）
class _SizedSource implements ImportSource {
  _SizedSource(this.inner, this.size);

  final ImportSource inner;
  @override
  final int size;
  @override
  String get name => inner.name;

  @override
  Future<Uint8List> read(int offset, int length) => inner.read(offset, length);

  @override
  Future<void> copyTo(
    String path, {
    void Function(int copied, int total)? onProgress,
  }) => inner.copyTo(path, onProgress: onProgress);
}
