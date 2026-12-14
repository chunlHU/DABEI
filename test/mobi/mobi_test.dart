import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:dabeidushu/features/epub/epub_session.dart';
import 'package:dabeidushu/features/mobi/mobi_reader.dart';
import 'package:dabeidushu/features/mobi/mobi_to_epub.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/mobi_builder.dart';
import '../helpers/test_db.dart';

/// MOBI / AZW3 导入：转成 EPUB，之后和 EPUB 一样读。
void main() {
  group('解压和底层格式', () {
    test('PalmDOC 解压：原样字节、"空格+字符"、回指（可以和自己重叠）', () {
      final out = palmDocDecompress(
        Uint8List.fromList([
          ...'abc'.codeUnits, // 原样
          0xE1, // 空格 + 'a'
          0x02, 0x00, 0xFF, // 2 个原样字节（含 0 和 0xFF）
          // 回指：距离 7、长度 5（从开头的 "abc a" 抄一遍）
          0x80 | 0x00, (7 << 3) | (5 - 3),
        ]),
      );
      expect(out, [...'abc a'.codeUnits, 0x00, 0xFF, ...'abc a'.codeUnits]);
    });

    test('正文记录末尾的附加数据：按标志位去掉（多字节续接 + 倒写长度的附加段）', () {
      // 正文 "hello" + 多字节续接 1 字节（最后一字节低两位 = 0 → 去 1 个）+ 一段 3 字节的附加数据
      final rec = Uint8List.fromList([
        ...'hello'.codeUnits,
        0x00,
        0x11,
        0x22,
        0x83,
      ]);
      expect(trailingSize(rec, 0x3), 4, reason: '附加段 3 字节 + 多字节 1 字节');
      expect(trailingSize(rec, 0), 0);
    });

    test('32 进制编号（kindle:embed:000A）', () {
      expect(base32('0001'), 1);
      expect(base32('000A'), 10);
      expect(base32('0010'), 32);
      expect(base32('00V0'), 31 * 32);
      expect(base32('00W0'), isNull);
    });

    test('有 DRM 的文件：直接说读不了；不是 MOBI 的文件也不会出错', () {
      final drm = buildMobi6(html: '<p>正文</p>', encryption: 2);
      expect(
        () => readMobiBook(drm),
        throwsA(
          isA<MobiException>().having(
            (e) => e.problem,
            'problem',
            MobiProblem.drm,
          ),
        ),
      );
      expect(
        () => readMobiBook(Uint8List.fromList(List.filled(200, 7))),
        throwsA(isA<MobiException>()),
      );
    });
  });

  group('老格式 MOBI6', () {
    const html =
        '<html><head><guide><reference type="toc" filepos=0000000001 /></guide></head><body>'
        '<h1>第一章 渡口</h1><p>林远站在青石镇的渡口。</p>'
        '<p><a filepos=TARGET>跳到第二章</a></p>'
        '<p><img recindex="00002" /></p>'
        '<mbp:pagebreak/>'
        '<h1>第二章 灯火</h1><p>远处的灯火一盏一盏亮起来。</p>'
        '</body></html>';

    MobiBook book() {
      // 先算出第二章标题在正文里的字节位置（UTF-8），填进链接
      final probe = utf8.encode(html.replaceFirst('TARGET', '0000000000'));
      final target = _indexOf(probe, utf8.encode('<h1>第二章'));
      final real = html.replaceFirst(
        'TARGET',
        target.toString().padLeft(10, '0'),
      );
      return readMobiBook(
        buildMobi6(
          html: real,
          title: '青石镇旧事',
          author: '林远',
          images: [tinyPng, tinyPng],
          coverIndex: 0,
        ),
      );
    }

    test('书名、作者、封面；按分页符分章；目录用每章标题', () {
      final b = book();
      expect(b.title, '青石镇旧事');
      expect(b.authors, ['林远']);
      expect(b.language, 'zh');
      expect(b.parts, hasLength(2));
      expect(b.parts[0], contains('林远站在青石镇的渡口'));
      expect(b.parts[1], contains('远处的灯火'));
      expect(b.parts.join(), isNot(contains('mbp:')), reason: 'MOBI 专用标签去掉');
      expect(b.parts.join(), isNot(contains('<guide')));
      expect(b.cover, 'images/r1.png');
      expect(b.toc.map((t) => t.$1), ['第一章 渡口', '第二章 灯火']);
    });

    test('filepos 链接换成书内链接（锚点插在目标处）；recindex 图片换成图片文件', () {
      final b = book();
      expect(b.parts[0], contains('href="part0001.xhtml#fp'));
      expect(b.parts[1], matches(RegExp(r'<a id="fp\d+"></a><h1>第二章')));
      expect(b.parts[0], contains('src="../images/r2.png"'));
      expect(b.resources.keys, containsAll(['images/r1.png', 'images/r2.png']));
    });
  });

  group('KF8（AZW3）', () {
    Uint8List azw3() => buildKf8(
      skeletons: [
        '<?xml version="1.0"?><html><head><title>一</title>'
            '<link rel="stylesheet" href="kindle:flow:0001?mime=text/css"/></head>'
            '<body aid="0">{{0}}{{1}}</body></html>',
        '<html><head><title>二</title></head><body>{{2}}</body></html>',
      ],
      fragments: [
        '<h1>第一章 渡口</h1>',
        '<p>林远站在青石镇的渡口。<img src="kindle:embed:0002?mime=image/png"/>'
            '<a href="kindle:pos:fid:0002:off:0000000000">后记</a></p>',
        '<h2>后记</h2><p>远处的灯火。</p>',
      ],
      css: 'p { text-indent: 2em; } h1 { background: url(kindle:embed:0001); }',
      title: '青石镇旧事',
      author: '林远',
      images: [tinyPng, tinyPng],
      coverIndex: 0,
      toc: [('第一章 渡口', 0, 0), ('后记', 2, 0)],
    );

    test('骨架 + 片段拼回 XHTML；样式表、图片、书内链接、目录、封面', () {
      final b = readMobiBook(azw3());
      expect(b.title, '青石镇旧事');
      expect(b.authors, ['林远']);
      expect(b.parts, hasLength(2));
      expect(
        b.parts[0],
        contains(
          '<body aid="0"><a id="kp0_0"></a><h1>第一章 渡口</h1><p>林远站在青石镇的渡口。',
        ),
      );
      expect(b.parts[0], contains('href="../styles/flow1.css"'));
      expect(b.parts[0], contains('src="../images/r2.png"'));
      expect(b.parts[0], contains('href="part0001.xhtml#kp2_0"'));
      expect(b.parts[1], contains('<a id="kp2_0"></a><h2>后记</h2>'));
      expect(
        String.fromCharCodes(b.resources['styles/flow1.css']!),
        contains('url(../images/r1.png)'),
      );
      expect(b.cover, 'images/r1.png');
      expect(b.toc, [
        ('第一章 渡口', 'text/part0000.xhtml#kp0_0', 0),
        ('后记', 'text/part0001.xhtml#kp2_0', 0),
      ]);
    });

    test('转出来的 EPUB 能按 EPUB 打开：目录、正文段落（中文）、图片', () async {
      final tmp = Directory.systemTemp.createTempSync('dabei_mobi_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = p.join(tmp.path, 'b.epub');
      File(path).writeAsBytesSync(mobiToEpub(azw3()));
      final s = await EpubSession.open(path);
      addTearDown(s.dispose);
      expect(s.book.spine, hasLength(2));
      expect(s.book.toc.map((t) => t.title), ['第一章 渡口', '后记']);
      final ch = await s.chapter(0);
      final texts = ch.blocks
          .whereType<TextBlock>()
          .map((b) => b.text)
          .join('|');
      expect(texts, contains('第一章 渡口'));
      expect(texts, contains('林远站在青石镇的渡口。'));
      expect(
        ch.blocks.whereType<TextBlock>().any((b) => b.text.contains('￼')),
        isTrue,
        reason: '行内图片',
      );
    });
  });

  group('目录', () {
    // 每章两个片段（章名和正文分开）：片段编号和"第几章"对不上
    final skeletons = [
      '<html><body>{{0}}{{1}}</body></html>',
      '<html><body>{{2}}{{3}}</body></html>',
      '<html><body>{{4}}{{5}}</body></html>',
    ];
    final fragments = [
      '<p><b>角色问题</b></p>',
      '<p>那次谈话就这么结束了。</p>',
      '<p><b>梦的真实性</b></p>',
      '<p>她再次充满了恐惧。</p>',
      '<p><b>四维虫子</b></p>',
      '<p>他说的那些书目我见到了。</p>',
    ];
    int pos(int skel, String needle) =>
        kf8Position(skeletons, fragments, skel, needle);

    test('片段编号写成了流水号：按绝对位置找，点目录落在章名上', () {
      final b = readMobiBook(
        buildKf8(
          skeletons: skeletons,
          fragments: fragments,
          rawNcx: [
            (
              '角色问题',
              {
                1: [pos(0, '<p><b>角色')],
                6: [0, 0],
              },
            ),
            // 片段 1 是上一章的正文，绝对位置才是对的
            (
              '梦的真实性',
              {
                1: [pos(1, '<p><b>梦')],
                6: [1, 0],
              },
            ),
            (
              '四维虫子',
              {
                1: [pos(2, '<p><b>四维')],
                6: [2, 0],
              },
            ),
          ],
        ),
      );
      for (final (i, (label, href, _)) in b.toc.indexed) {
        final id = href.split('#').last;
        expect(href, startsWith('text/part000$i.xhtml#'), reason: label);
        expect(
          b.parts[i],
          contains('<a id="$id"></a><p><b>$label</b></p>'),
          reason: label,
        );
      }
    });

    test('两种位置一致（KindleGen 做的书）：照旧用片段编号', () {
      final b = readMobiBook(
        buildKf8(
          skeletons: skeletons,
          fragments: fragments,
          rawNcx: [
            (
              '梦的真实性',
              {
                1: [pos(1, '<p><b>梦')],
                6: [2, 0],
              },
            ),
          ],
        ),
      );
      expect(b.toc.single.$2, 'text/part0001.xhtml#kp2_0');
    });

    test('有层级的目录先放第一层、再放第二层：按上下级排回书里的顺序，第二层挂在第一层下面', () {
      final b = readMobiBook(
        buildKf8(
          skeletons: skeletons,
          fragments: fragments,
          rawNcx: [
            (
              '第一季',
              {
                1: [pos(0, '<p><b>角色')],
                4: [0],
                22: [2],
                23: [3],
              },
            ),
            (
              '第二季',
              {
                1: [pos(2, '<p><b>四维')],
                4: [0],
              },
            ),
            (
              '角色问题',
              {
                1: [pos(0, '<p><b>角色')],
                4: [1],
                21: [0],
              },
            ),
            (
              '梦的真实性',
              {
                1: [pos(1, '<p><b>梦')],
                4: [1],
                21: [0],
              },
            ),
          ],
        ),
      );
      expect(b.toc.map((t) => (t.$1, t.$3)), [
        ('第一季', 0),
        ('角色问题', 1),
        ('梦的真实性', 1),
        ('第二季', 0),
      ]);
    });

    test('上下级标签不全：没走到的项接在最后，不丢；标签指错也不会死循环', () {
      const e = IndexEntry.new;
      final order = ncxOrder([
        e('0', {
          22: [1],
          23: [1],
        }),
        e('1', {
          21: [0],
          22: [0],
          23: [0],
        }),
        e('2', {
          21: [9],
        }),
      ]);
      expect(order, [(0, 0), (1, 1), (2, 0)]);
    });
  });

  group('导入', () {
    late AppDatabase db;
    late Directory tmp;
    late ImportService service;
    late BookRepository repo;
    late AppPaths paths;

    setUp(() {
      db = createTestDatabase();
      tmp = Directory.systemTemp.createTempSync('dabei_mobi_import_');
      paths = AppPaths(tmp.path);
      repo = BookRepository(db, paths);
      service = ImportService(repo: repo, paths: paths, newId: () => 'b1');
    });
    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    FileImportSource src(String name, List<int> bytes) {
      final f = File(p.join(tmp.path, 'src', name))
        ..createSync(recursive: true);
      f.writeAsBytesSync(bytes);
      return FileImportSource(f.path);
    }

    test('导入 AZW3：转成 EPUB 存进书架（格式记成 epub），书名作者封面来自书里，原文件不留', () async {
      final r = await service.run(
        src(
          '随便起的文件名.azw3',
          buildKf8(
            skeletons: ['<html><body>{{0}}</body></html>'],
            fragments: ['<p>正文</p>'],
            title: '青石镇旧事',
            author: '林远',
            images: [tinyPng],
            coverIndex: 0,
          ),
        ),
      );
      expect(r, isA<Imported>());
      final book = (await repo.byId(r.bookId))!;
      expect(book.title, '青石镇旧事');
      expect(book.author, '林远');
      expect(book.format, 'epub');
      expect(book.filePath, 'books/b1.epub');
      expect(book.coverPath, isNotNull);
      expect(File(paths.abs(book.coverPath!)).existsSync(), isTrue);
      final dir = Directory(paths.abs(AppPaths.booksDir));
      expect(dir.listSync().map((f) => p.basename(f.path)), [
        'b1.epub',
      ], reason: '不留 .mobi 和临时文件');
    });

    test('没有扩展名也能认出 MOBI（文件头 BOOKMOBI）；有 DRM 的提示读不了、不留文件；KFX 提示不支持', () async {
      expect(
        detectFormat('noext', buildMobi6(html: '<p>正文</p>').sublist(0, 100)),
        BookFormat.mobi,
      );
      await expectLater(
        service.run(src('有锁.azw', buildMobi6(html: '<p>x</p>', encryption: 2))),
        throwsA(
          isA<ImportError>().having((e) => e.message, 'm', contains('DRM')),
        ),
      );
      expect(Directory(paths.abs(AppPaths.booksDir)).listSync(), isEmpty);
      await expectLater(
        service.run(src('新格式.kfx', [1, 2, 3, 4, 5])),
        throwsA(
          isA<ImportError>().having((e) => e.message, 'm', contains('KFX')),
        ),
      );
    });
  });
}

int _indexOf(List<int> hay, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= hay.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}
