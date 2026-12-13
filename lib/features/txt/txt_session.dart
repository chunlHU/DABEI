import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../reader/render/chapter_end_rule.dart';
import '../reader/render/content.dart';
import 'chapter_indexer.dart';
import 'chapter_rules.dart';
import 'codec/txt_encoding.dart';
import 'txt_index_store.dart';
import 'txt_paragraphs.dart';
import 'txt_reader.dart';

enum IndexStage { building, ready, failed }

/// 目录状态（目录面板显示"目录生成中"用）。
class IndexStatus {
  const IndexStatus.building([this.progress = 0, this.found = 0])
    : stage = IndexStage.building,
      count = 0,
      error = null;
  const IndexStatus.ready(this.count)
    : stage = IndexStage.ready,
      progress = 1,
      found = count,
      error = null;
  const IndexStatus.failed(this.error)
    : stage = IndexStage.failed,
      progress = 0,
      found = 0,
      count = 0;

  final IndexStage stage;
  final double progress;
  final int found;
  final int count;
  final String? error;

  bool get ready => stage == IndexStage.ready;
}

/// 一本打开中的 TXT。
///
/// - 已有目录：只查当前章节就能显示首屏
/// - 还没有目录：先把 [offset] 附近 64 KB 作为"临时章节"显示，同时后台生成目录，
///   完成后由阅读页调用 [leaveTemporary] 换成正式章节（位置是字节偏移量，不会变）
class TxtSession implements SectionSource {
  TxtSession._(
    this.bookId,
    this.src,
    this.store,
    this.labels,
    this.onRepeatedLines,
  );

  final String bookId;
  final TxtSource src;
  final TxtIndexStore store;
  final IndexLabels labels;

  /// 目录生成完时报告识别出的重复广告行（保存成自动净化规则）
  final void Function(List<String> lines)? onRepeatedLines;

  /// 同一本书各章共用（硬换行宽度检测一次即可）
  final tidy = ParagraphTidy();
  final status = ValueNotifier<IndexStatus>(const IndexStatus.building());

  TxtWindow? _temp;
  int _count = 0;
  List<TxtChapter>? _full;
  final _cache = <int, TxtChapter>{};
  final _content = <int, Future<SectionContent>>{};
  bool _disposed = false;

  static const _contentCacheSize = 8;
  // 超过这个大小的章节放到后台 Isolate 里读取整理，避免翻到下一章时卡住界面
  static const _isolateThreshold = 64 * 1024;

  static Future<TxtSession> open({
    required String bookId,
    required String path,
    required TxtIndexStore store,
    required IndexLabels labels,
    TxtEncoding? encoding,
    void Function(List<String> lines)? onRepeatedLines,
  }) async {
    final src = await TxtSource.open(path, encoding: encoding);
    final s = TxtSession._(bookId, src, store, labels, onRepeatedLines);
    if (await store.isValid(bookId, src)) {
      s._count = await store.count(bookId);
      if (s._count > 0) s.status.value = IndexStatus.ready(s._count);
    }
    return s;
  }

  /// 正在显示临时章节（目录还没生成好）。
  bool get temporary => _temp != null;

  /// 交给阅读页的章节数量。
  @override
  int get sectionCount => _temp != null ? 1 : _count;

  /// 准备首屏：返回要打开的章节序号。
  Future<int> prepare(int offset) async {
    if (status.value.ready) {
      return (await store.chapterAt(bookId, offset))?.$1 ?? 0;
    }
    _temp = await readTxtAround(src, offset, size: 64 * 1024);
    return 0;
  }

  /// 第 [i] 个章节的内容（整理好的段落）。翻到时才读，并在后台预读前后各一章。
  @override
  Future<SectionContent> sectionContent(int i) {
    final temp = _temp;
    if (temp != null) {
      final paras = tidy.tidy(temp.lines);
      return Future.value(
        SectionContent.txt(
          index: 0,
          start: temp.start,
          end: temp.end,
          paragraphs: _records(paras),
          endsChapter: false,
          // 临时首屏还没有目录：像章节标题的段落按标题显示
          titles: {
            for (var k = 0; k < paras.length; k++)
              if (matchTitle(paras[k].text) != null) k,
          },
        ),
      );
    }
    final f = _content.remove(i) ?? _load(i);
    _content[i] = f;
    while (_content.length > _contentCacheSize) {
      _content.remove(_content.keys.first);
    }
    _prefetch(i + 1);
    _prefetch(i - 1);
    return f;
  }

  void _prefetch(int i) {
    if (i < 0 || i >= _count || _content.containsKey(i)) return;
    // 稍等一下再预读，不和当前章节的排版抢 CPU
    Timer(const Duration(milliseconds: 300), () {
      if (_disposed || _temp != null || _content.containsKey(i)) return;
      // 预读失败不要紧（翻到时会重新读），不让错误冒出去
      _content[i] = _load(i)..ignore();
    });
  }

  Future<SectionContent> _load(int i) async {
    try {
      final c = await chapter(i);
      final job = _LoadJob(src, c, tidy.wrapWidth);
      final (paras, width) = c.end - c.start < _isolateThreshold
          ? await _readParagraphs(job)
          : await Isolate.run(() => _readParagraphs(job));
      if (width != null) tidy.wrapWidth = width;
      // 第一段就是标题行：按标题显示；原文没有标题行（兜底分出来的"第 N 节"）：补一个标题
      final firstIsTitle =
          !c.isBlock && paras.isNotEmpty && paras.first.text == c.title;
      final volume = !c.isBlock && c.level == 1;
      // 这一节后面还有同一章的内容（超长章节拆开的下一块、这一章里的小节）时，还不是章末
      final next = i + 1 < _count ? await chapter(i + 1) : null;
      final closes = next == null || (!next.isBlock && next.level <= 2);
      // 卷首页、正文开始之前的作者简介、文案、内容提要只有标题样式，不画章末
      final endsChapter =
          closes &&
          !volume &&
          await _inStory(i) &&
          wantsChapterEnd([
            for (final p in paras) TextBlock(offset: 0, text: p.text),
          ]);
      return SectionContent.txt(
        index: i,
        start: c.start,
        end: c.end,
        paragraphs: _records(paras),
        titles: firstIsTitle ? const {0} : const {},
        heading: !c.isBlock && !firstIsTitle && c.title != labels.preamble
            ? c.title
            : null,
        title: c.title,
        endsChapter: endsChapter,
        volume: volume,
      );
    } catch (e) {
      _content.remove(i)?.ignore();
      rethrow;
    }
  }

  /// 故事正文从第几节开始（第一卷 / 第一章 / 楔子 / 引子 / 序章）；前 [_storyScan] 节里都没有这样的标题时，
  /// 除了开头那一节（书名、简介）都算正文
  int? _storyStart;
  static const _storyScan = 60;

  Future<bool> _inStory(int i) async {
    final known = _storyStart;
    if (known != null) return i >= known;
    var start = -1;
    final n = _count < _storyScan ? _count : _storyScan;
    for (var j = 0; j < n; j++) {
      if (isStoryStartTitle((await chapter(j)).title)) {
        start = j;
        break;
      }
    }
    if (start < 0) {
      start = _count > 0 && (await chapter(0)).title == labels.preamble ? 1 : 0;
    }
    _storyStart = start;
    return i >= start;
  }

  Future<TxtChapter> chapter(int i) async {
    final full = _full;
    if (full != null) return full[i];
    final cached = _cache[i];
    if (cached != null) return cached;
    final c = await store.chapter(bookId, i);
    if (c == null) throw StateError('目录里没有第 $i 章');
    return _cache[i] = c;
  }

  /// 后台生成目录（已有目录时直接返回）。完成后写库，[status] 变为 ready。
  Future<void> buildIndex() async {
    if (status.value.ready) return;
    await for (final e in indexInBackground(src, labels)) {
      if (_disposed) {
        // 阅读页已关闭：目录照样存下来，下次打开就快了
        if (e is IndexDone) {
          await store.save(bookId, src, e.index);
          onRepeatedLines?.call(e.index.repeatedLines);
        }
        continue;
      }
      switch (e) {
        case IndexProgress():
          status.value = IndexStatus.building(
            e.scannedBytes / e.totalBytes,
            e.found,
          );
        case IndexDone():
          await store.save(bookId, src, e.index);
          onRepeatedLines?.call(e.index.repeatedLines);
          _full = e.index.chapters;
          _count = e.index.chapters.length;
          _storyStart = null;
          if (!_disposed) status.value = IndexStatus.ready(_count);
        case IndexFailed():
          status.value = IndexStatus.failed(e.error);
      }
    }
  }

  /// 临时章节换成正式章节。返回 [offset] 所在的章节序号。
  Future<int> leaveTemporary(int offset) async {
    _temp = null;
    _content.clear();
    return sectionAt(offset);
  }

  /// 完整目录（目录面板用；第一次调用时才从数据库读出来）。
  Future<List<TxtChapter>> toc() async => _full ??= await store.all(bookId);

  /// 已加载的完整目录（拖动进度条时实时显示章节名用）；还没加载时为 null。
  List<TxtChapter>? get loadedToc => _full;

  Future<int> sectionAt(int offset) async {
    final full = _full;
    if (full != null) return TxtIndex(full, fallback: false).chapterAt(offset);
    return (await store.chapterAt(bookId, offset))?.$1 ?? 0;
  }

  /// 全书进度 0–1。
  double percentOf(int offset) => src.length <= src.bomLength
      ? 0
      : ((offset - src.bomLength) / (src.length - src.bomLength)).clamp(0, 1);

  int offsetOfPercent(double p) =>
      src.bomLength + ((src.length - src.bomLength) * p.clamp(0, 1)).floor();

  void dispose() {
    _disposed = true;
    status.dispose();
  }
}

List<({int offset, String text})> _records(List<TxtParagraph> paras) => [
  for (final p in paras) (offset: p.offset, text: p.text),
];

class _LoadJob {
  const _LoadJob(this.src, this.chapter, this.wrapWidth);

  final TxtSource src;
  final TxtChapter chapter;
  final int? wrapWidth;
}

/// 读出一个章节并整理段落；返回段落和检测到的硬换行宽度。可以在后台 Isolate 里运行。
Future<(List<TxtParagraph>, int?)> _readParagraphs(_LoadJob job) async {
  final c = job.chapter;
  final w = await readTxtRange(job.src, c.start, c.end);
  final tidy = ParagraphTidy()..wrapWidth = job.wrapWidth;
  return (tidy.tidy(w.lines), tidy.wrapWidth);
}
