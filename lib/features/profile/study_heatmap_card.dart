import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/repositories/profile_stats_repository.dart';

/// High-precision interactive 120Hz GitHub/Anki-style review heatmap painted via
/// [CustomPainter] inside a [RepaintBoundary], supporting smooth horizontal
/// scrolling across 52 weeks and tap-to-inspect daily review popovers.
class StudyHeatmapCard extends StatefulWidget {
  const StudyHeatmapCard({
    super.key,
    required this.snapshot,
    this.now,
    this.weeks = 52,
  });

  final ProfileStatsSnapshot snapshot;
  final DateTime? now;
  final int weeks;

  @override
  State<StudyHeatmapCard> createState() => _StudyHeatmapCardState();
}

class _StudyHeatmapCardState extends State<StudyHeatmapCard> {
  static const double _cellSize = 12.5;
  static const double _cellGap = 3.5;
  static const double _step = _cellSize + _cellGap;
  static const double _monthHeaderHeight = 18.0;

  DateTime? _selectedDate;

  DateTime get _today {
    final base = (widget.now ?? DateTime.now()).toLocal();
    return DateTime(base.year, base.month, base.day);
  }

  /// Monday of the first displayed week column (column 0).
  DateTime get _gridStart {
    final today = _today;
    final currentWeekMonday = today.subtract(
      Duration(days: today.weekday - DateTime.monday),
    );
    return currentWeekMonday.subtract(Duration(days: (widget.weeks - 1) * 7));
  }

  void _handleTap(Offset localPosition) {
    final y = localPosition.dy - _monthHeaderHeight;
    if (y < 0) return;
    final col = (localPosition.dx / _step).floor();
    final row = (y / _step).floor();
    if (col < 0 || col >= widget.weeks || row < 0 || row >= 7) return;
    final tapped = _gridStart.add(Duration(days: col * 7 + row));
    if (tapped.isAfter(_today)) return;
    setState(() {
      if (_selectedDate == tapped) {
        _selectedDate = null;
      } else {
        _selectedDate = tapped;
      }
    });
  }

  List<Color> _levelColors(MomoPalette p) {
    if (p.isLight) {
      return [
        const Color(0x140F172A),
        p.primary.withValues(alpha: 0.24),
        p.primary.withValues(alpha: 0.48),
        p.primary.withValues(alpha: 0.74),
        p.primary,
      ];
    }
    return [
      const Color(0xFF23252C),
      p.primary.withValues(alpha: 0.30),
      p.primary.withValues(alpha: 0.54),
      p.primaryGlow.withValues(alpha: 0.78),
      p.primaryGlow,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final today = _today;
    final gridStart = _gridStart;
    final colors = _levelColors(p);
    final gridWidth = widget.weeks * _step - _cellGap;
    final gridHeight = _monthHeaderHeight + 7 * _step - _cellGap;

    final selected = _selectedDate;
    final selectedKey = selected == null
        ? null
        : ProfileStatsSnapshot.localDayKey(selected);
    final selectedActivity = selectedKey == null
        ? null
        : widget.snapshot.dailyActivity[selectedKey];

    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.calendarDays, size: 16.5, color: p.primaryGlow),
              const SizedBox(width: 7),
              Text(
                '学习热力图',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '少',
                style: TextStyle(fontSize: 10.5, color: p.textFaint),
              ),
              const SizedBox(width: 4),
              for (var lvl = 0; lvl < colors.length; lvl++) ...[
                Container(
                  width: 9.5,
                  height: 9.5,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: colors[lvl],
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Text(
                '多',
                style: TextStyle(fontSize: 10.5, color: p.textFaint),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '左右滑动查看全年足迹 · 点击方格查看当日详情',
            style: TextStyle(fontSize: 11.5, color: p.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: _monthHeaderHeight),
                child: SizedBox(
                  width: 18,
                  height: 7 * _step - _cellGap,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _weekdayLabel('一', p),
                      _weekdayLabel('三', p),
                      _weekdayLabel('五', p),
                      _weekdayLabel('日', p),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  physics: const BouncingScrollPhysics(),
                  child: RepaintBoundary(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) => _handleTap(details.localPosition),
                      child: CustomPaint(
                        size: Size(gridWidth, gridHeight),
                        painter: _StudyHeatmapPainter(
                          gridStart: gridStart,
                          today: today,
                          weeks: widget.weeks,
                          selectedDate: selected,
                          dailyActivity: widget.snapshot.dailyActivity,
                          maxDailyReviews: widget.snapshot.maxDailyReviews,
                          levelColors: colors,
                          todayRingColor: p.textPrimary.withValues(alpha: 0.65),
                          selectedRingColor: p.warm,
                          monthLabelColor: p.textFaint,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: selected == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                      decoration: ShapeDecoration(
                        color: p.insetFill,
                        shape: squircleShape(
                          radius: 13,
                          color: selectedActivity == null
                              ? p.outline
                              : p.primaryBorder,
                          width: 1 / MediaQuery.devicePixelRatioOf(context),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: selectedActivity == null
                                  ? p.textFaint
                                  : p.primaryGlow,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _formatPopoverText(selected, selectedActivity),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: p.textPrimary,
                                fontFeatures: MomoTypography.tabular,
                              ),
                            ),
                          ),
                          FluidPressable(
                            pressedScale: 0.88,
                            minHitSize: 32,
                            onTap: () => setState(() => _selectedDate = null),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                LucideIcons.x,
                                size: 14,
                                color: p.textFaint,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _weekdayLabel(String text, MomoPalette p) {
    return Text(
      text,
      style: TextStyle(fontSize: 10, height: 1.1, color: p.textFaint),
    );
  }

  String _formatPopoverText(DateTime date, ProfileDayActivity? activity) {
    final dateText = '${date.month}月${date.day}日';
    if (activity == null || activity.reviewCount == 0) {
      return '$dateText · 当日暂无复习记录';
    }
    return '$dateText · 复习 ${activity.reviewCount} 次 · 用时 ${activity.minutes} 分钟';
  }
}

class _StudyHeatmapPainter extends CustomPainter {
  const _StudyHeatmapPainter({
    required this.gridStart,
    required this.today,
    required this.weeks,
    required this.selectedDate,
    required this.dailyActivity,
    required this.maxDailyReviews,
    required this.levelColors,
    required this.todayRingColor,
    required this.selectedRingColor,
    required this.monthLabelColor,
  });

  final DateTime gridStart;
  final DateTime today;
  final int weeks;
  final DateTime? selectedDate;
  final Map<String, ProfileDayActivity> dailyActivity;
  final int maxDailyReviews;
  final List<Color> levelColors;
  final Color todayRingColor;
  final Color selectedRingColor;
  final Color monthLabelColor;

  static const double _cellSize = 12.5;
  static const double _cellGap = 3.5;
  static const double _step = _cellSize + _cellGap;
  static const double _radius = 3.2;
  static const double _headerHeight = 18.0;

  int _levelFor(int count) {
    if (count <= 0) return 0;
    final ceiling = math.max(20, maxDailyReviews);
    final ratio = count / ceiling;
    if (ratio <= 0.25) return 1;
    if (ratio <= 0.50) return 2;
    if (ratio <= 0.75) return 3;
    return 4;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cellPaint = Paint()..style = PaintingStyle.fill;
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    int? lastMonthLabeled;
    for (var col = 0; col < weeks; col++) {
      final weekStart = gridStart.add(Duration(days: col * 7));
      final x = col * _step;

      // Paint month label when a new month starts in this column.
      final monthToShow = weekStart.month;
      if (lastMonthLabeled != monthToShow &&
          (col == 0 || weekStart.day <= 7)) {
        lastMonthLabeled = monthToShow;
        final tp = TextPainter(
          text: TextSpan(
            text: '$monthToShow月',
            style: TextStyle(
              fontSize: 10,
              height: 1.0,
              color: monthLabelColor,
              fontFeatures: MomoTypography.tabular,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x, 2));
      }

      for (var row = 0; row < 7; row++) {
        final date = weekStart.add(Duration(days: row));
        if (date.isAfter(today)) continue;

        final y = _headerHeight + row * _step;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, _cellSize, _cellSize),
          const Radius.circular(_radius),
        );
        final key = ProfileStatsSnapshot.localDayKey(date);
        final count = dailyActivity[key]?.reviewCount ?? 0;
        cellPaint.color = levelColors[_levelFor(count)];
        canvas.drawRRect(rect, cellPaint);

        final isSelected = selectedDate != null && date == selectedDate;
        final isToday = date == today;
        if (isSelected) {
          ringPaint.color = selectedRingColor;
          ringPaint.strokeWidth = 1.7;
          canvas.drawRRect(rect.deflate(0.4), ringPaint);
        } else if (isToday) {
          ringPaint.color = todayRingColor;
          ringPaint.strokeWidth = 1.1;
          canvas.drawRRect(rect.deflate(0.3), ringPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StudyHeatmapPainter oldDelegate) {
    return oldDelegate.dailyActivity != dailyActivity ||
        oldDelegate.selectedDate != selectedDate ||
        oldDelegate.today != today ||
        oldDelegate.maxDailyReviews != maxDailyReviews ||
        oldDelegate.levelColors.first != levelColors.first ||
        oldDelegate.levelColors.last != levelColors.last;
  }
}
