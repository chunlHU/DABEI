import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/feature_flags.dart';
import 'package:dabeidushu/app/router.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/reader/txt_reader_view.dart';
import 'package:dabeidushu/features/sync/account_page.dart';
import 'package:dabeidushu/features/sync/sync_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fixtures.dart';
import '../helpers/reader_tester.dart';
import '../helpers/test_app.dart';

void main() {
  // 同步在单机版里关着；这些测试验证留着的同步引擎，打开开关
  setUpAll(() => FeatureFlags.sync = true);
  tearDownAll(() => FeatureFlags.sync = false);
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  SyncStore store() => SyncStore(app.db, app.paths);

  group('我的账号', () {
    testWidgets('账号页（这一版"我的"里没有入口，代码留着）：没登录时是登录页；手机号不对时提示', (tester) async {
      await app.pump(tester);
      unawaited(
        GoRouter.of(tester.element(find.byType(NavigationBar)))
            .push(AppRoutes.account),
      );
      await tester.pumpAndSettle();
      expect(find.text('登录'), findsWidgets);
      expect(find.byKey(const Key('server')), findsOneWidget);
      expect(find.byKey(const Key('phone')), findsOneWidget);
      expect(find.byKey(const Key('code')), findsOneWidget);
      expect(find.textContaining('书籍文件和正文不会上传'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('phone')), '1380013');
      await tester.tap(find.text('获取验证码'));
      await tester.pump();
      expect(find.text('请输入 11 位手机号'), findsOneWidget);

      // 手机号只能输数字、最多 11 位
      await tester.enterText(
        find.byKey(const Key('phone')),
        '138-0013-8000-99',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('phone')))
            .controller!
            .text,
        '13800138000',
      );
      await app.unmount(tester);
    });

    testWidgets('已登录：显示手机号、同步开关、立即同步、退出登录、注销账号；退出后回到登录页，本机书还在', (tester) async {
      await app.addBook('b1', '星海');
      final s = store();
      await tester.runAsync(() async {
        await s.setMeta('account.access', 'x');
        await s.setMeta('account.refresh', 'y');
        await s.setMeta('account.phone', '138****8000');
        await s.start();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: app.overrides,
          child: const MaterialApp(home: AccountPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('138****8000'), findsOneWidget);
      expect(find.text('同步'), findsOneWidget);
      expect(find.text('立即同步'), findsOneWidget);
      // 没填服务器地址：同步失败的原因显示在这里
      expect(find.text('还没有填服务器地址'), findsOneWidget);
      expect(find.text('注销账号'), findsOneWidget);

      // 关掉同步：不再记录本机改动
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('同步已关闭，本机的改动不会上传'), findsOneWidget);
      expect(await tester.runAsync(() => s.meta('sync.track')), isNull);

      await tester.tap(find.text('退出登录'));
      await tester.pumpAndSettle();
      expect(find.textContaining('这台手机上的书、进度和笔记都会保留'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '退出登录'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('phone')), findsOneWidget);
      expect(await tester.runAsync(() => s.meta('account.access')), isNull);
      expect(
        await tester.runAsync(
          () => BookRepository(app.db, app.paths).byId('b1'),
        ),
        isNotNull,
      );
      await app.unmount(tester);
    });

    test('上次同步时间的显示', () {
      final now = DateTime(2026, 11, 13, 15, 30);
      int ago(Duration d) => now.subtract(d).millisecondsSinceEpoch;
      expect(formatSyncTime(ago(const Duration(seconds: 20)), now), '刚刚');
      expect(formatSyncTime(ago(const Duration(minutes: 5)), now), '5 分钟前');
      expect(formatSyncTime(ago(const Duration(hours: 3)), now), '今天 12:30');
      expect(
        formatSyncTime(DateTime(2026, 11, 2, 8, 5).millisecondsSinceEpoch, now),
        '11月2日 08:05',
      );
    });
  });

  testWidgets('打开书时：其他设备读到了更后面，提示是否跳转；点"跳转"跳过去，只提示一次', (tester) async {
    await app.addBook('b1', '测试书');
    final file = File(app.paths.abs(p.join(AppPaths.booksDir, 'b1.txt')))
      ..writeAsBytesSync(TxtFixtures.bytes('std_chinese_gbk'));
    final target = file.lengthSync() ~/ 2;
    final s = store();
    await tester.runAsync(() async {
      await BookRepository(
        app.db,
        app.paths,
      ).saveTxtProgress('b1', const ParaPosition(0), 0);
      await s.setMeta(
        'rp:b1',
        jsonEncode({
          'l': jsonEncode(ReadingLocation(ParaPosition(target)).toJson()),
          'p': 0.5,
          't': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    });
    final book = await tester.runAsync(
      () => app.db.select(app.db.books).getSingle(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(home: TxtReaderView(book: book!)),
      ),
    );
    await waitFor(
      tester,
      () async => find.textContaining('其他设备读到了').evaluate().isNotEmpty,
      reason: '没有提示',
    );
    expect(find.textContaining('50%'), findsOneWidget);
    final before = currentPainter(tester)!.page.startOffset;
    expect(before, lessThan(target ~/ 2));

    // 等提示条滑进来
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('跳转'));
    await waitFor(
      tester,
      () async => (currentPainter(tester)?.page.startOffset ?? 0) > target ~/ 2,
      reason: '没有跳过去',
    );
    await tester.pump(const Duration(seconds: 1));
    await waitFor(
      tester,
      () async => await s.meta('rp:b1') == null,
      reason: '提示过的进度没有清掉',
    );
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });
}
