import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/reader_settings.dart';
import 'render/page_curl.dart';
import 'render/page_images.dart';
import 'render/page_painter.dart';
import 'render/pager.dart';
import 'render/paper_texture.dart';
import 'render/spotlight.dart';

/// 自动阅读往前走一步的结果
enum AutoStep {
  /// 走了（滚了一点 / 开始折页）
  moved,

  /// 这次没走：正在拖动、动画没完、下一章还在排版……过一会儿再来
  waiting,

  /// 到书的最后了
  end,
}

/// 翻页区域（TXT 和 EPUB 共用）。四种翻页方式：
///
/// - 平移：整页跟着手指左右移动
/// - 覆盖：往后翻时当前页向左滑走、露出下面的下一页；往前翻时上一页从左边盖过来
/// - 仿真：往后翻时当前页从右上角掀起、折过去；往前翻时上一页反着折回来（折页几何和自动阅读一样，
///   拖动的距离就是折页的进度）
/// - 上下滚动：页面上下连成一条连续滚动，有惯性；页眉页脚固定
///
/// 前一页、当前页、后一页提前排好，各自放在 RepaintBoundary 里；拖动和动画只移动图层，不重画文字，
/// 所以跟手、能跟上屏幕刷新率。点击左侧 3 成上一页、右侧 3 成下一页、中间呼出菜单。
///
/// 阅读方向从右往左（[rtl]）时左右全反过来：下一页在左边，点左边、往右划翻下一页，平移和覆盖往右走，
/// 仿真从左上角掀起，两页并排时右页在前。内部的位移照"从左往右"算，只在点击、拖动、摆放图层时换一下符号。
///
/// 自动阅读（[autoRead]）时由阅读页每帧 / 每隔一会儿调 [PageTurnViewState.autoScroll]、
/// [PageTurnViewState.autoTurn]：上下滚动方式不管平时选的翻页方式，一律按上下滚动显示；
/// 左右翻页方式到时间从右上角折页翻过去，手动翻页还是平时的方式（平时是上下滚动的用平移）。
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
    this.onLongPressMove,
    this.onLongPressEnd,
    this.onTapContent,
    this.onTapFirst,
    this.marks,
    this.highlights,
    this.decorations,
    this.chapterEndNote,
    this.bookmark,
    this.autoRead,
    this.spotlight = false,
    this.rtl = false,
  });

  final BookPager pager;

  /// 阅读方向从右往左（见类说明）；上下滚动不受影响
  final bool rtl;
  final PageTurnMode mode;

  /// 正在自动阅读（null = 没有）
  final AutoReadMode? autoRead;

  /// 上下自动滚动时聚焦正在读的那段（其余的字暗一些）；暂停时关掉
  final bool spotlight;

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

  /// 长按后手指不松开接着移动（这一层的坐标）；松手时 [onLongPressEnd]。"长按拖选"用
  final void Function(Offset local)? onLongPressMove;
  final VoidCallback? onLongPressEnd;

  /// 点击页面内容（"广"字标记等）：返回 true 表示已处理，不再翻页 / 呼出菜单
  final bool Function(PageRef ref, Offset pagePoint)? onTapContent;

  /// 点了一下，先问这里（平板上开着的 AI 对话框先关掉）：返回 true 表示已处理，不再翻页 / 呼出菜单
  final bool Function()? onTapFirst;

  /// 每页要画的笔记标记（页面坐标）
  final List<Rect> Function(PageRef ref)? marks;

  /// 每页要高亮的地方（听书时正在读的一句，页面坐标）
  final List<Rect> Function(PageRef ref)? highlights;

  /// 选中的文字、划线、高亮
  final List<PageDecoration> Function(PageRef ref)? decorations;

  /// 章末印章旁边那行字（只对有章末的那一页调）
  final String Function(PageRef ref)? chapterEndNote;

  /// 这一页有书签时书签的颜色（右上角画一条书签）；没有时返回 null
  final Color? Function(PageRef ref)? bookmark;

  @override
  State<PageTurnView> createState() => PageTurnViewState();
}

class PageTurnViewState extends State<PageTurnView>
    with TickerProviderStateMixin {
  /// 平移 / 覆盖：当前页的水平位移（像素）。上下滚动：动画的虚拟位置（每帧取差值来滚动）。
  late final AnimationController _anim = AnimationController.unbounded(
    vsync: this,
  );
  int _animToken = 0;
  double _animTarget = 0;
  bool _dragging = false;

  /// 这次触摸是从屏幕左右边缘开始的：那是系统的返回手势，书页不跟着动
  bool _edgeDrag = false;

  /// 这次触摸被系统收走了（安卓认出返回手势后会取消触摸）。拖动已经开始时，
  /// 手势识别把取消当成松手（还会按速度翻页），所以自己从原始的触摸事件里记下来
  bool _pointerCancelled = false;
  Size _size = const Size(1, 1);

  /// 上下滚动：当前页顶部滚出正文区域的距离（0 ≤ 值 < 页高）
  final _scroll = ValueNotifier<double>(0);
  double _lastAnim = 0;

  /// 自动阅读的折页进度（0–1）；不在折页时为 0
  late final AnimationController _curl = AnimationController(vsync: this);
  int _curlToken = 0;

  /// 上下自动阅读：聚焦的那段在正文区域里的上下边（平滑地跟着走）；不聚焦时为 null
  final _band = ValueNotifier<(double, double)?>(null);

  /// 自动阅读自己滚到头时不弹"已经是最后一页"（由阅读页统一提示、停下）
  bool _autoStepping = false;

  /// 点了翻页但相邻章节还在排版：排好后接着翻（不丢点击）
  int _pendingTurn = 0;
  DateTime? _pendingAt;

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 520,
    ratio: 1,
  );

  BookPager get _pager => widget.pager;

  /// 屏幕上的左右和内部位移的符号：从右往左读时反过来
  double get _sign => widget.rtl ? -1 : 1;

  /// 按上下滚动显示：平时选了上下滚动（自动左右翻页时除外），或者正在上下自动滚动
  bool get _scrollMode => _scrollModeOf(widget);

  static bool _scrollModeOf(PageTurnView w) => switch (w.autoRead) {
    AutoReadMode.scroll => true,
    AutoReadMode.page => false,
    null => w.mode == PageTurnMode.scroll,
  };

  /// 左右翻页时用哪种（自动左右翻页而平时是上下滚动时用平移）
  PageTurnMode get _flatMode =>
      widget.mode == PageTurnMode.scroll ? PageTurnMode.slide : widget.mode;
  double get _width => _size.width;

  /// 左右两页并排（上下滚动时不并排）
  bool get _spread => !_scrollMode && _pager.geometry.spread;

  /// 两页并排时右页从哪里开始（一页的宽）
  double get _pageWidth => _pager.geometry.size.width;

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
    if (oldWidget.pager != widget.pager ||
        _scrollModeOf(oldWidget) != _scrollModeOf(widget) ||
        (!_scrollMode && oldWidget.mode != widget.mode) ||
        oldWidget.rtl != widget.rtl) {
      oldWidget.pager.removeListener(_onPager);
      widget.pager.addListener(_onPager);
      _reset();
    }
    if (!widget.spotlight) _band.value = null;
    if (widget.autoRead != AutoReadMode.page) _cancelCurl();
  }

  void _reset() {
    _cancelCurl();
    _band.value = null;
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
    _curl.dispose();
    _scroll.dispose();
    _band.dispose();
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
    _finishCurl();
    _finishAnimation();
    if ((dir > 0 ? _pager.next : _pager.previous) == null) {
      _atEdge(dir);
      return;
    }
    _animateTo(dir > 0 ? -_width : _width, 0);
  }

  // ---------------- 自动阅读 ----------------

  /// 正在拖动或者翻页动画没完（自动翻页这时不计时）
  bool get busy => _dragging || _anim.isAnimating || _curl.isAnimating;

  /// 上下自动滚动 [px] 像素，并让聚焦的段落跟上（[dt] 是距上一帧的秒数，暂停时也每帧调，px 为 0）。
  AutoStep autoScroll(double px, double dt) {
    if (!_scrollMode) return AutoStep.waiting;
    var step = AutoStep.waiting;
    if (px > 0 && !_dragging) {
      final cur = _pager.current;
      if (cur == null) {
        step = AutoStep.waiting;
      } else if (_pager.next == null) {
        // 最后一页的页顶已经到了正文区域顶上（整页都看得见了），或者下一章还在排版
        if (_pager.atEnd) {
          step = AutoStep.end;
        } else {
          _pager.goNext();
        }
      } else {
        _autoStepping = true;
        _scrollBy(px);
        _autoStepping = false;
        step = AutoStep.moved;
      }
    }
    _updateBand(dt);
    return step;
  }

  /// 从上下滚动换回左右翻页之前调：下一页已经露出一大半时就算翻到了下一页，免得换过去后又看到滚过去的字
  void settleScroll() {
    if (!_scrollMode) return;
    _animToken++;
    _anim.stop();
    if (_scroll.value > _pageHeight / 2 && _pager.next != null) {
      _pager.goNext();
    }
    _scroll.value = 0;
  }

  /// 左右自动翻页：从右上角折页翻到下一页，用 [duration]。
  AutoStep autoTurn(Duration duration) {
    if (_scrollMode || busy) return AutoStep.waiting;
    if (_anim.value != 0) return AutoStep.waiting;
    if (_pager.next == null) {
      if (_pager.atEnd) return AutoStep.end;
      _pager.goNext(); // 下一章还没排好：去排，下次再翻
      return AutoStep.waiting;
    }
    final token = ++_curlToken;
    _curl.value = 0;
    unawaited(
      _curl.animateTo(1, duration: duration, curve: Curves.easeInOutSine).then((
        _,
      ) {
        if (token == _curlToken) _commitCurl();
      }),
    );
    return AutoStep.moved;
  }

  void _commitCurl() {
    _curlToken++;
    if (_curl.value > 0) {
      _curl.value = 0;
      _pager.goNext();
    }
  }

  /// 折页到一半退出了自动阅读（在重建里）：这一页不翻了、展平。
  /// 不能在这里翻页：翻页会通知阅读页 setState，而阅读页正在重建
  void _cancelCurl() {
    if (_curl.value == 0 && !_curl.isAnimating) return;
    _curlToken++;
    _curl
      ..stop()
      ..value = 0;
  }

  /// 折页还没完又手动翻页：直接翻过去
  void _finishCurl() {
    if (_curl.value == 0 && !_curl.isAnimating) return;
    _curl.stop();
    _commitCurl();
  }

  /// 聚焦的段落：每帧往目标挪一点（换段时平滑地挪过去，同一段里跟着滚动走）
  void _updateBand(double dt) {
    if (!widget.spotlight || !_scrollMode) {
      _band.value = null;
      return;
    }
    final target = _targetBand();
    final now = _band.value;
    if (target == null || now == null || dt <= 0) {
      _band.value = target;
      return;
    }
    // 约 0.15 秒走完大部分路
    final k = 1 - exp(-dt * 14);
    _band.value = (
      now.$1 + (target.$1 - now.$1) * k,
      now.$2 + (target.$2 - now.$2) * k,
    );
  }

  (double, double)? _targetBand() {
    final cur = _pager.current;
    if (cur == null) return null;
    final h = _pageHeight, off = _scroll.value;
    return paragraphBand([
      if (_pager.previous case final prev?) (prev, -h - off),
      (cur, -off),
      if (_pager.next case final next?) (next, h - off),
    ], h * spotlightFocus);
  }

  /// 记下这次翻页，等相邻页排好后（1 秒内）接着翻。
  void queueTurn(int dir) {
    _pendingTurn = dir;
    _pendingAt = DateTime.now();
  }

  // ---------------- 点击 ----------------

  void _onTap(TapUpDetails d) {
    if (widget.onTapFirst?.call() ?? false) return;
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
    // 从右往左读时，左边是下一页
    final forward = widget.rtl ? -1 : 1;
    if (x < 0.3) {
      turn(-forward);
    } else if (x > 0.7) {
      turn(forward);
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

  /// 页面坐标换回这一层的坐标（[pagePointAt] 反过来）；那一页不在屏幕上时返回 null。
  Offset? layerPointOf(PageRef ref, Offset point) {
    final cur = _pager.current;
    if (cur == null) return null;
    if (!_scrollMode) {
      // 两页并排时第二页在右边（从右往左读时第一页在右边）
      final second = _spread ? _pager.rightOf(cur) : null;
      final shift = _spread ? _pageWidth : 0.0;
      if (ref.key == cur.key) {
        return widget.rtl ? point.translate(shift, 0) : point;
      }
      if (second?.key != ref.key) return null;
      return widget.rtl ? point : point.translate(shift, 0);
    }
    final double top;
    if (ref.key == cur.key) {
      top = 0;
    } else if (_pager.next?.key == ref.key) {
      top = _pageHeight;
    } else {
      return null;
    }
    return Offset(point.dx, point.dy + top - _scroll.value);
  }

  /// 这一层坐标里的点（例如随笔记框选的框）落在哪一页、那一页的页面坐标；翻页动画中返回 null。
  (PageRef, Offset)? pagePointAt(Offset local) =>
      _anim.isAnimating || _dragging ? null : _pagePoint(local);

  /// 屏幕上的点落在哪一页、那一页的页面坐标。
  (PageRef, Offset)? _pagePoint(Offset local) {
    final cur = _pager.current;
    if (cur == null) return null;
    if (_spread) {
      // 点在第二页上（空着时什么都没点到）。从右往左读时第一页在右边
      final onRight = local.dx >= _pageWidth;
      final right = local.translate(-_pageWidth, 0);
      if (onRight == widget.rtl) return (cur, widget.rtl ? right : local);
      final second = _pager.rightOf(cur);
      return second == null ? null : (second, widget.rtl ? local : right);
    }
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

  void _onPointerDown(PointerDownEvent e) {
    _edgeDrag = _inBackGestureZone(e.position);
    _pointerCancelled = false;
  }

  void _onHDragStart(DragStartDetails _) {
    if (widget.menuOpen || _edgeDrag) return;
    _dragging = true;
    _pendingTurn = 0;
    _finishCurl();
    _finishAnimation();
  }

  void _onHDragUpdate(DragUpdateDetails d) {
    if (widget.menuOpen || _edgeDrag) return;
    final dx = d.delta.dx * _sign;
    var v = _anim.value + dx;
    // 没有上一页 / 下一页：拉起来有阻力
    if ((v > 0 && _pager.previous == null) || (v < 0 && _pager.next == null)) {
      v = _anim.value + dx * 0.25;
    }
    _anim.value = v.clamp(-_width, _width);
  }

  void _onHDragEnd(DragEndDetails d) {
    if (_pointerCancelled) {
      _onHDragCancel();
      return;
    }
    _dragging = false;
    if (widget.menuOpen || _edgeDrag) return;
    final vx = d.velocity.pixelsPerSecond.dx * _sign;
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

  /// 拖到一半被系统收走了（安卓的返回手势认出来以后会取消这次触摸）：书页马上回原位，
  /// 不然拉出来的半张上一页会留在屏幕上（或者干脆翻过去），跟着阅读页一起滑出去
  void _onHDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _animToken++;
    _anim.stop();
    _anim.value = 0;
  }

  /// 屏幕左右边缘系统留给手势的那一条（全面屏手势的返回）；用三个按键导航时没有
  bool _inBackGestureZone(Offset global) {
    final view = View.of(context);
    final dpr = view.devicePixelRatio;
    final g = view.systemGestureInsets;
    final width = view.physicalSize.width / dpr;
    return global.dx < g.left / dpr || global.dx > width - g.right / dpr;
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
      if (!_dragging && !_autoStepping) widget.onEdge(dir);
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
        // 裁到自己的范围：上一页、下一页的图层就排在左右两边的屏幕外面等着翻过来，
        // 阅读页整个滑进滑出（打开、退出）时不裁的话，左边那张上一页会跟着露出来
        return ClipRect(
          child: Listener(
            onPointerDown: _onPointerDown,
            onPointerCancel: (_) => _pointerCancelled = true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: _onTap,
              onLongPressStart: widget.onLongPress == null
                  ? null
                  : _onLongPress,
              onLongPressMoveUpdate: widget.onLongPressMove == null
                  ? null
                  : (d) => widget.onLongPressMove!(d.localPosition),
              onLongPressEnd: widget.onLongPressEnd == null
                  ? null
                  : (_) => widget.onLongPressEnd!(),
              onHorizontalDragStart: _scrollMode ? null : _onHDragStart,
              onHorizontalDragUpdate: _scrollMode ? null : _onHDragUpdate,
              onHorizontalDragEnd: _scrollMode ? null : _onHDragEnd,
              onHorizontalDragCancel: _scrollMode ? null : _onHDragCancel,
              onVerticalDragStart: _scrollMode ? _onVDragStart : null,
              onVerticalDragUpdate: _scrollMode ? _onVDragUpdate : null,
              onVerticalDragEnd: _scrollMode ? _onVDragEnd : null,
              // 滚动时被系统收走：停在原处就好，只是不再算"正在拖"
              onVerticalDragCancel: _scrollMode
                  ? () => _dragging = false
                  : null,
              child: _scrollMode ? _scrollPages() : _flatPages(),
            ),
          ),
        );
      },
    );
  }

  /// 一屏：平时是一页；两页并排时是 [ref] 和它右边那一页（右边没有了只画纸）。
  /// 两页合起来铺一整张纸、中间不画书脊，像摊开的一本书；时间和电量只在左页页脚
  Widget _screen(PageRef ref) {
    if (!_spread) return _slot(ref);
    final right = _pager.rightOf(ref);
    final t = _pager.typography;
    final g = _pager.geometry;
    final w = g.size.width;
    final paper = Rect.fromLTWH(0, 0, w * 2, g.size.height);
    // 从右往左读：第一页在右边，第二页在左边
    final (first, second) = widget.rtl ? (w, 0.0) : (0.0, w);
    return SizedBox(
      key: ValueKey('${ref.key}d'),
      width: w * 2,
      height: g.size.height,
      // 不用 Row：窗口刚变窄、新的排版还没好的那一帧，旧的两页比地方宽，多出来的裁掉就好
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 随笔记的小笔只画在右页（右边空着时画在左页）
          Positioned(
            left: first,
            top: 0,
            child: _slot(
              ref,
              paper: paper.translate(-first, 0),
              noteIcon: right == null && widget.noteIcon,
            ),
          ),
          Positioned(
            left: second,
            top: 0,
            child: right != null
                ? _slot(
                    right,
                    paper: paper.translate(-second, 0),
                    footerLeft: '',
                  )
                : RepaintBoundary(
                    child: CustomPaint(
                      size: g.size,
                      painter: _HalfPaperPainter(
                        color: t.background,
                        texture: t.texture,
                        paper: paper.translate(-second, 0),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _slot(
    PageRef ref, {
    bool bodyOnly = false,
    Rect? paper,
    String? footerLeft,
    bool? noteIcon,
  }) => _PageSlot(
    key: ValueKey('${ref.key}${bodyOnly ? 's' : ''}'),
    pageRef: ref,
    header: widget.header(ref),
    footer: widget.footer(ref),
    footerLeft: footerLeft ?? widget.footerLeft,
    paper: paper,
    noteIcon: noteIcon ?? widget.noteIcon,
    images: widget.images,
    bodyOnly: bodyOnly,
    marks: widget.marks?.call(ref) ?? const [],
    highlights: widget.highlights?.call(ref) ?? const [],
    decorations: widget.decorations?.call(ref) ?? const [],
    chapterEndNote: ref.page.endMark == null
        ? ''
        : widget.chapterEndNote?.call(ref) ?? '',
    bookmark: widget.bookmark?.call(ref),
  );

  /// 平移 / 覆盖：三个页面槽位。图层按页面区分（key），翻页后挪位置、不重画。
  Widget _flatPages() {
    final p = _pager;
    final cur = p.current;
    if (cur == null) return const SizedBox.expand();
    final prev = p.previous, next = p.next;
    final cover = _flatMode == PageTurnMode.cover;
    final t = p.typography;
    final slots = <(PageRef, int)>[
      if (prev != null) (prev, -1),
      (cur, 0),
      if (next != null) (next, 1),
    ];
    final children = {for (final (ref, k) in slots) k: (ref.key, _screen(ref))};
    final w = _width;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_anim, _curl]),
        builder: (context, _) {
          final dx = _anim.value;
          // 折页：下面垫着要露出来的那页，上面那页只露出没折起来的那块，再画折过去的纸背。
          // 自动翻页、仿真往后翻：当前页折起来、露出下一页；仿真往前翻：上一页从折起的样子展平盖回来
          CurlFrame? curl;
          var curlTop = 0, curlUnder = 1;
          final fromLeft = widget.rtl;
          if (_curl.value > 0 && next != null) {
            curl = CurlFrame.at(_size, _curl.value, fromLeft: fromLeft);
          } else if (_flatMode == PageTurnMode.curl && dx != 0) {
            if (dx < 0 && next != null) {
              curl = CurlFrame.at(_size, -dx / w, fromLeft: fromLeft);
            } else if (dx > 0 && prev != null) {
              (curlTop, curlUnder) = (-1, 0);
              curl = CurlFrame.at(_size, 1 - dx / w, fromLeft: fromLeft);
            }
          }
          final curling =
              curl != null ||
              (_flatMode == PageTurnMode.curl && _curl.value == 0 && dx != 0);
          // 每个槽位的位置和叠放顺序（列表里越靠后越在上面）
          final placed = <(int, double)>[];
          if (curling) {
            // 仿真往前翻刚开始（折页还没展开）、或者已经展平：上一页整页盖在上面
            if (curl == null && dx > 0 && prev != null) {
              (curlTop, curlUnder) = (-1, 0);
            }
            for (final k in children.keys) {
              if (k != curlTop && k != curlUnder) placed.add((k, -w - 1));
            }
            if (children.containsKey(curlUnder)) placed.add((curlUnder, 0));
            if (children.containsKey(curlTop)) placed.add((curlTop, 0));
          } else if (!cover) {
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
                  offset: Offset(x * _sign, 0),
                  // 每页都包着裁剪和阴影组件、只切换开关：结构不变，页面图层不会重建
                  child: ClipPath(
                    clipper: curl != null && k == curlTop
                        ? CurlClipper(curl)
                        : null,
                    clipBehavior: curl != null && k == curlTop
                        ? Clip.antiAlias
                        : Clip.none,
                    child: _EdgeShadow(
                      show: k == moving,
                      left: widget.rtl,
                      child: children[k]!.$2,
                    ),
                  ),
                ),
              if (curl case final curl?)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: CurlPainter(
                        frame: curl,
                        paper: t.background,
                        texture: t.texture,
                        dark: t.dimImages,
                      ),
                    ),
                  ),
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
        // 纸（纯色或纸纹）固定不动，页面透明、在上面滚
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: PaperPainter(
                color: p.typography.background,
                texture: p.typography.texture,
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: body.top,
          height: body.height,
          child: ClipRect(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: Listenable.merge([_scroll, _band]),
                builder: (context, _) {
                  final off = _scroll.value;
                  final pages = Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final (key, k, child) in children)
                        Transform.translate(
                          key: ValueKey('${key}s'),
                          offset: Offset(0, k * h - off),
                          child: child,
                        ),
                    ],
                  );
                  // 平时不加遮罩（多一层离屏绘制）；上下自动阅读时一直包着，暂停时遮罩全亮
                  // （结构不变，暂停、继续时页面图层不重建）
                  if (widget.autoRead != AutoReadMode.scroll) return pages;
                  final band = _band.value;
                  final fade =
                      p.typography.fontSize * p.typography.lineHeight * 0.8;
                  return ShaderMask(
                    blendMode: band == null ? BlendMode.dst : BlendMode.dstIn,
                    shaderCallback: (rect) => band == null
                        ? const LinearGradient(
                            colors: [Color(0xFF000000), Color(0xFF000000)],
                          ).createShader(rect)
                        : spotlightShader(rect, band, fade),
                    child: pages,
                  );
                },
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
        // 上下滚动时页面一页页滑过，书签条像页眉一样固定在右上角：当前这一页有书签就显示
        if (widget.bookmark?.call(cur) case final c?)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _RibbonPainter(c)),
            ),
          ),
      ],
    );
  }
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      paintBookmarkRibbon(canvas, size, color);

  @override
  bool shouldRepaint(_RibbonPainter old) => old.color != color;
}

/// 覆盖翻页时，移动的那一页右边缘的阴影（渐变条，比真阴影省）。
class _EdgeShadow extends StatelessWidget {
  const _EdgeShadow({
    required this.show,
    required this.child,
    this.left = false,
  });

  final bool show;
  final Widget child;

  /// 影子投在左边（从右往左读时页面往右滑走，露在后面的是左边）
  final bool left;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      if (show)
        Positioned(
          top: 0,
          bottom: 0,
          right: left ? null : -14,
          left: left ? -14 : null,
          width: 14,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: left ? Alignment.centerRight : Alignment.centerLeft,
                  end: left ? Alignment.centerLeft : Alignment.centerRight,
                  colors: const [Color(0x33000000), Color(0x00000000)],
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
    this.paper,
    this.noteIcon = false,
    this.images,
    this.marks = const [],
    this.highlights = const [],
    this.decorations = const [],
    this.chapterEndNote = '',
    this.bookmark,
  });

  final PageRef pageRef;
  final String header;
  final String footer;
  final String footerLeft;
  final bool bodyOnly;
  final Rect? paper;
  final bool noteIcon;
  final PageImages? images;
  final List<Rect> marks;
  final List<Rect> highlights;
  final List<PageDecoration> decorations;
  final String chapterEndNote;
  final Color? bookmark;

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
          paper: widget.paper,
          marks: widget.marks,
          highlights: widget.highlights,
          decorations: widget.decorations,
          chapterEndNote: widget.chapterEndNote,
          bookmark: widget.bookmark,
        ),
      ),
    );
  }
}

/// 两页并排、右边没有页了：只画右半张纸（和左页的纸连成一整张）
class _HalfPaperPainter extends CustomPainter {
  const _HalfPaperPainter({
    required this.color,
    required this.texture,
    required this.paper,
  });

  final Color color;
  final ui.Image? texture;
  final Rect paper;

  @override
  void paint(Canvas canvas, Size size) {
    final t = texture;
    if (t == null) {
      canvas.drawRect(Offset.zero & size, Paint()..color = color);
      return;
    }
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    paintPaper(canvas, paper, t);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HalfPaperPainter old) =>
      old.color != color || old.texture != texture || old.paper != paper;
}
