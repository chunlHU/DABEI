import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dabeidushu/app/app.dart';
import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/ai/ai_config.dart';
import 'package:dabeidushu/features/ai/ai_image_client.dart';
import 'package:dabeidushu/features/bookshelf/motto_background.dart';
import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

/// 一张 1×1 的 PNG
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// 假的视觉模型：记下提示词，回一张图
class _FakeImageClient extends AiImageClient {
  _FakeImageClient(super.config, this.prompts);

  final List<String> prompts;

  @override
  Future<AiPicture> restyle({
    required Uint8List photo,
    required String mime,
    required String prompt,
  }) async {
    prompts.add(prompt);
    return AiPicture(_png);
  }
}

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  testWidgets('书架语录：可以不要那句话只放照片；照片可以让视觉模型重画，重开 App 还在', (tester) async {
    await app.addBook('a', '青石镇旧事'); // 空书架不显示语录
    // 已经选过一张照片做背景
    File(app.paths.abs('profile/motto_1'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(_png);
    await app.db
        .into(app.db.settings)
        .insert(
          SettingsCompanion.insert(
            key: ShelfMottoController.key,
            value: jsonEncode({'bg': 'photo', 'bgPhoto': 'profile/motto_1'}),
          ),
        );
    final prompts = <String>[];
    final overrides = [
      ...app.overrides,
      aiImageConfigProvider.overrideWithValue(
        const AiConfig(id: 'img')
            .withPreset(aiImagePresets.first)
            .copyWith(apiKey: 'k'),
      ),
      aiImageClientProvider.overrideWithValue(
        (c) => _FakeImageClient(c, prompts),
      ),
    ];
    Future<void> pump() async {
      await tester.pumpWidget(
        ProviderScope(overrides: overrides, child: const DabeiApp()),
      );
      await tester.pumpAndSettle();
    }

    await pump();
    expect(find.text(S.mottoDefault), findsOneWidget);
    await tester.tap(find.text(S.mottoDefault));
    await tester.pumpAndSettle();

    // 关掉"显示这句话"
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(find.text(S.mottoPhotoClearHint), findsOneWidget);
    // 水彩重画：第一次发照片前先问
    await tester.tap(find.text(S.cardAiPresetNames[1]));
    await tester.ensureVisible(find.text(S.cardAiGenerate));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.cardAiGenerate));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    // 按钮在转圈：不能 pumpAndSettle
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(S.cardAiUploadOk));
    for (var i = 0; i < 20 && prompts.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(prompts.single, startsWith(aiCardPresetsWatercolorPrefix));
    expect(prompts.single, contains('不要出现任何文字'));
    expect(find.text(S.mottoAiOriginal), findsOneWidget);
    await tester.ensureVisible(find.text(S.confirm));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.confirm));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();

    expect(find.text(S.mottoDefault), findsNothing, reason: '不显示那句话');
    var drop = tester.widget<MottoBackdrop>(find.byType(MottoBackdrop));
    expect(drop.clear, isTrue, reason: '照片原样显示');
    expect(drop.photo, startsWith('profile/motto_ai_'));
    expect(File(app.paths.abs(drop.photo!)).existsSync(), isTrue);
    expect(
      File(app.paths.abs('profile/motto_1')).existsSync(),
      isTrue,
      reason: '原图留着，可以换风格重画',
    );
    await app.unmount(tester);

    await pump();
    drop = tester.widget<MottoBackdrop>(find.byType(MottoBackdrop));
    expect(drop.photo, startsWith('profile/motto_ai_'));
    expect(find.text(S.mottoDefault), findsNothing);
    await app.unmount(tester);
  });
}

/// 水彩那一款提示词的开头
const aiCardPresetsWatercolorPrefix = '把这张照片重新画成水彩';
