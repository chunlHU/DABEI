import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/settings/reader_fonts.dart';
import 'package:dabeidushu/features/settings/settings_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

// 我的 → 设置 → 正文字体
void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('没下载的字体用名字小图显示样子，不放样张；有"添加字体"', (tester) async {
    await app.pump(tester);
    final ctx = tester.element(find.byType(NavigationBar));
    unawaitedPush(ctx);
    await tester.pumpAndSettle();

    final images = tester
        .widgetList<Image>(find.byType(Image))
        .map((i) => i.image)
        .whereType<AssetImage>()
        .map((a) => a.assetName)
        .toSet();
    expect(images, contains('assets/fonts/names/song.png'));
    expect(find.textContaining('春水'), findsNothing);

    // "我的"一类：没添加过字体时不显示
    expect(find.text(S.fontGroupNames.last), findsNothing);
    // 滚到最底下（按钮下面还有一行说明）
    await tester.scrollUntilVisible(find.text(S.fontAddHint), 300);
    await tester.pumpAndSettle();
    expect(find.text(S.fontAdd), findsOneWidget);
    // 电脑上测试时不是安卓：提示不支持，不出错
    await tester.tap(find.text(S.fontAdd));
    await tester.pump();
    expect(find.text(S.fontAddUnsupported), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(readerFonts, isNotEmpty);
    await app.unmount(tester);
  });
}

void unawaitedPush(BuildContext ctx) {
  Navigator.of(ctx)
      .push(MaterialPageRoute<void>(builder: (_) => const FontsPage()))
      .ignore();
}
