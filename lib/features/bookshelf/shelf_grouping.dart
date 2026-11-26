import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/tags.dart';
import 'library.dart';

/// 书架怎么分类（筛选）：按标签、作者、状态、字数、书单；或者不分类。
enum ShelfGroupBy { none, tag, author, status, size, booklist }

/// 书架的筛选：分类方式 + 只看哪一类（null = 全部）
class ShelfFilter {
  const ShelfFilter(this.by, {this.only});

  final ShelfGroupBy by;
  final String? only;

  @override
  bool operator ==(Object other) =>
      other is ShelfFilter && other.by == by && other.only == only;

  @override
  int get hashCode => Object.hash(by, only);
}

/// 一组书
class ShelfSection {
  const ShelfSection(this.key, this.label, this.items);

  /// 摆放位置按组记（如 "tag:科幻"）
  final String key;
  final String label;
  final List<ShelfItem> items;
}

/// 阅读状态
abstract final class ReadState {
  static const reading = '在读';
  static const unread = '未读';
  static const done = '读完';
  static const missing = '本机未导入';
  static const order = [reading, unread, done, missing];

  /// 自己设的状态（数据库里的值 → 显示的名字）
  static const manual = {'reading': reading, 'unread': unread, 'done': done};

  static String of(ShelfItem i) {
    // 自己设过的为准（长按书 → 标签 → 阅读状态）
    if (manual[i.book.readState] case final s?) return s;
    if (i.missingFile) return missing;
    final p = i.percent;
    if (p == null) return unread;
    return p >= 0.98 ? done : reading;
  }
}

/// 估算字数（没有打开过的书不知道确切字数）：TXT 按编码换算，EPUB 按压缩后的大小粗估
int estimateChars(Book b) {
  if (b.format == 'epub') return (b.fileSize * 0.6).round();
  final enc = (b.encoding ?? '').toLowerCase();
  if (enc.startsWith('utf-8') || enc == 'utf8') return b.fileSize ~/ 3;
  return b.fileSize ~/ 2;
}

abstract final class SizeBucket {
  static const labels = ['10 万字以下', '10–30 万字', '30–100 万字', '100 万字以上'];

  static String of(Book b) {
    final n = estimateChars(b);
    if (n < 100000) return labels[0];
    if (n < 300000) return labels[1];
    if (n < 1000000) return labels[2];
    return labels[3];
  }
}

const unknownAuthor = '佚名';
const notInBooklist = '不在书单里';

/// 按 [by] 把书分组（书的顺序不变）。按标签分时一本书只放在主标签那一组；
/// 一本书在几个书单里就出现在几组里。[allTags] 为 true 时按标签分让一本书出现在它的每个标签下（"只看"的选项用）。
List<ShelfSection> groupShelf(
  List<ShelfItem> items,
  ShelfGroupBy by, {
  List<Booklist> booklists = const [],
  bool allTags = false,
}) {
  if (by == ShelfGroupBy.none) {
    return [ShelfSection('all', '', items)];
  }
  final groups = <String, List<ShelfItem>>{};
  void put(String label, ShelfItem i) => (groups[label] ??= []).add(i);
  late final List<String> order;
  switch (by) {
    case ShelfGroupBy.none:
      order = const [];
    case ShelfGroupBy.tag:
      for (final i in items) {
        final tags = i.book.tagList;
        if (tags.isEmpty) {
          put(untaggedLabel, i);
        } else if (allTags) {
          for (final t in tags) {
            put(t, i);
          }
        } else {
          put(tags.first, i);
        }
      }
      // 预设标签按预设顺序，自己加的按名字，未分类最后
      final others =
          groups.keys
              .where((k) => !presetBookTags.contains(k) && k != untaggedLabel)
              .toList()
            ..sort();
      order = [...presetBookTags, ...others, untaggedLabel];
    case ShelfGroupBy.author:
      for (final i in items) {
        final a = i.book.author?.trim();
        put(a == null || a.isEmpty ? unknownAuthor : a, i);
      }
      order = groups.keys.where((k) => k != unknownAuthor).toList()
        ..sort()
        ..add(unknownAuthor);
    case ShelfGroupBy.status:
      for (final i in items) {
        put(ReadState.of(i), i);
      }
      order = ReadState.order;
    case ShelfGroupBy.size:
      for (final i in items) {
        put(SizeBucket.of(i.book), i);
      }
      order = SizeBucket.labels;
    case ShelfGroupBy.booklist:
      final byFp = <String, List<String>>{};
      for (final l in booklists) {
        for (final fp in decodeTags(l.books)) {
          (byFp[fp] ??= []).add(l.name);
        }
      }
      for (final i in items) {
        final lists = byFp[i.book.fingerprint] ?? const [];
        if (lists.isEmpty) put(notInBooklist, i);
        for (final name in lists) {
          put(name, i);
        }
      }
      order = [...booklists.map((l) => l.name), notInBooklist];
  }
  return [
    for (final label in order)
      if (groups[label] case final g?)
        ShelfSection('${by.name}:$label', label, g),
  ];
}

/// 书单名 → 书单（按名字找；同名的取第一个）
Booklist? booklistNamed(List<Booklist> lists, String name) =>
    lists.where((l) => l.name == name).firstOrNull;

/// "只看"的选项：按标签分时每个标签都列出来（后加的、不是主标签的也有），数目是有这个标签的书。
List<ShelfSection> shelfFilterChoices(
  List<ShelfItem> items,
  ShelfGroupBy by, {
  List<Booklist> booklists = const [],
}) => by == ShelfGroupBy.none
    ? const []
    : groupShelf(items, by, booklists: booklists, allTags: true);

/// 按筛选分组：全部时按 [ShelfFilter.by] 分组（按标签分时只放主标签下）；
/// "只看"某一类时只显示这一组——只看某个标签时，有这个标签的书都显示（不管是不是主标签）。
List<ShelfSection> applyShelfFilter(
  List<ShelfItem> items,
  ShelfFilter filter, {
  List<Booklist> booklists = const [],
}) {
  final only = filter.only;
  if (only == null) {
    return groupShelf(items, filter.by, booklists: booklists);
  }
  return [
    for (final s in shelfFilterChoices(items, filter.by, booklists: booklists))
      if (s.label == only) s,
  ];
}
