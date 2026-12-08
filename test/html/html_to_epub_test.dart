import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/resource_kind.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:dabeidushu/features/epub/epub_session.dart';
import 'package:dabeidushu/features/html/html_to_epub.dart';
import 'package:dabeidushu/features/mobi/mobi_to_epub.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_db.dart';

/// 1×1 的 PNG
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

String page({String body = '', String head = ''}) =>
    '''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<title>渡口的早晨 - 某某网</title>
<meta name="author" content="林远">
<meta property="og:title" content="渡口的早晨">
$head
<script>alert(1)</script><style>p{color:red}</style>
</head><body>
<nav><a href="/">首页</a><a href="/about">关于</a></nav>
<article>$body</article>
<footer>版权所有</footer>
</body></html>''';

void main() {
  test('标题、作者取自网页信息；只要正文，脚本、导航、页脚去掉；h1–h3 做目录', () {
    final b = readHtmlBook(
      Uint8List.fromList(
        utf8.encode(
          page(
            body:
                '<h1>渡口的早晨</h1><p onclick="x()" style="color:red">林远站在渡口。</p>'
                '<h2 id="a">一、雾</h2><p>雾很大。<a href="https://example.com">链接</a></p>'
                '<h3>小节</h3><p>船来了。</p>'
                '<img src="https://example.com/x.jpg" alt="远处的船">'
                '<img src="data:image/png;base64,$_png">',
          ),
        ),
      ),
    );
    expect(b.title, '渡口的早晨');
    expect(b.authors, ['林远']);
    expect(b.parts, hasLength(1));
    final x = b.parts.single;
    expect(x, contains('林远站在渡口。'));
    expect(x, isNot(contains('alert')));
    expect(x, isNot(contains('首页')));
    expect(x, isNot(contains('版权所有')));
    expect(x, isNot(contains('onclick')));
    expect(x, isNot(contains('https://example.com')), reason: '站外链接、外链图片都不留');
    expect(x, contains('[远处的船]'));
    expect(b.resources.keys, ['images/w0.png']);
    expect(x, contains('src="../images/w0.png"'));
    expect(b.toc.map((t) => (t.$1, t.$3)), [
      ('渡口的早晨', 0),
      ('一、雾', 1),
      ('小节', 2),
    ]);
    expect(b.toc[1].$2, 'text/part0000.xhtml#a');
  });

  test('正文很长时在大标题处分章；没有标题时用文件名', () {
    final long = '<p>${'很长的一段话。' * 800}</p>';
    final b = readHtmlBook(
      Uint8List.fromList(
        utf8.encode(
          '<html><body><div><div>'
          '<h2>上篇</h2>$long<h2>下篇</h2><p>短</p><h2>附记</h2><p>短</p>'
          '</div></div></body></html>',
        ),
      ),
      name: '某网页',
    );
    expect(b.title, '某网页');
    expect(b.parts, hasLength(2));
    expect(b.toc.map((t) => t.$2), [
      startsWith('text/part0000.xhtml#'),
      startsWith('text/part0001.xhtml#'),
      startsWith('text/part0001.xhtml#'),
    ]);
  });

  test('公众号文章：正文在 #js_content 里，排版工具放在 svg 里的文字也留下', () {
    final b = readHtmlBook(
      Uint8List.fromList(
        utf8.encode('''<html><head><meta charset="utf-8">
<meta property="og:title" content="公众号的一篇文章">
<meta name="author" content="某作者"></head><body>
<div id="js_article"><div class="rich_media_area_primary">
<h1 class="rich_media_title">公众号的一篇文章</h1>
<div id="meta_content">某公众号 2025年1月1日</div>
<div class="rich_media_content" id="js_content" style="visibility: visible;">
<section><p>第一段正文。</p></section>
<section><svg viewBox="0 0 100 100"><foreignObject width="100" height="100">
<section><p>藏在 svg 里的第二段。</p></section></foreignObject></svg></section>
<svg><rect width="10" height="10"/></svg>
<p><img data-src="https://mmbiz.qpic.cn/x.jpg" class="rich_pages"></p>
<p>第三段正文。</p>
</div></div></div>
<div id="js_pc_qr_code">扫码关注</div>
</body></html>'''),
      ),
    );
    expect(b.title, '公众号的一篇文章');
    final x = b.parts.single;
    expect(x, contains('第一段正文。'));
    expect(x, contains('藏在 svg 里的第二段。'));
    expect(x, contains('第三段正文。'));
    expect(x, isNot(contains('扫码关注')));
    expect(x, isNot(contains('<svg')));
  });

  test('article 里只有一点点字（摘要）时不信它，用整页', () {
    final b = readHtmlBook(
      Uint8List.fromList(
        utf8.encode(
          '<html><body><article><p>摘要</p></article>'
          '<div><p>${'正文很长。' * 50}</p></div></body></html>',
        ),
      ),
    );
    expect(b.parts.single, contains('正文很长。'));
  });

  test('按声明的编码解码（GBK）', () {
    final bytes = Uint8List.fromList([
      ...ascii.encode('<html><head><meta charset="gbk"></head><body><p>'),
      0xD6, 0xD0, 0xCE, 0xC4, // 中文
      ...ascii.encode('</p></body></html>'),
    ]);
    expect(decodeHtml(bytes), contains('中文'));
  });

  test('转出来的 EPUB 能按 EPUB 打开', () async {
    final tmp = Directory.systemTemp.createTempSync('dabei_html_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = p.join(tmp.path, 'w.epub');
    final book = readHtmlBook(
      Uint8List.fromList(
        utf8.encode(page(body: '<h1>渡口的早晨</h1><p>林远站在渡口。</p>')),
      ),
    );
    File(path).writeAsBytesSync(buildEpub(book));
    final s = await EpubSession.open(path);
    addTearDown(s.dispose);
    expect(s.book.toc.map((t) => t.title), ['渡口的早晨']);
    final ch = await s.chapter(0);
    expect(
      ch.blocks.whereType<TextBlock>().map((b) => b.text),
      contains('林远站在渡口。'),
    );
  });

  group('导入', () {
    late AppDatabase db;
    late Directory tmp;
    late BookRepository repo;
    late AppPaths paths;

    setUp(() {
      db = createTestDatabase();
      tmp = Directory.systemTemp.createTempSync('dabei_html_import_');
      paths = AppPaths(tmp.path);
      repo = BookRepository(db, paths);
    });
    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    test('导入 .html：转成 EPUB 存起来，资源类型是网页，原文件不留', () async {
      final f = File(p.join(tmp.path, 'src', '渡口的早晨.html'))
        ..createSync(recursive: true)
        ..writeAsStringSync(page(body: '<h1>渡口的早晨</h1><p>林远站在渡口。</p>'));
      final service = ImportService(
        repo: repo,
        paths: paths,
        newId: () => 'w1',
      );
      final r = await service.run(FileImportSource(f.path));
      expect(r, isA<Imported>());
      final b = (await repo.byId('w1'))!;
      expect(b.format, 'epub');
      expect(b.kind, 'web');
      expect(ResourceKind.of(b), ResourceKind.web);
      expect(b.title, '渡口的早晨');
      expect(b.author, '林远');
      expect(b.filePath, p.join(AppPaths.booksDir, 'w1.epub'));
      expect(File(paths.abs(b.filePath!)).existsSync(), isTrue);
      expect(
        File(paths.abs(p.join(AppPaths.booksDir, 'w1.html'))).existsSync(),
        isFalse,
      );
    });

    test('没有扩展名也认得出网页', () {
      expect(
        detectFormat(
          'download',
          Uint8List.fromList(utf8.encode('\n <!DOCTYPE html><html>')),
        ),
        BookFormat.html,
      );
      expect(detectFormat('a.htm', Uint8List(0)), BookFormat.html);
    });
  });
}
