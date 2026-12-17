import 'package:material_ui/material_ui.dart';

import '../theme/momo_colors.dart';
import '../theme/momo_shapes.dart';
import 'adaptive_glass_surface.dart';
import 'fluid_pressable.dart';

/// Primary Squircle card that adapts across all three render quality tiers via
/// [AdaptiveGlassSurface]:
/// - Quality: translucent Liquid Glass with subtle rim refraction & specular edge
/// - Balanced: lightweight semi-translucent card with crisp highlight edge
/// - Performance: 100% solid opaque card with hairline gradient border
class SquircleCard extends StatelessWidget {
  const SquircleCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.radius = MomoRadius.card,
    this.borderColor,
    this.borderWidth,
    this.gradient,
    this.onTap,
    this.clip = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final Color? borderColor;
  final double? borderWidth;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (gradient != null) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final shape = squircleShape(
        radius: radius,
        color: borderColor ?? p.outline,
        width: borderWidth ?? (1 / dpr),
      );
      Widget card = Container(
        decoration: ShapeDecoration(
          shape: shape,
          gradient: gradient,
          shadows: p.isLight
              ? [
                  BoxShadow(
                    color: p.cardShadow,
                    blurRadius: 16,
                    spreadRadius: -2,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        padding: padding,
        child: child,
      );
      if (clip) {
        card = ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: card,
        );
      }
      if (onTap != null) {
        card = FluidPressable(
          pressedScale: 0.98,
          haptic: FluidHaptic.light,
          onTap: onTap,
          child: card,
        );
      }
      return card;
    }

    if (onTap != null) {
      return FluidPressable(
        pressedScale: 0.98,
        haptic: FluidHaptic.light,
        onTap: onTap,
        builder: (context, touchState) {
          return AdaptiveGlassSurface(
            variant: GlassVariant.subtleCard,
            radius: radius,
            padding: padding,
            tintColor: color,
            borderColor: borderColor,
            shadow: true,
            touchState: touchState,
            child: child,
          );
        },
      );
    }

    return AdaptiveGlassSurface(
      variant: GlassVariant.subtleCard,
      radius: radius,
      padding: padding,
      tintColor: color,
      borderColor: borderColor,
      shadow: true,
      child: child,
    );
  }
}
