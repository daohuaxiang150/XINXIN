import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'momo_colors.dart';

/// Unified Squircle corner radius system following concentric nesting:
/// innerRadius = max(6, outerRadius - insetPadding).
abstract final class MomoRadius {
  static const double card = 22;
  static const double cardInner = 12;
  static const double sheet = 32;
  static const double sheetInner = 16;
  static const double dialog = 28;
  static const double button = 16;
  static const double control = 14;
  static const double nav = 34;
  static const double pill = 999;

  /// Computes a concentric inner radius for a child inset by [padding].
  static double concentric(double outer, double padding, {double min = 6}) {
    if (outer >= 900) return pill;
    return math.max(min, outer - padding);
  }
}

/// Returns Apple-style continuous curvature (Squircle) shape.
/// Note: Flutter's [ContinuousRectangleBorder] applies extra corner smoothing
/// beyond standard circular arcs, so multiplying radius by ~1.18 aligns its
/// visual curvature tightly with iOS continuous corners.
ShapeBorder squircleShape({
  double radius = MomoRadius.card,
  Color color = Colors.transparent,
  double width = 0,
}) {
  if (radius >= 900) {
    return StadiumBorder(
      side: width > 0 ? BorderSide(color: color, width: width) : BorderSide.none,
    );
  }
  return ContinuousRectangleBorder(
    borderRadius: BorderRadius.circular(radius * 1.18),
    side: width > 0 ? BorderSide(color: color, width: width) : BorderSide.none,
  );
}

ShapeBorder squircleBorder({
  double radius = MomoRadius.card,
  Color color = MomoColors.outline,
  double width = 0.5,
}) {
  return squircleShape(radius: radius, color: color, width: width);
}
