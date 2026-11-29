import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/pdf/cards/card_feed.dart';
import 'package:dabeidushu/features/pdf/cards/card_store.dart';
import 'package:dabeidushu/features/pdf/cards/page_segmenter.dart';
import 'package:dabeidushu/features/pdf/engine/scan_probe.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

CardRegion card(
  double top,
  double bottom, {
  int column = 0,
  bool endsFull = false,
  bool indented = false,
  String? margin,
  CardKind kind = CardKind.text,
}) => CardRegion(
  left: column == 1 ? 0.52 : 0.08,
  top: top,
  right: column == 1 ? 0.92 : 0.48,
  bottom: bottom,
  column: column,
  endsFull: endsFull,
  startsIndented: indented,
  margin: margin,
  kind: kind,
);

void main() {
  group('卡片流', () {
    test('换栏、换页处有"接上"；像同一段的标出建议；默认不拼，点了才拼', () {
      final layouts = {
        0: PageLayout(
          page: 0,
          cards: [
            card(0.1, 0.5),
            card(0.5, 0.9, endsFull: true), // 左栏最后一张：一句话没完
            card(0.1, 0.5, column: 1), // 右栏第一张：开头没缩进 → 建议接上
            card(0.5, 0.9, column: 1, endsFull: true),
          ],
        ),
        1: PageLayout(
          page: 1,
          cards: [card(0.1, 0.5, indented: true)], // 新的一段 → 不建议
        ),
      };
      List<FeedItem> feed(Set<String> joins) => buildFeed(
        from: 0,
        to: 2,
        layouts: layouts,
        votes: MarginVotes(),
        joins: joins,
      );
      final plain = feed({});
      final joins = plain.whereType<FeedJoin>().toList();
      expect(joins.length, 2, reason: '换栏一处、换页一处');
      expect(joins[0].id, cardId(0, 2));
      expect(joins[0].suggested, isTrue);
      expect(joins[1].id, cardId(1, 0));
      expect(joins[1].suggested, isFalse);
      expect(plain.whereType<FeedCard>().length, 5, reason: '默认不拼');

      final joined = feed({cardId(0, 2)});
      final cards = joined.whereType<FeedCard>().toList();
      expect(cards.length, 4);
      expect([for (final p in cards[1].parts) p.index], [1, 2]);
      expect(
        joined.whereType<FeedJoin>().first.joined,
        isTrue,
        reason: '显示"拆开"',
      );
    });

    test('从通栏（标题、摘要）进到分栏不放"接上"', () {
      final feed = buildFeed(
        from: 0,
        to: 1,
        layouts: {
          0: PageLayout(
            page: 0,
            cards: [
              card(0.1, 0.3, column: -1, endsFull: true),
              card(0.35, 0.9),
            ],
          ),
        },
        votes: MarginVotes(),
        joins: const {},
      );
      expect(feed.whereType<FeedJoin>(), isEmpty);
    });

    test('确认了的页眉页脚不显示；第一页的不去掉；原页显示的页、没切好的页打断拼接', () {
      PageLayout withHeader(int p, List<CardRegion> body) => PageLayout(
        page: p,
        cards: [
          card(0.02, 0.04, margin: 'top', column: -1),
          ...body,
        ],
      );
      final layouts = {
        0: withHeader(0, [card(0.1, 0.9, endsFull: true)]),
        1: withHeader(1, [card(0.1, 0.9, endsFull: true)]),
        2: withHeader(2, [card(0.1, 0.9)]),
        3: const PageLayout(page: 3, cards: [], raw: RawReason.columns),
        4: withHeader(4, [card(0.1, 0.9)]),
      };
      final votes = MarginVotes();
      for (final l in layouts.values) {
        votes.add(l);
      }
      final feed = buildFeed(
        from: 0,
        to: 6,
        layouts: layouts,
        votes: votes,
        joins: const {},
      );
      final cards = feed.whereType<FeedCard>().toList();
      // 第 0 页的页眉留着，1、2、4 页的去掉
      expect(cards.where((c) => c.first.card.margin != null).length, 1);
      expect(cards.first.page, 0);
      expect(feed.whereType<FeedRawPage>().single.page, 3);
      expect(feed.whereType<FeedPending>().single.page, 5);
      // 第 4 页第一张不在原页后面接（前面是原页），没有"接上"
      expect(feed.whereType<FeedJoin>().where((j) => j.page == 4), isEmpty);
    });
  });

  test('PDF 卡片上的笔记：位置按页和框记，存取一致，按页排序', () {
    final a = NoteAnchor.pdfCard(
      3,
      const ui.Rect.fromLTRB(0.1, 0.2, 0.5, 0.4),
      chapter: '第 4 页',
      percent: 0.4,
    );
    final back = NoteAnchor.parse(jsonEncode(a.toJson()))!;
    expect(back.isPdf, isTrue);
    expect(back.pdf!.page, 3);
    expect(back.pdf!.rect.top, closeTo(0.2, 1e-4));
    expect(back.chapter, '第 4 页');
    final later = NoteAnchor.pdfCard(
      3,
      const ui.Rect.fromLTRB(0.1, 0.6, 0.5, 0.8),
    );
    final nextPage = NoteAnchor.pdfCard(
      4,
      const ui.Rect.fromLTRB(0.1, 0.1, 0.5, 0.2),
    );
    expect(a.sortKey.$2 < later.sortKey.$2, isTrue);
    expect(later.sortKey.$2 < nextPage.sortKey.$2, isTrue);
    // 普通的笔记位置不受影响
    final txt = NoteAnchor.parse(
      '{"t":"txt","o":10,"c":1,"l":5,"eo":10,"ec":3,"el":5}',
    )!;
    expect(txt.isPdf, isFalse);
  });

  group('扫描件清晰度', () {
    test('在文件字节里找图片对象的宽高（宽高写在 Subtype 前面、后面都行）', () {
      final dir = Directory.systemTemp.createTempSync('scan_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/a.pdf')
        ..writeAsStringSync(
          '%PDF-1.4\n'
          '5 0 obj << /Type /XObject /Subtype /Image /Width 1240 /Height 1754 '
          '/BitsPerComponent 8 /Length 10 >> stream\n0123456789\nendstream endobj\n'
          '6 0 obj << /Width 2480 /Height 3508 /Subtype /Image /Length 3 >> '
          'stream\nabc\nendstream endobj\n'
          '7 0 obj << /Subtype /Image /Width 8 0 R /Height 9 0 R >> endobj\n',
        );
      expect(scanImageSizes(f), [(1240, 1754), (2480, 3508)]);
    });

    test('每页一张大图是扫描件，按页面宽度算清晰度；低于 200 dpi 算偏低', () {
      const a4 = ui.Size(595, 842);
      final pages = List.filled(10, a4);
      // A4 宽 8.27 英寸：1240 像素 ≈ 150 dpi，2480 ≈ 300 dpi
      final low = judgeScan(List.filled(10, (1240, 1754)), pages);
      expect(low.scanned, isTrue);
      expect(low.dpi, closeTo(150, 1));
      expect(low.lowRes, isTrue);
      final sharp = judgeScan(List.filled(10, (2480, 3508)), pages);
      expect(sharp.lowRes, isFalse);
      // 横着放的扫描图：按长边对长边
      expect(
        judgeScan(List.filled(10, (3508, 2480)), pages).dpi,
        closeTo(300, 1),
      );
      // 只有几张插图：不是扫描件
      final text = judgeScan(List.filled(2, (2000, 1500)), pages);
      expect(text.scanned, isFalse);
      expect(text.lowRes, isFalse);
    });
  });

  test('切分结果缓存：存了再读一样；换了文件（大小不同）就作废', () async {
    final dir = Directory.systemTemp.createTempSync('cards_');
    final db = createTestDatabase();
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    final paths = AppPaths(dir.path);
    PdfCardStore store(int size) => PdfCardStore(
      paths: paths,
      repo: BookRepository(db, paths),
      bookId: 'b1',
      fileSize: size,
      pageCount: 3,
    );
    final s = store(100)
      ..saveLayout(PageLayout(page: 1, cards: [card(0.1, 0.4)]));
    await s.flush();
    final again = await store(100).loadLayouts();
    expect(again.keys, [1]);
    expect(again[1]!.cards.single.top, closeTo(0.1, 1e-4));
    expect(await store(200).loadLayouts(), isEmpty);
    // 接上：存在设置里
    await s.saveJoins({'0:2'});
    expect(await store(100).loadJoins(), {'0:2'});
    s.dispose();
  });
}
