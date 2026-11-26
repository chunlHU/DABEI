import 'package:dabeidushu/app/builtin_labels.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/strings_en.dart';
import 'package:dabeidushu/app/strings_zh_hans.dart';
import 'package:dabeidushu/features/settings/app_language.dart';
import 'package:dabeidushu/features/stats/reading_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

// 界面语言：简体、繁体、英文
void main() {
  tearDown(() => S.language = AppLanguage.zhHans);

  test('三种语言的文案、数字和自带的标签', () {
    expect(S.bookshelfTitle, '书架');
    expect(S.shelfTotal(12), '12本书');
    expect(formatWan(123456), '12.3 万');
    expect(formatReadingTime(75 * 60000), '1 小时 15 分钟');
    expect(builtinLabel('科幻'), '科幻');

    S.language = AppLanguage.zhHant;
    expect(S.bookshelfTitle, '書架');
    expect(S.shelfTotal(12), '12本書');
    expect(S.notesCount(3), '3條筆記');
    expect(formatWan(123456), '12.3 萬');
    expect(formatReadingTime(75 * 60000), '1 小時 15 分鐘');
    expect(builtinLabel('历史'), '歷史');
    expect(builtinLabel('我自己加的标签'), '我自己加的标签', reason: '自己加的不转换');

    S.language = AppLanguage.en;
    expect(S.bookshelfTitle, 'Library');
    expect(S.shelfTotal(1), '1 book');
    expect(S.shelfTotal(12), '12 books');
    expect(formatWan(123456), '123K');
    expect(formatWan(2500000), '2.5M');
    expect(formatReadingTime(75 * 60000), '1 h 15 min');
    expect(builtinLabel('科幻'), 'Sci-fi');
    expect(builtinLabel('读完'), 'Finished');
  });

  test('英文每一项都翻译了（没翻译的会显示简体）', () {
    // 抽查：英文和简体不一样的项占绝大多数
    const zh = StringsZhHans(), en = StringsEn();
    expect(en.appName, isNot(zh.appName));
    expect(en.statsMonth(3), 'Mar');
    expect(
      en.importDoneMany(2, 1, 0),
      'Import finished: 2 added, 1 already in the library',
    );
  });

  test('没选过语言时跟着手机：繁体地区用繁体，非中文用英文', () {
    AppLanguage d(String tag) {
      final p = tag.split('-');
      return AppLanguageController.systemDefault(
        Locale.fromSubtags(
          languageCode: p[0],
          scriptCode: p.length > 2 ? p[1] : null,
          countryCode: p.last == p[0] ? null : p.last,
        ),
      );
    }

    expect(d('zh-CN'), AppLanguage.zhHans);
    expect(d('zh-TW'), AppLanguage.zhHant);
    expect(d('zh-HK'), AppLanguage.zhHant);
    expect(d('zh-Hant-SG'), AppLanguage.zhHant);
    expect(d('en-US'), AppLanguage.en);
    expect(d('ja-JP'), AppLanguage.en);
  });

  testWidgets('设置 → 视觉 → 语言：换成英文，整个界面跟着换；重新打开还是英文', (tester) async {
    final app = TestApp();
    addTearDown(app.close);
    await app.pump(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('我的'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('视觉'));
    await tester.pumpAndSettle();
    expect(find.text('语言'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsOneWidget, reason: '底部导航');
    expect(find.text('Reading stats'), findsOneWidget);
    await app.unmount(tester);

    // 重新打开 App（语言从本机设置里读出来）
    S.language = AppLanguage.zhHans;
    await app.pump(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsNWidgets(2), reason: '标题和底部导航');
    await app.unmount(tester);
  });
}
