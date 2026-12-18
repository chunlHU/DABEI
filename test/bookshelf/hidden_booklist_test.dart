import 'dart:convert';
import 'dart:math';

import 'package:dabeidushu/app/app.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/hidden_books.dart';
import 'package:dabeidushu/features/bookshelf/hidden_lock.dart';
import 'package:dabeidushu/features/bookshelf/library.dart';
import 'package:dabeidushu/features/notes/note_links.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/last_reader.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

String hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

/// 不弹系统界面的手机验证
class _FakeAuth extends DeviceAuth {
  var calls = 0;

  @override
  bool get busy => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<bool> hasBiometrics() async => true;

  @override
  Future<bool> authenticate(String reason, {bool biometricOnly = false}) async {
    calls++;
    return true;
  }
}

NoteAnchor _anchor(int pos) =>
    NoteAnchor(start: ParaPosition(pos, 0, 10), end: ParaPosition(pos, 2, 10));

void main() {
  group('密码', () {
    test('PBKDF2-HMAC-SHA256 和公开的测试向量一致', () {
      expect(
        hex(pbkdf2('password', utf8.encode('salt'), 1)),
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
      );
      expect(
        hex(pbkdf2('password', utf8.encode('salt'), 2)),
        'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
      );
    });

    test('任何字符都能当密码，原样比较；存的不是密码本身', () {
      for (final pw in ['1', ' 有空格 ', '😀密码ABC!@#', 'a' * 200]) {
        final lock = HiddenLock.create(pw, rounds: 10, random: Random(1));
        expect(lock.verify(pw), isTrue, reason: pw);
        expect(lock.verify(pw.trim() == pw ? '$pw ' : pw.trim()), isFalse);
        final raw = jsonEncode(lock.toJson());
        if (pw.length > 3) expect(raw.contains(pw.trim()), isFalse);
        final back = HiddenLock.fromJson(jsonDecode(raw))!;
        expect(back.verify(pw), isTrue);
      }
    });

    test('盐每次不同，同一个密码存出来不一样；读不懂的记录当成没设', () {
      final a = HiddenLock.create('1234', rounds: 10);
      final b = HiddenLock.create('1234', rounds: 10);
      expect(hex(a.hash), isNot(hex(b.hash)));
      expect(HiddenLock.fromJson({'salt': 'x'}), isNull);
      expect(HiddenLock.fromJson('乱码'), isNull);
    });

    test('改密码保留面容 / 指纹的开关', () async {
      final app = TestApp();
      final c = ProviderContainer(overrides: app.overrides);
      final n = c.read(hiddenLockProvider.notifier);
      await c.read(hiddenLockProvider.future);
      await n.setPassword('旧密码');
      await n.setBiometric(true);
      await n.setPassword('新密码');
      expect(await n.verify('旧密码'), isFalse);
      expect(await n.verify('新密码'), isTrue);
      expect(c.read(hiddenLockProvider).value!.biometric, isTrue);
      c.dispose();
      await app.close();
    });
  });

  group('隐藏书单里的书哪里都看不到', () {
    late TestApp app;
    late BookRepository books;
    late LibraryRepository lib;
    late NoteRepository notes;

    setUp(() async {
      app = TestApp();
      books = BookRepository(app.db, app.paths);
      lib = LibraryRepository(app.db);
      notes = NoteRepository(app.db, app.paths);
      await app.addBook('a', '青石镇旧事');
      await app.addBook('b', '云岚山记', addedAt: 2);
    });
    tearDown(() => app.close());

    Future<List<String>> titles(Stream<List<ShelfItem>> s) async => [
      for (final i in await s.first) i.book.title,
    ];

    test('书架、书单列表、笔记、笔记类别计数', () async {
      final na = await notes.add(
        bookId: 'a',
        kind: NoteKind.text,
        anchor: _anchor(0),
        quote: '石桥',
        body: '甲',
        tags: ['心得'],
      );
      await notes.add(
        bookId: 'b',
        kind: NoteKind.text,
        anchor: _anchor(0),
        quote: '山路',
        body: '乙',
        tags: ['心得'],
      );
      await lib.createBooklist('今年想读', books: ['fp-a', 'fp-b']);
      // 还没有隐藏书单时照常
      expect(await titles(books.watchShelf()), ['云岚山记', '青石镇旧事']);

      await lib.ensureHiddenBooklist();
      await lib.addToBooklist(hiddenBooklistId, ['fp-a']);
      expect(await titles(books.watchShelf()), ['云岚山记']);
      expect(await titles(books.watchShelf(scope: HiddenScope.hidden)), [
        '青石镇旧事',
      ]);
      expect(
        await titles(books.watchShelf(scope: HiddenScope.all)),
        hasLength(2),
      );
      expect(
        [for (final l in await lib.watchBooklists().first) l.name],
        ['今年想读'],
      );

      final visible = await notes.watchSearch('').first;
      expect([for (final n in visible) n.note.body], ['乙']);
      final hidden = await notes
          .watchSearch('', scope: HiddenScope.hidden)
          .first;
      expect([for (final n in hidden) n.note.id], [na]);
      expect(await notes.watchSearch('石桥').first, isEmpty);
      // 打开这本书时照样看得到它的笔记
      expect(await notes.watchSearch('', bookId: 'a').first, hasLength(1));
      expect(await notes.watchTagCounts().first, {'心得': 1});

      // 移出隐藏书单就回到书架
      await lib.removeFromBooklist(hiddenBooklistId, ['fp-a']);
      expect(await titles(books.watchShelf()), hasLength(2));
    });

    test('书架的查询流跟着隐藏书单变', () async {
      await lib.ensureHiddenBooklist();
      final stream = books.watchShelf().map((l) => l.length);
      final seen = <int>[];
      final sub = stream.listen(seen.add);
      await pumpEventQueue();
      await lib.addToBooklist(hiddenBooklistId, ['fp-b']);
      await pumpEventQueue();
      await sub.cancel();
      expect(seen.first, 2);
      expect(seen.last, 1);
    });

    test('隐藏书单建一次；以前删掉的（旧版 App 上当普通书单删的）恢复', () async {
      await lib.ensureHiddenBooklist();
      await lib.addToBooklist(hiddenBooklistId, ['fp-a']);
      await lib.ensureHiddenBooklist();
      expect(await hiddenFingerprints(app.db), {'fp-a'});
      await lib.deleteBooklist(hiddenBooklistId);
      expect(await lib.watchHiddenBooklist().first, isNull);
      expect(await titles(books.watchShelf()), hasLength(2));
      await lib.ensureHiddenBooklist();
      expect(await lib.watchHiddenBooklist().first, isNotNull);
    });

    test('启动时不直接回到隐藏的书', () async {
      await LastReader.opened(books, 'a');
      await lib.ensureHiddenBooklist();
      await lib.addToBooklist(hiddenBooklistId, ['fp-a']);
      expect(await LastReader.toRestore(books), isNull);
      await LastReader.opened(books, 'b');
      expect(await LastReader.toRestore(books), 'b');
    });

    test('双链：平时的笔记旁边不列隐藏的笔记，隐藏的笔记旁边都列', () async {
      final na = await notes.add(
        bookId: 'a',
        kind: NoteKind.text,
        anchor: _anchor(0),
        quote: '石桥',
      );
      final nb = await notes.add(
        bookId: 'b',
        kind: NoteKind.text,
        anchor: _anchor(0),
        quote: '山路',
      );
      final links = NoteLinkRepository(app.db);
      await links.link(nb, [na]);
      await lib.ensureHiddenBooklist();
      await lib.addToBooklist(hiddenBooklistId, ['fp-a']);
      final fromB = await links.watchRelations(nb).first;
      expect(fromB.outgoing, isEmpty);
      final fromA = await links.watchRelations(na).first;
      expect([for (final n in fromA.incoming) n.note.id], [nb]);
      expect(await links.relatedOf(nb), hasLength(1), reason: '删除前提醒要列全');
    });
  });

  group('界面', () {
    late TestApp app;
    late _FakeAuth auth;
    setUp(() {
      app = TestApp();
      auth = _FakeAuth();
    });
    tearDown(() => app.close());

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...app.overrides,
            deviceAuthProvider.overrideWithValue(auth),
          ],
          child: const DabeiApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openBooklists(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('我的'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('书单'));
      await tester.pumpAndSettle();
    }

    testWidgets('第一次点隐藏书单设密码，设好直接进去；锁上后输密码打开', (tester) async {
      await app.addBook('a', '青石镇旧事');
      await pump(tester);
      await openBooklists(tester);
      expect(find.text('隐藏书单'), findsOneWidget);

      await tester.tap(find.text('隐藏书单'));
      await tester.pumpAndSettle();
      expect(find.text('设置隐藏书单的密码'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '芝麻 开门');
      await tester.enterText(fields.at(1), '芝麻开门');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.text('两次输的不一样'), findsOneWidget);
      await tester.enterText(fields.at(1), '芝麻 开门');
      await tester.tap(find.text('确定'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('书'), findsOneWidget, reason: '进了隐藏书单，分书和笔记两栏');
      expect(find.text('笔记'), findsWidgets);

      // 退到后台就锁上
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('输入密码打开隐藏书单'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '芝麻开门');
      await tester.pump();
      await tester.tap(find.text('打开'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('密码不对'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '芝麻 开门');
      await tester.pump();
      await tester.tap(find.text('打开'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('隐藏书单里还没有书。', findRichText: true), findsNothing);
      expect(find.textContaining('隐藏书单里还没有书'), findsOneWidget);
      await app.unmount(tester);
    });

    testWidgets('忘记密码：手机验证身份后重设', (tester) async {
      final c = ProviderContainer(overrides: app.overrides);
      await c.read(hiddenLockProvider.future);
      await c.read(hiddenLockProvider.notifier).setPassword('old');
      c.dispose();
      await LibraryRepository(app.db).ensureHiddenBooklist();
      await pump(tester);
      await openBooklists(tester);
      await tester.tap(find.text('隐藏书单'));
      await tester.pumpAndSettle();
      expect(find.text('输入密码打开隐藏书单'), findsOneWidget);
      await tester.tap(find.text('忘记密码'));
      await tester.pumpAndSettle();
      expect(auth.calls, 1);
      expect(find.text('设置新密码'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(fields.evaluate().length - 2), 'new');
      await tester.enterText(fields.last, 'new');
      await tester.tap(find.text('确定'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('隐藏书单里还没有书'), findsOneWidget);
      await app.unmount(tester);
    });
  });
}
