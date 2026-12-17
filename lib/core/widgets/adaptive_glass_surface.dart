import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/app_providers.dart';
import '../render/liquid_glass_shader.dart';
import '../render/render_quality.dart';
import '../theme/momo_colors.dart';
import '../theme/momo_shapes.dart';

enum GlassVariant {
  /// Floating navigation bar, rating bar, primary floating chrome.
  chrome,

  /// Tinted interactive glass (active indicator pill, primary action button).
  prominent,

  /// Compact floating pills/chips (top progress pill, phonetic/audio, header action).
  chip,

  /// Modal sheets and dialogs with clear watery refraction.
  sheet,

  /// Primary content cards (`SquircleCard`): adapts across all three tiers —
  /// Quality: clear liquid glass (38–52% light / 35–48% dark) with rim refraction;
  /// Balanced: lightweight semi-translucent card (72–80% light / 70–78% dark);
  /// Performance: crisp 100% solid opaque card with zero blur/shader.
  subtleCard,
}

@immutable
class GlassTouchState {
  const GlassTouchState({
    this.position = const Offset(0.5, 0.5),
    this.intensity = 0.0,
  });

  final Offset position;
  final double intensity;

  static const idle = GlassTouchState();

  @override
  bool operator ==(Object other) {
    return other is GlassTouchState &&
        other.position == position &&
        other.intensity == intensity;
  }

  @override
  int get hashCode => Object.hash(position, intensity);
}

/// Propagates an ancestor [Listenable] (such as a [PageController]) so
/// [AdaptiveGlassSurface] elements inside sliding pages synchronously refresh
/// their global shader coordinates on every frame and upon settling.
class GlassViewportScope extends InheritedWidget {
  const GlassViewportScope({
    super.key,
    required this.listenable,
    required super.child,
  });

  final Listenable listenable;

  static Listenable? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<GlassViewportScope>()
        ?.listenable;
  }

  @override
  bool updateShouldNotify(covariant GlassViewportScope oldWidget) {
    return oldWidget.listenable != listenable;
  }
}

/// Unified adaptive surface container driven strictly by [renderQualityProvider]
/// and the active light/dark [MomoPalette].
class AdaptiveGlassSurface extends ConsumerWidget {
  const AdaptiveGlassSurface({
    super.key,
    required this.child,
    this.variant = GlassVariant.chrome,
    this.radius = MomoRadius.card,
    this.padding,
    this.tintColor,
    this.borderColor,
    this.shadow = true,
    this.touchState,
    this.repaintListenable,
    this.qualityOverride,
  });

  final Widget child;
  final GlassVariant variant;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final Color? borderColor;
  final bool shadow;
  final ValueListenable<GlassTouchState>? touchState;
  final Listenable? repaintListenable;
  final RenderQuality? qualityOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RenderQuality quality =
        qualityOverride ?? ref.watch(renderQualityProvider);
    final hasCustomBg = ref.watch(hasCustomBackgroundProvider);
    final palette = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final shape = squircleShape(radius: radius);

    if (quality == RenderQuality.quality) {
      final viewportListenable = GlassViewportScope.maybeOf(context);
      final scrollPosition = LiquidGlassShader.isAvailable
          ? Scrollable.maybeOf(context)?.position
          : null;
      return _buildQualityGlass(
        palette,
        hasCustomBg,
        dpr,
        shape,
        repaintListenable,
        viewportListenable,
        scrollPosition,
      );
    }

    if (quality == RenderQuality.balanced) {
      if (variant == GlassVariant.subtleCard) {
        return _buildBalancedCard(palette, hasCustomBg, dpr, shape);
      }
      return _buildBalancedGlass(palette, dpr, shape);
    }

    return _buildPerformanceSurface(palette, dpr, shape);
  }

  Widget _clipForShape(ShapeBorder shape, Widget child) {
    if (radius >= 900) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: child,
      );
    }
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: child,
    );
  }

  /// Balanced-tier content card: lightweight semi-translucent surface (72–80%
  /// light / 70–78% dark) with crisp white rim highlight and soft shadow, zero
  /// BackdropFilter so steady 120Hz scrolling stays effortless.
  Widget _buildBalancedCard(
    MomoPalette p,
    bool hasCustomBg,
    double dpr,
    ShapeBorder shape,
  ) {
    final alpha = p.isLight
        ? (hasCustomBg ? 0.78 : 0.72)
        : (hasCustomBg ? 0.76 : 0.72);
    final baseColor = tintColor ?? p.surface;
    final fill = baseColor.withValues(alpha: alpha);
    final stroke = borderColor ?? p.outline;
    final content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: shape,
        shadows: shadow
            ? [
                if (p.isLight) ...[
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                    blurStyle: BlurStyle.outer,
                  ),
                ] else
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.26),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                    blurStyle: BlurStyle.outer,
                  ),
              ]
            : null,
      ),
      child: _clipForShape(
        shape,
        CustomPaint(
          foregroundPainter: _RimBorderPainter(
            shape: shape,
            strokeWidth: (p.isLight ? 1.15 : 1.0) / dpr,
            topLeftColor: p.isLight
                ? (borderColor != null
                      ? borderColor!.withValues(alpha: 0.48)
                      : Colors.white.withValues(alpha: 0.94))
                : (borderColor ?? p.glassRim).withValues(alpha: 0.22),
            midColor: p.isLight
                ? (borderColor != null
                      ? borderColor!.withValues(alpha: 0.26)
                      : const Color(0x100F172A))
                : stroke.withValues(alpha: 0.56),
            bottomRightColor: p.isLight
                ? (borderColor != null
                      ? borderColor!.withValues(alpha: 0.34)
                      : Colors.white.withValues(alpha: 0.52))
                : p.glassRim.withValues(alpha: 0.11),
            topSheenAlpha: p.isLight ? 0.08 : 0.032,
            outerHairlineColor: p.isLight
                ? const Color(0xFF0F172A).withValues(alpha: 0.065)
                : null,
            isLight: p.isLight,
            primaryGlow: p.primaryGlow,
          ),
          child: content,
        ),
      ),
    );
  }

  _GlassSpec _specForQuality(MomoPalette p, bool hasCustomBg) {
    final base = tintColor;
    if (p.isLight) {
      return switch (variant) {
        GlassVariant.chrome => _GlassSpec(
          blurSigma: 5.5,
          bezelLogical: 24,
          refractLogical: 32,
          dispersion: 0.14,
          tint: (base ?? p.glassChrome).withValues(alpha: 0.15),
          specular: 1.28,
          rimTopAlpha: 1.0,
          rimMidAlpha: 0.36,
          rimBottomAlpha: 0.80,
          outerHairlineAlpha: 0.11,
          shadowColor: const Color(0xFF0F172A),
          shadowAlpha: 0.13,
          shadowBlur: 22,
          topSheenAlpha: 0.06,
        ),
        GlassVariant.prominent => _GlassSpec(
          blurSigma: 4.5,
          bezelLogical: 14,
          refractLogical: 18,
          dispersion: 0.085,
          tint: base != null
              ? Color.alphaBlend(
                  base.withValues(alpha: 0.22),
                  p.glassChrome,
                ).withValues(alpha: 0.21)
              : p.glassChrome.withValues(alpha: 0.21),
          specular: 1.22,
          rimTopAlpha: 1.0,
          rimMidAlpha: 0.36,
          rimBottomAlpha: 0.74,
          outerHairlineAlpha: 0.10,
          shadowColor: const Color(0xFF0F172A),
          shadowAlpha: 0.10,
          shadowBlur: 14,
          topSheenAlpha: 0.06,
        ),
        GlassVariant.chip => _GlassSpec(
          blurSigma: 4.5,
          bezelLogical: 15,
          refractLogical: 20,
          dispersion: 0.105,
          tint: (base ?? p.glassChrome).withValues(alpha: 0.17),
          specular: 1.20,
          rimTopAlpha: 0.98,
          rimMidAlpha: 0.36,
          rimBottomAlpha: 0.74,
          outerHairlineAlpha: 0.10,
          shadowColor: const Color(0xFF0F172A),
          shadowAlpha: 0.09,
          shadowBlur: 14,
          topSheenAlpha: 0.05,
        ),
        GlassVariant.sheet => _GlassSpec(
          blurSigma: 7.5,
          bezelLogical: 26,
          refractLogical: 26,
          dispersion: 0.09,
          tint: (base ?? p.glassSheet).withValues(alpha: 0.22),
          specular: 1.18,
          rimTopAlpha: 1.0,
          rimMidAlpha: 0.36,
          rimBottomAlpha: 0.72,
          outerHairlineAlpha: 0.12,
          shadowColor: const Color(0xFF0F172A),
          shadowAlpha: 0.16,
          shadowBlur: 28,
          topSheenAlpha: 0.05,
        ),
        GlassVariant.subtleCard => _GlassSpec(
          blurSigma: 5.5,
          bezelLogical: 18,
          refractLogical: 17,
          dispersion: 0.065,
          tint: (base ?? p.glassChrome).withValues(
            alpha: hasCustomBg ? 0.45 : 0.38,
          ),
          specular: 1.02,
          rimTopAlpha: 0.98,
          rimMidAlpha: 0.32,
          rimBottomAlpha: 0.70,
          outerHairlineAlpha: 0.085,
          shadowColor: const Color(0xFF0F172A),
          shadowAlpha: 0.085,
          shadowBlur: 18,
          topSheenAlpha: 0.04,
        ),
      };
    }

    return switch (variant) {
      GlassVariant.chrome => _GlassSpec(
        blurSigma: 5.0,
        bezelLogical: 24,
        refractLogical: 30,
        dispersion: 0.145,
        tint: (base ?? p.glassChrome).withValues(alpha: 0.20),
        specular: 1.24,
        rimTopAlpha: 0.50,
        rimMidAlpha: 0.13,
        rimBottomAlpha: 0.28,
        outerHairlineAlpha: 0.0,
        shadowColor: Colors.black,
        shadowAlpha: 0.42,
        shadowBlur: 28,
        topSheenAlpha: 0.06,
      ),
      GlassVariant.prominent => _GlassSpec(
        blurSigma: 4.5,
        bezelLogical: 14,
        refractLogical: 18,
        dispersion: 0.09,
        tint: base != null
            ? Color.alphaBlend(
                base.withValues(alpha: 0.32),
                p.glassChrome,
              ).withValues(alpha: 0.26)
            : p.primary.withValues(alpha: 0.24),
        specular: 1.20,
        rimTopAlpha: 0.48,
        rimMidAlpha: 0.13,
        rimBottomAlpha: 0.26,
        outerHairlineAlpha: 0.0,
        shadowColor: Colors.black,
        shadowAlpha: 0.28,
        shadowBlur: 16,
        topSheenAlpha: 0.06,
      ),
      GlassVariant.chip => _GlassSpec(
        blurSigma: 4.2,
        bezelLogical: 15,
        refractLogical: 20,
        dispersion: 0.11,
        tint: (base ?? p.glassChrome).withValues(alpha: 0.22),
        specular: 1.16,
        rimTopAlpha: 0.44,
        rimMidAlpha: 0.11,
        rimBottomAlpha: 0.22,
        outerHairlineAlpha: 0.0,
        shadowColor: Colors.black,
        shadowAlpha: 0.26,
        shadowBlur: 14,
        topSheenAlpha: 0.05,
      ),
      GlassVariant.sheet => _GlassSpec(
        blurSigma: 7.5,
        bezelLogical: 26,
        refractLogical: 26,
        dispersion: 0.09,
        tint: (base ?? p.glassSheet).withValues(alpha: 0.26),
        specular: 1.12,
        rimTopAlpha: 0.40,
        rimMidAlpha: 0.10,
        rimBottomAlpha: 0.20,
        outerHairlineAlpha: 0.0,
        shadowColor: Colors.black,
        shadowAlpha: 0.50,
        shadowBlur: 34,
        topSheenAlpha: 0.05,
      ),
      GlassVariant.subtleCard => _GlassSpec(
        blurSigma: 5.0,
        bezelLogical: 18,
        refractLogical: 16,
        dispersion: 0.075,
        tint: (base ?? p.surface).withValues(
          alpha: hasCustomBg ? 0.45 : 0.40,
        ),
        specular: 0.98,
        rimTopAlpha: 0.34,
        rimMidAlpha: 0.09,
        rimBottomAlpha: 0.18,
        outerHairlineAlpha: 0.0,
        shadowColor: Colors.black,
        shadowAlpha: 0.28,
        shadowBlur: 22,
        topSheenAlpha: 0.04,
      ),
    };
  }

  Widget _buildQualityGlass(
    MomoPalette p,
    bool hasCustomBg,
    double dpr,
    ShapeBorder shape,
    Listenable? directRepaint,
    Listenable? viewportRepaint,
    Listenable? scrollRepaint,
  ) {
    final spec = _specForQuality(p, hasCustomBg);
    final content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;
    final rimTint = borderColor ?? p.glassRim;

    final innerContent = CustomPaint(
      foregroundPainter: _RimBorderPainter(
        shape: shape,
        strokeWidth: (p.isLight ? 1.45 : 1.2) / dpr,
        topLeftColor: rimTint.withValues(alpha: spec.rimTopAlpha),
        midColor: rimTint.withValues(alpha: spec.rimMidAlpha),
        bottomRightColor: rimTint.withValues(alpha: spec.rimBottomAlpha),
        topSheenAlpha: spec.topSheenAlpha,
        outerHairlineColor: spec.outerHairlineAlpha > 0
            ? const Color(0xFF0F172A).withValues(alpha: spec.outerHairlineAlpha)
            : null,
        touchState: touchState,
        isLight: p.isLight,
        primaryGlow: p.primaryGlow,
      ),
      child: content,
    );

    Widget surface;
    if (LiquidGlassShader.isAvailable) {
      surface = _clipForShape(
        shape,
        _LiquidGlassShaderBackdrop(
          dpr: dpr,
          radiusLogical: radius,
          bezelLogical: spec.bezelLogical,
          refractLogical: spec.refractLogical,
          dispersion: spec.dispersion,
          blurSigma: spec.blurSigma,
          tint: spec.tint,
          specularStrength: spec.specular,
          isLight: p.isLight,
          touchState: touchState,
          repaintListenable: directRepaint,
          viewportListenable: viewportRepaint,
          scrollListenable: scrollRepaint,
          child: innerContent,
        ),
      );
    } else {
      surface = _clipForShape(
        shape,
        BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: spec.blurSigma,
            sigmaY: spec.blurSigma,
            tileMode: TileMode.clamp,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: spec.tint),
            child: innerContent,
          ),
        ),
      );
    }

    if (!shadow) return surface;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: [
          BoxShadow(
            color: spec.shadowColor.withValues(alpha: spec.shadowAlpha),
            blurRadius: spec.shadowBlur,
            offset: Offset(
              0,
              variant == GlassVariant.subtleCard ? 5 : (p.isLight ? 7 : 8),
            ),
            blurStyle: BlurStyle.outer,
          ),
        ],
      ),
      child: surface,
    );
  }

  Widget _buildBalancedGlass(MomoPalette p, double dpr, ShapeBorder shape) {
    final (sigma, fillColor, rimTop, rimMid, rimBottom, shadowAlpha) = p.isLight
        ? switch (variant) {
            GlassVariant.chrome => (
              12.0,
              (tintColor ?? p.glassChrome).withValues(alpha: 0.50),
              0.96,
              0.36,
              0.70,
              0.11,
            ),
            GlassVariant.prominent => (
              10.0,
              tintColor != null
                  ? Color.alphaBlend(
                      tintColor!.withValues(alpha: 0.16),
                      p.glassChrome,
                    ).withValues(alpha: 0.56)
                  : Color.alphaBlend(
                      p.primary.withValues(alpha: 0.14),
                      p.glassChrome,
                    ).withValues(alpha: 0.56),
              0.94,
              0.34,
              0.62,
              0.09,
            ),
            GlassVariant.chip => (
              10.0,
              (tintColor ?? p.glassChrome).withValues(alpha: 0.54),
              0.94,
              0.34,
              0.64,
              0.08,
            ),
            GlassVariant.sheet => (
              14.0,
              (tintColor ?? p.glassSheet).withValues(alpha: 0.58),
              0.94,
              0.34,
              0.60,
              0.16,
            ),
            GlassVariant.subtleCard => (0.0, p.surface, 0.0, 0.0, 0.0, 0.0),
          }
        : switch (variant) {
            GlassVariant.chrome => (
              12.0,
              (tintColor ?? p.glassChrome).withValues(alpha: 0.52),
              0.30,
              0.08,
              0.16,
              0.30,
            ),
            GlassVariant.prominent => (
              10.0,
              tintColor != null
                  ? Color.alphaBlend(
                      tintColor!.withValues(alpha: 0.24),
                      p.glassChrome,
                    ).withValues(alpha: 0.56)
                  : p.primary.withValues(alpha: 0.24),
              0.32,
              0.09,
              0.18,
              0.22,
            ),
            GlassVariant.chip => (
              10.0,
              (tintColor ?? p.glassChrome).withValues(alpha: 0.54),
              0.28,
              0.07,
              0.14,
              0.18,
            ),
            GlassVariant.sheet => (
              14.0,
              (tintColor ?? p.glassSheet).withValues(alpha: 0.58),
              0.26,
              0.07,
              0.14,
              0.42,
            ),
            GlassVariant.subtleCard => (0.0, p.surface, 0.0, 0.0, 0.0, 0.0),
          };

    final rimTint = borderColor ?? p.glassRim;
    final content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;

    Widget surface = RepaintBoundary(
      child: _clipForShape(
        shape,
        BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: TileMode.clamp,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: fillColor),
            child: CustomPaint(
              foregroundPainter: _RimBorderPainter(
                shape: shape,
                strokeWidth: (p.isLight ? 1.25 : 1.05) / dpr,
                topLeftColor: rimTint.withValues(alpha: rimTop),
                midColor: rimTint.withValues(alpha: rimMid),
                bottomRightColor: rimTint.withValues(alpha: rimBottom),
                topSheenAlpha: p.isLight ? 0.13 : 0.04,
                outerHairlineColor: p.isLight
                    ? const Color(0xFF0F172A).withValues(alpha: 0.08)
                    : null,
                isLight: p.isLight,
                primaryGlow: p.primaryGlow,
              ),
              child: content,
            ),
          ),
        ),
      ),
    );

    if (!shadow) return surface;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: [
          BoxShadow(
            color: (p.isLight ? const Color(0xFF0F172A) : Colors.black)
                .withValues(alpha: shadowAlpha),
            blurRadius: p.isLight ? 18 : 18,
            offset: Offset(0, p.isLight ? 6 : 7),
            blurStyle: BlurStyle.outer,
          ),
        ],
      ),
      child: surface,
    );
  }

  Widget _buildPerformanceSurface(MomoPalette p, double dpr, ShapeBorder shape) {
    final fillColor = p.isLight
        ? switch (variant) {
            GlassVariant.chrome =>
              (tintColor ?? p.surface).withValues(alpha: 0.98),
            GlassVariant.prominent => tintColor != null
                ? Color.alphaBlend(
                    tintColor!.withValues(alpha: 0.14),
                    p.surface,
                  )
                : Color.alphaBlend(
                    p.primary.withValues(alpha: 0.14),
                    p.surface,
                  ),
            GlassVariant.chip =>
              (tintColor ?? p.surface).withValues(alpha: 0.97),
            GlassVariant.sheet => (tintColor ?? p.sheet).withValues(alpha: 1.0),
            GlassVariant.subtleCard =>
              (tintColor ?? p.surface).withValues(alpha: 1.0),
          }
        : switch (variant) {
            GlassVariant.chrome =>
              (tintColor ?? p.surfaceElevated).withValues(alpha: 0.98),
            GlassVariant.prominent => tintColor != null
                ? Color.alphaBlend(
                    tintColor!.withValues(alpha: 0.18),
                    p.surfaceElevated,
                  )
                : Color.alphaBlend(
                    p.primary.withValues(alpha: 0.18),
                    p.surfaceElevated,
                  ),
            GlassVariant.chip =>
              (tintColor ?? p.surfaceElevated).withValues(alpha: 0.98),
            GlassVariant.sheet => (tintColor ?? p.sheet).withValues(alpha: 1.0),
            GlassVariant.subtleCard =>
              (tintColor ?? p.surface).withValues(alpha: 1.0),
          };

    final rimTint = borderColor ?? p.glassRim;
    final content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;
    final isCard = variant == GlassVariant.subtleCard;

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fillColor,
        shape: shape,
        shadows: shadow
            ? [
                BoxShadow(
                  color: (p.isLight ? const Color(0xFF0F172A) : Colors.black)
                      .withValues(
                        alpha: p.isLight
                            ? (isCard ? 0.065 : 0.09)
                            : (isCard ? 0.20 : 0.28),
                      ),
                  blurRadius: p.isLight ? (isCard ? 16 : 18) : 14,
                  spreadRadius: p.isLight ? -2 : 0,
                  offset: Offset(0, isCard ? 4 : 6),
                ),
                if (p.isLight)
                  const BoxShadow(
                    color: Color(0x070F172A),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
              ]
            : null,
      ),
      child: _clipForShape(
        shape,
        CustomPaint(
          foregroundPainter: _RimBorderPainter(
            shape: shape,
            strokeWidth: math.max(0.5, 0.85 / dpr),
            topLeftColor: p.isLight
                ? (borderColor != null
                      ? borderColor!.withValues(alpha: 0.45)
                      : Colors.white.withValues(alpha: 0.95))
                : rimTint.withValues(alpha: 0.16),
            midColor: p.isLight
                ? (borderColor != null
                      ? borderColor!.withValues(alpha: 0.30)
                      : const Color(0x160F172A))
                : p.outlineStrong.withValues(alpha: 0.62),
            bottomRightColor: p.isLight
                ? (borderColor != null
                      ? borderColor!.withValues(alpha: 0.36)
                      : const Color(0x200F172A))
                : rimTint.withValues(alpha: 0.08),
            topSheenAlpha: 0.0,
            isLight: p.isLight,
            primaryGlow: p.primaryGlow,
          ),
          child: content,
        ),
      ),
    );
  }
}

class _GlassSpec {
  const _GlassSpec({
    required this.blurSigma,
    required this.bezelLogical,
    required this.refractLogical,
    required this.dispersion,
    required this.tint,
    required this.specular,
    required this.rimTopAlpha,
    required this.rimMidAlpha,
    required this.rimBottomAlpha,
    required this.outerHairlineAlpha,
    required this.shadowColor,
    required this.shadowAlpha,
    required this.shadowBlur,
    required this.topSheenAlpha,
  });

  final double blurSigma;
  final double bezelLogical;
  final double refractLogical;
  final double dispersion;
  final Color tint;
  final double specular;
  final double rimTopAlpha;
  final double rimMidAlpha;
  final double rimBottomAlpha;
  final double outerHairlineAlpha;
  final Color shadowColor;
  final double shadowAlpha;
  final double shadowBlur;
  final double topSheenAlpha;
}

class _LiquidGlassShaderBackdrop extends SingleChildRenderObjectWidget {
  const _LiquidGlassShaderBackdrop({
    required this.dpr,
    required this.radiusLogical,
    required this.bezelLogical,
    required this.refractLogical,
    required this.dispersion,
    required this.blurSigma,
    required this.tint,
    required this.specularStrength,
    required this.isLight,
    this.touchState,
    this.repaintListenable,
    this.viewportListenable,
    this.scrollListenable,
    super.child,
  });

  final double dpr;
  final double radiusLogical;
  final double bezelLogical;
  final double refractLogical;
  final double dispersion;
  final double blurSigma;
  final Color tint;
  final double specularStrength;
  final bool isLight;
  final ValueListenable<GlassTouchState>? touchState;
  final Listenable? repaintListenable;
  final Listenable? viewportListenable;
  final Listenable? scrollListenable;

  @override
  _RenderLiquidGlassBackdrop createRenderObject(BuildContext context) {
    return _RenderLiquidGlassBackdrop(
      dpr: dpr,
      radiusLogical: radiusLogical,
      bezelLogical: bezelLogical,
      refractLogical: refractLogical,
      dispersion: dispersion,
      blurSigma: blurSigma,
      tint: tint,
      specularStrength: specularStrength,
      isLight: isLight,
      touchState: touchState,
      repaintListenable: repaintListenable,
      viewportListenable: viewportListenable,
      scrollListenable: scrollListenable,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiquidGlassBackdrop renderObject,
  ) {
    renderObject
      ..dpr = dpr
      ..radiusLogical = radiusLogical
      ..bezelLogical = bezelLogical
      ..refractLogical = refractLogical
      ..dispersion = dispersion
      ..blurSigma = blurSigma
      ..tint = tint
      ..specularStrength = specularStrength
      ..isLight = isLight
      ..touchState = touchState
      ..repaintListenable = repaintListenable
      ..viewportListenable = viewportListenable
      ..scrollListenable = scrollListenable;
  }
}

class _RenderLiquidGlassBackdrop extends RenderProxyBox {
  _RenderLiquidGlassBackdrop({
    required this._dpr,
    required this._radiusLogical,
    required this._bezelLogical,
    required this._refractLogical,
    required this._dispersion,
    required this._blurSigma,
    required this._tint,
    required this._specularStrength,
    required this._isLight,
    ValueListenable<GlassTouchState>? touchState,
    Listenable? repaintListenable,
    Listenable? viewportListenable,
    Listenable? scrollListenable,
  }) {
    this.touchState = touchState;
    this.repaintListenable = repaintListenable;
    this.viewportListenable = viewportListenable;
    this.scrollListenable = scrollListenable;
  }

  double _dpr;
  double _radiusLogical;
  double _bezelLogical;
  double _refractLogical;
  double _dispersion;
  double _blurSigma;
  Color _tint;
  double _specularStrength;
  bool _isLight;
  ValueListenable<GlassTouchState>? _touchState;
  Listenable? _repaintListenable;
  Listenable? _viewportListenable;
  Listenable? _scrollListenable;
  ui.FragmentShader? _shader;
  ui.ImageFilter? _cachedFilter;
  bool _filterDirty = true;
  double _lastLeftPx = double.nan;
  double _lastTopPx = double.nan;
  double _lastWidthPx = double.nan;
  double _lastHeightPx = double.nan;
  GlassTouchState _lastTouch = GlassTouchState.idle;

  void _invalidateFilter() {
    _filterDirty = true;
    markNeedsPaint();
  }

  set dpr(double value) {
    if (_dpr == value) return;
    _dpr = value;
    _invalidateFilter();
  }

  set radiusLogical(double value) {
    if (_radiusLogical == value) return;
    _radiusLogical = value;
    _invalidateFilter();
  }

  set bezelLogical(double value) {
    if (_bezelLogical == value) return;
    _bezelLogical = value;
    _invalidateFilter();
  }

  set refractLogical(double value) {
    if (_refractLogical == value) return;
    _refractLogical = value;
    _invalidateFilter();
  }

  set dispersion(double value) {
    if (_dispersion == value) return;
    _dispersion = value;
    _invalidateFilter();
  }

  set blurSigma(double value) {
    if (_blurSigma == value) return;
    _blurSigma = value;
    _invalidateFilter();
  }

  set tint(Color value) {
    if (_tint == value) return;
    _tint = value;
    _invalidateFilter();
  }

  set specularStrength(double value) {
    if (_specularStrength == value) return;
    _specularStrength = value;
    _invalidateFilter();
  }

  set isLight(bool value) {
    if (_isLight == value) return;
    _isLight = value;
    _invalidateFilter();
  }

  set touchState(ValueListenable<GlassTouchState>? value) {
    if (_touchState == value) return;
    if (attached) {
      _touchState?.removeListener(markNeedsPaint);
    }
    _touchState = value;
    if (attached) {
      _touchState?.addListener(markNeedsPaint);
    }
    markNeedsPaint();
  }

  set repaintListenable(Listenable? value) {
    if (_repaintListenable == value) return;
    if (attached) {
      _repaintListenable?.removeListener(markNeedsPaint);
    }
    _repaintListenable = value;
    if (attached) {
      _repaintListenable?.addListener(markNeedsPaint);
    }
    markNeedsPaint();
  }

  set viewportListenable(Listenable? value) {
    if (_viewportListenable == value) return;
    if (attached) {
      _viewportListenable?.removeListener(_onViewportTick);
    }
    _viewportListenable = value;
    if (attached) {
      _viewportListenable?.addListener(_onViewportTick);
    }
  }

  set scrollListenable(Listenable? value) {
    if (_scrollListenable == value) return;
    if (attached) {
      _scrollListenable?.removeListener(markNeedsPaint);
    }
    _scrollListenable = value;
    if (attached) {
      _scrollListenable?.addListener(markNeedsPaint);
    }
  }

  void _onViewportTick() {
    if (!attached || !hasSize) return;
    // Skip repainting glass cards parked completely off-screen in kept-alive tabs.
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view != null) {
      final viewW = view.physicalSize.width;
      final viewH = view.physicalSize.height;
      final rect = MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
      if (rect.right * _dpr < -8 ||
          rect.left * _dpr > viewW + 8 ||
          rect.bottom * _dpr < -8 ||
          rect.top * _dpr > viewH + 8) {
        return;
      }
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _touchState?.addListener(markNeedsPaint);
    _repaintListenable?.addListener(markNeedsPaint);
    _viewportListenable?.addListener(_onViewportTick);
    _scrollListenable?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _touchState?.removeListener(markNeedsPaint);
    _repaintListenable?.removeListener(markNeedsPaint);
    _viewportListenable?.removeListener(_onViewportTick);
    _scrollListenable?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    _cachedFilter = null;
    super.dispose();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final program = LiquidGlassShader.program;
    if (program == null || !ui.ImageFilter.isShaderFilterSupported) {
      super.paint(context, offset);
      return;
    }

    final transform = getTransformTo(null);
    final globalRect = MatrixUtils.transformRect(transform, Offset.zero & size);
    final leftPx = globalRect.left * _dpr;
    final topPx = globalRect.top * _dpr;
    final widthPx = math.max(1.0, globalRect.width * _dpr);
    final heightPx = math.max(1.0, globalRect.height * _dpr);

    // Avoid allocating GPU BackdropFilter passes for cards outside the viewport.
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view != null) {
      final viewW = view.physicalSize.width;
      final viewH = view.physicalSize.height;
      if (leftPx + widthPx < -4 ||
          leftPx > viewW + 4 ||
          topPx + heightPx < -4 ||
          topPx > viewH + 4) {
        super.paint(context, offset);
        return;
      }
    }

    final touch = _touchState?.value ?? GlassTouchState.idle;
    final rectMoved =
        (leftPx - _lastLeftPx).abs() > 0.25 ||
        (topPx - _lastTopPx).abs() > 0.25 ||
        (widthPx - _lastWidthPx).abs() > 0.25 ||
        (heightPx - _lastHeightPx).abs() > 0.25;
    final touchChanged = touch != _lastTouch;

    if (_cachedFilter == null || _filterDirty || rectMoved || touchChanged) {
      final shader = _shader ??= program.fragmentShader();
      final radiusPx = _radiusLogical >= 900
          ? math.min(widthPx, heightPx) * 0.5
          : math.min(_radiusLogical * _dpr, math.min(widthPx, heightPx) * 0.5);
      final bezelPx = _bezelLogical * _dpr;
      final refractPx = _refractLogical * _dpr;

      shader
        ..setFloat(0, widthPx)
        ..setFloat(1, heightPx)
        ..setFloat(2, leftPx)
        ..setFloat(3, topPx)
        ..setFloat(4, widthPx)
        ..setFloat(5, heightPx)
        ..setFloat(6, radiusPx)
        ..setFloat(7, bezelPx)
        ..setFloat(8, refractPx)
        ..setFloat(9, _dispersion)
        ..setFloat(10, _tint.r)
        ..setFloat(11, _tint.g)
        ..setFloat(12, _tint.b)
        ..setFloat(13, _tint.a)
        ..setFloat(14, touch.position.dx.clamp(0.0, 1.0))
        ..setFloat(15, touch.position.dy.clamp(0.0, 1.0))
        ..setFloat(16, touch.intensity.clamp(0.0, 1.0))
        ..setFloat(17, _specularStrength)
        ..setFloat(18, _isLight ? 1.0 : 0.0)
        ..setFloat(19, _isLight ? 1.50 : 1.38)
        ..setFloat(20, _isLight ? 0.0 : 0.08)
        ..setFloat(21, _isLight ? 1.22 : 1.15);

      final shaderFilter = ui.ImageFilter.shader(
        shader,
        filterQuality: FilterQuality.medium,
      );
      _cachedFilter = _blurSigma > 0.05
          ? ui.ImageFilter.compose(
              outer: shaderFilter,
              inner: ui.ImageFilter.blur(
                sigmaX: _blurSigma,
                sigmaY: _blurSigma,
                tileMode: TileMode.clamp,
              ),
            )
          : shaderFilter;
      _lastLeftPx = leftPx;
      _lastTopPx = topPx;
      _lastWidthPx = widthPx;
      _lastHeightPx = heightPx;
      _lastTouch = touch;
      _filterDirty = false;
    }

    final backdropLayer =
        (layer is BackdropFilterLayer ? layer as BackdropFilterLayer : null) ??
        BackdropFilterLayer();
    backdropLayer
      ..filter = _cachedFilter!
      ..blendMode = BlendMode.srcOver;
    layer = backdropLayer;
    context.pushLayer(backdropLayer, super.paint, offset);
  }
}

class _RimBorderPainter extends CustomPainter {
  _RimBorderPainter({
    required this.shape,
    required this.strokeWidth,
    required this.topLeftColor,
    required this.midColor,
    required this.bottomRightColor,
    required this.topSheenAlpha,
    required this.isLight,
    required this.primaryGlow,
    this.outerHairlineColor,
    this.touchState,
  }) : super(repaint: touchState);

  final ShapeBorder shape;
  final double strokeWidth;
  final Color topLeftColor;
  final Color midColor;
  final Color bottomRightColor;
  final double topSheenAlpha;
  final bool isLight;
  final Color primaryGlow;
  final Color? outerHairlineColor;
  final ValueListenable<GlassTouchState>? touchState;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final path = shape.getOuterPath(rect);

    if (topSheenAlpha > 0.001) {
      final sheenPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height * 0.48),
          [
            Colors.white.withValues(alpha: topSheenAlpha),
            Colors.white.withValues(alpha: topSheenAlpha * 0.22),
            Colors.transparent,
          ],
          const [0.0, 0.38, 1.0],
        );
      canvas.drawPath(path, sheenPaint);
    }

    final touch = touchState?.value;
    if (touch != null && touch.intensity > 0.01) {
      final center = Offset(
        touch.position.dx.clamp(0.0, 1.0) * size.width,
        touch.position.dy.clamp(0.0, 1.0) * size.height,
      );
      final spotRadius = math.max(size.shortestSide * 0.9, 54.0);
      final spotPaint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          spotRadius,
          [
            (isLight ? Colors.white : MomoColors.glassRimCool)
                .withValues(alpha: (isLight ? 0.30 : 0.16) * touch.intensity),
            primaryGlow.withValues(
              alpha: (isLight ? 0.07 : 0.06) * touch.intensity,
            ),
            Colors.transparent,
          ],
          const [0.0, 0.45, 1.0],
        );
      canvas.drawPath(path, spotPaint);
    }

    final insetRect = rect.deflate(strokeWidth * 0.5);
    final rimPath = shape.getOuterPath(insetRect);
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        [topLeftColor, midColor, bottomRightColor],
        const [0.0, 0.48, 1.0],
      );
    canvas.drawPath(rimPath, rimPaint);

    // Subtle crisp outer boundary hairline in light mode (reuses outer path
    // to avoid computing a third ContinuousRectangleBorder Bezier path).
    if (outerHairlineColor != null) {
      final outerPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.65
        ..color = outerHairlineColor!;
      canvas.drawPath(path, outerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RimBorderPainter oldDelegate) {
    return oldDelegate.shape != shape ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.topLeftColor != topLeftColor ||
        oldDelegate.midColor != midColor ||
        oldDelegate.bottomRightColor != bottomRightColor ||
        oldDelegate.topSheenAlpha != topSheenAlpha ||
        oldDelegate.isLight != isLight ||
        oldDelegate.outerHairlineColor != outerHairlineColor ||
        oldDelegate.touchState != touchState;
  }
}
