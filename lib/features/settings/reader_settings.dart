import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show Brightness;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../reader/render/layout.dart';

/// 阅读主题：纯色的几种，加上带纸纹的背景图（[texture]）。
///
/// 背景图主题的 [background] 是图片的平均色：图片还没解码好、PDF 页、翻页时纸的背面都用它，
/// 和图片放在一起看不出差别。顺序就是设置面板里的顺序（浅色在前、深色在后），存的是名字，可以随便调。
enum ReaderTheme {
  // 纸白、米黄、鼠尾草绿、夜间、纯黑（和 App 的鼠尾草绿色系协调，都带一点暖意）
  white(Color(0xFFF8F7F2), Color(0xFF2A2C28), Color(0xFF94958D), dark: false),
  yellow(Color(0xFFF1E8D2), Color(0xFF3A3226), Color(0xFF8E846F), dark: false),
  green(Color(0xFFDCE5D6), Color(0xFF25302A), Color(0xFF6E7F6F), dark: false),
  rice(
    Color(0xFFF3E6CB),
    Color(0xFF3A3226),
    Color(0xFF8E846F),
    dark: false,
    texture: 'rice',
  ),
  ivory(
    Color(0xFFEEE9E0),
    Color(0xFF2A2C28),
    Color(0xFF8F8F87),
    dark: false,
    texture: 'ivory',
  ),
  aged(
    Color(0xFFEEDCB9),
    Color(0xFF3A3226),
    Color(0xFF887C64),
    dark: false,
    texture: 'aged',
  ),
  watercolor(
    Color(0xFFEFECE9),
    Color(0xFF2A2C28),
    Color(0xFF8F8F8A),
    dark: false,
    texture: 'watercolor',
  ),
  moon(
    Color(0xFFE4E6EB),
    Color(0xFF262A30),
    Color(0xFF80858E),
    dark: false,
    texture: 'moon',
  ),
  inkwash(
    Color(0xFFEAE9E7),
    Color(0xFF232323),
    Color(0xFF7E7E7C),
    dark: false,
    texture: 'inkwash',
  ),
  linen(
    Color(0xFFB7B1AA),
    Color(0xFF1F1D1A),
    Color(0xFF55514C),
    dark: false,
    texture: 'linen',
  ),
  pea(
    Color(0xFFB2BD9B),
    Color(0xFF1C2518),
    Color(0xFF4F5A48),
    dark: false,
    texture: 'pea',
  ),
  mist(
    Color(0xFF8297B1),
    Color(0xFF111A26),
    Color(0xFF34445A),
    dark: false,
    texture: 'mist',
  ),
  night(Color(0xFF1B1E1C), Color(0xFFA2A8A0), Color(0xFF5F665F), dark: true),
  black(Color(0xFF000000), Color(0xFF8A8C88), Color(0xFF4F524E), dark: true),
  graphite(
    Color(0xFF515153),
    Color(0xFFDCDCD8),
    Color(0xFF9C9C98),
    dark: true,
    texture: 'graphite',
  ),
  ebony(
    Color(0xFF292322),
    Color(0xFFB2A9A1),
    Color(0xFF6E6560),
    dark: true,
    texture: 'ebony',
  ),
  walnut(
    Color(0xFF4C3224),
    Color(0xFFE2D2C0),
    Color(0xFFA58C77),
    dark: true,
    texture: 'walnut',
  ),
  dusk(
    Color(0xFF594C60),
    Color(0xFFE6DDEB),
    Color(0xFFAA9DB1),
    dark: true,
    texture: 'dusk',
  ),
  teal(
    Color(0xFF2F5656),
    Color(0xFFD1DEDA),
    Color(0xFF8DA6A2),
    dark: true,
    texture: 'teal',
  ),
  midnight(
    Color(0xFF0F1423),
    Color(0xFFA7B1C6),
    Color(0xFF5A6377),
    dark: true,
    texture: 'midnight',
  );

  const ReaderTheme(
    this.background,
    this.text,
    this.secondary, {
    required this.dark,
    this.texture,
  });

  final Color background;
  final Color text;

  /// 页眉页脚等次要文字
  final Color secondary;

  /// 深色主题：菜单用深色、状态栏图标用浅色、图片稍微调暗
  final bool dark;

  /// 背景图的名字（assets/paper/名字.jpg）；纯色主题为 null
  final String? texture;

  /// 背景图在 App 里的路径
  String? get textureAsset =>
      texture == null ? null : 'assets/paper/$texture.jpg';
}

/// 阅读设置面板里背景的分组，组和组之间用细竖线隔开：
/// 默认（黑白灰）、类纸、墨水、护眼、色系。每个主题正好在一组里（测试会核对）。
const readerThemeGroups = <List<ReaderTheme>>[
  [
    ReaderTheme.white,
    ReaderTheme.night,
    ReaderTheme.black,
    ReaderTheme.graphite,
  ],
  [
    ReaderTheme.rice,
    ReaderTheme.ivory,
    ReaderTheme.aged,
    ReaderTheme.watercolor,
    ReaderTheme.moon,
    ReaderTheme.linen,
  ],
  [ReaderTheme.inkwash, ReaderTheme.teal, ReaderTheme.midnight],
  [ReaderTheme.yellow, ReaderTheme.green, ReaderTheme.pea],
  [ReaderTheme.mist, ReaderTheme.walnut, ReaderTheme.dusk, ReaderTheme.ebony],
];

/// 翻页方式。仿真（[curl]）是纸张从右上角掀起翻过去，和自动阅读左右翻页的折页一样。
enum PageTurnMode { slide, cover, scroll, curl }

/// 自动阅读的方式：上下慢慢滚动（正在读的那段亮、其余暗一些），或者到时间自动翻页（从右上角折过去）。
enum AutoReadMode { scroll, page }

/// 阅读时选文字的方式。
enum SelectMode {
  /// 点右下角随笔记小笔，再点选、拖动（默认）
  tap,

  /// 长按文字选中一句，接着点选、拖动，操作区从底部拉出
  longPress,

  /// 长按后拖动逐字选，松手弹出浮动菜单，两端有拖柄（多数阅读 App 的习惯）
  drag,
}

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
    this.twoPages = true,
    this.epubBookStyle = false,
    this.purify = true,
    this.purifyMarker = true,
    this.noteBall = true,
    this.selectMode = SelectMode.tap,
    this.lastMark = 'line:red',
    this.penLeft = false,
    this.penY = 0.85,
    this.ttsRate = 1.0,
    this.ttsVoice,
    this.ttsVoiceLocale,
    this.ttsEngine,
    this.fontId,
    this.latinFontId,
    this.latinSize = 100,
    this.fontWeight = 0,
    this.letterSpacing = 0.02,
    this.autoReadMode = AutoReadMode.scroll,
    this.autoScrollLines = 24,
    this.autoPageSeconds = 30,
    this.vertical = false,
    this.rtl = false,
  });

  /// 设置表里的键
  static const key = 'reader.settings';

  // 可调范围
  static const fontSizes = (min: 13.0, max: 32.0, step: 1.0);
  static const lineHeights = (min: 1.3, max: 2.5, step: 0.1);
  static const paragraphSpacings = (min: 0.0, max: 1.5, step: 0.25);
  static const margins = (min: 8.0, max: 48.0, step: 4.0);
  static const ttsRates = (min: 0.5, max: 3.0, step: 0.25);

  /// 自动阅读：上下滚动每分钟滚过几行；左右翻页每页停几秒
  static const autoScrollLineRange = (min: 6.0, max: 120.0, step: 2.0);
  static const autoPageSecondRange = (min: 5.0, max: 180.0, step: 5.0);

  /// 字重三档：0 细（默认，= 手机系统的字重）、1 标准（+70）、2 粗（+170）。
  /// 系统字重是测出来的（见 system_weight.dart），改了手机的字体粗细会跟着变
  static const fontWeights = [0, 1, 2];
  static const weightOffsets = [0, 70, 170];

  /// 英文字号微调（百分比）：英文字体和中文字体放在一起，常常看着偏大或偏小
  static const latinSizes = (min: 85, max: 120, step: 5);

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

  /// 平板横屏时左右两页并排（像翻开的纸书）；窗口不够宽、上下滚动时还是一页
  final bool twoPages;

  /// EPUB 使用书籍自带样式（false = 统一排版）
  final bool epubBookStyle;

  /// 净化广告文字（关掉时显示原文）
  final bool purify;

  /// 隐藏的地方留一个灰色"广"字标记（点开看原文）；false 时完全隐藏
  final bool purifyMarker;

  /// 页面最底部显示"随笔记"入口（键名沿用第一版的悬浮球）
  final bool noteBall;

  /// 选文字的方式（见 [SelectMode]）
  final SelectMode selectMode;

  /// 上一次划线用的样式和颜色（"样式:颜色"，如 line:red）：选文字后点"划线"直接用它
  final String lastMark;

  /// 平板上随笔记小圆按钮的位置：贴左边（否则右边）、上下的比例（0 最上、1 最下）
  final bool penLeft;
  final double penY;

  /// 听书语速（1.0 = 正常，0.5–3.0）
  final double ttsRate;

  /// 听书发音人（系统引擎里的名字和语言；null = 引擎默认）
  final String? ttsVoice;
  final String? ttsVoiceLocale;

  /// 听书用的朗读引擎（包名；null = 系统默认）
  final String? ttsEngine;

  /// 正文字体（见 readerFonts；null = 系统字体）
  final String? fontId;

  /// 英文字体（见 latinFonts）：书里的英文字母、数字用它；null = 跟着中文字体
  final String? latinFontId;

  /// 英文字号（中文字号的百分之几，[latinSizes] 里的一档）
  final int latinSize;

  /// 正文字重（[fontWeights] 里的一档：0 细、1 标准、2 粗）。
  /// 字体文件里没有这么细时显示成常规，粗的由系统自动加粗
  final int fontWeight;

  /// 字间距（[letterSpacings] 里的一档，字号的倍数）
  final double letterSpacing;

  /// 自动阅读的方式（上次用的，下次接着用）
  final AutoReadMode autoReadMode;

  /// 自动阅读上下滚动的速度：每分钟几行。按行算而不是按像素算，换了字号、行距，读的快慢不变
  final double autoScrollLines;

  /// 自动阅读左右翻页的速度：每页几秒
  final double autoPageSeconds;

  /// 竖排：一列列从上往下、列从右往左排（TXT、EPUB）
  final bool vertical;

  /// 阅读方向从右往左：下一页在左边（点左边、往右划翻下一页），两页并排时右页在前
  final bool rtl;

  /// 实际用的翻页方式：竖排时还不能上下滚动，按平移翻
  PageTurnMode get effectiveTurnMode =>
      vertical && turnMode == PageTurnMode.scroll
      ? PageTurnMode.slide
      : turnMode;

  /// 实际用的自动阅读方式：竖排时只能左右翻页
  AutoReadMode get effectiveAutoReadMode =>
      vertical ? AutoReadMode.page : autoReadMode;

  /// 实际使用的主题：App 是夜晚（颜色模式选了夜晚，或跟随系统时系统是深色）就用夜间阅读主题。
  /// [followSystem] 不再用（以前的"跟随系统深色模式"开关，换成了颜色模式）。
  ReaderTheme effectiveTheme(Brightness app) =>
      app == Brightness.dark ? darkTheme : theme;

  /// 在阅读页选背景：改的是现在正在用的那一个——App 是夜晚时改夜间阅读主题，白天时改平时的主题。
  /// （以前一律改平时的主题，夜晚时选了看不出变化，像是调不了。）
  ReaderSettings withTheme(ReaderTheme t, Brightness app) =>
      app == Brightness.dark ? copyWith(darkTheme: t) : copyWith(theme: t);

  /// 排版参数。[fontFamily]：已经加载好的正文字体（没加载好时为 null，用系统字体）；
  /// [latinFamily]：已经加载好的英文字体（null = 英文跟着正文字体）。
  /// 章节标题的样式和配色按 [bookId] 固定挑一种（见 [titleLookForBook]），章末样式统一；
  /// EPUB 用书籍自带样式（[bookStyle]）时标题照书里的样子、不画章末。
  ReaderTypography typography(
    Brightness platform, {
    String? fontFamily,
    String? latinFamily,
    String? uiFontFamily,
    int systemWeight = 330,
    ui.Image? texture,
    bool bookStyle = false,
    String bookId = '',
  }) {
    final th = effectiveTheme(platform);
    final look = titleLookForBook(bookId);
    return ReaderTypography(
      fontFamily: fontFamily,
      latinFamily: latinFamily,
      latinScale: latinSize / 100,
      uiFontFamily: uiFontFamily,
      fontSize: fontSize,
      lineHeight: lineHeight,
      paragraphSpacing: paragraphSpacing,
      indent: indent ? 2 : 0,
      justify: justify,
      textColor: th.text,
      secondaryColor: th.secondary,
      background: th.background,
      texture: th.texture == null ? null : texture,
      dimImages: th.dark,
      // 系统字体是可变字体，字重直接换；下载的字体只有常规体，按档叠画加粗。
      // 下载字体的常规体在手机屏幕上偏细，默认档就加粗一点（接近多数阅读 App 默认的粗细）
      fontWeight: fontFamily == null
          ? systemWeight + weightOffsets[fontWeight.clamp(0, 2)]
          : 400,
      fakeBold: fontFamily == null ? 0 : fontWeight.clamp(0, 2) + 1,
      letterSpacing: letterSpacing,
      // 竖排时标题只是大一号的一列：色条、印章这些装饰是按横排设计的
      titleStyle: bookStyle || vertical ? TitleStyle.classic : look.style,
      titleTone: look.tone,
      chapterEnd: bookStyle ? ChapterEnd.none : ChapterEnd.seal,
      vertical: vertical,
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
    bool? twoPages,
    bool? epubBookStyle,
    bool? purify,
    bool? purifyMarker,
    bool? noteBall,
    SelectMode? selectMode,
    String? lastMark,
    bool? penLeft,
    double? penY,
    double? ttsRate,
    (String, String)? ttsVoice,
    bool clearTtsVoice = false,
    String? ttsEngine,
    bool clearTtsEngine = false,
    String? fontId,
    bool clearFont = false,
    String? latinFontId,
    bool clearLatinFont = false,
    int? latinSize,
    int? fontWeight,
    double? letterSpacing,
    AutoReadMode? autoReadMode,
    double? autoScrollLines,
    double? autoPageSeconds,
    bool? vertical,
    bool? rtl,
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
    twoPages: twoPages ?? this.twoPages,
    epubBookStyle: epubBookStyle ?? this.epubBookStyle,
    purify: purify ?? this.purify,
    purifyMarker: purifyMarker ?? this.purifyMarker,
    noteBall: noteBall ?? this.noteBall,
    selectMode: selectMode ?? this.selectMode,
    lastMark: lastMark ?? this.lastMark,
    penLeft: penLeft ?? this.penLeft,
    penY: (penY ?? this.penY).clamp(0.0, 1.0),
    ttsRate: _clamp(ttsRate ?? this.ttsRate, ttsRates),
    ttsVoice: clearTtsVoice ? null : (ttsVoice?.$1 ?? this.ttsVoice),
    ttsVoiceLocale: clearTtsVoice ? null : (ttsVoice?.$2 ?? ttsVoiceLocale),
    ttsEngine: clearTtsEngine ? null : (ttsEngine ?? this.ttsEngine),
    fontId: clearFont ? null : (fontId ?? this.fontId),
    latinFontId: clearLatinFont ? null : (latinFontId ?? this.latinFontId),
    latinSize: _step(latinSize ?? this.latinSize, latinSizes),
    fontWeight: _weight(fontWeight ?? this.fontWeight),
    letterSpacing: _nearest(
      letterSpacing ?? this.letterSpacing,
      letterSpacings,
    ),
    autoReadMode: autoReadMode ?? this.autoReadMode,
    autoScrollLines: _clamp(
      autoScrollLines ?? this.autoScrollLines,
      autoScrollLineRange,
    ),
    autoPageSeconds: _clamp(
      autoPageSeconds ?? this.autoPageSeconds,
      autoPageSecondRange,
    ),
    vertical: vertical ?? this.vertical,
    rtl: rtl ?? this.rtl,
  );

  static int _weight(int w) => w.clamp(0, 2);

  static int _step(int v, ({int min, int max, int step}) r) {
    final c = v.clamp(r.min, r.max);
    return r.min + ((c - r.min) / r.step).round() * r.step;
  }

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
    'twoPages': twoPages,
    'epubBookStyle': epubBookStyle,
    'purify': purify,
    'purifyMarker': purifyMarker,
    'noteBall': noteBall,
    'selectMode': selectMode.name,
    // 旧版只认这个开关：退回旧版时"长按拖选"当成"长按"，不会变回右下角小笔
    'longPressSelect': selectMode != SelectMode.tap,
    'lastMark': lastMark,
    'penLeft': penLeft,
    'penY': penY,
    'ttsRate': ttsRate,
    'ttsVoice': ttsVoice,
    'ttsVoiceLocale': ttsVoiceLocale,
    'ttsEngine': ttsEngine,
    'fontId': fontId,
    'latinFontId': latinFontId,
    'latinSize': latinSize,
    // 后来换了键名：默认字重从 400 改成 350，旧数据里的 400 要能认出来
    'weightLevel': fontWeight,
    'letterSpacing': letterSpacing,
    'autoReadMode': autoReadMode.name,
    'autoScrollLines': autoScrollLines,
    'autoPageSeconds': autoPageSeconds,
    'vertical': vertical,
    'rtl': rtl,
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
      twoPages: flag('twoPages', d.twoPages),
      epubBookStyle: flag('epubBookStyle', d.epubBookStyle),
      purify: flag('purify', d.purify),
      purifyMarker: flag('purifyMarker', d.purifyMarker),
      noteBall: flag('noteBall', d.noteBall),
      // 旧版只有"长按"开关（longPressSelect），没有 selectMode
      selectMode:
          SelectMode.values
              .where((v) => v.name == m['selectMode'])
              .firstOrNull ??
          (flag('longPressSelect', false)
              ? SelectMode.longPress
              : d.selectMode),
      lastMark: m['lastMark'] is String ? m['lastMark'] as String : null,
      penLeft: flag('penLeft', d.penLeft),
      penY: number('penY', d.penY),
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
      latinFontId: m['latinFontId'] is String
          ? m['latinFontId'] as String
          : null,
      latinSize: (m['latinSize'] as num?)?.round() ?? d.latinSize,
      fontWeight:
          (m['weightLevel'] as num?)?.toInt() ??
          legacyWeight(m) ??
          d.fontWeight,
      letterSpacing: number('letterSpacing', d.letterSpacing),
      autoReadMode: pick(AutoReadMode.values, 'autoReadMode', d.autoReadMode),
      autoScrollLines: number('autoScrollLines', d.autoScrollLines),
      autoPageSeconds: number('autoPageSeconds', d.autoPageSeconds),
      vertical: flag('vertical', d.vertical),
      rtl: flag('rtl', d.rtl),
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

/// 排版类的设置（字号、字体、英文字体和字号、字重、行距、段距、页边距、缩进、对齐、EPUB 排版、
/// 横排竖排、阅读方向）：在书里改的只用于这本书
const bookLayoutKeys = {
  'fontSize',
  'lineHeight',
  'paragraphSpacing',
  'margin',
  'indent',
  'justify',
  'fontId',
  'latinFontId',
  'latinSize',
  'weightLevel',
  'letterSpacing',
  'epubBookStyle',
  'vertical',
  'rtl',
};

/// 一本书实际用的阅读设置：全局设置，再盖上这本书单独调过的排版。
///
/// 阅读页设置面板上有"仅应用到当前书籍"开关（[bookOnly]）：打开时在阅读页里改排版只记在这本书上
/// （只记和全局不一样的项）；关着时改的就是全局排版，所有书都跟着变（单独调过的别的书除外）。
/// 改主题、翻页方式等其他设置总是改全局。"我的 → 设置"里改的是全局，单独调过的书以书里的为准。
class BookSettingsController extends AsyncNotifier<ReaderSettings> {
  BookSettingsController(this.bookId);

  final String bookId;

  static String keyOf(String bookId) => '$_prefix$bookId';

  /// 这本书单独调过的项
  Map<String, dynamic> _own = const {};
  Map<String, dynamic> get own => _own;

  /// "仅应用到当前书籍"开着：在阅读页里改排版只改这本书。以前单独调过排版的书也算开着
  bool _only = false;
  bool get bookOnly => _only;

  /// 存在这本书的设置里的开关（不是排版项，合并设置时不用它）
  static const _onlyKey = 'bookOnly';

  @override
  Future<ReaderSettings> build() async {
    final global = await ref.watch(readerSettingsProvider.future);
    final raw = await ref
        .read(bookRepositoryProvider)
        .getSetting(keyOf(bookId));
    _own = const {};
    _only = false;
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        _only = m[_onlyKey] == true;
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
    if (_own.isNotEmpty) _only = true;
    return merge(global, _own);
  }

  static ReaderSettings merge(
    ReaderSettings global,
    Map<String, dynamic> own,
  ) => own.isEmpty
      ? global
      : ReaderSettings.fromJson({...global.toJson(), ...own});

  /// 在阅读页里改设置：开着"仅应用到当前书籍"时排版项只改这本书，其他项改全局；关着时都改全局
  Future<void> change(ReaderSettings Function(ReaderSettings s) edit) async {
    final current = state.value ?? await future;
    final next = edit(current);
    if (next == current) return;
    if (!_only) {
      final nextJson = next.toJson(), curJson = current.toJson();
      state = AsyncData(next);
      await ref
          .read(readerSettingsProvider.notifier)
          .change(
            (g) => ReaderSettings.fromJson({
              ...g.toJson(),
              for (final k in nextJson.keys)
                if (nextJson[k] != curJson[k]) k: nextJson[k],
            }),
          );
      return;
    }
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

  /// 打开、关上"仅应用到当前书籍"。关上时这本书单独调过的排版清掉，跟着全局排版走
  Future<void> setBookOnly(bool on) async {
    if (on == _only) return;
    if (on) {
      _only = true;
      await _saveOwn();
    } else {
      await reset();
    }
  }

  /// 这本书的排版恢复成跟着"设置"走（"仅应用到当前书籍"也关上）
  Future<void> reset() async {
    _only = false;
    _own = const {};
    final global =
        ref.read(readerSettingsProvider).value ?? const ReaderSettings();
    state = AsyncData(global);
    await _saveOwn();
  }

  static const _prefix = 'reader.book.';

  Future<void> _saveOwn() => ref
      .read(bookRepositoryProvider)
      .setSetting(
        keyOf(bookId),
        jsonEncode({..._own, if (_only) _onlyKey: true}),
      );
}

final bookSettingsProvider =
    AsyncNotifierProvider.family<
      BookSettingsController,
      ReaderSettings,
      String
    >(BookSettingsController.new);
