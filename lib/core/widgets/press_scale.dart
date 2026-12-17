import 'package:material_ui/material_ui.dart';

import 'fluid_pressable.dart';

/// Backward-compatible wrapper backed by zero-latency [FluidPressable].
class PressScale extends StatelessWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
    this.haptic = true,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;
  final HitTestBehavior behavior;

  @override
  Widget build(BuildContext context) {
    return FluidPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: scale,
      haptic: haptic ? FluidHaptic.light : FluidHaptic.none,
      behavior: behavior,
      child: child,
    );
  }
}
