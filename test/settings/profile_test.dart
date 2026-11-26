import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:dabeidushu/features/settings/my_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('我的形象：起昵称、写签名、换预设头像；只存在本机，重新打开还在', (tester) async {
    await app.pump(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('我的'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('给自己起个昵称'), findsOneWidget);
    expect(find.text('写一句个性签名'), findsOneWidget);
    await tester.tap(find.byType(ProfileCard));
    await tester.pumpAndSettle();
    expect(find.text('我的形象'), findsOneWidget);
    expect(find.textContaining('只保存在这台手机上'), findsNothing, reason: '提示去掉了');

    // 第三个预设头像（月亮）
    await tester.tap(find.bySemanticsLabel('预设头像').at(2));
    await tester.pumpAndSettle();
    // 书架小宠物：默认小狗，换成小猫
    expect(find.text('书架小宠物'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('小猫'));
    await tester.pumpAndSettle();
    // 昵称、签名在小宠物下面，先滚过去
    await tester.ensureVisible(find.byType(TextField).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '小林');
    await tester.enterText(find.byType(TextField).last, '一日不读书，胸臆无佳想');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    expect(find.text('小林'), findsOneWidget);
    expect(find.text('一日不读书，胸臆无佳想'), findsOneWidget);
    await app.unmount(tester);

    // 重新打开 App 还在
    await app.pump(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('我的'),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(find.text('小林'), findsOneWidget);
    final avatar = tester.widget<ProfileAvatar>(
      find.descendant(
        of: find.byType(ProfileCard),
        matching: find.byType(ProfileAvatar),
      ),
    );
    expect(avatar.size, 52);
    final raw = await tester.runAsync(
      () => app.db.select(app.db.settings).get(),
    );
    final row = raw!.firstWhere((r) => r.key == MyProfileController.key);
    expect(row.value, contains('"avatar":"${ShelfAvatar.moon.name}"'));
    expect(row.value, contains('"pet":"cat"'), reason: '选的小猫');
    await app.unmount(tester);
  });
}
