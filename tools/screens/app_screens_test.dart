import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:dabeidushu/app/app.dart';
import 'package:dabeidushu/app/feature_flags.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/theme.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/ai/ai_chat_sheet.dart';
import 'package:dabeidushu/features/ai/ai_client.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:dabeidushu/features/ai/ai_data.dart';
import 'package:dabeidushu/features/ai/ai_entries.dart';
import 'package:dabeidushu/features/ai/ai_settings_page.dart';
import 'package:dabeidushu/features/bookshelf/bookshelf_page.dart';
import 'package:dabeidushu/features/bookshelf/import/book_scanner.dart';
import 'package:dabeidushu/features/bookshelf/import/import_pages.dart';
import 'package:dabeidushu/features/bookshelf/library.dart';
import 'package:dabeidushu/features/bookshelf/motto_background.dart';
import 'package:dabeidushu/features/bookshelf/reading_cards.dart';
import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:dabeidushu/features/bookshelf/shelf_view.dart';
import 'package:dabeidushu/features/bookshelf/shelf_views.dart';
import 'package:dabeidushu/features/bookshelf/widgets/book_cover.dart';
import 'package:dabeidushu/features/bookshelf/widgets/cover_designs.dart';
import 'package:dabeidushu/features/notes/card_styles.dart';
import 'package:dabeidushu/features/notes/marks.dart';
import 'package:dabeidushu/features/notes/note_links.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/notes/note_share_card.dart';
import 'package:dabeidushu/features/notes/note_sheet.dart';
import 'package:dabeidushu/features/notes/note_tiles.dart';
import 'package:dabeidushu/features/notes/notes_book_card.dart';
import 'package:dabeidushu/features/notes/notes_view.dart';
import 'package:dabeidushu/features/pdf/pdf_reader_view.dart';
import 'package:dabeidushu/features/reader/epub_reader_view.dart';
import 'package:dabeidushu/features/reader/reader_auto_read.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:dabeidushu/features/settings/app_language.dart';
import 'package:dabeidushu/features/settings/my_profile.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:dabeidushu/features/settings/title_style_picker.dart';
import 'package:dabeidushu/features/stats/paper_books.dart';
import 'package:dabeidushu/features/stats/reading_stats.dart';
import 'package:dabeidushu/features/sync/cloud_config.dart';
import 'package:dabeidushu/features/sync/cloud_sync_controller.dart';
import 'package:dabeidushu/features/tablet/tablet_prefs.dart';
import 'package:dabeidushu/features/tablet/tablet_sidebar.dart';
import 'package:dabeidushu/features/tts/listen_audio.dart';
import 'package:dabeidushu/features/tts/tts_engine.dart';
import 'package:dabeidushu/platform/import_channel.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../test/helpers/epub_builder.dart';
import '../../test/helpers/fake_ai.dart';
import '../../test/helpers/fake_tts.dart';
import '../../test/helpers/fixtures.dart';
import '../../test/helpers/memory_backend.dart';
import '../../test/helpers/reader_tester.dart';
import '../../test/helpers/test_app.dart';
import 'shot.dart';

/// 界面截图（自查用）：`flutter test tools/screens/app_screens_test.dart`
///
/// 环境变量 SERIF_FONT 指向一个中文宋体文件时，衬线字用它显示（更接近手机上的样子）。
void main() {
  late TestApp app;
  setUp(() {
    app = TestApp();
    // 测试环境的默认字体没有中文：界面文字指定用加载进来的中文字体
    AppTheme.debugFontFamily = 'Roboto';
    ReaderTypography.debugFontFamily = 'Roboto';
  });
  tearDown(() => app.close());

  final serif = Platform.environment['SERIF_FONT'];

  Future<void> fonts(WidgetTester tester) =>
      loadShotFonts(tester, extra: {'serif': ?serif});

  Future<void> books(WidgetTester tester) async {
    const list = [
      ('a', '星海拾遗', '林远舟', 0.42, 3500000, '["科幻","小说"]'),
      ('b', '麦田旧事', '周禾', 0.88, 300000, '["文学"]'),
      ('c', '青瓦巷', '苏晚亭', null, 2600000, '["文学"]'),
      ('d', '小窗词话', '顾清和', 0.05, 120000, '["诗词"]'),
      ('e', '山那边的路', '陈北川', 0.2, 5200000, '["文学"]'),
      ('f', '旧城门', '许知秋', 1.0, 600000, '["文学"]'),
      ('g', '渡口', '沈溪', 1.0, 150000, '["文学"]'),
      ('h', '灯下的猫', '白露', null, 400000, '["小说"]'),
      ('i', '湖边一年', '叶知行', 0.3, 800000, '["哲学"]'),
      ('j', '雨季往事（精校版）', '马伊', null, 1300000, '["小说"]'),
      ('k', '驿路荔枝', '杜长风', 0.6, 450000, '["历史"]'),
      ('l', '球形风暴', '林远舟', 0.99, 900000, '["科幻"]'),
      ('m', '银河远航：七部曲', '诺亚·贝尔', null, 6000000, '["科幻"]'),
    ];
    var at = 100;
    for (final (id, title, author, pct, size, tags) in list) {
      await app.addBook(id, title, author: author, percent: pct, addedAt: at--);
      await (app.db.update(app.db.books)..where((b) => b.id.equals(id))).write(
        BooksCompanion(
          fileSize: Value(size),
          tags: Value(tags),
          // 读过的书：最近一个月里打开过
          lastReadAt: Value(
            pct == null
                ? null
                : DateTime.now()
                      .subtract(Duration(days: (at * 7) % 30))
                      .millisecondsSinceEpoch,
          ),
        ),
      );
    }
  }

  Future<void> setView(WidgetTester tester, ShelfView v) async {
    await tester.runAsync(
      () => app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: ShelfViewController.key,
              value: '"${v.name}"',
            ),
          ),
    );
  }

  Widget appWidget() =>
      ProviderScope(overrides: app.overrides, child: const DabeiApp());

  for (final v in ShelfView.values) {
    testWidgets('书架 ${v.name}', (tester) async {
      await fonts(tester);
      await tester.runAsync(() => books(tester));
      await setView(tester, v);
      final key = GlobalKey();
      await shot(
        tester,
        'shelf_${v.name}',
        RepaintBoundary(key: key, child: appWidget()),
        settle: () async {
          await tester.pumpAndSettle();
          // 本次在读：打开过的三本（最近打开的在最右边）
          final c = ProviderScope.containerOf(
            tester.element(find.byType(BookshelfPage)),
          );
          c.read(sessionReadsProvider.notifier)
            ..opened('d')
            ..opened('k')
            ..opened('a');
          await tester.pumpAndSettle();
          // 封面图片要真的解码（渐显）
          for (var i = 0; i < 3; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pumpAndSettle();
          }
        },
      );
      if (v == ShelfView.grid) {
        // 多选：操作按键从底部拉出
        await tester.longPress(find.text('麦田旧事').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('青瓦巷').last);
        await tester.pumpAndSettle();
        await capture(tester, key, 'shelf_select');
        // 换封面：只选一本时可以点
        await tester.tap(find.text('青瓦巷').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('封面').last);
        await tester.pumpAndSettle();
        await capture(tester, key, 'shelf_cover_sheet');
        // 收起面板后多选也结束了：重新选上两本，接着截后面的
        await tester.tapAt(const Offset(200, 60));
        await tester.pumpAndSettle();
        await tester.longPress(find.text('麦田旧事').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('青瓦巷').last);
        await tester.pumpAndSettle();
        // 标签面板（最上面是阅读状态）
        await tester.tap(find.text('标签').last);
        await tester.pumpAndSettle();
        await capture(tester, key, 'shelf_tags');
        await tester.tap(find.text('取消').last);
        await tester.pumpAndSettle();
        if (find.byTooltip('退出多选').evaluate().isNotEmpty) {
          await tester.tap(find.byTooltip('退出多选'));
        }
        await tester.pumpAndSettle();
        // 书架语录
        await tester.tap(find.byType(MottoBlock));
        await tester.pumpAndSettle();
        await capture(tester, key, 'shelf_motto');
      }
      await app.unmount(tester);
    });
  }

  testWidgets('书架语录：只放一张照片', (tester) async {
    await fonts(tester);
    // 照片：环境变量 AI_ART 给一张（截图自查用），没给时跳过
    final art = Platform.environment['AI_ART'];
    if (art == null) return;
    await tester.runAsync(() async {
      await books(tester);
      File(app.paths.abs('profile/motto_shot'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(File(art).readAsBytesSync());
      await app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: ShelfMottoController.key,
              value: jsonEncode({
                'bg': 'photo',
                'photos': ['profile/motto_shot'],
                'hideText': true,
              }),
            ),
          );
    });
    final key = GlobalKey();
    await shot(
      tester,
      'shelf_motto_photo',
      RepaintBoundary(key: key, child: appWidget()),
      settle: () async {
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pumpAndSettle();
        }
      },
    );
    await tester.tap(find.byType(MottoBlock));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }
    await capture(tester, key, 'shelf_motto_photo_sheet');
    await app.unmount(tester);
  });

  testWidgets('书库：推荐、书目、详情', (tester) async {
    await fonts(tester);
    Future<void> settleImages() async {
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final key = GlobalKey();
    await shot(
      tester,
      'library',
      RepaintBoundary(key: key, child: appWidget()),
      settle: () async {
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(S.tabLibrary),
          ),
        );
        await settleImages();
      },
    );
    await tester.tap(find.text('呐喊'));
    await settleImages();
    await capture(tester, key, 'library_soon');
    await tester.tapAt(const Offset(200, 100));
    await settleImages();
    await tester.tap(find.text(S.libraryAdd).first);
    await settleImages();
    await capture(tester, key, 'library_opened');
    await app.unmount(tester);
  });

  testWidgets('空书架', (tester) async {
    await fonts(tester);
    await shot(tester, 'shelf_empty', appWidget());
    await app.unmount(tester);
  });

  Future<void> openMe(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(S.tabMe),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> stats(WidgetTester tester) async {
    final repo = ReadingStatsRepository(app.db);
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    // 最近 30 天里大部分天读了一会儿，晚上读得多
    for (var d = 0; d < 30; d++) {
      if (d % 4 == 3) continue;
      final hour = [21, 22, 7, 13, 23][d % 5];
      final mins = 10 + (d * 37) % 55;
      await repo.add(
        ['a', 'b', 'g', 'k', 'a'][d % 5],
        startedAt: day
            .subtract(Duration(days: d))
            .add(Duration(hours: hour))
            .millisecondsSinceEpoch,
        durationMs: mins * 60000,
        listening: d % 6 == 0,
        progressDelta: mins * 0.0012,
      );
    }
  }

  testWidgets('我的', (tester) async {
    await fonts(tester);
    await tester.runAsync(() async {
      await books(tester);
      await stats(tester);
      final lib = LibraryRepository(app.db);
      await lib.createBooklist('今年想读', books: ['fp-a', 'fp-e', 'fp-h']);
      await lib.createBooklist('睡前', books: ['fp-d']);
      // 读完的纸质书
      final paper = PaperBookRepository(app.db);
      await paper.add('一万年的人', author: '赫·洛温');
      await paper.add('小狐狸的信');
      await paper.add('雨季往事', author: '马伊');
      // 几条录音，数据与存储页上有数
      for (var i = 0; i < 3; i++) {
        File(app.paths.abs('notes/v$i.m4a'))
          ..createSync(recursive: true)
          ..writeAsBytesSync(List.filled(300000, 1));
      }
    });
    final key = GlobalKey();
    await shot(
      tester,
      'me',
      RepaintBoundary(key: key, child: appWidget()),
      settle: () async {
        await openMe(tester);
        // 占用空间在后台算
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pumpAndSettle();
      },
    );
    await tester.tap(find.text(S.meDataStorage));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await capture(tester, key, 'data_storage');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('视觉'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'settings');
    await tester.tap(find.text('视觉'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书架'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'settings_shelf');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('阅读统计'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'stats');
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await tester.pumpAndSettle();
    await capture(tester, key, 'stats_2');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('书单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('今年想读'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'booklists');
    await tester.tap(find.byTooltip(S.booklistViewSpine));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    await capture(tester, key, 'booklists_spine');
    await tester.tap(find.text(S.booklistManage).first);
    await tester.pumpAndSettle();
    await capture(tester, key, 'booklist');
    await app.unmount(tester);
  });

  Future<void> notes(WidgetTester tester) async {
    await books(tester);
    final repo = NoteRepository(app.db, app.paths);
    const anchor = NoteAnchor(start: ParaPosition(0), end: ParaPosition(0));
    final list = [
      (
        'a',
        '星星离我们很远，光走了很久才来见我们。',
        '读到这里停了很久。文明的意义不在于延续多久，而在于活得是否有光。',
        ['心得'],
        'sage',
      ),
      ('a', '走得慢不要紧，怕的是忘了自己为什么出发。', '这句话放在哪个时代都成立。', ['感慨'], null),
      ('a', '夜里的雪落得很轻，像是怕吵醒谁。', null, <String>[], 'slate'),
      (
        'g',
        '船靠岸的时候，渡口的灯还亮着，像有人在等。',
        '结尾的留白，比任何答案都动人。阿禾在渡口等着，读者也跟着等。',
        ['心得', '摘录'],
        'ochre',
      ),
      ('f', '城门开着的时候没人想走，关上了，人人都想出去。', '道理是对的，可是写成段子以后就有点油了。', ['吐槽'], 'clay'),
      ('b', '麦子割完的那天，他坐在田埂上，第一次觉得日子是自己的。', '老周的一生，苦到极处反而平静。', ['心得'], null),
    ];
    for (final (book, quote, body, tags, color) in list) {
      final id = await repo.add(
        bookId: book,
        kind: NoteKind.text,
        anchor: anchor,
        quote: quote,
        body: body,
      );
      if (tags.isNotEmpty) await repo.setTags(id, tags);
      if (color != null) await repo.setColor(id, color);
    }
    await repo.add(
      bookId: 'g',
      kind: NoteKind.voice,
      anchor: anchor,
      quote: '风从河上吹过来，带着一点水草的味道。',
      audioMs: 23000,
    );
  }

  /// 笔记页往下翻，直到看得见 [head] 开头的那条笔记（列表是按需建的，没翻到时还没有）
  Future<void> scrollToNote(WidgetTester tester, String head) async {
    final closed = find.byWidgetPredicate(
      (w) => w is NotesBookHeader && !w.open,
    );
    for (var i = 0; i < 30; i++) {
      if (find.textContaining(head).evaluate().isNotEmpty) break;
      // 翻到的书卡还收着：展开
      if (closed.evaluate().isNotEmpty) {
        await tester.ensureVisible(closed.first);
        await tester.pumpAndSettle();
        await tester.tap(closed.first);
        await tester.pumpAndSettle();
        continue;
      }
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.textContaining(head).first);
    await tester.pumpAndSettle();
  }

  /// 打开底部"笔记"；按书分组时书卡默认收起，展开前 [expand] 本
  Future<void> openNotes(WidgetTester tester, {int expand = 99}) async {
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(S.tabNotes),
      ),
    );
    await tester.pumpAndSettle();
    final headers = find.byType(NotesBookHeader);
    final n = headers.evaluate().length;
    for (var k = n - 1; k >= 0; k--) {
      if (k >= expand) continue;
      await tester.ensureVisible(headers.at(k));
      await tester.pumpAndSettle();
      await tester.tap(headers.at(k));
      await tester.pumpAndSettle();
    }
    if (n > 0) {
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, 3000),
      );
      await tester.pumpAndSettle();
    }
  }

  for (final grid in [false, true]) {
    testWidgets('笔记 ${grid ? '网格' : '列表'}', (tester) async {
      await fonts(tester);
      await tester.runAsync(() => notes(tester));
      if (grid) {
        await tester.runAsync(
          () => app.db
              .into(app.db.settings)
              .insertOnConflictUpdate(
                SettingsCompanion.insert(
                  key: NotesViewController.key,
                  value: '{"view":"grid","by":"book","only":null}',
                ),
              ),
        );
      }
      await shot(
        tester,
        grid ? 'notes_grid' : 'notes',
        appWidget(),
        settle: () => openNotes(tester, expand: 1),
      );
      await app.unmount(tester);
    });
  }

  testWidgets('笔记：按书收起、已删除的书', (tester) async {
    await fonts(tester);
    await tester.runAsync(() async {
      await notes(tester);
      await BookRepository(app.db, app.paths).delete('f', deleteFile: true);
    });
    await shot(
      tester,
      'notes_gone',
      appWidget(),
      settle: () async {
        await openNotes(tester, expand: 0);
        await tester.tap(find.text(S.notesGoneBooks(1)));
        await tester.pumpAndSettle();
      },
    );
    await app.unmount(tester);
  });

  testWidgets('笔记按类别', (tester) async {
    await fonts(tester);
    await tester.runAsync(() async {
      await notes(tester);
      await app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: NotesViewController.key,
              value: '{"view":"list","by":"tag","only":null}',
            ),
          );
    });
    await shot(
      tester,
      'notes_by_tag',
      appWidget(),
      settle: () => openNotes(tester),
    );
    await app.unmount(tester);
  });

  testWidgets('笔记详情和卡片', (tester) async {
    await fonts(tester);
    await tester.runAsync(() async {
      await notes(tester);
    });
    final key = GlobalKey();
    await shot(
      tester,
      'note_detail',
      RepaintBoundary(key: key, child: appWidget()),
      settle: () async {
        await openNotes(tester);
        await scrollToNote(tester, '城门开着的时候');
        await tester.tap(find.textContaining('城门开着的时候').first);
        await tester.pumpAndSettle();
      },
    );
    await tester.tap(find.byTooltip('生成卡片'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'note_card');
    await tester.ensureVisible(find.text('AI 定制'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 定制'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await capture(tester, key, 'note_card_ai');
    await tester.tap(find.byType(NoteShareCard));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await capture(tester, key, 'note_card_ai_full');
    await app.unmount(tester);
  });

  testWidgets('笔记卡片：各种样式和配色', (tester) async {
    await fonts(tester);
    // 测试里默认不画阴影的模糊，卡片的立体感全靠阴影：打开
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    final all = (await tester.runAsync(() async {
      await notes(tester);
      return NoteRepository(app.db, app.paths).watchSearch('').first;
    }))!;
    NoteWithBook pick(String head) =>
        all.firstWhere((n) => n.note.quote.startsWith(head));
    final cards = [
      (pick('城门开着的时候'), CardTemplate.classic, CardPalette.noteId),
      (pick('船靠岸的时候'), CardTemplate.duo, 'burgundy'),
      (pick('星星离我们很远'), CardTemplate.paper, 'maple'),
      (pick('麦子割完的那天'), CardTemplate.emboss, 'forest'),
      (pick('走得慢不要紧'), CardTemplate.letter, 'straw'),
      (pick('夜里的雪'), CardTemplate.duo, 'mist'),
      (pick('城门开着的时候'), CardTemplate.emboss, 'ink'),
      (pick('船靠岸的时候'), CardTemplate.letter, 'berry'),
    ];
    await shot(
      tester,
      'card_styles',
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final (item, t, c) in cards)
                  NoteShareCard(
                    item: item,
                    style: NoteCardStyle(template: t, palette: c),
                  ),
              ],
            ),
          ),
        ),
      ),
      size: const Size(1500, 1400),
      pixelRatio: 1,
    );
    await app.unmount(tester);
  });

  testWidgets('笔记卡片：AI 定制', (tester) async {
    await fonts(tester);
    // 画好的图：环境变量 AI_ART 给一张（截图自查用），没给时只看没有图的样子
    final art = Platform.environment['AI_ART'];
    final all = (await tester.runAsync(() async {
      await notes(tester);
      if (art != null) {
        final f = File(app.paths.abs('profile/card_ai_1.png'))
          ..createSync(recursive: true);
        File(art).copySync(f.path);
      }
      return NoteRepository(app.db, app.paths).watchSearch('').first;
    }))!;
    final item = all.firstWhere((n) => n.note.quote.startsWith('城门开着的时候'));
    final withArt = NoteCardStyle(
      template: CardTemplate.ai,
      aiImage: art == null ? null : 'profile/card_ai_1.png',
    );
    await shot(
      tester,
      'card_ai',
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                NoteShareCard(item: item, style: withArt),
                NoteShareCard(
                  item: item,
                  style: const NoteCardStyle(template: CardTemplate.ai),
                ),
                // 字最多的一条：看自动缩小字号
                NoteShareCard(
                  item: all.reduce(
                    (a, b) =>
                        (a.note.body ?? '').length + a.note.quote.length >=
                            (b.note.body ?? '').length + b.note.quote.length
                        ? a
                        : b,
                  ),
                  style: withArt,
                ),
              ],
            ),
          ),
        ),
      ),
      size: const Size(1140, 1000),
      pixelRatio: 1,
      settle: () async {
        // 纸色、图片都要真的读文件、解码：给它一点真实时间
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump();
        }
      },
    );
    await app.unmount(tester);
  });

  testWidgets('笔记管理', (tester) async {
    await fonts(tester);
    await tester.runAsync(() => notes(tester));
    await shot(
      tester,
      'notes_manage',
      appWidget(),
      settle: () async {
        await openNotes(tester);
        await tester.longPress(find.byType(NoteListTile).at(0));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(NoteListTile).at(2));
        await tester.pumpAndSettle();
      },
    );
    await app.unmount(tester);
  });

  testWidgets('双链笔记：新建时 @ 关联、选择面板、详情里的关联、导出选书', (tester) async {
    await fonts(tester);
    await tester.runAsync(() async {
      await notes(tester);
      final all = await NoteRepository(app.db, app.paths).watchSearch('').first;
      String id(String head) =>
          all.firstWhere((n) => n.note.quote.startsWith(head)).note.id;
      final links = NoteLinkRepository(app.db);
      await links.link(id('城门开着的时候'), [id('船靠岸的时候'), id('星星离我们很远')]);
      await links.link(id('麦子割完的那天'), [id('城门开着的时候')]);
    });

    // 新建文字笔记：输入框下面的标签、颜色、@ 关联笔记
    final key = GlobalKey();
    await shot(
      tester,
      'link_new_note',
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => showNewNoteSheet(context, (
                      bookId: 'f',
                      anchor: const NoteAnchor(
                        start: ParaPosition(0),
                        end: ParaPosition(0),
                      ),
                      quote: '你先走吧，我再等一会儿。',
                      kind: NoteKind.text,
                    )),
                    child: const Text('打开'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      settle: () async {
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '他的犹豫，从这里就开始了。');
        // 标签默认展开
        await tester.tap(find.text('心得'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('关联笔记'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      },
    );
    await capture(tester, key, 'link_picker');
    await tester.tap(find.textContaining('城门开着的时候').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定（1）'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'link_new_note');
    await app.unmount(tester);

    // 详情：链接到、被引用
    final key2 = GlobalKey();
    await shot(
      tester,
      'link_detail',
      RepaintBoundary(key: key2, child: appWidget()),
      settle: () async {
        await openNotes(tester);
        await scrollToNote(tester, '城门开着的时候');
        await tester.tap(find.textContaining('城门开着的时候').first);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.textContaining('被引用'), 300);
        await tester.pumpAndSettle();
      },
    );
    Navigator.of(tester.element(find.textContaining('被引用'))).pop();
    await tester.pumpAndSettle();
    // 按书分组时组名右边的导出：选书
    await tester.tap(find.byTooltip('导出本书笔记').first);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    await capture(tester, key2, 'export_books');
    await tester.tap(find.text('全选所有书'));
    await tester.pumpAndSettle();
    await capture(tester, key2, 'export_books_all');
    await app.unmount(tester);
  });

  for (final lang in [AppLanguage.en, AppLanguage.zhHant]) {
    testWidgets('界面语言 ${lang.name}：书架、笔记、我的、设置、统计', (tester) async {
      AppLanguageController.debugDefault = lang;
      addTearDown(() {
        AppLanguageController.debugDefault = AppLanguage.zhHans;
        S.language = AppLanguage.zhHans;
      });
      await fonts(tester);
      await tester.runAsync(() async {
        await notes(tester);
        await stats(tester);
      });
      final key = GlobalKey();
      final n = lang.name;
      await shot(
        tester,
        'lang_${n}_shelf',
        RepaintBoundary(key: key, child: appWidget()),
      );
      await openNotes(tester);
      await capture(tester, key, 'lang_${n}_notes');
      await openMe(tester);
      await capture(tester, key, 'lang_${n}_me');
      await tester.tap(find.text(S.settingsTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.catVisual));
      await tester.pumpAndSettle();
      await capture(tester, key, 'lang_${n}_settings');
      await tester.tap(find.text(S.catVisual));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.catLayout));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await capture(tester, key, 'lang_${n}_layout');
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.meStats));
      await tester.pumpAndSettle();
      await capture(tester, key, 'lang_${n}_stats');
      await app.unmount(tester);
    });
  }

  testWidgets('夜晚模式：书架、笔记、我的、设置、统计', (tester) async {
    await fonts(tester);
    await tester.runAsync(() async {
      await notes(tester);
      await stats(tester);
      await app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(key: 'app.colorMode', value: 'dark'),
          );
    });
    final key = GlobalKey();
    await shot(
      tester,
      'dark_shelf',
      RepaintBoundary(key: key, child: appWidget()),
      settle: () async {
        await tester.pumpAndSettle();
        final c = ProviderScope.containerOf(
          tester.element(find.byType(BookshelfPage)),
        );
        c.read(sessionReadsProvider.notifier)
          ..opened('d')
          ..opened('k')
          ..opened('a');
        await tester.pumpAndSettle();
      },
    );
    await openNotes(tester);
    await capture(tester, key, 'dark_notes');
    await openMe(tester);
    await capture(tester, key, 'dark_me');
    await tester.tap(find.text(S.settingsTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.catVisual));
    await tester.pumpAndSettle();
    await capture(tester, key, 'dark_settings');
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.meStats));
    await tester.pumpAndSettle();
    await capture(tester, key, 'dark_stats');
    await app.unmount(tester);
  });

  testWidgets('我的形象', (tester) async {
    await fonts(tester);
    await tester.runAsync(() => books(tester));
    final key = GlobalKey();
    await shot(
      tester,
      'profile',
      RepaintBoundary(key: key, child: appWidget()),
      settle: () async {
        await openMe(tester);
        await tester.tap(find.byType(ProfileCard));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel(S.profileAvatarPreset).at(4));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '小林');
        await tester.enterText(find.byType(TextField).last, '一日不读书，胸臆无佳想');
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      },
    );
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await capture(tester, key, 'profile_me');
    await app.unmount(tester);
  });

  testWidgets('多端同步：开启前的表单、开启后的状态', (tester) async {
    await fonts(tester);
    await tester.runAsync(() => books(tester));
    final cloud = MemoryBackend();
    // 网盘里已经有另一台手机
    cloud.files['devices/other1234/info.json'] = utf8.encode(
      jsonEncode({
        'format': 1,
        'seq': 3,
        'platform': 'android',
        'updatedAt': DateTime.now()
            .subtract(const Duration(hours: 3))
            .millisecondsSinceEpoch,
      }),
    );
    Widget withCloud() => ProviderScope(
      overrides: [
        ...app.overrides,
        cloudBackendFactoryProvider.overrideWithValue((_) => cloud),
        onWifiProvider.overrideWithValue(() async => false),
      ],
      child: const DabeiApp(),
    );
    final key = GlobalKey();
    await shot(
      tester,
      'sync_form',
      RepaintBoundary(key: key, child: withCloud()),
      settle: () async {
        await openMe(tester);
        await tester.tap(find.text(S.cloudTitle));
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      },
    );
    await tester.tap(find.text(S.cloudKindS3));
    await tester.pumpAndSettle();
    await capture(tester, key, 'sync_form_s3');
    await app.unmount(tester);

    // 开启后：设置已保存，同步过一次
    await tester.runAsync(() async {
      await CloudConfigFile(app.paths).save(
        const CloudConfig(
          kind: CloudKind.webdav,
          url: 'https://dav.jianguoyun.com/dav/',
          user: 'reader@example.com',
          secret: 'x',
          syncFiles: true,
        ),
      );
    });
    await tester.pumpWidget(RepaintBoundary(key: key, child: withCloud()));
    await tester.pumpAndSettle();
    await openMe(tester);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    await capture(tester, key, 'sync_me');
    await tester.tap(find.text(S.cloudTitle));
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    await capture(tester, key, 'sync_status');
    await app.unmount(tester);
  });

  testWidgets('语录背景', (tester) async {
    await fonts(tester);
    Widget backs(bool dark) => ProviderScope(
      overrides: app.overrides,
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final b in MottoBackgroundX.choices.where(
                  (b) => b != MottoBackground.photo,
                ))
                  SizedBox(
                    width: 170,
                    height: 128,
                    child: MottoBlock(
                      motto: ShelfMotto(background: b),
                      onTap: () {},
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await shot(
      tester,
      'motto_backgrounds',
      backs(false),
      size: const Size(393, 860),
    );
    await shot(
      tester,
      'motto_backgrounds_dark',
      backs(true),
      size: const Size(393, 860),
    );
    await app.unmount(tester);
  });

  // 平板（13 英寸这一类，横竖都能转）：左边侧栏、右边页面
  Future<void> sideTap(WidgetTester tester, String text) async {
    await tester.tap(
      find.descendant(
        of: find.byType(TabletSidebar),
        matching: find.text(text),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (name, size) in [
    ('land', const Size(1280, 853)),
    ('port', const Size(853, 1280)),
  ]) {
    testWidgets('平板 $name：侧栏、书架、笔记、统计、AI 对话框、设置', (tester) async {
      await fonts(tester);
      await tester.runAsync(() async {
        await notes(tester);
        await stats(tester);
        await app.db
            .into(app.db.settings)
            .insertOnConflictUpdate(
              SettingsCompanion.insert(
                key: NotesViewController.key,
                value: '{"view":"grid","by":"book","only":null}',
              ),
            );
      });
      File(p.join(aiDir(app.paths), 'config.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(fakeAiSettings().toJson()));
      AiChatStore(app.paths).save('shelf_1', const [
        AiMessage('user', '帮我看看最近读得怎么样'),
        AiMessage(
          'assistant',
          '这一周你读了 5 个多小时，主要在读《星海拾遗》，已经过半。'
              '\n\n笔记集中在第三章，可以回头把几条"疑问"整理一下。',
        ),
      ]);
      final key = GlobalKey();
      await shot(
        tester,
        'tablet_${name}_shelf',
        RepaintBoundary(key: key, child: appWidget()),
        size: size,
        pixelRatio: 1,
      );
      await sideTap(tester, S.sideReading);
      await capture(tester, key, 'tablet_${name}_reading', pixelRatio: 1);
      await sideTap(tester, S.sideNotes);
      // 竖屏按书分组默认收起：展开前两本（从下往上点，点开的不挤走还没点的）；
      // 横屏分栏：中间一栏是书名，右边是第一本的笔记
      if (find.byType(NotesBookHeader).evaluate().length > 1) {
        for (var k = 1; k >= 0; k--) {
          await tester.tap(find.byType(NotesBookHeader).at(k));
          await tester.pumpAndSettle();
        }
      }
      await capture(tester, key, 'tablet_${name}_notes', pixelRatio: 1);
      // 笔记详情、生成卡片
      await tester.tap(find.byType(NoteGridTile).first);
      await tester.pumpAndSettle();
      await capture(tester, key, 'tablet_${name}_note_detail', pixelRatio: 1);
      await tester.tap(find.byTooltip('生成卡片'));
      await tester.pumpAndSettle();
      await capture(tester, key, 'tablet_${name}_note_card', pixelRatio: 1);
      await sideTap(tester, S.sideStats);
      await capture(tester, key, 'tablet_${name}_stats', pixelRatio: 1);
      await sideTap(tester, S.sideLibrary);
      await capture(tester, key, 'tablet_${name}_library', pixelRatio: 1);
      await sideTap(tester, S.sideBooklists);
      await capture(tester, key, 'tablet_${name}_booklists', pixelRatio: 1);
      await sideTap(tester, S.sideShelf);
      await tester.tap(find.byType(AiFab));
      await tester.pumpAndSettle();
      await capture(tester, key, 'tablet_${name}_ai_middle', pixelRatio: 1);
      final c = ProviderScope.containerOf(tester.element(find.byType(AiFab)));
      await tester.runAsync(
        () => c.read(tabletPrefsProvider.notifier).setAiDock(AiDockSide.right),
      );
      await tester.pumpAndSettle();
      await capture(tester, key, 'tablet_${name}_ai_right', pixelRatio: 1);
      await tester.tap(find.byTooltip(S.aiCloseDock));
      await tester.pumpAndSettle();
      await sideTap(tester, S.tabMe);
      await capture(tester, key, 'tablet_${name}_me', pixelRatio: 1);
      await tester.tap(find.text(S.settingsTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.catTablet));
      await tester.pumpAndSettle();
      await capture(tester, key, 'tablet_${name}_settings', pixelRatio: 1);
      await tester.tap(find.byTooltip(S.sideCollapse));
      await tester.pumpAndSettle();
      await capture(tester, key, 'tablet_${name}_rail', pixelRatio: 1);
      await app.unmount(tester);
    });
  }

  testWidgets('平板横屏：阅读页', (tester) async {
    await fonts(tester);
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    // 纸纹背景：两页合起来是一整张纸
    await tester.runAsync(
      () => app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: ReaderSettings.key,
              value: jsonEncode(
                const ReaderSettings(theme: ReaderTheme.aged).toJson(),
              ),
            ),
          ),
    );
    tester.view.physicalSize = const Size(1280, 853) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: TxtReaderView(book: book),
          ),
        ),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    await capture(tester, key, 'tablet_land_reader', pixelRatio: 1);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'tablet_land_reader_settings', pixelRatio: 1);
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('章节标题样式、章末样式、注释标记', (tester) async {
    await fonts(tester);
    await app.addBook(
      'e1',
      '三体',
      format: 'epub',
      content: buildEpub(
        chapters: {
          'c1.xhtml':
              '<h1>第十四章 红岸之三</h1>'
              '<p>红岸工程部分文件，这批文件的解密时间是叶文洁向汪淼讲述红岸内幕三年之后。</p>'
              '<p>一、世界基础科学研究趋势中一个被忽略的重要问题'
              '<a epub:type="noteref" href="#n1">[1]</a>（原载《内部参考》）</p>'
              '<p>渐进型：基础理论成果被逐步转化为应用技术，技术逐渐积累，最后产生突破。</p>'
              '<p>突变型：基础理论成果被迅速转化为实用技术，产生技术突变。</p>'
              '<aside epub:type="footnote" id="n1"><p>内部参考：只在一定范围内发行的刊物。</p></aside>',
        },
      ),
    );
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    final shots = [
      (TitleStyle.bar, ChapterEnd.flower, ReaderTheme.white),
      (TitleStyle.center, ChapterEnd.dots, ReaderTheme.rice),
      (TitleStyle.numeral, ChapterEnd.wave, ReaderTheme.white),
      (TitleStyle.minimal, ChapterEnd.line, ReaderTheme.night),
    ];
    for (final (title, end, theme) in shots) {
      await tester.runAsync(
        () => app.db
            .into(app.db.settings)
            .insertOnConflictUpdate(
              SettingsCompanion.insert(
                key: ReaderSettings.key,
                value: jsonEncode(
                  ReaderSettings(
                    titleStyle: title,
                    chapterEnd: end,
                    theme: theme,
                  ).toJson(),
                ),
              ),
            ),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: app.overrides,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: EpubReaderView(book: book),
            ),
          ),
        ),
      );
      await waitFor(tester, () async => currentPainter(tester) != null);
      await tester.pump(const Duration(milliseconds: 300));
      await capture(tester, key, 'reader_title_${title.name}', pixelRatio: 1);
      await app.unmount(tester);
      await tester.pump(const Duration(seconds: 5));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
  });

  testWidgets('导入：+ 号菜单、扫描结果', (tester) async {
    await fonts(tester);
    await app.addBook('a', '三体');
    ImportChannel.debugScanSupported = true;
    addTearDown(() => ImportChannel.debugScanSupported = null);
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: appWidget()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(S.importBooks));
    await tester.pumpAndSettle();
    await capture(tester, key, 'import_menu');
    Navigator.of(tester.element(find.text(S.importWifi))).pop();
    await tester.pumpAndSettle();

    FoundBook f(String name, int kb, String folder, int day) => FoundBook(
      name: name,
      folder: folder,
      size: kb * 1024,
      modified: DateTime(2026, 11, day),
      path: '/storage/emulated/0/$folder/$name',
    );
    unawaited(
      Navigator.of(
        tester.element(find.byType(BookshelfPage)),
        rootNavigator: true,
      ).push(
        MaterialPageRoute<void>(
          builder: (_) => ScanResultsPage(
            title: S.scanSmartTitle,
            scan: () async => [
              f('三体.epub', 1, 'Download', 3),
              f('球状闪电.epub', 860, 'Download/WeiXin', 12),
              f('乡村教师.epub', 412, 'Books', 20),
              f('《青石镇旧事》作者：林远.txt', 1830, 'Download/QQ', 1),
              f('明朝那些事儿.txt', 9620, 'Books/历史', 8),
              f('readme.txt', 3, 'Download', 2),
              f('人类简史.pdf', 15300, 'Documents', 15),
              f('沙丘.azw3', 2100, 'Download/WeiXin', 22),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await capture(tester, key, 'import_scan_results');
    await app.unmount(tester);
  });

  testWidgets('设置：章节标题、章末样式的预览', (tester) async {
    await fonts(tester);
    tester.view.physicalSize = const Size(393, 460) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    var s = const ReaderSettings(titleStyle: TitleStyle.bar);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => TitleStylePicker(
                settings: s,
                onChanged: (v) => set(() => s = v),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await capture(tester, key, 'settings_title_styles');
  });

  testWidgets('阅读页 + 快捷设置面板', (tester) async {
    await fonts(tester);
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: TxtReaderView(book: book),
          ),
        ),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    await capture(tester, key, 'reader_page');
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await capture(tester, key, 'reader_menu');
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'reader_settings');
    await tester.tap(find.text('更多设置'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'reader_more_settings');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('AI 问答：阅读页入口、聊天窗口、设置页', (tester) async {
    await fonts(tester);
    await app.addBook('b1', '青石镇旧事', author: '林远');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    File(p.join(aiDir(app.paths), 'config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode(
          AiSettings(
            models: [
              fakeAiConfig.copyWith(
                usage: const AiUsage(
                  requests: 37,
                  input: 412800,
                  output: 26350,
                ),
              ),
              const AiConfig(
                id: 'm2',
                preset: 'kimi',
                baseUrl: 'https://api.moonshot.cn/v1',
                model: 'moonshot-v1-32k',
                apiKey: 'sk-kimi',
              ),
            ],
            defaultId: 'm1',
          ).toJson(),
        ),
      );
    AiChatStore(app.paths).save(AiChatStore.bookScope('b1'), const [
      AiMessage('user', '白露和孟川是什么关系？'),
      AiMessage(
        'assistant',
        '到目前为止，书里还没有直接交代两人的关系，但有几处线索：\n\n'
            '- **同在青石镇**：第一章里两人都在客栈附近出现。\n'
            '- **都在等人**：白露推开旧书时，孟川正握紧马车的缰绳。\n\n'
            '后面的情节可能会揭晓，我先不剧透。',
      ),
    ]);
    final log = FakeAiLog();
    AiChatPanel.debugClient = (c) =>
        FakeAiClient(c, log, reply: const ['第一章里，白露在客栈推开旧书，', '许念、孟川陆续出场……']);
    addTearDown(() => AiChatPanel.debugClient = null);
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: TxtReaderView(book: book),
          ),
        ),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await capture(tester, key, 'ai_reader_menu');
    await tester.tap(find.byTooltip(S.aiAskBook));
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_chat');
    await tester.tap(find.text(S.aiBookQuick.first));
    await waitFor(tester, () async => log.systems.isNotEmpty);
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_chat_reply');
    await tester.tap(find.byTooltip(S.aiSwitchChat));
    await waitFor(
      tester,
      () async => find.text(S.aiChatsShelf).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_chat_switch');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(S.aiSetTitle));
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_settings');
    await tester.drag(
      find
          .descendant(
            of: find.byType(AiSettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -1400),
    );
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_settings_bottom');
    await tester.drag(
      find
          .descendant(
            of: find.byType(AiSettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, 3000),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aiAddModel));
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_model_add');
    await tester.tap(find.text('其他'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_model_custom');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.drag(
      find
          .descendant(
            of: find.byType(AiSettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aiImageGuideTitle));
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_settings_image');
    await tester.tap(find.text(S.aiAddImageModel));
    await tester.pumpAndSettle();
    await capture(tester, key, 'ai_model_image');
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('PDF 卡片阅读：卡片流、接上、小地图、长按看原页', (tester) async {
    FeatureFlags.pdfCards = true;
    addTearDown(() => FeatureFlags.pdfCards = false);
    await fonts(tester);
    // 假的原生渲染：用 test/fixtures/pdf 里真正渲染出来的两页
    final pages = <(int, int, Uint8List)>[];
    await tester.runAsync(() async {
      for (final name in ['paper_p1.png', 'paper_p2.png']) {
        final codec = await ui.instantiateImageCodec(
          File('test/fixtures/pdf/$name').readAsBytesSync(),
        );
        final img = (await codec.getNextFrame()).image;
        final data = await img.toByteData();
        pages.add((img.width, img.height, data!.buffer.asUint8List()));
      }
    });
    Map<String, Object> crop(
      int page,
      double l,
      double t,
      double r,
      double b,
      int w,
    ) {
      final (sw, sh, src) = pages[page];
      final h = max(1, (w * (b - t) * sh / ((r - l) * sw)).round());
      final out = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        final sy = ((t + (b - t) * y / h) * sh).floor().clamp(0, sh - 1);
        for (var x = 0; x < w; x++) {
          final sx = ((l + (r - l) * x / w) * sw).floor().clamp(0, sw - 1);
          final i = (sy * sw + sx) * 4, o = (y * w + x) * 4;
          out[o] = src[i];
          out[o + 1] = src[i + 1];
          out[o + 2] = src[i + 2];
          out[o + 3] = 255;
        }
      }
      return {'width': w, 'height': h, 'pixels': out};
    }

    const channel = MethodChannel('dabeidushu/pdf');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final a = (call.arguments as Map?) ?? const {};
          switch (call.method) {
            case 'open':
              return {
                'id': 1,
                'widths': [595, 595],
                'heights': [842, 842],
              };
            case 'render':
              return crop(a['page'] as int, 0, 0, 1, 1, a['width'] as int);
            case 'renderRegion':
              return crop(
                a['page'] as int,
                a['l'] as double,
                a['t'] as double,
                a['r'] as double,
                a['b'] as double,
                a['width'] as int,
              );
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await app.addBook('p', '版面切分的合成研究', format: 'pdf');
    await tester.runAsync(
      () => app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(key: 'pdf.mode.p', value: 'cards'),
          ),
    );
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: PdfReaderView(book: book),
          ),
        ),
      ),
    );
    Future<void> settle([int n = 30]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle(60);
    await capture(tester, key, 'pdf_cards');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await settle();
    await capture(tester, key, 'pdf_cards_scrolled');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1400));
    await settle();
    await capture(tester, key, 'pdf_cards_join');
    await tester.longPress(find.byType(RawImage).at(1));
    await settle(10);
    await capture(tester, key, 'pdf_card_original');
    await tester.tapAt(const Offset(20, 300));
    await settle(5);
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('内置封面一览', (tester) async {
    await fonts(tester);
    const titles = [
      ('海风下', '蕾切尔·卡森'),
      ('雨季往事（精校版）', '马伊'),
      ('Quiet Years', 'Noah Bell'),
      ('星海拾遗', '林远舟'),
    ];
    Widget row(CoverStyle s) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              S.coverStyleNames[s.index],
              style: const TextStyle(fontSize: 11),
            ),
          ),
          for (final (i, (t, a)) in titles.indexed)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: SizedBox(
                width: i == 3 ? 46 : 88,
                height: i == 3 ? 66 : 126,
                child: BookCover(
                  title: t,
                  author: a,
                  format: 'txt',
                  style: s,
                  seed: '$t$i',
                ),
              ),
            ),
        ],
      ),
    );
    await shot(
      tester,
      'covers_all',
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: Material(
          color: const Color(0xFFF2F1EC),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [for (final s in CoverStyle.values) row(s)],
            ),
          ),
        ),
      ),
      size: const Size(440, 1300),
    );
  });

  testWidgets('阅读背景图、自动阅读（聚焦、折页、面板）', (tester) async {
    await fonts(tester);
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    await tester.runAsync(
      () => app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: ReaderSettings.key,
              value: jsonEncode(
                const ReaderSettings(theme: ReaderTheme.rice).toJson(),
              ),
            ),
          ),
    );
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: TxtReaderView(book: book),
          ),
        ),
      ),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester)?.layout.typography.texture != null,
    );
    await capture(tester, key, 'reader_paper');
    final size = tester.getSize(find.byType(TxtReaderView));
    final middle = Offset(size.width / 2, size.height / 2);
    await tester.tapAt(middle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await capture(tester, key, 'reader_menu_auto');
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'reader_settings_paper');
    await tester.tapAt(const Offset(20, 100));
    await tester.pumpAndSettle();

    // 上下自动滚动：滚一会儿，正在读的那段亮着
    await tester.tapAt(middle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byTooltip('自动阅读'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await capture(tester, key, 'auto_scroll');
    await tester.tap(find.byType(AutoReadButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await capture(tester, key, 'auto_sheet');

    // 换成左右翻页：到时间从右上角折过去（截折到一半的样子）
    await tester.tap(find.text('左右翻页'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.tapAt(const Offset(20, 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    await capture(tester, key, 'auto_curl');
    await tester.pump(const Duration(seconds: 2));
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('书架：在读区卡片堆叠', (tester) async {
    await fonts(tester);
    await tester.runAsync(() => books(tester));
    await tester.runAsync(
      () => app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: ShelfPrefsController.key,
              value: jsonEncode(
                const ShelfPrefs(style: ReadingStyle.cards).toJson(),
              ),
            ),
          ),
    );
    final key = GlobalKey();
    await shot(
      tester,
      'shelf_cards',
      RepaintBoundary(key: key, child: appWidget()),
      settle: () async {
        await tester.pumpAndSettle();
        final c = ProviderScope.containerOf(
          tester.element(find.byType(BookshelfPage)),
        );
        c.read(sessionReadsProvider.notifier)
          ..opened('d')
          ..opened('k')
          ..opened('a');
        await tester.pumpAndSettle();
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pumpAndSettle();
        }
      },
    );
    // 往左滑到一半：看得到下面那张
    final g = await tester.startGesture(
      tester.getCenter(find.byType(ReadingCards)),
    );
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-60, 0));
    await tester.pump();
    await capture(tester, key, 'shelf_cards_swipe');
    await g.up();
    await tester.pumpAndSettle();
    await app.unmount(tester);
  });

  testWidgets('阅读页选文字：选中两段、操作栏；划线和高亮', (tester) async {
    await fonts(tester);
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: TxtReaderView(book: book),
          ),
        ),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width * 0.85, size.height / 2));
    await tester.pumpAndSettle();
    final painter = currentPainter(tester)!;
    final l = painter.layout;
    final body = l.geometry.body;
    final frags = [
      for (final f in painter.page.fragments.skip(1))
        if (!l.paragraphs[f.para].isTitle &&
            l.paragraphs[f.para].text.trim().isNotEmpty)
          f,
    ];
    // 先存两条划线（第三段波浪线、第四段高亮）
    final marks = MarkRepository(app.db);
    ParaPosition at(PageFragment f, int c) {
      final x = l.paragraphs[f.para];
      return ParaPosition(x.offset, c, x.text.length);
    }

    // 和阅读页里一样在测试的时钟里写（数据库的读写由 waitFor 推进）
    unawaited(
      marks.add(
        'b1',
        [NoteAnchor(start: at(frags[2], 0), end: at(frags[2], 20))],
        MarkStyle.wave,
        MarkColor.red,
      ),
    );
    unawaited(
      marks.add(
        'b1',
        [NoteAnchor(start: at(frags[3], 4), end: at(frags[3], 30))],
        MarkStyle.highlight,
        MarkColor.yellow,
      ),
    );
    await waitFor(
      tester,
      () async => currentPainter(tester)!.decorations.length >= 2,
      reason: '划线没画出来',
    );
    await capture(tester, key, 'reader_marks');

    await tester.tap(find.byTooltip('随笔记'));
    await tester.pump();
    await capture(tester, key, 'reader_select_start');
    for (final f in frags.take(2)) {
      await tester.tapAt(Offset(body.left + 30, body.top + f.y + 8));
      await tester.pumpAndSettle();
    }
    await capture(tester, key, 'reader_select');
    // 拖动中：框里不蒙，四个角的粗线
    final from = Offset(body.left + 40, body.top + frags[1].y + 8);
    final drag = await tester.startGesture(from);
    await drag.moveTo(from + const Offset(0, 40));
    await drag.moveTo(from + const Offset(20, 110));
    await tester.pump();
    await capture(tester, key, 'reader_select_drag');
    await drag.up();
    await tester.pumpAndSettle();
    // 顶部提示
    await tester.tap(find.bySemanticsLabel('复制'));
    await waitFor(tester, () async => find.text('已复制').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    await capture(tester, key, 'reader_toast');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('听书：右侧耳机图标和听书面板', (tester) async {
    await fonts(tester);
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    await tester.runAsync(
      () => BookRepository(
        app.db,
        app.paths,
      ).setSetting('tts.backgroundGuide', '1'),
    );
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final engine = FakeTtsEngine();
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [
            ...app.overrides,
            ttsEngineProvider.overrideWithValue(engine),
            listenMediaProvider.overrideWithValue(FakeListenMedia()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: TxtReaderView(book: book),
          ),
        ),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('听书'));
    await waitFor(tester, () async => engine.spoken.isNotEmpty);
    await tester.pumpAndSettle();
    await capture(tester, key, 'listen_button');
    await tester.tap(find.bySemanticsLabel('听书面板'));
    await waitFor(tester, () async => find.text('声音 2').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await capture(tester, key, 'listen_sheet');
    await tester.tap(find.byTooltip('退出听书'));
    await tester.pumpAndSettle();
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('深色阅读主题的面板', (tester) async {
    await fonts(tester);
    await app.addBook('b1', '测试书');
    File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
        .writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    await tester.runAsync(
      () => app.db
          .into(app.db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: ReaderSettings.key,
              value: '{"theme":"night","followSystem":false}',
            ),
          ),
    );
    final book = (await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    ))!;
    tester.view.physicalSize = const Size(393, 852) * 3;
    tester.view.devicePixelRatio = 3;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: app.overrides,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: TxtReaderView(book: book),
          ),
        ),
      ),
    );
    await waitFor(tester, () async => currentPainter(tester) != null);
    final size = tester.getSize(find.byType(TxtReaderView));
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await capture(tester, key, 'reader_settings_dark');
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });
}

// 让分析器知道用到了 rendering（capture 里用）
// ignore: unused_element
typedef _R = RenderRepaintBoundary;
