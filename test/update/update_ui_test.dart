import 'dart:convert';

import 'package:dabeidushu/app/app.dart';
import 'package:dabeidushu/app/app_info.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/update/update_checker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());
  tearDown(() => app.close());

  Future<void> real(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openMe(WidgetTester tester, {required String? served}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...app.overrides,
          updateSupportedProvider.overrideWithValue(true),
          manifestFetcherProvider.overrideWithValue(() async => served),
        ],
        child: const DabeiApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(S.tabMe),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(S.aboutVersionValue(appVersion)), findsOneWidget);
    await tester.tap(find.text(S.aboutVersion));
    await tester.pumpAndSettle();
  }

  testWidgets('我的 → 版本：显示测试版版本号；手动检查发现新版本，提示里写明数据会保留', (tester) async {
    await openMe(
      tester,
      served: jsonEncode({
        'version': '0.9.1',
        'build': appBuild + 1,
        'notes': ['修好了一些问题'],
        'android': {'url': 'https://dabeidushu.com/downloads/x.apk'},
      }),
    );
    expect(find.text(S.updateAuto), findsOneWidget);
    await tester.tap(find.text(S.updateCheck));
    await real(tester);
    expect(find.text(S.updateTitle('0.9.1')), findsWidgets);
    expect(find.text(S.updateKeepData), findsOneWidget);
    expect(find.text('· 修好了一些问题'), findsOneWidget);
    await tester.tap(find.text(S.updateLater));
    await tester.pumpAndSettle();
    // 关掉面板后，"版本"一行显示"有新版本"
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text(S.updateNew), findsOneWidget);
    await app.unmount(tester);
  });

  testWidgets('已经是最新版本：提示一下', (tester) async {
    await openMe(
      tester,
      served: jsonEncode({
        'version': appVersion,
        'build': appBuild,
        'android': {'url': 'https://dabeidushu.com/downloads/x.apk'},
      }),
    );
    await tester.tap(find.text(S.updateCheck));
    await real(tester);
    expect(find.text(S.updateLatest), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await app.unmount(tester);
  });
}
