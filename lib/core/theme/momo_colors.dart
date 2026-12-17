import 'package:material_ui/material_ui.dart';

/// Backward-compatible static dark tokens (used as fallback defaults).
abstract final class MomoColors {
  static const background = Color(0xFF0C0C0F);
  static const surface = Color(0xFF16161A);
  static const surfaceElevated = Color(0xFF1D1D22);
  static const sheet = Color(0xFF222228);

  static const glassChrome = Color(0xFF1A1A20);
  static const glassSheet = Color(0xFF1E1E25);
  static const glassRimCool = Color(0xFFEAF6F2);

  static const primary = Color(0xFF49967B);
  static const primaryGlow = Color(0xFF56B292);
  static const primary12 = Color(0x1F49967B);
  static const primary26 = Color(0x4249967B);

  static const textPrimary = Color(0xFFD8D8DF);
  static const textSecondary = Color(0xFF9494A0);
  static const textFaint = Color(0xFF848490);

  static const outline = Color(0xFF292930);
  static const outlineStrong = Color(0xFF3C3C45);

  static const good = Color(0xFF52AD8D);
  static const hard = Color(0xFFC99752);
  static const again = Color(0xFFCE7256);

  static const badge = Color(0xFFE15A4C);
  static const warm = Color(0xFFDC825A);
  static const white = Color(0xFFF2F2F6);
}

/// Dynamic light & dark semantic palette attached via [ThemeExtension].
@immutable
class MomoPalette extends ThemeExtension<MomoPalette> {
  const MomoPalette({
    required this.isLight,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceTranslucent,
    required this.surfaceElevatedTranslucent,
    required this.sheet,
    required this.glassChrome,
    required this.glassSheet,
    required this.glassRim,
    required this.primary,
    required this.primaryGlow,
    required this.onPrimary,
    required this.primarySoft,
    required this.primaryBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.outline,
    required this.outlineStrong,
    required this.cardShadow,
    required this.chromeShadow,
    required this.good,
    required this.hard,
    required this.again,
    required this.badge,
    required this.warm,
    required this.white,
    required this.trackBg,
    required this.insetFill,
  });

  final bool isLight;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceTranslucent;
  final Color surfaceElevatedTranslucent;
  final Color sheet;
  final Color glassChrome;
  final Color glassSheet;
  final Color glassRim;
  final Color primary;
  final Color primaryGlow;
  final Color onPrimary;
  final Color primarySoft;
  final Color primaryBorder;
  final Color textPrimary;
  final Color textSecondary;
  final Color textFaint;
  final Color outline;
  final Color outlineStrong;
  final Color cardShadow;
  final Color chromeShadow;
  final Color good;
  final Color hard;
  final Color again;
  final Color badge;
  final Color warm;
  final Color white;
  final Color trackBg;
  final Color insetFill;

  static const dark = MomoPalette(
    isLight: false,
    background: Color(0xFF0C0C0F),
    surface: Color(0xFF16161A),
    surfaceElevated: Color(0xFF1D1D22),
    surfaceTranslucent: Color(0xC716161A),
    surfaceElevatedTranslucent: Color(0xD41D1D22),
    sheet: Color(0xFF222228),
    glassChrome: Color(0xFF1A1A20),
    glassSheet: Color(0xFF1E1E25),
    glassRim: Color(0xFFEAF6F2),
    primary: Color(0xFF49967B),
    primaryGlow: Color(0xFF56B292),
    onPrimary: Color(0xFF0C0C0F),
    primarySoft: Color(0x1F49967B),
    primaryBorder: Color(0x4249967B),
    textPrimary: Color(0xFFE8E8EE),
    textSecondary: Color(0xFFA6A6B4),
    textFaint: Color(0xFF8E8E9E),
    outline: Color(0xFF292930),
    outlineStrong: Color(0xFF3C3C45),
    cardShadow: Color(0x00000000),
    chromeShadow: Color(0x55000000),
    good: Color(0xFF52AD8D),
    hard: Color(0xFFC99752),
    again: Color(0xFFCE7256),
    badge: Color(0xFFE15A4C),
    warm: Color(0xFFDC825A),
    white: Color(0xFFF2F2F6),
    trackBg: Color(0xFF282830),
    insetFill: Color(0xFF1D1D22),
  );

  static const light = MomoPalette(
    isLight: true,
    background: Color(0xFFF6F7FB),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceTranslucent: Color(0xD6FFFFFF),
    surfaceElevatedTranslucent: Color(0xE0FFFFFF),
    sheet: Color(0xFFFCFDFF),
    glassChrome: Color(0xFFFFFFFF),
    glassSheet: Color(0xFFFCFDFF),
    glassRim: Color(0xFFFFFFFF),
    primary: Color(0xFF1E8A68),
    primaryGlow: Color(0xFF177658),
    onPrimary: Color(0xFFFFFFFF),
    primarySoft: Color(0x1A1E8A68),
    primaryBorder: Color(0x3D1E8A68),
    textPrimary: Color(0xFF14161A),
    textSecondary: Color(0xFF3F4554),
    textFaint: Color(0xFF565D6E),
    outline: Color(0x140F172A),
    outlineStrong: Color(0x240F172A),
    cardShadow: Color(0x0F0F172A),
    chromeShadow: Color(0x1F0F172A),
    good: Color(0xFF1B8765),
    hard: Color(0xFFAC6D16),
    again: Color(0xFFC14C3A),
    badge: Color(0xFFE04D3E),
    warm: Color(0xFFCA6732),
    white: Color(0xFFFFFFFF),
    trackBg: Color(0x140F172A),
    insetFill: Color(0xFFF3F5F9),
  );

  static MomoPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<MomoPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.light ? light : dark;
  }

  @override
  MomoPalette copyWith({
    bool? isLight,
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceTranslucent,
    Color? surfaceElevatedTranslucent,
    Color? sheet,
    Color? glassChrome,
    Color? glassSheet,
    Color? glassRim,
    Color? primary,
    Color? primaryGlow,
    Color? onPrimary,
    Color? primarySoft,
    Color? primaryBorder,
    Color? textPrimary,
    Color? textSecondary,
    Color? textFaint,
    Color? outline,
    Color? outlineStrong,
    Color? cardShadow,
    Color? chromeShadow,
    Color? good,
    Color? hard,
    Color? again,
    Color? badge,
    Color? warm,
    Color? white,
    Color? trackBg,
    Color? insetFill,
  }) {
    return MomoPalette(
      isLight: isLight ?? this.isLight,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceTranslucent: surfaceTranslucent ?? this.surfaceTranslucent,
      surfaceElevatedTranslucent:
          surfaceElevatedTranslucent ?? this.surfaceElevatedTranslucent,
      sheet: sheet ?? this.sheet,
      glassChrome: glassChrome ?? this.glassChrome,
      glassSheet: glassSheet ?? this.glassSheet,
      glassRim: glassRim ?? this.glassRim,
      primary: primary ?? this.primary,
      primaryGlow: primaryGlow ?? this.primaryGlow,
      onPrimary: onPrimary ?? this.onPrimary,
      primarySoft: primarySoft ?? this.primarySoft,
      primaryBorder: primaryBorder ?? this.primaryBorder,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textFaint: textFaint ?? this.textFaint,
      outline: outline ?? this.outline,
      outlineStrong: outlineStrong ?? this.outlineStrong,
      cardShadow: cardShadow ?? this.cardShadow,
      chromeShadow: chromeShadow ?? this.chromeShadow,
      good: good ?? this.good,
      hard: hard ?? this.hard,
      again: again ?? this.again,
      badge: badge ?? this.badge,
      warm: warm ?? this.warm,
      white: white ?? this.white,
      trackBg: trackBg ?? this.trackBg,
      insetFill: insetFill ?? this.insetFill,
    );
  }

  @override
  MomoPalette lerp(covariant ThemeExtension<MomoPalette>? other, double t) {
    if (other is! MomoPalette) return this;
    return MomoPalette(
      isLight: t < 0.5 ? isLight : other.isLight,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceTranslucent:
          Color.lerp(surfaceTranslucent, other.surfaceTranslucent, t)!,
      surfaceElevatedTranslucent: Color.lerp(
        surfaceElevatedTranslucent,
        other.surfaceElevatedTranslucent,
        t,
      )!,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      glassChrome: Color.lerp(glassChrome, other.glassChrome, t)!,
      glassSheet: Color.lerp(glassSheet, other.glassSheet, t)!,
      glassRim: Color.lerp(glassRim, other.glassRim, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryGlow: Color.lerp(primaryGlow, other.primaryGlow, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      primaryBorder: Color.lerp(primaryBorder, other.primaryBorder, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      outlineStrong: Color.lerp(outlineStrong, other.outlineStrong, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
      chromeShadow: Color.lerp(chromeShadow, other.chromeShadow, t)!,
      good: Color.lerp(good, other.good, t)!,
      hard: Color.lerp(hard, other.hard, t)!,
      again: Color.lerp(again, other.again, t)!,
      badge: Color.lerp(badge, other.badge, t)!,
      warm: Color.lerp(warm, other.warm, t)!,
      white: Color.lerp(white, other.white, t)!,
      trackBg: Color.lerp(trackBg, other.trackBg, t)!,
      insetFill: Color.lerp(insetFill, other.insetFill, t)!,
    );
  }
}

extension MomoPaletteContext on BuildContext {
  MomoPalette get palette => MomoPalette.of(this);
}
