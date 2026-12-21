import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../data/app_paths.dart';
import '../../data/database.dart';
import '../../data/hidden_books.dart';
import '../../data/providers.dart';
import '../../data/tags.dart';
import '../reader/render/content.dart';
import 'note_labels.dart';

/// 笔记最初的形式（互相转换后另一种形式也会有内容）。
enum NoteKind { text, voice }

/// 笔记位置：框住的原文从 [start] 到 [end]（不含）。
///
/// 段落位置对 TXT 是原文件字节偏移量（换分章规则不受影响），对 EPUB 是本章纯文本中的字符偏移量，
/// 另记章节序号 [spine]。段内第几个字带上这段的字数，换编码后按比例换算；对不上时再用原文片段找回。
class NoteAnchor {
  const NoteAnchor({
    required this.start,
    required this.end,
    this.spine,
    this.prefix,
    this.suffix,
    this.chapter,
    this.percent,
    this.pdf,
    this.pdfText,
    this.board = false,
  });

  /// PDF 上的笔记：第几页、框在页面上的位置（0–1 的比例坐标）。
  /// 框选摘录是框住的那一块，涂鸦是整页（0, 0, 1, 1）
  factory NoteAnchor.pdfRegion(
    int page,
    Rect rect, {
    String? chapter,
    double? percent,
  }) {
    // 排序用：页、框的顶部（万分之一）
    final key = page * 100000 + (rect.top * 10000).round();
    return NoteAnchor(
      start: ParaPosition(key),
      end: ParaPosition(key + 1),
      chapter: chapter,
      percent: percent,
      pdf: (page: page, rect: rect),
    );
  }

  /// PDF 文字层里选中的一段（长按选字）：第几页、文字层里第 [start]–[end] 个字（止点不含），
  /// [rect] 是这些字的外框（旧版 App 不认得字的范围，把它当成框选摘录，按这个框截图）
  factory NoteAnchor.pdfText(
    int page,
    int start,
    int end,
    Rect rect, {
    String? chapter,
    double? percent,
  }) {
    final key = page * 100000 + (rect.top * 10000).round();
    return NoteAnchor(
      start: ParaPosition(key, start),
      end: ParaPosition(key + 1, end),
      chapter: chapter,
      percent: percent,
      pdf: (page: page, rect: rect),
      pdfText: (start: start, end: end),
    );
  }

  /// PDF 笔记栏白板模式的那一张笔记（每本书一张）：白板不在哪一页上，[pdf] 暂时记成第 1 页整页，
  /// 跳到原文时翻到第 1 页。排在本书笔记的最前面
  factory NoteAnchor.pdfBoard() => const NoteAnchor(
    start: ParaPosition(-1),
    end: ParaPosition(0),
    pdf: (page: 0, rect: Rect.fromLTRB(0, 0, 1, 1)),
    board: true,
  );

  final int? spine;

  /// 是白板笔记（见 [NoteAnchor.pdfBoard]）
  final bool board;

  /// 不为 null 时是 PDF 上的笔记（原文是一张图片，见 [NoteRepository.imagePathFor]；
  /// 有 [pdfText] 时原文是文字）
  final ({int page, Rect rect})? pdf;

  /// PDF 上长按选中的字：文字层里的范围（止点不含）。有它时原文是文字，不是图片
  final ({int start, int end})? pdfText;
  final ParaPosition start;
  final ParaPosition end;

  /// 原文前后各约 [contextChars] 个字：书的文件变了（换版本、换编码、净化规则不同）时靠原文重新找到位置。
  /// 只有新建的笔记有（可选字段，旧笔记没有）
  final String? prefix;
  final String? suffix;

  /// 记笔记时的章节名、在全书的位置（0–1）：列表、导出里显示（不存页码，页码随排版变）
  final String? chapter;
  final double? percent;

  static const contextChars = 30;

  bool get isEpub => spine != null;

  bool get isPdf => pdf != null;

  /// PDF 上的笔记、原文是一张图片（框选摘录、涂鸦、白板）
  bool get isPdfImage => pdf != null && pdfText == null;

  /// 带上上下文、章节快照
  NoteAnchor withContext({
    String? prefix,
    String? suffix,
    String? chapter,
    double? percent,
  }) => NoteAnchor(
    start: start,
    end: end,
    spine: spine,
    prefix: prefix ?? this.prefix,
    suffix: suffix ?? this.suffix,
    chapter: chapter ?? this.chapter,
    percent: percent ?? this.percent,
    pdf: pdf,
    pdfText: pdfText,
    board: board,
  );

  Map<String, dynamic> toJson() => {
    't': isPdf ? 'pdf' : (isEpub ? 'epub' : 'txt'),
    if (pdf case final p?) ...{
      'pg': p.page,
      'rc': [
        for (final v in [p.rect.left, p.rect.top, p.rect.right, p.rect.bottom])
          (v * 10000).round(),
      ],
    },
    if (pdfText case final t?) 'pc': [t.start, t.end],
    's': ?spine,
    'o': start.offset,
    'c': start.char,
    'l': start.len,
    'eo': end.offset,
    'ec': end.char,
    'el': end.len,
    'pre': ?prefix,
    'suf': ?suffix,
    'ch': ?chapter,
    if (percent case final p?) 'pct': (p * 10000).round() / 10000,
    if (board) 'bd': 1,
  };

  static NoteAnchor? fromJson(Map<String, dynamic> m) {
    int? i(String k) => (m[k] as num?)?.toInt();
    String? str(String k) => m[k] is String ? m[k] as String : null;
    final o = i('o'), eo = i('eo');
    if (o == null || eo == null) return null;
    ({int page, Rect rect})? pdf;
    if (m['t'] == 'pdf' && m['rc'] is List && (m['rc'] as List).length == 4) {
      final r = [for (final v in m['rc'] as List) (v as num) / 10000];
      pdf = (page: i('pg') ?? 0, rect: Rect.fromLTRB(r[0], r[1], r[2], r[3]));
    }
    ({int start, int end})? pdfText;
    if (m['pc'] case [final num a, final num b] when pdf != null && b > a) {
      pdfText = (start: a.toInt(), end: b.toInt());
    }
    return NoteAnchor(
      pdf: pdf,
      pdfText: pdfText,
      spine: m['t'] == 'epub' ? i('s') : null,
      start: ParaPosition(o, i('c') ?? 0, i('l') ?? 0),
      end: ParaPosition(eo, i('ec') ?? 0, i('el') ?? 0),
      prefix: str('pre'),
      suffix: str('suf'),
      chapter: str('ch'),
      percent: (m['pct'] as num?)?.toDouble(),
      board: m['bd'] == 1,
    );
  }

  static NoteAnchor? parse(String json) {
    try {
      return fromJson(jsonDecode(json) as Map<String, dynamic>);
    } on FormatException {
      return null;
    }
  }

  /// 在书里的先后顺序（笔记列表按这个排）
  (int, int, int) get sortKey => (spine ?? 0, start.offset, start.char);

  @override
  bool operator ==(Object other) =>
      other is NoteAnchor &&
      other.spine == spine &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(spine, start, end);
}

extension NoteRowX on Note {
  NoteAnchor? get anchor => NoteAnchor.parse(locator);
  NoteKind get noteKind =>
      kind == NoteKind.voice.name ? NoteKind.voice : NoteKind.text;
  bool get hasAudio => audioPath != null;

  /// 语音笔记的录音在另一台手机上（录音文件不同步）
  bool get audioElsewhere =>
      audioPath == null && noteKind == NoteKind.voice && (audioMs ?? 0) > 0;
  bool get hasText => (body ?? '').trim().isNotEmpty;

  /// 类别标签
  List<String> get tagList => decodeTags(tags);
}

/// 全部笔记列表里的一项：笔记和它所在的书。
typedef NoteWithBook = ({Note note, Book? book});

/// 笔记的存取。删除是软删除（以后同步），录音文件同时删掉。
class NoteRepository {
  NoteRepository(this.db, this.paths);

  final AppDatabase db;
  final AppPaths paths;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  /// 录音 / 合成语音文件的相对路径
  String audioPathFor(String noteId, {String ext = 'm4a'}) =>
      p.join(AppPaths.notesDir, '$noteId.$ext');

  /// PDF 笔记的原文图片（框选摘录框住的那一块、涂鸦那一页的截图）。按笔记 id 命名、不记进数据库：
  /// 图片不同步，另一台手机上有这本 PDF 时按位置（和笔迹）重新画一张
  static String imagePathFor(String noteId) =>
      p.join(AppPaths.notesDir, '$noteId.png');

  /// 一本书的笔记，按在书里的先后顺序（实时更新）。
  Stream<List<Note>> watchBook(String bookId) =>
      (db.select(db.notes)
            ..where((n) => n.bookId.equals(bookId) & n.deletedAt.isNull()))
          .watch()
          .map(_sorted);

  static List<Note> _sorted(List<Note> notes) {
    final keyed = [for (final n in notes) (n, n.anchor?.sortKey ?? (0, 0, 0))]
      ..sort((a, b) {
        final (x, y) = (a.$2, b.$2);
        if (x.$1 != y.$1) return x.$1.compareTo(y.$1);
        if (x.$2 != y.$2) return x.$2.compareTo(y.$2);
        return x.$3.compareTo(y.$3);
      });
    return [for (final (n, _) in keyed) n];
  }

  /// 查找笔记：笔记内容、被框住的原文里包含关键字。[bookId] 为 null 时查全部书；
  /// 关键字为空时返回全部（全部书时按最近修改排在前面）。
  ///
  /// 查全部书时默认不含隐藏书单里的书的笔记（[scope]，见 hidden_books.dart）；
  /// 查一本书时不管它在不在隐藏书单里（能打开这本书就能看它的笔记）。
  Stream<List<NoteWithBook>> watchSearch(
    String query, {
    String? bookId,
    HiddenScope scope = HiddenScope.visible,
  }) {
    final q = query.trim();
    final pattern = '%${q.replaceAll('%', r'\%').replaceAll('_', r'\_')}%';
    final hidden = bookId == null ? hiddenFilter(db, scope) : null;
    final sel = db.select(db.notes).join([
      leftOuterJoin(db.books, db.books.id.equalsExp(db.notes.bookId)),
      if (hidden != null) hiddenListJoin(db),
    ])..where(db.notes.deletedAt.isNull());
    if (hidden != null) sel.where(hidden);
    if (bookId != null) sel.where(db.notes.bookId.equals(bookId));
    if (q.isNotEmpty) {
      sel.where(
        db.notes.body.like(pattern, escapeChar: r'\') |
            db.notes.quote.like(pattern, escapeChar: r'\'),
      );
    }
    sel.orderBy([OrderingTerm.desc(db.notes.updatedAt)]);
    return sel.watch().map((rows) {
      final list = [
        for (final r in rows)
          (note: r.readTable(db.notes), book: r.readTableOrNull(db.books)),
      ];
      if (bookId == null) return list;
      // 本书：按在书里的先后顺序
      final order = {
        for (final (i, n) in _sorted([for (final x in list) x.note]).indexed)
          n.id: i,
      };
      return list
        ..sort((a, b) => order[a.note.id]!.compareTo(order[b.note.id]!));
    });
  }

  Future<Note?> byId(String id) =>
      (db.select(db.notes)..where((n) => n.id.equals(id))).getSingleOrNull();

  /// 一条笔记（实时更新；删掉后是 null）
  Stream<Note?> watchNote(String id) => (db.select(
    db.notes,
  )..where((n) => n.id.equals(id) & n.deletedAt.isNull())).watchSingleOrNull();

  /// 新建笔记，返回 id。语音笔记的录音文件由调用方先录到 [audioPathFor] 位置。
  Future<String> add({
    required String bookId,
    required NoteKind kind,
    required NoteAnchor anchor,
    required String quote,
    String? body,
    String? audioPath,
    int? audioMs,
    String? id,
    List<String> tags = const [],
    String? color,
    int? createdAt,
  }) async {
    final noteId = id ?? const Uuid().v4();
    final now = _now();
    final created = createdAt ?? now;
    await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(
            id: noteId,
            bookId: bookId,
            kind: kind.name,
            locator: jsonEncode(anchor.toJson()),
            quote: quote,
            body: Value(body),
            audioPath: Value(audioPath),
            audioMs: Value(audioMs),
            tags: Value(encodeTags(tags)),
            color: Value(color),
            createdAt: created,
            updatedAt: now,
          ),
        );
    return noteId;
  }

  /// 类别标签
  Future<void> setTags(String id, List<String> tags) =>
      (db.update(db.notes)..where((n) => n.id.equals(id))).write(
        NotesCompanion(tags: Value(encodeTags(tags)), updatedAt: Value(_now())),
      );

  /// 颜色标签（[color] 是 NoteColor 的名字；null = 不要颜色）
  Future<void> setColor(String id, String? color) =>
      (db.update(db.notes)..where((n) => n.id.equals(id))).write(
        NotesCompanion(color: Value(color), updatedAt: Value(_now())),
      );

  static const _customTagsKey = 'noteTags.custom';

  /// 用户自己加的笔记类别
  Future<List<String>> customTags() async => decodeTags(
    (await (db.select(
      db.settings,
    )..where((s) => s.key.equals(_customTagsKey))).getSingleOrNull())?.value,
  );

  Stream<List<String>> watchCustomTags() =>
      (db.select(db.settings)..where((s) => s.key.equals(_customTagsKey)))
          .watchSingleOrNull()
          .map((r) => decodeTags(r?.value));

  Future<void> addCustomTag(String tag) async {
    final t = tag.trim();
    if (t.isEmpty) return;
    final list = await customTags();
    if (list.contains(t)) return;
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: _customTagsKey,
            value: encodeTags([...list, t]),
          ),
        );
  }

  /// 每个类别有几条笔记（平板侧栏的"笔记标签"用），实时更新。
  /// 和笔记页按类别分组一样只按主类别（第一个）算，点进去看到的条数和这里一样；
  /// 自己加了还没用过的类别不列；隐藏书单里的书的笔记不算（笔记页里也看不到它们）
  Stream<Map<String, int>> watchTagCounts() =>
      (db.selectOnly(db.notes).join([
              leftOuterJoin(
                db.books,
                db.books.id.equalsExp(db.notes.bookId),
                useColumns: false,
              ),
              hiddenListJoin(db),
            ])
            ..addColumns([db.notes.tags])
            ..where(db.notes.deletedAt.isNull())
            ..where(hiddenFilter(db, HiddenScope.visible)!))
          .watch()
          .map((rows) {
            final counts = <String, int>{};
            for (final r in rows) {
              final t = decodeTags(r.read(db.notes.tags)).firstOrNull;
              if (t != null) counts[t] = (counts[t] ?? 0) + 1;
            }
            return counts;
          });

  /// 把所有笔记上的类别 [from] 改名成 [to]（[to] 为 null 时去掉）；自己加的类别列表跟着改。
  /// 预设的四类（划线、摘录是自动加的，阅读页靠它们认出划线和摘录）不能改，调用方先挡住。
  /// 改到的笔记更新 updatedAt，跟着同步。返回改了几条
  Future<int> renameTag(String from, String? to) => db.transaction(() async {
    final target = to?.trim();
    final next = target == null || target.isEmpty ? null : target;
    final rows = await (db.select(
      db.notes,
    )..where((n) => n.deletedAt.isNull())).get();
    var n = 0;
    for (final note in rows) {
      final tags = renameTagIn(decodeTags(note.tags), from, next);
      if (tags == null) continue;
      await setTags(note.id, tags);
      n++;
    }
    final custom = await customTags();
    var list = renameTagIn(custom, from, next) ?? custom;
    if (next != null &&
        !presetNoteTags.contains(next) &&
        !list.contains(next)) {
      list = [...list, next];
    }
    if (encodeTags(list) != encodeTags(custom)) {
      await db
          .into(db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: _customTagsKey,
              value: encodeTags(list),
            ),
          );
    }
    return n;
  });

  /// 改原文：PDF 笔记的原文誊写（从文字层提取、AI 誊写或者自己改）
  Future<void> setQuote(String id, String quote) =>
      (db.update(db.notes)..where((n) => n.id.equals(id))).write(
        NotesCompanion(quote: Value(quote), updatedAt: Value(_now())),
      );

  /// 改文字内容（文字笔记的内容，或以后语音转写出的文字）。
  Future<void> setBody(String id, String? body) =>
      (db.update(db.notes)..where((n) => n.id.equals(id))).write(
        NotesCompanion(body: Value(body), updatedAt: Value(_now())),
      );

  /// 换语音（重新录音，或文字笔记合成语音）；旧文件删掉。
  Future<void> setAudio(String id, String? audioPath, int? audioMs) async {
    final old = await byId(id);
    final oldPath = old?.audioPath;
    await (db.update(db.notes)..where((n) => n.id.equals(id))).write(
      NotesCompanion(
        audioPath: Value(audioPath),
        audioMs: Value(audioMs),
        updatedAt: Value(_now()),
      ),
    );
    // 数据库写好以后再删旧录音：写失败时旧录音还在
    if (oldPath != null && oldPath != audioPath) _deleteFile(oldPath);
  }

  /// 删除（软删除，以后同步；录音文件直接删掉；它的关联一起软删除）。
  Future<void> delete(String id) async {
    final n = await byId(id);
    final path = n?.audioPath;
    final now = _now();
    await db.transaction(() async {
      await (db.update(db.notes)..where((x) => x.id.equals(id))).write(
        NotesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          audioPath: const Value(null),
        ),
      );
      // "划线"笔记：书里对应的划线一起删
      await (db.update(db.marks)
            ..where((m) => m.noteId.equals(id) & m.deletedAt.isNull()))
          .write(MarksCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      // 它的关联一起删（两个方向）
      await (db.update(db.noteLinks)..where(
            (l) =>
                l.deletedAt.isNull() &
                (l.fromNote.equals(id) | l.toNote.equals(id)),
          ))
          .write(
            NoteLinksCompanion(deletedAt: Value(now), updatedAt: Value(now)),
          );
    });
    // 数据库写好以后再删录音、原文图片
    if (path != null) _deleteFile(path);
    if (n?.anchor?.isPdf ?? false) _deleteFile(imagePathFor(id));
  }

  /// 删文件失败（被占用、权限）不影响数据：最多留下一个没用的文件
  void _deleteFile(String relative) {
    try {
      final f = File(paths.abs(relative));
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // 忽略
    }
  }
}

final noteRepositoryProvider = Provider<NoteRepository>(
  (ref) => NoteRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(appPathsProvider),
  ),
);

/// 用户自己加的笔记类别（实时更新）
final noteCustomTagsProvider = StreamProvider<List<String>>(
  (ref) => ref.watch(noteRepositoryProvider).watchCustomTags(),
);

/// 每个笔记类别有几条（平板侧栏用）
final noteTagCountsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(noteRepositoryProvider).watchTagCounts(),
);

/// 一本书的笔记（实时更新，阅读页画标记用）。
final bookNotesProvider = StreamProvider.family<List<Note>, String>(
  (ref, bookId) => ref.watch(noteRepositoryProvider).watchBook(bookId),
);
