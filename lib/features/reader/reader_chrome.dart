import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/book_repository.dart';
import '../ai/ai_entries.dart' show AiMark;
import '../tts/headphones_icon.dart';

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
  const TocItem(this.title, this.level, this.target);

  final String title;

  /// 1 = 卷 / 部，2 = 章，3 及以上 = 更深的小节
  final int level;

  /// 点击后跳转的目标（由阅读页解释）
  final T target;
}

/// 目录列表：分级显示（每项前一个小圆点，下一级挂在一条细竖线上），有下一级的项可以折叠 / 展开，
/// 顶上可以一键"显示到第几级"；高亮当前章节（它被折起来时高亮露在外面的上一级）、打开时滚到当前章节。
/// 点击后返回该项的 [TocItem.target]。
class TocList<T> extends StatefulWidget {
  const TocList({
    super.key,
    required this.items,
    required this.current,
    required this.height,
    this.savedLevel,
    this.onLevel,
  });

  final List<TocItem<T>> items;

  /// 当前所在的那一项（下标）
  final int current;
  final double height;

  /// 上次一键选的"显示到第几级"（0 是全部；null 是没选过，按目录长短给默认）
  final int? savedLevel;

  /// 一键选了显示到第几级（0 是全部）：阅读页记下来，下次打开目录还是这样
  final ValueChanged<int>? onLevel;

  @override
  State<TocList<T>> createState() => _TocListState<T>();
}

/// 这本书的目录上次显示到第几级（0 是全部；没选过是 null）
Future<int?> loadTocLevel(BookRepository repo, String bookId) async =>
    int.tryParse(await repo.getSetting(_tocLevelKey(bookId)) ?? '');

Future<void> saveTocLevel(BookRepository repo, String bookId, int level) =>
    repo.setSetting(_tocLevelKey(bookId), '$level');

String _tocLevelKey(String bookId) => 'toc.level.$bookId';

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

class _TocListState<T> extends State<TocList<T>> {
  late final _tree = TocTree([for (final e in widget.items) e.level]);
  late Set<int> _collapsed = {};

  /// 一键选的层级（null：自己展开折叠过，或者"全部"）
  int? _shown;

  static const _itemExtent = 46.0;

  /// 每深一层缩进多少；第 d 层的小圆点在 [_dotX]
  static const _indent = 18.0;
  static double _dotX(int depth) => 22.0 + _indent * min(depth, 4);

  @override
  void initState() {
    super.initState();
    final saved = widget.savedLevel;
    if (saved != null) {
      if (saved > 0 && saved < _tree.depths) _showTo(saved);
    } else if (_tree.depths >= 3 && widget.items.length > 200) {
      // 目录很长、层级多时（三层以上、两百项以上），一开始只展开当前章节所在的那一支
      _showTo(2);
    }
  }

  void _showTo(int? n) {
    _shown = n;
    _collapsed = n == null ? {} : _tree.collapsedAt(n);
    // 当前章节所在的那一支展开（不然找不到自己读到哪了）
    if (widget.items.isNotEmpty && n != null) {
      final c = widget.current.clamp(0, widget.items.length - 1);
      for (final a in _tree.ancestors(c)) {
        if (_tree.depth[a] < n - 1) _collapsed.remove(a);
      }
    }
  }

  void _toggle(int i) => setState(() {
    _shown = null;
    if (!_collapsed.remove(i)) _collapsed.add(i);
  });

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final visible = _tree.visible(_collapsed);
    final guides = _tree.guides(visible);
    // 当前章节被折起来了：高亮露在外面的那一级
    var current = items.isEmpty
        ? -1
        : widget.current.clamp(0, items.length - 1);
    if (current >= 0 && !visible.contains(current)) {
      current = _tree
          .ancestors(current)
          .firstWhere(visible.contains, orElse: () => -1);
    }
    final at = max(0, visible.indexOf(current));
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            '${S.readerToc}（${items.where((e) => e.level >= 2).length}）',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (_tree.depths > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Text(
                  S.tocShowTo,
                  style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                ),
                for (final n in [
                  for (var d = 1; d < _tree.depths; d++) d,
                  null,
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text(n == null ? S.tocAllLevels : S.tocLevel(n)),
                      selected:
                          _shown == n && (n != null || _collapsed.isEmpty),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _showTo(n));
                        widget.onLevel?.call(n ?? 0);
                      },
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: visible.length,
            itemExtent: _itemExtent,
            controller: ScrollController(
              initialScrollOffset: max(
                0,
                at * _itemExtent - widget.height * 0.3,
              ),
            ),
            itemBuilder: (context, k) {
              final i = visible[k];
              final item = items[i];
              final depth = _tree.depth[i];
              final top = depth == 0 && _tree.depths > 1;
              final folded = _collapsed.contains(i);
              final here = i == current;
              final open = _tree.hasChildren[i] && !folded;
              return Semantics(
                selected: here,
                child: InkWell(
                  onTap: () => Navigator.pop(context, item.target),
                  child: CustomPaint(
                    painter: _TocGuides(
                      dotX: _dotX(depth),
                      lineXs: {
                        for (final e in guides[k].entries)
                          _dotX(e.key): e.value,
                      },
                      // 展开着、下一级露在下面：从圆点往下接上竖线
                      down: open,
                      dot: here ? p.accent : p.inkSoft,
                      line: p.hairline,
                      wash: here ? p.accentWash : null,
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
                              style: TextStyle(
                                fontSize: top ? 15 : 14,
                                fontWeight: top ? AppWeights.semibold : null,
                                color: here ? p.accent : p.ink,
                              ),
                            ),
                          ),
                          if (_tree.hasChildren[i])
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
        ),
      ],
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
