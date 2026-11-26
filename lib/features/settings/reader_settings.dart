import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show Brightness;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../reader/render/layout.dart';

/// 阅读主题。
enum ReaderTheme {
  // 纸白、米黄、鼠尾草绿、夜间、纯黑（和 App 的鼠尾草绿色系协调，都带一点暖意）
  white(Color(0xFFF8F7F2), Color(0xFF2A2C28), Color(0xFF94958D), dark: false),
  yellow(Color(0xFFF1E8D2), Color(0xFF3A3226), Color(0xFF8E846F), dark: false),
  green(Color(0xFFDCE5D6), Color(0xFF25302A), Color(0xFF6E7F6F), dark: false),
  night(Color(0xFF1B1E1C), Color(0xFFA2A8A0), Color(0xFF5F665F), dark: true),
  black(Color(0xFF000000), Color(0xFF8A8C88), Color(0xFF4F524E), dark: true);

  const ReaderTheme(
    this.background,
    this.text,
    this.secondary, {
    required this.dark,
  });

  final Color background;
  final Color text;

  /// 页眉页脚等次要文字
  final Color secondary;

  /// 深色主题：菜单用深色、状态栏图标用浅色、图片稍微调暗
  final bool dark;
}

/// 翻页方式。
enum PageTurnMode { slide, cover, scroll }

/// 全局阅读设置（所有书共用）。存在设置表里，改了立即生效。
class ReaderSettings {
  const ReaderSettings({
    this.fontSize = 19,
    this.lineHeight = 1.8,
    this.paragraphSpacing = 0.5,
    this.margin = 24,
    this.indent = true,
    this.justify = true,
    this.theme = ReaderTheme.white,
    this.followSystem = true,
    this.darkTheme = ReaderTheme.night,
    this.turnMode = PageTurnMode.slide,
    this.volumeKeys = false,
    this.keepScreenOn = true,
    this.immersive = true,
    this.clockBattery = true,
    this.epubBookStyle = false,
    this.purify = true,
    this.purifyMarker = true,
    this.noteBall = true,
    this.longPressSelect = false,
    this.ttsRate = 1.0,
    this.ttsVoice,
    this.ttsVoiceLocale,
    this.ttsEngine,
    this.fontId,
    this.fontWeight = 0,
    this.letterSpacing = 0.02,
  });

  /// 设置表里的键
  static const key = 'reader.settings';

  // 可调范围
  static const fontSizes = (min: 13.0, max: 32.0, step: 1.0);
  static const lineHeights = (min: 1.3, max: 2.5, step: 0.1);
  static const paragraphSpacings = (min: 0.0, max: 1.5, step: 0.25);
  static const margins = (min: 8.0, max: 48.0, step: 4.0);
  static const ttsRates = (min: 0.5, max: 3.0, step: 0.25);

  /// 字重三档：0 细（默认，= 手机系统的字重）、1 标准（+70）、2 粗（+170）。
  /// 系统字重是测出来的（见 system_weight.dart），改了手机的字体粗细会跟着变
  static const fontWeights = [0, 1, 2];
  static const weightOffsets = [0, 70, 170];

  /// 字间距的几档（字号的倍数）：紧凑、标准（默认）、舒展、宽松
  static const letterSpacings = [0.0, 0.02, 0.05, 0.1];

  /// 阅读设置面板上的三档间距：（行距，段距）
  static const spacingPresets = [(1.5, 0.25), (1.8, 0.5), (2.1, 0.75)];

  /// 现在是哪一档间距（在"我的"里细调过、不在三档里时为 null）
  int? get spacingPreset {
    for (var i = 0; i < spacingPresets.length; i++) {
      final (l, p) = spacingPresets[i];
      if ((lineHeight - l).abs() < 0.01 &&
          (paragraphSpacing - p).abs() < 0.01) {
        return i;
      }
    }
    return null;
  }

  final double fontSize;

  /// 行距（字号的倍数）
  final double lineHeight;

  /// 段距（字号的倍数）
  final double paragraphSpacing;

  /// 左右页边距（逻辑像素）
  final double margin;

  /// 首行缩进两个字
  final bool indent;

  /// 两端对齐
  final bool justify;

  /// 平时用的主题
  final ReaderTheme theme;

  /// 跟随系统深色模式：系统是深色时改用 [darkTheme]
  final bool followSystem;
  final ReaderTheme darkTheme;
  final PageTurnMode turnMode;

  /// 音量键翻页（安卓）
  final bool volumeKeys;

  /// 阅读时屏幕常亮
  final bool keepScreenOn;

  /// 沉浸式全屏：阅读时隐藏状态栏和导航栏，呼出菜单时显示
  final bool immersive;

  /// 页面底部显示时间和电量
  final bool clockBattery;

  /// EPUB 使用书籍自带样式（false = 统一排版）
  final bool epubBookStyle;

  /// 净化广告文字（关掉时显示原文）
  final bool purify;

  /// 隐藏的地方留一个灰色"广"字标记（点开看原文）；false 时完全隐藏
  final bool purifyMarker;

  /// 页面最底部显示"随笔记"入口（键名沿用第一版的悬浮球）
  final bool noteBall;

  /// 选文字的方式：false = 点右下角随笔记图标后点选（默认）；true = 长按文字选一句（像多数阅读 App）
  final bool longPressSelect;

  /// 听书语速（1.0 = 正常，0.5–3.0）
  final double ttsRate;

  /// 听书发音人（系统引擎里的名字和语言；null = 引擎默认）
  final String? ttsVoice;
  final String? ttsVoiceLocale;

  /// 听书用的朗读引擎（包名；null = 系统默认）
  final String? ttsEngine;

  /// 正文字体（见 readerFonts；null = 系统字体）
  final String? fontId;

  /// 正文字重（[fontWeights] 里的一档：0 细、1 标准、2 粗）。
  /// 字体文件里没有这么细时显示成常规，粗的由系统自动加粗
  final int fontWeight;

  /// 字间距（[letterSpacings] 里的一档，字号的倍数）
  final double letterSpacing;

  /// 实际使用的主题：App 是夜晚（颜色模式选了夜晚，或跟随系统时系统是深色）就用夜间阅读主题。
  /// [followSystem] 不再用（以前的"跟随系统深色模式"开关，换成了颜色模式）。
  ReaderTheme effectiveTheme(Brightness app) =>
      app == Brightness.dark ? darkTheme : theme;

  /// 排版参数。[fontFamily]：已经加载好的正文字体（没加载好时为 null，用系统字体）。
  ReaderTypography typography(
    Brightness platform, {
    String? fontFamily,
    String? uiFontFamily,
    int systemWeight = 330,
  }) {
    final th = effectiveTheme(platform);
    return ReaderTypography(
      fontFamily: fontFamily,
      uiFontFamily: uiFontFamily,
      fontSize: fontSize,
      lineHeight: lineHeight,
      paragraphSpacing: paragraphSpacing,
      indent: indent ? 2 : 0,
      justify: justify,
      textColor: th.text,
      secondaryColor: th.secondary,
      background: th.background,
      dimImages: th.dark,
      fontWeight: systemWeight + weightOffsets[fontWeight.clamp(0, 2)],
      letterSpacing: letterSpacing,
    );
  }

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    double? margin,
    bool? indent,
    bool? justify,
    ReaderTheme? theme,
    bool? followSystem,
    ReaderTheme? darkTheme,
    PageTurnMode? turnMode,
    bool? volumeKeys,
    bool? keepScreenOn,
    bool? immersive,
    bool? clockBattery,
    bool? epubBookStyle,
    bool? purify,
    bool? purifyMarker,
    bool? noteBall,
    bool? longPressSelect,
    double? ttsRate,
    (String, String)? ttsVoice,
    bool clearTtsVoice = false,
    String? ttsEngine,
    bool clearTtsEngine = false,
    String? fontId,
    bool clearFont = false,
    int? fontWeight,
    double? letterSpacing,
  }) => ReaderSettings(
    fontSize: _clamp(fontSize ?? this.fontSize, fontSizes),
    lineHeight: _clamp(lineHeight ?? this.lineHeight, lineHeights),
    paragraphSpacing: _clamp(
      paragraphSpacing ?? this.paragraphSpacing,
      paragraphSpacings,
    ),
    margin: _clamp(margin ?? this.margin, margins),
    indent: indent ?? this.indent,
    justify: justify ?? this.justify,
    theme: theme ?? this.theme,
    followSystem: followSystem ?? this.followSystem,
    darkTheme: darkTheme ?? this.darkTheme,
    turnMode: turnMode ?? this.turnMode,
    volumeKeys: volumeKeys ?? this.volumeKeys,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    immersive: immersive ?? this.immersive,
    clockBattery: clockBattery ?? this.clockBattery,
    epubBookStyle: epubBookStyle ?? this.epubBookStyle,
    purify: purify ?? this.purify,
    purifyMarker: purifyMarker ?? this.purifyMarker,
    noteBall: noteBall ?? this.noteBall,
    longPressSelect: longPressSelect ?? this.longPressSelect,
    ttsRate: _clamp(ttsRate ?? this.ttsRate, ttsRates),
    ttsVoice: clearTtsVoice ? null : (ttsVoice?.$1 ?? this.ttsVoice),
    ttsVoiceLocale: clearTtsVoice ? null : (ttsVoice?.$2 ?? ttsVoiceLocale),
    ttsEngine: clearTtsEngine ? null : (ttsEngine ?? this.ttsEngine),
    fontId: clearFont ? null : (fontId ?? this.fontId),
    fontWeight: _weight(fontWeight ?? this.fontWeight),
    letterSpacing: _nearest(
      letterSpacing ?? this.letterSpacing,
      letterSpacings,
    ),
  );

  static int _weight(int w) => w.clamp(0, 2);

  /// 以前存的字重（早期版本存的是 300、330、400、500 这样的粗细）换成三档：
  /// 400 以下（含"系统"0）是细，400 是标准，再粗是粗
  static int levelOf(int oldWeight) => oldWeight < 400
      ? 0
      : oldWeight < 450
      ? 1
      : 2;

  static double _nearest(double v, List<double> steps) =>
      steps.reduce((a, b) => (a - v).abs() <= (b - v).abs() ? a : b);

  /// 旧版存的字重 → 三档。最早的版本（键名 fontWeight）的 400 是当时的默认值，当成没选；
  /// 后来的版本（键名 textWeight）存的照实换算
  static int? legacyWeight(Map<String, dynamic> m) {
    if ((m['textWeight'] as num?)?.toInt() case final w?) return levelOf(w);
    final old = (m['fontWeight'] as num?)?.toInt();
    return old == null || old == 400 ? null : levelOf(old);
  }

  /// 夹在范围内，并对齐到步长（避免 1.7999999 这种数）
  static double _clamp(double v, ({double min, double max, double step}) r) {
    final c = v.clamp(r.min, r.max);
    return ((c - r.min) / r.step).round() * r.step + r.min;
  }

  Map<String, dynamic> toJson() => {
    'fontSize': fontSize,
    'lineHeight': lineHeight,
    'paragraphSpacing': paragraphSpacing,
    'margin': margin,
    'indent': indent,
    'justify': justify,
    'theme': theme.name,
    'followSystem': followSystem,
    'darkTheme': darkTheme.name,
    'turnMode': turnMode.name,
    'volumeKeys': volumeKeys,
    'keepScreenOn': keepScreenOn,
    'immersive': immersive,
    'clockBattery': clockBattery,
    'epubBookStyle': epubBookStyle,
    'purify': purify,
    'purifyMarker': purifyMarker,
    'noteBall': noteBall,
    'longPressSelect': longPressSelect,
    'ttsRate': ttsRate,
    'ttsVoice': ttsVoice,
    'ttsVoiceLocale': ttsVoiceLocale,
    'ttsEngine': ttsEngine,
    'fontId': fontId,
    // 后来换了键名：默认字重从 400 改成 350，旧数据里的 400 要能认出来
    'weightLevel': fontWeight,
    'letterSpacing': letterSpacing,
  };

  /// 读出设置；缺的项、认不出的值都用默认值（以后加新设置项不影响旧数据）。
  factory ReaderSettings.fromJson(Map<String, dynamic> m) {
    const d = ReaderSettings();
    double number(String k, double def) => (m[k] as num?)?.toDouble() ?? def;
    bool flag(String k, bool def) => m[k] is bool ? m[k] as bool : def;
    T pick<T extends Enum>(List<T> values, String k, T def) =>
        values.where((v) => v.name == m[k]).firstOrNull ?? def;
    return d.copyWith(
      fontSize: number('fontSize', d.fontSize),
      lineHeight: number('lineHeight', d.lineHeight),
      paragraphSpacing: number('paragraphSpacing', d.paragraphSpacing),
      margin: number('margin', d.margin),
      indent: flag('indent', d.indent),
      justify: flag('justify', d.justify),
      theme: pick(ReaderTheme.values, 'theme', d.theme),
      followSystem: flag('followSystem', d.followSystem),
      darkTheme: pick(ReaderTheme.values, 'darkTheme', d.darkTheme),
      turnMode: pick(PageTurnMode.values, 'turnMode', d.turnMode),
      volumeKeys: flag('volumeKeys', d.volumeKeys),
      keepScreenOn: flag('keepScreenOn', d.keepScreenOn),
      immersive: flag('immersive', d.immersive),
      clockBattery: flag('clockBattery', d.clockBattery),
      epubBookStyle: flag('epubBookStyle', d.epubBookStyle),
      purify: flag('purify', d.purify),
      purifyMarker: flag('purifyMarker', d.purifyMarker),
      noteBall: flag('noteBall', d.noteBall),
      longPressSelect: flag('longPressSelect', d.longPressSelect),
      ttsRate: number('ttsRate', d.ttsRate),
      ttsVoice: m['ttsVoice'] is String && m['ttsVoiceLocale'] is String
          ? (m['ttsVoice'] as String, m['ttsVoiceLocale'] as String)
          : null,
      // 旧数据里存的离线语音引擎已经不提供了：当成没选，用系统默认引擎
      ttsEngine:
          m['ttsEngine'] is String &&
              !(m['ttsEngine'] as String).startsWith('ai:')
          ? m['ttsEngine'] as String
          : null,
      fontId: m['fontId'] is String ? m['fontId'] as String : null,
      fontWeight:
          (m['weightLevel'] as num?)?.toInt() ??
          legacyWeight(m) ??
          d.fontWeight,
      letterSpacing: number('letterSpacing', d.letterSpacing),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReaderSettings &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// 阅读设置（全局）。
class ReaderSettingsController extends AsyncNotifier<ReaderSettings> {
  /// 早期版本单独存 EPUB 显示方式的键（读一次，兼容旧数据）
  static const _legacyEpubKey = 'epub.styleMode';

  @override
  Future<ReaderSettings> build() async {
    final repo = ref.read(bookRepositoryProvider);
    final raw = await repo.getSetting(ReaderSettings.key);
    if (raw != null) {
      try {
        return ReaderSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } on FormatException {
        // 损坏就用默认值
      }
    }
    final legacy = await repo.getSetting(_legacyEpubKey);
    return ReaderSettings(epubBookStyle: legacy == 'book');
  }

  /// 修改并保存。
  Future<void> change(ReaderSettings Function(ReaderSettings s) edit) async {
    final current = state.value ?? await future;
    final next = edit(current);
    if (next == current) return;
    state = AsyncData(next);
    await ref
        .read(bookRepositoryProvider)
        .setSetting(ReaderSettings.key, jsonEncode(next.toJson()));
  }
}

final readerSettingsProvider =
    AsyncNotifierProvider<ReaderSettingsController, ReaderSettings>(
      ReaderSettingsController.new,
    );

/// 排版类的设置（字号、字体、字重、行距、段距、页边距、缩进、对齐、EPUB 排版）：在书里改的只用于这本书
const bookLayoutKeys = {
  'fontSize',
  'lineHeight',
  'paragraphSpacing',
  'margin',
  'indent',
  'justify',
  'fontId',
  'weightLevel',
  'letterSpacing',
  'epubBookStyle',
};

/// 一本书实际用的阅读设置：全局设置，再盖上这本书单独调过的排版。
///
/// 在阅读页里改排版只记在这本书上（只记和全局不一样的项）；改主题、翻页方式等其他设置还是改全局。
/// "我的 → 设置"里改的是全局，单独调过的书以书里的为准。
class BookSettingsController extends AsyncNotifier<ReaderSettings> {
  BookSettingsController(this.bookId);

  final String bookId;

  static String keyOf(String bookId) => 'reader.book.$bookId';

  /// 这本书单独调过的项
  Map<String, dynamic> _own = const {};
  Map<String, dynamic> get own => _own;

  @override
  Future<ReaderSettings> build() async {
    final global = await ref.watch(readerSettingsProvider.future);
    final raw = await ref
        .read(bookRepositoryProvider)
        .getSetting(keyOf(bookId));
    _own = const {};
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        _own = {
          for (final e in m.entries)
            if (bookLayoutKeys.contains(e.key)) e.key: e.value,
          // 旧版单独调过的字重（键名换了）
          if (!m.containsKey('weightLevel') &&
              ReaderSettings.legacyWeight(m) != null)
            'weightLevel': ReaderSettings.legacyWeight(m),
        };
      } on FormatException {
        // 损坏就当没调过
      }
    }
    return merge(global, _own);
  }

  static ReaderSettings merge(
    ReaderSettings global,
    Map<String, dynamic> own,
  ) => own.isEmpty
      ? global
      : ReaderSettings.fromJson({...global.toJson(), ...own});

  /// 在阅读页里改设置：排版项只改这本书，其他项改全局
  Future<void> change(ReaderSettings Function(ReaderSettings s) edit) async {
    final current = state.value ?? await future;
    final next = edit(current);
    if (next == current) return;
    final global =
        ref.read(readerSettingsProvider).value ?? const ReaderSettings();
    final nextJson = next.toJson(), curJson = current.toJson();
    final globalJson = global.toJson();
    // 其他项（主题、翻页方式……）：改全局
    final otherChanged = nextJson.keys.any(
      (k) => !bookLayoutKeys.contains(k) && nextJson[k] != curJson[k],
    );
    final own = {
      for (final k in bookLayoutKeys)
        if (nextJson[k] != globalJson[k]) k: nextJson[k],
    };
    _own = own;
    state = AsyncData(merge(global, own));
    await _saveOwn();
    if (otherChanged) {
      await ref
          .read(readerSettingsProvider.notifier)
          .change(
            (g) => ReaderSettings.fromJson({
              ...g.toJson(),
              for (final k in nextJson.keys)
                if (!bookLayoutKeys.contains(k)) k: nextJson[k],
            }),
          );
    }
  }

  /// 这本书的排版恢复成跟着"设置"走
  Future<void> reset() async {
    _own = const {};
    final global =
        ref.read(readerSettingsProvider).value ?? const ReaderSettings();
    state = AsyncData(global);
    await _saveOwn();
  }

  Future<void> _saveOwn() => ref
      .read(bookRepositoryProvider)
      .setSetting(keyOf(bookId), jsonEncode(_own));
}

final bookSettingsProvider =
    AsyncNotifierProvider.family<
      BookSettingsController,
      ReaderSettings,
      String
    >(BookSettingsController.new);
