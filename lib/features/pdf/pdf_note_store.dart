import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_paths.dart';
import '../../data/database.dart';
import '../notes/note_image.dart';
import '../notes/note_labels.dart';
import '../notes/note_repository.dart';
import 'engine/pdf_engine.dart';
import 'pdf_ink.dart';

/// 涂鸦笔记的类别和默认颜色
const doodleNoteTag = '涂鸦';
const doodleNoteColor = NoteColor.plum;

/// 划线表里涂鸦用的样式名（一页一条，locator 里带着这一页的全部笔迹）
const inkMarkStyle = 'ink';

/// 整页（涂鸦笔记的位置）
const fullPage = Rect.fromLTRB(0, 0, 1, 1);

/// 一页的涂鸦
class PageInk {
  const PageInk({
    required this.markId,
    required this.noteId,
    required this.strokes,
    required this.updatedAt,
  });

  final String markId;
  final String? noteId;
  final List<InkStroke> strokes;
  final int updatedAt;
}

/// PDF 上的笔记：框选摘录的图片、涂鸦的笔迹和自动生成的涂鸦笔记。
///
/// 笔迹存在划线表（`marks`，样式 `ink`）里，一页一条，跟着同步；涂鸦笔记是这一页的整页截图，
/// 和笔迹那一条用 `noteId` 连着（删掉涂鸦笔记，这一页的笔迹一起删掉）。
/// 笔记图片按笔记 id 存在 `notes/` 里，不同步：另一台手机打开这本 PDF 时按位置和笔迹补画。
class PdfNoteStore {
  PdfNoteStore({
    required this.db,
    required this.paths,
    required this.notes,
    required this.bookId,
  });

  final AppDatabase db;
  final AppPaths paths;
  final NoteRepository notes;
  final String bookId;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  String imageAbs(String noteId) =>
      paths.abs(NoteRepository.imagePathFor(noteId));

  Future<void> writeImage(String noteId, Uint8List png) async {
    final f = File(imageAbs(noteId));
    await f.parent.create(recursive: true);
    // 先写到临时文件再换名：写到一半被打断也不会留下半张图
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(png, flush: true);
    await tmp.rename(f.path);
    noteImageChanged();
  }

  Future<List<TextMark>> _inkRows() =>
      (db.select(db.marks)..where(
            (m) =>
                m.bookId.equals(bookId) &
                m.style.equals(inkMarkStyle) &
                m.deletedAt.isNull(),
          ))
          .get();

  static int? _pageOf(TextMark m) {
    try {
      final j = jsonDecode(m.locator);
      return j is Map ? (j['pg'] as num?)?.toInt() : null;
    } on FormatException {
      return null;
    }
  }

  /// 这本书每一页的涂鸦
  Future<Map<int, PageInk>> loadInk() async {
    final out = <int, PageInk>{};
    for (final m in await _inkRows()) {
      final page = _pageOf(m);
      if (page == null) continue;
      final j = jsonDecode(m.locator) as Map;
      final prev = out[page];
      // 两台手机同时在同一页第一次涂鸦会有两条：用新的那条
      if (prev != null && prev.updatedAt >= m.updatedAt) continue;
      out[page] = PageInk(
        markId: m.id,
        noteId: m.noteId,
        strokes: decodeInk(j['ink']),
        updatedAt: m.updatedAt,
      );
    }
    return out;
  }

  /// 存一页的涂鸦：有笔迹时更新（没有就新建）笔迹那一条和涂鸦笔记、重画截图；
  /// 擦干净了删掉笔迹，涂鸦笔记自己没写字的一起删掉。返回这一页现在的涂鸦（擦干净了是 null）
  Future<PageInk?> saveInk(
    PdfEngine engine,
    int page,
    List<InkStroke> strokes, {
    String? chapter,
    double? percent,
  }) async {
    final rows = [
      for (final m in await _inkRows())
        if (_pageOf(m) == page) m,
    ];
    final now = _now();
    if (strokes.isEmpty) {
      String? noteId;
      await db.transaction(() async {
        for (final m in rows) {
          noteId ??= m.noteId;
          await (db.update(db.marks)..where((x) => x.id.equals(m.id))).write(
            MarksCompanion(deletedAt: Value(now), updatedAt: Value(now)),
          );
        }
      });
      final id = noteId;
      if (id != null) {
        final n = await notes.byId(id);
        if (n != null && n.deletedAt == null) {
          if (n.hasText) {
            // 自己写了字的留着，图片换成干净的这一页
            final png = await composeInkPng(engine, page, const []);
            if (png != null) await writeImage(id, png);
          } else {
            await notes.delete(id);
          }
        }
      }
      return null;
    }

    // 还连着一条没删的涂鸦笔记就接着用，否则新建一条
    String? noteId;
    for (final m in rows) {
      final id = m.noteId;
      if (id == null) continue;
      final n = await notes.byId(id);
      if (n != null && n.deletedAt == null) {
        noteId = id;
        break;
      }
    }
    final anchor = NoteAnchor.pdfRegion(
      page,
      fullPage,
      chapter: chapter,
      percent: percent,
    );
    noteId ??= await notes.add(
      bookId: bookId,
      kind: NoteKind.text,
      anchor: anchor,
      quote: '',
      tags: const [doodleNoteTag],
      color: doodleNoteColor.name,
    );
    final locator = jsonEncode({...anchor.toJson(), 'ink': encodeInk(strokes)});
    final keep = rows.isEmpty ? const Uuid().v4() : rows.first.id;
    await db.transaction(() async {
      if (rows.isEmpty) {
        await db
            .into(db.marks)
            .insert(
              MarksCompanion.insert(
                id: keep,
                bookId: bookId,
                locator: locator,
                style: inkMarkStyle,
                color: inkMarkStyle,
                noteId: Value(noteId),
                createdAt: now,
                updatedAt: now,
              ),
            );
      } else {
        await (db.update(db.marks)..where((x) => x.id.equals(keep))).write(
          MarksCompanion(
            locator: Value(locator),
            noteId: Value(noteId),
            updatedAt: Value(now),
          ),
        );
        // 多出来的（两台手机各建了一条）删掉
        for (final m in rows.skip(1)) {
          await (db.update(db.marks)..where((x) => x.id.equals(m.id))).write(
            MarksCompanion(deletedAt: Value(now), updatedAt: Value(now)),
          );
        }
      }
    });
    final png = await composeInkPng(engine, page, strokes);
    if (png != null) await writeImage(noteId, png);
    return PageInk(
      markId: keep,
      noteId: noteId,
      strokes: strokes,
      updatedAt: now,
    );
  }

  /// 补画缺的笔记图片：同步来的笔记（图片不同步）、另一台手机改过的涂鸦。返回补了几张
  Future<int> repairImages(
    PdfEngine engine,
    List<Note> bookNotes,
    Map<int, PageInk> ink,
  ) async {
    final inkByNote = {
      for (final i in ink.values)
        if (i.noteId != null) i.noteId!: i,
    };
    var fixed = 0;
    for (final n in bookNotes) {
      final a = n.anchor?.pdf;
      if (a == null || a.page < 0 || a.page >= engine.pageCount) continue;
      final f = File(imageAbs(n.id));
      final exists = f.existsSync();
      final pageInk = inkByNote[n.id];
      Uint8List? png;
      try {
        if (pageInk != null) {
          // 文件比笔迹旧（另一台手机上改过）也重画；留一秒余量（写文件在写数据库之后）
          if (exists &&
              f.lastModifiedSync().millisecondsSinceEpoch >=
                  pageInk.updatedAt - 1000) {
            continue;
          }
          png = await composeInkPng(engine, a.page, pageInk.strokes);
        } else if (!exists) {
          png = n.tagList.contains(doodleNoteTag) && a.rect == fullPage
              ? await composeInkPng(engine, a.page, const [])
              : await regionPng(engine, a.page, a.rect);
        }
      } catch (_) {
        continue;
      }
      if (png == null) continue;
      await writeImage(n.id, png);
      fixed++;
    }
    return fixed;
  }
}
