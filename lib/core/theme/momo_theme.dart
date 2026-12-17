import 'package:material_ui/material_ui.dart';

import '../../data/models/app_settings.dart';
import 'momo_colors.dart';
import 'momo_shapes.dart';

abstract final class MomoTypography {
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextStyle number(
    double size, {
    FontWeight weight = FontWeight.w600,
    Color color = MomoColors.textPrimary,
    double? letterSpacing,
  }) {
    final opticalTracking =
        letterSpacing ?? (size >= 28 ? -0.45 : (size >= 20 ? -0.25 : 0.0));
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: opticalTracking,
      height: 1.06,
      fontFeatures: tabular,
    );
  }
}

abstract final class MomoTheme {
  static ThemeData of(AppThemeMode mode) {
    return mode.isLight ? light() : dark();
  }

  static ThemeData dark() => _build(MomoPalette.dark);

  static ThemeData light() => _build(MomoPalette.light);

  static ThemeData _build(MomoPalette p) {
    final brightness = p.isLight ? Brightness.light : Brightness.dark;
    final scheme = p.isLight
        ? ColorScheme.light(
            primary: p.primary,
            onPrimary: p.onPrimary,
            secondary: p.primaryGlow,
            onSecondary: p.white,
            surface: p.surface,
            onSurface: p.textPrimary,
            error: p.again,
            onError: p.white,
            outline: p.outline,
          )
        : ColorScheme.dark(
            primary: p.primary,
            onPrimary: p.white,
            secondary: p.primaryGlow,
            onSecondary: p.background,
            surface: p.surface,
            onSurface: p.textPrimary,
            error: p.again,
            onError: p.white,
            outline: p.outline,
          );

    final base = (p.isLight
            ? ThemeData.light(useMaterial3: true)
            : ThemeData.dark(useMaterial3: true))
        .textTheme;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: [p],
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      cardColor: p.surface,
      dividerColor: p.outline,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      textTheme: base.copyWith(
        displayLarge: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w600,
          color: p.primaryGlow,
          letterSpacing: -0.4,
          height: 1.1,
        ),
        headlineMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
          letterSpacing: -0.35,
          height: 1.15,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
          letterSpacing: -0.2,
          height: 1.22,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
          letterSpacing: -0.1,
          height: 1.28,
        ),
        bodyLarge: TextStyle(
          fontSize: 15.5,
          height: 1.52,
          color: p.textPrimary,
          letterSpacing: 0,
        ),
        bodyMedium: TextStyle(
          fontSize: 13.5,
          height: 1.48,
          color: p.textSecondary,
          letterSpacing: 0,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          height: 1.42,
          color: p.textSecondary,
          letterSpacing: 0.05,
        ),
        labelLarge: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
          letterSpacing: 0,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          height: 1.25,
          color: p.textSecondary,
          letterSpacing: 0.1,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.isLight ? const Color(0xFF1F242D) : p.sheet,
        contentTextStyle: TextStyle(
          fontSize: 13.5,
          color: p.isLight ? Colors.white : p.textPrimary,
        ),
        behavior: SnackBarBehavior.floating,
        shape: squircleBorder(
          radius: MomoRadius.button,
          color: p.isLight ? Colors.white.withValues(alpha: 0.14) : p.outlineStrong,
          width: 0.5,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
        modalBarrierColor: p.isLight ? Colors.black26 : Colors.black54,
        shape: squircleShape(radius: MomoRadius.sheet),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.sheet,
        surfaceTintColor: Colors.transparent,
        shape: squircleBorder(
          radius: MomoRadius.dialog,
          color: p.outlineStrong,
          width: 0.5,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.primary,
        inactiveTrackColor: p.trackBg,
        thumbColor: p.white,
        overlayColor: p.primary.withValues(alpha: 0.14),
        trackHeight: 4,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          elevation: 2,
          pressedElevation: 3,
        ),
      ),
    );
  }
}

class MomoScrollBehavior extends MaterialScrollBehavior {
  const MomoScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
