import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/pills.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../platform/import_channel.dart';
import '../settings/my_profile.dart';
import 'book_covers.dart';
import 'book_open.dart';
import 'motto_background.dart';
import 'reading_cards.dart';
import 'shelf_glance.dart';
import 'shelf_grouping.dart';
import 'shelf_prefs.dart';
import 'widgets/book_cover.dart';

// 书架的两种视图：网格（封面）和列表。
// 第一排两种视图一样：左边是书架语录（一句话、小头像、书架小宠物），右边是在读区（书脊，往右排）。
// 下面每一排的高度固定：列表一排 [listRowHeight]，网格一排是列表的两排（或一排，设置里选），
// 所以两种视图切换时，每排下面的细线位置不变。

typedef ShelfTap = void Function(ShelfItem item, BookOrigin? origin);

/// 两种视图共用的东西
class ShelfViewArgs {
  const ShelfViewArgs({
    required this.sections,
    required this.reading,
    required this.scope,
    required this.motto,
    required this.gridRow,
    this.readingStyle = ReadingStyle.spines,
    required this.onTap,
    required this.onLongPress,
    required this.onEditMotto,
    this.selected,
    this.emptyText,
    this.collapsed = const {},
    this.onToggleSection,
    this.firstRow = true,
  });

  /// 显示第一排（语录、在读区）。平板上从侧栏点了某个状态、标签时不显示：只看这些书
  final bool firstRow;

  final List<ShelfSection> sections;

  /// 在读区的书（从左到右，最近打开的在最右边）
  final List<ShelfItem> reading;
  final ReadingScope scope;
  final ShelfMotto motto;
  final GridRow gridRow;

  /// 在读区的样子：书脊 / 卡片堆叠
  final ReadingStyle readingStyle;

  /// 多选中（null = 没在多选）
  final Set<String>? selected;
  final ShelfTap onTap;
  final void Function(ShelfItem item) onLongPress;
  final VoidCallback onEditMotto;

  /// 没有书可显示时第一排下面的说明（搜索没找到等）
  final String? emptyText;

  /// 折叠起来的组（组的 key）
  final Set<String> collapsed;

  /// 点组标题：折叠 / 展开这一组
  final void Function(String key)? onToggleSection;

  bool isCollapsed(ShelfSection s) => collapsed.contains(s.key);

  bool isSelected(ShelfItem i) => selected?.contains(i.book.id) ?? false;
}

/// 翻书动画用的封面（不带影子）
Widget coverOf(ShelfItem item) => ShelfCover(item: item, shadow: false);

/// 一本书的书脊（在读区、阅读统计）
Widget spineOf(ShelfItem item, {double scale = 1, bool selected = false}) =>
    ShelfSpine(item: item, scale: scale, selected: selected);

const _side = 20.0;

/// 列表视图一排的高度（含下面的细线）
const listRowHeight = 96.0;

/// 第一排两块（书架语录、在读区）的高度
const firstBlockHeight = 128.0;
const _firstTop = 10.0, _firstBottom = 12.0;

/// 组标题的高度
const _headerHeight = 40.0;

/// 每排下面的细线
class _RowLine extends StatelessWidget {
  const _RowLine();

  @override
  Widget build(BuildContext context) => Container(
    height: hairlineWidth,
    margin: const EdgeInsets.symmetric(horizontal: _side),
    color: context.palette.hairline,
  );
}

/// 分组小标题：组名 + 本数；点一下折叠 / 展开这一组（左边一个小箭头，和笔记页的分组一样）
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.section, this.args);

  final ShelfSection section;
  final ShelfViewArgs args;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final collapsed = args.isCollapsed(section);
    final toggle = args.onToggleSection;
    return Semantics(
      button: toggle != null,
      expanded: !collapsed,
      child: InkWell(
        onTap: toggle == null ? null : () => toggle(section.key),
        child: SizedBox(
          height: _headerHeight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_side - 2, 0, _side, 6),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: collapsed ? -0.25 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: p.inkFaint,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: builtinLabel(section.label),
                            style: TextStyle(
                              fontFamily: context.titleFont,
                              fontSize: 14,
                              letterSpacing: 0.5,
                              color: p.ink,
                            ),
                          ),
                          TextSpan(
                            text: '  ${section.items.length}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.inkFaint,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- 第一排 ----------------

/// 第一排：左边书架语录，右边在读区；两种视图一样。
/// 平板横着放、地方够宽时语录和在读区窄一些，右边再放两张小卡：今天读了多久、连续读了几天
class _FirstRow extends StatelessWidget {
  const _FirstRow({required this.args});

  final ShelfViewArgs args;

  static const height =
      _firstTop + firstBlockHeight + _firstBottom + hairlineWidth;

  /// 这么宽（页面这一栏）才放得下四块
  static const wideWidth = 880.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => _build(
      context,
      wide: isTabletLayout(context) && c.maxWidth >= wideWidth,
    ),
  );

  Widget _build(BuildContext context, {required bool wide}) => SizedBox(
    height: height,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _side,
            _firstTop,
            _side,
            _firstBottom,
          ),
          child: SizedBox(
            height: firstBlockHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: wide ? 5 : 1,
                  child: MottoBlock(motto: args.motto, onTap: args.onEditMotto),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: wide ? 5 : 1,
                  child: switch (args.readingStyle) {
                    ReadingStyle.spines => ReadingNow(
                      items: args.reading,
                      scope: args.scope,
                      onTap: args.onTap,
                    ),
                    // 没有书时和书脊样式一样显示说明
                    ReadingStyle.cards => ReadingCards(
                      items: args.reading,
                      scope: args.scope,
                      onTap: args.onTap,
                      empty: ReadingNow(
                        items: const [],
                        scope: args.scope,
                        onTap: args.onTap,
                      ),
                    ),
                  },
                ),
                if (wide) ...[
                  const SizedBox(width: 12),
                  const Expanded(flex: 3, child: TodayGoalCard()),
                  const SizedBox(width: 12),
                  const Expanded(flex: 3, child: StreakCard()),
                ],
              ],
            ),
          ),
        ),
        const _RowLine(),
      ],
    ),
  );
}

/// 书架语录：一块淡淡的背景（素色、纹理或自己的照片，几张时轮流换），左上角是自己写的一句话，
/// 左下角小头像。点一下改语录和背景。
/// 书的总数在页面顶部"书架"后面。
class MottoBlock extends ConsumerWidget {
  const MottoBlock({super.key, required this.motto, required this.onTap});

  final ShelfMotto motto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      button: true,
      label: S.mottoEdit,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: MottoBackdrop(
                background: motto.background,
                photos: motto.photos,
                interval: motto.interval,
                clear: motto.hideText,
                opacity: motto.photoOpacity,
              ),
            ),
            Positioned.fill(
              child: InkWell(
                onTap: onTap,
                child: motto.text.isEmpty
                    ? const SizedBox.expand()
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Text(
                            motto.text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: context.titleFont,
                              fontSize: 13,
                              height: 1.55,
                              letterSpacing: 0.4,
                              color: mottoInk(context, motto.background),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            // 左下角小头像
            if (motto.avatar != null)
              const Positioned(
                left: 12,
                bottom: 10,
                child: IgnorePointer(child: ProfileAvatar(size: 26)),
              ),
          ],
        ),
      ),
    );
  }
}

/// 小头像：圆形色块里一个线条图标
class AvatarDot extends StatelessWidget {
  const AvatarDot({super.key, required this.avatar, this.size = 28});

  final ShelfAvatar avatar;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: avatar.color, shape: BoxShape.circle),
    child: Icon(avatar.icon, size: size * 0.58, color: BookTones.ink),
  );
}

/// 在读区：按打开的先后从左往右排，最近打开的那本在最右边、露出封面，
/// 其余是书脊；书多了可以左右滑（一打开就滑到最右边）。读完的书不在这里。
class ReadingNow extends StatefulWidget {
  const ReadingNow({
    super.key,
    required this.items,
    required this.scope,
    required this.onTap,
  });

  final List<ShelfItem> items;
  final ReadingScope scope;
  final ShelfTap onTap;

  @override
  State<ReadingNow> createState() => _ReadingNowState();
}

class _ReadingNowState extends State<ReadingNow> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _toEnd();
  }

  @override
  void didUpdateWidget(ReadingNow old) {
    super.didUpdateWidget(old);
    final before = [for (final i in old.items) i.book.id];
    final now = [for (final i in widget.items) i.book.id];
    if (before.join() != now.join()) _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = widget.items;
    const label = 26.0, bottom = 0.0;
    return Container(
      decoration: BoxDecoration(
        color: p.accentWash.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border(bottom: BorderSide(color: p.hairline, width: 1.5)),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final room = c.maxHeight - label - bottom - 4;
          final scale = (room / 180).clamp(0.4, 1.0);
          return Stack(
            children: [
              Positioned(
                left: 12,
                top: 8,
                child: Text(
                  S.readingScopeTitles[widget.scope.index],
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.5,
                    color: p.accent,
                  ),
                ),
              ),
              Positioned.fill(
                top: label,
                bottom: bottom,
                child: items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            S.readingScopeEmpty[widget.scope.index],
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.6,
                              color: p.inkFaint,
                            ),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(10, 0, 16, 0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final (i, it) in items.indexed)
                              i == items.length - 1
                                  ? _cover(it, scale)
                                  : _spine(it, scale),
                          ],
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 最近打开的那本：封面（和书脊一样高）
  Widget _cover(ShelfItem it, double scale) {
    final h = BookSpine.heightFor(it.book.title) * scale;
    return Padding(
      padding: const EdgeInsets.only(left: 2, right: 3),
      child: Builder(
        builder: (coverContext) => GestureDetector(
          onTap: () =>
              widget.onTap(it, BookOrigin.of(coverContext, coverOf(it))),
          child: SizedBox(width: h * 0.7, height: h, child: coverOf(it)),
        ),
      ),
    );
  }

  Widget _spine(ShelfItem it, double scale) => Padding(
    padding: const EdgeInsets.only(right: 3),
    child: Builder(
      builder: (spineContext) => GestureDetector(
        onTap: () => widget.onTap(it, BookOrigin.of(spineContext, coverOf(it))),
        child: spineOf(it, scale: scale),
      ),
    ),
  );
}

/// 多选时封面角上的小圆勾
class _Check extends StatelessWidget {
  const _Check({required this.on, this.size = 22});

  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? p.accent : Colors.white.withValues(alpha: 0.85),
        border: Border.all(color: on ? p.accent : p.hairline, width: 1.5),
      ),
      child: on
          ? Icon(Icons.check_rounded, size: size * 0.68, color: Colors.white)
          : null,
    );
  }
}

/// 两种视图共同的骨架：第一排 + 一行行固定高度的内容（组标题、书的排）
class _ShelfList extends StatelessWidget {
  const _ShelfList({required this.args, required this.rows});

  final ShelfViewArgs args;
  final List<Widget Function()> rows;

  @override
  Widget build(BuildContext context) {
    final all = <Widget Function()>[
      if (args.firstRow) () => _FirstRow(args: args),
      if (args.emptyText case final t?)
        () => Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: Text(
              t,
              style: TextStyle(fontSize: 13.5, color: context.palette.inkSoft),
            ),
          ),
        ),
      ...rows,
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: all.length,
      itemBuilder: (context, i) => all[i](),
    );
  }
}

// ---------------- 网格 ----------------

class GridShelf extends StatelessWidget {
  const GridShelf({super.key, required this.args});

  final ShelfViewArgs args;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final two = args.gridRow == GridRow.two;
      final rowH = two ? listRowHeight * 2 : listRowHeight;
      final top = two ? 12.0 : 10.0, bottom = two ? 8.0 : 10.0;
      // 大封面下面有书名和进度
      const text = 6.0 + 17 + 2 + 14;
      final coverH = rowH - hairlineWidth - top - bottom - (two ? text : 0);
      final coverW = coverH * 0.7;
      final gap = two ? 16.0 : 12.0;
      final w = c.maxWidth - _side * 2;
      final cols = ((w + gap) / (coverW + gap)).floor().clamp(2, 12);
      final colW = (w - gap * (cols - 1)) / cols;
      final rows = <Widget Function()>[];
      for (final s in args.sections) {
        if (s.label.isNotEmpty) rows.add(() => _SectionHeader(s, args));
        if (s.label.isNotEmpty && args.isCollapsed(s)) continue;
        for (var i = 0; i < s.items.length; i += cols) {
          final chunk = s.items.sublist(i, min(i + cols, s.items.length));
          rows.add(
            () => SizedBox(
              height: rowH,
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(_side, top, _side, bottom),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var k = 0; k < cols; k++) ...[
                            if (k > 0) SizedBox(width: gap),
                            SizedBox(
                              width: colW,
                              child: k < chunk.length
                                  ? _GridItem(
                                      item: chunk[k],
                                      args: args,
                                      coverW: coverW,
                                      coverH: coverH,
                                      showText: two,
                                    )
                                  : null,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const _RowLine(),
                ],
              ),
            ),
          );
        }
      }
      return _ShelfList(args: args, rows: rows);
    },
  );
}

class _GridItem extends StatefulWidget {
  const _GridItem({
    required this.item,
    required this.args,
    required this.coverW,
    required this.coverH,
    required this.showText,
  });

  final ShelfItem item;
  final ShelfViewArgs args;
  final double coverW;
  final double coverH;
  final bool showText;

  @override
  State<_GridItem> createState() => _GridItemState();
}

class _GridItemState extends State<_GridItem> {
  final _coverKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final item = widget.item;
    final b = item.book;
    final args = widget.args;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        final c = _coverKey.currentContext;
        args.onTap(item, c == null ? null : BookOrigin.of(c, coverOf(item)));
      },
      onLongPress: () => args.onLongPress(item),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            key: _coverKey,
            width: widget.coverW,
            height: widget.coverH,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ShelfCover(item: item),
                if (args.selected != null)
                  Positioned(
                    right: 5,
                    top: 5,
                    child: _Check(
                      on: args.isSelected(item),
                      size: widget.showText ? 22 : 18,
                    ),
                  ),
              ],
            ),
          ),
          if (widget.showText) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 17,
              child: Text(
                b.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: context.titleFont,
                  fontSize: 12.5,
                  height: 1.3,
                  color: p.ink,
                ),
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 14,
              child: Text(
                shelfProgressText(
                  missing: item.missingFile,
                  percent: item.percent,
                ),
                maxLines: 1,
                style: TextStyle(fontSize: 10.5, color: p.inkFaint),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------- 列表 ----------------

class ListShelf extends StatelessWidget {
  const ListShelf({super.key, required this.args});

  final ShelfViewArgs args;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget Function()>[];
    for (final s in args.sections) {
      if (s.label.isNotEmpty) rows.add(() => _SectionHeader(s, args));
      if (s.label.isNotEmpty && args.isCollapsed(s)) continue;
      for (final it in s.items) {
        rows.add(() => _ListItem(item: it, args: args));
      }
    }
    return _ShelfList(args: args, rows: rows);
  }
}

class _ListItem extends StatefulWidget {
  const _ListItem({required this.item, required this.args});

  final ShelfItem item;
  final ShelfViewArgs args;

  @override
  State<_ListItem> createState() => _ListItemState();
}

class _ListItemState extends State<_ListItem> {
  final _coverKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final args = widget.args;
    final b = item.book;
    final p = context.palette;
    final progress = shelfProgressText(
      missing: item.missingFile,
      percent: item.percent,
    );
    final author = b.author?.trim() ?? '';
    return SizedBox(
      height: listRowHeight,
      child: Column(
        children: [
          Expanded(
            child: InkWell(
              onTap: () {
                final c = _coverKey.currentContext;
                args.onTap(
                  item,
                  c == null ? null : BookOrigin.of(c, coverOf(item)),
                );
              },
              onLongPress: () => args.onLongPress(item),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _side),
                child: Row(
                  children: [
                    SizedBox(
                      key: _coverKey,
                      width: 48,
                      height: 68,
                      child: ShelfCover(item: item),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: context.titleFont,
                              fontSize: 15.5,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            author.isEmpty ? progress : '$author · $progress',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                          ),
                        ],
                      ),
                    ),
                    if (args.selected != null)
                      _Check(on: args.isSelected(item))
                    else if (item.percent != null && !item.missingFile)
                      SizedBox(
                        width: 36,
                        child: Center(
                          child: SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(
                              value: item.percent!.clamp(0, 1),
                              strokeWidth: 1.6,
                              backgroundColor: p.hairline,
                              color: p.accentSoft,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const _RowLine(),
        ],
      ),
    );
  }
}

/// 书架语录：改一句话、选小头像（不同步，只存本机）
Future<ShelfMotto?> showMottoSheet(BuildContext context, ShelfMotto current) =>
    showModalBottomSheet<ShelfMotto>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _MottoSheet(current: current),
    );

class _MottoSheet extends ConsumerStatefulWidget {
  const _MottoSheet({required this.current});

  final ShelfMotto current;

  @override
  ConsumerState<_MottoSheet> createState() => _MottoSheetState();
}

class _MottoSheetState extends ConsumerState<_MottoSheet> {
  late ShelfAvatar? _avatar = widget.current.avatar;
  late final _text = TextEditingController(text: widget.current.draft);
  late var _hideText = widget.current.hideText;
  late MottoBackground _bg = widget.current.background;
  late final List<String> _photos = [...widget.current.photos];
  late var _interval = widget.current.interval;
  late var _opacity = widget.current.photoOpacity;

  /// 这次新选的照片（取消、又去掉了时删掉文件）
  final _picked = <String>{};

  Future<void> _pickPhotos() async {
    final toast = Toaster.of(context);
    if (!ImportChannel.supported) {
      unawaited(toast.show(S.profilePhotoUnsupported));
      return;
    }
    final room = ShelfMotto.maxPhotos - _photos.length;
    if (room <= 0) {
      unawaited(toast.show(S.mottoPhotosFull(ShelfMotto.maxPhotos)));
      return;
    }
    try {
      final rels = await ref
          .read(shelfMottoProvider.notifier)
          .pickPhotos(max: room);
      if (rels.isEmpty || !mounted) return;
      _picked.addAll(rels);
      setState(() {
        _photos.addAll(rels);
        _bg = MottoBackground.photo;
      });
    } on Object {
      unawaited(toast.show(S.profilePhotoFailed));
    }
  }

  void _removePhoto(String rel) => setState(() => _photos.remove(rel));

  Widget _swatch(MottoBackground b) {
    final p = context.palette;
    final selected = _bg == b;
    final noPhoto = b == MottoBackground.photo && _photos.isEmpty;
    return Semantics(
      button: true,
      selected: selected,
      label: b.label,
      child: GestureDetector(
        onTap: () {
          if (noPhoto) {
            unawaited(_pickPhotos());
          } else {
            setState(() => _bg = b);
          }
        },
        child: SizedBox(
          width: 58,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 54,
                height: 40,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: selected ? p.accent : p.hairline,
                    width: selected ? 1.6 : hairlineWidth * 1.5,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6.5),
                  child: noPhoto
                      ? Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 18,
                          color: p.inkSoft,
                        )
                      : MottoBackdrop(
                          background: b,
                          photos: _photos,
                          clear: true,
                        ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                b.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? p.accent : p.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 我的图片：选了的几张（点叉去掉）和"添加"；几张时选多久换一张
  Widget _photoRow() {
    final p = context.palette;
    final paths = ref.watch(appPathsProvider);
    Widget tile(Widget child) => Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.hairline, width: hairlineWidth * 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final rel in _photos)
              Stack(
                clipBehavior: Clip.none,
                children: [
                  tile(
                    Image.file(
                      File(paths.abs(rel)),
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                  Positioned(
                    right: -6,
                    top: -6,
                    child: Semantics(
                      button: true,
                      label: S.mottoPhotoRemove,
                      child: GestureDetector(
                        onTap: () => _removePhoto(rel),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: p.ink.withValues(alpha: 0.75),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: p.surface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            if (_photos.length < ShelfMotto.maxPhotos)
              Semantics(
                button: true,
                label: S.mottoPhotoAdd,
                child: GestureDetector(
                  onTap: () => unawaited(_pickPhotos()),
                  child: tile(
                    Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 20,
                      color: p.inkSoft,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_photos.length > 1) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                S.mottoInterval,
                style: TextStyle(fontSize: 13, color: p.inkSoft),
              ),
              for (final s in ShelfMotto.intervals)
                SelectPill(
                  label: S.mottoIntervalName(s),
                  selected: _interval == s,
                  dense: true,
                  onTap: () => setState(() => _interval = s),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// 显示这句话时：照片的透明度
  Widget _opacityRow() {
    final p = context.palette;
    return Row(
      children: [
        Text(S.mottoOpacity, style: TextStyle(fontSize: 13, color: p.inkSoft)),
        Expanded(
          child: Slider(
            value: _opacity,
            min: ShelfMotto.minOpacity,
            label: '${(_opacity * 100).round()}%',
            divisions: 18,
            onChanged: (v) => setState(() => _opacity = v),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '${(_opacity * 100).round()}%',
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 12,
              color: p.inkFaint,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  /// 这次新选、最后没用上的照片删掉
  void _dropUnsaved(List<String> keep) => ref
      .read(shelfMottoProvider.notifier)
      .dropUnsaved(_picked.where((r) => !keep.contains(r)));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // 选了几张照片以后内容变多：屏幕矮时可以滚动
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(S.mottoTitle, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            // 头像：用"我的形象"里的头像，这里只选显示不显示
            Row(
              children: [
                Opacity(
                  opacity: _avatar == null ? 0.35 : 1,
                  child: const ProfileAvatar(size: 34),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    S.mottoShowAvatar,
                    style: TextStyle(fontSize: 14, color: p.ink),
                  ),
                ),
                Switch(
                  value: _avatar != null,
                  onChanged: (v) => setState(
                    () => _avatar = v
                        ? (widget.current.avatar ?? ShelfAvatar.leaf)
                        : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // 背景：几种淡淡的纹理，或者自己的图片
            Text(
              S.mottoBackground,
              style: TextStyle(fontSize: 14, color: p.ink),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 8,
              children: [for (final b in MottoBackgroundX.choices) _swatch(b)],
            ),
            if (_bg == MottoBackground.photo) ...[
              const SizedBox(height: 6),
              Text(
                _hideText ? S.mottoPhotoClearHint : S.mottoPhotoHint,
                style: TextStyle(fontSize: 11.5, color: p.inkFaint),
              ),
              const SizedBox(height: 10),
              _photoRow(),
            ],
            const SizedBox(height: 10),
            // 这句话可以不要：只放一张照片（比如和家人的合照），照片原样显示
            Row(
              children: [
                Expanded(
                  child: Text(
                    S.mottoShowText,
                    style: TextStyle(fontSize: 14, color: p.ink),
                  ),
                ),
                Switch(
                  value: !_hideText,
                  onChanged: (v) => setState(() => _hideText = !v),
                ),
              ],
            ),
            if (!_hideText &&
                _bg == MottoBackground.photo &&
                _photos.isNotEmpty)
              _opacityRow(),
            if (!_hideText)
              TextField(
                controller: _text,
                maxLength: ShelfMotto.maxLength,
                maxLines: 2,
                minLines: 1,
                decoration: InputDecoration(hintText: S.mottoDefault),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() {
                    _avatar = ShelfAvatar.leaf;
                    _text.text = S.mottoDefault;
                    _hideText = false;
                    _bg = MottoBackground.mountain;
                  }),
                  child: Text(S.mottoReset),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    _dropUnsaved(const []);
                    Navigator.pop(context);
                  },
                  child: Text(S.cancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    // 没照片了就不算"我的图片"：退回远山
                    final usePhoto =
                        _bg == MottoBackground.photo && _photos.isNotEmpty;
                    final photos = usePhoto ? _photos : const <String>[];
                    _dropUnsaved(photos);
                    Navigator.pop(
                      context,
                      ShelfMotto(
                        avatar: _avatar,
                        text: _text.text,
                        // 把字删空了也当成不要这句话
                        hideText: _hideText || _text.text.trim().isEmpty,
                        background: _bg == MottoBackground.photo && !usePhoto
                            ? MottoBackground.mountain
                            : _bg,
                        photos: photos,
                        interval: _interval,
                        photoOpacity: _opacity,
                      ),
                    );
                  },
                  child: Text(S.confirm),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
