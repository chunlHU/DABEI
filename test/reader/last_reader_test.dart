import 'package:dabeidushu/app/app.dart';
import 'package:dabeidushu/app/builtin_labels.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/resource_kind.dart';
import 'package:dabeidushu/features/bookshelf/import/import_controller.dart';
import 'package:dabeidushu/features/reader/last_reader.dart';
import 'package:dabeidushu/features/reader/reader_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

/// 在阅读页里关掉 App，下次打开回到那本书
void main() {
  late TestApp app;
  late BookRepository repo;

  setUp(() {
    app = TestApp();
    repo = BookRepository(app.db, app.paths);
  });
  tearDown(() => app.close());

  test('进阅读页记下，退出时清掉；记的是别的书时不清；书没了不回', () async {
    await app.addBook('a', '甲');
    await app.addBook('b', '乙');
    await app.addBook('c', '丙', withFile: false);
    expect(await LastReader.toRestore(repo), isNull);

    await LastReader.opened(repo, 'a');
    expect(await LastReader.toRestore(repo), 'a');
    // 从甲直接开了乙，甲后退出：还记着乙
    await LastReader.opened(repo, 'b');
    await LastReader.closed(repo, 'a');
    expect(await LastReader.toRestore(repo), 'b');
    await LastReader.closed(repo, 'b');
    expect(await LastReader.toRestore(repo), isNull);

    // 本机没有文件的书、删掉的书：不回，并且清掉
    await LastReader.opened(repo, 'c');
    expect(await LastReader.toRestore(repo), isNull);
    expect(await repo.getSetting(LastReader.key), isNull);
    await LastReader.opened(repo, 'nope');
    expect(await LastReader.toRestore(repo), isNull);
  });

  testWidgets('上次在阅读页里关掉 App：打开 App 直接回到那本书', (tester) async {
    await tester.runAsync(() async {
      await app.addBook('a', '甲');
      await LastReader.opened(repo, 'a');
    });
    await app.pump(tester);
    for (var i = 0; i < 10 && find.byType(ReaderPage).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(tester.widget<ReaderPage>(find.byType(ReaderPage)).bookId, 'a');
    await app.unmount(tester);
  });

  testWidgets('从别的 App 打开 PDF：先问是书籍还是文献，选好再打开', (tester) async {
    await tester.runAsync(() => app.addBook('p', '报告', format: 'pdf'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          importControllerProvider.overrideWith(_FakeImport.new),
        ],
        child: const DabeiApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    (container.read(importControllerProvider.notifier) as _FakeImport).done(
      const ImportNotice(1, '已导入', openBookId: 'p', newPdfs: [('p', '报告')]),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(S.pdfKindTitle(1)), findsOneWidget);
    expect(find.byType(ReaderPage), findsNothing, reason: '还没选类别时不打开');
    await tester.tap(find.text(builtinLabel(ResourceKind.paper.label)));
    for (var i = 0; i < 10 && find.byType(ReaderPage).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ReaderPage), findsOneWidget);
    await app.unmount(tester);
  });
}

/// 不真的导入：直接给出导入完成的提示
class _FakeImport extends ImportController {
  void done(ImportNotice notice) =>
      state = ImportState(tasks: const [], notice: notice);
}
