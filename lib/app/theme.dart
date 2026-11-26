import 'package:material_ui/material_ui.dart';

/// 鼠尾草绿（格林系）配色。阅读页正文的颜色另见 [ReaderTheme]。
///
/// 设计基调：纸一样的暖白底、墨绿黑的字、鼠尾草绿做点缀；用极细的线分隔，不用阴影和色块；
/// 字号克制、层级靠字重和灰度区分；圆角统一（小 8、中 12、大 20）。
abstract final class Sage {
  // 鼠尾草绿色阶
  static const s50 = Color(0xFFF1F4EF);
  static const s100 = Color(0xFFE3E9E0);
  static const s200 = Color(0xFFCAD6C7);
  static const s300 = Color(0xFFA9BDA6);
  static const s400 = Color(0xFF8AA386);
  static const s500 = Color(0xFF6F8A6C);
  static const s600 = Color(0xFF587256);
  static const s700 = Color(0xFF445A43);
  static const s800 = Color(0xFF2F3E2F);
}

/// 一套界面颜色（浅色 / 深色各一套）。通过 `context.palette` 取用。
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.paper,
    required this.surface,
    required this.raised,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.hairline,
    required this.accent,
    required this.accentSoft,
    required this.accentWash,
  });

  /// 页面底色（像纸）
  final Color paper;

  /// 面板、弹窗、卡片
  final Color surface;

  /// 再高一层（输入框底、选中块）
  final Color raised;

  /// 正文字
  final Color ink;

  /// 次要文字（作者、说明）
  final Color inkSoft;

  /// 更淡的文字（提示、页码）
  final Color inkFaint;

  /// 极细分隔线
  final Color hairline;

  /// 鼠尾草绿（按钮、开关、选中）
  final Color accent;

  /// 浅一点的绿（图标、标记）
  final Color accentSoft;

  /// 很淡的绿底（选中的背景）
  final Color accentWash;

  static const light = Palette(
    paper: Color(0xFFF5F4EF),
    surface: Color(0xFFFBFAF7),
    raised: Color(0xFFEDEDE6),
    ink: Color(0xFF1F2420),
    inkSoft: Color(0xFF62695F),
    inkFaint: Color(0xFF9AA096),
    hairline: Color(0xFFDDDED5),
    accent: Sage.s600,
    accentSoft: Sage.s400,
    accentWash: Sage.s100,
  );

  /// 夜晚：中性的深灰——页面 #212121，卡片 #25262A，细线 #34353A
  static const dark = Palette(
    paper: Color(0xFF212121),
    surface: Color(0xFF25262A),
    raised: Color(0xFF2E2F33),
    ink: Color(0xFFE6E6E8),
    inkSoft: Color(0xFFA3A4A9),
    inkFaint: Color(0xFF75767B),
    hairline: Color(0xFF34353A),
    accent: Sage.s300,
    accentSoft: Sage.s500,
    accentWash: Color(0xFF2B332D),
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return Palette(
      paper: l(paper, other.paper),
      surface: l(surface, other.surface),
      raised: l(raised, other.raised),
      ink: l(ink, other.ink),
      inkSoft: l(inkSoft, other.inkSoft),
      inkFaint: l(inkFaint, other.inkFaint),
      hairline: l(hairline, other.hairline),
      accent: l(accent, other.accent),
      accentSoft: l(accentSoft, other.accentSoft),
      accentWash: l(accentWash, other.accentWash),
    );
  }
}

extension PaletteX on BuildContext {
  Palette get palette => Theme.of(this).extension<Palette>() ?? Palette.light;

  /// 书名、标题、书架语录、组名用的字体：就是界面字体（书正文以外的字都跟界面字体走）；
  /// 没选界面字体时是 null，用系统字体
  String? get titleFont => Theme.of(this).extension<AppFonts>()?.serif;
}

/// 界面上的标题字体（跟着界面字体设置）
class AppFonts extends ThemeExtension<AppFonts> {
  const AppFonts(this.serif);

  final String? serif;

  @override
  AppFonts copyWith({String? serif}) => AppFonts(serif ?? this.serif);

  @override
  AppFonts lerp(AppFonts? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// 界面上的字重：以手机系统的字重为基础，再按"界面字重"三档加一点。
///
/// 小米的系统字体 MiSans 是可变字体，系统界面默认用 330；手机"字体粗细"改了以后 Flutter 的字不会跟着变，
/// 所以由原生代码测出系统现在用多粗的字（[system]）。界面字重三档（[level]）：细 = 系统字重，
/// 标准 = 系统 + 70（默认，接近微信读书的界面），粗 = 系统 + 170；中等、半粗在常规上再加。
/// 笔记卡片一直用细的（[thin]，卡片小，字细一点好看）。测不出系统字重（字体不能调粗细、iOS、测试环境）时按 330。
abstract final class AppWeights {
  /// 测不出系统字重时的系统字重
  static const fallback = 330;

  /// 三档比系统字重多多少
  static const levelOffsets = [0, 70, 170];

  /// 默认档：标准
  static const defaultLevel = 1;

  static int system = fallback;
  static int level = defaultLevel;

  /// 笔记卡片上的字（= 系统字重）
  static FontWeight thin = const FontWeight(fallback);
  static FontWeight regular = const FontWeight(fallback + 70);
  static FontWeight medium = const FontWeight(fallback + 70 + 120);
  static FontWeight semibold = const FontWeight(fallback + 70 + 230);

  /// 按系统字重和档位换一套；返回有没有变
  static bool follow(int system, {int? level}) {
    final s = system.clamp(150, 700);
    final l = (level ?? AppWeights.level).clamp(0, levelOffsets.length - 1);
    final w = (s + levelOffsets[l]).clamp(150, 800);
    final changed = thin.value != s || regular.value != w;
    AppWeights.system = s;
    AppWeights.level = l;
    thin = FontWeight(s);
    regular = FontWeight(w);
    medium = FontWeight((w + 120).clamp(1, 900));
    semibold = FontWeight((w + 230).clamp(1, 900));
    return changed;
  }
}

/// 页面标题后面的数量（"书架 12 本""笔记 7 条"）：小一号、灰色、字距紧
TextStyle titleCountStyle(BuildContext context) => TextStyle(
  fontSize: 12.5,
  // 数字和字紧挨着、字距正常
  letterSpacing: -0.1,
  fontWeight: AppWeights.regular,
  color: context.palette.inkFaint,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// 极细线的粗细（3 倍屏上约 2 个物理像素）
const hairlineWidth = 0.6;

/// App 外壳（书架、笔记、我的）的主题。阅读页正文的主题见 [ReaderTheme]。
abstract final class AppTheme {
  /// 只给截图自查工具用（tools/screens）：测试环境里默认字体没有中文，指定一个；App 里始终为 null
  static String? debugFontFamily;

  /// [fontFamily]：用户选的界面字体（null = 系统字体）。大标题、书名也都用它。
  static ThemeData light({String? fontFamily}) =>
      _build(Palette.light, Brightness.light, fontFamily);

  static ThemeData dark({String? fontFamily}) =>
      _build(Palette.dark, Brightness.dark, fontFamily);

  /// 英文界面默认用的字体（打包的 Inter）
  static const latinFamily = 'Inter';

  static ThemeData _build(Palette p, Brightness b, String? fontFamily) {
    final family = fontFamily ?? debugFontFamily;
    // 截图测试里没有系统字体兜底：Inter 里没有的汉字用测试加载的中文字体
    final fallback = debugFontFamily != null && family != debugFontFamily
        ? [debugFontFamily!]
        : null;
    // 字距：中文字体稍微放开一点；英文（Inter）大字略收紧、小字不加，接近常见英文 App 的样子
    final latin = family == latinFamily;
    double track(double cjk, double en) => latin ? en : cjk;
    // 标题也用界面字体，和其他文字保持一致（不单独用衬线体）
    final titleFamily = family;
    final dark = b == Brightness.dark;
    final scheme = ColorScheme(
      brightness: b,
      primary: p.accent,
      onPrimary: dark ? const Color(0xFF17201A) : const Color(0xFFF7F8F3),
      primaryContainer: p.accentWash,
      onPrimaryContainer: dark ? Sage.s100 : Sage.s800,
      secondary: p.inkSoft,
      onSecondary: p.surface,
      secondaryContainer: p.raised,
      onSecondaryContainer: p.ink,
      tertiary: dark ? const Color(0xFFC9AE8E) : const Color(0xFF9A7B5B),
      onTertiary: p.surface,
      error: dark ? const Color(0xFFE59A8F) : const Color(0xFFA8463B),
      onError: p.surface,
      surface: p.paper,
      onSurface: p.ink,
      onSurfaceVariant: p.inkSoft,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.surface,
      surfaceContainerHighest: p.raised,
      outline: dark ? const Color(0xFF4A4B50) : const Color(0xFFB7BCB0),
      outlineVariant: p.hairline,
      inverseSurface: dark ? const Color(0xFFE4E7DF) : const Color(0xFF262B26),
      onInverseSurface: dark
          ? const Color(0xFF1A1D1A)
          : const Color(0xFFF1F2EC),
      inversePrimary: dark ? Sage.s600 : Sage.s300,
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );

    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      brightness: b,
      fontFamily: family,
      fontFamilyFallback: fallback,
    );
    // 字：克制的字号，层级靠字重和灰度；大标题也用界面字体
    final text = base.textTheme
        .copyWith(
          headlineMedium: TextStyle(
            fontFamily: titleFamily,
            fontSize: 26,
            fontWeight: AppWeights.semibold,
            letterSpacing: track(1, -0.4),
            height: 1.3,
          ),
          headlineSmall: TextStyle(
            fontFamily: titleFamily,
            fontSize: 22,
            fontWeight: AppWeights.semibold,
            letterSpacing: track(0.8, -0.3),
            height: 1.3,
          ),
          titleLarge: TextStyle(
            fontFamily: titleFamily,
            fontSize: 19,
            fontWeight: AppWeights.semibold,
            letterSpacing: track(0.6, -0.2),
          ),
          titleMedium: TextStyle(
            fontSize: 15.5,
            fontWeight: AppWeights.medium,
            letterSpacing: track(0.2, -0.1),
          ),
          titleSmall: TextStyle(
            fontSize: 14,
            fontWeight: AppWeights.medium,
            letterSpacing: track(0.2, -0.05),
          ),
          bodyLarge: TextStyle(
            fontSize: 15.5,
            height: 1.5,
            fontWeight: AppWeights.regular,
          ),
          bodyMedium: TextStyle(
            fontSize: 14,
            height: 1.5,
            fontWeight: AppWeights.regular,
          ),
          bodySmall: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            fontWeight: AppWeights.regular,
          ),
          labelLarge: TextStyle(
            fontSize: 14,
            fontWeight: AppWeights.medium,
            letterSpacing: track(0.4, 0),
          ),
          labelMedium: TextStyle(
            fontSize: 12.5,
            letterSpacing: track(0.4, 0),
            fontWeight: AppWeights.regular,
          ),
          labelSmall: TextStyle(
            fontSize: 11,
            letterSpacing: track(0.6, 0.1),
            fontWeight: AppWeights.regular,
          ),
        )
        .apply(
          bodyColor: p.ink,
          displayColor: p.ink,
          fontFamily: family,
          fontFamilyFallback: fallback,
        );

    final hairSide = BorderSide(color: p.hairline, width: hairlineWidth);
    const r8 = BorderRadius.all(Radius.circular(8));
    const r12 = BorderRadius.all(Radius.circular(12));

    return base.copyWith(
      scaffoldBackgroundColor: p.paper,
      canvasColor: p.paper,
      textTheme: text,
      extensions: [p, AppFonts(titleFamily)],
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: p.paper,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 20,
        titleTextStyle: text.titleLarge?.copyWith(color: p.ink),
        iconTheme: IconThemeData(color: p.ink, size: 22),
        actionsIconTheme: IconThemeData(color: p.inkSoft, size: 22),
      ),
      iconTheme: IconThemeData(color: p.inkSoft, size: 22),
      dividerTheme: DividerThemeData(
        color: p.hairline,
        thickness: hairlineWidth,
        space: hairlineWidth,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.inkSoft,
        textColor: p.ink,
        titleTextStyle: text.bodyLarge?.copyWith(color: p.ink),
        subtitleTextStyle: text.bodySmall?.copyWith(color: p.inkSoft),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        minVerticalPadding: 10,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? (dark ? p.ink : Colors.white)
              : (dark ? p.inkFaint : p.surface),
        ),
        // 开着的开关用浅一点的鼠尾草绿，一页上很多开关时不会显得沉
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accentSoft : p.raised,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accentSoft : p.hairline,
        ),
        trackOutlineWidth: const WidgetStatePropertyAll(1),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 2,
        activeTrackColor: p.accent,
        inactiveTrackColor: p.hairline,
        thumbColor: p.accent,
        overlayColor: p.accent.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.hairline,
        circularTrackColor: Colors.transparent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(64, 46),
          shape: const RoundedRectangleBorder(borderRadius: r12),
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.hairline, width: 1),
          minimumSize: const Size(64, 46),
          shape: const RoundedRectangleBorder(borderRadius: r12),
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          textStyle: text.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: r8),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: p.inkSoft),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          side: WidgetStatePropertyAll(BorderSide(color: p.hairline)),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: r8),
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? p.accentWash
                : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? p.accent : p.inkSoft,
          ),
          textStyle: WidgetStatePropertyAll(text.labelMedium),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: p.accentWash,
        side: hairSide,
        shape: const RoundedRectangleBorder(borderRadius: r8),
        labelStyle: text.labelMedium?.copyWith(color: p.inkSoft),
        secondaryLabelStyle: text.labelMedium?.copyWith(color: p.accent),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        hintStyle: text.bodyMedium?.copyWith(color: p.inkFaint),
        labelStyle: text.bodyMedium?.copyWith(color: p.inkSoft),
        border: OutlineInputBorder(borderRadius: r12, borderSide: hairSide),
        enabledBorder: OutlineInputBorder(
          borderRadius: r12,
          borderSide: BorderSide(color: p.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: r12,
          borderSide: BorderSide(color: p.accent, width: 1.2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: p.surface,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
        titleTextStyle: text.titleLarge?.copyWith(color: p.ink),
        contentTextStyle: text.bodyMedium?.copyWith(color: p.inkSoft),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: r12, side: hairSide),
        textStyle: text.bodyMedium?.copyWith(color: p.ink),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark
            ? const Color(0xFF2C322C)
            : const Color(0xFF262B26),
        contentTextStyle: text.bodyMedium?.copyWith(
          color: const Color(0xFFF1F2EC),
        ),
        actionTextColor: Sage.s300,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: r12),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 62,
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(
            color: s.contains(WidgetState.selected) ? p.ink : p.inkFaint,
            fontWeight: s.contains(WidgetState.selected)
                ? AppWeights.semibold
                : AppWeights.regular,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 22,
            color: s.contains(WidgetState.selected) ? p.accent : p.inkFaint,
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF34353A) : const Color(0xFF262B26),
          borderRadius: r8,
        ),
        textStyle: text.labelMedium?.copyWith(color: const Color(0xFFF1F2EC)),
      ),
    );
  }
}
