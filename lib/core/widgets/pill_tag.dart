import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../render/render_quality.dart';
import '../theme/momo_colors.dart';
import '../theme/momo_theme.dart';
import 'adaptive_glass_surface.dart';

class MomoPill extends ConsumerWidget {
  const MomoPill({
    super.key,
    required this.label,
    this.color,
    this.background,
    this.borderColor,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
    this.fontSize = 11.5,
    this.fontWeight = FontWeight.w500,
    this.useGlass = false,
    this.tabular = false,
  });

  final String label;
  final Color? color;
  final Color? background;
  final Color? borderColor;
  final IconData? icon;
  final EdgeInsetsGeometry padding;
  final double fontSize;
  final FontWeight fontWeight;
  final bool useGlass;
  final bool tabular;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final quality = ref.watch(renderQualityProvider);
    final fg = color ?? p.textSecondary;

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: fontSize + 2, color: fg),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: fontWeight,
              color: fg,
              height: 1.12,
              letterSpacing: 0.1,
              fontFeatures: tabular ? MomoTypography.tabular : null,
            ),
          ),
        ),
      ],
    );

    if (useGlass) {
      return AdaptiveGlassSurface(
        variant: GlassVariant.chip,
        radius: 999,
        padding: padding,
        tintColor: background,
        borderColor: borderColor,
        shadow: true,
        child: row,
      );
    }

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final baseBg = background ?? p.insetFill;

    if (quality == RenderQuality.quality) {
      final glassFillTop = p.isLight
          ? Color.alphaBlend(
              Colors.white.withValues(alpha: 0.56),
              baseBg.withValues(alpha: baseBg.a > 0.85 ? 0.34 : baseBg.a),
            )
          : Color.alphaBlend(
              Colors.white.withValues(alpha: 0.10),
              baseBg.withValues(alpha: baseBg.a > 0.85 ? 0.34 : baseBg.a),
            );
      final glassFillBottom = p.isLight
          ? Color.alphaBlend(
              Colors.white.withValues(alpha: 0.24),
              baseBg.withValues(alpha: baseBg.a > 0.85 ? 0.24 : baseBg.a),
            )
          : baseBg.withValues(alpha: baseBg.a > 0.85 ? 0.24 : baseBg.a);
      final rimColor = borderColor != null
          ? borderColor!.withValues(alpha: p.isLight ? 0.52 : 0.58)
          : (p.isLight
                ? Colors.white.withValues(alpha: 0.86)
                : p.glassRim.withValues(alpha: 0.22));
      return Container(
        padding: padding,
        decoration: ShapeDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [glassFillTop, glassFillBottom],
          ),
          shape: StadiumBorder(
            side: BorderSide(color: rimColor, width: 1.0 / dpr),
          ),
          shadows: [
            BoxShadow(
              color: (p.isLight ? const Color(0xFF0F172A) : Colors.black)
                  .withValues(alpha: p.isLight ? 0.05 : 0.18),
              blurRadius: 6,
              offset: const Offset(0, 1.5),
            ),
          ],
        ),
        child: row,
      );
    }

    if (quality == RenderQuality.balanced) {
      final balancedBg = baseBg.a > 0.85
          ? baseBg.withValues(alpha: p.isLight ? 0.72 : 0.65)
          : baseBg;
      return Container(
        padding: padding,
        decoration: ShapeDecoration(
          color: balancedBg,
          shape: StadiumBorder(
            side: BorderSide(
              color:
                  borderColor ??
                  (p.isLight
                      ? Colors.white.withValues(alpha: 0.60)
                      : p.glassRim.withValues(alpha: 0.12)),
              width: 1 / dpr,
            ),
          ),
        ),
        child: row,
      );
    }

    return Container(
      padding: padding,
      decoration: ShapeDecoration(
        color: baseBg,
        shape: StadiumBorder(
          side: BorderSide(
            color: borderColor ?? Colors.transparent,
            width: 1 / dpr,
          ),
        ),
      ),
      child: row,
    );
  }
}
