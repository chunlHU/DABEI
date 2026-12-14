import 'package:dabeidushu/features/epub/epub_book.dart';
import 'package:dabeidushu/features/epub/toc_tidy.dart';
import 'package:flutter_test/flutter_test.dart';

/// EPUB 目录整理：分级统一成 卷 1 / 章 2，没有序号的正文章节按顺序补"第N章"（卷不补）。
void main() {
  List<EpubTocEntry> toc(List<(String, int)> rows) => [
    for (var i = 0; i < rows.length; i++)
      EpubTocEntry(rows[i].$1, rows[i].$2, i, null),
  ];

  test('两层目录、第二层不是"第N章"：第一层当章补序号，第二层是小节；简介后记不编号', () {
    final out = tidyEpubToc(
      toc([
        ('内容简介', 1),
        ('春', 1),
        ('相逢', 2),
        ('离别', 2),
        ('夏', 1),
        ('重逢', 2),
        ('后记', 1),
      ]),
    );
    expect(out.map((e) => e.level), [2, 2, 3, 3, 2, 3, 2]);
    expect(out.map((e) => e.title), [
      '内容简介',
      '第一章 春',
      '相逢',
      '离别',
      '第二章 夏',
      '重逢',
      '后记',
    ]);
  });

  test('第一层写着卷：卷是 1、章是 2；"卷一"写全成"第一卷"', () {
    final out = tidyEpubToc(
      toc([
        ('出版说明', 1),
        ('卷一 山河', 1),
        ('第一章 雪夜', 2),
        ('第二章 渡口', 2),
        ('卷二 风雨', 1),
        ('第三章 归来', 2),
      ]),
    );
    expect(out.map((e) => e.level), [1, 1, 2, 2, 1, 2]);
    expect(out.map((e) => e.title), [
      '出版说明',
      '第一卷 山河',
      '第一章 雪夜',
      '第二章 渡口',
      '第二卷 风雨',
      '第三章 归来',
    ]);
  });

  test('一层目录：章名没有序号的按顺序补；夹着卷的重新分级', () {
    expect(
      tidyEpubToc(toc([('序', 1), ('楔子', 1), ('雪夜', 1), ('渡口', 1)]))
          .map((e) => e.title),
      ['序', '楔子', '第一章 雪夜', '第二章 渡口'],
    );
    final mixed = tidyEpubToc(
      toc([
        ('目录', 1),
        ('第一卷', 1),
        ('第一章 甲', 1),
        ('第二章 乙', 1),
        ('第二卷', 1),
        ('第三章 丙', 1),
      ]),
    );
    expect(mixed.map((e) => e.level), [1, 1, 2, 2, 1, 2]);
  });

  test('大部分本来就有序号的不补', () {
    final out = tidyEpubToc(
      toc([('第一章 甲', 1), ('第二章 乙', 1), ('第三章 丙', 1), ('尾声', 1)]),
    );
    expect(out.last.title, '尾声');
  });

  test('合集：第一层是一本本书，不补"第N卷"，标题全部照原样', () {
    final out = tidyEpubToc(
      toc([
        ('丛书序', 1),
        ('三 体', 1),
        ('前 言', 2),
        ('1.疯狂年代', 2),
        ('2.寂静的春天', 2),
        ('三体Ⅲ 死神永生', 1),
        ('纪年对照表', 2),
        ('第一部', 2),
        ('【公元1453年5月，魔法师之死】', 3),
        ('三体系列时间线', 1),
      ]),
    );
    expect(out.map((e) => (e.title, e.level)), [
      ('丛书序', 1),
      ('三 体', 1),
      ('前 言', 2),
      ('1.疯狂年代', 2),
      ('2.寂静的春天', 2),
      ('三体Ⅲ 死神永生', 1),
      ('纪年对照表', 2),
      ('第一部', 2),
      ('【公元1453年5月，魔法师之死】', 3),
      ('三体系列时间线', 1),
    ]);
  });

  test('合集：第二层不像章也按合集处理，书名不会被补成"第N章"', () {
    final out = tidyEpubToc(
      toc([
        ('达尔文传', 1),
        ('第一章 童年', 2),
        ('航行', 2),
        ('牛顿传', 1),
        ('第一章 乡间', 2),
        ('苹果', 2),
        ('光学', 2),
      ]),
    );
    expect(out.map((e) => (e.title, e.level)), [
      ('达尔文传', 1),
      ('第一章 童年', 2),
      ('航行', 2),
      ('牛顿传', 1),
      ('第一章 乡间', 2),
      ('苹果', 2),
      ('光学', 2),
    ]);
  });

  test('分卷的书每卷的章各自从 1 编号：照常写全序号，补章号每卷从头数', () {
    final out = tidyEpubToc(
      toc([
        ('第一部 童年', 1),
        ('第一章 雪夜', 2),
        ('渡口', 2),
        ('归来', 2),
        ('第二部 远航', 1),
        ('第一章 启程', 2),
        ('风暴', 2),
      ]),
    );
    expect(out.map((e) => e.title), [
      '第一部 童年',
      '第一章 雪夜',
      '第二章 渡口',
      '第三章 归来',
      '第二部 远航',
      '第一章 启程',
      '第二章 风暴',
    ]);
  });

  test('只有一个书名包着全部章节：书名那一项藏起来，同层的版权、附录和章并列', () {
    final out = tidyEpubToc(
      toc([
        ('版权信息', 1),
        ('白鹿原', 1),
        ('第一章', 2),
        ('第二章', 2),
        ('一、德业相劝', 3),
        ('第三章', 2),
        ('附录：创作手记', 1),
      ]),
      bookTitle: '《白鹿原》',
    );
    expect(out.map((e) => e.hidden), [
      false,
      true,
      false,
      false,
      false,
      false,
      false,
    ]);
    expect(out.map((e) => e.level), [2, 1, 2, 2, 3, 2, 2]);
    expect(out[4].title, '一、德业相劝', reason: '小节照原样，不补成"第N章"');
  });

  test('书名对不上、或者有好几本书时不藏', () {
    final rows = [('版权信息', 1), ('正文', 1), ('第一章', 2), ('第二章', 2)];
    expect(
      tidyEpubToc(toc(rows), bookTitle: '白鹿原').any((e) => e.hidden),
      isFalse,
    );
    expect(
      tidyEpubToc(
        toc([('三体', 1), ('第一章', 2), ('三体Ⅱ', 1), ('第一章', 2)]),
        bookTitle: '三体',
      ).any((e) => e.hidden),
      isFalse,
    );
  });
}
