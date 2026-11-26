import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

NoteAnchor _at(int offset, {int? spine}) => NoteAnchor(
  spine: spine,
  start: ParaPosition(offset, 2, 40),
  end: ParaPosition(offset, 10, 40),
);

void main() {
  late AppDatabase db;
  late Directory dir;
  late NoteRepository repo;

  setUp(() async {
    db = createTestDatabase();
    dir = Directory.systemTemp.createTempSync('dabei_notes_');
    repo = NoteRepository(db, AppPaths(dir.path));
    await db
        .into(db.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            fingerprint: 'fp1',
            format: 'txt',
            title: '青石镇旧事',
            fileSize: 1,
            addedAt: 1,
            updatedAt: 1,
            filePath: const Value('books/b1.txt'),
          ),
        );
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('位置：TXT 和 EPUB 的 JSON 来回一致', () {
    final txt = _at(1234);
    final epub = _at(88, spine: 7);
    expect(NoteAnchor.fromJson(txt.toJson()), txt);
    expect(NoteAnchor.fromJson(epub.toJson()), epub);
    expect(NoteAnchor.fromJson(epub.toJson())!.isEpub, isTrue);
    expect(NoteAnchor.parse('不是 JSON'), isNull);
  });

  test('一本书的笔记按在书里的先后排；搜索笔记内容和被圈住的原文', () async {
    await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _at(900),
      quote: '后面的一句原文',
      body: '第二条笔记',
    );
    await repo.add(
      bookId: 'b1',
      kind: NoteKind.text,
      anchor: _at(100),
      quote: '林远站在渡口',
      body: 'Hello 想法',
    );
    await repo.add(
      bookId: 'b1',
      kind: NoteKind.voice,
      anchor: _at(500),
      quote: '灯火渐渐暗了',
      audioPath: 'notes/x.m4a',
      audioMs: 3000,
    );
    final list = await repo.watchBook('b1').first;
    expect(list.map((n) => n.quote), ['林远站在渡口', '灯火渐渐暗了', '后面的一句原文']);
    expect(list[1].noteKind, NoteKind.voice);

    Future<List<String>> search(String q, {String? book}) async =>
        (await repo.watchSearch(q, bookId: book).first)
            .map((x) => x.note.quote)
            .toList();
    expect(await search('灯火'), ['灯火渐渐暗了'], reason: '按原文找到语音笔记');
    expect(await search('hello'), ['林远站在渡口'], reason: '英文不分大小写');
    expect(await search('笔记'), ['后面的一句原文']);
    expect(await search('', book: 'b1'), ['林远站在渡口', '灯火渐渐暗了', '后面的一句原文']);
    final all = await repo.watchSearch('').first;
    expect(all.first.book?.title, '青石镇旧事');
    expect(await search('100%'), isEmpty, reason: '% 不当通配符');
  });

  test('删除：笔记不再出现，录音文件删掉；换录音时旧文件删掉', () async {
    final rel = repo.audioPathFor('n1');
    File(AppPaths(dir.path).abs(rel))
      ..createSync(recursive: true)
      ..writeAsStringSync('音频');
    final id = await repo.add(
      id: 'n1',
      bookId: 'b1',
      kind: NoteKind.voice,
      anchor: _at(1),
      quote: '原文',
      audioPath: rel,
      audioMs: 1000,
    );

    final rel2 = repo.audioPathFor('n1', ext: 'wav');
    File(AppPaths(dir.path).abs(rel2)).writeAsStringSync('新音频');
    await repo.setAudio(id, rel2, 2000);
    expect(File(AppPaths(dir.path).abs(rel)).existsSync(), isFalse);
    expect((await repo.byId(id))!.audioMs, 2000);

    await repo.delete(id);
    expect(File(AppPaths(dir.path).abs(rel2)).existsSync(), isFalse);
    expect(await repo.watchBook('b1').first, isEmpty);
    expect((await repo.byId(id))!.deletedAt, isNotNull, reason: '软删除，以后同步');
  });
  // 先写数据库、再删录音
  test('删笔记、换录音：数据库写失败时旧录音还在', () async {
    final rel = repo.audioPathFor('n2');
    final audio = File(AppPaths(dir.path).abs(rel))
      ..createSync(recursive: true)
      ..writeAsStringSync('音频');
    final id = await repo.add(
      id: 'n2',
      bookId: 'b1',
      kind: NoteKind.voice,
      anchor: _at(1),
      quote: '原文',
      audioPath: rel,
      audioMs: 1000,
    );
    await db.customStatement(
      'CREATE TRIGGER fail_notes BEFORE UPDATE ON notes '
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    await expectLater(repo.delete(id), throwsA(anything));
    expect(audio.existsSync(), isTrue);
    await expectLater(
      repo.setAudio(id, repo.audioPathFor('n2', ext: 'wav'), 2000),
      throwsA(anything),
    );
    expect(audio.existsSync(), isTrue);
    expect((await repo.byId(id))!.audioPath, rel);

    await db.customStatement('DROP TRIGGER fail_notes');
    await repo.delete(id);
    expect(audio.existsSync(), isFalse);
  });
}
