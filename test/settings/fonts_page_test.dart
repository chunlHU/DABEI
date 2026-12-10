import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/settings/reader_fonts.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:dabeidushu/features/settings/settings_pages.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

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

  testWidgets('英文一类：英文字体单独选，"全部"里没有；选了不影响中文字体', (tester) async {
    // 假装 Literata 已经下好（四个文件都在）
    final fonts = Directory(p.join(app.paths.base, 'fonts'))..createSync();
    for (final part in readerFontOf('literata')!.parts) {
      File(p.join(fonts.path, p.basename(part.file))).writeAsBytesSync([0]);
    }
    await app.pump(tester);
    unawaitedPush(tester.element(find.byType(NavigationBar)));
    await tester.pumpAndSettle();
    Set<String> names() => tester
        .widgetList<Image>(find.byType(Image))
        .map((i) => i.image)
        .whereType<AssetImage>()
        .map((a) => a.assetName)
        .toSet();
    expect(names(), isNot(contains('assets/fonts/names/literata.png')));
    expect(find.text(S.latinFollow), findsNothing);

    await tester.tap(find.text(S.fontGroupNames[FontGroup.latin.index + 1]));
    await tester.pumpAndSettle();
    expect(find.text(S.latinFontsIntro), findsOneWidget);
    expect(find.text(S.latinFollow), findsOneWidget);
    expect(find.text(S.fontSystemFull), findsNothing);
    expect(names(), contains('assets/fonts/names/ebgaramond.png'));
    expect(names(), isNot(contains('assets/fonts/names/song.png')));

    // 下好的 Literata 可以直接用
    await tester.tap(find.text(S.fontUse));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FontsPage)),
    );
    final s = container.read(readerSettingsProvider).value!;
    expect(s.latinFontId, 'literata');
    expect(s.fontId, isNull);
    expect(find.text(S.fontInUse), findsOneWidget);
    // 换回跟随正文字体
    await tester.tap(find.text(S.fontUse));
    await tester.pumpAndSettle();
    expect(container.read(readerSettingsProvider).value!.latinFontId, isNull);
    await app.unmount(tester);
    await tester.pump(const Duration(seconds: 5));
  });
}

void unawaitedPush(BuildContext ctx) {
  Navigator.of(ctx)
      .push(MaterialPageRoute<void>(builder: (_) => const FontsPage()))
      .ignore();
}
