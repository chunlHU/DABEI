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
import '../../data/app_paths.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../platform/import_channel.dart';
import '../../platform/share_channel.dart';
import '../ai/ai_client.dart' show AiError;
import '../ai/ai_config.dart';
import '../ai/ai_image_client.dart';
import '../ai/ai_settings_page.dart';
import '../settings/reader_fonts.dart';
import '../settings/settings_pages.dart' show FontsPage;
import '../txt/txt_index_store.dart';
import 'ai_card.dart';
import 'card_styles.dart';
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

class _CardSheet extends ConsumerStatefulWidget {
  const _CardSheet({required this.notes, required this.more});

  final List<NoteWithBook> notes;

  /// 选了超过 [maxCardNotes] 条（只放前面几条）
  final bool more;

  @override
  ConsumerState<_CardSheet> createState() => _CardSheetState();
}

/// 生成卡片：上面是预览，下面选样式、配色（或者自己的图片）、字体；选的样式记下来，下次接着用。
class _CardSheetState extends ConsumerState<_CardSheet> {
  final _key = GlobalKey();
  bool _busy = false;

  /// AI 定制：正在画
  bool _drawing = false;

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
      // 背景图片还没解码好时先等它，免得存下来的是没有图的
      final style = ref.read(noteCardStyleProvider);
      final ai = style.template == CardTemplate.ai;
      for (final rel in [
        if (!ai) style.photo,
        if (ai) style.aiImage ?? style.aiPhoto,
      ]) {
        if (rel == null) continue;
        final file = File(ref.read(appPathsProvider).abs(rel));
        if (!file.existsSync()) continue;
        if (ai) await ref.read(aiCardPaperProvider(file.path).future);
        if (!mounted) return;
        await precacheImage(
          ResizeImage(FileImage(file), width: cardPhotoCacheWidth),
          context,
        );
        await WidgetsBinding.instance.endOfFrame;
      }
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

  void _set(NoteCardStyle s) =>
      unawaited(ref.read(noteCardStyleProvider.notifier).set(s));

  Future<void> _pickPhoto() async {
    final toast = Toaster.of(context);
    if (!ImportChannel.supported) {
      unawaited(toast.show(S.profilePhotoUnsupported));
      return;
    }
    try {
      final rel = await ref.read(noteCardStyleProvider.notifier).pickPhoto();
      if (rel == null || !mounted) return;
      _set(ref.read(noteCardStyleProvider).copyWith(photo: rel));
    } on Object {
      unawaited(toast.show(S.profilePhotoFailed));
    }
  }

  /// AI 定制：选要重画的照片
  Future<void> _pickAiPhoto() async {
    final toast = Toaster.of(context);
    if (!ImportChannel.supported) {
      unawaited(toast.show(S.profilePhotoUnsupported));
      return;
    }
    try {
      final rel = await ref
          .read(noteCardStyleProvider.notifier)
          .pickPhoto(prefix: 'card_src');
      if (rel == null || !mounted) return;
      _set(ref.read(noteCardStyleProvider).copyWith(aiPhoto: rel));
    } on Object {
      unawaited(toast.show(S.profilePhotoFailed));
    }
  }

  /// 换风格：提示词换成这个风格自带的
  void _pickPreset(AiCardPreset x) => _set(
    ref
        .read(noteCardStyleProvider)
        .copyWith(aiPreset: x.id, clearAiPrompt: true),
  );

  /// 改提示词：弹窗里改；改成和风格自带的一样（或清空）就算没改
  Future<void> _editPrompt() async {
    final style = ref.read(noteCardStyleProvider);
    final preset = aiCardPresetOf(style.aiPreset);
    final ctl = TextEditingController(text: style.aiStylePrompt);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.cardAiPrompt),
        content: TextField(
          controller: ctl,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          style: const TextStyle(fontSize: 14, height: 1.6),
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, preset.prompt),
            child: Text(S.cardAiPromptReset),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
            child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
          ),
        ],
      ),
    );
    ctl.dispose();
    if (text == null || !mounted) return;
    final now = ref.read(noteCardStyleProvider);
    _set(
      text.isEmpty || text == preset.prompt
          ? now.copyWith(clearAiPrompt: true)
          : now.copyWith(aiPrompt: text),
    );
  }

  /// 第一次把照片发给某个服务商之前问一下（换了服务商再问）
  Future<bool> _confirmUpload(AiConfig config) async {
    final repo = ref.read(bookRepositoryProvider);
    final who = config.host.isEmpty ? config.label : config.host;
    if (await repo.getSetting(aiCardConsentKey) == who) return true;
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.cardAiUploadTitle),
        content: Text(S.cardAiUploadBody(who)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.cardAiUploadOk),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    await repo.setSetting(aiCardConsentKey, who);
    return true;
  }

  /// 把照片发给画图模型按风格重画；画好的图存在 App 里，下次打开接着用
  Future<void> _draw() async {
    if (_drawing) return;
    final config = ref.read(aiImageConfigProvider);
    if (config == null || !config.ready) {
      unawaited(
        showToast(
          context,
          S.cardAiNoModel,
          action: S.cardAiGoSettings,
          onAction: () => unawaited(
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
            ),
          ),
        ),
      );
      return;
    }
    final style = ref.read(noteCardStyleProvider);
    final src = style.aiPhoto == null
        ? null
        : File(ref.read(appPathsProvider).abs(style.aiPhoto!));
    if (src == null || !src.existsSync()) {
      unawaited(Toaster.of(context).show(S.cardAiNeedPhoto));
      return;
    }
    if (!await _confirmUpload(config) || !mounted) return;
    final styles = ref.read(noteCardStyleProvider.notifier);
    final settings = ref.read(aiSettingsProvider.notifier);
    final client = ref.read(aiImageClientProvider)(config);
    final toast = Toaster.of(context);
    setState(() => _drawing = true);
    try {
      final photo = await prepareAiPhoto(await src.readAsBytes());
      final pic = await client.restyle(
        photo: photo,
        mime: 'image/png',
        prompt: '${style.aiStylePrompt}$aiCardPromptTail',
      );
      settings.addUsage(config.id, const AiUsage(requests: 1));
      // 模型名换成了真正的 Model ID：存回设置，下次直接用
      final used = client.usedModel;
      if (used != null && used != config.model.trim() && mounted) {
        final now = ref.read(aiSettingsProvider).byId(config.id);
        if (now != null) settings.put(now.copyWith(model: used));
      }
      final rel = await styles.saveAiImage(pic.bytes, pic.extension);
      await styles.setAiImage(rel);
      unawaited(toast.show(S.cardAiDone));
    } on Object catch (e) {
      // 失败的原因可能很长（服务商的原话），弹窗给用户看全
      if (mounted) {
        unawaited(
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              content: Text(
                S.cardAiFailed(
                  e is AiError
                      ? e.message
                      : (e is FormatException ? e.message : '$e'),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
                ),
              ],
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _drawing = false);
    }
  }

  /// AI 定制的选项：照片、改提示词、生成，下面一排风格（换掉配色那一排）
  Widget _aiControls(NoteCardStyle style) {
    final has =
        style.aiImage != null &&
        File(ref.watch(appPathsProvider).abs(style.aiImage!)).existsSync();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StyleRow(
          label: S.cardAiPhoto,
          children: [
            _PhotoDot(
              photo: style.aiPhoto == null
                  ? null
                  : File(ref.watch(appPathsProvider).abs(style.aiPhoto!)),
              onTap: () => unawaited(_pickAiPhoto()),
            ),
            // 先选照片，再写提示词，再生成
            SelectPill(
              label: S.cardAiEditPrompt,
              selected: style.aiPrompt != null,
              dense: true,
              leading: Icon(
                Icons.edit_outlined,
                size: 13,
                color: context.palette.inkSoft,
              ),
              onTap: () => unawaited(_editPrompt()),
            ),
            FilledButton.tonalIcon(
              onPressed: _drawing ? null : () => unawaited(_draw()),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              icon: _drawing
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_outlined, size: 16),
              label: Text(
                _drawing
                    ? S.cardAiGenerating
                    : has
                    ? S.cardAiRegenerate
                    : S.cardAiGenerate,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _StyleRow(
          label: S.cardAiStyle,
          children: [
            for (final x in aiCardPresets)
              SelectPill(
                label: x.label,
                selected: style.aiPreset == x.id && style.aiPrompt == null,
                dense: true,
                onTap: () => _pickPreset(x),
              ),
          ],
        ),
      ],
    );
  }

  /// 选了下载好的字体：加载进来（加载好了重画）；没下载的提示去"字体"页下载
  void _pickFont(ReaderFont? f) {
    final style = ref.read(noteCardStyleProvider);
    if (f == null) {
      _set(style.copyWith(clearFont: true));
      return;
    }
    final store = ref.read(fontStoreProvider);
    if (!store.isReady(f)) {
      unawaited(
        showToast(
          context,
          S.cardFontNotReady(f.name),
          action: S.cardFontGo,
          onAction: () => unawaited(
            Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const FontsPage())),
          ),
        ),
      );
      return;
    }
    _set(style.copyWith(fontId: f.id));
  }

  /// 卡片上用的字体族名：选的字体加载好了用它，没加载好先开始加载（好了重画），先用默认的
  String? _family(NoteCardStyle style) {
    final f = readerFontOf(style.fontId);
    if (f == null) return null;
    final store = ref.read(fontStoreProvider);
    if (store.isLoaded(f)) return f.family;
    if (store.isReady(f)) {
      unawaited(
        store.ensureLoaded(f).then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    return null;
  }

  /// 要导出的图：一条笔记一张卡；几条时上下排，中间留缝。
  /// 图片要有底色（透明的 PNG 在有的 App 里显示成黑底）
  Widget _cards(NoteCardStyle style, String? family, Color paper) => Container(
    color: paper,
    padding: widget.notes.length == 1
        ? EdgeInsets.zero
        : const EdgeInsets.all(10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, n) in widget.notes.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          NoteShareCard(item: n, style: style, fontFamily: family),
        ],
      ],
    ),
  );

  /// 看原大：铺满屏幕，几张卡时可以上下滑；点一下关掉
  Future<void> _preview(NoteCardStyle style, String? family) =>
      showDialog<void>(
        context: context,
        builder: (ctx) => GestureDetector(
          onTap: () => Navigator.pop(ctx),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: _cards(style, family, context.palette.paper),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final paper = context.palette.paper;
    final style = ref.watch(noteCardStyleProvider);
    final family = _family(style);
    final noteColor = NoteShareCard.colorOf(widget.notes.first.note.color);
    final store = ref.watch(fontStoreProvider);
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 整张卡片缩小放进预览区，不用滑动；点一下看原大
          Flexible(
            child: GestureDetector(
              onTap: () => unawaited(_preview(style, family)),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RepaintBoundary(
                    key: _key,
                    child: _cards(style, family, paper),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _StyleRow(
            label: S.cardStyleTemplate,
            children: [
              for (final t in CardTemplate.values)
                SelectPill(
                  label: t.label,
                  selected: style.template == t,
                  dense: true,
                  onTap: () => _set(style.copyWith(template: t)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (style.template == CardTemplate.ai)
            _aiControls(style)
          else
            _StyleRow(
              label: S.cardStylePalette,
              children: [
                for (final c in cardPalettes)
                  _PaletteDot(
                    palette: c.id == CardPalette.noteId
                        ? CardPalette.ofNote(noteColor)
                        : c,
                    selected: style.palette == c.id,
                    onTap: () => _set(style.copyWith(palette: c.id)),
                  ),
                _PhotoDot(
                  photo: style.photo == null
                      ? null
                      : File(ref.watch(appPathsProvider).abs(style.photo!)),
                  onTap: () => unawaited(_pickPhoto()),
                ),
                if (style.photo != null)
                  SelectPill(
                    label: S.cardPhotoRemove,
                    selected: false,
                    dense: true,
                    onTap: () => _set(style.copyWith(clearPhoto: true)),
                  ),
              ],
            ),
          const SizedBox(height: 10),
          ListenableBuilder(
            listenable: store,
            builder: (context, _) => _StyleRow(
              label: S.cardStyleFont,
              children: [
                SelectPill(
                  label: S.cardFontDefault,
                  selected: style.fontId == null,
                  dense: true,
                  onTap: () => _pickFont(null),
                ),
                for (final f in readerFonts)
                  SelectPill(
                    label: f.short,
                    selected: style.fontId == f.id,
                    dense: true,
                    leading: store.isReady(f)
                        ? null
                        : Icon(
                            Icons.download_rounded,
                            size: 13,
                            color: context.palette.inkFaint,
                          ),
                    onTap: () => _pickFont(f),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一排选项：左边小字名称，右边横着可以滑
class _StyleRow extends StatelessWidget {
  const _StyleRow({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 40,
        child: Text(
          label,
          style: TextStyle(fontSize: 12, color: context.palette.inkFaint),
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (i, c) in children.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                c,
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

/// 配色：一个圆，左上浅色、右下深色
class _PaletteDot extends StatelessWidget {
  const _PaletteDot({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final CardPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: palette.label,
    child: Tooltip(
      message: palette.label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? context.palette.accent : Colors.transparent,
              width: 1.8,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0x22000000), width: 0.6),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.light,
                  palette.light,
                  palette.deep,
                  palette.deep,
                ],
                stops: const [0, 0.5, 0.5, 1],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 背景用自己的图片：选过的显示那张图，没选过是一个加图片的图标
class _PhotoDot extends StatelessWidget {
  const _PhotoDot({required this.photo, required this.onTap});

  final File? photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final f = photo;
    final has = f != null && f.existsSync();
    return Semantics(
      button: true,
      selected: has,
      label: S.cardPhoto,
      child: Tooltip(
        message: S.cardPhoto,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: has ? p.accent : p.hairline,
                width: has ? 1.8 : 1,
              ),
            ),
            child: ClipOval(
              child: has
                  ? Image.file(f, fit: BoxFit.cover, cacheWidth: 96)
                  : Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 17,
                      color: p.inkSoft,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
