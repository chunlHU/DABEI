import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../ai/ai_entries.dart';
import 'library_catalog.dart';

/// 书库：大备读书精排的公版书。第一本是推荐（大卡片），下面是全部书目（封面网格）；
/// 点开看简介，"加入书架"后直接打开。还没上架的书显示"即将上架"。
class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(libraryCatalogProvider).value ?? const [];
    final featured = books.where((b) => b.available).firstOrNull;
    return Scaffold(
      // AI 书房助手：和书架、笔记页一样在右下角
      floatingActionButton: const AiFab(),
      appBar: AppBar(
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(S.libraryTitle),
            const SizedBox(width: 8),
            Text(S.librarySubtitle, style: titleCountStyle(context)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 88),
        children: [
          Text(
            S.libraryIntro,
            style: TextStyle(
              fontSize: 13,
              height: 1.6,
              color: context.palette.inkSoft,
            ),
          ),
          if (featured != null) ...[
            _SectionLabel(S.libraryFeatured),
            _FeaturedCard(book: featured),
          ],
          if (books.isNotEmpty) ...[
            _SectionLabel(S.libraryAll),
            LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth > 560 ? 5 : 3;
                const gap = 16.0;
                final w = (c.maxWidth - gap * (cols - 1)) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: 20,
                  children: [
                    for (final b in books)
                      SizedBox(
                        width: w,
                        child: _CoverTile(book: b),
                      ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 28),
          Center(
            child: Text(
              S.libraryMore,
              style: TextStyle(fontSize: 12, color: context.palette.inkFaint),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 12),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        letterSpacing: 1,
        fontWeight: AppWeights.semibold,
        color: context.palette.inkSoft,
      ),
    ),
  );
}

/// 书的封面：圆一点的角、左边一道书脊的高光、淡淡的投影
class LibraryCover extends StatelessWidget {
  const LibraryCover({super.key, required this.book, this.width});

  final LibraryBook book;
  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: AspectRatio(
      aspectRatio: 2 / 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(book.coverAsset, fit: BoxFit.cover),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0x33FFFFFF),
                      Color(0x00FFFFFF),
                      Color(0x14000000),
                      Color(0x00000000),
                    ],
                    stops: [0, 0.035, 0.06, 0.12],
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

class _FeaturedCard extends ConsumerWidget {
  const _FeaturedCard({required this.book});

  final LibraryBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.palette;
    return Material(
      color: pal.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showLibraryBook(context, book),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.hairline, width: hairlineWidth),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LibraryCover(book: book, width: 104),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      style: TextStyle(
                        fontSize: 21,
                        letterSpacing: 2,
                        fontWeight: AppWeights.semibold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [book.author, ?book.era].join(' · '),
                      style: TextStyle(fontSize: 13, color: pal.inkSoft),
                    ),
                    if (book.extent != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        book.extent!,
                        style: TextStyle(fontSize: 12, color: pal.inkFaint),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      book.intro,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: pal.inkSoft,
                      ),
                    ),
                    const SizedBox(height: 12),
                    LibraryBookButton(book: book, compact: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverTile extends ConsumerWidget {
  const _CoverTile({required this.book});

  final LibraryBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.palette;
    final onShelf = ref.watch(libraryShelfIdProvider(book)) != null;
    final badge = !book.available
        ? S.librarySoon
        : onShelf
        ? S.libraryOnShelf
        : null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showLibraryBook(context, book),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Opacity(
                opacity: book.available ? 1 : 0.8,
                child: LibraryCover(book: book),
              ),
              if (badge != null)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xCC000000),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            book.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14),
          ),
          Text(
            book.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: pal.inkFaint),
          ),
        ],
      ),
    );
  }
}

/// 书的详情：封面、简介、这一版的特点、加入书架
Future<void> showLibraryBook(BuildContext context, LibraryBook book) =>
    showSheet<void>(
      context,
      useSafeArea: true,
      builder: (_) => _BookSheet(book: book),
    );

class _BookSheet extends StatelessWidget {
  const _BookSheet({required this.book});

  final LibraryBook book;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                LibraryCover(book: book, width: 96),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        style: TextStyle(
                          fontSize: 22,
                          letterSpacing: 2,
                          fontWeight: AppWeights.semibold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [book.author, ?book.era].join(' · '),
                        style: TextStyle(fontSize: 13.5, color: pal.inkSoft),
                      ),
                      if (book.extent != null)
                        Text(
                          book.extent!,
                          style: TextStyle(fontSize: 12.5, color: pal.inkFaint),
                        ),
                      if (book.tags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final t in book.tags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: pal.accentWash,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  t,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: pal.accent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              book.intro,
              style: const TextStyle(fontSize: 14.5, height: 1.75),
            ),
            if (book.highlights.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                S.libraryEdition,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: AppWeights.semibold,
                  color: pal.inkSoft,
                ),
              ),
              const SizedBox(height: 6),
              for (final h in book.highlights)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '· $h',
                    style: TextStyle(fontSize: 13, color: pal.inkSoft),
                  ),
                ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: LibraryBookButton(book: book, closeSheet: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// 加入书架 / 继续阅读 / 即将上架
class LibraryBookButton extends ConsumerStatefulWidget {
  const LibraryBookButton({
    super.key,
    required this.book,
    this.compact = false,
    this.closeSheet = false,
  });

  final LibraryBook book;
  final bool compact;

  /// 在详情面板里：打开书之前先收起面板
  final bool closeSheet;

  @override
  ConsumerState<LibraryBookButton> createState() => _LibraryBookButtonState();
}

class _LibraryBookButtonState extends ConsumerState<LibraryBookButton> {
  bool _adding = false;

  Future<void> _open(String id) async {
    final router = GoRouter.of(context);
    if (widget.closeSheet) Navigator.of(context).pop();
    await router.push(AppRoutes.reader(id));
  }

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      final id = await ref.read(libraryAdderProvider)(widget.book);
      if (!mounted) return;
      unawaited(showToast(context, S.libraryAdded(widget.book.title)));
      await _open(id);
    } catch (e) {
      if (mounted) unawaited(showToast(context, S.libraryAddFailed));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final id = ref.watch(libraryShelfIdProvider(book));
    final style = widget.compact
        ? FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 16),
          )
        : null;
    if (!book.available) {
      return FilledButton(
        style: style,
        onPressed: null,
        child: Text(S.librarySoon),
      );
    }
    if (id != null) {
      return FilledButton.tonal(
        style: style,
        onPressed: () => unawaited(_open(id)),
        child: Text(S.libraryRead),
      );
    }
    return FilledButton(
      style: style,
      onPressed: _adding ? null : () => unawaited(_add()),
      child: _adding
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(S.libraryAdd),
    );
  }
}
