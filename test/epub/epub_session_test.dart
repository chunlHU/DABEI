import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/features/epub/epub_book.dart';
import 'package:dabeidushu/features/epub/epub_session.dart';
import 'package:dabeidushu/features/epub/image_size.dart';
import 'package:dabeidushu/features/epub/xhtml_converter.dart';
import 'package:dabeidushu/features/epub/zip_reader.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/render/layout.dart';
import 'package:dabeidushu/features/reader/render/pager.dart';
import 'package:dabeidushu/features/reader/toc_pages.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/epub_builder.dart';

const _fixtures = 'test/fixtures/epub';
const _geometry = PageGeometry(
  size: Size(390, 840),
  body: Rect.fromLTRB(24, 60, 366, 800),
);

List<Map<String, dynamic>> _flatToc(List<dynamic> items, [int level = 1]) => [
  for (final e in items.cast<Map<String, dynamic>>()) ...[
    {...e, 'level': level},
    ..._flatToc((e['children'] as List<dynamic>?) ?? const [], level + 1),
  ],
];

Future<EpubSession> _openBytes(Uint8List bytes) async {
  final path = writeTempEpub(bytes);
  addTearDown(() => File(path).parent.deleteSync(recursive: true));
  final s = await EpubSession.open(path);
  addTearDown(s.dispose);
  return s;
}

void main() {
  group('测试集 EPUB：spine 和目录', () {
    for (final name in ['epub2_basic', 'epub3_basic', 'epub3_vertical']) {
      test(name, () async {
        final expected = jsonDecode(
          File('$_fixtures/$name.expected.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        final zip = await ZipReader.open('$_fixtures/$name.epub');
        addTearDown(zip.close);
        final book = EpubBook.parse(zip);
        expect(book.spine, hasLength(expected['spine_count']));
        expect(book.title, expected['title']);
        final toc = _flatToc(expected['toc'] as List<dynamic>);
        expect(book.toc.map((e) => (e.title, e.level)), [
          for (final e in toc) (e['title'], e['level']),
        ]);
        for (var i = 0; i < toc.length; i++) {
          expect(
            book.spine[book.toc[i].spine].path,
            endsWith(toc[i]['href'] as String),
          );
        }
      });
    }

    test('每一章都能转换并排版（文字不为空）', () async {
      for (final name in ['epub2_basic', 'epub3_basic', 'epub3_vertical']) {
        final s = await EpubSession.open('$_fixtures/$name.epub');
        addTearDown(s.dispose);
        for (var i = 0; i < s.sectionCount; i++) {
          final c = await s.sectionContent(i);
          final layout = layoutSection(c, const ReaderTypography(), _geometry);
          expect(layout.pageCount, greaterThan(0));
          layout.dispose();
        }
        final last = await s.sectionContent(s.sectionCount - 1);
        expect(
          last.textBlocks.map((b) => b.text).join(),
          isNotEmpty,
          reason: name,
        );
      }
    });
  });

  test('图片：小图留在文字里，大图拆出来独占一块；尺寸从文件头读出', () async {
    final s = await _openBytes(
      buildEpub(
        chapters: {
          'c1.xhtml': '<p>生僻字<img src="../img/zi.png"/>在这里，插图<img src="../img/big.png"/>在后面</p>',
        },
        extra: {
          'img/zi.png': pngHeader(20, 20),
          'img/big.png': pngHeader(600, 400),
        },
      ),
    );
    final c = await s.sectionContent(0);
    final kinds = c.blocks.map((b) => b.runtimeType).toList();
    expect(kinds, [TextBlock, ImageBlock, TextBlock]);
    final first = c.blocks[0] as TextBlock;
    expect(first.text, '生僻字$objectChar在这里，插图');
    expect(first.runs.single.image!.size, const Size(20, 20));
    final img = c.blocks[1] as ImageBlock;
    expect(img.image.size, const Size(600, 400));
    final after = c.blocks[2] as TextBlock;
    expect(after.text, '在后面');
    // 拆开后位置仍然连续：大图占原来的那一个字
    expect(img.offset, first.offset + first.text.length);
    expect(after.offset, img.offset + 1);

    // 排版：图片按页宽缩放
    final layout = layoutSection(c, const ReaderTypography(), _geometry);
    addTearDown(layout.dispose);
    final p = layout.paragraphs.firstWhere((p) => p.image != null);
    expect(p.imageSize!.width, closeTo(_geometry.body.width, 0.01));
    expect(
      p.imageSize!.height,
      closeTo(_geometry.body.width * 400 / 600, 0.01),
    );
  });

  test('目录锚点：跳到章内的锚点所在段落', () async {
    final s = await _openBytes(
      buildEpub(
        chapters: {
          'c1.xhtml':
              '<h1 id="top">第一章</h1><p>甲</p><h2 id="s2">第二节</h2><p>乙</p>',
        },
        toc: [('第一章', 'text/c1.xhtml'), ('第二节', 'text/c1.xhtml#s2')],
      ),
    );
    expect(s.book.toc.map((e) => e.fragment), [null, 's2']);
    final (sec, pos) = await s.resolve(s.book.toc[1]);
    expect(sec, 0);
    final c = await s.sectionContent(sec);
    final target = c.textBlocks.firstWhere((b) => b.offset == pos!.offset);
    expect(target.text, '第二节');
  });

  test('一个文件放了整本书：按大小切成几部分分别排版，位置能找回对应的部分', () async {
    final para = '<p>${'林远站在青石镇的渡口，望着远处的灯火。' * 20}</p>\n';
    final s = await _openBytes(
      buildEpub(chapters: {'all.xhtml': para * 400, 'end.xhtml': '<p>后记</p>'}),
    );
    expect(s.book.spine.first.size, greaterThan(2 * 160 * 1024));
    final parts = s.sectionCount - 1;
    expect(parts, greaterThanOrEqualTo(3));
    final all = <int>[];
    for (var i = 0; i < parts; i++) {
      final c = await s.sectionContent(i);
      expect(c.blocks, isNotEmpty, reason: '第 $i 部分');
      all.addAll(c.blocks.map((b) => b.offset));
      // 每部分里的位置都能找回这一部分
      expect(await s.sectionAt(0, c.blocks.last.offset), i);
    }
    final ch = await s.chapter(0);
    expect(all, ch.blocks.map((b) => b.offset).toList(), reason: '各部分不重不漏');
    expect(s.firstSectionOf(1), parts);
    expect(s.spineOf(parts), 1);
  });

  test('全书进度：按章节大小累加，章内按字数；进度条位置能换算回去', () async {
    final s = await _openBytes(
      buildEpub(
        chapters: {
          for (var i = 1; i <= 5; i++)
            'c$i.xhtml': '<p>${'第$i章内容。' * 200}</p>' * 3,
        },
      ),
    );
    var last = -1.0;
    for (var i = 0; i < s.sectionCount; i++) {
      final c = await s.sectionContent(i);
      for (final b in c.blocks) {
        final pct = s.percentOf(i, b.offset);
        expect(pct, greaterThanOrEqualTo(last));
        last = pct;
      }
    }
    final (sec, pos) = await s.locate(0.5);
    expect(sec, 2);
    expect(s.percentOf(sec, pos.offset), closeTo(0.5, 0.05));
  });

  test('分页器可以直接读 EPUB 会话：跨章翻页', () async {
    final s = await _openBytes(
      buildEpub(
        chapters: {
          for (var i = 1; i <= 3; i++)
            'c$i.xhtml': '<h1>第$i章</h1>${'<p>${'正文内容。' * 60}</p>' * 8}',
        },
      ),
    );
    final pager = BookPager(
      session: s,
      typography: const ReaderTypography(),
      geometry: _geometry,
    );
    addTearDown(pager.dispose);
    await pager.open(0);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    while (pager.section == 0) {
      expect(pager.goNext(), isTrue);
    }
    expect(pager.current!.index, 0);
    expect(pager.current!.layout.content.title, isNull);
  });

  test('某一章损坏：显示一句说明，其他章照常，翻页不会卡住', () async {
    final s = await _openBytes(
      buildEpub(
        chapters: {
          'c1.xhtml': '<p>第一章正文</p>',
          'c2.xhtml': '<p>第二章正文</p>',
          'c3.xhtml': '<p>第三章正文</p>',
        },
        broken: {'c2.xhtml'},
      ),
    );
    final texts = [
      for (var i = 0; i < 3; i++)
        (await s.sectionContent(i)).textBlocks.single.text,
    ];
    expect(texts, ['第一章正文', '这一章无法显示（文件缺失或损坏）', '第三章正文']);
  });

  test('声明为 GBK 的 XHTML 按 GBK 解码', () {
    final bytes = Uint8List.fromList([
      ...ascii.encode('<?xml version="1.0" encoding="gbk"?><p>'),
      181, 218, 210, 187, 213, 194, 32, 183, 231, 198, 240, // 第一章 风起
      ...ascii.encode('</p>'),
    ]);
    expect(decodeXhtml(bytes), contains('第一章 风起'));
  });

  test('图片尺寸：只读文件头', () {
    expect(imageSizeOf(pngHeader(640, 480)), const Size(640, 480));
    expect(imageSizeOf(tinyPng), const Size(4, 3));
    final gif = Uint8List.fromList([
      ...ascii.encode('GIF89a'),
      0x20,
      0x01,
      0x10,
      0x00,
    ]);
    expect(imageSizeOf(gif), const Size(288, 16));
    final jpeg = Uint8List.fromList([
      255,
      216,
      255,
      224,
      0,
      16,
      74,
      70,
      73,
      70,
      0,
      1,
      1,
      0,
      0,
      1,
      0,
      1,
      0,
      0, //
      255, 192, 0, 17, 8, 1, 44, 1, 244, 3, 1, 34, 0, 2, 17, 1, 3, 17, 1,
    ]);
    expect(imageSizeOf(jpeg), const Size(500, 300));
    final webp = Uint8List(30)
      ..setAll(0, ascii.encode('RIFF'))
      ..setAll(8, ascii.encode('WEBPVP8X'))
      ..setAll(24, [0x7F, 0x02, 0x00, 0xDF, 0x01, 0x00]);
    expect(imageSizeOf(webp), const Size(640, 480));
    expect(imageSizeOf(Uint8List.fromList(utf8.encode('<svg/>'))), isNull);
  });

  group('按目录识别章节标题', () {
    final long = '爱丽丝坐在姐姐身边，无事可做，开始觉得有点厌倦了。' * 8;
    Future<EpubSession> open() => _openBytes(
      buildEpub(
        chapters: {
          // 书名、简介，然后两章都在同一个文件里，章节名用 <p class>，不是 <h1>–<h3>
          'all.xhtml':
              '<h1>爱丽丝梦游仙境</h1><p>$long</p>'
              '<p class="t" id="c1">第一章 掉进兔子洞</p><p>$long</p>'
              '<div id="c2"><p class="t">第二章</p><p class="t">泪水之潭</p></div>'
              '<p>$long</p>',
          // 文件开头先是书名一行，再是章节名
          'c3.xhtml': '<p>爱丽丝梦游仙境</p><h2>第三章 无谓的竞赛</h2><p>$long</p>',
        },
        toc: [
          ('爱丽丝梦游仙境', 'text/all.xhtml'),
          ('第一章 掉进兔子洞', 'text/all.xhtml#c1'),
          ('第二章 泪水之潭', 'text/all.xhtml#c2'),
          ('第三章 无谓的竞赛', 'text/c3.xhtml'),
        ],
      ),
    );

    test('文件中间的章节名、分成两段的章节名、前面有书名的章节名都认出来', () async {
      final s = await open();
      final a = await s.sectionContent(0);
      final texts = [for (final b in a.blocks) (b as TextBlock)];
      final c1 = texts.firstWhere((b) => b.text == '第一章 掉进兔子洞');
      expect(c1.style.role, BlockRole.title);
      expect(c1.style.chapterHead, isTrue);
      expect(c1.style.breakBefore, isTrue, reason: '文件中间的一章从新的一页开始');
      final c2 = texts.firstWhere((b) => b.text == '第二章');
      final c2b = texts.firstWhere((b) => b.text == '泪水之潭');
      expect(c2.style.chapterHead && c2.style.breakBefore, isTrue);
      expect(c2b.style.role, BlockRole.title);
      expect(c2b.style.chapterHead, isFalse);
      // 文件开头的书名本来就是标题：不改
      expect(texts.first.style.chapterHead, isFalse);
      expect(texts.where((b) => b.text == long).map((b) => b.style.role), [
        for (var i = 0; i < 3; i++) BlockRole.body,
      ]);

      final c = await s.sectionContent(1);
      final h = c.blocks[1] as TextBlock;
      expect(h.text, '第三章 无谓的竞赛');
      expect(h.style.chapterHead, isTrue);
      expect(h.style.breakBefore, isFalse, reason: '目录指向文件开头：不另起一页');
    });

    test('标题样式：文件中间的章节标题也加装饰、另起一页', () async {
      final s = await open();
      final a = await s.sectionContent(0);
      const t = ReaderTypography(titleStyle: TitleStyle.bar);
      final layout = layoutSection(a, t, _geometry);
      addTearDown(layout.dispose);
      final decorated = [
        for (final p in layout.paragraphs)
          if (p.decor != null) p.text,
      ];
      expect(decorated, ['爱丽丝梦游仙境', '第一章 掉进兔子洞', '第二章', '泪水之潭']);
      // 每一章的标题都在页首
      for (final title in ['第一章 掉进兔子洞', '第二章']) {
        final at = layout.paragraphs.indexWhere((p) => p.text == title);
        expect(
          layout.pages.any(
            (pg) => pg.fragments.isNotEmpty && pg.fragments.first.para == at,
          ),
          isTrue,
          reason: title,
        );
      }
      // 默认样式：只另起一页，不加装饰
      final plain = layoutSection(a, const ReaderTypography(), _geometry);
      addTearDown(plain.dispose);
      expect(plain.paragraphs.where((p) => p.decor != null), isEmpty);
      expect(plain.pages.length, layout.pages.length);
    });
  });

  test('整本书放在一个文件里：目录项按锚点在文件里的位置估页码，不都停在文件第一页', () async {
    final para = '<p>${'白鹿原上的麦子黄了。' * 40}</p>' * 30;
    final s = await _openBytes(
      buildEpub(
        chapters: {
          'cover.xhtml': '<p>封面</p>',
          'all.xhtml':
              '<h2 id="b1">第一章</h2>$para'
              '<h2 id="b2">第二章</h2>$para'
              '<h2 id="b3">第三章</h2>$para',
        },
        toc: [
          ('封面', 'text/cover.xhtml'),
          ('第一章', 'text/all.xhtml#b1'),
          ('第二章', 'text/all.xhtml#b2'),
          ('第三章', 'text/all.xhtml#b3'),
        ],
      ),
    );
    final toc = s.book.toc;
    final raw = [for (final e in toc) s.tocBytesInto(e)];
    expect(raw[0], 0, reason: '没有锚点：文件开头');
    expect(raw[1], lessThan(raw[2]));
    expect(raw[2], lessThan(raw[3]));
    final size = s.book.spine[1].size;
    expect(raw[2] / size, closeTo(1 / 3, 0.05));
    expect(raw[3] / size, closeTo(2 / 3, 0.05));

    // 正在读的这章已经转换好：按转换后的位置算（和阅读位置用同一把尺子），和原文件里的差不多
    final loaded = await s.chapter(1);
    for (var i = 1; i < toc.length; i++) {
      expect(
        s.tocBytesInto(toc[i], loaded: loaded) / size,
        closeTo(raw[i] / size, 0.05),
      );
    }

    final est = PageEstimate([for (final e in s.book.spine) e.size], 2000);
    final pages = [
      for (var i = 0; i < toc.length; i++) est.pageAt(toc[i].spine, raw[i]),
    ];
    expect(pages[1], lessThan(pages[2]));
    expect(pages[2], lessThan(pages[3]));
  });
}
