import 'dart:convert';

import '../../app/strings.dart' show AppLanguage;
import '../bookshelf/motto_background.dart';
import '../bookshelf/shelf_prefs.dart';
import '../notes/notes_grouping.dart';
import '../notes/notes_view.dart';
import 'app_language.dart';
import 'reader_settings.dart';

/// 新装 App 时的默认设置（键 → 设置表里存的值）。只在第一次建数据库时写入（见 AppDatabase.firstInstall），
/// 老用户升级不受影响：他们没改过的设置仍按各处代码里的默认值，不会一升级就变样。
///
/// 这里只写和代码默认值不同的几项；其余（跟随系统的颜色、系统字体、界面字重标准、AI 的几项、
/// 书架不分类按加入时间从新到旧、书库网格视图……）代码里的默认值已经是这样。
Map<String, String> firstInstallSettings() => {
  // 界面语言：简体中文（不跟着手机语言）
  AppLanguageController.key: AppLanguage.zhHans.name,
  ReaderSettings.key: jsonEncode(
    const ReaderSettings(
      fontSize: 18,
      fontWeight: 1, // 标准
      lineHeight: 1.5,
      paragraphSpacing: 0.5,
      margin: 20,
      letterSpacing: 0.02, // 标准
      indent: true,
      justify: false,
      epubBookStyle: false, // EPUB 统一排版
      turnMode: PageTurnMode.cover,
      volumeKeys: false,
      keepScreenOn: true,
      immersive: true,
      clockBattery: true,
      purify: true,
      purifyMarker: true, // 隐藏处留"广"字
      selectMode: SelectMode.longPress, // 长按点选
    ).toJson(),
  ),
  ShelfPrefsController.key: jsonEncode(
    const ShelfPrefs(
      scope: ReadingScope.week,
      style: ReadingStyle.cards,
      gridRow: GridRow.two,
      // coverStyle 为 null：没有封面的书随机一种内置封面
    ).toJson(),
  ),
  // 书架语录：油画女孩背景，不显示语录和头像
  ShelfMottoController.key: jsonEncode({
    'avatar': null,
    'text': '',
    'hideText': true,
    'bg': MottoBackground.girl.name,
    'photos': const <String>[],
    'interval': ShelfMotto.defaultInterval,
    'opacity': mottoPhotoOpacity,
  }),
  // 笔记：网格视图，按书分类
  NotesViewController.key: jsonEncode({
    'view': NotesView.grid.name,
    'by': NoteGroupBy.book.name,
    'only': null,
    'linked': false,
  }),
};
