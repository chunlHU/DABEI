import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/builtin_labels.dart';
import '../../app/format.dart';
import '../../app/pills.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/resource_kind.dart';
import '../../data/tags.dart';
import '../notes/paper_meta.dart';
import '../notes/paper_meta_page.dart';
import '../pdf/engine/pdf_engine.dart';
import '../pdf/pdf_paper_meta.dart';
import 'hidden_booklist_page.dart' show addToHiddenBooklist;
import 'library.dart';
import 'shelf_grouping.dart';

// 书架上的弹出面板：筛选、标签、书单、重命名、书籍信息、删除确认、导入后问要不要用自带标签。

/// 筛选：分类方式 + 怎么排 + 只看哪一类。返回 null 表示没改。
Future<ShelfFilter?> showShelfFilterSheet(
  BuildContext context, {
  required ShelfFilter current,
  required List<ShelfItem> items,
  required List<Booklist> booklists,
}) => showSheet<ShelfFilter>(
  context,
  builder: (ctx) =>
      _FilterSheet(current: current, items: items, booklists: booklists),
);

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.current,
    required this.items,
    required this.booklists,
  });

  final ShelfFilter current;
  final List<ShelfItem> items;
  final List<Booklist> booklists;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late ShelfGroupBy _by = widget.current.by;
  late String? _only = widget.current.only;
  late ShelfSort _sort = widget.current.sort;
  late bool _desc = widget.current.desc;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final groups = shelfFilterChoices(
      widget.items,
      _by,
      booklists: widget.booklists,
    );
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(
        t,
        style: TextStyle(fontSize: 12, letterSpacing: 0.3, color: p.inkFaint),
      ),
    );
    return SheetFrame(
      title: S.shelfFilter,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.cancel),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            ShelfFilter(_by, only: _only, sort: _sort, desc: _desc),
          ),
          child: Text(S.confirm),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label(S.filterGroupBy),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in ShelfGroupBy.values)
                  SelectPill(
                    label: S.groupByNames[g.index],
                    selected: g == _by,
                    onTap: () => setState(() {
                      // 换分类方式：排法还是默认的时，跟着换成这种分类默认的排法
                      final wasDefault =
                          ShelfFilter.defaultFor(_by) ==
                          ShelfFilter(_by, sort: _sort, desc: _desc);
                      _by = g;
                      _only = null;
                      if (wasDefault) {
                        final d = ShelfFilter.defaultFor(g);
                        _sort = d.sort;
                        _desc = d.desc;
                      }
                    }),
                  ),
              ],
            ),
            // 排序：每组里的书怎么排，再选方向（从高到低 / 从低到高……）
            const SizedBox(height: 18),
            label(S.filterSort),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final x in ShelfSort.values)
                  SelectPill(
                    label: S.sortNames[x.index],
                    selected: x == _sort,
                    // 书名默认从前往后，其他默认从大到小
                    onTap: () => setState(() {
                      _sort = x;
                      _desc = x != ShelfSort.title;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final d in [true, false])
                  SelectPill(
                    label: S.sortDirNames[_sort.index * 2 + (d ? 0 : 1)],
                    selected: d == _desc,
                    dense: true,
                    leading: Icon(
                      d
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      size: 14,
                      color: d == _desc ? p.accent : p.inkSoft,
                    ),
                    onTap: () => setState(() => _desc = d),
                  ),
              ],
            ),
            if (groups.isNotEmpty) ...[
              const SizedBox(height: 18),
              label(S.filterOnly),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SelectPill(
                    label: S.filterAll,
                    selected: _only == null,
                    dense: true,
                    onTap: () => setState(() => _only = null),
                  ),
                  for (final g in groups)
                    SelectPill(
                      label: '${builtinLabel(g.label)} ${g.items.length}',
                      selected: _only == g.label,
                      dense: true,
                      onTap: () => setState(() => _only = g.label),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 打标签：一本书时可以增删、排顺序（先点的是主标签）；几本书时给它们都加上选中的标签。
Future<void> showTagSheet(BuildContext context, List<Book> books) =>
    showSheet<void>(context, builder: (ctx) => _TagSheet(books: books));

class _TagSheet extends ConsumerStatefulWidget {
  const _TagSheet({required this.books});

  final List<Book> books;

  @override
  ConsumerState<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends ConsumerState<_TagSheet> {
  late final _single = widget.books.length == 1;
  late final List<String> _chosen = _single
      ? [...widget.books.single.tagList]
      : [];
  List<String> _custom = const [];
  final _input = TextEditingController();

  /// 阅读状态：几本书一样时显示那一种；改过才保存
  late String? _readState = {for (final b in widget.books) b.readState}
      .singleOrNull;
  var _stateChanged = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCustom());
  }

  Future<void> _loadCustom() async {
    final repo = ref.read(libraryRepositoryProvider);
    final custom = await repo.customTags();
    // 书架上其他书用过的标签也列出来
    final used = <String>{};
    final db = ref.read(appDatabaseProvider);
    for (final b in await (db.select(
      db.books,
    )..where((x) => x.deletedAt.isNull())).get()) {
      used.addAll(b.tagList);
    }
    if (!mounted) return;
    setState(
      () => _custom = {
        ...custom,
        ...used,
      }.where((t) => !presetBookTags.contains(t)).toList(),
    );
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _toggle(String t) => setState(() {
    if (!_chosen.remove(t)) _chosen.add(t);
  });

  Future<void> _addCustom() async {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    await ref.read(libraryRepositoryProvider).addCustomTag(t);
    _input.clear();
    setState(() {
      if (!_custom.contains(t) && !presetBookTags.contains(t)) {
        _custom = [..._custom, t];
      }
      if (!_chosen.contains(t)) _chosen.add(t);
    });
  }

  Future<void> _save() async {
    final repo = ref.read(libraryRepositoryProvider);
    if (_stateChanged) {
      await repo.setReadState(widget.books.map((b) => b.id), _readState);
    }
    if (_single) {
      await repo.setTags(widget.books.single.id, _chosen);
    } else if (_chosen.isNotEmpty) {
      await repo.addTags(widget.books.map((b) => b.id), _chosen);
    }
    if (!mounted) return;
    final toast = Toaster.of(context);
    Navigator.pop(context);
    unawaited(toast.show(S.tagsSaved));
  }

  @override
  Widget build(BuildContext context) {
    final all = [...presetBookTags, ..._custom];
    return SheetFrame(
      title: S.tagsTitle,
      subtitle: _single
          ? '《${widget.books.single.title}》 · ${S.tagsHintSingle}'
          : S.tagsHintMany(widget.books.length),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.cancel),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: () => unawaited(_save()),
          child: Text(S.confirm),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 阅读状态：在读、未读、读完（再点一次选中的 = 恢复按进度算）
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    S.readStateTitle,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: context.palette.inkSoft,
                    ),
                  ),
                ),
                for (final (key, label) in [
                  ('reading', S.readStateReading),
                  ('unread', S.readStateUnread),
                  ('done', S.readStateDone),
                ])
                  SelectPill(
                    label: label,
                    selected: _readState == key,
                    dense: true,
                    onTap: () => setState(() {
                      _readState = _readState == key ? null : key;
                      _stateChanged = true;
                    }),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 12),
              child: Text(
                S.readStateHint,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: context.palette.inkFaint,
                ),
              ),
            ),
            Divider(height: hairlineWidth, color: context.palette.hairline),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in all)
                  SelectPill(
                    label: builtinLabel(t),
                    selected: _chosen.contains(t),
                    badge: _single && _chosen.firstOrNull == t
                        ? S.tagsPrimary
                        : null,
                    dense: true,
                    onTap: () => _toggle(t),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: 20,
                    decoration: InputDecoration(
                      hintText: S.tagsCustomHint,
                      counterText: '',
                      isDense: true,
                    ),
                    onSubmitted: (_) => unawaited(_addCustom()),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => unawaited(_addCustom()),
                  child: Text(S.tagsAdd),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 加入书单：点一个书单就把这些书加进去；也可以新建一个。
Future<void> showBooklistSheet(BuildContext context, List<Book> books) =>
    showSheet<void>(context, builder: (ctx) => _BooklistSheet(books: books));

class _BooklistSheet extends ConsumerWidget {
  const _BooklistSheet({required this.books});

  final List<Book> books;

  Future<void> _done(BuildContext context, String name) async {
    final toast = Toaster.of(context);
    Navigator.pop(context);
    unawaited(toast.show(S.booklistAdded(name, books.length)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(booklistsProvider).value ?? const [];
    final repo = ref.read(libraryRepositoryProvider);
    final fps = books.map((b) => b.fingerprint).toList();
    final p = context.palette;
    return SheetFrame(
      title: S.addToBooklist,
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.add_rounded, color: p.accent),
            title: Text(S.booklistNew, style: TextStyle(color: p.accent)),
            onTap: () async {
              final name = await askName(context, S.booklistNew);
              if (name == null || !context.mounted) return;
              await repo.createBooklist(name, books: fps);
              if (context.mounted) await _done(context, name);
            },
          ),
          // 隐藏书单：放进去以后书架上就看不到了（还没设密码时先设）
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.lock_outline_rounded, color: p.inkSoft),
            title: Text(S.hiddenList),
            onTap: () async {
              final toast = Toaster.of(context);
              if (!await addToHiddenBooklist(context, ref, fps)) return;
              if (context.mounted) Navigator.pop(context);
              unawaited(toast.show(S.hiddenAdded(books.length)));
            },
          ),
          if (lists.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                S.booklistNone,
                style: TextStyle(fontSize: 13, color: p.inkFaint),
              ),
            ),
          for (final l in lists)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.collections_bookmark_outlined,
                color: p.inkSoft,
              ),
              title: Text(l.name),
              onTap: () async {
                await repo.addToBooklist(l.id, fps);
                if (context.mounted) await _done(context, l.name);
              },
            ),
        ],
      ),
    );
  }
}

/// 问一个名字（新建 / 改名书单、自定义类别、改目录里的标题）。
///
/// 输入框的控制器由对话框自己管：对话框关上的动画还在用它，不能在 showDialog 返回后马上释放
/// （之前这样做，新建书单时会报"TextEditingController was used after being disposed"）。
Future<String?> askName(
  BuildContext context,
  String title, {
  String initial = '',
  String? hint,
  int maxLength = 30,
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => _NameDialog(
      title: title,
      initial: initial,
      hint: hint ?? S.booklistName,
      maxLength: maxLength,
    ),
  );
  final t = name?.trim();
  return t == null || t.isEmpty ? null : t;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.maxLength,
  });

  final String title;
  final String initial;
  final String hint;
  final int maxLength;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _c,
      autofocus: true,
      maxLength: widget.maxLength,
      decoration: InputDecoration(hintText: widget.hint),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(S.cancel),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _c.text),
        child: Text(S.confirm),
      ),
    ],
  );
}

/// 删除几本书（可同时删除导入的文件）。返回删了几本。
Future<int> confirmDeleteBooks(
  BuildContext context,
  WidgetRef ref,
  List<ShelfItem> items,
) async {
  var deleteFile = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(
          items.length == 1
              ? S.bookDeleteTitle(items.single.book.title)
              : S.deleteManyTitle(items.length),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: deleteFile,
              onChanged: (v) => setLocal(() => deleteFile = v ?? true),
              title: Text(S.deleteManyFile),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            Text(S.bookDeleteHint),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.bookDelete),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return 0;
  final repo = ref.read(bookRepositoryProvider);
  for (final i in items) {
    await repo.delete(i.book.id, deleteFile: deleteFile && !i.missingFile);
  }
  return items.length;
}

/// 导入的 EPUB 自带分类：问一下要不要当标签用
Future<void> offerSuggestedTags(
  BuildContext context,
  WidgetRef ref,
  List<(String, String, List<String>)> suggested,
) async {
  final p = context.palette;
  final use = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(S.suggestTagsTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (_, title, tags) in suggested.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '《$title》  '),
                    TextSpan(
                      text: tags.map(builtinLabel).join('、'),
                      style: TextStyle(color: p.accent),
                    ),
                  ],
                ),
              ),
            ),
          if (suggested.length > 6) Text('……共 ${suggested.length} 本'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(S.suggestTagsSkip),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(S.suggestTagsUse),
        ),
      ],
    ),
  );
  if (use != true) return;
  final repo = ref.read(libraryRepositoryProvider);
  for (final (id, _, tags) in suggested) {
    await repo.addTags([id], tags);
  }
}

/// 刚导入的 PDF 问一句是书籍还是文献（一次问完这批）。不选就按书籍算（资源类型留空）。
Future<void> askPdfKind(
  BuildContext context,
  WidgetRef ref,
  List<(String, String)> pdfs,
) async {
  final kind = await showDialog<ResourceKind>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(S.pdfKindTitle(pdfs.length)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (_, title) in pdfs.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '《$title》',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          const SizedBox(height: 6),
          Text(
            S.pdfKindHint,
            style: TextStyle(fontSize: 13, color: ctx.palette.inkSoft),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, ResourceKind.book),
          child: Text(builtinLabel(ResourceKind.book.label)),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ResourceKind.paper),
          child: Text(builtinLabel(ResourceKind.paper.label)),
        ),
      ],
    ),
  );
  if (kind == null) return;
  await ref.read(bookRepositoryProvider).setKind([
    for (final (id, _) in pdfs) id,
  ], kind.name);
}

/// 改书名和作者（多选里只选了一本时）。改了返回 true。
Future<bool> renameBook(BuildContext context, WidgetRef ref, Book book) async {
  final r = await showDialog<(String, String)>(
    context: context,
    builder: (ctx) => _RenameDialog(book: book),
  );
  if (r == null || r.$1.trim().isEmpty) return false;
  await ref
      .read(bookRepositoryProvider)
      .rename(book.id, title: r.$1, author: r.$2);
  return true;
}

/// 粘贴进来的换行换成空格
String _oneLine(String s) => s.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ').trim();

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.book});

  final Book book;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _title = TextEditingController(text: widget.book.title);
  late final _author = TextEditingController(text: widget.book.author ?? '');

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(S.bookRename),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 书名折行显示全部（长书名不用左右移着看）；回车是"完成"，不换行
        TextField(
          controller: _title,
          autofocus: true,
          maxLength: 80,
          minLines: 2,
          maxLines: 6,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: S.bookRenameTitle),
        ),
        TextField(
          controller: _author,
          maxLength: 40,
          minLines: 1,
          maxLines: 3,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: S.bookRenameAuthor),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(S.cancel),
      ),
      ListenableBuilder(
        listenable: _title,
        builder: (context, _) => FilledButton(
          onPressed: _title.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, (
                  _oneLine(_title.text),
                  _oneLine(_author.text),
                )),
          child: Text(S.confirm),
        ),
      ),
    ],
  );
}

/// 书籍信息：书名、作者、格式和大小、导入时间、上次打开、进度、标签、书单
Future<void> showBookInfoSheet(
  BuildContext context,
  WidgetRef ref,
  ShelfItem item,
) {
  final b = item.book;
  final lists = ref.read(booklistsProvider).value ?? const <Booklist>[];
  final inLists = [
    for (final l in lists)
      if (decodeTags(l.books).contains(b.fingerprint)) l.name,
  ];
  String date(int? ms) {
    if (ms == null) return S.bookInfoNever;
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  final rows = <(String, String)>[
    (S.bookRenameTitle, b.title),
    (
      S.bookRenameAuthor,
      (b.author ?? '').trim().isEmpty ? '—' : b.author!.trim(),
    ),
    (
      S.bookInfoFormat,
      '${b.format.toUpperCase()} · ${formatBytes(b.fileSize)}',
    ),
    (S.bookInfoChars, S.bookInfoCharsValue(estimateChars(b))),
    (S.bookInfoAdded, date(b.addedAt)),
    (S.bookInfoOpened, date(b.lastReadAt)),
    (
      S.bookInfoProgress,
      shelfProgressLabel(missing: item.missingFile, percent: item.percent),
    ),
    (
      S.tagsTitle,
      b.tagList.isEmpty ? '—' : b.tagList.map(builtinLabel).join('、'),
    ),
    (S.meBooklists, inLists.isEmpty ? '—' : inLists.join('、')),
  ];
  var kind = ResourceKind.of(b);
  return showSheet<void>(
    context,
    builder: (ctx) {
      final p = ctx.palette;
      return SheetFrame(
        title: S.bookInfo,
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (final (k, v) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 76,
                        child: Text(
                          k,
                          style: TextStyle(fontSize: 13, color: p.inkFaint),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          v,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: p.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              // 资源类型：书籍 / 文献（分组筛选、AI 防剧透默认值、文献信息按钮都看它）
              StatefulBuilder(
                builder: (ctx, setLocal) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 76,
                            child: Text(
                              S.resourceKind,
                              style: TextStyle(fontSize: 13, color: p.inkFaint),
                            ),
                          ),
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final k in ResourceKind.values)
                                  SelectPill(
                                    label: builtinLabel(k.label),
                                    selected: k == kind,
                                    dense: true,
                                    onTap: () {
                                      if (k == kind) return;
                                      setLocal(() => kind = k);
                                      unawaited(
                                        ref
                                            .read(bookRepositoryProvider)
                                            .setKind([b.id], k.name),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 文献信息：导出笔记到 Obsidian 时带上（只有文献才需要）
                    if (kind == ResourceKind.paper)
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          final file = b.filePath;
                          final open = ref.read(pdfEngineOpenerProvider);
                          final abs = file == null
                              ? null
                              : ref.read(appPathsProvider).abs(file);
                          unawaited(
                            showPaperMetaPage(
                              context,
                              b,
                              fromPdf: b.format != 'pdf' || abs == null
                                  ? null
                                  : () async {
                                      final e = await open(abs);
                                      try {
                                        return await readPaperMeta(e);
                                      } finally {
                                        await e.close();
                                      }
                                    },
                            ),
                          );
                        },
                        icon: const Icon(Icons.school_outlined, size: 18),
                        label: Text(
                          PaperMeta.decode(b.paperMeta) == null
                              ? S.citeAdd
                              : S.citeEdit,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 书籍信息里的进度
String shelfProgressLabel({required bool missing, double? percent}) {
  if (missing) return S.shelfNotImported;
  if (percent == null) return S.shelfUnread;
  final pct = (percent * 100).clamp(0, 100).floor();
  return percent >= 0.98 ? '${S.bookInfoDone}（$pct%）' : '$pct%';
}
