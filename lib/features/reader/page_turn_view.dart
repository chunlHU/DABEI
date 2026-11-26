import 'dart:async';
import 'dart:math';

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/reader_settings.dart';
import 'render/page_images.dart';
import 'render/page_painter.dart';
import 'render/pager.dart';

/// 翻页区域（TXT 和 EPUB 共用）。三种翻页方式：
///
/// - 平移：整页跟着手指左右移动
/// - 覆盖：往后翻时当前页向左滑走、露出下面的下一页；往前翻时上一页从左边盖过来
/// - 上下滚动：页面上下连成一条连续滚动，有惯性；页眉页脚固定
///
/// 前一页、当前页、后一页提前排好，各自放在 RepaintBoundary 里；拖动和动画只移动图层，不重画文字，
/// 所以跟手、能跟上屏幕刷新率。点击左侧 3 成上一页、右侧 3 成下一页、中间呼出菜单。
class PageTurnView extends StatefulWidget {
  const PageTurnView({
    super.key,
    required this.pager,
    required this.header,
    required this.footer,
    required this.onCenterTap,
    required this.onEdge,
    this.mode = PageTurnMode.slide,
    this.footerLeft = '',
    this.noteIcon = false,
    this.menuOpen = false,
    this.onDismissMenu,
    this.images,
    this.onLongPress,
    this.onTapContent,
    this.marks,
    this.highlights,
    this.decorations,
  });

  final BookPager pager;
  final PageTurnMode mode;

  /// 页眉、页脚文字
  final String Function(PageRef ref) header;
  final String Function(PageRef ref) footer;

  /// 页脚左边（时间和电量），所有页一样
  final String footerLeft;

  /// 页脚右边画随笔记小图标
  final bool noteIcon;
  final VoidCallback onCenterTap;

  /// 翻到了分页器的头 / 尾（[BookPager.atStart] / [BookPager.atEnd]）还要往外翻：
  /// 由阅读页决定提示"已经是第一页"，还是加载更多内容（TXT 临时首屏换成正式章节）。
  final void Function(int dir) onEdge;

  /// 菜单打开时：点击只收起菜单，不翻页、不拖动
  final bool menuOpen;
  final VoidCallback? onDismissMenu;
  final PageImages? images;

  /// 长按页面（弹出"从这里朗读 / 净化 / 复制"）：长按的是哪一页、页面坐标、屏幕坐标（菜单弹在这里）
  final void Function(PageRef ref, Offset pagePoint, Offset global)?
  onLongPress;

  /// 点击页面内容（"广"字标记等）：返回 true 表示已处理，不再翻页 / 呼出菜单
  final bool Function(PageRef ref, Offset pagePoint)? onTapContent;

  /// 每页要画的笔记标记（页面坐标）
  final List<Rect> Function(PageRef ref)? marks;

  /// 每页要高亮的地方（听书时正在读的一句，页面坐标）
  final List<Rect> Function(PageRef ref)? highlights;

  /// 选中的文字、划线、高亮
  final List<PageDecoration> Function(PageRef ref)? decorations;

  @override
  State<PageTurnView> createState() => PageTurnViewState();
}

class PageTurnViewState extends State<PageTurnView>
    with SingleTickerProviderStateMixin {
  /// 平移 / 覆盖：当前页的水平位移（像素）。上下滚动：动画的虚拟位置（每帧取差值来滚动）。
  late final AnimationController _anim = AnimationController.unbounded(
    vsync: this,
  );
  int _animToken = 0;
  double _animTarget = 0;
  bool _dragging = false;
  Size _size = const Size(1, 1);

  /// 上下滚动：当前页顶部滚出正文区域的距离（0 ≤ 值 < 页高）
  final _scroll = ValueNotifier<double>(0);
  double _lastAnim = 0;

  /// 点了翻页但相邻章节还在排版：排好后接着翻（不丢点击）
  int _pendingTurn = 0;
  DateTime? _pendingAt;

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 520,
    ratio: 1,
  );

  BookPager get _pager => widget.pager;
  bool get _scrollMode => widget.mode == PageTurnMode.scroll;
  double get _width => _size.width;

  /// 上下滚动时每页的高度（正文区域高度）
  double get _pageHeight => max(1, _pager.geometry.body.height);

  @override
  void initState() {
    super.initState();
    _anim.addListener(_onTick);
    _pager.addListener(_onPager);
  }

  @override
  void didUpdateWidget(PageTurnView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pager != widget.pager || oldWidget.mode != widget.mode) {
      oldWidget.pager.removeListener(_onPager);
      widget.pager.addListener(_onPager);
      _reset();
    }
  }

  void _reset() {
    _animToken++;
    _anim
      ..stop()
      ..value = 0;
    _lastAnim = 0;
    _scroll.value = 0;
    _pendingTurn = 0;
  }

  @override
  void dispose() {
    _pager.removeListener(_onPager);
    _anim.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onPager() {
    if (!mounted) return;
    setState(() {});
    _runPendingTurn();
  }

  // ---------------- 对外 ----------------

  /// 翻一页（[dir] = 1 下一页，-1 上一页），带动画。点击、音量键都走这里。
  void turn(int dir) {
    if (_scrollMode) {
      _scrollPage(dir);
      return;
    }
    _finishAnimation();
    if ((dir > 0 ? _pager.next : _pager.previous) == null) {
      _atEdge(dir);
      return;
    }
    _animateTo(dir > 0 ? -_width : _width, 0);
  }

  /// 记下这次翻页，等相邻页排好后（1 秒内）接着翻。
  void queueTurn(int dir) {
    _pendingTurn = dir;
    _pendingAt = DateTime.now();
  }

  // ---------------- 点击 ----------------

  void _onTap(TapUpDetails d) {
    if (widget.menuOpen) {
      widget.onDismissMenu?.call();
      return;
    }
    final tapContent = widget.onTapContent;
    if (tapContent != null && !_anim.isAnimating) {
      final hit = _pagePoint(d.localPosition);
      if (hit != null && tapContent(hit.$1, hit.$2)) return;
    }
    final x = d.localPosition.dx / _width;
    if (x < 0.3) {
      turn(-1);
    } else if (x > 0.7) {
      turn(1);
    } else {
      widget.onCenterTap();
    }
  }

  void _onLongPress(LongPressStartDetails d) {
    if (widget.menuOpen || _anim.isAnimating) return;
    final hit = _pagePoint(d.localPosition);
    if (hit != null) {
      widget.onLongPress?.call(hit.$1, hit.$2, d.globalPosition);
    }
  }

  /// 这一层坐标里的点（例如随笔记框选的框）落在哪一页、那一页的页面坐标；翻页动画中返回 null。
  (PageRef, Offset)? pagePointAt(Offset local) =>
      _anim.isAnimating || _dragging ? null : _pagePoint(local);

  /// 屏幕上的点落在哪一页、那一页的页面坐标。
  (PageRef, Offset)? _pagePoint(Offset local) {
    final cur = _pager.current;
    if (cur == null) return null;
    if (!_scrollMode) return (cur, local);
    // 上下滚动：按位置找到是哪一页，换算成那一页的页面坐标
    final body = _pager.geometry.body;
    final y = local.dy - body.top + _scroll.value;
    final h = _pageHeight;
    final (ref, top) = y >= h && _pager.next != null
        ? (_pager.next!, h)
        : (cur, 0.0);
    return (ref, Offset(local.dx, y - top + body.top));
  }

  /// 翻不过去：相邻章节还没排好就开始排、排好后接着翻；到了分页器的头尾交给阅读页处理。
  void _atEdge(int dir) {
    if (dir > 0 ? _pager.atEnd : _pager.atStart) {
      widget.onEdge(dir);
      return;
    }
    queueTurn(dir);
    dir > 0 ? _pager.goNext() : _pager.goPrev();
  }

  void _runPendingTurn() {
    final dir = _pendingTurn, at = _pendingAt;
    if (dir == 0 || at == null) return;
    if ((dir > 0 ? _pager.next : _pager.previous) == null) return;
    _pendingTurn = 0;
    if (_dragging || _anim.isAnimating) return;
    if (!_scrollMode && _anim.value != 0) return;
    if (DateTime.now().difference(at) > const Duration(seconds: 1)) return;
    turn(dir);
  }

  // ---------------- 平移 / 覆盖：左右拖动 ----------------

  void _onHDragStart(DragStartDetails _) {
    if (widget.menuOpen) return;
    _dragging = true;
    _pendingTurn = 0;
    _finishAnimation();
  }

  void _onHDragUpdate(DragUpdateDetails d) {
    if (widget.menuOpen) return;
    var v = _anim.value + d.delta.dx;
    // 没有上一页 / 下一页：拉起来有阻力
    if ((v > 0 && _pager.previous == null) || (v < 0 && _pager.next == null)) {
      v = _anim.value + d.delta.dx * 0.25;
    }
    _anim.value = v.clamp(-_width, _width);
  }

  void _onHDragEnd(DragEndDetails d) {
    _dragging = false;
    if (widget.menuOpen) return;
    final vx = d.velocity.pixelsPerSecond.dx;
    final x = _anim.value;
    var target = 0.0;
    if (x <= 0 && (x < -_width * 0.2 || vx < -400)) {
      if (_pager.next != null) {
        target = -_width;
      } else {
        _atEdge(1);
      }
    } else if (x >= 0 && (x > _width * 0.2 || vx > 400)) {
      if (_pager.previous != null) {
        target = _width;
      } else {
        _atEdge(-1);
      }
    }
    _animateTo(target, vx);
  }

  void _animateTo(double target, double velocity) {
    final token = ++_animToken;
    _animTarget = target;
    final sim = SpringSimulation(
      _spring,
      _anim.value,
      target,
      velocity,
      tolerance: const Tolerance(distance: 0.5, velocity: 20),
    );
    unawaited(
      _anim.animateWith(sim).then((_) {
        if (token == _animToken) _commit(target);
      }),
    );
  }

  /// 上一个动画还没结束又开始翻页：直接跳到终点。
  void _finishAnimation() {
    if (!_anim.isAnimating) return;
    _animToken++;
    _anim.stop();
    if (!_scrollMode) _commit(_animTarget);
  }

  void _commit(double target) {
    if (target != 0) {
      // 翻过去的那一页已经画好了（同一个图层挪到中间），这一帧里换页、归零位移
      target < 0 ? _pager.goNext() : _pager.goPrev();
    }
    _anim.value = 0;
  }

  // ---------------- 上下滚动 ----------------

  /// 滚动 [delta] 像素（正数往下读），跨过页边界时换页；前后页还没排好时停在边界上。
  void _scrollBy(double delta) {
    final h = _pageHeight;
    var off = _scroll.value + delta;
    while (off >= h) {
      if (_pager.next == null) {
        off = 0;
        _blocked(1);
        break;
      }
      _pager.goNext();
      off -= h;
    }
    if (off > 0 && _pager.next == null) {
      // 下面没有页了（或还在排版）：当前页顶到正文区域顶部为止
      off = 0;
      _blocked(1);
    }
    while (off < 0) {
      if (_pager.previous == null) {
        off = 0;
        _blocked(-1);
        break;
      }
      _pager.goPrev();
      off += h;
    }
    _scroll.value = off;
  }

  /// 滚到头了：停止惯性；相邻章节还在排版就去排，到书的头尾就提示。
  void _blocked(int dir) {
    if (_anim.isAnimating) {
      _animToken++;
      _anim.stop();
    }
    if (dir > 0 ? _pager.atEnd : _pager.atStart) {
      if (!_dragging) widget.onEdge(dir);
      return;
    }
    dir > 0 ? _pager.goNext() : _pager.goPrev();
  }

  void _onVDragStart(DragStartDetails _) {
    if (widget.menuOpen) return;
    _dragging = true;
    _pendingTurn = 0;
    _animToken++;
    _anim.stop();
  }

  void _onVDragUpdate(DragUpdateDetails d) {
    if (widget.menuOpen) return;
    _scrollBy(-d.delta.dy);
  }

  void _onVDragEnd(DragEndDetails d) {
    _dragging = false;
    if (widget.menuOpen) return;
    final v = -d.velocity.pixelsPerSecond.dy;
    if (v.abs() < 50) return;
    _runScrollSim(ClampingScrollSimulation(position: 0, velocity: v));
  }

  /// 点击 / 音量键：滚动一页（留一行重叠，接着读不丢行）
  void _scrollPage(int dir) {
    _animToken++;
    _anim.stop();
    final line = _pager.typography.fontSize * _pager.typography.lineHeight;
    final double distance = dir * max(1.0, _pageHeight - line);
    _runScrollSim(
      SpringSimulation(
        _spring,
        0,
        distance,
        0,
        tolerance: const Tolerance(distance: 0.5, velocity: 20),
      ),
    );
  }

  void _runScrollSim(Simulation sim) {
    ++_animToken;
    _lastAnim = 0;
    _anim.value = 0;
    unawaited(_anim.animateWith(sim));
  }

  // ---------------- 动画每一帧 ----------------

  void _onTick() {
    if (_scrollMode && _anim.isAnimating) {
      final v = _anim.value;
      final d = v - _lastAnim;
      _lastAnim = v;
      if (d != 0) _scrollBy(d);
    }
  }

  // ---------------- 界面 ----------------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        _size = Size(max(1, c.maxWidth), max(1, c.maxHeight));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _onTap,
          onLongPressStart: widget.onLongPress == null ? null : _onLongPress,
          onHorizontalDragStart: _scrollMode ? null : _onHDragStart,
          onHorizontalDragUpdate: _scrollMode ? null : _onHDragUpdate,
          onHorizontalDragEnd: _scrollMode ? null : _onHDragEnd,
          onVerticalDragStart: _scrollMode ? _onVDragStart : null,
          onVerticalDragUpdate: _scrollMode ? _onVDragUpdate : null,
          onVerticalDragEnd: _scrollMode ? _onVDragEnd : null,
          child: _scrollMode ? _scrollPages() : _flatPages(),
        );
      },
    );
  }

  Widget _slot(PageRef ref, {bool bodyOnly = false}) => _PageSlot(
    key: ValueKey('${ref.key}${bodyOnly ? 's' : ''}'),
    pageRef: ref,
    header: widget.header(ref),
    footer: widget.footer(ref),
    footerLeft: widget.footerLeft,
    noteIcon: widget.noteIcon,
    images: widget.images,
    bodyOnly: bodyOnly,
    marks: widget.marks?.call(ref) ?? const [],
    highlights: widget.highlights?.call(ref) ?? const [],
    decorations: widget.decorations?.call(ref) ?? const [],
  );

  /// 平移 / 覆盖：三个页面槽位。图层按页面区分（key），翻页后挪位置、不重画。
  Widget _flatPages() {
    final p = _pager;
    final cur = p.current;
    if (cur == null) return const SizedBox.expand();
    final prev = p.previous, next = p.next;
    final cover = widget.mode == PageTurnMode.cover;
    final slots = <(PageRef, int)>[
      if (prev != null) (prev, -1),
      (cur, 0),
      if (next != null) (next, 1),
    ];
    final children = {for (final (ref, k) in slots) k: (ref.key, _slot(ref))};
    final w = _width;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final dx = _anim.value;
          // 每个槽位的位置和叠放顺序（列表里越靠后越在上面）
          final placed = <(int, double)>[];
          if (!cover) {
            for (final k in children.keys) {
              placed.add((k, dx + k * w));
            }
          } else if (dx <= 0) {
            // 往后翻：下一页垫在下面不动，当前页向左滑走；上一页放在屏幕外
            if (children.containsKey(-1)) placed.add((-1, -w - 1));
            if (children.containsKey(1)) placed.add((1, 0));
            placed.add((0, dx));
          } else {
            // 往前翻：当前页不动，上一页从左边盖过来
            if (children.containsKey(1)) placed.add((1, w + 1));
            placed.add((0, 0));
            if (children.containsKey(-1)) placed.add((-1, dx - w));
          }
          final moving = cover ? (dx < 0 ? 0 : (dx > 0 ? -1 : null)) : null;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              for (final (k, x) in placed)
                Transform.translate(
                  key: ValueKey(children[k]!.$1),
                  offset: Offset(x, 0),
                  // 每页都包着阴影组件、只切换显示：结构不变，页面图层不会重建
                  child: _EdgeShadow(show: k == moving, child: children[k]!.$2),
                ),
            ],
          );
        },
      ),
    );
  }

  /// 上下滚动：页面上下连成一条，正文区域内滚动；页眉页脚固定。
  Widget _scrollPages() {
    final p = _pager;
    final cur = p.current;
    if (cur == null) return const SizedBox.expand();
    final body = p.geometry.body;
    final h = _pageHeight;
    final slots = <(PageRef, int)>[
      if (p.previous case final prev?) (prev, -1),
      (cur, 0),
      if (p.next case final next?) (next, 1),
    ];
    final children = [
      for (final (ref, k) in slots) (ref.key, k, _slot(ref, bodyOnly: true)),
    ];
    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: p.typography.background)),
        Positioned(
          left: 0,
          right: 0,
          top: body.top,
          height: body.height,
          child: ClipRect(
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _scroll,
                builder: (context, off, _) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final (key, k, child) in children)
                      Transform.translate(
                        key: ValueKey('${key}s'),
                        offset: Offset(0, k * h - off),
                        child: child,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: PageChromePainter(
                  typography: p.typography,
                  body: body,
                  header: widget.header(cur),
                  footer: widget.footer(cur),
                  footerLeft: widget.footerLeft,
                  noteIcon: widget.noteIcon,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 覆盖翻页时，移动的那一页右边缘的阴影（渐变条，比真阴影省）。
class _EdgeShadow extends StatelessWidget {
  const _EdgeShadow({required this.show, required this.child});

  final bool show;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      if (show)
        const Positioned(
          top: 0,
          bottom: 0,
          right: -14,
          width: 14,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0x33000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// 一页：画在自己的图层上；页上的图片解码好后只重画这一页。
class _PageSlot extends StatefulWidget {
  const _PageSlot({
    super.key,
    required this.pageRef,
    required this.header,
    required this.footer,
    required this.footerLeft,
    required this.bodyOnly,
    this.noteIcon = false,
    this.images,
    this.marks = const [],
    this.highlights = const [],
    this.decorations = const [],
  });

  final PageRef pageRef;
  final String header;
  final String footer;
  final String footerLeft;
  final bool bodyOnly;
  final bool noteIcon;
  final PageImages? images;
  final List<Rect> marks;
  final List<Rect> highlights;
  final List<PageDecoration> decorations;

  @override
  State<_PageSlot> createState() => _PageSlotState();
}

class _PageSlotState extends State<_PageSlot> {
  int _imageVersion = 0;

  @override
  void initState() {
    super.initState();
    _loadImages();
  }

  @override
  void didUpdateWidget(_PageSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageRef.key != widget.pageRef.key ||
        oldWidget.images != widget.images) {
      _loadImages();
    }
  }

  void _loadImages() {
    final images = widget.images;
    if (images == null) return;
    final ref = widget.pageRef;
    for (final img in ref.layout.imagesOn(ref.page)) {
      if (images.isReady(img)) continue;
      unawaited(
        images.load(img).then((_) {
          if (mounted) setState(() => _imageVersion++);
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ref = widget.pageRef;
    final g = ref.layout.geometry;
    return RepaintBoundary(
      child: CustomPaint(
        size: widget.bodyOnly ? Size(g.size.width, g.body.height) : g.size,
        painter: PagePainter(
          layout: ref.layout,
          page: ref.page,
          header: widget.header,
          footer: widget.footer,
          footerLeft: widget.footerLeft,
          noteIcon: widget.noteIcon,
          images: widget.images?.get,
          imageVersion: _imageVersion,
          bodyOnly: widget.bodyOnly,
          marks: widget.marks,
          highlights: widget.highlights,
          decorations: widget.decorations,
        ),
      ),
    );
  }
}
