import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/bookshelf/import/import_controller.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_app.dart';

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
}
