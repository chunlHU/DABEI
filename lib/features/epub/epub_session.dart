import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Size, TextAlign;

import 'package:html/dom.dart' as dom;

import '../../app/strings.dart';
import '../reader/render/chapter_end_rule.dart';
import '../reader/render/content.dart';
import '../reader/render/page_images.dart';
import '../txt/chapter_rules.dart';
import '../txt/codec/decoders.dart';
import '../txt/codec/txt_encoding.dart';
import 'css.dart';
import 'epub_book.dart';
import 'image_size.dart';
import 'toc_heads.dart';
import 'xhtml_converter.dart';
import 'zip_reader.dart';

/// 一本打开中的 EPUB。
///
/// 章节 = spine 里的每个 XHTML 文件；单个文件特别大（整本书放在一个文件里）时，
/// 按大小切成几部分分别排版，避免一次排几十万字。阅读位置 = spine 序号 + 本章纯文本中的字符偏移量。
class EpubSession implements SectionSource {
  EpubSession._(this.zip, this.book, this._mode) {
    for (var s = 0; s < book.spine.length; s++) {
      _spineFirst.add(_sections.length);
      final parts = max(1, (book.spine[s].size / _partBytes).ceil());
      for (var k = 0; k < parts; k++) {
        _sections.add((spine: s, part: k, parts: parts));
      }
    }
    var acc = 0;
    for (final item in book.spine) {
      _spineStartBytes.add(acc);
      acc += max(1, item.size);
    }
    _totalBytes = max(1, acc);
    // 每章的页眉标题：这一章的第一个目录项；没有时沿用前一章的
    final first = <int, String>{};
    for (final e in book.toc) {
      first.putIfAbsent(e.spine, () => e.title);
    }
    String? title;
    for (var s = 0; s < book.spine.length; s++) {
      title = first[s] ?? title;
      _spineTitle.add(title);
    }
    images = PageImages(_readImage);
  }

  static Future<EpubSession> open(
    String path, {
    EpubStyleMode mode = EpubStyleMode.unified,
  }) async {
    final zip = await ZipReader.open(path);
    try {
      return EpubSession._(zip, EpubBook.parse(zip), mode);
    } catch (_) {
      await zip.close();
      rethrow;
    }
  }

  final ZipReader zip;
  final EpubBook book;
  EpubStyleMode _mode;

  /// 书里的图片（阅读页画页面时用）
  late final PageImages images;

  /// 每部分大约多大（解压后的 XHTML 字节数；中文约 4–5 万字）
  static const _partBytes = 160 * 1024;

  /// 超过这个大小的章节放到后台 Isolate 里解析
  static const _isolateThreshold = 48 * 1024;
  static const _cacheSize = 6;

  final _sections = <({int spine, int part, int parts})>[];
  final _spineFirst = <int>[];
  final _spineStartBytes = <int>[];
  late final int _totalBytes;
  final _spineTitle = <String?>[];
  final _chapters = <int, Future<ConvertedChapter>>{};
  final _lengths = <int, int>{};
  final _imageSizes = <String, Size?>{};
  final _css = <String, String>{};
  bool _disposed = false;

  EpubStyleMode get mode => _mode;

  @override
  int get sectionCount => _sections.length;

  int spineOf(int section) => _sections[section].spine;

  /// 第 [spine] 章的第一个 section
  int firstSectionOf(int spine) =>
      _spineFirst[spine.clamp(0, _spineFirst.length - 1)];

  /// 页眉显示的章节名
  String? titleOf(int section) => _spineTitle[_sections[section].spine];

  /// 换显示方式：文字不变（阅读位置不变），只是样式不同，需要重新转换。
  void setMode(EpubStyleMode mode) {
    if (mode == _mode) return;
    _mode = mode;
    _chapters.clear();
  }

  @override
  Future<SectionContent> sectionContent(int i) async {
    final sec = _sections[i];
    final ch = await chapter(sec.spine);
    final starts = _partStarts(ch, sec.parts);
    final start = starts[sec.part];
    final end = sec.part + 1 < sec.parts ? starts[sec.part + 1] : ch.length;
    // 预读下一章（翻到章末时不用等）
    if (sec.part + 1 == sec.parts && sec.spine + 1 < book.spine.length) {
      unawaited(chapter(sec.spine + 1).then((_) {}, onError: (_) {}));
    }
    return SectionContent(
      index: i,
      start: start,
      end: end,
      title: _spineTitle[sec.spine],
      endsChapter: sec.part + 1 == sec.parts && _wantsEnd(sec.spine, ch),
      blocks: [
        for (final b in ch.blocks)
          if (b.offset >= start && b.offset < end) b,
      ],
    );
  }

  final _endWanted = <int, bool>{};

  /// 这一章结尾画不画章末（封面、扉页、目录页、插图页不画，见 [wantsChapterEnd]；
  /// 正文开始之前的简介、出版说明、前言也不画，见 [storySpine]）
  bool _wantsEnd(int spine, ConvertedChapter ch) => _endWanted[spine] ??=
      spine >= storySpine &&
      wantsChapterEnd(ch.blocks, tocTitles: book.toc.map((e) => e.title));

  /// 故事正文从第几章（spine）开始：目录里第一个"第一卷""第一章""楔子""引子""序章"这样的条目。
  /// 它在目录很靠后的地方（前面一大串都是没序号的章名）时不算，免得整本书都不画章末
  late final int storySpine = () {
    final toc = book.toc;
    final k = toc.indexWhere((e) => isStoryStartTitle(e.title));
    if (k < 0 || k > max(20, toc.length * 0.3)) return 0;
    return toc[k].spine;
  }();

  /// 第 [section] 节对应的解压后字节数（一个文件切成几部分时平分；估算页码用）
  int sectionBytes(int section) {
    final sec = _sections[section];
    return max(1, book.spine[sec.spine].size ~/ sec.parts);
  }

  /// 第 [section] 节里字符偏移 [offset] 在这一章文件里大约第几个字节（估算页码用）
  double bytesInto(int section, int offset) {
    final s = _sections[section].spine;
    return percentOf(section, offset) * _totalBytes - _spineStartBytes[s];
  }

  /// 每章文件里锚点（id / name）的字节位置，打开目录时用到哪章读哪章
  final _anchorBytes = <int, Map<String, int>>{};

  static final _anchorAttr = RegExp(
    r'''\s(?:id|name)\s*=\s*["']([^"']+)["']''',
  );

  /// 目录项在它那一章文件里大约第几个字节（单位和 [bytesInto] 一样；估算页码、判断读到哪一项用）。
  ///
  /// 有的书整本放在一个文件里，各章只是文件里的锚点；只按文件算的话每章都是这个文件的第一页。
  /// [loaded] 是这一章转换好的内容（正在读的那章）：按转换后的位置算，和 [bytesInto] 同一把尺子；
  /// 其他章不为了页码去转换，直接在原文件里找 `id="锚点"`。
  double tocBytesInto(EpubTocEntry e, {ConvertedChapter? loaded}) {
    final frag = e.fragment;
    if (frag == null) return 0;
    final size = max(1, book.spine[e.spine].size);
    if (loaded != null && loaded.length > 0) {
      final at = loaded.anchors[frag];
      if (at != null) return (at / loaded.length).clamp(0.0, 1.0) * size;
    }
    final map = _anchorBytes[e.spine] ??= () {
      final bytes = zip.read(book.spine[e.spine].path);
      if (bytes == null) return const <String, int>{};
      // 按字节找：latin1 一个字节对一个字符，位置就是字节数
      final text = latin1.decode(bytes);
      return {
        for (final m in _anchorAttr.allMatches(text).toList().reversed)
          m[1]!: m.start,
      };
    }();
    final at = map[frag];
    return at == null ? 0 : min(at, size).toDouble();
  }

  List<EpubTocEntry>? _fullToc;

  /// 目录，加上书自带目录里漏掉的章：没有目录项指向的正文文件，第一个标题像章名
  /// （"第十二章 名称""卷三""Chapter 7"）的，按它在书里的顺序补进来。
  /// 一个文件接着上一个文件（一章拆成几个文件）时没有标题，不补。只在打开目录时读一次。
  List<EpubTocEntry> fullToc() => _fullToc ??= () {
    final toc = book.toc;
    if (toc.isEmpty) return toc;
    final covered = {for (final e in toc) e.spine};
    final first = toc.map((e) => e.spine).reduce(min);
    final added = <EpubTocEntry>[];
    var checked = 0;
    for (var s = first + 1; s < book.spine.length && checked < 400; s++) {
      if (covered.contains(s)) continue;
      checked++;
      final bytes = zip.read(book.spine[s].path);
      if (bytes == null) continue;
      final head = _firstHeading(decodeXhtml(bytes));
      if (head == null) continue;
      final m = matchTitle(head);
      if (m == null ||
          (m.kind != TitleKind.chapter && m.kind != TitleKind.volume)) {
        continue;
      }
      // 层级跟前面最近的一项（卷就跟前面最近的卷）
      final before = toc.lastWhere((e) => e.spine < s, orElse: () => toc.first);
      final level = m.kind == TitleKind.volume
          ? toc.map((e) => e.level).reduce(min)
          : before.level;
      added.add(EpubTocEntry(head, level, s, null));
    }
    if (added.isEmpty) return toc;
    final out = [...toc];
    for (final e in added) {
      // 插在第一个指向更后面的章的目录项前面
      final at = out.indexWhere((x) => x.spine > e.spine);
      out.insert(at < 0 ? out.length : at, e);
    }
    return out;
  }();

  static final _heading = RegExp(
    r'<h([1-3])\b[^>]*>([\s\S]*?)</h\1>',
    caseSensitive: false,
  );
  static final _tag = RegExp(r'<[^>]+>');

  /// XHTML 里第一个 h1–h3 的文字（去掉标签、实体、多余空白）；没有或太长时返回 null
  static String? _firstHeading(String source) {
    final body = source.length > 64 * 1024
        ? source.substring(0, 64 * 1024)
        : source;
    final m = _heading.firstMatch(body);
    if (m == null) return null;
    final text = m[2]!
        .replaceAll(_tag, ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'&#?\w+;'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty || text.length > maxTitleChars ? null : text;
  }

  /// 第 [spine] 章转换后的内容（缓存最近几章）。
  Future<ConvertedChapter> chapter(int spine) {
    final f = _chapters.remove(spine) ?? _convert(spine);
    _chapters[spine] = f;
    while (_chapters.length > _cacheSize) {
      _chapters.remove(_chapters.keys.first);
    }
    return f;
  }

  Future<ConvertedChapter> _convert(int spine) async {
    try {
      final item = book.spine[spine];
      final bytes = zip.read(item.path);
      if (bytes == null) throw FormatException('找不到 ${item.path}');
      final source = decodeXhtml(bytes);
      final css = _stylesheets(source, item.path);
      final job = (source: source, path: item.path, mode: _mode, css: css);
      final ch = bytes.length > _isolateThreshold
          ? await Isolate.run(() => _convertJob(job))
          : _convertJob(job);
      _lengths[spine] = ch.length;
      return markTocHeads(
        _resolveImages(ch),
        book.toc.where((e) => e.spine == spine),
      );
    } catch (_) {
      // 某一章缺失或损坏：显示一句说明，不影响其他章节（也不让翻页卡在这里）
      final text = S.readerChapterBroken;
      _lengths[spine] = text.length;
      return ConvertedChapter(
        [
          TextBlock(
            offset: 0,
            text: text,
            style: const BlockStyle(align: TextAlign.center, indent: 0),
          ),
        ],
        {},
        text.length,
      );
    }
  }

  static final _link = RegExp(r'<link\b[^>]*>', caseSensitive: false);
  static final _href = RegExp(
    r'''href\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );

  /// 这一章 `<link rel="stylesheet">` 引用的样式表（读一次缓存）。
  List<String> _stylesheets(String source, String path) {
    final head = source.length > 8192 ? source.substring(0, 8192) : source;
    final out = <String>[];
    for (final m in _link.allMatches(head)) {
      final tag = m[0]!;
      if (!tag.toLowerCase().contains('stylesheet')) continue;
      final href = _href.firstMatch(tag)?[1];
      if (href == null) continue;
      final cssPath = resolveHref(path, href);
      final css = _css[cssPath] ??= () {
        final b = zip.read(cssPath);
        return b == null ? '' : utf8.decode(b, allowMalformed: true);
      }();
      if (css.isNotEmpty) out.add(css);
    }
    return out;
  }

  /// 填上图片尺寸；文字中间的大图（插图）拆出来独占一块。
  ConvertedChapter _resolveImages(ConvertedChapter ch) {
    final out = <ContentBlock>[];
    for (final b in ch.blocks) {
      switch (b) {
        case ImageBlock():
          out.add(
            ImageBlock(
              offset: b.offset,
              image: _sized(b.image),
              style: b.style,
            ),
          );
        case TextBlock() when b.runs.any((r) => r.image != null):
          out.addAll(_splitInline(b));
        default:
          out.add(b);
      }
    }
    return ConvertedChapter(out, ch.anchors, ch.length);
  }

  ImageRef _sized(ImageRef r) =>
      ImageRef(r.key, _imageSize(r.key) ?? const Size(1, 1));

  /// 图片尺寸：先只读文件开头 64 KB（JPEG 的尺寸信息可能在一大段 EXIF 后面），读不出来再读整个文件。
  /// 整张图读出来解压可能要几十毫秒，放在翻页时会卡一下。
  Size? _imageSize(String key) => _imageSizes.putIfAbsent(key, () {
    if (_disposed) return null;
    if (!key.startsWith('data:')) {
      final head = zip.readPrefix(key, 64 * 1024);
      if (head == null) return null;
      final size = imageSizeOf(head);
      if (size != null || head.length < 64 * 1024) return size;
    }
    final bytes = _readImage(key);
    return bytes == null ? null : imageSizeOf(bytes);
  });

  /// 行内图片：小图（生僻字、表情）留在文字里；大图拆成单独的图片块，前后文字各成一段。
  List<ContentBlock> _splitInline(TextBlock b) {
    final out = <ContentBlock>[];
    var segStart = 0;
    var runs = <StyledRun>[];
    void emitText(int end) {
      if (end > segStart) {
        out.add(
          TextBlock(
            offset: b.offset + segStart,
            text: b.text.substring(segStart, end),
            style: segStart == 0
                ? b.style
                : BlockStyle(
                    role: b.style.role,
                    align: b.style.align,
                    indent: 0,
                    left: b.style.left,
                  ),
            runs: [
              for (final r in runs)
                StyledRun(
                  r.start - segStart,
                  r.end - segStart,
                  r.style,
                  image: r.image,
                  note: r.note,
                ),
            ],
          ),
        );
      }
      runs = [];
    }

    for (final r in b.runs) {
      final img = r.image;
      if (img == null) {
        runs.add(r);
        continue;
      }
      final size = _imageSize(img.key);
      final big = size != null && (size.height > 48 || size.width > 96);
      if (!big) {
        runs.add(
          StyledRun(
            r.start,
            r.end,
            r.style,
            image: ImageRef(img.key, size ?? Size.zero),
          ),
        );
        continue;
      }
      emitText(r.start);
      out.add(
        ImageBlock(offset: b.offset + r.start, image: ImageRef(img.key, size)),
      );
      segStart = r.end;
    }
    emitText(b.text.length);
    return out;
  }

  Uint8List? _readImage(String key) {
    if (_disposed) return null;
    if (key.startsWith('data:')) {
      final comma = key.indexOf(',');
      if (comma < 0 || !key.substring(0, comma).contains('base64')) return null;
      try {
        return base64.decode(
          key.substring(comma + 1).replaceAll(RegExp(r'\s'), ''),
        );
      } on FormatException {
        return null;
      }
    }
    return zip.read(key);
  }

  /// 各部分的起点（字符偏移量）：按字数平均切，落在段落开头。
  static List<int> _partStarts(ConvertedChapter ch, int parts) {
    if (parts <= 1) return const [0];
    final starts = <int>[0];
    for (var k = 1; k < parts; k++) {
      final target = ch.length * k ~/ parts;
      final b = ch.blocks.where((b) => b.offset >= target).firstOrNull;
      starts.add(max(starts.last, b?.offset ?? ch.length));
    }
    return starts;
  }

  /// 第 [spine] 章字符偏移量 [offset] 所在的 section。
  Future<int> sectionAt(int spine, int offset) async {
    final first = firstSectionOf(spine);
    final parts = _sections[first].parts;
    if (parts == 1) return first;
    final starts = _partStarts(await chapter(spine), parts);
    var k = 0;
    while (k + 1 < parts && starts[k + 1] <= offset) {
      k++;
    }
    return first + k;
  }

  /// 全书进度 0–1：按各章文件大小累加，章内按字数比例。
  double percentOf(int section, int offset) {
    final s = _sections[section].spine;
    final len = _lengths[s];
    final within = len == null || len == 0
        ? 0.0
        : (offset / len).clamp(0.0, 1.0);
    return ((_spineStartBytes[s] + within * max(1, book.spine[s].size)) /
            _totalBytes)
        .clamp(0.0, 1.0);
  }

  /// 进度 [percent] 对应的章节和位置（拖动进度条）。
  Future<(int, ParaPosition)> locate(double percent) async {
    final target = percent.clamp(0.0, 1.0) * _totalBytes;
    var s = 0;
    while (s + 1 < book.spine.length && _spineStartBytes[s + 1] <= target) {
      s++;
    }
    final within = ((target - _spineStartBytes[s]) / max(1, book.spine[s].size))
        .clamp(0.0, 1.0);
    final ch = await chapter(s);
    final offset = (ch.length * within).floor();
    return (await sectionAt(s, offset), ParaPosition(offset));
  }

  /// 进度 [percent] 处的章节名（拖动进度条时显示）。
  String? titleAtPercent(double percent) {
    final target = percent.clamp(0.0, 1.0) * _totalBytes;
    var s = 0;
    while (s + 1 < book.spine.length && _spineStartBytes[s + 1] <= target) {
      s++;
    }
    return _spineTitle[s];
  }

  /// 注释在别的文件里时读出来的文档（书末注释：同一个文件常常要读很多次）
  final _noteDocs = <String, dom.Document>{};

  /// 注释的内容：转换时已经取出来的直接用，在别的文件里的现在去读；找不到时返回 null。
  String? footnoteText(FootnoteRef ref) {
    if (ref.text != null) return ref.text;
    final hash = ref.target.lastIndexOf('#');
    if (hash < 0) return null;
    final path = ref.target.substring(0, hash);
    var doc = _noteDocs.remove(path);
    if (doc == null) {
      final bytes = zip.read(path);
      if (bytes == null) return null;
      doc = parseXhtml(decodeXhtml(bytes));
    }
    _noteDocs[path] = doc;
    while (_noteDocs.length > 2) {
      _noteDocs.remove(_noteDocs.keys.first);
    }
    return footnoteTextIn(doc, ref.target.substring(hash + 1));
  }

  /// 目录项对应的章节和位置（有锚点时跳到锚点所在的段落）。
  Future<(int, ParaPosition?)> resolve(EpubTocEntry e) async {
    if (e.fragment == null) return (firstSectionOf(e.spine), null);
    final offset = (await chapter(e.spine)).anchors[e.fragment];
    if (offset == null) return (firstSectionOf(e.spine), null);
    return (await sectionAt(e.spine, offset), ParaPosition(offset));
  }

  void dispose() {
    _disposed = true;
    images.dispose();
    unawaited(zip.close());
  }
}

typedef _Job = ({
  String source,
  String path,
  EpubStyleMode mode,
  List<String> css,
});

/// 转换一章（顶层函数，可以放进后台 Isolate）。
ConvertedChapter _convertJob(_Job job) {
  var sheet = StyleSheet.empty;
  for (final c in job.css) {
    sheet = sheet.merge(StyleSheet.parse(c, orderBase: sheet.rules.length));
  }
  return convertXhtml(job.source, path: job.path, mode: job.mode, sheet: sheet);
}

final _charset = RegExp(
  r'''(?:encoding|charset)\s*=\s*["']?\s*(gb2312|gbk|gb18030|big5|utf-16)''',
  caseSensitive: false,
);

/// XHTML 按声明的编码解码：EPUB 规定用 UTF-8 或 UTF-16，但有些国内制作的书声明 GBK。
String decodeXhtml(Uint8List bytes) {
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return decodeBytes(TxtEncoding.utf16le, bytes, 2);
    }
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return decodeBytes(TxtEncoding.utf16be, bytes, 2);
    }
  }
  final head = String.fromCharCodes(bytes.take(1024));
  final m = _charset.firstMatch(head);
  final enc = switch (m?[1]?.toLowerCase()) {
    'gb2312' || 'gbk' || 'gb18030' => TxtEncoding.gb18030,
    'big5' => TxtEncoding.big5,
    _ => TxtEncoding.utf8,
  };
  return decodeBytes(enc, bytes);
}
