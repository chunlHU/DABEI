import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/ai/ai_entries.dart';
import 'package:dabeidushu/features/settings/faq_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('首次启动显示空书架，有导入入口；我的页有官网、问答、反馈，版本里有开源许可', (tester) async {
    await app.pump(tester);

    // 标题和底部导航里各有一个"书架"
    expect(find.text(S.bookshelfTitle), findsNWidgets(2));
    expect(find.text(S.bookshelfEmptyTitle), findsOneWidget);
    expect(find.text(S.importBooks), findsOneWidget);
    expect(find.byTooltip(S.importBooks), findsOneWidget);
    // 底部导航：书架 · 笔记 · 我的；"我的"里有我的形象、书单、阅读统计、设置、版本
    final nav = find.byType(NavigationBar);
    expect(
      find.descendant(of: nav, matching: find.text(S.tabNotes)),
      findsOneWidget,
    );
    // AI 小按钮只有一个，放在外层（切页时不跟着页面动）；"我的"页没有
    expect(find.byType(AiFab), findsOneWidget);
    await tester.tap(find.descendant(of: nav, matching: find.text(S.tabMe)));
    await tester.pumpAndSettle();
    expect(find.byType(AiFab), findsNothing);
    expect(find.text(S.profileNoName), findsOneWidget, reason: '我的形象（还没起昵称）');
    expect(find.text(S.meBooklists), findsOneWidget);
    expect(find.text(S.meStats), findsOneWidget);
    expect(find.text(S.aboutVersion), findsOneWidget);
    // 版本下面：官网、常见问题、QQ 群、小红书；开源许可不单占一行，在"版本"里
    for (final t in [S.aboutWebsite, S.aboutFaq, S.aboutQq, S.aboutXhs]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text(S.aboutLicenses), findsNothing);
    await tester.ensureVisible(find.text(S.aboutFaq));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aboutFaq));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.faqQuestions.first));
    await tester.pumpAndSettle();
    expect(find.text(S.faqAnswers.first), findsOneWidget);
    Navigator.of(tester.element(find.byType(FaqPage))).pop();
    await tester.pumpAndSettle();
    // 开源许可页（版本 → 开源许可）
    await tester.ensureVisible(find.text(S.aboutVersion));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aboutVersion));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.aboutLicenses));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LicensePage), findsOneWidget);
    // 许可页一直在转圈读许可文本，不能 pumpAndSettle；直接关掉
    Navigator.of(tester.element(find.byType(LicensePage))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LicensePage), findsNothing);
    Navigator.of(tester.element(find.text(S.aboutLicenses))).pop();
    await tester.pumpAndSettle();
    // 设置：分类默认折叠；没有"开发"分类（技术验证页已去掉）
    await tester.tap(find.text(S.settingsTitle));
    await tester.pumpAndSettle();
    for (final c in [S.catVisual, S.catLayout, S.catControl, S.catPurify]) {
      expect(find.text(c), findsOneWidget);
    }
    expect(find.text(S.setLineHeight), findsNothing, reason: '默认折叠');
    await tester.tap(find.text(S.catLayout));
    await tester.pumpAndSettle();
    expect(find.text(S.setLineHeight), findsOneWidget);
    // 字重紧跟在字号下面
    final size = tester.getTopLeft(find.text(S.setFontSize)).dy;
    final weight = tester.getTopLeft(find.text(S.setFontWeight)).dy;
    final line = tester.getTopLeft(find.text(S.setLineHeight)).dy;
    expect(size < weight && weight < line, isTrue);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('开发'), findsNothing);
    // 没有"听书"一类（语速在听书面板里调）；AI 助手展开就是模型列表，不用再点进一层
    expect(find.text('听书'), findsNothing);
    await tester.tap(find.text(S.aiTitle));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text(S.aiMyModels), findsOneWidget);
    expect(find.text(S.aiImageModels), findsOneWidget);

    await app.unmount(tester);
  });

  testWidgets('从微信"用其他应用打开"：系统交来的 content:// 地址不当成页面，留在书架', (tester) async {
    await app.pump(tester);
    final msg = const JSONMethodCodec().encodeMethodCall(
      const MethodCall('pushRouteInformation', {
        'location':
            'content://0@com.tencent.mm.external.fileprovider/attachment/a.pdf',
        'state': null,
      }),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      msg,
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Page Not Found'), findsNothing);
    expect(find.text(S.bookshelfEmptyTitle), findsOneWidget);
    await app.unmount(tester);
  });

  test('打包的许可证文本都是合法的 UTF-8（不然许可页只显示一行报错）', () {
    final files = [
      ...Directory('assets/licenses')
          .listSync(recursive: true)
          .whereType<File>(),
      File('assets/fonts/Inter-OFL.txt'),
    ];
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(
        () => utf8.decode(f.readAsBytesSync()),
        returnsNormally,
        reason: f.path,
      );
    }
  });
}
