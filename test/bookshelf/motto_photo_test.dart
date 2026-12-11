import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/motto_background.dart';
import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:dabeidushu/features/bookshelf/shelf_views.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

/// 一张 1×1 的 PNG
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  late TestApp app;

  setUp(() => app = TestApp());
  tearDown(() => app.close());

  File photo(String rel) => File(app.paths.abs(rel))
    ..createSync(recursive: true)
    ..writeAsBytesSync(_png);

  Future<void> saveRaw(Map<String, Object?> m) => app.db
      .into(app.db.settings)
      .insertOnConflictUpdate(
        SettingsCompanion.insert(
          key: ShelfMottoController.key,
          value: jsonEncode(m),
        ),
      );

  /// 新开一次 App（重新读设置）
  Future<ShelfMotto> load() async {
    final c = ProviderContainer(overrides: app.overrides);
    addTearDown(c.dispose);
    c.read(shelfMottoProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return c.read(shelfMottoProvider);
  }

  test('以前的一张照片 + AI 重画：留下铺着的重画那张，原图删掉', () async {
    final original = photo('profile/motto_1');
    final ai = photo('profile/motto_ai_1');
    await saveRaw({
      'bg': 'photo',
      'bgPhoto': 'profile/motto_1',
      'bgAi': 'profile/motto_ai_1',
      'hideText': true,
    });
    final m = await load();
    expect(m.background, MottoBackground.photo);
    expect(m.photos, ['profile/motto_ai_1']);
    expect(m.hideText, isTrue);
    expect(m.interval, ShelfMotto.defaultInterval);
    expect(m.photoOpacity, mottoPhotoOpacity);
    expect(ai.existsSync(), isTrue);
    expect(original.existsSync(), isFalse);
  });

  test('只有一张照片（没重画过）：照原样留着', () async {
    photo('profile/motto_1');
    await saveRaw({'bg': 'photo', 'bgPhoto': 'profile/motto_1'});
    expect((await load()).photos, ['profile/motto_1']);
  });

  test('几张照片、换图间隔、透明度能存能读；去掉的照片文件删掉', () async {
    final a = photo('profile/motto_a');
    final b = photo('profile/motto_b');
    final c = ProviderContainer(overrides: app.overrides);
    addTearDown(c.dispose);
    c.read(shelfMottoProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final ctl = c.read(shelfMottoProvider.notifier);
    await ctl.set(
      c
          .read(shelfMottoProvider)
          .copyWith(
            background: MottoBackground.photo,
            photos: ['profile/motto_a', 'profile/motto_b'],
            interval: 30,
            photoOpacity: 0.6,
          ),
    );
    var m = await load();
    expect(m.photos, ['profile/motto_a', 'profile/motto_b']);
    expect(m.interval, 30);
    expect(m.photoOpacity, 0.6);

    await ctl.set(
      c.read(shelfMottoProvider).copyWith(photos: ['profile/motto_b']),
    );
    m = await load();
    expect(m.photos, ['profile/motto_b']);
    expect(a.existsSync(), isFalse);
    expect(b.existsSync(), isTrue);
  });

  test('读不懂的间隔用默认的，透明度不低于下限', () async {
    await saveRaw({'bg': 'photo', 'interval': 7, 'opacity': 0.01});
    final m = await load();
    expect(m.interval, ShelfMotto.defaultInterval);
    expect(m.photoOpacity, ShelfMotto.minOpacity);
  });

  testWidgets('几张照片按间隔轮流显示', (tester) async {
    await tester.runAsync(() async {
      photo('profile/motto_a');
      photo('profile/motto_b');
    });
    String shown() {
      final img = tester.widgetList<Image>(find.byType(Image)).last.image;
      final file = img is ResizeImage ? img.imageProvider : img;
      return (file as FileImage).file.path;
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appPathsProvider.overrideWithValue(app.paths)],
        child: const MaterialApp(
          home: MottoBackdrop(
            background: MottoBackground.photo,
            photos: ['profile/motto_a', 'profile/motto_b'],
            interval: 5,
            clear: true,
          ),
        ),
      ),
    );
    expect(shown(), endsWith('motto_a'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), endsWith('motto_b'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), endsWith('motto_a'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('去掉照片的叉子：点在叉子外圈（以前伸出图片框、点不到的地方）也能去掉', (tester) async {
    await tester.runAsync(() async {
      photo('profile/motto_a');
      photo('profile/motto_b');
    });
    ShelfMotto? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: app.overrides,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showMottoSheet(
                context,
                const ShelfMotto(
                  background: MottoBackground.photo,
                  photos: ['profile/motto_a', 'profile/motto_b'],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final remove = find.bySemanticsLabel(S.mottoPhotoRemove);
    expect(remove, findsNWidgets(2));
    final box = tester.getRect(remove.first);
    expect(box.width, greaterThanOrEqualTo(36));
    // 点叉子可点范围的右上角（离小圆圈中心十几像素）
    await tester.tapAt(box.topRight + const Offset(-3, 3));
    await tester.pump();
    expect(find.bySemanticsLabel(S.mottoPhotoRemove), findsOneWidget);
    await tester.tap(find.text(S.confirm));
    await tester.pumpAndSettle();
    expect(result!.photos, ['profile/motto_b']);
  });
}
