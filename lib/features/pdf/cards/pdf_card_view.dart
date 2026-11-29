import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/strings.dart';
import '../../../app/theme.dart';
import '../../../app/toast.dart';
import '../../../data/database.dart';
import '../../notes/note_repository.dart';
import '../../settings/reader_settings.dart';
import 'card_feed.dart';
import 'page_segmenter.dart';

/// 卡片阅读：按阅读顺序一张张往下读。每张卡是原页面的截图，下面一个笔记框，笔记记在这张卡上。
/// 右上角小地图是这一页的全貌（框出现在读到的卡片），点它、或者长按卡片，浮出原页面并框出这张卡。
/// 切不好的页整页按原页显示；换栏、换页的地方有"接上"（默认不拼）。
class PdfCardView extends ConsumerStatefulWidget {
  const PdfCardView({
    super.key,
    required this.book,
    required this.controller,
    required this.startPage,
    required this.theme,
    required this.onPage,
    required this.onTap,
  });

  final Book book;
  final PdfCardsController controller;

  /// 从第几页开始（打开时、拖进度条跳转时）
  final int startPage;
  final ReaderTheme theme;

  /// 读到了第几页（存进度用）
  final ValueChanged<int> onPage;

  /// 点了卡片以外的地方、或者点了卡片：开关菜单
  final VoidCallback onTap;

  @override
  ConsumerState<PdfCardView> createState() => PdfCardViewState();
}

class PdfCardViewState extends ConsumerState<PdfCardView> {
  final _scroll = ScrollController();
  final _center = UniqueKey();

  /// 正在显示的卡片（判断"读到哪儿"、小地图框哪张）
  final _visible = <Object, (GlobalKey, int, Rect?)>{};
  (int, Rect?)? _current;
  Timer? _track;

  /// 小地图、原页用的整页小图（按页缓存几张）
  final _thumbs = <int, ui.Image>{};

  PdfCardsController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(PdfCardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 拖进度条跳到别的页：卡片流从那一页重新排，滚动位置回到开头
    if (oldWidget.startPage != widget.startPage) {
      _current = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    _scroll.dispose();
    _track?.cancel();
    for (final i in _thumbs.values) {
      i.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// 音量键、点击翻页：滚动大半屏
  void scrollBy(int dir) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    unawaited(
      _scroll.animateTo(
        (pos.pixels + dir * pos.viewportDimension * 0.8).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _onScroll() {
    if (_track?.isActive ?? false) return;
    _track = Timer(const Duration(milliseconds: 120), _locate);
  }

  /// 找出屏幕上方三成处的那张卡：就是"现在读到的"
  void _locate() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final probe = box.size.height * 0.3;
    (int, Rect?)? best;
    var bestD = double.infinity;
    for (final (key, page, rect) in _visible.values) {
      final rb = key.currentContext?.findRenderObject() as RenderBox?;
      if (rb == null || !rb.attached) continue;
      final top = rb.localToGlobal(Offset.zero, ancestor: box).dy;
      final bottom = top + rb.size.height;
      final d = probe < top
          ? top - probe
          : (probe > bottom ? probe - bottom : 0.0);
      if (d < bestD) {
        bestD = d;
        best = (page, rect);
      }
    }
    if (best != null && best != _current) {
      setState(() => _current = best);
      widget.onPage(best.$1);
    }
  }

  Future<ui.Image?> _thumb(int page) async {
    final hit = _thumbs[page];
    if (hit != null) return hit;
    try {
      final img = await _c.engine.renderPage(page, 240);
      if (!mounted) {
        img.dispose();
        return null;
      }
      if (_thumbs.length > 6) _thumbs.remove(_thumbs.keys.first)?.dispose();
      _thumbs[page] = img;
      return img;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _c.engine.pageCount;
    final start = widget.startPage.clamp(0, max(0, n - 1));
    final feed = buildFeed(
      from: 0,
      to: n,
      layouts: _c.layouts,
      votes: _c.votes,
      joins: _c.joins,
    );
    final before = [
      for (final f in feed)
        if (f.page < start) f,
    ];
    final after = [
      for (final f in feed)
        if (f.page >= start) f,
    ];
    if (_current == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
    }
    final pad = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onTap,
            child: CustomScrollView(
              controller: _scroll,
              center: _center,
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.only(top: pad.top + 12),
                  sliver: SliverList.builder(
                    itemCount: before.length,
                    itemBuilder: (context, i) =>
                        _item(before[before.length - 1 - i]),
                  ),
                ),
                SliverPadding(
                  key: _center,
                  padding: EdgeInsets.only(bottom: pad.bottom + 48),
                  sliver: SliverList.builder(
                    itemCount: after.length,
                    itemBuilder: (context, i) => _item(after[i]),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_current case (final page, _))
          Positioned(
            right: 10,
            top: pad.top + 10,
            child: _Minimap(
              key: ValueKey('map$page'),
              thumb: _thumb(page),
              pageSize: _c.engine.pageSizes[page],
              cards: _cardsOn(page),
              current: _current!.$2,
              onTap: () => unawaited(_showOriginal(page, _current!.$2)),
            ),
          ),
      ],
    );
  }

  /// 这一页显示着的卡片（小地图上画框）
  List<Rect> _cardsOn(int page) {
    final l = _c.layouts[page];
    if (l == null || l.raw != null) return const [];
    return [
      for (final c in l.cards)
        if (!_c.votes.hides(page, c))
          Rect.fromLTRB(c.left, c.top, c.right, c.bottom),
    ];
  }

  Widget _item(FeedItem f) {
    final p = context.palette;
    switch (f) {
      case FeedPageHeader():
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 6),
          child: Row(
            children: [
              Expanded(child: Divider(color: p.hairline, height: 1)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  S.pdfPageN(f.page + 1),
                  style: TextStyle(fontSize: 11, color: widget.theme.secondary),
                ),
              ),
              Expanded(child: Divider(color: p.hairline, height: 1)),
            ],
          ),
        );
      case FeedPending():
        // 快滑到这里了：开始切这一页，顺便切后面两页
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (var k = 0; k < 3; k++) {
            unawaited(_c.ensure(f.page + k));
          }
        });
        return SizedBox(
          height: 280,
          child: Center(
            child: Text(
              S.pdfAnalyzing,
              style: TextStyle(fontSize: 12, color: widget.theme.secondary),
            ),
          ),
        );
      case FeedRawPage():
        return _tracked(
          f,
          f.page,
          null,
          _RawPage(
            engine: _c,
            page: f.page,
            onTap: widget.onTap,
            onOpen: () => unawaited(_showOriginal(f.page, null)),
          ),
        );
      case FeedCard():
        // 往后预切两页
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(_c.ensure(f.last.page + 1));
          unawaited(_c.ensure(f.last.page + 2));
        });
        final r = f.first.card;
        return _tracked(
          f,
          f.page,
          Rect.fromLTRB(r.left, r.top, r.right, r.bottom),
          _CardTile(
            book: widget.book,
            controller: _c,
            card: f,
            onTap: widget.onTap,
            onLongPress: (part) => unawaited(
              _showOriginal(
                part.page,
                Rect.fromLTRB(
                  part.card.left,
                  part.card.top,
                  part.card.right,
                  part.card.bottom,
                ),
              ),
            ),
          ),
        );
      case FeedJoin():
        return _JoinChip(join: f, onTap: () => unawaited(_c.toggleJoin(f.id)));
    }
  }

  /// 记下这一项在屏幕上的位置（找"读到哪儿"用）
  Widget _tracked(FeedItem f, int page, Rect? rect, Widget child) {
    final id = f is FeedCard ? cardId(f.first.page, f.first.index) : 'p$page';
    final entry = _visible[id];
    final key = entry?.$1 ?? GlobalKey();
    _visible[id] = (key, page, rect);
    if (_visible.length > 80) {
      _visible.removeWhere((k, v) => k != id && v.$1.currentContext == null);
    }
    return KeyedSubtree(key: key, child: child);
  }

  /// 浮出原页面，框出 [highlight]（这张卡在原页的位置）：一眼看出内容没被改动
  Future<void> _showOriginal(int page, Rect? highlight) async {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final width = (size.width * dpr).round().clamp(320, 2048);
    final accent = context.palette.accent;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: S.pdfModePages,
      barrierColor: const Color(0xCC000000),
      pageBuilder: (ctx, _, _) => Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: GestureDetector(
            onTap: () => Navigator.of(ctx).pop(),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    highlight == null
                        ? S.pdfPageN(page + 1)
                        : S.pdfOriginalHint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, color: Colors.white),
                  ),
                ),
                Expanded(
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Center(
                      child: _PageWithBox(
                        future: _c.engine.renderPage(page, width),
                        pageSize: _c.engine.pageSizes[page],
                        box: highlight,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 一张卡片（可能由几块拼成）、下面的笔记
class _CardTile extends ConsumerStatefulWidget {
  const _CardTile({
    required this.book,
    required this.controller,
    required this.card,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final PdfCardsController controller;
  final FeedCard card;
  final VoidCallback onTap;
  final ValueChanged<CardPart> onLongPress;

  @override
  ConsumerState<_CardTile> createState() => _CardTileState();
}

class _CardTileState extends ConsumerState<_CardTile> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 笔记落在这张卡上：页码相同、笔记框的中心在卡片里
  bool _onCard(NoteAnchor a) {
    final pdf = a.pdf;
    if (pdf == null) return false;
    for (final part in widget.card.parts) {
      final c = part.card;
      if (pdf.page == part.page &&
          Rect.fromLTRB(
            c.left,
            c.top,
            c.right,
            c.bottom,
          ).contains(pdf.rect.center)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _save() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    final part = widget.card.first;
    final n = widget.controller.engine.pageCount;
    final c = part.card;
    final toast = Toaster.of(context);
    await ref
        .read(noteRepositoryProvider)
        .add(
          bookId: widget.book.id,
          kind: NoteKind.text,
          anchor: NoteAnchor.pdfCard(
            part.page,
            Rect.fromLTRB(c.left, c.top, c.right, c.bottom),
            chapter: S.pdfPageN(part.page + 1),
            percent: n <= 1 ? 1 : (part.page + 1) / n,
          ),
          quote: S.pdfCardQuote(part.page + 1),
          body: body,
        );
    _text.clear();
    _focus.unfocus();
    unawaited(toast.show(S.pdfNoteSaved));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final notes = [
      for (final n
          in ref.watch(bookNotesProvider(widget.book.id)).value ??
              const <Note>[])
        if (n.anchor case final a? when _onCard(a)) n,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1A000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  children: [
                    for (final part in widget.card.parts)
                      GestureDetector(
                        onTap: widget.onTap,
                        onLongPress: () => widget.onLongPress(part),
                        child: _CardImage(
                          controller: widget.controller,
                          part: part,
                          width: box.maxWidth,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          for (final n in notes)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3, right: 6),
                    child: Icon(
                      Icons.edit_note_rounded,
                      size: 15,
                      color: p.accent,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      n.body ?? '',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: p.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextField(
              controller: _text,
              focusNode: _focus,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => unawaited(_save()),
              style: TextStyle(fontSize: 13.5, color: p.ink),
              decoration: InputDecoration(
                isDense: true,
                hintText: S.pdfNoteHint,
                hintStyle: TextStyle(fontSize: 13, color: p.inkFaint),
                filled: true,
                fillColor: p.surface.withValues(alpha: 0.7),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: p.hairline,
                    width: hairlineWidth,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: p.hairline,
                    width: hairlineWidth,
                  ),
                ),
                suffixIcon: IconButton(
                  tooltip: S.pdfNoteHint,
                  icon: Icon(
                    Icons.arrow_upward_rounded,
                    size: 18,
                    color: p.accent,
                  ),
                  onPressed: () => unawaited(_save()),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 卡片的图片：放到卡片宽度；字太小（一行不到 [minLine] 逻辑像素）时按能看清的大小显示，左右拖着看
class _CardImage extends StatefulWidget {
  const _CardImage({
    required this.controller,
    required this.part,
    required this.width,
  });

  final PdfCardsController controller;
  final CardPart part;
  final double width;

  /// 一行字的墨迹（不含行距）至少多高（逻辑像素）才看得清：大约相当于 10–11 号字
  static const minLine = 7.0;

  /// 最多放大到卡片宽度的几倍（再大就左右拖得太累了）
  static const maxWiden = 2.0;

  @override
  State<_CardImage> createState() => _CardImageState();
}

class _CardImageState extends State<_CardImage> {
  ui.Image? _image;
  int _px = 0;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  void _load(int px) {
    if (px == _px) return;
    _px = px;
    final c = widget.part.card;
    unawaited(
      widget.controller.store
          .image(
            widget.controller.engine,
            widget.part.page,
            Rect.fromLTRB(c.left, c.top, c.right, c.bottom),
            px,
          )
          .then((img) {
            if (!mounted || img == null || px != _px) {
              img?.dispose();
              return;
            }
            setState(() {
              _image?.dispose();
              _image = img;
            });
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.part.card;
    final page = widget.controller.engine.pageSizes[widget.part.page];
    final wPt = max(1.0, c.width * page.width);
    final hPt = max(1.0, c.height * page.height);
    // 很窄的一块（居中的页眉、一行短标题）不放到整个卡片宽：最多放大到"一栏铺满屏幕"的程度，免得字大得发虚
    final maxScale = widget.width / (page.width * 0.42);
    var display = min(widget.width, wPt * maxScale);
    // 卡片宽度下一行字多高：太小就放大，左右拖着看
    final line = c.lineHeight * page.height * display / wPt;
    // 只放大正文段落：标题块、页眉页脚、图不放大（图本来就该整个看见）
    if (c.kind == CardKind.text &&
        c.margin == null &&
        c.lines > 3 &&
        line > 0 &&
        line < _CardImage.minLine) {
      display = min(
        widget.width * _CardImage.maxWiden,
        widget.width * _CardImage.minLine / line,
      );
    }
    final height = display * hPt / wPt;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    _load(((display * dpr / 64).ceil() * 64).clamp(64, 2048));
    final img = _image;
    final picture = SizedBox(
      width: display,
      height: height,
      child: img == null
          ? const ColoredBox(color: Colors.white)
          : RawImage(
              image: img,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
            ),
    );
    if (display <= widget.width + 0.5) {
      return Align(alignment: Alignment.centerLeft, child: picture);
    }
    return SizedBox(
      height: height,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: picture,
      ),
    );
  }
}

/// 换栏、换页处的"接上 / 拆开"
class _JoinChip extends StatelessWidget {
  const _JoinChip({required this.join, required this.onTap});

  final FeedJoin join;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final strong = join.suggested && !join.joined;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: TextButton.icon(
          onPressed: onTap,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            foregroundColor: strong ? p.accent : p.inkFaint,
            backgroundColor: strong ? p.accentWash : null,
            shape: const StadiumBorder(),
          ),
          icon: Icon(
            join.joined ? Icons.call_split_rounded : Icons.link_rounded,
            size: 16,
          ),
          label: Text(
            join.joined
                ? S.pdfUnjoin
                : (join.suggested ? S.pdfJoinSuggest : S.pdfJoin),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ),
    );
  }
}

/// 按原页显示的一页（切不好的页、低分辨率扫描件）：顶上一行提示，点一下浮出原页可以放大
class _RawPage extends StatefulWidget {
  const _RawPage({
    required this.engine,
    required this.page,
    required this.onTap,
    required this.onOpen,
  });

  final PdfCardsController engine;
  final int page;
  final VoidCallback onTap;
  final VoidCallback onOpen;

  @override
  State<_RawPage> createState() => _RawPageState();
}

class _RawPageState extends State<_RawPage> {
  Future<ui.Image>? _img;
  int _px = 0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final size = widget.engine.engine.pageSizes[widget.page];
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth - 24;
        final px =
            ((w * MediaQuery.devicePixelRatioOf(context) / 64).ceil() * 64)
                .clamp(64, 2048);
        if (px != _px) {
          _px = px;
          _img = widget.engine.engine.renderPage(widget.page, px);
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: p.inkFaint,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      S.pdfRawHint,
                      style: TextStyle(fontSize: 12, color: p.inkSoft),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: widget.onOpen,
                child: _PageWithBox(future: _img!, pageSize: size, width: w),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 整页图片，上面框出 [box]（0–1 的比例坐标）
class _PageWithBox extends StatelessWidget {
  const _PageWithBox({
    required this.future,
    required this.pageSize,
    this.box,
    this.color = const Color(0xFF7E9479),
    this.width,
  });

  final Future<ui.Image> future;
  final ui.Size pageSize;
  final Rect? box;
  final Color color;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final aspect = pageSize.width <= 0 || pageSize.height <= 0
        ? 0.7
        : pageSize.width / pageSize.height;
    return LayoutBuilder(
      builder: (context, c) {
        var w = width ?? c.maxWidth;
        var h = w / aspect;
        if (c.maxHeight.isFinite && h > c.maxHeight) {
          h = c.maxHeight;
          w = h * aspect;
        }
        return SizedBox(
          width: w,
          height: h,
          child: FutureBuilder<ui.Image>(
            future: future,
            builder: (context, snap) => CustomPaint(
              foregroundPainter: box == null ? null : _BoxPainter(box!, color),
              child: snap.data == null
                  ? const ColoredBox(color: Colors.white)
                  : RawImage(image: snap.data, fit: BoxFit.fill),
            ),
          ),
        );
      },
    );
  }
}

class _BoxPainter extends CustomPainter {
  const _BoxPainter(this.box, this.color, {this.others = const []});

  final Rect? box;
  final Color color;
  final List<Rect> others;

  Rect _scaled(Rect r, Size s) => Rect.fromLTRB(
    r.left * s.width,
    r.top * s.height,
    r.right * s.width,
    r.bottom * s.height,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = color.withValues(alpha: 0.45);
    for (final r in others) {
      canvas.drawRect(_scaled(r, size), thin);
    }
    final b = box;
    if (b == null) return;
    final r = _scaled(b, size).inflate(2);
    canvas
      ..drawRect(r, Paint()..color = color.withValues(alpha: 0.16))
      ..drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color,
      );
  }

  @override
  bool shouldRepaint(_BoxPainter old) =>
      old.box != box ||
      old.color != color ||
      old.others.length != others.length;
}

/// 右上角的小地图：这一页的缩略图，框出这页的各张卡片和现在读到的那张
class _Minimap extends StatelessWidget {
  const _Minimap({
    super.key,
    required this.thumb,
    required this.pageSize,
    required this.cards,
    required this.current,
    required this.onTap,
  });

  final Future<ui.Image?> thumb;
  final ui.Size pageSize;
  final List<Rect> cards;
  final Rect? current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const w = 58.0;
    final h = pageSize.width <= 0
        ? w / 0.7
        : w * pageSize.height / pageSize.width;
    return Semantics(
      button: true,
      label: S.pdfMinimap,
      child: GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: 0.9,
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: p.hairline),
              boxShadow: const [
                BoxShadow(color: Color(0x26000000), blurRadius: 6),
              ],
            ),
            child: FutureBuilder<ui.Image?>(
              future: thumb,
              builder: (context, snap) => CustomPaint(
                foregroundPainter: _BoxPainter(
                  current,
                  p.accent,
                  others: cards,
                ),
                child: snap.data == null
                    ? const SizedBox.expand()
                    : RawImage(image: snap.data, fit: BoxFit.fill),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
