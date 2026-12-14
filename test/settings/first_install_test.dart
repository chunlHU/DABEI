import 'package:dabeidushu/app/strings.dart' show AppLanguage;
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:dabeidushu/features/bookshelf/motto_background.dart';
import 'package:dabeidushu/features/bookshelf/shelf_prefs.dart';
import 'package:dabeidushu/features/notes/notes_grouping.dart';
import 'package:dabeidushu/features/notes/notes_view.dart';
import 'package:dabeidushu/features/settings/app_language.dart';
import 'package:dabeidushu/features/settings/first_install.dart';
import 'package:dabeidushu/features/settings/reader_settings.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDown(() => AppLanguageController.debugDefault = null);

  Future<ProviderContainer> open(AppDatabase db) async {
    AppLanguageController.debugDefault = AppLanguage.en;
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(const AppPaths('/tmp/dabei-test')),
      ],
    );
    addTearDown(() async {
      c.dispose();
      await db.close();
    });
    // 各项设置在 build 后异步读出来
    c
      ..read(shelfPrefsProvider)
      ..read(shelfMottoProvider)
      ..read(notesViewProvider)
      ..read(appLanguageProvider);
    await c.read(readerSettingsProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return c;
  }

  test('新装：第一次建库时写入默认设置，读出来就是约定的样子', () async {
    final c = await open(
      AppDatabase(
        NativeDatabase.memory(),
        firstInstall: firstInstallSettings(),
      ),
    );
    final r = c.read(readerSettingsProvider).value!;
    expect(r.fontSize, 18);
    expect(r.fontWeight, 1);
    expect(r.fontId, isNull, reason: '系统字体');
    expect(r.latinFontId, isNull, reason: '英文跟随正文');
    expect(r.lineHeight, 1.5);
    expect(r.paragraphSpacing, 0.5);
    expect(r.margin, 20);
    expect(r.letterSpacing, 0.02);
    expect(r.indent, isTrue);
    expect(r.justify, isFalse);
    expect(r.epubBookStyle, isFalse);
    expect(r.turnMode, PageTurnMode.cover);
    expect(r.volumeKeys, isFalse);
    expect(r.keepScreenOn, isTrue);
    expect(r.immersive, isTrue);
    expect(r.clockBattery, isTrue);
    expect(r.purify && r.purifyMarker, isTrue);
    expect(r.selectMode, SelectMode.longPress);

    final shelf = c.read(shelfPrefsProvider);
    expect(shelf.scope, ReadingScope.week);
    expect(shelf.style, ReadingStyle.cards);
    expect(shelf.gridRow, GridRow.two);
    expect(shelf.coverStyle, isNull, reason: '无封面时随机');

    final motto = c.read(shelfMottoProvider);
    expect(motto.background, MottoBackground.girl);
    expect(motto.hideText, isTrue);
    expect(motto.avatar, isNull);

    final notes = c.read(notesViewProvider);
    expect(notes.view, NotesView.grid);
    expect(notes.filter.by, NoteGroupBy.book);

    // 界面语言跟随系统（测试里的"系统语言"固定成英文）
    expect(c.read(appLanguageProvider), AppLanguage.en);
    expect(c.read(appLanguageChoiceProvider), isNull);
  });

  test('老用户（不是新建的库）：不写，没改过的设置照旧按代码里的默认值', () async {
    final c = await open(createTestDatabase());
    expect(c.read(readerSettingsProvider).value, const ReaderSettings());
    expect(c.read(shelfPrefsProvider).style, const ShelfPrefs().style);
    expect(c.read(appLanguageProvider), AppLanguage.en);
  });

  test('选过语言的老用户照旧；改成跟随系统后按系统语言，再选回简体也记得住', () async {
    final db = createTestDatabase();
    await db
        .into(db.settings)
        .insert(
          SettingsCompanion.insert(
            key: AppLanguageController.key,
            value: AppLanguage.zhHans.name,
          ),
        );
    final c = await open(db);
    expect(c.read(appLanguageProvider), AppLanguage.zhHans);
    expect(c.read(appLanguageChoiceProvider), AppLanguage.zhHans);

    await c.read(appLanguageProvider.notifier).set(null);
    expect(c.read(appLanguageProvider), AppLanguage.en);
    expect(c.read(appLanguageChoiceProvider), isNull);
    expect(
      await c
          .read(bookRepositoryProvider)
          .getSetting(AppLanguageController.key),
      AppLanguageController.followSystem,
    );

    await c.read(appLanguageProvider.notifier).set(AppLanguage.zhHans);
    expect(c.read(appLanguageProvider), AppLanguage.zhHans);
    expect(c.read(appLanguageChoiceProvider), AppLanguage.zhHans);
  });
}
