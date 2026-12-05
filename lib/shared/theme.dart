import 'package:material_ui/material_ui.dart';

/// 内置思源黑体 VF（Source Han Sans CN Variable，可变字重 wght 100–900）
class TpFont {
  static const String family = 'SourceHanSansVF';
  static const String vfLabel = '思源黑体 VF';
  static const String sysLabel = '系统默认';
  static const double wMin = 100;
  static const double wMax = 900;
  static const double wDefault = 600;

  /// 'vf' 用内置可变字体，'sys' 用系统字体
  static String? familyOf(String face) => face == 'vf' ? family : null;
}

FontWeight tpFontWeight(double w) {
  final i = (w / 100).round().clamp(1, 9) - 1;
  return FontWeight.values[i];
}

/// 用可变字重出样式：fontWeight 给非可变字体兜底，fontVariations 走 wght 轴
TextStyle tpStyle({
  required double size,
  required double weight,
  String? family,
  Color? color,
  double? height,
  double? letterSpacing,
  FontStyle? fontStyle,
}) =>
    TextStyle(
      fontSize: size,
      fontFamily: family,
      fontWeight: tpFontWeight(weight),
      fontVariations: [FontVariation('wght', weight.clamp(TpFont.wMin, TpFont.wMax))],
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontStyle: fontStyle,
    );

/// 在当前字重上加减（用于标题/粗体/表头的层级差）
double tpWeightShift(double base, double delta) => (base + delta).clamp(TpFont.wMin, TpFont.wMax);

/// 暖色高对比调色板：暗底亮字 / 亮底深字，两边都不许灰调
///
/// 颜色用 getter 跟随 [TpColors.adopt] 切换；切换时机由 `TpBrightness` 在
/// MaterialApp.builder 里按当前 Theme 亮度决定，所以同一套组件在亮/暗下都正确。
class TpColors {
  static bool _light = false;

  static bool get isLight => _light;

  static void adopt(bool light) => _light = light;

  // ---- 随主题变化的底色与文字色 ----
  static Color get bg => _light ? const Color(0xFFFFF6EC) : const Color(0xFF0F0B08);
  static Color get surface => _light ? const Color(0xFFFFFFFF) : const Color(0xFF17110C);
  static Color get surfaceHigh => _light ? const Color(0xFFFFEBD8) : const Color(0xFF2A1E14);
  static Color get text => _light ? const Color(0xFF2A1608) : const Color(0xFFFFF7F0);
  static Color get textDim => _light ? const Color(0xFF8A4A24) : const Color(0xFFFFC7A6);

  /// 辅助强调色：亮色下用深琥珀，保证在浅底上能看清
  static Color get amber => _light ? const Color(0xFFB45B00) : const Color(0xFFFFC24A);

  /// 琥珀底色（标签、徽章填充），两种主题都用亮琥珀
  static const amberFill = Color(0xFFFFC24A);

  static Color get ok => _light ? const Color(0xFF1C7F4B) : const Color(0xFF39D98A);

  /// 细分隔线 / 描边
  static Color get line => _light ? const Color(0x292A1608) : const Color(0x1AFFFFFF);

  /// 卡片/工具条上的浅描边
  static Color get lineSoft => _light ? const Color(0x1F2A1608) : const Color(0x12FFFFFF);

  // ---- 两端一致的品牌色 ----
  static const primary = Color(0xFFFF6A2B);
  static const cue = Color(0xFFE11207);
  static const onCue = Colors.white;
}

ColorScheme tpColorScheme({bool light = false}) => light
    ? const ColorScheme.light(
        primary: TpColors.primary,
        onPrimary: Colors.white,
        primaryContainer: Color(0xFFFFDCCB),
        onPrimaryContainer: Color(0xFF3A1200),
        secondary: Color(0xFFB45B00),
        onSecondary: Colors.white,
        secondaryContainer: Color(0xFFFFE2BC),
        onSecondaryContainer: Color(0xFF3D2500),
        tertiary: Color(0xFFC0273F),
        onTertiary: Colors.white,
        tertiaryContainer: Color(0xFFFFDADF),
        onTertiaryContainer: Color(0xFF40000D),
        error: Color(0xFFBB2013),
        onError: Colors.white,
        errorContainer: Color(0xFFFFDAD6),
        onErrorContainer: Color(0xFF410002),
        surface: Color(0xFFFFFFFF),
        onSurface: Color(0xFF2A1608),
        onSurfaceVariant: Color(0xFF8A4A24),
        surfaceContainerLowest: Color(0xFFFFF6EC),
        surfaceContainerLow: Color(0xFFFFFAF4),
        surfaceContainer: Color(0xFFFFF0E1),
        surfaceContainerHigh: Color(0xFFFFE8D2),
        surfaceContainerHighest: Color(0xFFFFDCC0),
        outline: Color(0xFFA8704A),
        outlineVariant: Color(0xFFE6C9AE),
        inverseSurface: Color(0xFF3A2415),
        onInverseSurface: Color(0xFFFFEFE2),
        inversePrimary: Color(0xFFFFB693),
        shadow: Colors.black,
        scrim: Colors.black,
      )
    : const ColorScheme.dark(
        primary: TpColors.primary,
        onPrimary: Colors.white,
        primaryContainer: Color(0xFF7A2C0C),
        onPrimaryContainer: Color(0xFFFFE1D1),
        secondary: Color(0xFFFFC24A),
        onSecondary: Color(0xFF2B1A00),
        secondaryContainer: Color(0xFF5C3E00),
        onSecondaryContainer: Color(0xFFFFE6B6),
        tertiary: Color(0xFFFF8FA3),
        onTertiary: Color(0xFF3D0413),
        tertiaryContainer: Color(0xFF6E1226),
        onTertiaryContainer: Color(0xFFFFDCE2),
        error: Color(0xFFFF5449),
        onError: Colors.white,
        errorContainer: Color(0xFF7A1512),
        onErrorContainer: Color(0xFFFFDAD7),
        surface: Color(0xFF17110C),
        onSurface: Color(0xFFFFF7F0),
        onSurfaceVariant: Color(0xFFFFC7A6),
        surfaceContainerLowest: Color(0xFF0B0806),
        surfaceContainerLow: Color(0xFF140F0B),
        surfaceContainer: Color(0xFF1C1410),
        surfaceContainerHigh: Color(0xFF241A13),
        surfaceContainerHighest: Color(0xFF2A1E14),
        outline: Color(0xFF8A6A52),
        outlineVariant: Color(0xFF4A3426),
        inverseSurface: Color(0xFFF4E4D8),
        onInverseSurface: Color(0xFF241A13),
        inversePrimary: Color(0xFF9A4419),
        shadow: Colors.black,
        scrim: Colors.black,
      );

ThemeData tpTheme({bool light = false}) {
  TpColors.adopt(light);
  final scheme = tpColorScheme(light: light);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: light ? Brightness.light : Brightness.dark,
  );
  return base.copyWith(
    scaffoldBackgroundColor: TpColors.bg,
    canvasColor: TpColors.bg,
    textTheme: base.textTheme.apply(
      bodyColor: TpColors.text,
      displayColor: TpColors.text,
      fontFamily: null,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: TpColors.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: TpColors.text,
      centerTitle: false,
      elevation: 0,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: TpColors.surfaceHigh,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: TpColors.text,
        fontSize: 22,
        fontWeight: FontWeight.w800,
      ),
      contentTextStyle: TextStyle(color: TpColors.text, fontSize: 16, height: 1.6),
    ),
    cardTheme: CardThemeData(
      color: TpColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      margin: EdgeInsets.zero,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 0.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 56),
        foregroundColor: TpColors.text,
        side: BorderSide(color: scheme.outlineVariant),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        textStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: scheme.primaryContainer,
      labelStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: TpColors.text),
      side: BorderSide(color: scheme.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.surfaceContainerHighest,
      contentTextStyle: TextStyle(color: TpColors.text, fontSize: 16),
      behavior: SnackBarBehavior.floating,
    ),
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 10,
      activeTrackColor: TpColors.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      overlayColor: TpColors.primary.withValues(alpha: 0.18),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      hintStyle: TextStyle(color: TpColors.textDim.withValues(alpha: 0.8)),
    ),
  );
}

/// 在 MaterialApp.builder 里把当前亮度写进调色板，子组件才会取到正确的颜色
class TpBrightness extends StatelessWidget {
  const TpBrightness({super.key, required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    TpColors.adopt(Theme.of(context).brightness == Brightness.light);
    return child ?? const SizedBox.shrink();
  }
}

/// 'system' / 'light' / 'dark' → ThemeMode
ThemeMode tpThemeMode(String mode) => switch (mode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

String tpThemeModeLabel(String mode) => switch (mode) {
      'light' => '亮色',
      'dark' => '暗色',
      _ => '跟随系统',
    };
