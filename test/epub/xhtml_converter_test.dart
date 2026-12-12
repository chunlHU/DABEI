import 'package:dabeidushu/features/epub/css.dart';
import 'package:dabeidushu/features/epub/xhtml_converter.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

ConvertedChapter _conv(
  String body, {
  String css = '',
  EpubStyleMode mode = EpubStyleMode.unified,
}) => convertXhtml(
  '<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml">'
  '<head><title>不显示</title></head><body>$body</body></html>',
  path: 'OEBPS/text/ch1.xhtml',
  sheet: StyleSheet.parse(css),
  mode: mode,
);

List<TextBlock> _texts(ConvertedChapter c) =>
    c.blocks.whereType<TextBlock>().toList();

void main() {
  test('段落：一个 <p> 一段，去掉首尾空白和原文的全角缩进；位置是本章纯文本中的字符偏移量', () {
    final c = _conv('<p>　　第一段文字。</p>\n  <p>\n  第二段\n</p><div>第三段</div>');
    final t = _texts(c);
    expect(t.map((b) => b.text), ['第一段文字。', '第二段', '第三段']);
    // 块与块之间算一个换行
    expect(t.map((b) => b.offset), [0, 7, 11]);
    expect(c.length, 15);
    expect(t.first.style.role, BlockRole.body);
  });

  test('源码里中文之间的换行不变成空格，英文单词之间的保留一个空格', () {
    final t = _texts(
      _conv('<p>他说\n  今天下雨</p><p>hello\n   world</p><p>第一章  风起</p>'),
    );
    // 原文里的空格保留（多个合成一个）
    expect(t.map((b) => b.text), ['他说今天下雨', 'hello world', '第一章 风起']);
  });

  test('h1–h3 是章节标题，h4–h6 是小标题；粗体、斜体、上标是带样式的片段', () {
    final c = _conv(
      '<h1>第一章 风起</h1><h4>一</h4>'
      '<p>普通<b>粗体</b>和<em>斜体</em>，注释<sup>[1]</sup>。</p>',
    );
    final t = _texts(c);
    expect(t[0].style.role, BlockRole.title);
    expect(t[1].style.role, BlockRole.heading);
    final p = t[2];
    expect(p.text, '普通粗体和斜体，注释[1]。');
    final runs = {
      for (final r in p.runs) p.text.substring(r.start, r.end): r.style,
    };
    expect(runs['粗体']!.bold, isTrue);
    expect(runs['斜体']!.italic, isTrue);
    expect(runs['[1]']!.script, 1);
  });

  test('<br> 分段；<hr> 是分隔线；列表项前加圆点或序号', () {
    final c = _conv(
      '<p>第一行<br/>第二行</p><hr/><ul><li>甲</li></ul><ol><li>乙</li><li>丙</li></ol>',
    );
    expect(c.blocks.whereType<RuleBlock>(), hasLength(1));
    expect(_texts(c).map((b) => b.text), ['第一行', '第二行', '• 甲', '1. 乙', '2. 丙']);
    expect(_texts(c)[2].style.left, greaterThan(0), reason: '列表有左缩进');
  });

  test('XHTML 的 <a id="x"/> 自闭合标签不会把后面的内容包进去；锚点指向所在段落', () {
    final c = _conv('<p>开头</p><p><a id="n1"/>第二段</p><p>第三段</p><div id="end"/>');
    final t = _texts(c);
    expect(t.map((b) => b.text), ['开头', '第二段', '第三段']);
    expect(t.every((b) => b.runs.isEmpty), isTrue, reason: '没有被当成链接样式');
    expect(c.anchors['n1'], t[1].offset);
    expect(c.anchors['end'], c.length, reason: '最后的锚点指向章末');
  });

  test('display:none 和 hidden 的内容不显示（两种显示方式都去掉，保证文字一致）', () {
    final c = _conv(
      '<p>看得见</p><p class="hide">看不见</p><p hidden="">也看不见</p>',
      css: '.hide { display: none }',
    );
    expect(_texts(c).map((b) => b.text), ['看得见']);
  });

  test('只有图片的段落：图片独占一块，路径按章节文件的位置解析；文字里的图片是行内图片', () {
    final c = _conv(
      '<p><img src="../images/a%20b.png"/></p><p>生僻字<img src="../images/zi.png"/>在这里</p>',
    );
    final img = c.blocks.whereType<ImageBlock>().single;
    expect(img.image.key, 'OEBPS/images/a b.png');
    final t = _texts(c).single;
    expect(t.text, '生僻字$objectChar在这里');
    expect(t.runs.single.image!.key, 'OEBPS/images/zi.png');
  });

  test('SVG 包着的封面图也能读出来', () {
    final c = _conv(
      '<div><svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">'
      '<image xlink:href="../images/cover.jpg"/></svg></div>',
    );
    expect(
      c.blocks.whereType<ImageBlock>().single.image.key,
      'OEBPS/images/cover.jpg',
    );
  });

  test('表格逐行显示，单元格之间空一格；ruby 注音不显示', () {
    final c = _conv(
      '<table><tr><th>姓名</th><td>林远</td></tr></table><p><ruby>漢<rt>han</rt></ruby>字</p>',
    );
    expect(_texts(c).map((b) => b.text), ['姓名　林远', '漢字']);
  });

  test('网文转制的书用 <p> 写章节名：开头像章节标题的段落按标题显示', () {
    final c = _conv('<p>第十二章 风起青石镇</p><p>正文。</p>');
    expect(_texts(c).first.style.role, BlockRole.title);
    expect(_texts(c)[1].style.role, BlockRole.body);
  });

  test('统一排版：保留居中，缩进和字号用阅读设置；书籍样式：读 CSS 的缩进、字号、对齐', () {
    const body =
        '<p class="c">＊　＊　＊</p><p class="t">正文段落</p><p class="big">大字</p><p>　　原文缩进</p>';
    const css =
        '.c { text-align: center } p.t { text-indent: 2em; text-align: left } .big { font-size: 1.5em }';
    final unified = _texts(_conv(body, css: css));
    expect(unified[0].style.align, TextAlign.center);
    expect(unified[0].style.indent, 0, reason: '居中的段落不缩进');
    expect(unified[1].style.indent, isNull, reason: '统一排版按阅读设置缩进');
    expect(unified[2].style.fontScale, isNull);

    final book = _texts(_conv(body, css: css, mode: EpubStyleMode.book));
    expect(book[1].style.indent, 2);
    expect(book[1].style.align, TextAlign.left);
    expect(book[2].style.fontScale, 1.5);
    expect(book[3].style.indent, 2, reason: '没写 text-indent 时按原文的全角空格缩进');

    // 两种方式的文字和位置完全一样（切换后阅读位置不变）
    expect(
      book.map((b) => (b.offset, b.text)),
      unified.map((b) => (b.offset, b.text)),
    );
  });

  test('原书样式：段前段后（margin）、带层级的 CSS 规则、标题字号上限；统一排版不受影响', () {
    const css = '''
      p { margin: 0 0 0.8em; text-indent: 2em }
      .chapter h1 { font-size: 3em; margin-top: 2em }
      div.quote p { margin-left: 2em; text-indent: 0 }
      .gap { margin: 10% 0 }
    ''';
    const body =
        '<div class="chapter"><h1>第一章</h1><p>正文一。</p>'
        '<div class="quote"><p>引文。</p></div><p class="gap">百分比不认。</p></div>';
    final book = _texts(_conv(body, css: css, mode: EpubStyleMode.book));
    expect(book[0].style.role, BlockRole.title);
    expect(book[0].style.fontScale, 1.6, reason: '3em 的标题限制到 1.6 倍');
    expect(book[0].style.before, 2);
    expect(book[1].style.before, 0);
    expect(book[1].style.after, 0.8);
    expect(book[1].style.indent, 2);
    expect(book[2].style.left, 2, reason: 'div.quote p 套用了');
    expect(book[2].style.indent, 0);
    expect(book[3].style.before, isNull, reason: '百分比外边距不认');
    final unified = _texts(_conv(body, css: css));
    for (final b in unified) {
      expect(b.style.before, isNull);
      expect(b.style.after, isNull);
    }
  });

  test('CSS 选择器：标签、类、id，以及用空格 / > 连起来的层级；伪类、属性等不认的整条跳过', () {
    final sheet = StyleSheet.parse('''
      /* 注释 */
      p { text-indent: 2em }
      div.content p { text-align: center }
      .chapter > p.first { font-weight: bold }
      p:first-child, a[href], p + p, * { color: red }
      @media screen { p { text-align: center } }
      p.a.b, .x, #note { font-weight: bold !important }
    ''');
    expect(sheet.rules.map((r) => (r.tag, r.classes.join('.'))), [
      ('p', ''),
      ('p', ''),
      ('p', 'first'),
      ('p', 'a.b'),
      (null, 'x'),
      (null, ''),
    ]);
    expect(sheet.match('p', {'a', 'b'}), {
      'text-indent': '2em',
      'font-weight': 'bold',
    });
    expect(sheet.match('p', {'a'}), {'text-indent': '2em'});
    // 后代：中间隔几层都行
    const div = CssElement('div', {'content'});
    const sec = CssElement('section', {});
    expect(sheet.matchChain([div, sec, const CssElement('p', {})]), {
      'text-indent': '2em',
      'text-align': 'center',
    });
    // 子元素：必须是直接的上一层
    const ch = CssElement('div', {'chapter'});
    const first = CssElement('p', {'first'});
    expect(sheet.matchChain([ch, first])['font-weight'], 'bold');
    expect(sheet.matchChain([ch, sec, first])['font-weight'], isNull);
    // id
    expect(sheet.matchChain([const CssElement('span', {}, 'note')]), {
      'font-weight': 'bold',
    });
    expect(cssLengthEm('24px'), 1.5);
    expect(cssLengthEm('200%'), 2);
    expect(cssFontScale('large'), 1.2);
  });

  group('注释', () {
    List<StyledRun> notes(ConvertedChapter c) => [
      for (final b in _texts(c))
        for (final r in b.runs)
          if (r.note != null) r,
    ];

    test('EPUB 3 的 noteref：注释号标成注释，注释内容在同一个文件里时直接取出来（去掉开头的编号）', () {
      final c = _conv(
        '<p>他走进城门<a epub:type="noteref" href="#n1"><sup>[1]</sup></a>，天黑了。</p>'
        '<aside epub:type="footnote" id="n1"><p><a href="#r1">[1]</a> 城门：旧时的北门。</p></aside>',
      );
      final b = _texts(c).first;
      // 原文的字不变（位置、笔记都按原文算）
      expect(b.text, '他走进城门[1]，天黑了。');
      final n = notes(c);
      expect(n, hasLength(1));
      expect((n.single.start, n.single.end), (5, 8));
      expect(n.single.note!.target, 'OEBPS/text/ch1.xhtml#n1');
      expect(n.single.note!.text, '城门：旧时的北门。');
      // 外面包着的上标样式让给注释
      expect(b.runs.where((r) => r.style.script != 0), isEmpty);
    });

    test('多看格式：注释是一个小图标，注释在书末的文件里（内容点开时再读）', () {
      final c = _conv(
        '<p>正文<a class="duokan-footnote" href="../text/notes.xhtml#note_3">'
        '<img src="../images/note.png"/></a>继续。</p>',
      );
      final b = _texts(c).single;
      expect(b.text, '正文￼继续。');
      final n = notes(c).single;
      expect(n.image, isNull);
      expect(n.note!.target, 'OEBPS/text/notes.xhtml#note_3');
      expect(n.note!.text, isNull);
    });

    test('只有短标记文字的锚点链接也算；普通链接、章末注释列表里指回正文的编号不算', () {
      final c = _conv(
        '<p>甲<a href="#a1" id="r1">①</a>乙<a href="#sec2">见第二节</a>'
        '<a href="http://x.org/#a">[2]</a></p>'
        '<p id="a1"><a href="#r1">①</a>注释一</p>',
      );
      final n = notes(c);
      expect(n, hasLength(1));
      expect(n.single.note!.text, '注释一');
    });

    test('footnoteTextIn：锚点在行内时取它所在的那一段；找不到返回 null', () {
      final doc = parseXhtml(
        '<html><body><div><p><span id="x"></span>[3] 第三条注释。</p></div></body></html>',
      );
      expect(footnoteTextIn(doc, 'x'), '第三条注释。');
      expect(footnoteTextIn(doc, 'nope'), isNull);
    });
  });

  test('大备书库的 db- 类：两种排版都照样显示（篇名按标题样式装饰，说话人用强调色，旧版的章号、寄语不显示）', () {
    for (final mode in EpubStyleMode.values) {
      final c = _conv(
        '<h1 class="db-title">第一篇　学而</h1><p class="db-cn">一之一</p>'
        '<p class="c"><span class="db-spk">子曰</span>：“学而时习之。”</p>'
        '<p class="db-motto-head">大备　·　寄语</p><p class="db-motto">寄语</p>',
        css: '.db-title { font-size: 3em; text-align: left; }',
        mode: mode,
      );
      final t = _texts(c);
      expect(t.map((b) => b.text), ['第一篇　学而', '子曰：“学而时习之。”']);
      expect(t[0].style, BlockStyle.title, reason: '$mode');
      expect(t[0].style.fixed, isFalse);
      final spk = t[1].runs.single;
      expect(t[1].text.substring(spk.start, spk.end), '子曰');
      expect(spk.style.tone, TextTone.accent);
      expect(spk.style.scale, closeTo(0.9, 1e-9));
    }
  });

  test('db-page：整页垂直居中；db-seal 里的印章按字号定宽，db-rule 是短分隔线', () {
    final c = _conv(
      '<p class="db-big">终</p><hr class="db-rule"/>'
      '<p class="db-seal"><img src="../img/seal.png"/></p><hr/>',
    );
    // 用 <body class="db-page"> 包一层：测试辅助函数只给 body 内容
    final page = convertXhtml(
      '<html xmlns="http://www.w3.org/1999/xhtml"><body class="db-page">'
      '<p class="db-big">终</p><hr class="db-rule"/>'
      '<p class="db-seal"><img src="../img/seal.png"/></p></body></html>',
      path: 'OEBPS/text/end.xhtml',
      sheet: StyleSheet.parse(''),
      mode: EpubStyleMode.unified,
    );
    expect(page.blocks.every((b) => b.style.centerPage), isTrue);
    final rule = page.blocks.whereType<RuleBlock>().single;
    expect(rule.style.imageWidth, 2.4);
    final seal = page.blocks.whereType<ImageBlock>().single;
    expect(seal.style.imageWidth, 3);

    // 不在 db-page 里：不居中；没有 db-rule 的 hr 是普通分隔线
    expect(c.blocks.any((b) => b.style.centerPage), isFalse);
    expect(c.blocks.whereType<RuleBlock>().last.style.imageWidth, isNull);
  });

  test('英文原版书的 db- 类：诗行按层级缩进、署名靠右、小标题和图注；放在引文里时跟着引文往里缩', () {
    final c = _conv(
      '<p class="db-ni">It is a truth.</p>'
      '<p class="db-stanza">Twinkle, twinkle,</p>'
      '<p class="db-verse2">little bat!</p>'
      '<p class="db-h">II</p>'
      '<p class="db-caption">“Who are you?”</p>'
      '<blockquote><p class="db-right">Yours, R. Walton</p>'
      '<p class="db-verse1">in a line</p></blockquote>',
    );
    final t = _texts(c);
    expect(t.map((b) => b.text), [
      'It is a truth.',
      'Twinkle, twinkle,',
      'little bat!',
      'II',
      '“Who are you?”',
      'Yours, R. Walton',
      'in a line',
    ]);
    expect(t[0].style.indent, 0);
    expect(t[1].style.left, 0);
    expect(t[1].style.before, greaterThan(0), reason: '一节诗的第一行前面空一点');
    expect(t[2].style.left, 2);
    expect(t[2].style.after, 0);
    expect(t[3].style.role, BlockRole.heading);
    expect(t[3].style.align, TextAlign.center);
    expect(t[4].style.tone, TextTone.faint);
    final quote = t[5].style.left;
    expect(quote, greaterThan(0), reason: '引文里的段落往里缩');
    expect(t[5].style.align, TextAlign.right);
    expect(t[6].style.left, quote + 1);
  });

  test('BlockStyle.withLeft：只加左缩进，其余不变', () {
    const s = BlockStyle(align: TextAlign.right, indent: 0, left: 1, after: 0);
    expect(identical(s.withLeft(0), s), isTrue);
    final m = s.withLeft(2);
    expect(m.left, 3);
    expect(
      m,
      const BlockStyle(align: TextAlign.right, indent: 0, left: 3, after: 0),
    );
  });
}
