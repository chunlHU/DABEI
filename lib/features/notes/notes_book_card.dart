import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/book_repository.dart' show ShelfItem;
import '../../data/providers.dart';
import '../bookshelf/book_covers.dart' show ShelfCover;
import '../bookshelf/widgets/book_cover.dart';
import '../stats/reading_stats.dart';
import 'notes_grouping.dart';

/// 每本书读了多久（毫秒），笔记页的书卡上显示
final readingMsByBookProvider = Provider<Map<String, int>>((ref) {
  final sessions = ref.watch(readingSessionsProvider).value ?? const [];
  final out = <String, int>{};
  for (final s in sessions) {
    out[s.bookId] = (out[s.bookId] ?? 0) + s.durationMs;
  }
  return out;
});

/// 书架上的书按 id（书卡上取封面、进度）
final shelfByIdProvider = Provider<Map<String, ShelfItem>>((ref) {
  final shelf = ref.watch(shelfProvider).value ?? const <ShelfItem>[];
  return {for (final i in shelf) i.book.id: i};
});

/// 笔记页按书分组时一本书的卡片头（参考微信读书的笔记本）：左边封面，右边书名、作者、
/// 共几条笔记（想法 / 划线 / 摘录各几条）、在读百分之几、读了多久。
/// 点一下在当前页面展开 / 收起这本书的笔记，和设置页的折叠卡片一样的样式（外框由笔记页画）。
class NotesBookHeader extends ConsumerWidget {
  const NotesBookHeader({
    super.key,
    required this.section,
    required this.open,
    required this.onToggle,
    required this.selecting,
    required this.allSelected,
    required this.onSelectAll,
    required this.onExport,
  });

  final NoteSection section;
  final bool open;
  final VoidCallback onToggle;
  final bool selecting;
  final bool allSelected;
  final VoidCallback onSelectAll;
  final VoidCallback onExport;

  /// 封面的宽高
  static const coverWidth = 52.0;
  static const coverHeight = 74.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final item = ref.watch(shelfByIdProvider.select((m) => m[section.key]));
    final ms = ref.watch(
      readingMsByBookProvider.select((m) => m[section.key] ?? 0),
    );
    final book = section.items.first.book;
    final gone = book == null || book.deletedAt != null;
    final kinds = noteKindsOf(section.items);
    final counts = [
      if (kinds.thoughts > 0) S.notesKindThought(kinds.thoughts),
      if (kinds.marks > 0) S.notesKindMark(kinds.marks),
      if (kinds.excerpts > 0) S.notesKindExcerpt(kinds.excerpts),
    ];
    final percent = item?.percent;
    final status = [
      if (!gone)
        percent == null
            ? S.notesBookUnread
            : percent >= 0.995
            ? S.notesBookFinished
            : S.notesBookReading((percent * 100).floor()),
      if (ms >= 60000) S.notesBookTime(formatReadingTime(ms)),
    ];
    final small = TextStyle(fontSize: 11.5, height: 1.4, color: p.inkFaint);
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
          // 和封面一样高；字放大了（系统字号大）时跟着字长高，封面靠上
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: coverWidth,
                    height: coverHeight,
                    child: item != null
                        ? ShelfCover(item: item)
                        : BookCover(
                            title: section.label,
                            author: section.sub,
                            missing: gone,
                            seed: section.key,
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: coverHeight),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          section.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: context.titleFont,
                            fontSize: 15,
                            fontWeight: AppWeights.semibold,
                            letterSpacing: 0.4,
                            color: p.ink,
                          ),
                        ),
                        if (section.sub != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            section.sub!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: small,
                          ),
                        ],
                        const Spacer(),
                        const SizedBox(height: 6),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: S.notesBookTotal(section.items.length),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.accent,
                                ),
                              ),
                              if (counts.isNotEmpty)
                                TextSpan(text: '  ${counts.join(' · ')}'),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                        if (status.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            status.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: small.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (selecting)
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: TextButton(
                      onPressed: onSelectAll,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(
                        allSelected ? S.notesUnselectBook : S.notesSelectBook,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  )
                else
                  Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: S.mdExportBook,
                        visualDensity: VisualDensity.compact,
                        onPressed: onExport,
                        icon: Icon(
                          Icons.ios_share_rounded,
                          size: 17,
                          color: p.inkFaint,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 8, bottom: 2),
                        child: AnimatedRotation(
                          turns: open ? 0.5 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(
                            Icons.expand_more_rounded,
                            size: 20,
                            color: p.inkFaint,
                          ),
                        ),
                      ),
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
