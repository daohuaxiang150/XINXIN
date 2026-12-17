import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/momo_colors.dart';
import '../theme/momo_shapes.dart';
import 'adaptive_glass_surface.dart';
import 'fluid_pressable.dart';

class GlassNavBar extends StatelessWidget {
  const GlassNavBar({
    super.key,
    required this.currentIndex,
    required this.onChanged,
    this.badges = const {0: 20, 1: 10},
    this.dots = const {},
  });

  final int currentIndex;
  final ValueChanged<int> onChanged;
  final Map<int, int> badges;
  final Set<int> dots;

  static const _items = [
    _NavItem(label: '复习', icon: LucideIcons.history),
    _NavItem(label: '选词', icon: LucideIcons.libraryBig),
    _NavItem(label: '统计', icon: LucideIcons.chartNoAxesColumn),
    _NavItem(label: '我的', icon: LucideIcons.user),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AdaptiveGlassSurface(
        variant: GlassVariant.chrome,
        radius: MomoRadius.nav,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SizedBox(
          height: 68,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: _NavButton(
                    item: _items[i],
                    active: i == currentIndex,
                    badgeCount: badges[i],
                    showDot: dots.contains(i),
                    onTap: () => onChanged(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem({required this.label, required this.icon});

  final String label;
  final IconData icon;
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.active,
    required this.onTap,
    this.badgeCount,
    this.showDot = false,
  });

  final _NavItem item;
  final bool active;
  final VoidCallback onTap;
  final int? badgeCount;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = active ? p.primaryGlow : p.textSecondary;
    return FluidPressable(
      pressedScale: 0.93,
      haptic: FluidHaptic.selection,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        decoration: BoxDecoration(
          color: active ? p.primarySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: active ? 1.06 : 1,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: Icon(item.icon, size: 21, color: color),
                ),
                const SizedBox(height: 3),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.1,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                    letterSpacing: 0.2,
                  ),
                  child: Text(item.label),
                ),
              ],
            ),
            if (badgeCount != null)
              Positioned(
                right: badgeCount! >= 1000 ? 4 : 10,
                top: 3,
                child: _CountBadge(count: badgeCount!),
              ),
            if (showDot)
              Positioned(
                right: 15,
                top: 7,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: p.badge,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final large = count >= 1000;
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 17,
      padding: EdgeInsets.symmetric(horizontal: large ? 4 : 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.badge,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        maxLines: 1,
        style: TextStyle(
          fontSize: large ? 8.2 : 9.5,
          height: 1,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
