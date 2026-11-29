import 'dart:math';

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/book_repository.dart';
import '../notes/note_repository.dart';
import 'book_open.dart';
import 'shelf_prefs.dart';
import 'shelf_views.dart' show coverOf;

/// 卡片的样子，算位置用（单独拿出来方便测试）。
///
/// [rel] 是这张卡相对最上面那张的位置：0 是最上面，1、2 是压在下面的（往右错开、缩小一点），
/// 负数是已经滑走的（往左飞出去）。拖动时 [rel] 连续变化，所以卡片跟着手指平滑地挪。
({double dx, double scale, double opacity, double turn}) cardPose(
  double rel,
  double width,
) {
  const peek = 7.0;
  if (rel < 0) {
    // 往左滑走：整张移出去，稍微转一点
    return (dx: rel * width * 1.08, scale: 1, opacity: 1, turn: rel * 0.035);
  }
  return (
    dx: rel * peek,
    scale: 1 - rel * 0.07,
    opacity: (3 - rel).clamp(0.0, 1.0),
    turn: 0,
  );
}

/// 在读区的卡片堆叠样式：最近在读的书叠成一叠，最上面是最近打开的那本；
/// 往左滑看前一本，往右滑回来。卡片上是封面、书名、作者、进度和笔记数，点一下打开。
class ReadingCards extends StatefulWidget {
  const ReadingCards({
    super.key,
    required this.items,
    required this.scope,
    required this.onTap,
    this.empty,
  });

  /// 在读区的书（从旧到新，和书脊样式一样的顺序）
  final List<ShelfItem> items;
  final ReadingScope scope;
  final void Function(ShelfItem item, BookOrigin? origin) onTap;

  /// 没有书时显示的
  final Widget? empty;

  @override
  State<ReadingCards> createState() => _ReadingCardsState();
}

class _ReadingCardsState extends State<ReadingCards>
    with SingleTickerProviderStateMixin {
  /// 最上面是第几张（可以是小数：拖到一半）
  late final AnimationController _pos = AnimationController.unbounded(
    vsync: this,
  );
  final _coverKey = GlobalKey();
  double _width = 1;

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 380,
    ratio: 0.9,
  );

  /// 最近打开的在最前面
  List<ShelfItem> get _cards => widget.items.reversed.toList();

  @override
  void didUpdateWidget(ReadingCards old) {
    super.didUpdateWidget(old);
    final before = [for (final i in old.items) i.book.id].join('|');
    final now = [for (final i in widget.items) i.book.id].join('|');
    // 换了书（刚读过一本、换了范围）：回到最上面那本
    if (before != now) {
      _pos
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  int get _top => _pos.value.round().clamp(0, max(0, widget.items.length - 1));

  void _dragUpdate(DragUpdateDetails d) {
    final n = widget.items.length;
    var delta = -d.delta.dx / _width;
    final v = _pos.value;
    // 第一张往右、最后一张往左拉不动（有阻力）
    if ((v <= 0 && delta < 0) || (v >= n - 1 && delta > 0)) delta *= 0.25;
    _pos.value = v + delta;
  }

  void _dragEnd(DragEndDetails d) {
    final n = widget.items.length;
    final vx = d.velocity.pixelsPerSecond.dx;
    var target = _pos.value.round();
    if (vx.abs() > 300) {
      // 快速一划：至少换一张
      target = vx < 0 ? _pos.value.floor() + 1 : _pos.value.ceil() - 1;
    }
    target = target.clamp(0, max(0, n - 1));
    _pos.animateWith(
      SpringSimulation(
        _spring,
        _pos.value,
        target.toDouble(),
        -vx / _width,
        tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
      ),
    );
  }

  void _open() {
    final cards = _cards;
    if (cards.isEmpty) return;
    final it = cards[_top];
    final c = _coverKey.currentContext;
    widget.onTap(it, c == null ? null : BookOrigin.of(c, coverOf(it)));
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards;
    if (cards.isEmpty) return widget.empty ?? const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, c) {
        _width = max(1, c.maxWidth);
        final cardWidth = c.maxWidth - 16;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _open,
          onHorizontalDragUpdate: cards.length > 1 ? _dragUpdate : null,
          onHorizontalDragEnd: cards.length > 1 ? _dragEnd : null,
          child: AnimatedBuilder(
            animation: _pos,
            builder: (context, _) {
              final pos = _pos.value;
              final top = _top;
              // 压在下面的先画，滑走的最后画（在最上面飞出去）
              final shown = [
                for (var k = 0; k < cards.length; k++)
                  if (k - pos > -1.2 && k - pos < 3) k,
              ]..sort((a, b) => (b - pos).compareTo(a - pos));
              final flying = shown.where((k) => k - pos < 0).toList();
              final order = [
                ...shown.where((k) => k - pos >= 0),
                ...flying.reversed,
              ];
              // 滑走的卡片只在在读区里飞出去，不盖到左边的书架语录上（上下不裁，留着影子）
              return ClipRect(
                clipper: const _SideClip(),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final k in order)
                      _placed(
                        cards[k],
                        cardPose(k - pos, c.maxWidth),
                        cardWidth,
                        c.maxHeight,
                        index: k,
                        count: cards.length,
                        coverKey: k == top ? _coverKey : null,
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _placed(
    ShelfItem it,
    ({double dx, double scale, double opacity, double turn}) pose,
    double width,
    double height, {
    required int index,
    required int count,
    GlobalKey? coverKey,
  }) => Positioned(
    key: ValueKey(it.book.id),
    left: 0,
    top: 0,
    width: width,
    height: height,
    child: Opacity(
      opacity: pose.opacity,
      child: Transform(
        alignment: Alignment.centerRight,
        transform: Matrix4.identity()
          ..translateByDouble(pose.dx, 0, 0, 1)
          ..rotateZ(pose.turn)
          ..scaleByDouble(pose.scale, pose.scale, 1, 1),
        child: ReadingCard(
          item: it,
          label:
              '${S.readingScopeTitles[widget.scope.index]}  '
              '${index + 1}/$count',
          coverKey: coverKey,
        ),
      ),
    ),
  );
}

/// 一张卡片：左上封面，右边书名、作者、第几本；下面进度条、进度和笔记数
class ReadingCard extends ConsumerWidget {
  const ReadingCard({
    super.key,
    required this.item,
    required this.label,
    this.coverKey,
  });

  final ShelfItem item;
  final String label;
  final GlobalKey? coverKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final book = item.book;
    final notes = ref.watch(bookNotesProvider(book.id)).value?.length ?? 0;
    final pct = item.percent;
    final small = TextStyle(
      fontSize: 10.5,
      color: p.inkSoft,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.hairline, width: hairlineWidth),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(9, 9, 9, 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 0.7,
                  child: KeyedSubtree(key: coverKey, child: coverOf(item)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: context.titleFont,
                          fontSize: 12.5,
                          height: 1.35,
                          color: p.ink,
                        ),
                      ),
                      if ((book.author ?? '').isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          book.author!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: p.inkSoft),
                        ),
                      ],
                      const Spacer(),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 0.3,
                          color: p.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: (pct ?? 0).clamp(0.0, 1.0),
              minHeight: 3,
              backgroundColor: p.hairline,
              color: p.accentSoft,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  pct == null
                      ? S.shelfUnread
                      : S.shelfProgress((pct * 100).floor()),
                  maxLines: 1,
                  style: small,
                ),
              ),
              Icon(Icons.edit_note_rounded, size: 14, color: p.inkFaint),
              const SizedBox(width: 2),
              Text('$notes', style: small),
            ],
          ),
        ],
      ),
    );
  }
}

/// 只裁左右
class _SideClip extends CustomClipper<Rect> {
  const _SideClip();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-2, -24, size.width + 2, size.height + 24);

  @override
  bool shouldReclip(_SideClip oldClipper) => false;
}
