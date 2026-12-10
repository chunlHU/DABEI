import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/tablet.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/ai/ai_chat_sheet.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/pdf/engine/pdf_engine.dart';
import 'package:dabeidushu/features/pdf/pdf_prefs.dart';
import 'package:dabeidushu/features/pdf/pdf_reader_view.dart';
import 'package:dabeidushu/features/pdf/pdf_split.dart';
import 'package:dabeidushu/features/pdf/pdf_surface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_pdf.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

/// PDF：导入、记住页码、阅读页（菜单、目录、框选摘录、涂鸦）。PDFium 用假的引擎代替。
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

    setUp(() => app = TestApp());
    tearDown(() => app.close());

    Future<void> settle(WidgetTester tester, [int n = 5]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    Future<void> open(
      WidgetTester tester,
      FakePdfEngine engine, {
      PdfOpenProblem? error,
    }) async {
      // 手机竖屏（360×640）：页面 600×800 点按宽度铺满，上下居中
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await app.addBook('p', '说明书', format: 'pdf');
      final book = await app.db.select(app.db.books).getSingle();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...app.overrides,
            pdfEngineOpenerProvider.overrideWithValue(
              engine.opener(error: error),
            ),
          ],
          child: MaterialApp(home: PdfReaderView(book: book)),
        ),
      );
      await settle(tester);
    }

    Future<void> openMenu(WidgetTester tester) async {
      final size = tester.getSize(find.byType(PdfReaderView));
      await tester.tapAt(Offset(size.width / 2, size.height / 3));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    testWidgets('打开显示第一页和页码；点右边翻到下一页并记住；点中间呼出菜单；关掉时关闭 PDF', (tester) async {
      final engine = FakePdfEngine();
      await open(tester, engine);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(engine.calls, containsAll(['open', 'render']));

      final size = tester.getSize(find.byType(PdfReaderView));
      await tester.tapAt(Offset(size.width * 0.9, size.height / 3));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      // 记住页码（停一会儿才保存）
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(await BookRepository(app.db, app.paths).loadPdfPage('p'), 1);

      // 中间点一下：等一下确认不是双击，再呼出菜单
      await openMenu(tester);
      expect(find.textContaining('第 2 / 3 页'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text(S.listen), findsNothing, reason: 'PDF 没有听书');

      await app.unmount(tester);
      await settle(tester);
      expect(engine.closed, isTrue);
    });

    testWidgets('有目录：菜单里显示章节名，目录点一项跳过去', (tester) async {
      final engine = FakePdfEngine(
        pages: 6,
        toc: const [PdfTocEntry('第一章 起步', 1, 0), PdfTocEntry('第二章 深入', 1, 3)],
      );
      await open(tester, engine);
      await openMenu(tester);
      expect(find.textContaining('第一章 起步'), findsOneWidget);
      await tester.tap(find.text(S.readerToc).first);
      await tester.pumpAndSettle();
      // 左边有页面缩略图
      Finder thumb(int n) => find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('$n'),
      );
      expect(thumb(1), findsOneWidget);
      await tester.tap(find.text('第二章 深入'));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(find.text('4 / 6'), findsOneWidget);
      // 缩略图点一页跳过去
      await openMenu(tester);
      await tester.tap(find.text(S.readerToc).first);
      await tester.pumpAndSettle();
      await tester.tap(thumb(2));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(find.text('2 / 6'), findsOneWidget);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('双击放大后右上角出现"固定宽度"：固定后按这本书记住，恢复默认就删掉', (tester) async {
      await open(tester, FakePdfEngine());
      final r = tester.getRect(find.byType(PdfReaderView));
      expect(find.text(S.pdfFixWidth), findsNothing);
      await tester.tapAt(r.center);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(r.center);
      await tester.pump();
      expect(find.text(S.pdfFixWidth), findsOneWidget);

      await tester.tap(find.text(S.pdfFixWidth));
      await settle(tester);
      final repo = BookRepository(app.db, app.paths);
      final raw = await repo.getSetting('pdf.crop.p');
      final crop = PdfCrop.fromJson(jsonDecode(raw!))!;
      // 以屏幕中间放大 2.5 倍：看到的是页宽中间的四成
      expect(crop.left, closeTo(0.3, 0.01));
      expect(crop.right, closeTo(0.7, 0.01));
      expect(find.text(S.pdfFixWidthReset), findsOneWidget);
      // 固定后左右不晃：上下拖只上下动；左右划照常翻页
      final surface = tester.state<PdfPagedSurfaceState>(
        find.byType(PdfPagedSurface),
      );
      final before = surface.pageRect(0)!;
      await tester.dragFrom(r.center, const Offset(30, -200));
      await tester.pumpAndSettle();
      final after = surface.pageRect(0)!;
      expect(after.left, closeTo(before.left, 0.5));
      expect(after.top, lessThan(before.top - 50));
      await tester.fling(find.byType(PageView), const Offset(-250, 0), 1500);
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);

      await tester.tap(find.text(S.pdfFixWidthReset));
      await settle(tester);
      expect(await repo.getSetting('pdf.crop.p'), isNull);
      // 4 秒后按钮自己收起
      await tester.pump(const Duration(seconds: 5));
      expect(find.text(S.pdfFixWidth), findsNothing);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('左右翻页：两根手指横着张开是放大、不会翻页；缩放当中不重新渲染，停下来才渲染看得到的那一块', (
      tester,
    ) async {
      final engine = FakePdfEngine();
      await open(tester, engine);
      final r = tester.getRect(find.byType(PdfReaderView));
      final surface = tester.state<PdfPagedSurfaceState>(
        find.byType(PdfPagedSurface),
      );
      engine.calls.clear();
      final a = await tester.startGesture(
        r.center - const Offset(20, 0),
        pointer: 1,
      );
      final b = await tester.startGesture(
        r.center + const Offset(20, 0),
        pointer: 2,
      );
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-12, 1));
        await b.moveBy(const Offset(12, -1));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        engine.calls.where((c) => c.startsWith('render')),
        isEmpty,
        reason: '手势当中只是把现有的图放大',
      );
      await a.up();
      await b.up();
      await tester.pump();
      expect(surface.zoomed, isTrue);
      expect(find.text('1 / 3'), findsOneWidget, reason: '没有翻页');
      expect(find.text(S.pdfFixWidth), findsOneWidget);
      // 停一会儿：渲染屏幕上看得到的那一块（不是整页重新渲染一张大图）
      await tester.pump(const Duration(milliseconds: 200));
      await settle(tester);
      expect(engine.calls, contains('renderRegion'));
      expect(engine.calls, isNot(contains('render')));

      // 放大了：一根手指拖动是挪页面，不翻页
      final before = surface.pageRect(0)!;
      await tester.dragFrom(r.center, const Offset(-60, -40));
      await tester.pumpAndSettle();
      expect(surface.pageRect(0)!.left, lessThan(before.left));
      expect(find.text('1 / 3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('左右翻页：一根手指横着拖过去翻页，拖一点点松手回到原页；竖着拖不翻页', (tester) async {
      await open(tester, FakePdfEngine());
      final r = tester.getRect(find.byType(PdfReaderView));
      await tester.dragFrom(r.center, const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);
      await tester.dragFrom(r.center, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);
      await tester.dragFrom(r.center, Offset(-r.width * 0.6, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-80, 0), 1500);
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget, reason: '快速划一下也翻');
      await tester.fling(find.byType(PageView), const Offset(80, 0), 1500);
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('上下连续：双指放大', (tester) async {
      await BookRepository(
        app.db,
        app.paths,
      ).setSetting(PdfPrefsController.key, jsonEncode({'scroll': true}));
      await open(tester, FakePdfEngine(pages: 4));
      final r = tester.getRect(find.byType(PdfReaderView));
      final surface = tester.state<PdfScrollSurfaceState>(
        find.byType(PdfScrollSurface),
      );
      final a = await tester.startGesture(
        r.center - const Offset(20, 10),
        pointer: 1,
      );
      final b = await tester.startGesture(
        r.center + const Offset(20, 10),
        pointer: 2,
      );
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-10, -4));
        await b.moveBy(const Offset(10, 4));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(surface.zoomed, isTrue);
      await tester.pump(const Duration(seconds: 5));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('双栏切分：设置里打开后一栏铺满屏幕宽；点右边先往下看再换栏；左下角小图换栏；按书记住，关掉就删', (
      tester,
    ) async {
      final engine = FakePdfEngine(
        texts: {for (var i = 0; i < 3; i++) i: twoColumnText()},
      );
      await open(tester, engine);
      final repo = BookRepository(app.db, app.paths);
      await openMenu(tester);
      await tester.tap(find.text(S.readerSettings));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.pdfSplitOn));
      await settle(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await settle(tester);
      final saved = PdfSplit.fromJson(
        jsonDecode((await repo.getSetting('pdf.split.p'))!),
      )!;
      expect(saved.leftEnd, closeTo(0.53, 0.01));
      expect(saved.rightStart, closeTo(0.47, 0.01));

      final surface = tester.state<PdfPagedSurfaceState>(
        find.byType(PdfPagedSurface),
      );
      final view = surface.viewSize;
      expect(surface.currentSlice, 0);
      expect(find.byType(PdfColumnMap), findsOneWidget);
      // 左栏铺满屏幕宽：整页的宽 = 屏幕宽 / 左栏占页宽的比例，左栏的左边对着屏幕左边
      var page = surface.pageRect(0)!;
      expect(page.width, closeTo(view.width / saved.leftRegion.width, 0.5));
      expect(page.left + saved.left * page.width, closeTo(0, 0.5));
      // 屏幕上的点换算回整页的坐标
      final hit = surface.locate(Offset(view.width / 2, view.height / 2))!;
      expect(hit.$1, 0);
      expect(hit.$2.dx, closeTo((saved.left + saved.leftEnd) / 2, 0.01));

      // 一栏比屏幕高：点右边先在这一栏里往下挪一屏，到底了才换到右栏
      final top0 = page.top;
      await tester.tapAt(Offset(view.width * 0.9, view.height / 2));
      await tester.pumpAndSettle();
      expect(surface.currentSlice, 0);
      expect(surface.pageRect(0)!.top, lessThan(top0 - 100));
      for (var i = 0; i < 4 && surface.currentSlice == 0; i++) {
        await tester.tapAt(Offset(view.width * 0.9, view.height / 2));
        await tester.pumpAndSettle();
      }
      expect(surface.currentSlice, 1);
      expect(find.text('1 / 3'), findsOneWidget, reason: '还是第一页的右栏');
      page = surface.pageRect(0)!;
      expect(
        page.left + saved.rightStart * page.width,
        closeTo(0, 0.5),
        reason: '右栏从屏幕左边开始',
      );

      // 小图：点一下换回左栏；左右划翻到下一页的左栏
      await tester.tap(find.byType(PdfColumnMap));
      await tester.pumpAndSettle();
      expect(surface.currentSlice, 0);
      await tester.dragFrom(
        Offset(view.width * 0.8, view.height / 2),
        Offset(-view.width * 0.7, 0),
      );
      await tester.pumpAndSettle();
      expect(surface.currentSlice, 1);
      await tester.dragFrom(
        Offset(view.width * 0.8, view.height / 2),
        Offset(-view.width * 0.7, 0),
      );
      await tester.pumpAndSettle();
      expect(surface.currentSlice, 2);
      expect(find.text('2 / 3'), findsOneWidget);
      // 双击放大后不出"固定宽度"（切分时用不上）
      final r = tester.getRect(find.byType(PdfReaderView));
      await tester.tapAt(r.center);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(r.center);
      await tester.pump();
      expect(surface.zoomed, isTrue);
      expect(find.text(S.pdfFixWidth), findsNothing);
      await tester.pump(const Duration(seconds: 5));

      // 关掉：回到整页，删掉这本书的记录，停在同一页
      await openMenu(tester);
      await tester.tap(find.text(S.readerSettings));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.pdfSplitOff));
      await settle(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(await repo.getSetting('pdf.split.p'), isNull);
      expect(find.byType(PdfColumnMap), findsNothing);
      expect(surface.currentSlice, 1);
      expect(surface.current, 1);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('双栏切分 + 上下连续：先左栏再右栏往下排，跳到笔记时停在笔记所在的那一栏', (tester) async {
      final repo = BookRepository(app.db, app.paths);
      await repo.setSetting(
        PdfPrefsController.key,
        jsonEncode({'scroll': true}),
      );
      await repo.setSetting(
        'pdf.split.p',
        jsonEncode(detectSplit([twoColumnText()]).toJson()),
      );
      await repo.savePdfPage('p', 2, 3);
      await open(tester, FakePdfEngine(pages: 3));
      final surface = tester.state<PdfScrollSurfaceState>(
        find.byType(PdfScrollSurface),
      );
      // 接着上次读到的第 3 页（左栏）；小图点一下换到第 3 页的右栏
      expect(surface.currentSlice, 4);
      await tester.tap(find.byType(PdfColumnMap));
      await tester.pumpAndSettle();
      expect(surface.currentSlice, 5);
      expect(find.text('3 / 3'), findsOneWidget);
      // 跳到第 2 页右栏里的一块
      surface.jumpTo(1, focus: const Rect.fromLTRB(0.6, 0.5, 0.8, 0.55));
      await tester.pumpAndSettle();
      expect(surface.currentSlice, 3);
      expect(find.text('2 / 3'), findsOneWidget);
      // 屏幕中间点到的是第 2 页右栏里的位置
      final view = surface.viewSize;
      final hit = surface.locate(Offset(view.width / 2, view.height / 3))!;
      expect(hit.$1, 1);
      expect(hit.$2.dx, greaterThan(0.47));
      expect(hit.$2.dy, closeTo(0.52, 0.03));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('上下连续时从笔记"跳到原文"打开：停在笔记那一页、框在屏幕里，不回到上次读到的页', (tester) async {
      final engine = FakePdfEngine(pages: 6);
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await app.addBook('p', '说明书', format: 'pdf');
      final repo = BookRepository(app.db, app.paths);
      await repo.setSetting(
        PdfPrefsController.key,
        jsonEncode({'scroll': true}),
      );
      await repo.savePdfPage('p', 1, 6);
      const box = Rect.fromLTRB(0.1, 0.6, 0.9, 0.7);
      final id = await NoteRepository(app.db, app.paths).add(
        bookId: 'p',
        kind: NoteKind.text,
        anchor: NoteAnchor.pdfRegion(4, box),
        quote: '',
        tags: const ['摘录'],
      );
      final book = await app.db.select(app.db.books).getSingle();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...app.overrides,
            pdfEngineOpenerProvider.overrideWithValue(engine.opener()),
          ],
          child: MaterialApp(
            home: PdfReaderView(book: book, noteId: id),
          ),
        ),
      );
      await settle(tester, 10);
      expect(find.byType(PdfScrollSurface), findsOneWidget);
      expect(find.text('5 / 6'), findsOneWidget);
      final surface = tester.state<PdfScrollSurfaceState>(
        find.byType(PdfScrollSurface),
      );
      final page = surface.pageRect(4)!;
      final y = page.top + box.center.dy * page.height;
      expect(y, inInclusiveRange(0, surface.viewSize.height));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('左右连续：一页接一页横着排、整页放进屏幕；左右滑看下一页，点右边翻一页', (tester) async {
      final engine = FakePdfEngine(pages: 4);
      await BookRepository(app.db, app.paths).setSetting(
        PdfPrefsController.key,
        jsonEncode({'scroll': true, 'horizontal': true}),
      );
      await open(tester, engine);
      expect(find.byType(PdfScrollSurface), findsOneWidget);
      final surface = tester.state<PdfScrollSurfaceState>(
        find.byType(PdfScrollSurface),
      );
      final view = surface.viewSize;
      final p0 = surface.pageRect(0)!, p1 = surface.pageRect(1)!;
      // 整页在屏幕里，第二页在第一页右边
      expect(p0.left, greaterThanOrEqualTo(-0.5));
      expect(p0.right, lessThanOrEqualTo(view.width + 0.5));
      expect(p0.bottom, lessThanOrEqualTo(view.height + 0.5));
      expect(p1.left, greaterThan(p0.right));
      expect((p1.top - p0.top).abs(), lessThan(0.5));
      expect(find.text('1 / 4'), findsOneWidget);

      await tester.dragFrom(
        Offset(view.width * 0.8, view.height / 2),
        Offset(-view.width * 0.7, 0),
      );
      await settle(tester);
      expect(surface.pageRect(0)!.left, lessThan(-view.width * 0.5));
      expect(find.text('2 / 4'), findsOneWidget);

      // 点右边：翻一页（整页居中）
      await tester.tapAt(Offset(view.width * 0.9, view.height / 2));
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      expect(find.text('3 / 4'), findsOneWidget);
      final p2 = surface.pageRect(2)!;
      expect(p2.center.dx, closeTo(view.width / 2, 1));
      expect(surface.locate(p2.center)!.$1, 2);
      expect(surface.locate(p2.center)!.$2.dx, closeTo(0.5, 0.01));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('平板：笔记栏默认展开、只列当前页的笔记，翻页跟着换；拖分隔线改宽度并记住；折叠、收起、再展开', (
      tester,
    ) async {
      final engine = FakePdfEngine(pages: 3);
      debugTabletLayout = true;
      addTearDown(() => debugTabletLayout = false);
      tester.view.physicalSize = const Size(2400, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await app.addBook('p', '说明书', format: 'pdf');
      final notes = NoteRepository(app.db, app.paths);
      for (final (page, body) in [(0, '第一页的想法'), (1, '第二页的想法')]) {
        await notes.add(
          bookId: 'p',
          kind: NoteKind.text,
          anchor: NoteAnchor.pdfRegion(
            page,
            const Rect.fromLTRB(0.1, 0.1, 0.5, 0.2),
          ),
          quote: '',
          body: body,
        );
      }
      final book = await app.db.select(app.db.books).getSingle();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...app.overrides,
            pdfEngineOpenerProvider.overrideWithValue(engine.opener()),
          ],
          child: MaterialApp(home: PdfReaderView(book: book)),
        ),
      );
      await settle(tester, 8);
      PdfPrefs prefs() =>
          ProviderScope.containerOf(tester.element(find.byType(PdfReaderView)))
              .read(pdfPrefsProvider);

      expect(find.text(S.notesOfBook), findsOneWidget);
      expect(find.textContaining('第一页的想法'), findsOneWidget);
      expect(find.textContaining('第二页的想法'), findsNothing);

      // 点 PDF 右边翻页：笔记栏换成第二页的
      final reader = tester.getRect(find.byType(PdfPageLayer).first);
      await tester.tapAt(Offset(reader.right - 20, reader.center.dy));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('第二页的想法'), findsOneWidget);
      expect(find.textContaining('第一页的想法'), findsNothing);

      await tester.tap(find.text(S.pdfNotesAll));
      await settle(tester);
      expect(find.textContaining('第一页的想法'), findsOneWidget);
      expect(prefs().notesPageOnly, isFalse);

      // 分隔线上的小箭头往左拖：笔记栏变宽，记住比例
      final before = prefs().notesRatio;
      final handle = find.bySemanticsLabel(S.pdfNotesResize);
      await tester.drag(handle, const Offset(-120, 0));
      await settle(tester);
      expect(prefs().notesRatio, closeTo(before + 120 / 1200, 0.02));

      // 折叠成一列小卡片
      await tester.tap(find.byTooltip(S.pdfNotesFold));
      await settle(tester);
      expect(prefs().notesMode, PdfNotesMode.folded);
      expect(find.text(S.notesOfBook), findsNothing);
      expect(find.text('P1'), findsOneWidget);
      // 往外（右）滑收起，只剩边上的小把手；点一下展开
      await tester.fling(find.text('P1'), const Offset(200, 0), 1000);
      await settle(tester);
      expect(prefs().notesMode, PdfNotesMode.closed);
      await tester.tap(find.bySemanticsLabel(S.pdfNotesExpand));
      await settle(tester);
      expect(prefs().notesMode, PdfNotesMode.open);
      expect(find.text(S.notesOfBook), findsOneWidget);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('有密码的 PDF：提示打不开，可以返回', (tester) async {
      await open(tester, FakePdfEngine(), error: PdfOpenProblem.password);
      expect(find.text('这个 PDF 设了打开密码，暂时打不开'), findsOneWidget);
      expect(find.bySemanticsLabel('返回'), findsOneWidget);
      await app.unmount(tester);
    });

    testWidgets('框选摘录：拖出一个框 → 摘录 → 新建笔记（带图片），能一键提取框里的文字', (tester) async {
      // 文字层：页面上方一行字（占页宽 0.1–0.9，高 0.1–0.14）
      const line = '框住的这一行字';
      final engine = FakePdfEngine(
        texts: {
          0: PdfPageText(line, [
            for (var i = 0; i < line.length; i++)
              Rect.fromLTWH(0.1 + i * 0.1, 0.1, 0.08, 0.04),
          ]),
        },
      );
      await open(tester, engine);
      await tester.tap(find.bySemanticsLabel(S.pdfToolSelect));
      await tester.pumpAndSettle();
      expect(find.text(S.pdfSelectHint), findsOneWidget);

      final page = tester.getRect(find.byType(PdfReaderView));
      final pageTop = page.top + (page.height - page.width * 4 / 3) / 2;
      Offset at(double x, double y) =>
          Offset(page.left + page.width * x, pageTop + page.width * 4 / 3 * y);
      final g = await tester.startGesture(at(0.05, 0.05));
      await g.moveTo(at(0.5, 0.1));
      await g.moveTo(at(0.95, 0.2));
      await g.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.pdfExcerpt));
      await settle(tester, 10);
      await tester.pumpAndSettle();

      expect(find.text(S.noteTranscript), findsOneWidget);
      await tester.tap(find.text(S.noteExtractText));
      await settle(tester);
      expect(find.text(line), findsOneWidget);
      await tester.tap(find.text(S.noteSave));
      await settle(tester, 10);

      final note = (await app.db.select(app.db.notes).get()).single;
      final a = NoteAnchor.parse(note.locator)!;
      expect(a.pdf!.page, 0);
      expect(a.pdf!.rect.left, closeTo(0.05, 0.02));
      expect(note.quote, line);
      expect(note.tags, contains('摘录'));
      expect(
        File(app.paths.abs(NoteRepository.imagePathFor(note.id))).existsSync(),
        isTrue,
        reason: '框住的一块存成图片',
      );
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('套索摘录：画一圈 → 摘录 → 新建笔记（带图片），提取的字只算圈里的', (tester) async {
      const line = '框住的这一行字';
      final engine = FakePdfEngine(
        texts: {
          0: PdfPageText(line, [
            for (var i = 0; i < line.length; i++)
              Rect.fromLTWH(0.1 + i * 0.1, 0.1, 0.08, 0.04),
          ]),
        },
      );
      await open(tester, engine);
      await tester.tap(find.bySemanticsLabel(S.pdfToolLasso));
      await tester.pumpAndSettle();
      expect(find.text(S.pdfLassoHint), findsOneWidget);

      final page = tester.getRect(find.byType(PdfReaderView));
      final pageTop = page.top + (page.height - page.width * 4 / 3) / 2;
      Offset at(double x, double y) =>
          Offset(page.left + page.width * x, pageTop + page.width * 4 / 3 * y);
      // 圈住前三个字（中心在 0.14、0.24、0.34）：斜着的四边形，外框比圈大
      final g = await tester.startGesture(at(0.08, 0.08));
      for (final (x, y) in [
        (0.25, 0.06),
        (0.4, 0.09),
        (0.42, 0.16),
        (0.2, 0.18),
        (0.07, 0.15),
        (0.08, 0.09),
      ]) {
        await g.moveTo(at(x, y));
      }
      await g.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.pdfExcerpt));
      await settle(tester, 10);
      await tester.pumpAndSettle();

      await tester.tap(find.text(S.noteExtractText));
      await settle(tester);
      expect(find.text('框住的'), findsOneWidget);
      await tester.tap(find.text(S.noteSave));
      await settle(tester, 10);

      final note = (await app.db.select(app.db.notes).get()).single;
      final a = NoteAnchor.parse(note.locator)!;
      expect(a.pdf!.rect.left, closeTo(0.07, 0.02));
      expect(a.pdf!.rect.right, closeTo(0.42, 0.02));
      expect(
        File(app.paths.abs(NoteRepository.imagePathFor(note.id))).existsSync(),
        isTrue,
      );
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('框选后点"问AI"：框住的字带进"问这本书"当引用', (tester) async {
      const line = '框住的这一行字';
      final engine = FakePdfEngine(
        texts: {
          0: PdfPageText(line, [
            for (var i = 0; i < line.length; i++)
              Rect.fromLTWH(0.1 + i * 0.1, 0.1, 0.08, 0.04),
          ]),
        },
      );
      await open(tester, engine);
      await tester.tap(find.bySemanticsLabel(S.pdfToolSelect));
      await tester.pumpAndSettle();
      final page = tester.getRect(find.byType(PdfReaderView));
      final pageTop = page.top + (page.height - page.width * 4 / 3) / 2;
      Offset at(double x, double y) =>
          Offset(page.left + page.width * x, pageTop + page.width * 4 / 3 * y);
      final g = await tester.startGesture(at(0.05, 0.05));
      await g.moveTo(at(0.5, 0.1));
      await g.moveTo(at(0.95, 0.2));
      await g.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.popAsk));
      await settle(tester);
      await tester.pumpAndSettle();
      final panel = tester.widget<AiChatPanel>(find.byType(AiChatPanel));
      expect(panel.quote, line);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('涂鸦：画一笔，这一页自动成为一条"涂鸦"笔记（整页截图）；橡皮擦掉后笔记也删掉', (tester) async {
      final engine = FakePdfEngine();
      await open(tester, engine);
      await tester.tap(find.bySemanticsLabel(S.pdfToolPen));
      await tester.pumpAndSettle();
      final r = tester.getRect(find.byType(PdfReaderView));
      final g = await tester.startGesture(r.center);
      for (var i = 1; i <= 8; i++) {
        await g.moveTo(r.center + Offset(i * 10, i * 4));
      }
      await g.up();
      await tester.pump(const Duration(seconds: 1));
      await settle(tester, 10);

      var notes = await app.db.select(app.db.notes).get();
      expect(notes.single.tags, contains('涂鸦'));
      expect(
        File(app.paths.abs(NoteRepository.imagePathFor(notes.single.id)))
            .existsSync(),
        isTrue,
      );
      final marks = await app.db.select(app.db.marks).get();
      expect(marks.single.style, 'ink');

      await tester.tap(find.bySemanticsLabel(S.pdfToolEraser));
      await tester.pumpAndSettle();
      final e = await tester.startGesture(r.center + const Offset(40, 16));
      await e.moveTo(r.center + const Offset(42, 17));
      await e.up();
      await tester.pump(const Duration(seconds: 1));
      await settle(tester, 10);
      notes = await app.db.select(app.db.notes).get();
      expect(notes.where((n) => n.deletedAt == null), isEmpty);
      await app.unmount(tester);
      await settle(tester);
    });
  });

  testWidgets('页面图片缓存按占的内存算：超了扔最久没用的；同一张同时只渲染一次', (tester) async {
    final engine = FakePdfEngine(pages: 5);
    // 每张 300×400，约 480 KB；最多放两张
    final images = PdfImages(engine, budget: 1000 * 1000);
    addTearDown(images.dispose);
    await tester.runAsync(() async {
      final pair = await Future.wait([images.get(0, 300), images.get(0, 300)]);
      expect(images.renders, 1);
      for (final i in pair) {
        i?.dispose();
      }
      for (final p in [1, 2]) {
        (await images.get(p, 300))?.dispose();
      }
      expect(images.renders, 3);
      expect(images.cachedBytes, lessThanOrEqualTo(1000 * 1000));
      // 第 0 页被挤掉了：再要就重新渲染；第 2 页还在
      (await images.get(2, 300))?.dispose();
      expect(images.renders, 3);
      (await images.get(0, 300))?.dispose();
      expect(images.renders, 4);
      // 页上的一块单独缓存
      (await images.get(
        0,
        300,
        region: const Rect.fromLTRB(0, 0, 0.5, 1),
      ))?.dispose();
      expect(engine.calls.last, 'renderRegion');
    });
  });
}
