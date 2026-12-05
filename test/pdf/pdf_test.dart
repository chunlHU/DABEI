import 'dart:io';

import 'package:dabeidushu/app/feature_flags.dart';
import 'package:dabeidushu/app/strings.dart';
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
                return {'width': w, 'height': h, 'pixels': _page(w, h)};
              case 'renderRegion':
                final w = (call.arguments as Map)['width'] as int;
                return {
                  'width': w,
                  'height': w ~/ 2,
                  'pixels': Uint8List(w * (w ~/ 2) * 4)
                    ..fillRange(0, w * (w ~/ 2) * 4, 255),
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
      expect(find.text(S.pdfModeCards), findsNothing, reason: '卡片阅读暂不提供');

      await app.unmount(tester);
      expect(calls.last.method, 'close');
    });

    testWidgets('卡片阅读：菜单里换成"卡片"，页面切成卡片；卡片下面记笔记记在这张卡上；下次打开还是卡片', (tester) async {
      FeatureFlags.pdfCards = true;
      addTearDown(() => FeatureFlags.pdfCards = false);
      fakePdf();
      await open(tester);
      final size = tester.getSize(find.byType(PdfReaderView));
      Future<void> settle() async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      }

      await tester.tapAt(Offset(size.width / 2, size.height / 2));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('卡片'));
      await settle();
      expect(find.text('第 1 页'), findsOneWidget);
      // 假页面上有两段字：每页切成两张卡，每张下面一个笔记框（屏幕上放得下不止一页）
      expect(find.byType(TextField), findsAtLeastNWidgets(2));
      final layout = find.byWidgetPredicate(
        (w) => w is Text && w.data == '第 2 页',
      );
      expect(layout, findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(TextField).at(1)).dy,
        lessThan(tester.getTopLeft(layout).dy),
        reason: '第 1 页有两张卡',
      );

      await tester.enterText(find.byType(TextField).first, '这一段要再看一遍');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle();
      final notes = await app.db.select(app.db.notes).get();
      expect(notes.single.body, '这一段要再看一遍');
      expect(notes.single.locator, contains('"t":"pdf"'));
      expect(find.text('这一段要再看一遍'), findsOneWidget, reason: '笔记显示在卡片下面');
      expect(
        await BookRepository(app.db, app.paths).getSetting('pdf.mode.p'),
        'cards',
      );
      await app.unmount(tester);
      await tester.pump(const Duration(seconds: 3));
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

/// 假的页面：白底，上下两段"字"（一段四行，段间空一大块）
Uint8List _page(int w, int h) {
  final px = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
  void bar(double l, double t, double r, double b) {
    for (var y = (t * h).round(); y < (b * h).round(); y++) {
      for (var x = (l * w).round(); x < (r * w).round(); x++) {
        final i = (y * w + x) * 4;
        px[i] = px[i + 1] = px[i + 2] = 20;
      }
    }
  }

  for (final top in [0.12, 0.5]) {
    for (var k = 0; k < 4; k++) {
      final y = top + k * 0.03;
      bar(k == 0 ? 0.14 : 0.1, y, k == 3 ? 0.6 : 0.9, y + 0.018);
    }
  }
  return px;
}
