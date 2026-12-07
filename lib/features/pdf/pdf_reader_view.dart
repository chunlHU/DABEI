import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/feature_flags.dart';
import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../platform/pdf_channel.dart';
import '../reader/reader_chrome.dart';
import '../reader/reader_route.dart';
import '../reader/reader_system.dart';
import '../settings/reader_settings.dart';
import '../stats/reading_stats.dart';
import 'cards/card_feed.dart';
import 'cards/card_store.dart';
import 'cards/pdf_card_view.dart';
import 'engine/pdf_engine.dart';

/// PDF 阅读：两种方式，菜单里切换，每本书记住自己的选择。
/// - 原页：一页一页显示 PDF 原样的页面，左右滑或点两边翻页，双指 / 双击放大
/// - 卡片：按阅读顺序把页面切成一张张卡片往下读，卡片下面记笔记（见 cards/pdf_card_view.dart）
/// 点中间呼出菜单（返回、方式、页码进度条）。记住读到第几页、计入阅读时长。
class PdfReaderView extends ConsumerStatefulWidget {
  const PdfReaderView({super.key, required this.book});

  final Book book;

  @override
  ConsumerState<PdfReaderView> createState() => _PdfReaderViewState();
}

class _PdfReaderViewState extends ConsumerState<PdfReaderView>
    with WidgetsBindingObserver {
  PdfDocument? _doc;
  String? _error;
  PageController? _pages;
  int _page = 0;
  bool _menu = false;
  bool _zoomed = false;

  /// 页面换了：别的页回到不放大
  int _resetToken = 0;
  double? _drag;
  final _system = ReaderSystemUi();
  ReadingTimer? _timer;
  Timer? _saveTimer;
  late final _images = _PageImages();
  final _pageKeys = <int, GlobalKey<_PdfPageState>>{};

  /// 中间点了一下：等一会儿看是不是双击（双击放大），不是再开关菜单
  Timer? _tapWait;
  Offset? _tapAt;

  /// 关页面时还要保存页码：先拿好（dispose 里不能再用 ref）
  late final BookRepository _repo;

  /// 卡片阅读（打开着时）
  bool _cards = false;
  SystemPdfEngine? _engine;
  PdfCardsController? _cardsCtl;
  final _cardView = GlobalKey<PdfCardViewState>();

  /// 卡片流从第几页开始排（打开、拖进度条跳页时换）
  int _cardStart = 0;

  String get _modeKey => 'pdf.mode.${widget.book.id}';

  @override
  void initState() {
    super.initState();
    _repo = ref.read(bookRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  /// 阅读页滑进来以后才进沉浸式全屏（滑动当中切换会卡一下）
  bool _entered = false;
  bool _enterWatched = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_enterWatched) return;
    _enterWatched = true;
    afterReaderEntered(context, () {
      _entered = true;
      // 第一次 build 之前就走完了（不是滑进来的）时也只是多画一次
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    });
  }

  Future<void> _open() async {
    final file = widget.book.filePath;
    if (file == null) {
      setState(() => _error = S.pdfErrorBroken);
      return;
    }
    final path = ref.read(appPathsProvider).abs(file);
    try {
      final doc = await PdfChannel.open(path);
      if (!mounted) {
        unawaited(doc.close());
        return;
      }
      final saved = await _repo.loadPdfPage(widget.book.id);
      if (!mounted) {
        unawaited(doc.close());
        return;
      }
      _page = (saved ?? 0).clamp(0, max(0, doc.pageCount - 1));
      _images.doc = doc;
      _engine = SystemPdfEngine(doc, path);
      setState(() {
        _doc = doc;
        _pages = PageController(initialPage: _page);
      });
      // 上次用的是卡片阅读：接着用
      if (FeatureFlags.pdfCards &&
          await _repo.getSetting(_modeKey) == 'cards' &&
          mounted) {
        await _setCards(true, remember: false);
      }
      final stats = ref.read(readingStatsRepositoryProvider);
      final id = widget.book.id;
      _timer = ReadingTimer(
        (start, ms, listening, delta) => stats.add(
          id,
          startedAt: start,
          durationMs: ms,
          listening: listening,
          progressDelta: delta,
        ),
        percent: () => _percent,
      )..start();
    } on PdfOpenError catch (e) {
      if (!mounted) return;
      setState(
        () => _error = switch (e.problem) {
          PdfOpenProblem.password => S.pdfErrorPassword,
          PdfOpenProblem.unsupported => S.pdfErrorUnsupported,
          PdfOpenProblem.broken => S.pdfErrorBroken,
        },
      );
    }
  }

  double get _percent {
    final n = _doc?.pageCount ?? 0;
    return n <= 1 ? 1 : (_page + 1) / n;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _timer?.touch();
    } else if (state == AppLifecycleState.paused) {
      _timer?.stop();
      unawaited(_save());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tapWait?.cancel();
    _saveTimer?.cancel();
    unawaited(_save());
    _timer?.stop();
    _system.exit();
    _pages?.dispose();
    _cardsCtl?.dispose();
    _images.dispose();
    unawaited(_doc?.close());
    super.dispose();
  }

  Future<void> _save() async {
    final doc = _doc;
    if (doc == null) return;
    await _repo.savePdfPage(widget.book.id, _page, doc.pageCount);
  }

  void _onPage(int i) {
    setState(() {
      _page = i;
      _zoomed = false;
      _resetToken++;
    });
    _timer?.touch();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_save());
    });
  }

  /// 换阅读方式。卡片阅读先看是不是低分辨率的扫描件：是的话放大后会糊，提示后留在原页
  Future<void> _setCards(bool on, {bool remember = true}) async {
    final engine = _engine, repo = _repo;
    if (engine == null || on == _cards) return;
    if (on) {
      final scan = await engine.scanInfo();
      if (!mounted) return;
      if (scan.lowRes) {
        unawaited(
          showToast(
            context,
            S.pdfLowRes(scan.dpi!.round()),
            duration: const Duration(seconds: 4),
          ),
        );
        return;
      }
      final ctl = _cardsCtl ??= PdfCardsController(
        engine: engine,
        store: PdfCardStore(
          paths: ref.read(appPathsProvider),
          repo: repo,
          bookId: widget.book.id,
          fileSize: widget.book.fileSize,
          pageCount: engine.pageCount,
        ),
      );
      unawaited(ctl.init(around: _page));
      setState(() {
        _cards = true;
        _cardStart = _page;
      });
    } else {
      final old = _pages;
      setState(() {
        _cards = false;
        _zoomed = false;
        _pages = PageController(initialPage: _page);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    }
    if (remember) unawaited(repo.setSetting(_modeKey, on ? 'cards' : 'pages'));
  }

  /// 卡片阅读读到了第几页
  void _onCardPage(int i) {
    if (i == _page) return;
    setState(() => _page = i);
    _timer?.touch();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_save());
    });
  }

  void _turn(int dir) {
    if (_cards) {
      _timer?.touch();
      _cardView.currentState?.scrollBy(dir);
      return;
    }
    final doc = _doc, pages = _pages;
    if (doc == null || pages == null) return;
    final next = _page + dir;
    if (next < 0 || next >= doc.pageCount) {
      _showEdge(dir);
      return;
    }
    unawaited(
      pages.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _showEdge(int dir) => unawaited(
    showToast(
      context,
      dir > 0 ? S.readerLastPage : S.readerFirstPage,
      duration: const Duration(seconds: 1),
    ),
  );

  void _toggleMenu() {
    setState(() => _menu = !_menu);
    _system.setMenuOpen(_menu);
  }

  /// 点屏幕：左边三分之一上一页、右边下一页（马上翻，不等）；
  /// 中间（或放大着的时候）点一下开关菜单，点两下放大 / 还原。
  void _onTap(TapUpDetails d, double width) {
    _timer?.touch();
    final at = d.localPosition;
    if (_menu) {
      _toggleMenu();
      return;
    }
    final x = at.dx;
    if (!_zoomed && x < width / 3) return _turn(-1);
    if (!_zoomed && x > width * 2 / 3) return _turn(1);
    final first = _tapAt;
    if (_tapWait?.isActive ?? false) {
      _tapWait!.cancel();
      _tapAt = null;
      if (first != null && (first - at).distance < 60) {
        _pageKeys[_page]?.currentState?.toggleZoom(at);
        return;
      }
    }
    _tapAt = at;
    _tapWait = Timer(const Duration(milliseconds: 260), () {
      _tapAt = null;
      if (mounted) _toggleMenu();
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(bookSettingsProvider(widget.book.id)).value ??
        const ReaderSettings();
    if (_entered) _system.apply(settings, onVolumeKey: _turn);
    final brightness = Theme.of(context).brightness;
    final theme = settings.effectiveTheme(brightness);
    final doc = _doc, pages = _pages;
    final p = context.palette;
    Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.text),
          ),
        ),
      );
    } else if (doc == null || pages == null) {
      body = const SizedBox.expand();
    } else if (_cards && _cardsCtl != null) {
      body = PdfCardView(
        key: _cardView,
        book: widget.book,
        controller: _cardsCtl!,
        startPage: _cardStart,
        theme: theme,
        onPage: _onCardPage,
        onTap: () {
          _timer?.touch();
          _toggleMenu();
        },
      );
    } else {
      body = LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onTap(d, box.maxWidth),
          child: PageView.builder(
            controller: pages,
            physics: _zoomed
                ? const NeverScrollableScrollPhysics()
                : const PageScrollPhysics(),
            onPageChanged: _onPage,
            itemCount: doc.pageCount,
            itemBuilder: (context, i) => _PdfPage(
              key: _pageKeys.putIfAbsent(i, GlobalKey<_PdfPageState>.new),
              index: i,
              pageSize: doc.pageSizes[i],
              images: _images,
              resetToken: _resetToken,
              onZoom: (z) {
                if (i == _page && z != _zoomed) setState(() => _zoomed = z);
              },
            ),
          ),
        ),
      );
    }
    final pad = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyleFor(theme),
      child: Scaffold(
        backgroundColor: theme.background,
        body: Stack(
          children: [
            Positioned.fill(child: body),
            // 页码（不呼出菜单时也有，淡淡的）
            if (doc != null && !_menu)
              Positioned(
                right: 16,
                bottom: 6 + pad.bottom,
                child: IgnorePointer(
                  child: Text(
                    '${_page + 1} / ${doc.pageCount}',
                    style: TextStyle(fontSize: 11, color: theme.secondary),
                  ),
                ),
              ),
            if (_menu || _error != null)
              Positioned(
                left: 8,
                top: 8 + pad.top,
                child: ReaderBackButton(dark: theme.dark),
              ),
            if (_menu && doc != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Material(
                  color: p.surface,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(18),
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 10 + pad.bottom),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (FeatureFlags.pdfCards)
                          SheetRow(
                            label: S.pdfModeLabel,
                            child: Row(
                              children: [
                                for (final (on, name) in [
                                  (false, S.pdfModePages),
                                  (true, S.pdfModeCards),
                                ])
                                  SheetPill(
                                    selected: _cards == on,
                                    onTap: () => unawaited(_setCards(on)),
                                    child: Text(name),
                                  ),
                              ],
                            ),
                          ),
                        Text(
                          S.pdfPageOf(
                            (_drag ?? _page.toDouble()).round() + 1,
                            doc.pageCount,
                          ),
                          style: TextStyle(fontSize: 13, color: p.inkSoft),
                        ),
                        if (doc.pageCount > 1)
                          Slider(
                            value: (_drag ?? _page.toDouble()).clamp(
                              0,
                              doc.pageCount - 1.0,
                            ),
                            max: doc.pageCount - 1.0,
                            onChanged: (v) => setState(() => _drag = v),
                            onChangeEnd: (v) {
                              setState(() => _drag = null);
                              if (_cards) {
                                // 卡片流从这一页重新排
                                setState(() {
                                  _cardStart = v.round();
                                  _page = _cardStart;
                                });
                                unawaited(_cardsCtl?.ensure(_cardStart));
                                unawaited(_save());
                              } else {
                                pages?.jumpToPage(v.round());
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 渲染好的页面图片：按（页、宽度）缓存最近几张；同一张同时只渲染一次。
class _PageImages {
  PdfDocument? doc;
  // Map 字面量按放进去的先后排序：最前面的是最久没用的
  final _cache = <(int, int), ui.Image>{};
  final _pending = <(int, int), Future<ui.Image?>>{};
  bool _disposed = false;

  static const _keep = 8;

  /// 拿到一张图片（调用方用完要 dispose 自己这一份）
  Future<ui.Image?> get(int page, int width) async {
    final key = (page, width);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit.clone();
    }
    final img = await (_pending[key] ??= _render(page, width));
    if (img == null || _disposed) return null;
    return img.clone();
  }

  Future<ui.Image?> _render(int page, int width) async {
    final key = (page, width);
    try {
      final d = doc;
      if (d == null) return null;
      final img = await d.render(page, width);
      if (_disposed) {
        img.dispose();
        return null;
      }
      _cache[key] = img;
      while (_cache.length > _keep) {
        final first = _cache.keys.first;
        _cache.remove(first)?.dispose();
      }
      return img;
    } catch (_) {
      return null;
    } finally {
      _pending.remove(key)?.ignore();
    }
  }

  void dispose() {
    _disposed = true;
    for (final i in _cache.values) {
      i.dispose();
    }
    _cache.clear();
  }
}

/// 一页：按屏幕宽度（像素）渲染，放大后再按放大倍数渲染一张更清楚的。
class _PdfPage extends StatefulWidget {
  const _PdfPage({
    super.key,
    required this.index,
    required this.pageSize,
    required this.images,
    required this.resetToken,
    required this.onZoom,
  });

  final int index;
  final ui.Size pageSize;
  final _PageImages images;
  final int resetToken;
  final ValueChanged<bool> onZoom;

  @override
  State<_PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<_PdfPage> {
  final _zoom = TransformationController();
  ui.Image? _image;
  int _width = 0;
  int _wanted = 0;

  @override
  void didUpdateWidget(_PdfPage old) {
    super.didUpdateWidget(old);
    if (old.resetToken != widget.resetToken &&
        _zoom.value != Matrix4.identity()) {
      _zoom.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _zoom.dispose();
    _image?.dispose();
    super.dispose();
  }

  /// 要多宽的图片：按 64 像素取整（缓存更容易命中），最宽 4096
  void _want(int px) {
    final w = ((px + 63) ~/ 64 * 64).clamp(64, 4096);
    if (w <= _width || w == _wanted) return;
    _wanted = w;
    unawaited(
      widget.images.get(widget.index, w).then((img) {
        if (img == null) return;
        if (!mounted || w < _width) {
          img.dispose();
          return;
        }
        setState(() {
          _image?.dispose();
          _image = img;
          _width = w;
        });
      }),
    );
  }

  double get _scale => _zoom.value.getMaxScaleOnAxis();

  void _zoomChanged() {
    final s = _scale;
    widget.onZoom(s > 1.01);
    _ensureSharp();
  }

  double _baseWidth = 0;

  /// 双击：放大到 2.5 倍（以点的地方为中心）；已经放大就还原
  void toggleZoom(Offset at) {
    if (_scale > 1.01) {
      _zoom.value = Matrix4.identity();
    } else {
      const s = 2.5;
      _zoom.value = Matrix4.identity()
        ..translateByDouble(-at.dx * (s - 1), -at.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
    setState(() {});
    _zoomChanged();
  }

  void _ensureSharp() {
    if (_baseWidth <= 0) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    _want((_baseWidth * dpr * min(_scale, 3)).round());
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        // 整页放进屏幕（上下或左右留边）
        final ps = widget.pageSize;
        final aspect = ps.width <= 0 || ps.height <= 0
            ? 0.7
            : ps.width / ps.height;
        var w = box.maxWidth, h = w / aspect;
        if (h > box.maxHeight) {
          h = box.maxHeight;
          w = h * aspect;
        }
        _baseWidth = w;
        _want((w * dpr).round());
        final img = _image;
        final page = SizedBox(
          width: w,
          height: h,
          child: img == null
              ? const ColoredBox(color: Colors.white)
              : RawImage(
                  image: img,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
        );
        return InteractiveViewer(
          transformationController: _zoom,
          minScale: 1,
          maxScale: 4,
          panEnabled: _scale > 1.01,
          onInteractionEnd: (_) => _zoomChanged(),
          child: SizedBox(
            width: box.maxWidth,
            height: box.maxHeight,
            child: Center(child: page),
          ),
        );
      },
    );
  }
}
