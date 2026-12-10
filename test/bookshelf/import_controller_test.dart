import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/bookshelf/import/import_controller.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_app.dart';
import '../helpers/zip_builder.dart';

void main() {
  late TestApp app;
  late ProviderContainer container;

  setUp(() {
    app = TestApp();
    container = ProviderContainer(overrides: app.overrides);
  });
  tearDown(() async {
    container.dispose();
    await app.close();
  });

  ({String name, Future<ImportSource> Function() open}) src(
    String fixture,
    String name,
  ) {
    final f = File(p.join(app.dir.path, 'src', name))
      ..createSync(recursive: true);
    File(fixture).copySync(f.path);
    return (name: name, open: () async => FileImportSource(f.path));
  }

  ImportController controller() =>
      container.read(importControllerProvider.notifier);
  ImportNotice? notice() => container.read(importControllerProvider).notice;

  test('一次导入多本：全部入库，最后给出汇总提示和"可以删除原文件"的提示', () async {
    final progress = <double?>[];
    container.listen(importControllerProvider, (_, s) {
      for (final t in s.tasks) {
        progress.add(t.progress);
      }
    });
    await controller().importSources([
      src('test/fixtures/txt/std_arabic_utf8.txt', '《青石镇旧事》作者：林远.txt'),
      src('test/fixtures/epub/epub3_basic.epub', 'b.epub'),
      src('test/fixtures/txt/tiny_gbk.txt', 'c.txt'),
    ]);
    expect(await app.db.select(app.db.books).get(), hasLength(3));
    expect(notice()!.text, startsWith(S.importDoneMany(3, 0, 0)));
    expect(notice()!.text, contains(S.importHintDeleteOriginal));
    expect(notice()!.openBookId, isNull);
    expect(container.read(importControllerProvider).tasks, isEmpty);
    expect(progress.whereType<double>(), isNotEmpty);
  });

  test('新导入的 PDF 列在提示里（导入后问是书籍还是文献），其他格式不问', () async {
    final pdf = File(p.join(app.dir.path, 'src', '某篇论文.pdf'))
      ..createSync(recursive: true)
      ..writeAsStringSync('%PDF-1.4\n%%EOF\n');
    await controller().importSources([
      (name: '某篇论文.pdf', open: () async => FileImportSource(pdf.path)),
      src('test/fixtures/epub/epub3_basic.epub', 'b.epub'),
    ]);
    final n = notice()!;
    expect(n.newPdfs, hasLength(1));
    expect(n.newPdfs.single.$2, '某篇论文');
    final row = await (app.db.select(
      app.db.books,
    )..where((b) => b.id.equals(n.newPdfs.single.$1))).getSingle();
    expect(row.format, 'pdf');
    expect(row.kind, isNull, reason: '没回答前按书籍算');
  });

  test('"用其他应用打开"一个已在书架的文件：提示已在书架，并直接打开', () async {
    await controller().importSources([
      src('test/fixtures/txt/hui_classic.txt', 'a.txt'),
    ]);
    final first = notice()!;
    expect(first.text, startsWith(S.importDoneOne('a')));

    await controller().importSources([
      src('test/fixtures/txt/hui_classic.txt', 'a.txt'),
    ], openWhenDone: true);
    final second = notice()!;
    expect(second.text, S.importAlreadyOnShelf('a'));
    expect(second.openBookId, isNotNull);
    // "可以删除原文件"只提示一次
    expect(second.text, isNot(contains(S.importHintDeleteOriginal)));
  });

  test('失败的文件给出原因，不影响其他文件', () async {
    await controller().importSources([
      src('test/fixtures/txt/empty_file.txt', '空的.txt'),
      src('test/fixtures/txt/std_chinese_gbk.txt', '好的.txt'),
    ]);
    expect(notice()!.text, contains(S.importDoneMany(1, 0, 1)));
    expect(notice()!.text, contains('《空的》${S.importErrorEmpty}'));
    expect(await app.db.select(app.db.books).get(), hasLength(1));
  });

  test('Wi-Fi 传书收到的临时文件：导入后删掉，失败的也删', () async {
    final dir = Directory(p.join(app.dir.path, 'import_tmp', 'wifi'))
      ..createSync(recursive: true);
    final good = p.join(dir.path, '1_好书.txt');
    File('test/fixtures/txt/std_chinese_gbk.txt').copySync(good);
    final bad = p.join(dir.path, '2_空的.txt');
    File(bad).writeAsStringSync('');
    await controller().importTempFiles([
      (path: good, name: '好书.txt'),
      (path: bad, name: '空的.txt'),
    ]);
    expect(await app.db.select(app.db.books).get(), hasLength(1));
    expect(File(good).existsSync(), isFalse);
    expect(File(bad).existsSync(), isFalse);
  });

  group('压缩包', () {
    ({String name, Future<ImportSource> Function() open}) zipSrc(
      String name,
      List<RawZipEntry> entries,
    ) {
      final f = File(p.join(app.dir.path, 'src', name))
        ..createSync(recursive: true)
        ..writeAsBytesSync(buildRawZip(entries));
      return (name: name, open: () async => FileImportSource(f.path));
    }

    List<int> bytes(String fixture) => File(fixture).readAsBytesSync();

    test('zip 里的书都导入（子文件夹也算），跳过 __MACOSX、隐藏文件和不是书的文件', () async {
      await controller().importSources([
        zipSrc('十本书.zip', [
          RawZipEntry(
            utf8.encode('小说/《青石镇旧事》作者：林远.txt'),
            bytes('test/fixtures/txt/std_arabic_utf8.txt'),
          ),
          RawZipEntry(
            utf8.encode('b.epub'),
            bytes('test/fixtures/epub/epub3_basic.epub'),
          ),
          // GBK 文件名（中文 Windows 打的包）
          RawZipEntry(const [
            202, 233, 47, 199, 224, 202, 175, 213, 242, 190, 201, 202, 194, //
            46, 116, 120, 116,
          ], bytes('test/fixtures/txt/tiny_gbk.txt')),
          RawZipEntry(utf8.encode('__MACOSX/._b.epub'), [0, 1, 2]),
          RawZipEntry(utf8.encode('小说/.DS_Store'), [0, 1, 2]),
          RawZipEntry(utf8.encode('说明.jpg'), [0xFF, 0xD8]),
        ]),
      ]);
      final books = await app.db.select(app.db.books).get();
      expect(books, hasLength(3));
      // 一本 UTF-8 文件名、一本 GBK 文件名，书名都认对了
      expect(books.where((b) => b.title == '青石镇旧事'), hasLength(2));
      expect(notice()!.text, startsWith(S.importDoneMany(3, 0, 0)));
      // 临时解出来的文件都删掉了
      final tmp = Directory(p.join(app.dir.path, 'import_tmp'));
      expect(
        tmp.existsSync() ? tmp.listSync() : const <FileSystemEntity>[],
        isEmpty,
      );
    });

    test('有密码的那本记成失败，其余照常导入', () async {
      await controller().importSources([
        zipSrc('a.zip', [
          RawZipEntry(utf8.encode('锁着.txt'), [1, 2, 3], flags: 1),
          RawZipEntry(
            utf8.encode('好的.txt'),
            bytes('test/fixtures/txt/tiny_gbk.txt'),
          ),
        ]),
      ]);
      expect(await app.db.select(app.db.books).get(), hasLength(1));
      expect(notice()!.text, startsWith(S.importDoneMany(1, 0, 1)));
      expect(notice()!.text, contains('《锁着》${S.importErrorArchivePassword}'));
    });

    test('没有书的 zip、坏的 zip、RAR / 7z：给出对应的提示', () async {
      await controller().importSources([
        zipSrc('空.zip', [
          RawZipEntry(utf8.encode('a.jpg'), [1]),
        ]),
      ]);
      expect(notice()!.text, contains(S.importErrorArchiveEmpty));

      final broken = File(p.join(app.dir.path, 'src', '坏.zip'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(100, 7));
      await controller().importSources([
        (name: '坏.zip', open: () async => FileImportSource(broken.path)),
      ]);
      expect(notice()!.text, contains(S.importErrorArchiveBroken));

      final rar = File(p.join(app.dir.path, 'src', 'x.dat'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0, 9, 9]);
      await controller().importSources([
        (name: '书.rar', open: () async => FileImportSource(rar.path)),
        (name: 'x.dat', open: () async => FileImportSource(rar.path)),
      ]);
      expect(
        RegExp(S.importErrorArchiveFormat).allMatches(notice()!.text),
        hasLength(2),
        reason: '扩展名改过的 RAR 按文件头也认出来',
      );
      expect(await app.db.select(app.db.books).get(), isEmpty);
    });
  });
}
