import 'package:dabeidushu/features/epub/epub_book.dart';
import 'package:dabeidushu/features/epub/toc_tidy.dart';
import 'package:flutter_test/flutter_test.dart';

/// EPUB 目录整理：分级统一成 卷 1 / 章 2，没有序号的正文条目按顺序补"第N卷""第N章"。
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
}
