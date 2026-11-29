import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/providers.dart';
import '../../platform/import_channel.dart';
import 'shelf_prefs.dart';
import 'widgets/book_cover.dart';
import 'widgets/cover_designs.dart';

/// 一本书单独选的封面：一种内置风格，或者自己选的图片（App 里的相对路径）。
/// 两个都是 null 时不会存（= 跟着默认走）。
class CoverChoice {
  const CoverChoice({this.style, this.image});

  final CoverStyle? style;
  final String? image;

  Map<String, dynamic> toJson() => {
    if (style != null) 'style': style!.name,
    if (image != null) 'image': image,
  };

  static CoverChoice? fromJson(Map<String, dynamic> m) {
    final style = CoverStyle.values
        .where((s) => s.name == m['style'])
        .firstOrNull;
    final image = m['image'] is String ? m['image'] as String : null;
    if (style == null && image == null) return null;
    return CoverChoice(style: style, image: image);
  }
}

/// 一本书实际显示的封面：图片（[file]，绝对路径）或者内置风格（[style]）
typedef ResolvedCover = ({String? file, CoverStyle style});

/// 选封面的顺序：这本书单独选的 → 书自带的封面图片 → 设置里统一的风格 → 按书随机。
ResolvedCover resolveCover(
  ShelfItem item, {
  CoverChoice? choice,
  CoverStyle? defaultStyle,
  required AppPaths paths,
}) {
  final id = item.book.id;
  final fallback = defaultStyle ?? randomCoverStyle(id);
  if (choice?.image case final img?) {
    return (file: paths.abs(img), style: fallback);
  }
  if (choice?.style case final s?) return (file: null, style: s);
  return (file: item.coverFile, style: fallback);
}

/// 每本书单独选的封面。存在设置表里（`cover.book.<书的 id>`），自己选的图片放在 covers/ 里，跟着备份走。
class CoverChoicesController extends Notifier<Map<String, CoverChoice>> {
  static const prefix = 'cover.book.';

  @override
  Map<String, CoverChoice> build() {
    unawaited(_load());
    return const {};
  }

  Future<void> _load() async {
    final raw = await ref
        .read(bookRepositoryProvider)
        .settingsWithPrefix(prefix);
    final m = <String, CoverChoice>{};
    for (final e in raw.entries) {
      try {
        final c = CoverChoice.fromJson(
          jsonDecode(e.value) as Map<String, dynamic>,
        );
        if (c != null) m[e.key.substring(prefix.length)] = c;
      } on Object {
        // 读不懂的当没选过
      }
    }
    state = {...m, ...state};
  }

  /// 用一种内置风格
  Future<void> setStyle(String bookId, CoverStyle style) =>
      _save(bookId, CoverChoice(style: style));

  /// 从相册选一张图片当封面；取消时返回 false
  Future<bool> pickImage(String bookId) async {
    final paths = ref.read(appPathsProvider);
    final rel = p.join(
      AppPaths.coversDir,
      '$bookId-custom-${DateTime.now().millisecondsSinceEpoch}',
    );
    Directory(paths.abs(AppPaths.coversDir)).createSync(recursive: true);
    if (!await ImportChannel.pickImageTo(paths.abs(rel))) return false;
    await _save(bookId, CoverChoice(image: rel));
    return true;
  }

  /// 恢复：有自带封面的用自带的，没有的跟着默认走
  Future<void> reset(String bookId) => _save(bookId, null);

  Future<void> _save(String bookId, CoverChoice? choice) async {
    final old = state[bookId];
    state = {
      for (final e in state.entries)
        if (e.key != bookId) e.key: e.value,
      bookId: ?choice,
    };
    final repo = ref.read(bookRepositoryProvider);
    if (choice == null) {
      await repo.deleteSetting('$prefix$bookId');
    } else {
      await repo.setSetting('$prefix$bookId', jsonEncode(choice.toJson()));
    }
    // 换下来的、自己选过的图片不再用了：删掉
    final img = old?.image;
    if (img != null && img != choice?.image) {
      try {
        final f = File(ref.read(appPathsProvider).abs(img));
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // 删不掉也没关系
      }
    }
  }
}

final coverChoicesProvider =
    NotifierProvider<CoverChoicesController, Map<String, CoverChoice>>(
      CoverChoicesController.new,
    );

/// 这本书现在显示的封面
ResolvedCover watchCover(WidgetRef ref, ShelfItem item) => resolveCover(
  item,
  choice: ref.watch(coverChoicesProvider.select((m) => m[item.book.id])),
  defaultStyle: ref.watch(shelfPrefsProvider.select((p) => p.coverStyle)),
  paths: ref.watch(appPathsProvider),
);

/// 书架上的封面（按单独选的、自带的、默认风格决定）
class ShelfCover extends ConsumerWidget {
  const ShelfCover({super.key, required this.item, this.shadow = true});

  final ShelfItem item;
  final bool shadow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = watchCover(ref, item);
    return BookCover(
      title: item.book.title,
      author: item.book.author,
      coverFile: c.file,
      format: item.book.format,
      missing: item.missingFile,
      shadow: shadow,
      style: c.style,
      seed: item.book.id,
    );
  }
}

/// 书架上的书脊（颜色跟着封面风格）
class ShelfSpine extends ConsumerWidget {
  const ShelfSpine({
    super.key,
    required this.item,
    this.scale = 1,
    this.selected = false,
  });

  final ShelfItem item;
  final double scale;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = watchCover(ref, item);
    return BookSpine(
      title: item.book.title,
      author: item.book.author,
      fileSize: item.book.fileSize,
      coverFile: c.file,
      missing: item.missingFile,
      scale: scale,
      selected: selected,
      // 经典的文字封面按书名取色（和原来一样），其他风格取这种风格的颜色
      tone: c.file == null && c.style != CoverStyle.classic
          ? coverSpineColor(c.style, item.book.id)
          : null,
    );
  }
}
