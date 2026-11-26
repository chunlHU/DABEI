import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/strings.dart' show AppLanguage;
import '../../app/theme.dart' show AppTheme;
import '../../data/providers.dart';
import 'app_language.dart';
import 'reader_fonts.dart';

/// App 界面用的字体：系统字体，或者下载过的正文字体（宋体、楷体、仿宋）。
/// 存的是字体编号；状态是加载进来后的字体族名（null = 系统字体）。字体文件没在本机时退回系统字体。
class AppFontController extends Notifier<String?> {
  static const key = 'app.font';

  /// 选中的字体编号（文件可能还在下载）
  String? _id;
  String? get id => _id;

  @override
  String? build() {
    unawaited(_load());
    return null;
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    final f = readerFontOf(raw?.replaceAll('"', ''));
    if (f == null) return;
    _id = f.id;
    await _apply(f);
  }

  Future<void> _apply(ReaderFont f) async {
    final store = ref.read(fontStoreProvider);
    if (!store.isReady(f)) return;
    if (await store.ensureLoaded(f) && _id == f.id) state = f.family;
  }

  /// 换字体（[fontId] 为 null = 系统字体）。字体要先下载好。
  Future<void> set(String? fontId) async {
    final f = readerFontOf(fontId);
    _id = f?.id;
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, f == null ? 'null' : '"${f.id}"');
    if (f == null) {
      state = null;
    } else {
      await _apply(f);
    }
  }
}

final appFontProvider = NotifierProvider<AppFontController, String?>(
  AppFontController.new,
);

/// 英文字母、数字用的字体：Inter（随 App 打包，只有拉丁字母）。
/// 英文界面没选界面字体时用它；书的正文用系统字体时，英文字母和数字也用它（汉字照样是系统字体）。
const latinFontFamily = AppTheme.latinFamily;

/// 界面实际用的字体：选了界面字体用它；没选时英文界面用 Inter，中文界面用系统字体
final uiFontFamilyProvider = Provider<String?>((ref) {
  final f = ref.watch(appFontProvider);
  if (f != null) return f;
  return ref.watch(appLanguageProvider) == AppLanguage.en
      ? latinFontFamily
      : null;
});
