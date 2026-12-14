import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../ai/ai_entries.dart' show AiMark;
import '../tts/headphones_icon.dart';
import 'render/page_painter.dart' show paintBookmarkRibbon;

// 阅读页的菜单（左上角返回键、底部面板）、目录、计时标签（TXT 和 EPUB 共用）。

/// 点屏幕中间呼出菜单时，左上角浮出的返回键：淡淡的小圆钮（和右下角的随手记一样不抢眼）。
/// 不再有顶部菜单栏，也不显示手机的状态栏。
class ReaderBackButton extends StatelessWidget {
  const ReaderBackButton({super.key, required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: S.readerBack,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.maybePop(context),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.surface.withValues(alpha: dark ? 0.55 : 0.75),
              border: Border.all(color: p.hairline, width: hairlineWidth),
            ),
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 16,
              color: p.inkSoft.withValues(alpha: 0.8),
            ),
          ),
        ),
      ),
    );
  }
}

/// 呼出菜单时的顶栏：左边返回，中间一张浮起的圆角卡片写着书名和作者（作者用浅一号的灰字）。
/// 卡片半透明、细描边，和底部菜单面板同一套颜色；书名太长时省略，不挡返回按钮。
class ReaderTopBar extends StatelessWidget {
  const ReaderTopBar({
    super.key,
    required this.title,
    this.author,
    required this.dark,
  });

  final String title;
  final String? author;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final by = author?.trim() ?? '';
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface.withValues(alpha: dark ? 0.82 : 0.92),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.hairline, width: hairlineWidth),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 14,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 7, 18, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.3,
                fontWeight: AppWeights.semibold,
                color: p.ink,
              ),
            ),
            if (by.isNotEmpty)
              Text(
                by,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, height: 1.3, color: p.inkFaint),
              ),
          ],
        ),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (t - 1) * 8),
          child: child,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ReaderBackButton(dark: dark),
          Expanded(
            child: Center(
              child: Semantics(
                header: true,
                label: by.isEmpty ? title : '$title，$by',
                excludeSemantics: true,
                child: card,
              ),
            ),
          ),
          // 和左边的返回按钮一样宽，卡片在屏幕正中
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// 底部菜单：和编辑笔记时一样，从底部拉出一张圆角面板——
/// 当前章节和进度、进度条，上一章 / 目录 / 笔记 / 听书 / 设置 / 下一章。
class ReaderBottomBar extends StatefulWidget {
  const ReaderBottomBar({
    super.key,
    required this.label,
    required this.percent,
    required this.onJump,
    required this.onToc,
    this.onNotes,
    this.onSettings,
    this.onListen,
    this.listening = false,
    this.onAutoRead,
    this.autoReading = false,
    this.onAsk,
    this.extra,
    this.dragLabel,
    this.onPrevChapter,
    this.onNextChapter,
  });

  /// 当前章节名
  final String label;

  /// 全书进度 0–1
  final double percent;

  /// 拖动进度条时显示的章节名；返回 null 时不显示
  final String? Function(double percent)? dragLabel;
  final ValueChanged<double>? onJump;
  final VoidCallback onToc;

  /// 本书笔记
  final VoidCallback? onNotes;

  /// 阅读设置（字号、主题、翻页方式等）
  final VoidCallback? onSettings;

  /// 听书（在听时按钮是实心的耳机）
  final VoidCallback? onListen;
  final bool listening;

  /// 自动阅读（面板右上角的小按钮；听书时不能点）
  final VoidCallback? onAutoRead;
  final bool autoReading;

  /// AI 问答（自动阅读小按钮左边）
  final VoidCallback? onAsk;

  /// 再加的按钮（TXT 的"编码"）
  final Widget? extra;
  final VoidCallback? onPrevChapter;
  final VoidCallback? onNextChapter;

  @override
  State<ReaderBottomBar> createState() => _ReaderBottomBarState();
}

class _ReaderBottomBarState extends State<ReaderBottomBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final percent = _drag ?? widget.percent;
    final title = _drag == null
        ? widget.label
        : (widget.dragLabel?.call(_drag!) ?? '');
    final label = '$title  ${(percent * 100).toStringAsFixed(1)}%'.trim();
    final p = context.palette;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) =>
          FractionalTranslation(translation: Offset(0, t), child: child),
      child: Container(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 18,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 和底部面板一样的小把手
                Container(
                  width: 32,
                  height: 3,
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: p.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                // 右上角留出自动阅读小按钮的位置，章节名左右对称地让开
                Row(
                  children: [
                    SizedBox(width: widget.onAsk == null ? 40 : 80),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          letterSpacing: 0.5,
                          color: p.inkSoft,
                        ),
                      ),
                    ),
                    if (widget.onAsk != null)
                      SizedBox(
                        width: 40,
                        child: _AskChip(onTap: widget.onAsk!),
                      ),
                    SizedBox(
                      width: 40,
                      child: _AutoReadChip(
                        onTap: widget.onAutoRead,
                        active: widget.autoReading,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: widget.onPrevChapter,
                      style: TextButton.styleFrom(
                        foregroundColor: p.inkSoft,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.readerPrevChapter),
                    ),
                    Expanded(
                      child: Slider(
                        value: percent.clamp(0, 1),
                        onChanged: widget.onJump == null
                            ? null
                            : (v) => setState(() => _drag = v),
                        onChangeEnd: (v) {
                          setState(() => _drag = null);
                          widget.onJump?.call(v);
                        },
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onNextChapter,
                      style: TextButton.styleFrom(
                        foregroundColor: p.inkSoft,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.readerNextChapter),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    ReaderToolButton(
                      onPressed: widget.onToc,
                      icon: Icons.format_list_bulleted_rounded,
                      label: S.readerToc,
                    ),
                    // 听书在前、笔记在后
                    if (widget.onListen != null || widget.listening)
                      ReaderToolButton(
                        onPressed: widget.onListen,
                        icon: Icons.headphones_outlined,
                        glyph: HeadphonesIcon(
                          size: 21,
                          filled: widget.listening,
                          color: p.ink,
                        ),
                        label: S.listen,
                      ),
                    if (widget.onNotes != null)
                      ReaderToolButton(
                        onPressed: widget.onNotes!,
                        icon: Icons.edit_note_rounded,
                        label: S.readerNotes,
                      ),
                    if (widget.onSettings != null)
                      ReaderToolButton(
                        onPressed: widget.onSettings!,
                        icon: Icons.tune_rounded,
                        label: S.readerSettings,
                      ),
                    ?widget.extra,
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部面板右上角的 AI 问答小按钮（和自动阅读的小按钮一个样子）
class _AskChip extends StatelessWidget {
  const _AskChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Align(
      alignment: Alignment.centerRight,
      child: IconButton(
        tooltip: S.aiAskBook,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        style: IconButton.styleFrom(
          side: BorderSide(color: p.hairline, width: hairlineWidth * 2),
        ),
        icon: AiMark(color: p.ink, fontSize: 15),
      ),
    );
  }
}

/// 底部面板右上角的自动阅读小按钮（在自动阅读时是实心的绿色）
class _AutoReadChip extends StatelessWidget {
  const _AutoReadChip({required this.onTap, required this.active});

  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Align(
      alignment: Alignment.centerRight,
      child: IconButton(
        tooltip: S.autoRead,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        style: IconButton.styleFrom(
          backgroundColor: active ? p.accentWash : null,
          side: BorderSide(
            color: active ? p.accentSoft : p.hairline,
            width: hairlineWidth * 2,
          ),
        ),
        icon: Icon(
          Icons.motion_photos_auto_outlined,
          color: onTap == null
              ? p.inkFaint.withValues(alpha: 0.5)
              : (active ? p.accent : p.inkSoft),
        ),
      ),
    );
  }
}

/// 底栏中间的按钮：图标在上、字在下（放得下 5 个）。
class ReaderToolButton extends StatelessWidget {
  const ReaderToolButton({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
    this.glyph,
  });

  /// null：自己不响应点击（放在弹出菜单按钮里时由外面处理）
  final VoidCallback? onPressed;
  final IconData icon;

  /// 自己画的图标（听书的耳机）；有它时不画 [icon]
  final Widget? glyph;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onPressed,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          glyph ?? Icon(icon, size: 21, color: context.palette.ink),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.5,
              color: context.palette.inkSoft,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 目录里的一项。
class TocItem<T> {
  const TocItem(this.title, this.level, this.target, {this.page});

  final String title;

  /// 1 = 卷 / 部，2 = 章，3 及以上 = 更深的小节
  final int level;

  /// 点击后跳转的目标（由阅读页解释）
  final T target;

  /// 页码（从 1 开始；TXT、EPUB 是按当前排版估算的，PDF 是真实页码）；null 时不显示
  final int? page;
}

/// 目录里的一个书签：挂在它所在的那一项下面，点击返回它自己（阅读页按 [anchor] 跳过去）。
class TocBookmark {
  const TocBookmark({
    required this.id,
    required this.label,
    required this.color,
    required this.under,
    required this.anchor,
    this.page,
  });

  final String id;

  /// 这一页开头的一句
  final String label;
  final Color color;

  /// 挂在第几项下面（[TocList.items] 的下标）；-1 是第一项之前（书名页、简介里的书签）
  final int under;

  /// 书签的位置（阅读页自己解释，一般是 NoteAnchor）
  final Object anchor;
  final int? page;
}

/// 目录顶上"当前读到"那一行：读到哪一章、第几页，旁边加 / 移除书签。
class TocHere {
  const TocHere({
    required this.title,
    required this.marked,
    required this.onToggle,
    this.page,
  });

  final String title;
  final int? page;

  /// 这一页已经有书签了（按钮是"移除书签"）
  final bool marked;

  /// 加上或移除这一页的书签；返回改完后全部书签（null 是没改成）
  final Future<List<TocBookmark>?> Function() onToggle;
}

/// 目录列表：分级显示（每项前一个小圆点，下一级挂在一条细竖线上），有下一级的项可以折叠 / 展开。
/// 打开时只展开当前所在的那一支，其他都折着；顶上可以一键"显示到第几级"（不记住，下次打开还是只展开当前这一支）。
/// 高亮当前章节（它被折起来时高亮露在外面的上一级）、打开时滚到当前章节；右边是页码。
/// 书签挂在所在章节下面，随章节折叠；滚动到中间时右下角浮出"顶部 · 当前 · 底部"。
/// 点一项返回它的 [TocItem.target]，点书签返回那个 [TocBookmark]。
class TocList<T> extends StatefulWidget {
  const TocList({
    super.key,
    required this.items,
    required this.current,
    required this.height,
    this.bookmarks = const [],
    this.here,
    this.onDeleteBookmark,
    this.onEdit,
  });

  final List<TocItem<T>> items;

  /// 当前所在的那一项（下标）
  final int current;
  final double height;
  final List<TocBookmark> bookmarks;

  /// 顶上"当前读到"那一行；null 时不显示（没有书签功能的地方）
  final TocHere? here;

  /// 左滑删掉一个书签
  final Future<void> Function(TocBookmark b)? onDeleteBookmark;

  /// "显示到"那一行右边的编辑按钮；null 时不显示（不能编辑目录的地方）
  final VoidCallback? onEdit;

  @override
  State<TocList<T>> createState() => _TocListState<T>();
}

/// 目录的层级结构：每项的上一级、有没有下一级、是第几层（按出现过的层级排，从 0 开始）
class TocTree {
  TocTree(List<int> levels)
    : parent = List.filled(levels.length, -1),
      hasChildren = List.filled(levels.length, false),
      depth = List.filled(levels.length, 0),
      depths = 0 {
    final distinct = levels.toSet().toList()..sort();
    final rank = {for (final (i, l) in distinct.indexed) l: i};
    depths = distinct.length;
    final stack = <int>[];
    for (var i = 0; i < levels.length; i++) {
      while (stack.isNotEmpty && levels[stack.last] >= levels[i]) {
        stack.removeLast();
      }
      if (stack.isNotEmpty) {
        parent[i] = stack.last;
        hasChildren[stack.last] = true;
      }
      depth[i] = rank[levels[i]]!;
      stack.add(i);
    }
  }

  final List<int> parent;
  final List<bool> hasChildren;
  final List<int> depth;

  /// 一共有几层
  int depths;

  Iterable<int> ancestors(int i) sync* {
    for (var p = parent[i]; p >= 0; p = parent[p]) {
      yield p;
    }
  }

  /// "显示到第 [n] 层"（从 1 开始）时要折起来的项
  Set<int> collapsedAt(int n) => {
    for (var i = 0; i < depth.length; i++)
      if (hasChildren[i] && depth[i] >= n - 1) i,
  };

  /// 只展开 [current] 所在的那一支：有下一级的项除了它的各个上一级（和它自己）都折起来
  Set<int> onlyBranchOf(int current) {
    final open = {
      if (current >= 0 && current < depth.length) ...[
        current,
        ...ancestors(current),
      ],
    };
    return {
      for (var i = 0; i < depth.length; i++)
        if (hasChildren[i] && !open.contains(i)) i,
    };
  }

  /// 折起 [collapsed] 里的项后还看得见的项
  List<int> visible(Set<int> collapsed) => [
    for (var i = 0; i < depth.length; i++)
      if (!ancestors(i).any(collapsed.contains)) i,
  ];

  /// 画竖线用：[visible] 里每项的每个上一级在这一行要不要画线、画到哪。
  /// 结果是 visible 的每一行 → { 上一级的层（depth）: 这一行是不是这一支的最后一行 }
  List<Map<int, bool>> guides(List<int> visible) {
    final last = <int, int>{}; // 上一级 → 它露出来的最后一个下级在第几行
    for (var k = 0; k < visible.length; k++) {
      for (final a in ancestors(visible[k])) {
        last[a] = k;
      }
    }
    return [
      for (var k = 0; k < visible.length; k++)
        {for (final a in ancestors(visible[k])) depth[a]: last[a] == k},
    ];
  }
}

/// 目录里的一行：一项（[item] 是下标），或者挂在某一项下面的一个书签
typedef _TocRow = ({int item, TocBookmark? bookmark});

class _TocListState<T> extends State<TocList<T>> {
  late final _tree = TocTree([for (final e in widget.items) e.level]);
  late Set<int> _collapsed = {};

  /// 一键选的层级（null：自己展开折叠过，或者"全部"）
  int? _shown;

  late List<TocBookmark> _bookmarks = widget.bookmarks;

  late final ScrollController _scroll;

  /// 滚到了中间（不在最上也不在最下）：浮出"顶部 · 当前 · 底部"
  bool _midway = false;

  static const _itemExtent = 46.0;

  /// 书签行矮一些，几个书签挨着时不显得松
  static const _bookmarkExtent = 36.0;

  static double _extentOf(_TocRow r) =>
      r.bookmark == null ? _itemExtent : _bookmarkExtent;

  /// 第 [k] 行顶上在列表里的位置
  static double _offsetOf(List<_TocRow> rows, int k) {
    var y = 0.0;
    for (var j = 0; j < k && j < rows.length; j++) {
      y += _extentOf(rows[j]);
    }
    return y;
  }

  /// 每深一层缩进多少；第 d 层的小圆点在 [_dotX]
  static const _indent = 18.0;
  static double _dotX(int depth) => 22.0 + _indent * min(depth, 4);

  int get _current => widget.items.isEmpty
      ? -1
      : widget.current.clamp(0, widget.items.length - 1);

  @override
  void initState() {
    super.initState();
    _collapsed = _tree.onlyBranchOf(_current);
    final rows = _rows(_tree.visible(_collapsed));
    final at = max(
      0,
      rows.indexWhere((r) => r.bookmark == null && r.item == _current),
    );
    _scroll = ScrollController(
      initialScrollOffset: max(0, _offsetOf(rows, at) - widget.height * 0.3),
    )..addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final mid =
        pos.maxScrollExtent > _itemExtent * 2 &&
        pos.pixels > 4 &&
        pos.pixels < pos.maxScrollExtent - 4;
    if (mid != _midway) setState(() => _midway = mid);
  }

  void _showTo(int? n) {
    _shown = n;
    _collapsed = n == null ? {} : _tree.collapsedAt(n);
    // 当前章节所在的那一支展开（不然找不到自己读到哪了）
    if (_current >= 0 && n != null) {
      for (final a in _tree.ancestors(_current)) {
        if (_tree.depth[a] < n - 1) _collapsed.remove(a);
      }
    }
  }

  void _toggle(int i) => setState(() {
    _shown = null;
    if (!_collapsed.remove(i)) _collapsed.add(i);
  });

  /// 看得见的项和挂在它们下面的书签（项折起来时它的书签也收起来）
  List<_TocRow> _rows(List<int> visible) {
    final under = <int, List<TocBookmark>>{};
    for (final b in _bookmarks) {
      (under[b.under.clamp(-1, widget.items.length - 1)] ??= []).add(b);
    }
    return [
      for (final b in under[-1] ?? const <TocBookmark>[])
        (item: -1, bookmark: b),
      for (final i in visible) ...[
        (item: i, bookmark: null),
        if (!_collapsed.contains(i))
          for (final b in under[i] ?? const <TocBookmark>[])
            (item: i, bookmark: b),
      ],
    ];
  }

  /// 当前这一页加了 / 移除了书签：换成新的书签列表；刚加的要看得见，当前这一项展开
  void _bookmarksChanged(List<TocBookmark> list, bool marked) => setState(() {
    _bookmarks = list;
    if (marked && _current >= 0) _collapsed.remove(_current);
  });

  void _jump(double to) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    _scroll.animateTo(
      to.clamp(0.0, pos.maxScrollExtent),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final visible = _tree.visible(_collapsed);
    final guides = _tree.guides(visible);
    final guideOf = {for (var k = 0; k < visible.length; k++) visible[k]: k};
    final rows = _rows(visible);
    // 当前章节被折起来了：高亮露在外面的那一级
    var current = _current;
    if (current >= 0 && !guideOf.containsKey(current)) {
      current = _tree
          .ancestors(current)
          .firstWhere(guideOf.containsKey, orElse: () => -1);
    }
    final currentRow = max(
      0,
      rows.indexWhere((r) => r.bookmark == null && r.item == current),
    );
    final p = context.palette;
    final here = widget.here;
    final hasBookmarks = {for (final b in _bookmarks) b.under};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${S.readerToc}（${items.where((e) => e.level >= 2).length}）',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
        if (here != null) TocHereBar(here: here, onChanged: _bookmarksChanged),
        if (_tree.depths > 1 || widget.onEdit != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: _tree.depths > 1
                      ? SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                          child: Row(
                            children: [
                              Text(
                                S.tocShowTo,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.inkSoft,
                                ),
                              ),
                              for (final n in [
                                for (var d = 1; d < _tree.depths; d++) d,
                                null,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: ChoiceChip(
                                    label: Text(
                                      n == null
                                          ? S.tocAllLevels
                                          : S.tocLevel(n),
                                    ),
                                    selected:
                                        _shown == n &&
                                        (n != null || _collapsed.isEmpty),
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) =>
                                        setState(() => _showTo(n)),
                                  ),
                                ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                if (widget.onEdit case final edit?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: IconButton(
                      tooltip: S.tocEdit,
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 20,
                        color: p.inkSoft,
                      ),
                      onPressed: edit,
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              ListView.builder(
                itemCount: rows.length,
                itemExtentBuilder: (k, _) =>
                    k < rows.length ? _extentOf(rows[k]) : _itemExtent,
                controller: _scroll,
                itemBuilder: (context, k) {
                  final row = rows[k];
                  final b = row.bookmark;
                  if (b != null) return _bookmarkRow(b, row.item, p);
                  final i = row.item;
                  final item = items[i];
                  final depth = _tree.depth[i];
                  final folded = _collapsed.contains(i);
                  final foldable =
                      _tree.hasChildren[i] || hasBookmarks.contains(i);
                  final hereRow = i == current;
                  final open = foldable && !folded;
                  final g = guides[guideOf[i]!];
                  return Semantics(
                    selected: hereRow,
                    child: InkWell(
                      onTap: () => Navigator.pop(context, item.target),
                      child: CustomPaint(
                        painter: _TocGuides(
                          dotX: _dotX(depth),
                          lineXs: {
                            for (final e in g.entries) _dotX(e.key): e.value,
                          },
                          // 展开着、下一级露在下面：从圆点往下接上竖线
                          down: open,
                          dot: hereRow ? p.accent : p.inkSoft,
                          line: p.hairline,
                          wash: hereRow ? p.accentWash : null,
                        ),
                        child: Padding(
                          padding: EdgeInsets.only(left: _dotX(depth) + 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  // 各级同样的字号、字重：层级靠缩进和竖线区分
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: hereRow ? p.accent : p.ink,
                                  ),
                                ),
                              ),
                              _pageText(item.page, p, here: hereRow),
                              if (foldable)
                                IconButton(
                                  tooltip: folded ? S.tocExpand : S.tocCollapse,
                                  icon: Icon(
                                    folded
                                        ? Icons.chevron_right_rounded
                                        : Icons.expand_more_rounded,
                                    color: p.inkSoft,
                                  ),
                                  onPressed: () => _toggle(i),
                                )
                              else
                                const SizedBox(width: 48),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              Positioned(
                right: 14,
                bottom: 14,
                child: IgnorePointer(
                  ignoring: !_midway,
                  child: AnimatedOpacity(
                    opacity: _midway ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: _JumpPill(
                      onTop: () => _jump(0),
                      onCurrent: () => _jump(
                        _offsetOf(rows, currentRow) - widget.height * 0.3,
                      ),
                      onBottom: () => _jump(double.infinity),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pageText(int? page, Palette p, {bool here = false}) => SizedBox(
    width: 44,
    child: page == null
        ? null
        : Text(
            '$page',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              color: here ? p.accent : p.inkFaint,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
  );

  Widget _bookmarkRow(TocBookmark b, int item, Palette p) {
    final depth = item < 0 ? 0 : _tree.depth[item] + 1;
    final x = _dotX(depth);
    // 定高占满这一行：Dismissible 里面是个 Stack，会把子组件放松成内容的高度，
    // 竖线只画到文字那么高，相邻两个书签之间就断开、空出一截
    final row = SizedBox(
      width: double.infinity,
      height: _bookmarkExtent,
      child: InkWell(
        onTap: () => Navigator.pop(context, b),
        child: CustomPaint(
          painter: _TocGuides(
            dotX: x,
            lineXs: item < 0
                ? const {}
                : {
                    for (final a in [item, ..._tree.ancestors(item)])
                      _dotX(_tree.depth[a]): false,
                  },
            down: false,
            dot: const Color(0x00000000),
            line: p.hairline,
          ),
          child: Padding(
            padding: EdgeInsets.only(left: x - 7),
            child: Row(
              children: [
                Icon(Icons.bookmark_rounded, size: 16, color: b.color),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    b.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: p.inkSoft),
                  ),
                ),
                _pageText(b.page, p),
                const SizedBox(width: 48),
              ],
            ),
          ),
        ),
      ),
    );
    final delete = widget.onDeleteBookmark;
    if (delete == null) return row;
    return Dismissible(
      key: ValueKey('bookmark-${b.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: const Color(0x1FC2483A),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Text(
          S.tocDeleteBookmark,
          style: const TextStyle(color: Color(0xFFC2483A)),
        ),
      ),
      onDismissed: (_) {
        setState(() {
          _bookmarks = [
            for (final e in _bookmarks)
              if (e.id != b.id) e,
          ];
        });
        unawaited(delete(b));
      },
      child: row,
    );
  }
}

/// 目录顶上"当前读到"那一行：读到哪一章、第几页，右边"添加书签 / 移除书签"。
class TocHereBar extends StatefulWidget {
  const TocHereBar({super.key, required this.here, this.onChanged});

  final TocHere here;

  /// 加了 / 移除了书签：改完后的全部书签、这一页现在有没有书签
  final void Function(List<TocBookmark> bookmarks, bool marked)? onChanged;

  @override
  State<TocHereBar> createState() => _TocHereBarState();
}

class _TocHereBarState extends State<TocHereBar> {
  late bool _marked = widget.here.marked;
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    final list = await widget.here.onToggle();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (list != null) _marked = !_marked;
    });
    if (list != null) widget.onChanged?.call(list, _marked);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final here = widget.here;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        decoration: BoxDecoration(
          color: p.accentWash,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    S.tocReadingAt,
                    style: TextStyle(fontSize: 11.5, color: p.inkSoft),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    here.page == null
                        ? here.title
                        : '${here.title} · ${S.tocPageOf(here.page!)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.accent),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: _busy ? null : _toggle,
              icon: Icon(
                _marked
                    ? Icons.bookmark_remove_outlined
                    : Icons.bookmark_add_outlined,
                size: 19,
              ),
              label: Text(_marked ? S.tocRemoveBookmark : S.tocAddBookmark),
            ),
          ],
        ),
      ),
    );
  }
}

/// 页面右上角那条书签（PDF 页面上盖一层用；TXT、EPUB 的画在页面里，见 [paintBookmarkRibbon]）
class BookmarkRibbon extends StatelessWidget {
  const BookmarkRibbon({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(36, 40), painter: _RibbonPainter(color));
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

/// 目录滚到中间时右下角的小胶囊：顶部 · 当前 · 底部
class _JumpPill extends StatelessWidget {
  const _JumpPill({
    required this.onTop,
    required this.onCurrent,
    required this.onBottom,
  });

  final VoidCallback onTop;
  final VoidCallback onCurrent;
  final VoidCallback onBottom;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget button(String label, IconData icon, VoidCallback onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: p.inkSoft),
            const SizedBox(width: 3),
            Text(label, style: TextStyle(fontSize: 12.5, color: p.ink)),
          ],
        ),
      ),
    );
    return Material(
      color: p.surface,
      elevation: 3,
      shadowColor: const Color(0x33000000),
      shape: StadiumBorder(side: BorderSide(color: p.hairline, width: 0.6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            button(S.tocToTop, Icons.vertical_align_top_rounded, onTop),
            button(S.tocToCurrent, Icons.my_location_rounded, onCurrent),
            button(
              S.tocToBottom,
              Icons.vertical_align_bottom_rounded,
              onBottom,
            ),
          ],
        ),
      ),
    );
  }
}

/// 目录一行前面的小圆点和竖线：[lineXs] 是各个上一级的竖线位置（值为 true 时这一支到这一行为止，只画上半截多一点）
class _TocGuides extends CustomPainter {
  _TocGuides({
    required this.dotX,
    required this.lineXs,
    required this.down,
    required this.dot,
    required this.line,
    this.wash,
  });

  final double dotX;
  final Map<double, bool> lineXs;
  final bool down;
  final Color dot;
  final Color line;
  final Color? wash;

  static const _r = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    if (wash case final w?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(dotX - 10, 4, size.width - 6, size.height - 4),
          const Radius.circular(6),
        ),
        Paint()..color = w,
      );
    }
    final pen = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (final MapEntry(key: x, value: end) in lineXs.entries) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, end ? midY + 8 : size.height),
        pen,
      );
    }
    if (down) {
      canvas.drawLine(
        Offset(dotX, midY + _r + 4),
        Offset(dotX, size.height),
        pen,
      );
    }
    canvas.drawCircle(Offset(dotX, midY), _r, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_TocGuides old) =>
      old.dotX != dotX ||
      old.down != down ||
      old.dot != dot ||
      old.line != line ||
      old.wash != wash ||
      old.lineXs.length != lineXs.length ||
      old.lineXs.entries.any((e) => lineXs[e.key] != e.value);
}

/// 弹出目录面板；[child] 通常是 [TocList]，也可以是"目录生成中"的进度。
Future<T?> showTocSheet<T>(
  BuildContext context,
  Widget Function(BuildContext, double height) child,
) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  builder: (ctx) {
    final height = MediaQuery.sizeOf(ctx).height * 0.75;
    return SizedBox(height: height, child: child(ctx, height));
  },
);
