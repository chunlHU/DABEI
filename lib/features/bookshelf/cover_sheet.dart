import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../platform/import_channel.dart';
import 'book_covers.dart';
import 'shelf_prefs.dart';
import 'widgets/book_cover.dart';
import 'widgets/cover_designs.dart';

String coverStyleName(CoverStyle s) => S.coverStyleNames[s.index];

/// 给一本书换封面（书架长按 → 多选 → 封面）：默认 / 原封面、每种内置风格（用这本书的书名预览）、相册里的图片。
/// 点一下马上换上、收起。
Future<void> showCoverSheet(BuildContext context, ShelfItem item) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _CoverSheet(item: item),
    );

class _CoverSheet extends ConsumerWidget {
  const _CoverSheet({required this.item});

  final ShelfItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final id = item.book.id;
    final choice = ref.watch(coverChoicesProvider.select((m) => m[id]));
    final ctl = ref.read(coverChoicesProvider.notifier);
    final paths = ref.watch(appPathsProvider);
    final defaultStyle = ref.watch(
      shelfPrefsProvider.select((s) => s.coverStyle),
    );
    // "默认"那一格显示的是不单独选时的样子：有自带封面就是自带的
    final plain = resolveCover(item, defaultStyle: defaultStyle, paths: paths);
    void done() => Navigator.of(context).pop();

    Widget tile({
      required String label,
      required bool selected,
      required Widget cover,
      required VoidCallback onTap,
    }) => Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 0.7,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: selected ? p.accent : Colors.transparent,
                    width: 1.6,
                  ),
                ),
                child: cover,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: selected ? p.accent : p.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );

    BookCover cover({String? file, CoverStyle style = CoverStyle.classic}) =>
        BookCover(
          title: item.book.title,
          author: item.book.author,
          format: item.book.format,
          coverFile: file,
          style: style,
          seed: id,
        );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text(S.coverChange, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              S.coverChangeHint,
              style: TextStyle(fontSize: 12, color: p.inkFaint),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.6,
              ),
              child: GridView.count(
                shrinkWrap: true,
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.58,
                children: [
                  tile(
                    label: item.coverFile != null
                        ? S.coverOriginal
                        : S.coverDefault,
                    selected: choice == null,
                    cover: cover(file: plain.file, style: plain.style),
                    onTap: () {
                      unawaited(ctl.reset(id));
                      done();
                    },
                  ),
                  for (final s in CoverStyle.values)
                    tile(
                      label: coverStyleName(s),
                      selected: choice?.style == s,
                      cover: cover(style: s),
                      onTap: () {
                        unawaited(ctl.setStyle(id, s));
                        done();
                      },
                    ),
                  tile(
                    label: S.coverFromPhoto,
                    selected: choice?.image != null,
                    cover: choice?.image != null
                        ? cover(file: paths.abs(choice!.image!))
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: p.hairline),
                            ),
                            child: Icon(
                              Icons.add_photo_alternate_outlined,
                              color: p.inkSoft,
                            ),
                          ),
                    onTap: () => unawaited(_pick(context, ref)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final toast = Toaster.of(context);
    final nav = Navigator.of(context);
    if (!ImportChannel.supported) {
      unawaited(toast.show(S.profilePhotoUnsupported));
      return;
    }
    try {
      final ok = await ref
          .read(coverChoicesProvider.notifier)
          .pickImage(item.book.id);
      if (ok) nav.pop();
    } on Object {
      unawaited(toast.show(S.profilePhotoFailed));
    }
  }
}

/// 设置 → 书架：书没有封面时用哪种（随机，或者某一种）。一排小封面，左右滑。
class CoverStyleRow extends ConsumerWidget {
  const CoverStyleRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final prefs = ref.watch(shelfPrefsProvider);
    final ctl = ref.read(shelfPrefsProvider.notifier);
    final current = prefs.coverStyle;

    Widget option({
      required String label,
      required bool selected,
      required Widget cover,
      required VoidCallback onTap,
    }) => Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Column(
            children: [
              Container(
                width: 54,
                height: 77,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: selected ? p.accent : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: cover,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? p.accent : p.inkSoft,
                  fontWeight: selected
                      ? AppWeights.semibold
                      : AppWeights.regular,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 0, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.setCoverStyle, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                option(
                  label: S.coverRandom,
                  selected: current == null,
                  cover: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: p.hairline),
                    ),
                    child: Icon(Icons.shuffle_rounded, color: p.inkSoft),
                  ),
                  onTap: () =>
                      unawaited(ctl.set(prefs.copyWith(randomCover: true))),
                ),
                for (final s in CoverStyle.values)
                  option(
                    label: coverStyleName(s),
                    selected: current == s,
                    cover: BookCover(
                      title: S.coverSampleTitle,
                      author: S.coverSampleAuthor,
                      style: s,
                      seed: 'sample',
                      shadow: false,
                    ),
                    onTap: () =>
                        unawaited(ctl.set(prefs.copyWith(coverStyle: s))),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
