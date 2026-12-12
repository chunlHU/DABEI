import 'package:flutter/painting.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;

import '../reader/render/content.dart';
import '../txt/chapter_rules.dart';
import 'css.dart';

/// EPUB 的两种显示方式。
enum EpubStyleMode {
  /// 统一排版：只看标签语义（标题、粗体、斜体、居中、引用、列表），字号行距缩进都用阅读设置
  unified,

  /// 书籍自带样式：另外读取 CSS 里的缩进、字号、段距、对齐
  book,
}

/// 转换结果：一章的内容块、锚点（#id → 字符偏移量）、纯文本总长度。
class ConvertedChapter {
  const ConvertedChapter(this.blocks, this.anchors, this.length);

  final List<ContentBlock> blocks;
  final Map<String, int> anchors;

  /// 本章纯文本的长度（位置的取值范围）
  final int length;
}

/// 行内图片的占位字符
const objectChar = '￼';

/// 把一章 XHTML 转换成内容块。纯 Dart，可以在后台 Isolate 里运行。
///
/// 位置约定：每个块的 offset 是它在本章纯文本中的起点，块与块之间算一个换行；
/// 图片、分隔线各占一个字。两种显示方式抽出的文字完全一样，所以切换方式后阅读位置不变。
///
/// [path] 是这一章在 zip 中的路径（用来解析图片的相对路径），[sheet] 是 `<link>` 引用的样式表。
ConvertedChapter convertXhtml(
  String source, {
  required String path,
  StyleSheet? sheet,
  EpubStyleMode mode = EpubStyleMode.unified,
}) => _Converter(path, sheet ?? StyleSheet.empty, mode).run(source);

/// 解析一章 XHTML（先把 HTML 解析规则下会出错的自闭合标签改写好）
dom.Document parseXhtml(String source) =>
    html.parse(_Converter._fixSelfClosing(source));

/// 注释号："[1]""（2）""①""注1""*"这类短短的标记
final _noteMark = RegExp(
  r'^[\[(（〔［【〈<]?\s*(?:\d{1,4}|[a-zA-Z*†‡]|[①-⑳㉑-㉟㊱-㊿❶-❿➀-➓]|注\s*\d{0,4}|[一二三四五六七八九十百]{1,4})\s*[\])）〕］】〉>]?$',
);

/// 注释内容开头的编号（"[1]""1.""①"），显示时去掉
final _noteLead = RegExp(
  r'^\s*(?:[\[(（〔［【]\s*\d{1,4}\s*[\])）〕］】]|\d{1,4}\s*[.、．:：]|[①-⑳㉑-㉟㊱-㊿❶-❿➀-➓])\s*',
);

String _epubType(dom.Element e) {
  for (final a in e.attributes.entries) {
    final k = a.key.toString().toLowerCase();
    if (k == 'epub:type' || k == 'role' || k.endsWith(':type')) {
      return a.value.toLowerCase();
    }
  }
  return '';
}

/// [a] 是注释链接时返回注释的位置（zip 里的路径#锚点），否则 null。认这几种：
/// EPUB 3 的 `epub:type="noteref"`、多看等书的 `class="...footnote..."`，
/// 以及指向锚点、文字是"[1]""①""注"这类短标记或者只有一个小图标的链接。
String? noteLinkTarget(dom.Element a, String path) {
  final href = a.attributes['href'];
  if (href == null) return null;
  final hash = href.indexOf('#');
  if (hash < 0 || hash == href.length - 1) return null;
  final file = href.substring(0, hash);
  if (file.contains(':')) return null; // http:、mailto: 之类
  final text = a.text.trim();
  if (text.length > 12) return null;
  final type = _epubType(a);
  final classes = a.className.toLowerCase().split(RegExp(r'\s+'));
  final strong =
      type.contains('noteref') ||
      classes.any(
        (c) =>
            c.contains('footnote') ||
            c.contains('noteref') ||
            c == 'note' ||
            c.startsWith('note-') ||
            c.startsWith('note_'),
      );
  final icon =
      text.isEmpty &&
      (a.querySelector('img') != null || a.querySelector('image') != null);
  final weak = icon || (text.isNotEmpty && _noteMark.hasMatch(text));
  if (!strong && !weak) return null;
  if (!weak && text.length > 6) return null;
  final target = file.isEmpty
      ? path
      : p.posix.normalize(
          p.posix.join(p.posix.dirname(path), Uri.decodeFull(file)),
        );
  return '$target#${Uri.decodeFull(href.substring(hash + 1))}';
}

/// 文档里锚点 [id] 处的注释内容：锚点在行内（`<a id>`、`<span id>`）时取它所在的那一段；
/// 去掉开头的编号；找不到时返回 null。
String? footnoteTextIn(dom.Document doc, String id) {
  var t = doc.getElementById(id);
  if (t == null) {
    for (final a in doc.querySelectorAll('a')) {
      if (a.attributes['name'] == id) {
        t = a;
        break;
      }
    }
  }
  if (t == null) return null;
  var e = t;
  while ((!_blocks.contains(e.localName) || e.text.trim().isEmpty) &&
      e.parent != null &&
      e.parent!.localName != 'body' &&
      e.parent!.localName != 'html') {
    e = e.parent!;
  }
  var text = e.text
      .replaceAll(_cjkGap, '')
      .replaceAll(_spaces, ' ')
      .trim()
      .replaceFirst(_noteLead, '')
      .trim();
  if (text.isEmpty) return null;
  if (text.length > 3000) text = '${text.substring(0, 3000)}…';
  return text;
}

const _skip = {
  'head', 'script', 'style', 'template', 'noscript', 'title', 'rt', 'rp', //
  'button', 'input', 'select', 'textarea', 'object', 'iframe', 'audio', 'video',
};

const _blocks = {
  'address',
  'article',
  'aside',
  'blockquote',
  'body',
  'center',
  'dd',
  'details', //
  'dialog', 'div', 'dl', 'dt', 'fieldset', 'figcaption', 'figure', 'footer',
  'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'hgroup', 'li', 'main',
  'nav', 'ol', 'p', 'pre', 'section', 'table', 'thead', 'tbody', 'tfoot', 'tr',
  'caption', 'ul', 'html', 'summary',
};

/// 默认带左缩进的块（字号的倍数）
const _indented = {'blockquote': 2.0, 'li': 2.0, 'dd': 2.0};

/// 大备书库的书（大备读书自己做的公版书）用固定的 class 标出段落的作用，阅读器按大备的版式显示，
/// 统一排版和书籍自带样式两种方式下都一样——书的 CSS 只给别的阅读器看。
///
/// 段落：`db-title` 篇名（和别的书一样按这本书的标题样式装饰）、`db-sub` 篇名下的小字、
/// `db-note` 大备注释、`db-big` / `db-line` / `db-small` 扉页和结尾页上的大字、中字、小字、
/// `db-seal` 印章图片。行内：`db-spk` 说话人、`db-accent` 强调色、`db-faint` 淡色、`db-key` 着重。
/// `<hr class="db-rule">`：居中的一小段细线。`<body class="db-page">`：这一页上下居中（扉页、结尾页）。
const dabeiBlockStyles = <String, BlockStyle>{
  'db-title': BlockStyle.title,
  'db-sub': BlockStyle(
    align: TextAlign.center,
    indent: 0,
    fontScale: 0.74,
    tone: TextTone.faint,
    tracking: 0.32,
    before: 0,
    after: 2.4,
  ),
  'db-note': BlockStyle(
    indent: 0,
    left: 1,
    fontScale: 0.84,
    tone: TextTone.faint,
    before: 0.1,
    after: 0.8,
  ),
  'db-big': BlockStyle(
    align: TextAlign.center,
    indent: 0,
    fontScale: 2.6,
    tracking: 0.3,
    before: 0.6,
    after: 0.6,
  ),
  'db-line': BlockStyle(
    align: TextAlign.center,
    indent: 0,
    fontScale: 0.92,
    tracking: 0.16,
    before: 0.3,
    after: 0.3,
  ),
  'db-small': BlockStyle(
    align: TextAlign.center,
    indent: 0,
    fontScale: 0.76,
    tone: TextTone.faint,
    tracking: 0.12,
    before: 0.2,
    after: 0.2,
  ),
  'db-seal': BlockStyle(
    align: TextAlign.center,
    before: 1.4,
    after: 1.4,
    imageWidth: 3,
  ),
  // 英文原版书用到的：正文段落照样跟着阅读设置走，只定下缩进、对齐这些原书的版式
  'db-ni': BlockStyle(indent: 0),
  'db-right': BlockStyle(align: TextAlign.right, indent: 0),
  'db-center': BlockStyle(align: TextAlign.center, indent: 0),
  'db-h': BlockStyle(
    role: BlockRole.heading,
    align: TextAlign.center,
    indent: 0,
    fontScale: 1.1,
    before: 1.6,
    after: 1.0,
  ),
  ..._verseStyles,
  'db-fig': BlockStyle(align: TextAlign.center, before: 0.8, after: 0.8),
  // 半页插图：约半个页宽（字号的倍数，跟着字号缩放）
  'db-fig-half': BlockStyle(
    align: TextAlign.center,
    before: 0.8,
    after: 0.8,
    imageWidth: 10,
  ),
  'db-caption': BlockStyle(
    align: TextAlign.center,
    indent: 0,
    fontScale: 0.84,
    tone: TextTone.faint,
    before: 0,
    after: 1,
  ),
  'db-en-title': BlockStyle(
    align: TextAlign.center,
    indent: 0,
    fontScale: 1.3,
    before: 0.4,
    after: 0.2,
  ),
  'db-en-line': BlockStyle(
    align: TextAlign.center,
    indent: 0,
    fontScale: 0.92,
    tone: TextTone.faint,
    before: 0.2,
    after: 0.2,
  ),
};

/// 诗行：`db-verse` 一行，`db-stanza` 一节的第一行（前面空一点）；后面的数字是这一行往里缩几个字
/// （原书的诗常常一行比一行缩进，《爱丽丝》里老鼠尾巴的诗就是靠缩进排出形状）。
/// 诗行之间不留段距，也不首行缩进、不两端对齐。
const _verseStyles = <String, BlockStyle>{
  'db-verse': BlockStyle(align: TextAlign.left, indent: 0, after: 0),
  'db-verse1': BlockStyle(align: TextAlign.left, indent: 0, after: 0, left: 1),
  'db-verse2': BlockStyle(align: TextAlign.left, indent: 0, after: 0, left: 2),
  'db-verse3': BlockStyle(align: TextAlign.left, indent: 0, after: 0, left: 3),
  'db-verse4': BlockStyle(align: TextAlign.left, indent: 0, after: 0, left: 4),
  'db-verse5': BlockStyle(align: TextAlign.left, indent: 0, after: 0, left: 5),
  'db-verse6': BlockStyle(align: TextAlign.left, indent: 0, after: 0, left: 6),
  'db-stanza': BlockStyle(
    align: TextAlign.left,
    indent: 0,
    before: 0.9,
    after: 0,
  ),
  'db-stanza1': BlockStyle(
    align: TextAlign.left,
    indent: 0,
    before: 0.9,
    after: 0,
    left: 1,
  ),
  'db-stanza2': BlockStyle(
    align: TextAlign.left,
    indent: 0,
    before: 0.9,
    after: 0,
    left: 2,
  ),
  'db-stanza3': BlockStyle(
    align: TextAlign.left,
    indent: 0,
    before: 0.9,
    after: 0,
    left: 3,
  ),
  'db-stanza4': BlockStyle(
    align: TextAlign.left,
    indent: 0,
    before: 0.9,
    after: 0,
    left: 4,
  ),
  'db-stanza5': BlockStyle(
    align: TextAlign.left,
    indent: 0,
    before: 0.9,
    after: 0,
    left: 5,
  ),
  'db-stanza6': BlockStyle(
    align: TextAlign.left,
    indent: 0,
    before: 0.9,
    after: 0,
    left: 6,
  ),
};

/// 不再显示的大备书库段落：章号、篇末寄语（旧版书里还有）
const dabeiDropped = {'db-cn', 'db-motto-head', 'db-motto'};

/// 大备书库的行内 class：颜色、相对字号、加粗
const _dabeiRuns = <String, (TextTone, double, bool)>{
  'db-spk': (TextTone.accent, 0.9, false),
  'db-accent': (TextTone.accent, 1, false),
  'db-faint': (TextTone.faint, 1, false),
  'db-key': (TextTone.accent, 1, true),
};

/// 加上"整页上下居中"
BlockStyle _centered(BlockStyle s) => BlockStyle(
  role: s.role,
  align: s.align,
  indent: s.indent,
  fontScale: s.fontScale,
  before: s.before,
  after: s.after,
  left: s.left,
  bold: s.bold,
  italic: s.italic,
  tone: s.tone,
  tracking: s.tracking,
  fixed: s.fixed,
  centerPage: true,
  imageWidth: s.imageWidth,
);

/// 浏览器默认的标题字号
const _headingScale = {
  'h1': 1.6, 'h2': 1.4, 'h3': 1.2, 'h4': 1.0, 'h5': 0.9, 'h6': 0.8, //
};

// 中日韩文字之间的源码换行不算空格（网页里中文换行处不该出现空格）；
// 只去掉带换行的空白，原文里的空格（"第一章 风起"）保留
final _cjkGap = RegExp(
  r'(?<=[　-〿㐀-鿿豈-﫿＀-￯])[ \t\f]*[\r\n][ \t\r\n\f]*'
  r'(?=[　-〿㐀-鿿豈-﫿＀-￯])',
);
final _spaces = RegExp(r'[ \t\r\n\f]+');
final _selfClosing = RegExp(r'<([a-zA-Z][\w:-]*)((?:\s[^<>]*?)?)\s*/>');
const _voidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', //
  'param', 'source', 'track', 'wbr', 'image', 'path', 'circle', 'rect',
};

bool _isSpace(int c) =>
    c == 0x20 ||
    c == 0x09 ||
    c == 0x0A ||
    c == 0x0D ||
    c == 0x0C ||
    c == 0x3000 ||
    c == 0xA0;

/// 继承下来的样式。
class _Ctx {
  const _Ctx({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.scale = 1,
    this.script = 0,
    this.align,
    this.indent,
    this.left = 0,
    this.pre = false,
    this.role = BlockRole.body,
    this.heading,
    this.before,
    this.after,
    this.dabei,
    this.tone = TextTone.plain,
    this.dbScale = 1,
    this.centerPage = false,
  });

  final bool bold, italic, underline;

  /// 大备书库的段落版式（见 [dabeiBlockStyles]）
  final BlockStyle? dabei;

  /// 大备书库行内 class 定的颜色、字号（统一排版时也用）
  final TextTone tone;
  final double dbScale;

  /// 在 `<body class="db-page">` 里
  final bool centerPage;

  /// 段前、段后（CSS 的 margin-top / margin-bottom，字号的倍数；不继承）
  final double? before, after;

  /// 相对正文字号的倍数
  final double scale;
  final int script;
  final TextAlign? align;

  /// 首行缩进（字号的倍数；CSS 的 text-indent 会继承）
  final double? indent;
  final double left;
  final bool pre;
  final BlockRole role;

  /// 所在的标题标签（h1–h6）
  final String? heading;

  _Ctx copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    double? scale,
    int? script,
    TextAlign? align,
    double? indent,
    double? left,
    bool? pre,
    BlockRole? role,
    String? heading,
    double? before,
    double? after,
    BlockStyle? dabei,
    TextTone? tone,
    double? dbScale,
    bool? centerPage,
  }) => _Ctx(
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    scale: scale ?? this.scale,
    script: script ?? this.script,
    align: align ?? this.align,
    indent: indent ?? this.indent,
    left: left ?? this.left,
    pre: pre ?? this.pre,
    role: role ?? this.role,
    heading: heading ?? this.heading,
    before: before ?? this.before,
    after: after ?? this.after,
    dabei: dabei ?? this.dabei,
    tone: tone ?? this.tone,
    dbScale: dbScale ?? this.dbScale,
    centerPage: centerPage ?? this.centerPage,
  );

  /// 子元素继承的部分（外边距不继承）
  _Ctx get inherited => before == null && after == null
      ? this
      : _Ctx(
          bold: bold,
          italic: italic,
          underline: underline,
          scale: scale,
          script: script,
          align: align,
          indent: indent,
          left: left,
          pre: pre,
          role: role,
          heading: heading,
          dabei: dabei,
          tone: tone,
          dbScale: dbScale,
          centerPage: centerPage,
        );
}

class _Converter {
  _Converter(this.path, this.sheet, this.mode);

  final String path;
  StyleSheet sheet;
  final EpubStyleMode mode;

  final blocks = <ContentBlock>[];
  final anchors = <String, int>{};
  final _pendingAnchors = <String>[];
  int _offset = 0;

  // 正在拼的段落
  final _text = StringBuffer();
  final _runs = <StyledRun>[];
  _Ctx _block = const _Ctx();

  bool get _book => mode == EpubStyleMode.book;

  /// 注释链接（`<a>` → 注释），转换前先找好
  final _notes = Map<dom.Element, FootnoteRef>.identity();

  ConvertedChapter run(String source) {
    final doc = html.parse(_fixSelfClosing(source));
    _findNotes(doc);
    // 文件里的 <style>
    for (final s in doc.querySelectorAll('style')) {
      sheet = sheet.merge(StyleSheet.parse(s.text, orderBase: 100000));
    }
    final body = doc.body ?? doc.documentElement;
    if (body != null) _element(body, const _Ctx());
    _flush();
    for (final id in _pendingAnchors) {
      anchors[id] = _offset;
    }
    _markTitle();
    return ConvertedChapter(blocks, anchors, _offset);
  }

  /// 找出这一章里的注释链接。注释本身（章末、书末注释列表里指回正文的"[1]"）不算：
  /// 它在注释的锚点里面，或者在一段的开头（正文里的注释号不会出现在段首）。
  void _findNotes(dom.Document doc) {
    final found = <dom.Element, String>{};
    for (final a in doc.querySelectorAll('a')) {
      final target = noteLinkTarget(a, path);
      if (target != null && !_leadsBlock(a)) found[a] = target;
    }
    if (found.isEmpty) return;
    final here = '$path#';
    final ids = {
      for (final t in found.values)
        if (t.startsWith(here)) t.substring(here.length),
    };
    for (final MapEntry(key: a, value: target) in found.entries) {
      if (_inNoteBody(a, ids)) continue;
      final text = target.startsWith(here)
          ? footnoteTextIn(doc, target.substring(here.length))
          : null;
      _notes[a] = FootnoteRef(target, text);
    }
  }

  static bool _inNoteBody(dom.Element a, Set<String> ids) {
    for (dom.Element? e = a; e != null; e = e.parent) {
      if (e.id.isNotEmpty && ids.contains(e.id)) return true;
      final name = e.attributes['name'];
      if (name != null && ids.contains(name)) return true;
      final type = _epubType(e);
      if (type.contains('footnote') ||
          type.contains('endnote') ||
          type.contains('rearnote')) {
        return true;
      }
      final cls = e.className.toLowerCase();
      if (cls.contains('footnote-item') || cls.contains('footnote-content')) {
        return true;
      }
    }
    return false;
  }

  /// [a] 是不是它所在那一段的第一样东西（前面没有字、没有图）
  static bool _leadsBlock(dom.Element a) {
    var block = a.parent;
    while (block != null && !_blocks.contains(block.localName)) {
      block = block.parent;
    }
    if (block == null) return false;
    bool? first(dom.Node n) {
      if (identical(n, a)) return true;
      if (n is dom.Text) return n.data.trim().isEmpty ? null : false;
      if (n is dom.Element) {
        if (n.localName == 'img') return false;
        for (final c in n.nodes) {
          final r = first(c);
          if (r != null) return r;
        }
      }
      return null;
    }

    return first(block) ?? false;
  }

  /// XHTML 里的 `<a id="x"/>`、`<div/>` 在 HTML 解析规则下会被当成没闭合的标签，把后面的内容都包进去，
  /// 先改写成 `<a id="x"></a>`。
  static String _fixSelfClosing(String s) =>
      s.replaceAllMapped(_selfClosing, (m) {
        final tag = m[1]!;
        return _voidTags.contains(tag.toLowerCase())
            ? m[0]!
            : '<$tag${m[2]}></$tag>';
      });

  void _node(dom.Node n, _Ctx ctx) {
    if (n is dom.Element) {
      _element(n, ctx);
    } else if (n is dom.Text) {
      _textNode(n.data, ctx);
    }
  }

  /// 从根元素到当前元素（匹配 `div p` 这类带层级的 CSS 规则）
  final _chain = <CssElement>[];

  void _element(dom.Element e, _Ctx ctx) {
    final tag = (e.localName ?? '').toLowerCase();
    if (_skip.contains(tag)) return;
    _chain.add(CssElement(tag, e.classes.toSet(), e.id.isEmpty ? null : e.id));
    try {
      _elementIn(e, tag, ctx);
    } finally {
      _chain.removeLast();
    }
  }

  void _elementIn(dom.Element e, String tag, _Ctx ctx) {
    final decls = {
      ...sheet.matchChain(_chain),
      ...parseDeclarations(e.attributes['style'] ?? ''),
    };
    final id = e.id.isNotEmpty
        ? e.id
        : (tag == 'a' ? e.attributes['name'] : null);
    if (id != null && id.isNotEmpty) _pendingAnchors.add(id);
    // 隐藏的内容两种显示方式都不要（保证两种方式的文字一样）
    if (decls['display'] == 'none' || e.attributes.containsKey('hidden')) {
      return;
    }
    // 大备书库早先的版本里有章号（"一之一"）和篇末寄语，现在不显示了（书架上的旧版也一样）
    if (e.classes.any(dabeiDropped.contains)) return;

    switch (tag) {
      case 'br':
        if (ctx.pre) {
          _append('\n', ctx);
        } else {
          _flush();
        }
        return;
      case 'img':
        final src = e.attributes['src'];
        if (src != null) _image(src, ctx);
        return;
      case 'svg':
        for (final img in e.querySelectorAll('image')) {
          final href = img.attributes.entries
              .where((a) => a.key.toString().endsWith('href'))
              .map((a) => a.value)
              .firstOrNull;
          if (href != null) _image(href, ctx);
        }
        return;
      case 'hr':
        _flush();
        // 大备书库的短线（结尾页"终"字下面）
        final short = e.classes.contains('db-rule');
        _emit(
          RuleBlock(
            offset: _offset,
            style: short || ctx.centerPage
                ? BlockStyle(
                    before: short ? 0.9 : 0.5,
                    after: short ? 0.9 : 0.5,
                    imageWidth: short ? 2.4 : null,
                    centerPage: ctx.centerPage,
                  )
                : BlockStyle.rule,
          ),
          1,
        );
        return;
    }

    final c = _derive(tag, e, decls, ctx);
    final note = tag == 'a' ? _notes[e] : null;
    if (note != null) {
      final start = _text.length;
      for (final child in e.nodes) {
        _node(child, c);
      }
      if (_text.length > start) _markNote(start, note);
      return;
    }
    if (_blocks.contains(tag)) {
      _flush();
      final saved = _block;
      _block = c;
      if (tag == 'li') _append(_listMarker(e), c);
      for (final child in e.nodes) {
        _node(child, c);
      }
      _flush();
      _block = saved;
    } else {
      if ((tag == 'td' || tag == 'th') && _text.isNotEmpty) {
        // 表格：一行一段，单元格之间空一格
        _append('　', ctx);
      }
      for (final child in e.nodes) {
        _node(child, c);
      }
    }
  }

  /// 列表项前的"• "或"1. "
  static String _listMarker(dom.Element li) {
    final parent = li.parent;
    if (parent?.localName != 'ol') return '• ';
    final items = parent!.children.where((x) => x.localName == 'li').toList();
    final start = int.tryParse(parent.attributes['start'] ?? '') ?? 1;
    return '${start + items.indexOf(li)}. ';
  }

  /// 算出元素的样式（继承 + 标签语义 + CSS）。
  _Ctx _derive(String tag, dom.Element e, Map<String, String> d, _Ctx ctx) {
    var c = ctx.inherited;
    switch (tag) {
      case 'b' || 'strong':
        c = c.copyWith(bold: true);
      case 'i' || 'em' || 'cite' || 'var' || 'dfn':
        c = c.copyWith(italic: true);
      case 'u' || 'ins':
        c = c.copyWith(underline: true);
      case 'sup':
        c = c.copyWith(script: 1);
      case 'sub':
        c = c.copyWith(script: -1);
      case 'small':
        c = c.copyWith(scale: c.scale * 0.85);
      case 'big':
        c = c.copyWith(scale: c.scale * 1.15);
      case 'center':
        c = c.copyWith(align: TextAlign.center);
      case 'pre':
        c = c.copyWith(pre: true);
      case 'th':
        c = c.copyWith(bold: true);
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        c = c.copyWith(
          role: tag.compareTo('h3') <= 0 ? BlockRole.title : BlockRole.heading,
          heading: tag,
          scale: _headingScale[tag],
        );
    }
    final left = _indented[tag];
    if (left != null) c = c.copyWith(left: c.left + left);
    final alignAttr = e.attributes['align']?.toLowerCase();
    final align = _align(d['text-align'] ?? alignAttr);
    if (align != null) c = c.copyWith(align: align);
    final weight = d['font-weight'];
    if (weight != null) {
      final n = int.tryParse(weight);
      c = c.copyWith(
        bold: weight == 'bold' || weight == 'bolder' || (n != null && n >= 600),
      );
    }
    final style = d['font-style'];
    if (style != null) {
      c = c.copyWith(italic: style == 'italic' || style == 'oblique');
    }
    final deco = d['text-decoration'] ?? d['text-decoration-line'];
    if (deco != null) c = c.copyWith(underline: deco.contains('underline'));
    final va = d['vertical-align'];
    if (va == 'super') c = c.copyWith(script: 1);
    if (va == 'sub') c = c.copyWith(script: -1);
    final indent = cssLengthEm(d['text-indent']);
    if (indent != null) c = c.copyWith(indent: indent);
    final fs = cssFontScale(d['font-size']);
    if (fs != null) {
      // 标题标签自己的字号替换默认标题字号，其他元素在继承的字号上相乘
      final base = c.heading != null && tag == c.heading ? 1.0 : c.scale;
      c = c.copyWith(scale: base * fs);
    }
    final ml = cssLengthEm(d['margin-left'] ?? d['padding-left']);
    if (ml != null && ml > 0 && _blocks.contains(tag)) {
      c = c.copyWith(left: c.left + ml);
    }
    if (_blocks.contains(tag)) {
      final (top, bottom) = _verticalMargins(d);
      if (top != null || bottom != null) {
        c = c.copyWith(before: top, after: bottom);
      }
    }
    return _dabei(tag, e, c, ctx);
  }

  /// 大备书库的 class（见 [dabeiBlockStyles]）：盖过书里 CSS 的字号、颜色
  _Ctx _dabei(String tag, dom.Element e, _Ctx c, _Ctx parent) {
    if (!e.classes.any((x) => x.startsWith('db-'))) return c;
    if (tag == 'body' && e.classes.contains('db-page')) {
      return c.copyWith(centerPage: true);
    }
    if (_blocks.contains(tag)) {
      for (final x in e.classes) {
        final style = dabeiBlockStyles[x];
        if (style != null) {
          return c.copyWith(
            dabei: style,
            role: style.role,
            scale: 1,
            dbScale: 1,
            tone: TextTone.plain,
          );
        }
      }
      return c;
    }
    for (final x in e.classes) {
      final run = _dabeiRuns[x];
      if (run == null) continue;
      final (tone, scale, bold) = run;
      return c.copyWith(
        tone: tone,
        scale: parent.scale * scale,
        dbScale: parent.dbScale * scale,
        bold: bold || c.bold,
      );
    }
    return c;
  }

  /// margin-top / margin-bottom（也看 margin 简写）；百分比（相对页宽）和 auto 不认
  static (double?, double?) _verticalMargins(Map<String, String> d) {
    double? len(String? v) {
      if (v == null || v.endsWith('%')) return null;
      final n = cssLengthEm(v);
      return n?.clamp(0.0, 3.0);
    }

    double? top, bottom;
    final m = d['margin']?.split(RegExp(r'\s+'));
    if (m != null && m.isNotEmpty && m.length <= 4) {
      top = len(m[0]);
      bottom = len(m.length >= 3 ? m[2] : m[0]);
    }
    return (len(d['margin-top']) ?? top, len(d['margin-bottom']) ?? bottom);
  }

  static TextAlign? _align(String? v) => switch (v) {
    'center' || 'middle' => TextAlign.center,
    'right' || 'end' => TextAlign.right,
    'left' || 'start' => TextAlign.left,
    'justify' => TextAlign.justify,
    _ => null,
  };

  void _textNode(String data, _Ctx ctx) {
    if (ctx.pre) {
      _append(data, ctx);
      return;
    }
    var s = data.replaceAll(_cjkGap, '').replaceAll(_spaces, ' ');
    if (s.isEmpty) return;
    // 只去掉合并后的半角空格；全角空格（原文缩进）留到段落结束时处理
    if ((_text.isEmpty || _endsWithSpace()) && s.startsWith(' ')) {
      s = s.substring(1);
      if (s.isEmpty) return;
    }
    _append(s, ctx);
  }

  bool _endsWithSpace() {
    final t = _text.toString();
    return t.isNotEmpty && t.codeUnitAt(t.length - 1) == 0x20;
  }

  void _append(String s, _Ctx ctx, {ImageRef? image}) {
    final start = _text.length;
    _text.write(s);
    final style = RunStyle(
      bold: ctx.bold && !_block.bold,
      italic: ctx.italic && !_block.italic,
      underline: ctx.underline,
      scale: _book ? ctx.scale / _block.scale : ctx.dbScale / _block.dbScale,
      script: ctx.script,
      tone: ctx.tone,
    );
    if (image == null && style.isPlain) return;
    final last = _runs.lastOrNull;
    if (image == null &&
        last != null &&
        last.image == null &&
        last.note == null &&
        last.end == start &&
        last.style == style) {
      _runs[_runs.length - 1] = StyledRun(last.start, _text.length, style);
    } else {
      _runs.add(StyledRun(start, _text.length, style, image: image));
    }
  }

  /// 段内 [start] 到现在的文字（注释号、注释小图标）标成注释：原来的样式片段去掉，换成一个注释片段
  void _markNote(int start, FootnoteRef note) {
    final t = _text.toString();
    var a = start, b = t.length;
    while (a < b && _isSpace(t.codeUnitAt(a))) {
      a++;
    }
    while (b > a && _isSpace(t.codeUnitAt(b - 1))) {
      b--;
    }
    if (a >= b) return;
    final kept = <StyledRun>[];
    for (final r in _runs) {
      if (r.end <= a || r.start >= b) {
        kept.add(r);
        continue;
      }
      // 和注释号部分重叠的（外面包着的上标、粗体）：只留注释号前后的部分
      if (r.start < a) {
        kept.add(StyledRun(r.start, a, r.style, image: r.image));
      }
      if (r.end > b) kept.add(StyledRun(b, r.end, r.style, image: r.image));
    }
    kept
      ..add(StyledRun(a, b, const RunStyle(), note: note))
      ..sort((x, y) => x.start.compareTo(y.start));
    _runs
      ..clear()
      ..addAll(kept);
  }

  void _image(String src, _Ctx ctx) {
    final key = src.startsWith('data:')
        ? src
        : p.posix.normalize(
            p.posix.join(
              p.posix.dirname(path),
              Uri.decodeFull(src.split('#').first),
            ),
          );
    _append(objectChar, ctx, image: ImageRef(key, Size.zero));
  }

  /// 结束当前段落：去掉首尾空白，生成内容块。
  void _flush() {
    final raw = _text.toString();
    final runs = List.of(_runs);
    _text.clear();
    _runs.clear();
    var a = 0, b = raw.length, fullWidth = 0;
    while (a < b && _isSpace(raw.codeUnitAt(a))) {
      if (raw.codeUnitAt(a) == 0x3000) fullWidth++;
      a++;
    }
    while (b > a && _isSpace(raw.codeUnitAt(b - 1)) && !_block.pre) {
      b--;
    }
    if (a >= b) return;
    final text = raw.substring(a, b);
    final shifted = [
      for (final r in runs)
        if (r.end > a && r.start < b)
          StyledRun(
            r.start.clamp(a, b) - a,
            r.end.clamp(a, b) - a,
            r.style,
            image: r.image,
            note: r.note,
          ),
    ];
    // 只有图片的段落：图片独占一块
    if (text.runes.every((c) => c == 0xFFFC) &&
        shifted.every((r) => r.image != null)) {
      final db = _block.dabei;
      for (final r in shifted) {
        _emit(
          ImageBlock(
            offset: _offset,
            image: r.image!,
            style: db == null
                ? BlockStyle.image
                : (_block.centerPage ? _centered(db) : db),
          ),
          1,
        );
      }
      return;
    }
    _emit(
      TextBlock(
        offset: _offset,
        text: text,
        style: _blockStyle(fullWidth),
        runs: shifted,
      ),
      text.length,
    );
  }

  void _emit(ContentBlock block, int length) {
    for (final id in _pendingAnchors) {
      anchors[id] = block.offset;
    }
    _pendingAnchors.clear();
    blocks.add(block);
    _offset += length + 1;
  }

  BlockStyle _blockStyle(int leadingFullWidth) {
    final c = _block;
    final db = c.dabei;
    if (db != null) return c.centerPage ? _centered(db) : db.withLeft(c.left);
    final centered = c.align == TextAlign.center || c.align == TextAlign.right;
    if (!_book) {
      return BlockStyle(
        role: c.role,
        align: centered ? c.align : (c.pre ? TextAlign.left : null),
        indent: centered || c.pre ? 0 : null,
        left: c.left,
        bold: c.bold && c.role == BlockRole.body,
        italic: c.italic,
      );
    }
    // 书籍自带样式：没写 text-indent 时按原文的全角空格缩进（网页默认不缩进）
    final indent =
        c.indent ??
        (c.role == BlockRole.body ? leadingFullWidth.toDouble() : 0);
    // 字号设个上下限：有的书标题写到 2em 以上，手机上一行放不下几个字
    final scale = switch (c.role) {
      BlockRole.title => c.scale.clamp(1.0, 1.6),
      BlockRole.heading => c.scale.clamp(0.9, 1.35),
      BlockRole.body => c.scale.clamp(0.7, 1.5),
    };
    return BlockStyle(
      role: c.role,
      align: c.pre ? TextAlign.left : c.align,
      indent: centered ? 0 : indent,
      before: c.before,
      after: c.after,
      fontScale: scale == 1 && c.role == BlockRole.body ? null : scale,
      left: c.left,
      bold: c.bold && c.role == BlockRole.body,
      italic: c.italic,
    );
  }

  /// 网文转制的书常用 `<p>第一章 ……</p>` 写章节名：一章开头几段里像章节标题的，按标题显示。
  void _markTitle() {
    for (var i = 0; i < blocks.length && i < 3; i++) {
      final b = blocks[i];
      if (b is! TextBlock) continue;
      if (b.style.role != BlockRole.body) return;
      // 大备书库的书自己标好了
      if (b.style.fixed || b.style.tone != TextTone.plain) return;
      if (matchTitle(b.text) == null) continue;
      final s = b.style;
      blocks[i] = TextBlock(
        offset: b.offset,
        text: b.text,
        runs: b.runs,
        style: BlockStyle(
          role: BlockRole.title,
          align: s.align,
          indent: 0,
          fontScale: _book ? s.fontScale : null,
          left: s.left,
          italic: s.italic,
        ),
      );
      return;
    }
  }
}
