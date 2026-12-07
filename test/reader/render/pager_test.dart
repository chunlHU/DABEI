import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/pager.dart';
import 'package:dabeidushu/features/txt/chapter_indexer.dart';
import 'package:dabeidushu/features/txt/txt_index_store.dart';
import 'package:dabeidushu/features/txt/txt_session.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_db.dart';

final _labels = IndexLabels(preamble: '开头', section: (n) => '第 $n 节');
const _geometry = PageGeometry(
  size: Size(390, 840),
  body: Rect.fromLTRB(24, 60, 366, 800),
);

void main() {
  late AppDatabase db;
  late TxtSession session;
  late BookPager pager;

  setUp(() async {
    db = createTestDatabase();
    session = await TxtSession.open(
      bookId: 'b',
      path: '${TxtFixtures.dir}/std_chinese_gbk.txt',
      store: TxtIndexStore(db),
      labels: _labels,
    );
    await session.prepare(0);
    await session.buildIndex();
    await session.leaveTemporary(0);
    pager = BookPager(
      session: session,
      typography: const ReaderTypography(),
      geometry: _geometry,
    );
  });

  tearDown(() async {
    pager.dispose();
    session.dispose();
    await db.close();
  });

  /// 等后台预读（相邻章节）完成
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  test('跨章翻页：相邻章节已经排好，翻到章末直接进入下一章第一页，不需要等', () async {
    await pager.open(3);
    await settle();
    final pages = pager.current!.pageCount;
    for (var i = 1; i < pages; i++) {
      expect(pager.goNext(), isTrue);
    }
    expect(pager.next, isNotNull, reason: '下一章应已排好');
    expect(pager.next!.section, 4);
    expect(pager.goNext(), isTrue);
    expect(pager.section, 4);
    expect(pager.current!.index, 0);
    // 往回翻到上一章的最后一页
    expect(pager.goPrev(), isTrue);
    expect(pager.section, 3);
    expect(pager.current!.index, pages - 1);
  });

  group('两页并排', () {
    // 页面矮一些：一章多排几页
    const spread = PageGeometry(
      size: Size(390, 300),
      body: Rect.fromLTRB(24, 40, 366, 260),
      spread: true,
    );

    test('一次翻两页，每章从左页开始；章末单出来的一页右边空着', () async {
      await pager.setGeometry(spread);
      await pager.open(3);
      await settle();
      final pages = pager.current!.pageCount;
      expect(pages, greaterThan(2));
      expect(pager.visible.map((r) => r.index), [0, 1]);
      final starts = [0];
      while (pager.section == 3) {
        expect(pager.goNext(), isTrue);
        if (pager.section == 3) starts.add(pager.current!.index);
      }
      expect(starts, [for (var i = 0; i < pages; i += 2) i]);
      expect(pager.current!.index, 0, reason: '下一章从左页开始');
      // 往回翻到上一章最后一屏：和往后翻时一样的配对
      expect(pager.goPrev(), isTrue);
      expect(pager.section, 3);
      expect(pager.current!.index, starts.last);
      expect(
        pager.rightOf(pager.current!)?.index,
        pages.isEven ? pages - 1 : null,
      );
    });

    test('进度按两页都读完算；换成两页并排时页首还是同一个字', () async {
      await pager.open(6);
      await settle();
      pager.goNext();
      final before = pager.position!;
      await pager.setGeometry(spread);
      expect(pager.position!.offset, before.offset);
      expect(pager.position!.char, before.char);
      final cur = pager.current!;
      final third = cur.index + 2 < cur.pageCount
          ? cur.layout.pages[cur.index + 2].startOffset
          : cur.layout.content.end;
      expect(pager.pageEndOffset, third);
    });

    test('窄的、竖着的屏幕不并排；并排时每页一半宽', () {
      expect(PageGeometry.canSpread(const Size(1280, 800)), isTrue);
      expect(PageGeometry.canSpread(const Size(800, 1280)), isFalse);
      expect(PageGeometry.canSpread(const Size(851, 393)), isFalse);
      final g = PageGeometry.forScreen(
        const Size(1280, 800),
        EdgeInsets.zero,
        spread: true,
      );
      expect(g.size.width, 640);
      expect(g.body.left, greaterThanOrEqualTo(640 * 0.065 - 0.01));
    });
  });

  test('记住的位置重新打开，回到同一页', () async {
    await pager.open(5);
    await settle();
    pager
      ..goNext()
      ..goNext();
    final pos = pager.position!;
    final page = pager.current!.index;
    final again = BookPager(
      session: session,
      typography: const ReaderTypography(),
      geometry: _geometry,
    );
    addTearDown(again.dispose);
    await again.open(await session.sectionAt(pos.offset), pos);
    expect(again.section, pager.section);
    expect(again.current!.index, page);
  });

  test('屏幕尺寸变化后重新排版，阅读位置不变', () async {
    await pager.open(6);
    await settle();
    pager.goNext();
    final before = pager.position!;
    await pager.setGeometry(
      const PageGeometry(
        size: Size(500, 700),
        body: Rect.fromLTRB(24, 60, 476, 660),
      ),
    );
    // 新的页面从原来页首那个字所在的行开始
    final page = pager.current!.page;
    final para = pager.current!.layout.paragraphs.firstWhere(
      (p) => p.offset == before.offset,
    );
    expect(page.startOffset, before.offset);
    expect(page.startChar, para.charOfLine(para.lineOfChar(before.char)));
  });

  test('临时首屏里读到的位置，换成正式章节后页面一字不差（不会上下错几行）', () async {
    // 临时首屏：从文件开头连续排版（开头、第一章……接在一起）
    final temp = await TxtSession.open(
      bookId: 'temp',
      path: '${TxtFixtures.dir}/std_chinese_gbk.txt',
      store: TxtIndexStore(db),
      labels: _labels,
    );
    addTearDown(temp.dispose);
    await temp.prepare(0);
    final tp = BookPager(
      session: temp,
      typography: const ReaderTypography(),
      geometry: _geometry,
    );
    addTearDown(tp.dispose);
    await tp.open(0);
    final positions = <ParaPosition>[];
    for (var i = 0; i < 12; i++) {
      positions.add(tp.position!);
      if (!tp.goNext()) break;
    }
    expect(positions.length, greaterThan(5));
    // 正式章节：每章从新的一页开始，自然分页和临时首屏不同；按位置打开时以它为页首
    for (final pos in positions) {
      await pager.open(await session.sectionAt(pos.offset), pos);
      final page = pager.current!.page;
      expect((page.startOffset, page.startChar), (pos.offset, pos.char));
    }
  });

  test('第一页和最后一页', () async {
    await pager.open(0);
    expect(pager.atStart, isTrue);
    expect(pager.previous, isNull);
    final last = session.sectionCount - 1;
    await pager.open(last);
    final l = pager.current!.layout;
    for (var i = 1; i < l.pageCount; i++) {
      pager.goNext();
    }
    expect(pager.atEnd, isTrue);
    expect(pager.goNext(), isFalse);
  });

  test('只保留当前章和前后各一章的排版结果', () async {
    for (var s = 10; s < 20; s++) {
      await pager.open(s);
      await settle();
    }
    expect(pager.previous, isNotNull);
    expect(pager.next, isNotNull);
  });

  test('换排版设置：新的当前章排好之前旧页面一直在（不闪白），换完页首还是同一个字', () async {
    await pager.open(5);
    await settle();
    pager
      ..goNext()
      ..goNext();
    final before = pager.position!;
    final oldRef = pager.current!;
    var blank = false;
    void check() => blank = blank || pager.current == null;
    pager.addListener(check);
    final f = pager.update(typography: const ReaderTypography(fontSize: 23));
    expect(pager.current!.key, oldRef.key, reason: '排好之前还显示旧的页');
    await f;
    pager.removeListener(check);
    expect(blank, isFalse);
    expect(pager.typography.fontSize, 23);
    final page = pager.current!.page;
    final para = pager.current!.layout.paragraphs.firstWhere(
      (p) => p.offset == before.offset,
    );
    expect(page.startOffset, before.offset);
    expect(page.startChar, para.charOfLine(para.lineOfChar(before.char)));
  });

  test('连续改设置：只有最后一次生效', () async {
    await pager.open(2);
    final a = pager.update(typography: const ReaderTypography(fontSize: 20));
    final b = pager.update(typography: const ReaderTypography(fontSize: 22));
    await Future.wait([a, b]);
    expect(pager.typography.fontSize, 22);
    expect(pager.current!.layout.typography.fontSize, 22);
  });

  test('有一章读不出来（出错）时放一页说明，后面照样能往后翻', () async {
    final broken = BookPager(
      session: _BrokenSource(),
      typography: const ReaderTypography(),
      geometry: _geometry,
    );
    addTearDown(broken.dispose);
    await broken.open(0);
    await settle();
    while (broken.current!.index < broken.current!.pageCount - 1) {
      expect(broken.goNext(), isTrue);
    }
    expect(broken.next, isNotNull, reason: '出错的那一章也要有一页');
    expect(broken.goNext(), isTrue);
    expect(broken.section, 1);
    final text = broken.current!.layout.paragraphs.first.text;
    expect(text, contains('出错'));
    expect(text, contains('坏掉的一章'));
    await settle();
    expect(broken.goNext(), isTrue, reason: '还能翻到后面一章');
    expect(broken.section, 2);
  });

  test('直接打开（目录跳转）读不出来的一章：也是一页说明，不会打不开', () async {
    final broken = BookPager(
      session: _BrokenSource(),
      typography: const ReaderTypography(),
      geometry: _geometry,
    );
    addTearDown(broken.dispose);
    await broken.open(1, const ParaPosition(5));
    expect(broken.section, 1);
    expect(broken.current!.layout.paragraphs.first.text, contains('出错'));
  });
}

/// 三章，第二章读的时候出错
class _BrokenSource implements SectionSource {
  @override
  int get sectionCount => 3;

  @override
  Future<SectionContent> sectionContent(int i) async {
    if (i == 1) throw StateError('坏掉的一章');
    return SectionContent.txt(
      index: i,
      start: i * 1000,
      end: (i + 1) * 1000,
      paragraphs: [
        for (var k = 0; k < 20; k++)
          (offset: i * 1000 + k * 40, text: '第${i + 1}章第$k段。正文内容正文内容。'),
      ],
      titles: const {},
    );
  }
}
