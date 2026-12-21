import 'dart:async';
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
import 'package:dabeidushu/features/notes/marks.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/note_select_popup.dart';
import 'package:dabeidushu/features/notes/note_tiles.dart';
import 'package:dabeidushu/features/pdf/engine/pdf_engine.dart';
import 'package:dabeidushu/features/pdf/pdf_board.dart';
import 'package:dabeidushu/features/pdf/pdf_notes_outline.dart';
import 'package:dabeidushu/features/pdf/pdf_prefs.dart';
import 'package:dabeidushu/features/pdf/pdf_reader_view.dart';
import 'package:dabeidushu/features/pdf/pdf_settings_sheet.dart';
import 'package:dabeidushu/features/pdf/pdf_side_notes.dart';
import 'package:dabeidushu/features/pdf/pdf_surface.dart';
import 'package:dabeidushu/features/pdf/pdf_text_selection.dart';
import 'package:dabeidushu/features/reader/reader_chrome.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout;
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

    // 存笔记要真的写文件、写库，耗时看机器：CI 的机器慢时固定等几轮不够，
    // 所以一直等到 [done] 成立（最多 10 秒真实时间），没等到就照常往下走让断言报错。
    Future<void> settleUntil(
      WidgetTester tester,
      FutureOr<bool> Function() done,
    ) async {
      final clock = Stopwatch()..start();
      while (clock.elapsed < const Duration(seconds: 10)) {
        await settle(tester, 1);
        if (await tester.runAsync(() async => await done()) ?? false) break;
      }
      await tester.pumpAndSettle();
    }

    // 笔记先进库，截图随后才写出文件：等的时候两样都要看
    bool hasImage(Note n) =>
        File(app.paths.abs(NoteRepository.imagePathFor(n.id))).existsSync();

    Future<List<Note>> liveNotes() async =>
        (await app.db.select(app.db.notes).get())
            .where((n) => n.deletedAt == null)
            .toList();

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
      expect(
        find.descendant(
          of: find.byType(ReaderTopBar),
          matching: find.text('说明书'),
        ),
        findsOneWidget,
        reason: '菜单呼出时顶上写着书名',
      );

      await app.unmount(tester);
      await settle(tester);
      expect(engine.closed, isTrue);
    });

    testWidgets('目录里"当前读到"加书签：页面右上角出现书签，目录里挂在章节下面；再点移除', (tester) async {
      final engine = FakePdfEngine(
        pages: 6,
        toc: const [PdfTocEntry('第一章 起步', 1, 0), PdfTocEntry('第二章 深入', 1, 3)],
      );
      await open(tester, engine);
      expect(find.byType(BookmarkRibbon), findsNothing);
      await openMenu(tester);
      await tester.tap(find.text(S.readerToc).first);
      await tester.pumpAndSettle();
      expect(find.text(S.tocReadingAt), findsOneWidget);
      await tester.tap(find.text(S.tocAddBookmark));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.text(S.tocRemoveBookmark), findsOneWidget);
      expect(
        find.text('第一章 起步 · ${S.tocPageOf(1)}'),
        findsNWidgets(2),
        reason: '"当前读到"一行、挂在第一章下面的书签一行',
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkRibbon), findsOneWidget);

      await openMenu(tester);
      await tester.tap(find.text(S.readerToc).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.tocRemoveBookmark));
      await settle(tester);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkRibbon), findsNothing);
      await app.unmount(tester);
      await settle(tester);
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
      // 左边有页面缩略图（排在前面），右边目录每项写着页码
      Finder thumb(int n) => find
          .descendant(of: find.byType(BottomSheet), matching: find.text('$n'))
          .first;
      expect(thumb(1), findsOneWidget);
      expect(
        find.descendant(of: find.byType(BottomSheet), matching: find.text('4')),
        findsNWidgets(2),
        reason: '第二章在第 4 页：缩略图一个、目录页码一个',
      );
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

    testWidgets('这本书从右往左读：左右翻页时点左边、往右划是下一页，下一页从左边进来', (tester) async {
      await BookRepository(
        app.db,
        app.paths,
      ).setSetting(PdfRtlController.keyOf('p'), '1');
      await open(tester, FakePdfEngine());
      final r = tester.getRect(find.byType(PdfReaderView));
      await tester.tapAt(Offset(r.width * 0.1, r.height / 3));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      await tester.dragFrom(r.center, Offset(r.width * 0.6, 0));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
      // 翻页的过程中下一页在左边
      final g = await tester.startGesture(r.center);
      await g.moveBy(const Offset(-20, 0));
      await g.moveBy(Offset(-r.width * 0.3, 0));
      await tester.pump();
      final shown = tester
          .widgetList<PdfPageLayer>(find.byType(PdfPageLayer))
          .map((l) => l.page)
          .toSet();
      expect(shown, containsAll([1, 2]));
      final prev = tester.getRect(
        find.byWidgetPredicate((w) => w is PdfPageLayer && w.page == 1),
      );
      expect(prev.left, greaterThan(r.width * 0.5), reason: '上一页在右边');
      await g.up();
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget, reason: '没拖过一半，回到原页');
      await tester.tapAt(Offset(r.width * 0.9, r.height / 3));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      // 页码进度条也从右往左
      await openMenu(tester);
      expect(
        tester
            .widget<Directionality>(
              find
                  .ancestor(
                    of: find.byType(Slider),
                    matching: find.byType(Directionality),
                  )
                  .first,
            )
            .textDirection,
        TextDirection.rtl,
      );
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('左右连续、从右往左：第二页在第一页左边，往右滑往后看，点左边翻一页', (tester) async {
      final repo = BookRepository(app.db, app.paths);
      await repo.setSetting(
        PdfPrefsController.key,
        jsonEncode({'scroll': true, 'horizontal': true}),
      );
      await repo.setSetting(PdfRtlController.keyOf('p'), '1');
      await open(tester, FakePdfEngine(pages: 4));
      final surface = tester.state<PdfScrollSurfaceState>(
        find.byType(PdfScrollSurface),
      );
      final view = surface.viewSize;
      final p0 = surface.pageRect(0)!, p1 = surface.pageRect(1)!;
      expect(p0.left, greaterThanOrEqualTo(-0.5));
      expect(p0.right, lessThanOrEqualTo(view.width + 0.5));
      expect(p1.right, lessThan(p0.left), reason: '第二页在左边');
      expect(find.text('1 / 4'), findsOneWidget);

      await tester.dragFrom(
        Offset(view.width * 0.2, view.height / 2),
        Offset(view.width * 0.7, 0),
      );
      await settle(tester);
      expect(surface.pageRect(0)!.left, greaterThan(view.width * 0.5));
      expect(find.text('2 / 4'), findsOneWidget);

      await tester.tapAt(Offset(view.width * 0.1, view.height / 2));
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      expect(find.text('3 / 4'), findsOneWidget);
      final p2 = surface.pageRect(2)!;
      expect(p2.center.dx, closeTo(view.width / 2, 1));
      expect(surface.locate(p2.center)!.$1, 2);
      expect(surface.locate(p2.center)!.$2.dx, closeTo(0.5, 0.01));
      // 自动阅读往后滚：内容往右走
      final before = surface.pageRect(2)!.left;
      expect(surface.scrollBy(30), isTrue);
      expect(surface.pageRect(2)!.left, closeTo(before + 30, 0.5));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('PDF 设置"翻页"一行最前面是阅读方向：按书记；上下连续时变灰，点了提示', (tester) async {
      await open(tester, FakePdfEngine());
      final ctx = tester.element(find.byType(PdfReaderView));
      final container = ProviderScope.containerOf(ctx);
      unawaited(
        showPdfSettings(
          ctx,
          theme: ReaderTheme.values.first,
          bookId: 'p',
          sideNotes: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.text(S.directionLtr)).dx,
        lessThan(tester.getCenter(find.text(S.pdfFlowPaged)).dx),
      );
      expect(
        (tester.getCenter(find.text(S.directionLtr)).dy -
                tester.getCenter(find.text(S.pdfFlowPaged)).dy)
            .abs(),
        lessThan(1),
      );
      await tester.tap(find.text(S.directionLtr));
      await settle(tester);
      expect(find.text(S.directionRtl), findsOneWidget);
      expect(container.read(pdfRtlProvider('p')).value, isTrue);
      expect(
        await BookRepository(
          app.db,
          app.paths,
        ).getSetting(PdfRtlController.keyOf('p')),
        '1',
      );
      expect(
        await BookRepository(
          app.db,
          app.paths,
        ).getSetting(PdfRtlController.keyOf('other')),
        isNull,
        reason: '别的书不跟着变',
      );
      expect(
        tester
            .state<PdfPagedSurfaceState>(find.byType(PdfPagedSurface))
            .widget
            .rtl,
        isTrue,
      );

      // 上下连续：变灰，点了只提示、不改
      await tester.tap(find.text(S.pdfFlowScroll));
      await settle(tester);
      await tester.tap(find.text(S.directionRtl));
      await tester.pump();
      expect(find.text(S.pdfDirectionSideways), findsOneWidget);
      expect(container.read(pdfRtlProvider('p')).value, isTrue);
      expect(
        tester.widget<PdfScrollSurface>(find.byType(PdfScrollSurface)).rtl,
        isFalse,
      );
      await tester.pump(const Duration(seconds: 3));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets(
      '平板：笔记栏默认展开、只列当前页的笔记，翻页跟着换；拖分隔线改宽度并记住；点小箭头折叠、展开；收起、再展开；设置里显示 / 收起',
      (tester) async {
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
        PdfPrefs prefs() => ProviderScope.containerOf(
          tester.element(find.byType(PdfReaderView)),
        ).read(pdfPrefsProvider);

        expect(find.text(S.pdfNotesViewCards), findsOneWidget);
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

        // 本页 / 全部和卡片 / 白板 / 大纲在同一行
        expect(
          tester.getCenter(find.text(S.pdfNotesAll)).dy,
          closeTo(tester.getCenter(find.text(S.pdfNotesViewCards)).dy, 1),
        );

        // 点一下小箭头：折叠成一列小卡片，小箭头还在；再点一下展开，再点折叠
        await tester.tap(handle);
        await settle(tester);
        expect(prefs().notesMode, PdfNotesMode.folded);
        expect(find.text(S.pdfNotesViewCards), findsNothing);
        expect(handle, findsOneWidget);
        await tester.tap(handle);
        await settle(tester);
        expect(prefs().notesMode, PdfNotesMode.open);
        await tester.tap(handle);
        await settle(tester);
        expect(prefs().notesMode, PdfNotesMode.folded);
        expect(find.text('P1'), findsOneWidget);
        // 往外（右）滑收起，只剩边上的小把手；点一下展开
        await tester.fling(find.text('P1'), const Offset(200, 0), 1000);
        await settle(tester);
        expect(prefs().notesMode, PdfNotesMode.closed);
        await tester.tap(find.bySemanticsLabel(S.pdfNotesExpand));
        await settle(tester);
        expect(prefs().notesMode, PdfNotesMode.open);
        expect(find.text(S.pdfNotesViewCards), findsOneWidget);

        // PDF 设置里的"笔记栏"：收起、再显示
        unawaited(
          showPdfSettings(
            tester.element(find.byType(PdfNotesSplit)),
            theme: ReaderTheme.values.first,
            bookId: 'p',
            sideNotes: true,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(S.pdfNotesHide).last);
        await settle(tester);
        expect(prefs().notesMode, PdfNotesMode.closed);
        await tester.tap(find.text(S.pdfNotesShow).last);
        await settle(tester);
        expect(prefs().notesMode, PdfNotesMode.open);
        await app.unmount(tester);
        await settle(tester);
      },
    );

    testWidgets('平板白板：手写笔写字自动存成"白板"笔记；用过笔后手指只滑动；橡皮、撤销；卡片模式里是搜索框右边的小卡，点它回到白板', (
      tester,
    ) async {
      final engine = FakePdfEngine(pages: 3);
      debugTabletLayout = true;
      addTearDown(() => debugTabletLayout = false);
      tester.view.physicalSize = const Size(2400, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await app.addBook('p', '说明书', format: 'pdf');
      await NoteRepository(app.db, app.paths).add(
        bookId: 'p',
        kind: NoteKind.text,
        anchor: NoteAnchor.pdfRegion(
          1,
          const Rect.fromLTRB(0.1, 0.1, 0.5, 0.2),
        ),
        quote: '',
        body: '第二页的想法',
      );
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

      // 顶上的"白板"（搜索框右边的白板小卡上也有这两个字）
      await tester.tap(find.text(S.pdfNotesViewBoard).first);
      await settle(tester);
      expect(prefs().notesView, PdfNotesView.board);
      expect(find.text(S.boardHint), findsOneWidget);
      PdfBoardState board() => tester.state(find.byType(PdfBoard));
      Finder inBoard(String label) => find.descendant(
        of: find.byType(PdfBoard),
        matching: find.bySemanticsLabel(label),
      );

      // 手写笔横着写一笔（不能被当成"往外滑收起笔记栏"）
      final r = tester.getRect(find.byType(PdfBoard));
      final start = Offset(r.left + 120, r.top + 120);
      final pen = await tester.startGesture(
        start,
        kind: PointerDeviceKind.stylus,
      );
      for (var i = 1; i <= 10; i++) {
        await pen.moveTo(start + Offset(i * 15.0, i * 2.0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await pen.up();
      await tester.pump();
      expect(board().strokes, hasLength(1));
      expect(board().strokes.single.isPen, isTrue);
      expect(prefs().notesMode, PdfNotesMode.open);
      // 停笔一会儿自动存
      await tester.pump(PdfBoard.saveDelay);
      await settleUntil(
        tester,
        () async =>
            (await liveNotes()).any((n) => n.anchor!.board && hasImage(n)),
      );

      var notes = (await app.db.select(app.db.notes).get())
          .where((n) => n.deletedAt == null)
          .toList();
      final boardNote = notes.singleWhere((n) => n.anchor!.board);
      expect(boardNote.tagList, ['白板']);
      expect(boardNote.color, 'slate');
      expect(
        File(app.paths.abs(NoteRepository.imagePathFor(boardNote.id)))
            .existsSync(),
        isTrue,
      );
      final mark = (await app.db.select(app.db.marks).get()).single;
      expect(mark.style, 'ink');
      expect((jsonDecode(mark.locator) as Map)['t'], 'board');
      expect(mark.noteId, boardNote.id);

      // 用过手写笔：手掌按钮自动打开并记住，手指拖动只滑动，不写字
      await settle(tester);
      expect(prefs().boardFingerScroll, isTrue);
      final finger = await tester.startGesture(start + const Offset(0, 200));
      await finger.moveBy(const Offset(80, -40));
      await finger.up();
      await tester.pump();
      expect(board().strokes, hasLength(1));

      // 橡皮擦掉，再撤销回来
      await tester.tap(inBoard(S.boardEraser));
      await tester.pump();
      final eraser = await tester.startGesture(
        start + const Offset(75, 10),
        kind: PointerDeviceKind.stylus,
      );
      await eraser.moveBy(const Offset(2, 0));
      await eraser.up();
      await tester.pump();
      expect(board().strokes, isEmpty);
      await tester.tap(inBoard(S.boardUndo));
      await tester.pump();
      expect(board().strokes, hasLength(1));
      // 停笔一会儿自动存
      await tester.pump(PdfBoard.saveDelay);
      await settle(tester, 10);

      // 卡片模式：第 2 页的"本页"网格里只有这一页的笔记；白板是搜索框右边的小卡
      await tester.tap(find.text(S.pdfNotesViewCards));
      await settle(tester);
      final reader = tester.getRect(find.byType(PdfPageLayer).first);
      await tester.tapAt(Offset(reader.right - 20, reader.center.dy));
      await settle(tester);
      await tester.pumpAndSettle();
      final cards = tester
          .widgetList<NoteGridTile>(find.byType(NoteGridTile))
          .map((c) => c.item.note.anchor!.board)
          .toList();
      expect(cards, [false]);
      expect(
        tester.getCenter(find.byType(BoardMiniCard)).dy,
        closeTo(tester.getCenter(find.byType(TextField)).dy, 2),
      );
      // 点白板小卡：回到白板模式
      await tester.tap(find.byType(BoardMiniCard));
      await settle(tester);
      expect(prefs().notesView, PdfNotesView.board);
      expect(find.byType(PdfBoard), findsOneWidget);
      expect(board().strokes, hasLength(1));

      // 白板擦干净：没写字的白板笔记一起删掉
      await tester.tap(inBoard(S.boardClear));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.boardClearOk));
      await tester.pumpAndSettle();
      // 停笔一会儿自动存
      await tester.pump(PdfBoard.saveDelay);
      await settleUntil(
        tester,
        () async => !(await liveNotes()).any((n) => n.anchor!.board),
      );
      notes = (await app.db.select(app.db.notes).get())
          .where((n) => n.deletedAt == null)
          .toList();
      expect(notes.where((n) => n.anchor!.board), isEmpty);
      expect(notes, hasLength(1));
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('平板大纲：按目录分组，卡片一样大、和标题文字对齐；点标题折叠，点卡片翻到那一页', (tester) async {
      final engine = FakePdfEngine(
        pages: 6,
        toc: const [
          PdfTocEntry('第一章 起', 1, 0),
          PdfTocEntry('一节', 2, 1),
          PdfTocEntry('第二章 承', 1, 3),
          PdfTocEntry('没有笔记的一章', 1, 5),
        ],
      );
      debugTabletLayout = true;
      addTearDown(() => debugTabletLayout = false);
      tester.view.physicalSize = const Size(2400, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await app.addBook('p', '说明书', format: 'pdf');
      final repo = NoteRepository(app.db, app.paths);
      for (final (page, body) in [
        (1, '一节里短短一句'),
        (2, '一节里很长很长的一段想法，' * 6),
        (4, '第二章的想法'),
      ]) {
        await repo.add(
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
      await tester.tap(find.text(S.pdfNotesViewOutline));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(find.text('第一章 起'), findsOneWidget);
      expect(find.text('一节'), findsOneWidget);
      expect(find.text('第二章 承'), findsOneWidget);
      expect(find.text('没有笔记的一章'), findsNothing);
      expect(find.text(S.outlineCount(2)), findsNWidgets(2));
      final heights = {
        for (final e in find.byType(OutlineNoteCard).evaluate())
          tester.getSize(find.byWidget(e.widget)).height,
      };
      expect(heights, hasLength(1));
      // 小卡左边和所在那一级标题的字对齐
      expect(
        tester.getRect(find.byType(OutlineNoteCard).first).left,
        closeTo(tester.getRect(find.text('一节')).left, 1),
      );

      // 点"一节"折叠：下面两张卡片收起来
      await tester.tap(find.text('一节'));
      await tester.pumpAndSettle();
      expect(find.byType(OutlineNoteCard), findsOneWidget);

      // 点第二章的卡片：翻到第 5 页
      await tester.tap(find.byType(OutlineNoteCard));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('5 / 6'), findsOneWidget);
      await app.unmount(tester);
      await settle(tester);
    });

    // 有文字层的一页：两行字，每个字 0.05 页宽（手机上 18 点）
    FakePdfEngine textEngine() => FakePdfEngine(
      texts: {
        0: fakePdfText(
          [
            (0.1, ['大备读书是一个阅读器', '第二行的文字在这里']),
          ],
          w: 0.05,
          h: 0.04,
        ),
      },
    );

    /// 第 [page] 页上 0–1 的位置在屏幕上哪里
    Offset onPage(WidgetTester tester, Offset pos, {int page = 0}) {
      final finder = find.byWidgetPredicate(
        (w) => w is PdfPagedSurface || w is PdfScrollSurface,
      );
      final surface = tester.state(finder) as PdfSurface;
      final r = surface.pageRect(page)!;
      final origin = tester.getTopLeft(finder);
      return origin +
          Offset(r.left + pos.dx * r.width, r.top + pos.dy * r.height);
    }

    /// 第一行第 [i] 个字的中心
    Offset charCenter(WidgetTester tester, int i, {int line = 0}) => onPage(
      tester,
      Offset(0.1 + 0.05 * i + 0.025, 0.1 + line * 0.06 + 0.02),
    );

    List<TextMark> liveMarks(List<TextMark> all) => [
      for (final m in all)
        if (m.deletedAt == null && m.style != 'ink') m,
    ];

    testWidgets('有文字层的页：长按选中一个词，拖动扩大；菜单里没有"标为广告"；点空白处取消', (tester) async {
      await open(tester, textEngine());
      final g = await tester.startGesture(charCenter(tester, 2));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await settle(tester, 2);
      expect(find.byType(SpanSelectOverlay), findsOneWidget);
      // 手指按着时先不弹菜单；拖到第 6 个字
      expect(find.text(S.copy), findsNothing);
      await g.moveTo(charCenter(tester, 6));
      await tester.pump();
      await g.up();
      await tester.pump();
      final sel =
          tester.state<State>(find.byType(PdfReaderView)) as PdfTextSelection;
      final span = sel.textSpan!;
      expect(span.page, 0);
      expect(span.end, 7);
      expect(span.start, lessThanOrEqualTo(2));
      expect(find.text(S.copy), findsOneWidget);
      expect(find.text(S.popMark), findsOneWidget);
      expect(find.text(S.selectExcerpt), findsOneWidget);
      expect(find.text(S.selectAd), findsNothing);
      expect(find.bySemanticsLabel(S.popHandleStart), findsOneWidget);
      expect(find.bySemanticsLabel(S.popHandleEnd), findsOneWidget);

      // 拖终点的拖柄：拖到第二行第 3 个字（拖柄挂在字下面，按手指挪了多少算）
      final handle = tester.getCenter(find.bySemanticsLabel(S.popHandleEnd));
      final h = await tester.startGesture(handle);
      await h.moveBy(const Offset(0, 10));
      await h.moveBy(
        charCenter(tester, 2, line: 1) -
            charCenter(tester, 6) -
            const Offset(0, 10),
      );
      await tester.pump();
      await h.up();
      await tester.pump();
      final after = sel.textSpan!;
      expect(after.end, '大备读书是一个阅读器\n第二行'.length);

      // 点空白处：取消（不翻页、不呼出菜单）
      await tester.tapAt(onPage(tester, const Offset(0.5, 0.7)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SpanSelectOverlay), findsNothing);
      expect(sel.textSpan, isNull);
      expect(find.byType(ReaderBottomBar), findsNothing);
      expect(find.text('1 / 3'), findsOneWidget);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('选字后划线：按字的范围存划线和"划线"笔记；点那条划线可以删除', (tester) async {
      await open(tester, textEngine());
      await tester.longPressAt(charCenter(tester, 0));
      await settle(tester, 2);
      final sel =
          tester.state<State>(find.byType(PdfReaderView)) as PdfTextSelection;
      final span = sel.textSpan!;
      await tester.tap(find.text(S.popMark));
      await settleUntil(
        tester,
        () async =>
            liveMarks(await app.db.select(app.db.marks).get()).isNotEmpty,
      );
      final marks = liveMarks(await app.db.select(app.db.marks).get());
      expect(marks, hasLength(1));
      final a = marks.single.anchor!;
      expect(a.pdf!.page, 0);
      expect(a.pdfText, (start: span.start, end: span.end));
      expect(marks.single.noteId, isNotNull);
      final notes = await liveNotes();
      expect(notes.single.tagList, contains(markNoteTag));
      expect(notes.single.quote, '大备读书是一个阅读器'.substring(span.start, span.end));
      expect(hasImage(notes.single), isFalse, reason: '原文是字，不截图');
      // 页面上画出来了
      final decor = sel.textDecor;
      expect(decor.marks[0], hasLength(1));

      // 收起选区，再点那条划线：选中它，菜单里是"删除划线"
      await tester.tapAt(onPage(tester, const Offset(0.5, 0.7)));
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester, 2);
      await tester.tapAt(charCenter(tester, span.start));
      await settle(tester, 2);
      expect(find.text(S.popDeleteMark), findsOneWidget);
      await tester.tap(find.text(S.popDeleteMark));
      await settleUntil(
        tester,
        () async => liveMarks(await app.db.select(app.db.marks).get()).isEmpty,
      );
      expect(liveMarks(await app.db.select(app.db.marks).get()), isEmpty);
      expect(await liveNotes(), isEmpty, reason: '没写想法的"划线"笔记跟着去掉');
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('选字后摘录：存成"摘录"笔记，原文是选中的字（不是图片）；字底下画一排小点，点这些字打开笔记', (
      tester,
    ) async {
      await open(tester, textEngine());
      final g = await tester.startGesture(charCenter(tester, 0, line: 1));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await settle(tester, 2);
      await g.moveTo(charCenter(tester, 4, line: 1));
      await tester.pump();
      await g.up();
      await tester.pump();
      await tester.tap(find.text(S.selectExcerpt));
      await settleUntil(tester, () async => (await liveNotes()).isNotEmpty);
      final note = (await liveNotes()).single;
      expect(note.quote, '第二行的文');
      expect(note.tagList, contains('摘录'));
      expect(note.anchor!.pdfText, isNotNull);
      expect(note.anchor!.isPdfImage, isFalse);
      expect(hasImage(note), isFalse);
      expect(find.byType(SpanSelectOverlay), findsNothing);
      await settle(tester, 2);
      final sel =
          tester.state<State>(find.byType(PdfReaderView)) as PdfTextSelection;
      final decor = sel.textDecor;
      // 选中的五个字在同一行：一个框，底下画小点
      final lines = decor.textNotes[0]!.single.rects;
      expect(lines, hasLength(1));
      expect(lines.single.left, closeTo(0.1, 1e-9));
      expect(lines.single.right, closeTo(0.35, 1e-9));
      expect(decor.boxes[0], isNull, reason: '不画框选摘录的框');
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('第二行的文'), findsNothing);
      // 点这几个字中间的一个：打开这条笔记
      await tester.tapAt(charCenter(tester, 2, line: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('第二行的文'), findsWidgets);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('放大后也能长按选字；选着字时一根手指照样拖动页面，拖柄跟着走', (tester) async {
      await open(tester, textEngine());
      final surface = tester.state<PdfPagedSurfaceState>(
        find.byType(PdfPagedSurface),
      );
      // 双击放大
      final at = charCenter(tester, 5);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(surface.zoomed, isTrue);
      await tester.longPressAt(charCenter(tester, 5));
      await settle(tester, 2);
      final sel =
          tester.state<State>(find.byType(PdfReaderView)) as PdfTextSelection;
      final span = sel.textSpan!;
      expect(span.start, lessThanOrEqualTo(5));
      expect(span.end, greaterThan(5));
      final before = tester.getCenter(find.bySemanticsLabel(S.popHandleEnd));
      final view = tester.getRect(find.byType(PdfReaderView));
      await tester.dragFrom(
        view.center + const Offset(0, 150),
        const Offset(-30, -40),
      );
      await tester.pumpAndSettle();
      expect(sel.textSpan, isNotNull, reason: '拖动页面不取消选区');
      final moved = tester.getCenter(find.bySemanticsLabel(S.popHandleEnd));
      expect((moved - before).distance, greaterThan(20));
      expect(surface.zoomed, isTrue);
      await app.unmount(tester);
      await settle(tester);
    });

    testWidgets('扫描页（没有文字层）长按：提示用框选摘录', (tester) async {
      await open(tester, FakePdfEngine());
      await tester.longPressAt(onPage(tester, const Offset(0.5, 0.3)));
      await settle(tester, 2);
      expect(find.text(S.pdfSelectScanned), findsOneWidget);
      expect(find.byType(SpanSelectOverlay), findsNothing);
      await tester.pump(const Duration(seconds: 3));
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
      await settleUntil(
        tester,
        () => find.text(S.noteExtractText).evaluate().isNotEmpty,
      );

      expect(find.text(S.noteTranscript), findsOneWidget);
      await tester.tap(find.text(S.noteExtractText));
      await settle(tester);
      expect(find.text(line), findsOneWidget);
      await tester.tap(find.text(S.noteSave));
      await settleUntil(tester, () async => (await liveNotes()).any(hasImage));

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
      await settleUntil(
        tester,
        () => find.text(S.noteExtractText).evaluate().isNotEmpty,
      );

      await tester.tap(find.text(S.noteExtractText));
      await settle(tester);
      expect(find.text('框住的'), findsOneWidget);
      await tester.tap(find.text(S.noteSave));
      await settleUntil(tester, () async => (await liveNotes()).any(hasImage));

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
      await settleUntil(tester, () async => (await liveNotes()).any(hasImage));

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
      await settleUntil(tester, () async => (await liveNotes()).isEmpty);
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
