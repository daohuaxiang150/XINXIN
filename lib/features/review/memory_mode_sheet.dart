import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../data/models/app_settings.dart';

IconData memoryModeIcon(MemoryMode mode) {
  return switch (mode) {
    MemoryMode.enToZh => LucideIcons.languages,
    MemoryMode.zhToEn => LucideIcons.arrowLeftRight,
    MemoryMode.listening => LucideIcons.headphones,
    MemoryMode.spelling => LucideIcons.keyboard,
  };
}

/// Opens a compact Liquid Glass sheet allowing single-tap switching across all
/// 4 study modes (`英中 / 中英 / 听音 / 拼写`).
Future<MemoryMode?> showMemoryModeSheet({
  required BuildContext context,
  required MemoryMode current,
}) {
  return showFluidGlassSheet<MemoryMode>(
    context: context,
    builder: (sheetContext) => _MemoryModeSheet(current: current),
  );
}

class _MemoryModeSheet extends StatelessWidget {
  const _MemoryModeSheet({required this.current});

  final MemoryMode current;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final innerRadius = MomoRadius.sheetInner;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '记忆模式',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  letterSpacing: -0.25,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '切换后在复习页立即生效，进度与 FSRS-7 调度无缝衔接。',
                style: TextStyle(
                  fontSize: 12,
                  color: p.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < MemoryMode.values.length; i++) ...[
              if (i != 0) const SizedBox(height: 8),
              _ModeOptionTile(
                mode: MemoryMode.values[i],
                selected: MemoryMode.values[i] == current,
                radius: innerRadius,
                dpr: dpr,
                onTap: () => Navigator.of(context).pop(MemoryMode.values[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  const _ModeOptionTile({
    required this.mode,
    required this.selected,
    required this.radius,
    required this.dpr,
    required this.onTap,
  });

  final MemoryMode mode;
  final bool selected;
  final double radius;
  final double dpr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.97,
      haptic: FluidHaptic.selection,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: ShapeDecoration(
          color: selected ? p.primarySoft : p.insetFill,
          shape: squircleShape(
            radius: radius,
            color: selected ? p.primaryBorder : p.outline,
            width: selected ? 1.1 : (0.9 / dpr),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: selected
                    ? p.primary.withValues(alpha: p.isLight ? 0.16 : 0.22)
                    : (p.isLight
                          ? Colors.white.withValues(alpha: 0.65)
                          : Colors.white.withValues(alpha: 0.05)),
                shape: BoxShape.circle,
              ),
              child: Icon(
                memoryModeIcon(mode),
                size: 17,
                color: selected ? p.primaryGlow : p.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mode.label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: selected ? p.primaryGlow : p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    mode.description,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(LucideIcons.check, size: 18, color: p.primaryGlow),
          ],
        ),
      ),
    );
  }
}
