import 'dart:convert';

import 'package:dabeidushu/app/app_info.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:dabeidushu/features/update/update_checker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

String manifest({
  String version = '0.9.1',
  int build = appBuild + 1,
  String url = 'https://dabeidushu.com/downloads/dabeidushu-0.9.1.apk',
}) => jsonEncode({
  'version': version,
  'build': build,
  'date': '2026-12-01',
  'notes': ['修好了一些问题', ' ', '新增了一些功能'],
  'android': {'url': url, 'size': 50000000, 'sha256': 'abc'},
});

void main() {
  group('版本清单', () {
    test('正常的清单', () {
      final info = UpdateInfo.parse(manifest())!;
      expect(info.version, '0.9.1');
      expect(info.build, appBuild + 1);
      expect(info.notes, ['修好了一些问题', '新增了一些功能']);
      expect(info.size, 50000000);
    });

    test('下载地址不是 https、不是官网或 GitHub、格式不对：都不认', () {
      expect(
        UpdateInfo.parse(manifest(url: 'http://dabeidushu.com/a.apk')),
        isNull,
      );
      expect(
        UpdateInfo.parse(manifest(url: 'https://evil.example.com/a.apk')),
        isNull,
      );
      // 只是名字里带官网域名的其他网站也不认
      for (final u in [
        'https://evildabeidushu.com/a.apk',
        'https://dabeidushu.com.evil.example/a.apk',
        'https://github.com.evil.example/a.apk',
      ]) {
        expect(UpdateInfo.parse(manifest(url: u)), isNull, reason: u);
      }
      expect(UpdateInfo.parse('<html>404</html>'), isNull);
      expect(UpdateInfo.parse('{"version": "1.0"}'), isNull);
      expect(UpdateInfo.parse(manifest(build: 0)), isNull);
    });

    test('官网、官网的子域名、GitHub 都认', () {
      for (final u in [
        'https://dabeidushu.com/downloads/a.apk',
        'https://www.dabeidushu.com/downloads/a.apk',
        'https://dl.dabeidushu.com/a.apk',
        'https://github.com/owner/repo/releases/download/v1/a.apk',
      ]) {
        expect(UpdateInfo.parse(manifest(url: u))?.url, u, reason: u);
      }
    });
  });

  group('检查更新', () {
    late AppDatabase db;
    late ProviderContainer c;
    String? served;
    var fetched = 0;

    setUp(() {
      db = createTestDatabase();
      served = manifest();
      fetched = 0;
      c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          updateSupportedProvider.overrideWithValue(true),
          manifestFetcherProvider.overrideWithValue(() async {
            fetched++;
            return served;
          }),
        ],
      );
    });

    tearDown(() async {
      c.dispose();
      await db.close();
    });

    UpdateController ctl() => c.read(updateControllerProvider.notifier);

    test('有新版本就提示，12 小时内不重复检查', () async {
      var t = DateTime(2026, 12, 1, 8);
      ctl().now = () => t;
      expect((await ctl().autoCheck())?.version, '0.9.1');
      expect(c.read(updateControllerProvider).available?.version, '0.9.1');
      t = t.add(const Duration(hours: 2));
      expect(await ctl().autoCheck(), isNull);
      expect(fetched, 1);
      t = t.add(const Duration(hours: 11));
      expect(await ctl().autoCheck(), isNotNull);
      expect(fetched, 2);
    });

    test('清单里的版本不比现在新：不提示', () async {
      served = manifest(version: appVersion, build: appBuild);
      expect(await ctl().autoCheck(), isNull);
      expect(c.read(updateControllerProvider).available, isNull);
    });

    test('跳过的版本自动检查时不再提示，手动检查时照样显示；更新的版本又会提示', () async {
      var t = DateTime(2026, 12, 1);
      ctl().now = () => t;
      final info = (await ctl().autoCheck())!;
      await ctl().skip(info);
      t = t.add(const Duration(days: 1));
      expect(await ctl().autoCheck(), isNull);
      expect((await ctl().checkNow())?.version, '0.9.1');
      served = manifest(version: '0.9.2', build: appBuild + 2);
      t = t.add(const Duration(days: 1));
      expect((await ctl().autoCheck())?.version, '0.9.2');
    });

    test('关掉自动检查就不联网', () async {
      await ctl().setAuto(false);
      expect(await ctl().autoCheck(), isNull);
      expect(fetched, 0);
      expect(c.read(updateControllerProvider).auto, isFalse);
    });

    test('连不上：自动检查不打扰，手动检查报错', () async {
      served = null;
      expect(await ctl().autoCheck(), isNull);
      await expectLater(ctl().checkNow(), throwsA(isA<UpdateCheckFailed>()));
    });

    test('不支持的平台（iOS 走 App Store）不检查', () async {
      final ios = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          updateSupportedProvider.overrideWithValue(false),
          manifestFetcherProvider.overrideWithValue(() async {
            fetched++;
            return served;
          }),
        ],
      );
      addTearDown(ios.dispose);
      expect(
        await ios.read(updateControllerProvider.notifier).autoCheck(),
        isNull,
      );
      expect(fetched, 0);
    });
  });
}
