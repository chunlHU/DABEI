import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/features/sync/cloud_config.dart';
import 'package:dabeidushu/features/sync/cloud_sync_controller.dart';
import 'package:dabeidushu/features/sync/cloud_sync_page.dart';
import 'package:dabeidushu/features/sync/sync_backend.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/memory_backend.dart';
import '../helpers/test_app.dart';

const dav = CloudConfig(
  kind: CloudKind.webdav,
  url: 'https://dav.example.com/dav/',
  user: 'me@example.com',
  secret: 'app-password',
);

void main() {
  late TestApp app;
  late MemoryBackend cloud;
  late ProviderContainer c;
  var onWifi = false;

  setUp(() {
    app = TestApp();
    cloud = MemoryBackend();
    onWifi = false;
    c = ProviderContainer(
      overrides: [
        ...app.overrides,
        cloudBackendFactoryProvider.overrideWithValue((_) => cloud),
        onWifiProvider.overrideWithValue(() async => onWifi),
      ],
    );
  });

  tearDown(() async {
    c.dispose();
    await app.close();
  });

  CloudSyncController ctrl() => c.read(cloudSyncProvider.notifier);

  group('控制器', () {
    test('连接后保存设置、上传全部；密码存在单独的文件里，不进数据库（备份不会带出去）', () async {
      await app.addBook('b1', '书一');
      await ctrl().load();
      await ctrl().connect(dav);
      await ctrl().sync();
      final s = c.read(cloudSyncProvider);
      expect(s.on, isTrue);
      expect(s.lastAt, isNotNull);
      expect(s.problem, isNull);
      expect(
        cloud.files.keys.where((k) => k.contains('/changes/')),
        isNotEmpty,
      );
      final saved = await CloudConfigFile(app.paths).load();
      expect(saved!.secret, 'app-password');
      final meta = await app.db.select(app.db.syncMeta).get();
      expect(meta.map((m) => m.value).join(), isNot(contains('app-password')));
    });

    test('连不上：不保存设置，报原因', () async {
      cloud.failNextPut = const SyncFailure(SyncProblem.auth, '401');
      await ctrl().load();
      await expectLater(ctrl().connect(dav), throwsA(isA<SyncFailure>()));
      expect(c.read(cloudSyncProvider).on, isFalse);
      expect(await CloudConfigFile(app.paths).load(), isNull);
    });

    test('同步失败记在状态里；下次成功后清掉', () async {
      await ctrl().load();
      await ctrl().connect(dav);
      await ctrl().sync();
      await app.addBook('b2', '书二');
      cloud.failNextPut = const SyncFailure(SyncProblem.busy, '503');
      await ctrl().sync();
      expect(c.read(cloudSyncProvider).problem, SyncProblem.busy);
      await ctrl().sync();
      expect(c.read(cloudSyncProvider).problem, isNull);
    });

    test('书籍文件：没连 Wi-Fi 不传，连上再传', () async {
      await app.addBook('b1', '书一');
      await ctrl().load();
      await ctrl().connect(dav);
      await ctrl().sync();
      await ctrl().setSyncFiles(true);
      await ctrl().sync();
      expect(c.read(cloudSyncProvider).waitingWifi, isTrue);
      expect(cloud.files.keys.where((k) => k.startsWith('files/')), isEmpty);
      onWifi = true;
      await ctrl().sync();
      expect(c.read(cloudSyncProvider).waitingWifi, isFalse);
      expect(
        cloud.files.keys.where((k) => k.startsWith('files/')),
        hasLength(1),
      );
    });

    test('退到后台：没有改动时一个请求都不发', () async {
      await ctrl().load();
      await ctrl().connect(dav);
      await ctrl().sync();
      cloud.calls.clear();
      await ctrl().sync(pushOnly: true);
      expect(cloud.calls, isEmpty);
    });

    test('停止同步：删掉设置，不再记录改动；本机的书还在', () async {
      await app.addBook('b1', '书一');
      await ctrl().load();
      await ctrl().connect(dav);
      await ctrl().sync();
      await ctrl().disconnect();
      expect(c.read(cloudSyncProvider).on, isFalse);
      expect(await CloudConfigFile(app.paths).load(), isNull);
      expect(await app.db.select(app.db.books).get(), hasLength(1));
      // 关着同步时生命周期回调什么都不做
      ctrl().onLifecycle(AppLifecycleState.resumed);
      expect(c.read(cloudSyncProvider).running, isFalse);
    });
  });

  group('页面', () {
    Future<void> pumpPage(WidgetTester tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: CloudSyncPage()),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    testWidgets('没开启：显示表单；没填完整就点连接，提示填完整', (tester) async {
      await pumpPage(tester);
      expect(find.text(S.cloudIntro), findsOneWidget);
      await tester.tap(find.text(S.cloudConnect));
      await tester.pump();
      expect(find.text(S.cloudErrBadConfig), findsOneWidget);
      // S3 多了存储桶、区域
      await tester.tap(find.text(S.cloudKindS3));
      await tester.pump();
      expect(find.text(S.cloudBucket), findsOneWidget);
      expect(find.text(S.cloudRegion), findsOneWidget);
    });

    testWidgets('填好 WebDAV 连接：显示同步状态和设备', (tester) async {
      await pumpPage(tester);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'https://dav.example.com/dav/');
      await tester.enterText(fields.at(1), 'me@example.com');
      await tester.enterText(fields.at(2), 'pw');
      await tester.tap(find.text(S.cloudConnect));
      for (
        var i = 0;
        i < 30 && find.text(S.cloudThisDevice).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('dav.example.com'), findsOneWidget);
      expect(find.text(S.cloudSyncNow), findsOneWidget);
      expect(find.text(S.cloudThisDevice), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('http 地址提示不加密', (tester) async {
      await pumpPage(tester);
      await tester.enterText(
        find.byType(TextField).first,
        'http://192.168.1.5:5005/',
      );
      await tester.pump();
      expect(find.text(S.cloudPlainHttp), findsOneWidget);
    });
  });

  test('出错说明：带上状态码；网络类的不带系统原文', () {
    expect(
      syncProblemText(SyncProblem.auth, '401'),
      S.cloudErrWithDetail(S.cloudErrAuth, '401'),
    );
    expect(
      syncProblemText(SyncProblem.network, 'Connection refused'),
      S.cloudErrNetwork,
    );
  });

  test('配置文件坏了当作没开同步', () async {
    final paths = AppPaths(app.dir.path);
    File(paths.abs('sync/cloud.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync('{坏的');
    expect(await CloudConfigFile(paths).load(), isNull);
    expect(c.read(appPathsProvider).base, app.dir.path);
  });
}
