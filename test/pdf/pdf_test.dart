import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:dabeidushu/features/pdf/pdf_reader_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

/// PDF 简化版：导入、记住页码、打开翻页（原生渲染用假的通道代替）。
void main() {
  group('导入和页码', () {
    late AppDatabase db;
    late Directory tmp;
    late BookRepository repo;
    late AppPaths paths;

    setUp(() {
      db = createTestDatabase();
      tmp = Directory.systemTemp.createTempSync('dabei_pdf_');
      paths = AppPaths(tmp.path);
      repo = BookRepository(db, paths);
    });
    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    FileImportSource src(String name) {
      final f = File(p.join(tmp.path, 'src', name))
        ..createSync(recursive: true);
      f.writeAsBytesSync([...'%PDF-1.4\n'.codeUnits, ...List.filled(64, 32)]);
      return FileImportSource(f.path);
    }

    test('导入 PDF：原样存进书架（格式 pdf），书名作者来自文件名，第一页做封面', () async {
      final service = ImportService(
        repo: repo,
        paths: paths,
        newId: () => 'p1',
        pdfCover: (_) async => Uint8List.fromList([1, 2, 3]),
      );
      final r = await service.run(src('《青石镇旧事》作者：林远.pdf'));
      final book = (await repo.byId(r.bookId))!;
      expect(book.format, 'pdf');
      expect(book.title, '青石镇旧事');
      expect(book.author, '林远');
      expect(book.filePath, 'books/p1.pdf');
      expect(book.coverPath, 'covers/p1.png');
      expect(File(paths.abs(book.coverPath!)).readAsBytesSync(), [1, 2, 3]);
    });

    test('没有扩展名按文件头认出 PDF；做不出封面时用文字封面', () async {
      expect(
        detectFormat('noext', Uint8List.fromList('%PDF-1.7'.codeUnits)),
        BookFormat.pdf,
      );
      final service = ImportService(
        repo: repo,
        paths: paths,
        newId: () => 'p2',
      );
      final r = await service.run(src('说明书.pdf'));
      final book = (await repo.byId(r.bookId))!;
      expect(book.format, 'pdf');
      expect(book.coverPath, isNull);
    });

    test('记住读到第几页；进度 = 第几页 / 总页数', () async {
      await db
          .into(db.books)
          .insert(
            BooksCompanion.insert(
              id: 'b',
              fingerprint: 'fp',
              format: 'pdf',
              title: 't',
              fileSize: 1,
              addedAt: 1,
              updatedAt: 1,
            ),
          );
      expect(await repo.loadPdfPage('b'), isNull);
      await repo.savePdfPage('b', 4, 10);
      expect(await repo.loadPdfPage('b'), 4);
      final row = await db.select(db.progress).getSingle();
      expect(row.percent, 0.5);
      expect(
        await repo.loadLocation('b'),
        isNull,
        reason: 'PDF 的页码不当成 TXT / EPUB 的位置',
      );
    });
  });

  group('阅读页', () {
    late TestApp app;
    final calls = <MethodCall>[];
    const channel = MethodChannel('dabeidushu/pdf');

    setUp(() {
      app = TestApp();
      calls.clear();
    });
    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await app.close();
    });

    void fakePdf({int pages = 3, String? error}) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            switch (call.method) {
              case 'open':
                if (error != null) throw PlatformException(code: error);
                return {
                  'id': 1,
                  'widths': List.filled(pages, 600),
                  'heights': List.filled(pages, 800),
                };
              case 'render':
                final w = (call.arguments as Map)['width'] as int;
                final h = w * 4 ~/ 3;
                return {
                  'width': w,
                  'height': h,
                  'pixels': Uint8List(w * h * 4),
                };
            }
            return null;
          });
    }

    Future<void> open(WidgetTester tester) async {
      await app.addBook('p', '说明书', format: 'pdf');
      final book = await app.db.select(app.db.books).getSingle();
      await tester.pumpWidget(
        ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(home: PdfReaderView(book: book)),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    testWidgets('打开显示第一页和页码；点右边翻到下一页并记住；点中间呼出菜单（页码、进度条）', (tester) async {
      fakePdf();
      await open(tester);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(calls.map((c) => c.method), containsAll(['open', 'render']));

      final size = tester.getSize(find.byType(PdfReaderView));
      await tester.tapAt(Offset(size.width * 0.9, size.height / 2));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      // 记住页码（停一会儿才保存）
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(await BookRepository(app.db, app.paths).loadPdfPage('p'), 1);

      // 中间点一下：等一下确认不是双击，再呼出菜单
      await tester.tapAt(Offset(size.width / 2, size.height / 2));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('第 2 / 3 页'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);

      await app.unmount(tester);
      expect(calls.last.method, 'close');
    });

    testWidgets('有密码的 PDF：提示打不开，可以返回', (tester) async {
      fakePdf(error: 'password');
      await open(tester);
      expect(find.text('这个 PDF 设了打开密码，暂时打不开'), findsOneWidget);
      expect(find.bySemanticsLabel('返回'), findsOneWidget);
      await app.unmount(tester);
    });
  });
}
