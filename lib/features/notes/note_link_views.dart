import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../purify/purifier.dart' show objectCharacter;
import 'note_links.dart';
import 'note_repository.dart';

// 双链笔记的界面：选择要关联的笔记、详情页的"关联笔记"、删除前的提醒。

/// 一条笔记的简短说明："书名 · 原文开头"（关联小块、提醒里用）
String noteShortLabel(NoteWithBook n, {int chars = 12}) {
  final q = n.note.quote.replaceAll(objectCharacter, '').replaceAll('\n', ' ');
  final head = q.length > chars ? '${q.substring(0, chars)}…' : q;
  final book = n.book?.title;
  return book == null ? head : '$book · $head';
}

/// 选择要关联的笔记：搜索框 + "这本书 / 其他书"两组，最近的在前，可以选几条。
/// [exclude] 不出现在列表里（自己、已经关联的）。确定后返回选中的笔记；取消返回 null。
Future<List<NoteWithBook>?> showNoteLinkPicker(
  BuildContext context, {
  required String? bookId,
  Set<String> exclude = const {},
  List<NoteWithBook> initial = const [],
}) => showSheet<List<NoteWithBook>>(
  context,
  builder: (ctx) =>
      _LinkPicker(bookId: bookId, exclude: exclude, initial: initial),
);

class _LinkPicker extends ConsumerStatefulWidget {
  const _LinkPicker({
    required this.bookId,
    required this.exclude,
    required this.initial,
  });

  final String? bookId;
  final Set<String> exclude;
  final List<NoteWithBook> initial;

  @override
  ConsumerState<_LinkPicker> createState() => _LinkPickerState();
}

class _LinkPickerState extends ConsumerState<_LinkPicker> {
  late final _picked = <String, NoteWithBook>{
    for (final n in widget.initial) n.note.id: n,
  };
  String _query = '';
  late Stream<List<NoteWithBook>> _stream = _search('');

  Stream<List<NoteWithBook>> _search(String q) =>
      ref.read(noteRepositoryProvider).watchSearch(q);

  void _toggle(NoteWithBook n) => setState(() {
    if (_picked.remove(n.note.id) == null) _picked[n.note.id] = n;
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final height = MediaQuery.sizeOf(context).height * 0.5;
    return SheetFrame(
      title: S.linkPickTitle,
      subtitle: S.linkPickHint,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.cancel),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.pop(context, _picked.values.toList()),
          child: Text(S.linkPickDone(_picked.length)),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            decoration: InputDecoration(
              isDense: true,
              hintText: S.linkPickSearch,
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onChanged: (v) => setState(() {
              _query = v;
              _stream = _search(v);
            }),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: height,
            child: StreamBuilder<List<NoteWithBook>>(
              stream: _stream,
              builder: (context, snap) {
                final all = [
                  for (final n in snap.data ?? const <NoteWithBook>[])
                    if (!widget.exclude.contains(n.note.id)) n,
                ];
                if (snap.hasData && all.isEmpty) {
                  return Center(
                    child: Text(
                      _query.trim().isEmpty ? S.linkPickEmpty : S.notesNoMatch,
                      style: TextStyle(color: p.inkFaint, fontSize: 13),
                    ),
                  );
                }
                final here = [
                  for (final n in all)
                    if (n.note.bookId == widget.bookId) n,
                ];
                final other = [
                  for (final n in all)
                    if (n.note.bookId != widget.bookId) n,
                ];
                return ListView(
                  children: [
                    if (here.isNotEmpty) ...[
                      _GroupLabel(S.linkPickThisBook),
                      for (final n in here)
                        _PickTile(
                          note: n,
                          showBook: false,
                          picked: _picked.containsKey(n.note.id),
                          onTap: () => _toggle(n),
                        ),
                    ],
                    if (other.isNotEmpty) ...[
                      _GroupLabel(S.linkPickOtherBooks),
                      for (final n in other)
                        _PickTile(
                          note: n,
                          showBook: true,
                          picked: _picked.containsKey(n.note.id),
                          onTap: () => _toggle(n),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 10, 2, 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 0.3,
        color: context.palette.inkFaint,
      ),
    ),
  );
}

/// 选择列表里的一条：左边勾选圆圈，原文一行、想法一行（其他书的写书名）
class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.note,
    required this.showBook,
    required this.picked,
    required this.onTap,
  });

  final NoteWithBook note;
  final bool showBook;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = note.note;
    final quote = n.quote.replaceAll(objectCharacter, '').replaceAll('\n', ' ');
    final body = (n.body ?? '').trim().replaceAll('\n', ' ');
    return Semantics(
      button: true,
      selected: picked,
      label: noteShortLabel(note),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1, right: 10),
                child: Icon(
                  picked
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: picked ? p.accent : p.inkFaint,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showBook && note.book != null)
                      Text(
                        note.book!.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                      ),
                    Text(
                      quote,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, color: p.inkSoft),
                    ),
                    if (body.isNotEmpty)
                      Text(
                        body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: p.ink),
                      ),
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

/// 已选的关联（新建笔记时显示在输入框下面）："@书名 · 原文开头 ×"
class LinkChip extends StatelessWidget {
  const LinkChip({super.key, required this.note, required this.onRemove});

  final NoteWithBook note;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: p.accentWash,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              '@${noteShortLabel(note, chars: 8)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: p.accent),
            ),
          ),
          Semantics(
            button: true,
            label: S.linkRemove,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRemove,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(Icons.close_rounded, size: 14, color: p.accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 笔记详情里的"关联笔记"：链接到、被引用；点一条打开，长按取消关联；"+ 关联笔记"。
class NoteLinksSection extends ConsumerWidget {
  const NoteLinksSection({super.key, required this.note});

  final NoteWithBook note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final rel = ref.watch(noteRelationsProvider(note.note.id)).value;
    if (rel == null) return const SizedBox.shrink();
    Widget sub(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
      child: Text(t, style: TextStyle(fontSize: 12, color: p.inkSoft)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rel.outgoing.isEmpty && rel.incoming.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              S.linkNone,
              style: TextStyle(fontSize: 12.5, color: p.inkFaint),
            ),
          ),
        if (rel.outgoing.isNotEmpty) ...[
          sub(S.linkOutgoing(rel.outgoing.length)),
          for (final n in rel.outgoing) _LinkTile(from: note, other: n),
        ],
        if (rel.incoming.isNotEmpty) ...[
          sub(S.linkIncoming(rel.incoming.length)),
          for (final n in rel.incoming) _LinkTile(from: note, other: n),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: SelectPill(
            label: S.linkAdd,
            dense: true,
            selected: false,
            leading: Icon(
              Icons.alternate_email_rounded,
              size: 14,
              color: p.inkSoft,
            ),
            onTap: () async {
              final picked = await showNoteLinkPicker(
                context,
                bookId: note.note.bookId,
                exclude: {
                  note.note.id,
                  for (final n in rel.outgoing) n.note.id,
                },
              );
              if (picked == null || picked.isEmpty) return;
              await ref.read(noteLinkRepositoryProvider).link(note.note.id, [
                for (final n in picked) n.note.id,
              ]);
            },
          ),
        ),
      ],
    );
  }
}

class _LinkTile extends ConsumerWidget {
  const _LinkTile({required this.from, required this.other});

  final NoteWithBook from;
  final NoteWithBook other;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final n = other.note;
    final quote = n.quote.replaceAll(objectCharacter, '').replaceAll('\n', ' ');
    final body = (n.body ?? '').trim().replaceAll('\n', ' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => unawaited(context.push(AppRoutes.note(n.id))),
          onLongPress: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(S.linkUnlinkTitle),
                content: Text(noteShortLabel(other, chars: 20)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(S.cancel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(S.linkUnlink),
                  ),
                ],
              ),
            );
            if (ok != true) return;
            await ref
                .read(noteLinkRepositoryProvider)
                .unlink(from.note.id, n.id);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  other.book?.title ?? S.notesBookMissing,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                ),
                const SizedBox(height: 2),
                Text(
                  quote,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: p.inkSoft,
                    fontFamily: context.titleFont,
                  ),
                ),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, height: 1.5, color: p.ink),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 删除笔记前确认：有关联的列出来，说明删除后关联一起取消。确定删除返回 true。
Future<bool> confirmNotesDelete(
  BuildContext context,
  WidgetRef ref,
  List<String> ids,
) async {
  final links = ref.read(noteLinkRepositoryProvider);
  final related = <String, NoteWithBook>{};
  for (final id in ids) {
    for (final n in await links.relatedOf(id)) {
      if (!ids.contains(n.note.id)) related[n.note.id] = n;
    }
  }
  if (!context.mounted) return false;
  const shown = 5;
  final list = related.values.toList();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final p = ctx.palette;
      return AlertDialog(
        title: Text(
          ids.length == 1 ? S.noteDeleteConfirm : S.notesDeleteMany(ids.length),
        ),
        content: list.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.linkDeleteWarn(list.length),
                    style: TextStyle(fontSize: 13.5, color: p.inkSoft),
                  ),
                  const SizedBox(height: 8),
                  for (final n in list.take(shown))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '· ${noteShortLabel(n, chars: 16)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: p.ink),
                      ),
                    ),
                  if (list.length > shown)
                    Text(
                      S.linkDeleteMore(list.length - shown),
                      style: TextStyle(fontSize: 12.5, color: p.inkFaint),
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
            child: Text(S.noteDelete),
          ),
        ],
      );
    },
  );
  return ok == true;
}
