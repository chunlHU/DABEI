import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show TextAlign;

import '../../../app/strings.dart';
import 'content.dart';
import 'layout.dart';

/// 一页的引用：哪个章节的排版结果、第几页。
class PageRef {
  const PageRef(this.layout, this.index);

  final SectionLayout layout;
  final int index;

  LayoutPage get page => layout.pages[index];
  int get section => layout.content.index;
  int get pageCount => layout.pageCount;

  /// 用作图层的 key：同一页翻动时复用已经画好的图层
  String get key => '${identityHashCode(layout)}:$index';
}

/// 分页器：管理当前章和前后各一章的排版结果，翻页时直接切换。TXT 和 EPUB 共用。
///
/// 相邻章节在进入一章后就在后台读出并排版，翻到章节边界时已经排好，不会出现空白页。
class BookPager extends ChangeNotifier {
  BookPager({
    required this.session,
    required this._typography,
    required this._geometry,
    this.sliced = false,
  });

  final SectionSource session;
  ReaderTypography _typography;
  PageGeometry _geometry;

  /// 相邻章节分片排版、避开翻页动画（阅读页用；单元测试里没有调度器，用 false）
  final bool sliced;

  ReaderTypography get typography => _typography;
  PageGeometry get geometry => _geometry;

  /// 每次整体重排加 1：只有最后一次生效（连续点"字号 +"时前面的作废）
  int _rebuildToken = 0;

  final _layouts = <int, SectionLayout>{};
  final _loading = <int, Future<SectionLayout?>>{};

  /// 换下来的排版结果：界面在下一帧之前可能还在用，等再下一次换章时才释放
  var _retired = <SectionLayout>[];
  var _retiredEarlier = <SectionLayout>[];
  int _section = 0;
  int _page = 0;
  bool _disposed = false;

  /// 每次清空排版结果加 1：清空前开始、清空后才排完的结果直接丢掉（内容可能已经过时）
  int _generation = 0;

  /// 每次排版一个章节的耗时（开发统计用）
  final layoutMs = <int>[];

  /// 一次翻几页：两页并排时翻两页（[current] 是左边那页，[rightOf] 是右边那页）。
  /// 每章从左页开始（像纸书每章另起一页）；一章页数是单数时最后一页的右边空着。
  /// 按阅读位置打开（换了字号、窗口宽窄）时，那个位置所在的页放在左边：页首还是同一个字，
  /// 不会每重排一次往前挪一页
  int get _step => _geometry.spread ? 2 : 1;

  /// 一章最后一屏的第一页
  int _lastStart(SectionLayout l) {
    final last = l.pageCount - 1;
    return last - last % _step;
  }

  PageRef? get current {
    final l = _layouts[_section];
    return l == null ? null : PageRef(l, _page.clamp(0, l.pageCount - 1));
  }

  /// 上一屏的（左边）那页（可能在上一章）；还没排好或已经是第一页时为 null。
  PageRef? get previous {
    final l = _layouts[_section];
    if (l == null) return null;
    if (_page > 0) return PageRef(l, max(0, _page - _step));
    final p = _layouts[_section - 1];
    return p == null ? null : PageRef(p, _lastStart(p));
  }

  /// 下一屏的（左边）那页（可能在下一章）；还没排好或已经是最后一页时为 null。
  PageRef? get next {
    final l = _layouts[_section];
    if (l == null) return null;
    if (_page + _step < l.pageCount) return PageRef(l, _page + _step);
    final n = _layouts[_section + 1];
    return n == null ? null : PageRef(n, 0);
  }

  /// 两页并排时 [left] 右边的那一页；不并排、或这一章到头了（右边空着）时为 null
  PageRef? rightOf(PageRef left) {
    if (!_geometry.spread || left.index + 1 >= left.pageCount) return null;
    return PageRef(left.layout, left.index + 1);
  }

  /// 屏幕上看得见的几页（两页并排时是左右两页）
  List<PageRef> get visible {
    final cur = current;
    if (cur == null) return const [];
    return [cur, ?rightOf(cur)];
  }

  bool get atStart => _section == 0 && _page == 0;
  bool get atEnd {
    final l = _layouts[_section];
    return l != null &&
        _section >= session.sectionCount - 1 &&
        _page + _step >= l.pageCount;
  }

  int get section => _section;

  /// 已经排好版的几节（当前章和前后各一章）：目录估算页码时拿来量"一页多少字"
  Iterable<SectionLayout> get laidOut => _layouts.values;

  /// 当前页的页首位置（记住阅读进度用）。
  ParaPosition? get position {
    final ref = current;
    if (ref == null) return null;
    final page = ref.page;
    final para = ref.layout.paragraphs.where(
      (p) => !p.generated && p.offset == page.startOffset,
    );
    return ParaPosition(
      page.startOffset,
      page.startChar,
      para.isEmpty ? 0 : para.first.text.length,
    );
  }

  /// 当前页（两页并排时是这两页）读完时的位置：下一屏页首所在段落的位置；本章最后一屏时是本章末尾。
  /// 算进度用（把这一页的字也算进去），读到全书最后一页就是 100%。
  int? get pageEndOffset {
    final ref = current;
    if (ref == null) return null;
    final pages = ref.layout.pages;
    final i = ref.page.index;
    return i + _step < pages.length
        ? max(pages[i + _step].startOffset, ref.page.startOffset)
        : ref.layout.content.end;
  }

  /// 打开第 [section] 章，定位到 [pos] 所在的页（为 null 时到第一页）。
  ///
  /// [pos] 不在现有分页的页首时，以它为准重新分页（见 [layoutSection] 的 anchor），
  /// 保证打开后的页面和上次看到的一字不差。
  Future<void> open(int section, [ParaPosition? pos]) async {
    var l = _layouts[section];
    if (pos == null) {
      l ??= await _ensure(section);
    } else if (l == null || !l.startsPageAt(pos.offset, pos.char, pos.len)) {
      // 位置正好是自然分页的页首时，按位置分页的结果和自然分页完全一样，所以直接按位置排一次
      l = await _relayout(section, pos);
    }
    if (l == null || _disposed) return;
    _section = section;
    _page = pos == null ? 0 : l.pageOf(pos.offset, pos.char, pos.len);
    _evict();
    notifyListeners();
    unawaited(_preloadNeighbors());
  }

  /// 翻到下一页；下一页还没排好时返回 false。
  bool goNext() {
    final l = _layouts[_section];
    if (l == null) return false;
    if (_page + _step < l.pageCount) {
      _page += _step;
    } else if (_layouts.containsKey(_section + 1)) {
      _section++;
      _page = 0;
      _evict();
      unawaited(_preloadNeighbors());
    } else {
      if (_section + 1 < session.sectionCount) _ensure(_section + 1).ignore();
      return false;
    }
    notifyListeners();
    return true;
  }

  /// 翻到上一页；上一页还没排好时返回 false。
  bool goPrev() {
    final l = _layouts[_section];
    if (l == null) return false;
    if (_page > 0) {
      _page = max(0, _page - _step);
    } else if (_layouts.containsKey(_section - 1)) {
      _section--;
      _page = _lastStart(_layouts[_section]!);
      _evict();
      unawaited(_preloadNeighbors());
    } else {
      if (_section > 0) _ensure(_section - 1).ignore();
      return false;
    }
    notifyListeners();
    return true;
  }

  /// 屏幕尺寸变了（旋转、分屏）：重新排版，保持阅读位置。
  Future<void> setGeometry(PageGeometry g) => update(geometry: g);

  /// 排版设置变了（字号、行距、主题颜色……）：重新排版，页首还是同一个字。
  ///
  /// 先在后面把新的当前章排好，再一次性换上去——中间不会出现空白页（"切换无闪烁"）。
  ///
  /// [contentChanged]：内容本身变了（净化规则、EPUB 显示方式），即使排版参数没变也要重新读取、重排。
  Future<void> update({
    ReaderTypography? typography,
    PageGeometry? geometry,
    bool contentChanged = false,
  }) {
    final t = typography ?? _typography, g = geometry ?? _geometry;
    if (!contentChanged && t == _typography && g == _geometry) {
      return Future.value();
    }
    return _replaceAll(_section, position, t, g);
  }

  /// 临时首屏换成正式章节、换了 EPUB 显示方式等情况：内容变了，全部重排后打开。
  Future<void> reopen(int section, [ParaPosition? pos]) =>
      _replaceAll(section, pos, _typography, _geometry);

  Future<void> _replaceAll(
    int section,
    ParaPosition? pos,
    ReaderTypography t,
    PageGeometry g,
  ) async {
    final token = ++_rebuildToken;
    final content = await _read(section);
    if (_disposed || token != _rebuildToken) return;
    final sw = Stopwatch()..start();
    final l = content == null
        ? brokenSection(section, _lastError)
        : layoutSection(content, t, g, anchor: pos);
    layoutMs.add(sw.elapsedMilliseconds);
    // 一次性换上：排版参数、当前章；旧的排版结果（包括正在后台排的）全部作废
    _typography = t;
    _geometry = g;
    _clear();
    _layouts[section] = l;
    _section = section;
    _page = pos == null ? 0 : l.pageOf(pos.offset, pos.char, pos.len);
    _evict();
    notifyListeners();
    unawaited(_preloadNeighbors());
  }

  Future<SectionLayout?> _ensure(int i) {
    if (i < 0 || i >= session.sectionCount) return Future.value();
    final done = _layouts[i];
    if (done != null) return Future.value(done);
    final gen = _generation;
    return _loading[i] ??= () async {
      try {
        // 相邻章节：读文件、转换 EPUB、读图片尺寸也都等翻页动画结束再做
        if (sliced && i != _section) await waitForNoAnimation();
        if (_disposed || gen != _generation) return null;
        final content = await _read(i);
        if (_disposed || gen != _generation) return null;
        // 这一章读不出来：放一页说明，后面的章节照样能翻过去（不能卡在这里）
        if (content == null) return _store(i, brokenSection(i, _lastError));
        final SectionLayout l;
        if (sliced && i != _section) {
          // 相邻章节：分片排版，翻页动画进行时暂停
          final r = await layoutSectionSliced(
            content,
            _typography,
            _geometry,
            cancelled: () => _disposed || gen != _generation,
            cpuMs: layoutMs.add,
          );
          if (r == null) return null;
          l = r;
        } else {
          final sw = Stopwatch()..start();
          l = layoutSection(content, _typography, _geometry);
          layoutMs.add(sw.elapsedMilliseconds);
        }
        return _store(i, l);
      } finally {
        if (gen == _generation) _loading.remove(i)?.ignore();
      }
    }();
  }

  /// 排好的一章放进来；排版期间已经按阅读位置重新排过的用那个
  SectionLayout _store(int i, SectionLayout l) {
    final existing = _layouts[i];
    if (existing != null) {
      l.dispose();
      return existing;
    }
    _layouts[i] = l;
    if (i == _section + 1 || i == _section - 1) notifyListeners();
    return l;
  }

  Object _lastError = '';

  /// 正在等的读取超时计时（关掉阅读页时取消，不留着计时）
  final _timeouts = <Timer>{};

  /// 读一章；读不出来（出错、超时）返回 null，错误记在 [_lastError]
  Future<SectionContent?> _read(int i) async {
    final done = Completer<SectionContent?>();
    late final Timer timer;
    timer = Timer(sectionTimeout, () {
      _timeouts.remove(timer);
      if (done.isCompleted) return;
      _lastError = TimeoutException(null, sectionTimeout);
      debugPrint('第 $i 章读取超时');
      done.complete(null);
    });
    _timeouts.add(timer);
    unawaited(
      session
          .sectionContent(i)
          .then(
            (c) {
              if (!done.isCompleted) done.complete(c);
            },
            onError: (Object e) {
              if (done.isCompleted) return;
              debugPrint('第 $i 章读取失败：$e');
              _lastError = e;
              done.complete(null);
            },
          )
          .whenComplete(() {
            timer.cancel();
            _timeouts.remove(timer);
          }),
    );
    return done.future;
  }

  /// 读一章最多等多久（文件很大、手机很慢时也够用）
  static const sectionTimeout = Duration(seconds: 30);

  /// 读不出来的一章：一页说明（带上错误，方便反馈），翻页照常
  SectionLayout brokenSection(int i, Object error) {
    final text = S.readerSectionBroken('$error'.split('\n').first);
    return layoutSection(
      SectionContent(
        index: i,
        start: 0,
        end: text.length,
        endsChapter: false,
        blocks: [
          TextBlock(
            offset: 0,
            text: text,
            style: const BlockStyle(align: TextAlign.center, indent: 0),
          ),
        ],
      ),
      _typography,
      _geometry,
    );
  }

  /// 以 [anchor] 为页首重新排版第 [i] 章。
  Future<SectionLayout?> _relayout(int i, ParaPosition anchor) async {
    final gen = _generation;
    final content = await _read(i);
    if (_disposed || gen != _generation) return null;
    final sw = Stopwatch()..start();
    final l = content == null
        ? brokenSection(i, _lastError)
        : layoutSection(content, _typography, _geometry, anchor: anchor);
    layoutMs.add(sw.elapsedMilliseconds);
    final old = _layouts[i];
    if (old != null) _retired.add(old);
    _layouts[i] = l;
    return l;
  }

  /// 后台排好前后章（读不出来的章节也会放一页说明，不会一直排不好）。
  Future<void> _preloadNeighbors() async {
    for (final i in [_section + 1, _section - 1]) {
      try {
        await _ensure(i);
      } catch (_) {}
    }
  }

  /// 只保留当前章和前后各一章。
  void _evict() {
    final keep = {_section - 1, _section, _section + 1};
    for (final k in _layouts.keys.where((k) => !keep.contains(k)).toList()) {
      _retired.add(_layouts.remove(k)!);
    }
    // 上一次换下来的早已不在屏幕上，现在释放；这一次换下来的留到下一次
    for (final l in _retiredEarlier) {
      l.dispose();
    }
    _retiredEarlier = _retired;
    _retired = [];
  }

  void _clear() {
    _generation++;
    _retired.addAll(_layouts.values);
    _layouts.clear();
    _loading.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final t in _timeouts) {
      t.cancel();
    }
    _timeouts.clear();
    _clear();
    for (final l in [..._retired, ..._retiredEarlier]) {
      l.dispose();
    }
    _retired = [];
    _retiredEarlier = [];
    super.dispose();
  }
}
