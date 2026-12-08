import 'package:dabeidushu/features/ai/ai_context.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('问题里的关键词：去掉问句用词，留下名字', () {
    expect(questionTerms('罗辑是谁？'), ['罗辑']);
    expect(questionTerms('叶文洁和杨卫宁是什么关系'), ['叶文洁', '杨卫宁']);
    expect(questionTerms('介绍一下“红岸基地”'), contains('红岸基地'));
    expect(questionTerms('前情提要'), ['前情提要']);
  });

  const sections = [
    ReadSection('第一章 科学边界', '汪淼走进会议室。\n史强叼着烟看他。\n这是开头。'),
    ReadSection('第二章 射手和农场主', '汪淼又想起了史强。\n倒计时出现在底片上。'),
    ReadSection('第三章 红岸之一', '叶文洁在红岸基地工作。\n她看着天线。'),
  ];

  test('和问题有关的段落按书中顺序，最早出场的在内，最近读过的不重复', () {
    final s = findSnippets(sections, ['史强'], exclude: '汪淼又想起了史强。');
    expect(s, ['史强叼着烟看他。']);
  });

  test('阅读中的系统提示：书名、进度、目录、正文；不超过字数上限', () {
    final p = bookSystemPrompt(
      const BookAskInfo(
        title: '三体',
        author: '刘慈欣',
        percent: 0.12,
        chapter: '第三章 红岸之一',
        sections: sections,
      ),
      '史强是谁',
      recent: 20,
    );
    expect(p, contains('《三体》'));
    expect(p, contains('12%'));
    expect(p, contains('不要透露用户还没读到的情节'));
    expect(p, contains('第一章 科学边界\n第二章 射手和农场主\n第三章 红岸之一'));
    // 最近 20 字只取到第三章（整段地取，放不下的半段不要）
    expect(p, contains('叶文洁在红岸基地工作。'));
    expect(p, isNot(contains('倒计时出现在底片上')));
    // 和问题有关的段落从前面找回来
    expect(p, contains('史强叼着烟看他。'));
  });

  test('读得少时整本已读内容都带上', () {
    final p = bookSystemPrompt(
      const BookAskInfo(title: '三体', sections: sections),
      '前情提要',
    );
    expect(p, contains('【已读的全部内容】'));
    expect(p, contains('这是开头。'));
  });

  test('不防剧透：放得下时发全文，不叫模型回避后面的内容', () {
    final p = bookSystemPrompt(
      BookAskInfo(
        title: '某篇论文',
        sections: sections.take(1).toList(),
        after: sections.skip(1).toList(),
        spoilerGuard: false,
      ),
      '结论是什么',
    );
    expect(p, isNot(contains('不要透露')));
    expect(p, contains('【全文】'));
    expect(p, contains('这是开头。'));
    expect(p, contains('她看着天线。'));
  });

  test('不防剧透、放不下时：当前页前后都取一些，再加和问题有关的段落', () {
    final p = bookSystemPrompt(
      BookAskInfo(
        title: '某篇论文',
        sections: sections.take(2).toList(),
        after: sections.skip(2).toList(),
        spoilerGuard: false,
      ),
      '史强是谁',
      recent: 45,
      snippets: 10,
    );
    expect(p, contains('【当前页和之前的内容】'));
    expect(p, contains('倒计时出现在底片上。'));
    expect(p, contains('【当前页之后的内容】'));
    expect(p, contains('叶文洁在红岸基地工作。'));
    expect(p, contains('史强叼着烟看他。'));
  });

  test('阅读外：关掉笔记全文时只给数量', () {
    final info = ShelfAskInfo(
      books: [
        ShelfBookInfo(
          title: '三体',
          author: '刘慈欣',
          tags: const ['科幻'],
          state: '在读',
          percent: 0.4,
          minutes: 120,
          notes: 2,
          lastRead: DateTime(2026, 12, 1),
        ),
      ],
      notes: const [ShelfNoteInfo(book: '三体', quote: '给岁月以文明', body: '很喜欢这句')],
      totalMinutes: 120,
      booklists: const {
        '想读': ['球状闪电'],
      },
    );
    final full = shelfSystemPrompt(info, now: DateTime(2026, 12, 5));
    expect(full, contains('《三体》 | 刘慈欣 | 科幻 | 在读 | 40% | 120 分钟'));
    expect(full, contains('很喜欢这句'));
    expect(full, contains('想读：《球状闪电》'));
    final hidden = shelfSystemPrompt(
      ShelfAskInfo(books: info.books, notes: info.notes, includeNotes: false),
    );
    expect(hidden, isNot(contains('很喜欢这句')));
    expect(hidden, contains('《三体》1 条'));
  });

  test('阅读外：带上公版书库的书目，标出已上架、即将上架、已在书架上', () {
    final p = shelfSystemPrompt(
      const ShelfAskInfo(
        books: [ShelfBookInfo(title: '论语')],
        library: [
          LibraryBookInfo(
            title: '论语',
            author: '孔子及其弟子',
            era: '春秋',
            tags: ['儒家'],
            intro: '孔子及其弟子言行的汇编。',
            highlights: ['篇名、章号分明'],
          ),
          LibraryBookInfo(title: '呐喊', author: '鲁迅', available: false),
        ],
      ),
      now: DateTime(2026, 12, 5),
    );
    expect(p, contains('【公版书库】'));
    expect(p, contains('《论语》 | 孔子及其弟子 | 春秋 |  | 儒家 | 已上架，已在用户书架上'));
    expect(p, contains('简介：孔子及其弟子言行的汇编。'));
    expect(p, contains('这一版的精排：篇名、章号分明'));
    expect(p, contains('《呐喊》 | 鲁迅 |  |  |  | 正在精排，即将上架'));
  });
}
