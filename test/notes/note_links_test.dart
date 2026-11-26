import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_links.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late Directory dir;
  late NoteRepository notes;
  late NoteLinkRepository links;

  setUp(() async {
    db = createTestDatabase();
    dir = Directory.systemTemp.createTempSync('dabei_links_');
    notes = NoteRepository(db, AppPaths(dir.path));
    links = NoteLinkRepository(db);
    await db
        .into(db.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            fingerprint: 'fp1',
            format: 'txt',
            title: '星海',
            fileSize: 1,
            addedAt: 1,
            updatedAt: 1,
          ),
        );
    for (final id in ['a', 'b', 'c', 'd']) {
      await notes.add(
        id: id,
        bookId: 'b1',
        kind: NoteKind.text,
        anchor: const NoteAnchor(
          start: ParaPosition(0, 0, 10),
          end: ParaPosition(0, 5, 10),
        ),
        quote: '原文$id',
        body: '想法$id',
      );
    }
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  List<String> ids(List<NoteWithBook> list) =>
      [for (final n in list) n.note.id]..sort();

  test('在 a 里 @ b、c：a 的"链接到"是 b、c；b 的"被引用"是 a（双向显示）', () async {
    await links.link('a', ['b', 'c']);
    final a = await links.watchRelations('a').first;
    expect(ids(a.outgoing), ['b', 'c']);
    expect(a.incoming, isEmpty);
    final b = await links.watchRelations('b').first;
    expect(b.outgoing, isEmpty);
    expect(ids(b.incoming), ['a']);
    expect(b.incoming.single.book!.title, '星海');
  });

  test('同一个方向只存一条；自己不能关联自己；互相 @ 的只算在"链接到"里', () async {
    await links.link('a', ['b', 'b', 'a']);
    await links.link('a', ['b']);
    expect(await db.select(db.noteLinks).get(), hasLength(1));
    await links.link('b', ['a']);
    final a = await links.watchRelations('a').first;
    expect(ids(a.outgoing), ['b']);
    expect(a.incoming, isEmpty);
  });

  test('取消关联：两个方向一起取消；再关联时恢复原来那条', () async {
    await links.link('a', ['b']);
    await links.link('b', ['a']);
    await links.unlink('b', 'a');
    expect((await links.watchRelations('a').first).outgoing, isEmpty);
    expect((await links.watchRelations('b').first).outgoing, isEmpty);
    expect(await links.activeLinks(), isEmpty);
    await links.link('a', ['b']);
    final rows = await db.select(db.noteLinks).get();
    expect(rows, hasLength(2), reason: '恢复原来的，不新加');
    expect(rows.where((l) => l.deletedAt == null), hasLength(1));
  });

  test('删除笔记：它的关联一起删；删除前能列出有关联的笔记', () async {
    await links.link('a', ['b', 'c']);
    await links.link('d', ['a']);
    expect(ids(await links.relatedOf('a')), ['b', 'c', 'd']);
    await notes.delete('b');
    final a = await links.watchRelations('a').first;
    expect(ids(a.outgoing), ['c']);
    final rows = await (db.select(
      db.noteLinks,
    )..where((l) => l.toNote.equals('b'))).get();
    expect(rows.single.deletedAt, isNotNull);
    expect(await links.watchLinkedIds().first, {'a', 'c', 'd'});
  });

  test('有关联的笔记：两头都还在的才算', () async {
    expect(await links.watchLinkedIds().first, isEmpty);
    await links.link('a', ['b']);
    await links.link('c', ['d']);
    expect(await links.watchLinkedIds().first, {'a', 'b', 'c', 'd'});
    // 笔记被删、关联还没删（比如同步过来的）：也不算
    await (db.update(db.notes)..where((n) => n.id.equals('d'))).write(
      const NotesCompanion(deletedAt: Value(9)),
    );
    expect(await links.watchLinkedIds().first, {'a', 'b'});
    expect(await links.activeLinks(), hasLength(1));
  });

  test('笔记位置：原文上下文、章节名、百分比存进去能读出来；旧笔记没有这些也能读', () {
    const a = NoteAnchor(
      spine: 2,
      start: ParaPosition(10, 3, 40),
      end: ParaPosition(10, 9, 40),
      prefix: '前面的字',
      suffix: '后面的字',
      chapter: '第三章 黑暗森林',
      percent: 0.423456,
    );
    final back = NoteAnchor.parse(jsonEncode(a.toJson()))!;
    expect(back, a);
    expect(back.prefix, '前面的字');
    expect(back.suffix, '后面的字');
    expect(back.chapter, '第三章 黑暗森林');
    expect(back.percent, closeTo(0.4235, 0.00001));
    final old = NoteAnchor.parse(
      '{"t":"txt","o":1,"c":0,"l":5,"eo":1,"ec":3,"el":5}',
    )!;
    expect(old.prefix, isNull);
    expect(old.chapter, isNull);
  });
}
