import 'dart:convert';

import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/resource_kind.dart';
import 'package:dabeidushu/features/bookshelf/library.dart';
import 'package:dabeidushu/features/bookshelf/shelf_grouping.dart';
import 'package:dabeidushu/features/bookshelf/title_keywords.dart';
import 'package:dabeidushu/features/bookshelf/widgets/book_cover.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

ShelfItem item(
  String id, {
  String? author,
  List<String> tags = const [],
  double? percent,
  bool missing = false,
  int size = 1000,
  String format = 'txt',
  String? encoding,
  int added = 1,
  int? lastRead,
  String? title,
}) => ShelfItem(
  book: Book(
    id: id,
    fingerprint: 'fp-$id',
    format: format,
    title: title ?? '书$id',
    author: author,
    fileSize: size,
    encoding: encoding,
    tags: jsonEncode(tags),
    addedAt: added,
    lastReadAt: lastRead,
    updatedAt: 1,
  ),
  percent: percent,
  coverFile: null,
  missingFile: missing,
);

Booklist list(String id, String name, List<String> fps) => Booklist(
  id: id,
  name: name,
  books: jsonEncode(fps),
  sort: 0,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  group('书名关键字（书脊）', () {
    test('去掉括号说明、版本后缀、副标题、书名号', () {
      expect(spineTitle('百年孤独（精校版）'), '百年孤独');
      expect(spineTitle('银河帝国：基地七部曲'), '银河帝国');
      expect(spineTitle('《星海》全集'), '星海');
      expect(spineTitle('【完结】凡人修仙传 精校版'), '凡人修仙传');
      expect(spineTitle('旧城 作者：许知秋'), '旧城');
      expect(spineTitle('明朝那些事儿——全本'), '明朝那些事儿');
    });

    test('普通书名不变；去掉后什么都不剩时用原名', () {
      expect(spineTitle('麦田'), '麦田');
      expect(spineTitle('月亮与六便士'), '月亮与六便士');
      expect(spineTitle('（精校版）'), '（精校版）');
    });

    test('书脊放不下时先缩小字号（不小于 9），再截断加"︙"', () {
      final (size, chars) = BookSpine.fitTitle('麦田', 34, 200);
      expect(chars, ['麦', '田']);
      expect(size, greaterThan(11));

      final (size2, chars2) = BookSpine.fitTitle('一' * 40, 34, 200);
      expect(size2, greaterThanOrEqualTo(9));
      expect(size2, lessThan(size));
      expect(chars2.last, '︙');
      expect(chars2.length, lessThan(40));

      // 关键字提取先于缩小字号
      final (_, chars3) = BookSpine.fitTitle('银河帝国：基地七部曲', 34, 200);
      expect(chars3.join(), '银河帝国');
    });
  });

  group('书架分类', () {
    test('按标签：只放在主标签下（不重复）；预设标签按预设顺序，自定义按名字，未分类最后', () {
      final items = [
        item('a', tags: ['科幻', '小说']),
        item('b', tags: ['文学']),
        item('c'),
        item('d', tags: ['我的收藏']),
        item('e', tags: ['小说', '科幻']),
      ];
      final s = groupShelf(items, ShelfGroupBy.tag);
      expect([for (final x in s) x.label], ['文学', '小说', '科幻', '我的收藏', '未分类']);
      expect([for (final i in s[2].items) i.book.id], ['a']);
      expect([for (final i in s[1].items) i.book.id], ['e']);
      expect(s[2].key, 'tag:科幻');
      // 每本书只出现一次
      expect(s.expand((x) => x.items).length, items.length);
    });

    test('按标签只看某一类：有这个标签的书都显示（后加的、不是主标签的也算）；选项里列出所有标签', () {
      final items = [
        item('a', tags: ['科幻', '小说']),
        item('b', tags: ['文学']),
        item('e', tags: ['小说', '科幻']),
      ];
      final choices = shelfFilterChoices(items, ShelfGroupBy.tag);
      expect(
        [for (final c in choices) '${c.label}${c.items.length}'],
        ['文学1', '小说2', '科幻2'],
      );
      final only = applyShelfFilter(
        items,
        const ShelfFilter(ShelfGroupBy.tag, only: '小说'),
      );
      expect(only.single.label, '小说');
      expect([for (final i in only.single.items) i.book.id], ['a', 'e']);
      final all = applyShelfFilter(items, const ShelfFilter(ShelfGroupBy.tag));
      expect(all.expand((x) => x.items).length, 3);
    });

    test('按状态：98% 以上算读完，没导入文件的单独一组', () {
      final s = groupShelf([
        item('a', percent: 0.5),
        item('b'),
        item('c', percent: 0.985),
        item('d', percent: 0.3, missing: true),
      ], ShelfGroupBy.status);
      expect(
        {for (final x in s) x.label: x.items.single.book.id},
        {
          ReadState.reading: 'a',
          ReadState.unread: 'b',
          ReadState.done: 'c',
          ReadState.missing: 'd',
        },
      );
    });

    test('按作者：没有作者的归"佚名"放最后', () {
      final s = groupShelf([
        item('a', author: '周禾'),
        item('b'),
        item('c', author: '林远舟'),
      ], ShelfGroupBy.author);
      expect(s.last.label, unknownAuthor);
      expect(s.length, 3);
    });

    test('按字数：UTF-8 每字 3 字节，GBK 每字 2 字节', () {
      expect(
        SizeBucket.of(item('a', size: 600000, encoding: 'UTF-8').book),
        '10–30 万字',
      );
      expect(SizeBucket.of(item('b', size: 600000).book), '30–100 万字');
    });

    test('按书单：一本书在几个书单里就出现在几组；不在书单里的单独一组', () {
      final s = groupShelf(
        [item('a'), item('b'), item('c')],
        ShelfGroupBy.booklist,
        booklists: [
          list('1', '想读', ['fp-a', 'fp-b']),
          list('2', '睡前', ['fp-a']),
        ],
      );
      expect([for (final x in s) x.label], ['想读', '睡前', notInBooklist]);
      expect([for (final i in s[0].items) i.book.id], ['a', 'b']);
      expect([for (final i in s[1].items) i.book.id], ['a']);
      expect([for (final i in s[2].items) i.book.id], ['c']);
    });

    test('不分类：一组，顺序不变', () {
      final s = groupShelf([item('b'), item('a')], ShelfGroupBy.none);
      expect([for (final i in s.single.items) i.book.id], ['b', 'a']);
    });
  });

  test('按资源类型分：没设过的算书籍，顺序是书籍、文献、网页', () {
    ShelfItem kinded(String id, String? kind, {String format = 'pdf'}) {
      final i = item(id, format: format);
      return ShelfItem(
        book: i.book.copyWith(kind: Value(kind)),
        percent: null,
        coverFile: null,
        missingFile: false,
      );
    }

    final items = [
      kinded('w', 'web', format: 'epub'),
      kinded('p', 'paper'),
      kinded('b', null),
      kinded('e', 'book', format: 'epub'),
      kinded('x', 'web'),
    ];
    final g = groupShelf(items, ShelfGroupBy.kind);
    expect(g.map((s) => s.label), ['书籍', '文献', '网页']);
    expect(g[0].items.map((i) => i.book.id), [
      'b',
      'e',
    ], reason: '没设过的 PDF 算书籍');
    expect(g[1].items.map((i) => i.book.id), ['p']);
    expect(g[2].items.map((i) => i.book.id), ['w', 'x']);
    expect(g[1].key, 'kind:文献');
    // 存设置按名字：旧版本存的分类方式加了新项后仍然读得回来
    expect(ShelfGroupBy.values.byName('tag'), ShelfGroupBy.tag);
    expect(ResourceKind.of(items[1].book), ResourceKind.paper);
  });

  group('书架排序', () {
    final books = [
      item('a', percent: 0.5, added: 3, lastRead: 10, title: '丙', size: 300),
      item('b', added: 1, title: '甲', size: 900),
      item('c', percent: 0.9, added: 2, lastRead: 30, title: '乙', size: 100),
    ];
    List<String> ids(ShelfSort s, {bool desc = true}) => [
      for (final i in sortShelf(books, s, desc: desc)) i.book.id,
    ];

    test('按进度：从高到低时没读过的在最后，从低到高时在最前', () {
      expect(ids(ShelfSort.progress), ['c', 'a', 'b']);
      expect(ids(ShelfSort.progress, desc: false), ['b', 'a', 'c']);
    });

    test('按加入时间、最近阅读、书名、字数', () {
      expect(ids(ShelfSort.added), ['a', 'c', 'b']);
      expect(ids(ShelfSort.recent), ['c', 'a', 'b']);
      expect(ids(ShelfSort.title, desc: false), [
        for (final i in [
          ...books,
        ]..sort((x, y) => x.book.title.compareTo(y.book.title)))
          i.book.id,
      ]);
      expect(ids(ShelfSort.size, desc: false), ['c', 'a', 'b']);
    });

    test('一样的按加入时间新的在前（结果确定）', () {
      final same = [item('x', added: 1), item('y', added: 2)];
      expect(
        [for (final i in sortShelf(same, ShelfSort.progress)) i.book.id],
        ['y', 'x'],
      );
    });

    test('分组以后每组里按排好的顺序', () {
      final f = ShelfFilter.defaultFor(ShelfGroupBy.status);
      expect(f.sort, ShelfSort.progress);
      expect(f.desc, isTrue);
      final reading = applyShelfFilter(
        books,
        f,
      ).firstWhere((s) => s.label == ReadState.reading);
      expect([for (final i in reading.items) i.book.id], ['c', 'a']);
    });
  });

  test('书的标签：第一个是主标签', () {
    final b = item('a', tags: ['历史', '传记']).book;
    expect(b.tagList, ['历史', '传记']);
    expect(b.primaryTag, '历史');
    expect(item('b').book.primaryTag, isNull);
  });
}
