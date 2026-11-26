import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/txt/chapter_indexer.dart';
import 'package:dabeidushu/features/txt/codec/txt_encoding.dart';
import 'package:dabeidushu/features/txt/txt_index_store.dart';
import 'package:dabeidushu/features/txt/txt_session.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_db.dart';

final _labels = IndexLabels(preamble: '开头', section: (n) => '第 $n 节');

void main() {
  late AppDatabase db;
  late TxtIndexStore store;

  setUp(() {
    db = createTestDatabase();
    store = TxtIndexStore(db);
  });
  tearDown(() => db.close());

  Future<TxtSession> open(String name, {TxtEncoding? encoding}) =>
      TxtSession.open(
        bookId: name,
        path: '${TxtFixtures.dir}/$name.txt',
        store: store,
        labels: _labels,
        encoding: encoding,
      );

  test('首次打开：先显示临时首屏，后台生成目录，完成后换成正式章节', () async {
    final s = await open('std_chinese_gbk');
    addTearDown(s.dispose);
    expect(s.status.value.ready, isFalse);

    expect(await s.prepare(s.src.bomLength), 0);
    expect(s.temporary, isTrue);
    expect(s.sectionCount, 1);
    final temp = await s.sectionContent(0);
    expect(temp.textBlocks.map((p) => p.text), contains(startsWith('第一章')));
    // 临时首屏没有目录：像标题的段落按标题显示
    expect(
      temp.textBlocks.where((b) => b.style.role == BlockRole.title),
      isNotEmpty,
    );

    await s.buildIndex();
    expect(s.status.value.ready, isTrue);
    final chapters = TxtFixtures.chapters('std_chinese_gbk');
    final tenth = chapters[9]['offset'] as int;
    final idx = await s.leaveTemporary(tenth + 20);
    expect(s.temporary, isFalse);
    expect((await s.chapter(idx)).title, chapters[9]['title']);
    final content = await s.sectionContent(idx);
    final first = content.textBlocks.first;
    expect(first.offset, tenth);
    expect(first.text, chapters[9]['title']);
    expect(first.style.role, BlockRole.title);
    expect(first.generated, isFalse, reason: '原文有标题行，不用补');
    expect(
      content.textBlocks.skip(1).where((b) => b.style.role == BlockRole.title),
      isEmpty,
    );
  });

  test('再次打开：直接是正式目录，只查当前章节', () async {
    final first = await open('volumes_continuous');
    await first.buildIndex();
    first.dispose();

    final s = await open('volumes_continuous');
    addTearDown(s.dispose);
    expect(s.status.value.ready, isTrue);
    final chapters = TxtFixtures.chapters('volumes_continuous');
    final c = chapters[30];
    final idx = await s.prepare((c['offset'] as int) + 50);
    expect(s.temporary, isFalse);
    expect((await s.chapter(idx)).title, c['title']);
    expect(s.loadedToc, isNull); // 完整目录还没读
    final toc = await s.toc();
    expect(toc.where((t) => t.level == 1), hasLength(4));
  });

  test('切换编码后目录失效，需要重建', () async {
    final s = await open('std_chinese_gbk');
    await s.buildIndex();
    s.dispose();
    final wrong = await open('std_chinese_gbk', encoding: TxtEncoding.big5);
    addTearDown(wrong.dispose);
    expect(wrong.status.value.ready, isFalse);
    expect(wrong.src.encoding, TxtEncoding.big5);
  });

  test('没有章节的书：兜底分节补标题', () async {
    final s = await open('no_chapters');
    addTearDown(s.dispose);
    await s.prepare(0);
    await s.buildIndex();
    await s.leaveTemporary(0);
    final c = await s.sectionContent(1);
    final heading = c.textBlocks.first;
    expect(heading.text, '第 2 节');
    expect(heading.generated, isTrue);
    expect(
      c.textBlocks.skip(1).where((b) => b.style.role == BlockRole.title),
      isEmpty,
    );
  });

  test('阅读进度：保存字节偏移量和百分比，重新打开读回来', () async {
    final tmp = Directory.systemTemp.createTempSync('dabei_progress_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final repo = BookRepository(db, AppPaths(tmp.path));
    expect(await repo.loadTxtPosition('b'), isNull);
    await repo.saveTxtProgress('b', const ParaPosition(12345), 0.25);
    await repo.saveTxtProgress('b', const ParaPosition(23456, 37, 120), 0.5);
    expect(await repo.loadTxtPosition('b'), const ParaPosition(23456, 37, 120));
    expect((await db.select(db.progress).getSingle()).percent, 0.5);
    // EPUB 的位置另外记章节序号；不会被当成 TXT 位置读出来
    const epub = ReadingLocation(ParaPosition(88, 3, 40), spine: 7);
    await repo.saveProgress('e', epub, 0.3);
    expect(await repo.loadLocation('e'), epub);
    expect(await repo.loadTxtPosition('e'), isNull);
  });

  test('进度百分比与偏移量互相换算', () async {
    final s = await open('std_arabic_utf8');
    addTearDown(s.dispose);
    expect(s.percentOf(s.src.bomLength), 0);
    expect(s.percentOf(s.src.length), 1);
    expect(s.percentOf(s.offsetOfPercent(0.5)), closeTo(0.5, 0.001));
  });
}
