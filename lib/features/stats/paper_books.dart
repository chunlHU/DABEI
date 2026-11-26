import 'dart:async';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/database.dart';
import '../../data/providers.dart';

/// 读完的纸质书：自己录入书名（必填）和作者（可以以后补），录入就算读完。
/// 只出现在阅读统计里：读完的书（单独一排）、总览的"读过"。不联网、不扫码。
class PaperBookRepository {
  PaperBookRepository(this.db, {int Function()? now})
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase db;
  final int Function() _now;

  /// 没删掉的，按读完的先后排
  Stream<List<PaperBook>> watchAll() =>
      (db.select(db.paperBooks)
            ..where((p) => p.deletedAt.isNull())
            ..orderBy([
              (p) => OrderingTerm.asc(p.finishedAt),
              (p) => OrderingTerm.asc(p.createdAt),
            ]))
          .watch();

  /// 录入一本；书名去掉首尾空白后不能为空
  Future<String> add(String title, {String? author}) async {
    final t = _clean(title);
    if (t == null) throw ArgumentError('书名不能为空');
    final now = _now();
    final id = const Uuid().v4();
    await db
        .into(db.paperBooks)
        .insert(
          PaperBooksCompanion.insert(
            id: id,
            title: t,
            author: Value(_clean(author)),
            finishedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  /// 改书名、补作者
  Future<void> update(String id, String title, {String? author}) async {
    final t = _clean(title);
    if (t == null) throw ArgumentError('书名不能为空');
    await (db.update(db.paperBooks)..where((p) => p.id.equals(id))).write(
      PaperBooksCompanion(
        title: Value(t),
        author: Value(_clean(author)),
        updatedAt: Value(_now()),
      ),
    );
  }

  /// 删掉（软删除，以后同步时其他设备也删）
  Future<void> delete(String id) async {
    final now = _now();
    await (db.update(db.paperBooks)..where((p) => p.id.equals(id))).write(
      PaperBooksCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

  /// 去掉首尾空白，粘贴进来的换行换成空格；空的返回 null
  static String? _clean(String? s) {
    final t = s?.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ').trim();
    return t == null || t.isEmpty ? null : t;
  }
}

final paperBookRepositoryProvider = Provider<PaperBookRepository>(
  (ref) => PaperBookRepository(ref.watch(appDatabaseProvider)),
);

final paperBooksProvider = StreamProvider<List<PaperBook>>(
  (ref) => ref.watch(paperBookRepositoryProvider).watchAll(),
);

/// 录入或修改一本纸质书（[book] 为空时是录入）。
Future<void> editPaperBook(
  BuildContext context,
  WidgetRef ref, {
  PaperBook? book,
}) async {
  final r = await showDialog<_PaperResult>(
    context: context,
    builder: (_) => _PaperDialog(book: book),
  );
  if (r == null || !context.mounted) return;
  final repo = ref.read(paperBookRepositoryProvider);
  final toast = Toaster.of(context);
  switch (r) {
    case _Save(:final title, :final author):
      if (book == null) {
        await repo.add(title, author: author);
        unawaited(toast.show(S.paperAdded));
      } else {
        await repo.update(book.id, title, author: author);
      }
    case _Delete():
      if (book != null) await repo.delete(book.id);
  }
}

sealed class _PaperResult {
  const _PaperResult();
}

class _Save extends _PaperResult {
  const _Save(this.title, this.author);

  final String title;
  final String author;
}

class _Delete extends _PaperResult {
  const _Delete();
}

class _PaperDialog extends StatefulWidget {
  const _PaperDialog({this.book});

  final PaperBook? book;

  @override
  State<_PaperDialog> createState() => _PaperDialogState();
}

class _PaperDialogState extends State<_PaperDialog> {
  late final _title = TextEditingController(text: widget.book?.title ?? '');
  late final _author = TextEditingController(text: widget.book?.author ?? '');

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    super.dispose();
  }

  void _save() {
    if (_title.text.trim().isEmpty) return;
    Navigator.pop(context, _Save(_title.text, _author.text));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final editing = widget.book != null;
    return AlertDialog(
      title: Text(editing ? S.paperEdit : S.paperAdd),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _title,
            autofocus: !editing,
            maxLength: 80,
            minLines: 1,
            maxLines: 4,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: S.paperTitle),
          ),
          TextField(
            controller: _author,
            maxLength: 40,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: S.paperAuthor,
              hintText: S.paperAuthorHint,
            ),
          ),
          Text(
            S.paperHint,
            style: TextStyle(fontSize: 11.5, height: 1.5, color: p.inkFaint),
          ),
        ],
      ),
      actions: [
        if (editing)
          TextButton(
            onPressed: () => Navigator.pop(context, const _Delete()),
            child: Text(
              S.paperDelete,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.cancel),
        ),
        ListenableBuilder(
          listenable: _title,
          builder: (context, _) => FilledButton(
            onPressed: _title.text.trim().isEmpty ? null : _save,
            child: Text(S.paperSave),
          ),
        ),
      ],
    );
  }
}
