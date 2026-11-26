import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/pills.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../app/zip_writer.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../platform/share_channel.dart';
import '../txt/txt_index_store.dart';
import 'note_link_views.dart';
import 'note_links.dart';
import 'note_repository.dart';
import 'note_share_card.dart';
import 'obsidian_export.dart';

// 笔记导出：Obsidian 能打开的文件夹（zip，笔记之间的关联保留）；
// 卡片图片（书摘卡）。存进手机（下载 / 相册），再用系统分享发给微信等。

String _two(int v) => v.toString().padLeft(2, '0');
String _date(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

/// 导出笔记：打包成 Obsidian 能直接打开的文件夹（zip），笔记之间的关联保留成 [[链接]]。
/// 存进"下载/大备读书"，然后打开系统分享。有关联的笔记不在这次导出里时，先提醒一下。
/// 单条笔记、某一组（类别、颜色）、多选的笔记、几本书，都走这里。
Future<void> exportNotes(
  BuildContext context,
  WidgetRef ref,
  List<NoteWithBook> notes,
) async {
  if (notes.isEmpty) return;
  final toast = Toaster.of(context);
  final db = ref.read(appDatabaseProvider);
  final repo = ref.read(noteRepositoryProvider);
  final linkRepo = ref.read(noteLinkRepositoryProvider);
  final everything = {
    for (final n in await repo.watchSearch('').first) n.note.id: n,
  };
  // 详情页传进来的笔记可能还没带上书：用数据库里的
  final chosen = [for (final n in notes) everything[n.note.id] ?? n];
  final links = await linkRepo.activeLinks();
  final broken = brokenLinks(
    notes: chosen,
    links: links,
    everything: everything,
  );
  if (broken.isNotEmpty) {
    if (!context.mounted) return;
    if (!await _confirmBroken(context, broken)) return;
  }
  final now = DateTime.now();
  final vault = await collectVault(
    db: db,
    notes: chosen,
    everything: everything,
    links: links,
    now: now,
  );
  final zip = zipFiles({
    for (final f in vault.files) f.path: utf8.encode(f.content),
  }, time: now);
  final titles = vault.bookTitles;
  final name = safeFileName(
    '$vaultRoot-${titles.length == 1 ? titles.single : S.exportManyBooks(titles.length)}-${_date(now.millisecondsSinceEpoch)}',
  );
  final file = File(p.join(Directory.systemTemp.path, '$name.zip'));
  await file.writeAsBytes(zip);
  final uri = await SharePlatform.save(
    file.path,
    '$name.zip',
    mime: 'application/zip',
  );
  unawaited(file.delete().then((_) {}, onError: (_) {}));
  if (uri == null) {
    unawaited(toast.show(S.shareUnsupported));
    return;
  }
  unawaited(
    toast.show(
      S.exportSaved('$name.zip', chosen.length),
      duration: const Duration(seconds: 3),
    ),
  );
  await SharePlatform.share(uri, mime: 'application/zip', title: S.mdShare);
}

/// 把笔记整理成 Obsidian 文件夹里的文件（不弹窗、不存文件）：导出笔记和完整备份共用。
/// [everything] 是全部没删的笔记（找关联用），[notes] 是这次要导出的。
Future<({List<VaultFile> files, Set<String> bookTitles})> collectVault({
  required AppDatabase db,
  required List<NoteWithBook> notes,
  required Map<String, NoteWithBook> everything,
  required List<NoteLink> links,
  required DateTime now,
}) async {
  final books = <String, ExportBook>{};
  for (final n in notes) {
    final b = n.book;
    if (b == null || books.containsKey(b.id)) continue;
    final pr = await (db.select(
      db.progress,
    )..where((x) => x.bookId.equals(b.id))).getSingleOrNull();
    books[b.id] = ExportBook(book: b, percent: pr?.percent);
  }
  // 没存章节名的旧笔记：TXT 按位置查目录
  final store = TxtIndexStore(db);
  final chapters = <String, String>{};
  for (final n in notes) {
    final b = n.book;
    final a = n.note.anchor;
    if (b == null || b.format != 'txt' || a == null || a.isEpub) continue;
    if (a.chapter != null) continue;
    final c = await store.chapterAt(b.id, a.start.offset);
    if (c != null) chapters[n.note.id] = c.$2.title;
  }
  final files = buildVault(
    notes: notes,
    books: books,
    links: links,
    everything: everything,
    now: now,
    chapterOf: (n) => chapters[n.id],
  );
  return (
    files: files,
    bookTitles: {for (final b in books.values) b.book.title},
  );
}

/// 有关联的笔记不在这次导出里：列出来，确认后再导出
Future<bool> _confirmBroken(
  BuildContext context,
  List<BrokenLink> broken,
) async {
  const shown = 5;
  final others = <String, NoteWithBook>{
    for (final b in broken) b.other.note.id: b.other,
  }.values.toList();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final p = ctx.palette;
      return AlertDialog(
        title: Text(S.exportBrokenTitle(others.length)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final n in others.take(shown))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '· ${noteShortLabel(n, chars: 16)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: p.ink),
                ),
              ),
            if (others.length > shown)
              Text(
                S.linkDeleteMore(others.length - shown),
                style: TextStyle(fontSize: 12.5, color: p.inkFaint),
              ),
            const SizedBox(height: 8),
            Text(
              S.exportBrokenHint,
              style: TextStyle(fontSize: 12.5, height: 1.5, color: p.inkSoft),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.exportAnyway),
          ),
        ],
      );
    },
  );
  return ok == true;
}

/// 导出整本书的笔记：底部弹出书的列表，默认选上这本，可以再选别的书、一键全选，然后导出。
Future<void> showExportBooksSheet(
  BuildContext context,
  WidgetRef ref, {
  required String bookId,
}) async {
  final all = await ref.read(noteRepositoryProvider).watchSearch('').first;
  final groups = <String, List<NoteWithBook>>{};
  for (final n in all) {
    (groups[n.note.bookId] ??= []).add(n);
  }
  if (groups.isEmpty || !context.mounted) return;
  // 这本书在最前面，其他的按最近记笔记排（watchSearch 已经按最近修改排好）
  final order = [
    if (groups.containsKey(bookId)) bookId,
    for (final id in groups.keys)
      if (id != bookId) id,
  ];
  final picked = await showSheet<Set<String>>(
    context,
    builder: (ctx) => _ExportBooksSheet(
      order: order,
      groups: groups,
      initial: {if (groups.containsKey(bookId)) bookId},
    ),
  );
  if (picked == null || picked.isEmpty || !context.mounted) return;
  await exportNotes(context, ref, [
    for (final id in order)
      if (picked.contains(id)) ...groups[id]!,
  ]);
}

class _ExportBooksSheet extends StatefulWidget {
  const _ExportBooksSheet({
    required this.order,
    required this.groups,
    required this.initial,
  });

  final List<String> order;
  final Map<String, List<NoteWithBook>> groups;
  final Set<String> initial;

  @override
  State<_ExportBooksSheet> createState() => _ExportBooksSheetState();
}

class _ExportBooksSheetState extends State<_ExportBooksSheet> {
  late final _picked = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final allOn = _picked.length == widget.order.length;
    final notes = [for (final id in _picked) widget.groups[id]?.length ?? 0]
        .fold(0, (a, b) => a + b);
    return SheetFrame(
      title: S.exportTitle,
      subtitle: S.exportHint,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.cancel),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.pop(context, {..._picked}),
          child: Text(S.exportGo(_picked.length, notes)),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  S.exportPicked(_picked.length, notes),
                  style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  if (allOn) {
                    _picked.clear();
                  } else {
                    _picked.addAll(widget.order);
                  }
                }),
                child: Text(allOn ? S.selectNone : S.exportAllBooks),
              ),
            ],
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final id in widget.order)
                  _BookRow(
                    title:
                        widget.groups[id]!.first.book?.title ??
                        S.notesBookMissing,
                    count: widget.groups[id]!.length,
                    picked: _picked.contains(id),
                    onTap: () => setState(() {
                      if (!_picked.remove(id)) _picked.add(id);
                    }),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookRow extends StatelessWidget {
  const _BookRow({
    required this.title,
    required this.count,
    required this.picked,
    required this.onTap,
  });

  final String title;
  final int count;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: picked,
      label: title,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Row(
            children: [
              Icon(
                picked
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: picked ? p.accent : p.inkFaint,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '《$title》',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontFamily: context.titleFont,
                    color: p.ink,
                  ),
                ),
              ),
              Text(
                S.notesCount(count),
                style: TextStyle(fontSize: 12, color: p.inkFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- 卡片图片 ----------------

/// 生成卡片：一条笔记一张书摘卡（[NoteShareCard]），选了几条就上下排几张（最多 [maxCardNotes] 张），
/// 存进相册或者分享。
Future<void> showNoteCardSheet(
  BuildContext context,
  List<NoteWithBook> notes,
) => showSheet<void>(
  context,
  useSafeArea: true,
  builder: (ctx) => _CardSheet(
    notes: notes.take(maxCardNotes).toList(),
    more: notes.length > maxCardNotes,
  ),
);

/// 一张图片最多放几条笔记
const maxCardNotes = 5;

class _CardSheet extends StatefulWidget {
  const _CardSheet({required this.notes, required this.more});

  final List<NoteWithBook> notes;

  /// 选了超过 [maxCardNotes] 条（只放前面几条）
  final bool more;

  @override
  State<_CardSheet> createState() => _CardSheetState();
}

class _CardSheetState extends State<_CardSheet> {
  final _key = GlobalKey();
  bool _busy = false;

  Future<File> _render() async {
    final boundary =
        _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 3);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final file = File(
      p.join(
        Directory.systemTemp.path,
        'note_card_${DateTime.now().millisecondsSinceEpoch}.png',
      ),
    );
    await file.writeAsBytes(data!.buffer.asUint8List());
    return file;
  }

  Future<void> _save({required bool share}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final toast = Toaster.of(context);
    try {
      final f = await _render();
      final uri = await SharePlatform.save(
        f.path,
        p.basename(f.path),
        mime: 'image/png',
        image: true,
      );
      if (uri == null) {
        unawaited(toast.show(S.shareUnsupported));
        return;
      }
      if (share) {
        await SharePlatform.share(uri, mime: 'image/png', title: S.cardShare);
      } else {
        unawaited(toast.show(S.cardSaved));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paper = context.palette.paper;
    final single = widget.notes.length == 1;
    return SheetFrame(
      title: S.cardTitle,
      subtitle: widget.more ? S.cardMore(maxCardNotes) : null,
      actions: [
        TextButton(
          onPressed: _busy ? null : () => unawaited(_save(share: false)),
          child: Text(S.cardSaveToGallery),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_save(share: true)),
          child: Text(S.cardShare),
        ),
      ],
      child: SingleChildScrollView(
        child: Center(
          child: RepaintBoundary(
            key: _key,
            // 一条笔记一张卡（样式参考微信读书的书摘卡）；几条时上下排，中间留缝。
            // 图片要有底色（透明的 PNG 在有的 App 里显示成黑底）
            child: Container(
              color: paper,
              padding: single ? EdgeInsets.zero : const EdgeInsets.all(10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, n) in widget.notes.indexed) ...[
                    if (i > 0) const SizedBox(height: 10),
                    NoteShareCard(item: n),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
