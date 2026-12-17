import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/render/render_quality.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/fluid_segmented_control.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/repositories/stats_repository.dart';

class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage>
    with AutomaticKeepAliveClientMixin<StatsPage> {
  int _segment = 0;

  static const _segments = ['遗忘曲线', '学习情况', '记忆持久度'];
  static const _dayLabels = [
    '今天',
    '明天',
    '后天',
    '3天',
    '4天',
    '5天',
    '6天',
    '7天',
    '8天',
    '9天',
    '10天',
    '11天',
  ];

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final settings = ref.watch(appSettingsProvider);
    final config = ref.watch(fluidMotionConfigProvider);
    final snapshot =
        ref.watch(statsSnapshotProvider).asData?.value ?? StatsSnapshot.empty;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final topInset = MediaQuery.paddingOf(context).top;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(20, topInset + 10, 20, bottomInset + 108),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _StatsHeader(),
          const SizedBox(height: 14),
          FluidSegmentedControl(
            labels: _segments,
            index: _segment,
            height: 44,
            outerRadius: 16,
            inset: 4,
            useGlassContainer: true,
            onChanged: (index) => setState(() => _segment = index),
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: config.quickTransitionDuration,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.02),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: switch (_segment) {
              0 => _LineChartCard(
                key: const ValueKey('curve'),
                dayLabels: _dayLabels,
                userCurve: snapshot.retentionCurve,
              ),
              1 => _BarChartCard(
                key: const ValueKey('bar'),
                values: snapshot.barValues,
              ),
              _ => _PersistenceCard(
                key: const ValueKey('persist'),
                snapshot: snapshot,
                desiredRetention: settings.desiredRetention,
              ),
            },
          ),
          const SizedBox(height: 14),
          _TrueRetentionCheckupCard(
            snapshot: snapshot,
            desiredRetention: settings.desiredRetention,
          ),
          const SizedBox(height: 18),
          _TodayOverview(snapshot: snapshot),
        ],
      ),
    );
  }
}

class _StatsHeader extends StatelessWidget {
  const _StatsHeader();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '统计',
              style: TextStyle(
                fontSize: 30,
                height: 1.1,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '每一次复习，都算数',
              style: TextStyle(fontSize: 12, color: p.textSecondary),
            ),
          ],
        ),
      ],
    );
  }
}

class _LineChartCard extends StatefulWidget {
  const _LineChartCard({
    super.key,
    required this.dayLabels,
    required this.userCurve,
  });

  final List<String> dayLabels;
  final List<double> userCurve;

  static const _ebbinghaus = [
    100.0,
    34.0,
    29.0,
    28.0,
    27.6,
    27.0,
    26.4,
    25.9,
    25.6,
    25.4,
    25.2,
    25.0,
  ];

  @override
  State<_LineChartCard> createState() => _LineChartCardState();
}

class _LineChartCardState extends State<_LineChartCard> {
  int? _touchedIndex;

  static const _visibleXIndices = {0, 2, 5, 8, 11};

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final plottedCurve = widget.userCurve.length == 12
        ? widget.userCurve
              .map((value) => (value * 100).clamp(0.0, 100.0))
              .toList(growable: false)
        : List<double>.filled(12, 0);

    final activeIdx = _touchedIndex;

    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(14, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Row(
              children: [
                Text(
                  '遗忘曲线',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    letterSpacing: -0.15,
                  ),
                ),
                const Spacer(),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: activeIdx != null
                      ? MomoPill(
                          key: ValueKey('line-tip-$activeIdx'),
                          label:
                              '${widget.dayLabels[activeIdx]} · '
                              '你 ${plottedCurve[activeIdx].toStringAsFixed(0)}% / '
                              '艾 ${_LineChartCard._ebbinghaus[activeIdx].toStringAsFixed(0)}%',
                          color: p.primaryGlow,
                          background: p.primarySoft,
                          borderColor: p.primaryBorder,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          tabular: true,
                        )
                      : MomoPill(
                          key: const ValueKey('line-default'),
                          label: 'FSRS-7 · 12 天',
                          color: p.textSecondary,
                          background: p.insetFill,
                          tabular: true,
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: SizedBox(
              height: 268,
              child: RepaintBoundary(
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: 11,
                    minY: 0,
                    maxY: 100,
                    clipData: const FlClipData.none(),
                    borderData: FlBorderData(show: false),
                    gridData: FlGridData(
                      show: true,
                      horizontalInterval: 20,
                      verticalInterval: 2,
                      getDrawingHorizontalLine: (value) => FlLine(
                        color: p.isLight
                            ? const Color(0xFF0F172A).withValues(alpha: 0.065)
                            : p.outline.withValues(alpha: 0.55),
                        strokeWidth: 0.6,
                      ),
                      getDrawingVerticalLine: (value) => FlLine(
                        color: p.isLight
                            ? const Color(0xFF0F172A).withValues(alpha: 0.04)
                            : p.outline.withValues(alpha: 0.30),
                        strokeWidth: 0.5,
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 38,
                          interval: 20,
                          getTitlesWidget: (value, meta) {
                            if (value == 0) {
                              return const SizedBox.shrink();
                            }
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              child: Text(
                                '${value.toInt()}%',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.textSecondary,
                                  fontFeatures: MomoTypography.tabular,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          interval: 1,
                          getTitlesWidget: (value, meta) {
                            final index = value.toInt().clamp(0, 11);
                            if (!_visibleXIndices.contains(index)) {
                              return const SizedBox.shrink();
                            }
                            return SideTitleWidget(
                              meta: meta,
                              space: 7,
                              child: Text(
                                widget.dayLabels[index],
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  height: 1.1,
                                  fontWeight: index == 0
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: index == 0
                                      ? p.primaryGlow
                                      : p.textSecondary,
                                  fontFeatures: MomoTypography.tabular,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      enabled: true,
                      touchCallback: (event, response) {
                        if (!event.isInterestedForInteractions ||
                            response == null ||
                            response.lineBarSpots == null ||
                            response.lineBarSpots!.isEmpty) {
                          if (_touchedIndex != null) {
                            setState(() => _touchedIndex = null);
                          }
                          return;
                        }
                        final next = response.lineBarSpots!.first.x
                            .round()
                            .clamp(0, 11);
                        if (next != _touchedIndex) {
                          setState(() => _touchedIndex = next);
                        }
                      },
                      touchTooltipData: LineTouchTooltipData(
                        tooltipBorderRadius: BorderRadius.circular(12),
                        tooltipBorder: BorderSide(
                          color: p.outlineStrong,
                          width: 0.6,
                        ),
                        getTooltipColor: (spot) =>
                            p.sheet.withValues(alpha: 0.94),
                        getTooltipItems: (spots) {
                          return spots.map((spot) {
                            final isUser = spot.barIndex == 1;
                            return LineTooltipItem(
                              isUser ? '你的曲线\n' : '艾宾浩斯\n',
                              TextStyle(
                                fontSize: 10.5,
                                color: isUser ? p.warm : p.primaryGlow,
                              ),
                              children: [
                                TextSpan(
                                  text: '${spot.y.toStringAsFixed(1)}%',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                    fontFeatures: MomoTypography.tabular,
                                  ),
                                ),
                              ],
                            );
                          }).toList();
                        },
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (
                            var i = 0;
                            i < _LineChartCard._ebbinghaus.length;
                            i++
                          )
                            FlSpot(
                              i.toDouble(),
                              _LineChartCard._ebbinghaus[i],
                            ),
                        ],
                        isCurved: true,
                        curveSmoothness: 0.26,
                        color: p.primaryGlow,
                        barWidth: 2.2,
                        isStrokeCapRound: true,
                        dotData: FlDotData(
                          show: true,
                          getDotPainter: (spot, percent, barData, index) {
                            return FlDotCirclePainter(
                              radius: 2.3,
                              color: p.primaryGlow,
                              strokeWidth: 0,
                            );
                          },
                        ),
                      ),
                      LineChartBarData(
                        spots: [
                          for (var i = 0; i < plottedCurve.length; i++)
                            FlSpot(i.toDouble(), plottedCurve[i]),
                        ],
                        isCurved: false,
                        color: p.warm,
                        barWidth: 2.0,
                        isStrokeCapRound: true,
                        dotData: FlDotData(
                          show: true,
                          getDotPainter: (spot, percent, barData, index) {
                            return FlDotCirclePainter(
                              radius: 2.2,
                              color: p.warm,
                              strokeWidth: 0,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Column(
              children: [
                _LegendRow(color: p.warm, label: '你的 FSRS-7 双稳定性遗忘曲线'),
                const SizedBox(height: 6),
                _LegendRow(
                  color: p.primaryGlow,
                  label: '艾宾浩斯遗忘曲线 · Ebbinghaus Curve',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
            decoration: ShapeDecoration(
              color: p.isLight
                  ? Colors.white.withValues(alpha: 0.36)
                  : Colors.white.withValues(alpha: 0.05),
              shape: squircleShape(
                radius: MomoRadius.concentric(MomoRadius.card, 12),
                color: p.isLight
                    ? Colors.white.withValues(alpha: 0.65)
                    : p.outline.withValues(alpha: 0.65),
                width: 0.5,
              ),
            ),
            child: Text(
              '基于 FSRS-7 双稳定性（S_long + S_short）与本地词卡状态实时演算。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Container(
          width: 18,
          height: 2.2,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: p.textSecondary),
        ),
      ],
    );
  }
}

class _BarChartCard extends StatefulWidget {
  const _BarChartCard({super.key, required this.values});

  final List<double> values;

  static const _labels = [
    '前天',
    '昨天',
    '今天',
    '明天',
    '后天',
    '3天',
    '4天',
    '5天',
    '6天',
    '7天',
    '8天',
  ];

  @override
  State<_BarChartCard> createState() => _BarChartCardState();
}

class _BarChartCardState extends State<_BarChartCard> {
  int? _touchedGroup;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final maxValue = widget.values.isEmpty
        ? 0.0
        : widget.values.reduce(math.max);
    final chartMaxY = math.max(30.0, (maxValue / 10).ceil() * 10.0);
    final activeIdx = _touchedGroup;

    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(14, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Row(
              children: [
                Text(
                  '学习情况',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    letterSpacing: -0.15,
                  ),
                ),
                const Spacer(),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child:
                      activeIdx != null &&
                          activeIdx >= 0 &&
                          activeIdx < widget.values.length
                      ? MomoPill(
                          key: ValueKey('bar-tip-$activeIdx'),
                          label:
                              '${_BarChartCard._labels[activeIdx]} · '
                              '${widget.values[activeIdx].toInt()} 个复习',
                          color: p.primaryGlow,
                          background: p.primarySoft,
                          borderColor: p.primaryBorder,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          tabular: true,
                        )
                      : MomoPill(
                          key: const ValueKey('bar-default'),
                          label: '复习 + 到期预测',
                          color: p.textSecondary,
                          background: p.insetFill,
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 268,
            child: RepaintBoundary(
              child: BarChart(
                BarChartData(
                  maxY: chartMaxY,
                  minY: 0,
                  alignment: BarChartAlignment.spaceAround,
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    show: true,
                    horizontalInterval: chartMaxY / 3,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (value) => FlLine(
                      color: p.isLight
                          ? const Color(0xFF0F172A).withValues(alpha: 0.065)
                          : p.outline.withValues(alpha: 0.55),
                      strokeWidth: 0.6,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 32,
                        interval: chartMaxY / 3,
                        getTitlesWidget: (value, meta) {
                          return SideTitleWidget(
                            meta: meta,
                            space: 4,
                            child: Text(
                              '${value.toInt()}',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: p.textSecondary,
                                fontFeatures: MomoTypography.tabular,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 30,
                        interval: 1,
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt().clamp(
                            0,
                            _BarChartCard._labels.length - 1,
                          );
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Container(
                              padding: index == 2
                                  ? const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2.5,
                                    )
                                  : EdgeInsets.zero,
                              decoration: index == 2
                                  ? BoxDecoration(
                                      color: p.primarySoft,
                                      borderRadius: BorderRadius.circular(6),
                                    )
                                  : null,
                              child: Text(
                                _BarChartCard._labels[index],
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  height: 1.1,
                                  fontWeight: index == 2
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: index == 2
                                      ? p.primaryGlow
                                      : p.textSecondary,
                                  fontFeatures: MomoTypography.tabular,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchCallback: (event, response) {
                      if (!event.isInterestedForInteractions ||
                          response == null ||
                          response.spot == null) {
                        if (_touchedGroup != null) {
                          setState(() => _touchedGroup = null);
                        }
                        return;
                      }
                      final idx = response.spot!.touchedBarGroupIndex;
                      if (idx != _touchedGroup) {
                        setState(() => _touchedGroup = idx);
                      }
                    },
                    touchTooltipData: BarTouchTooltipData(
                      tooltipBorderRadius: BorderRadius.circular(12),
                      tooltipBorder: BorderSide(
                        color: p.outlineStrong,
                        width: 0.6,
                      ),
                      getTooltipColor: (group) =>
                          p.sheet.withValues(alpha: 0.94),
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        return BarTooltipItem(
                          '${_BarChartCard._labels[group.x]}\n',
                          TextStyle(fontSize: 10.5, color: p.textSecondary),
                          children: [
                            TextSpan(
                              text: '${rod.toY.toInt()} 个复习',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                                fontFeatures: MomoTypography.tabular,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < widget.values.length; i++)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: widget.values[i],
                            width: 13,
                            color: i == 2
                                ? p.primaryGlow
                                : i < 2
                                ? p.primary.withValues(alpha: 0.66)
                                : p.primary.withValues(alpha: 0.28),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(5),
                              bottom: Radius.circular(2),
                            ),
                            backDrawRodData: BackgroundBarChartRodData(
                              show: true,
                              toY: chartMaxY,
                              color: i == 2
                                  ? p.primarySoft
                                  : p.trackBg.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              '柱状图结合历史 revlog 与 FSRS-7 到期预测。',
              style: TextStyle(
                fontSize: 11.5,
                color: p.textSecondary,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PersistenceCard extends StatelessWidget {
  const _PersistenceCard({
    super.key,
    required this.snapshot,
    required this.desiredRetention,
  });

  final StatsSnapshot snapshot;
  final double desiredRetention;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final retention = snapshot.memoryRetention.clamp(0.0, 1.0);
    final retentionPercent = (retention * 100).round();
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '记忆持久度',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  letterSpacing: -0.15,
                ),
              ),
              const Spacer(),
              MomoPill(
                label: 'FSRS-7 · ${(desiredRetention * 100).round()}%',
                color: p.primaryGlow,
                background: p.primarySoft,
                borderColor: p.primaryBorder,
                fontWeight: FontWeight.w600,
                tabular: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: SizedBox(
              width: 190,
              height: 190,
              child: RepaintBoundary(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(190, 190),
                      painter: _GaugePainter(
                        progress: retention,
                        trackColor: p.trackBg,
                        startColor: p.primary,
                        endColor: p.primaryGlow,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$retentionPercent%',
                          style: MomoTypography.number(
                            38,
                            color: p.primaryGlow,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '预计记忆留存',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _MemoryBar(
            label: '稳定记忆',
            percent: snapshot.stablePercent / 100,
            value: '${snapshot.stablePercent.round()}%',
            color: p.primaryGlow,
          ),
          const SizedBox(height: 13),
          _MemoryBar(
            label: '仍需巩固',
            percent: snapshot.reviewPercent / 100,
            value: '${snapshot.reviewPercent.round()}%',
            color: p.hard,
          ),
          const SizedBox(height: 13),
          _MemoryBar(
            label: '容易遗忘',
            percent: snapshot.fragilePercent / 100,
            value: '${snapshot.fragilePercent.round()}%',
            color: p.again,
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
            decoration: ShapeDecoration(
              color: p.isLight
                  ? Colors.white.withValues(alpha: 0.36)
                  : Colors.white.withValues(alpha: 0.05),
              shape: squircleShape(
                radius: MomoRadius.concentric(MomoRadius.card, 12),
                color: p.isLight
                    ? Colors.white.withValues(alpha: 0.65)
                    : p.outline.withValues(alpha: 0.65),
                width: 0.5,
              ),
            ),
            child: Text(
              snapshot.averageSLong > 0
                  ? '平均长期稳定 S_long ${snapshot.averageSLong.toStringAsFixed(1)} 天 · '
                        '短期 S_short ${snapshot.averageSShort.toStringAsFixed(1)} 天 · '
                        '平均难度 D ${snapshot.averageDifficulty.toStringAsFixed(2)}。'
                  : '记忆持久度基于 FSRS-7 双稳定性参数与历史复习日志计算，目标保留率可在「我的」中调整。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: p.textSecondary,
                fontFeatures: MomoTypography.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemoryBar extends StatelessWidget {
  const _MemoryBar({
    required this.label,
    required this.percent,
    required this.value,
    required this.color,
  });

  final String label;
  final double percent;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12, color: p.textSecondary),
            ),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
                fontFeatures: MomoTypography.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 5.5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: p.trackBg),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: percent.clamp(0.0, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({
    required this.progress,
    required this.trackColor,
    required this.startColor,
    required this.endColor,
  });

  final double progress;
  final Color trackColor;
  final Color startColor;
  final Color endColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 12;
    const startAngle = math.pi * 0.75;
    const sweepAngle = math.pi * 1.5;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final background = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, sweepAngle, false, background);

    final gradient = SweepGradient(
      startAngle: startAngle,
      endAngle: startAngle + sweepAngle,
      colors: [startColor, endColor],
      transform: const GradientRotation(startAngle),
    ).createShader(rect);
    final foreground = Paint()
      ..shader = gradient
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, sweepAngle * progress, false, foreground);
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.startColor != startColor ||
        oldDelegate.endColor != endColor;
  }
}

class _TodayOverview extends StatelessWidget {
  const _TodayOverview({required this.snapshot});

  final StatsSnapshot snapshot;

  List<_StatItem> _items(MomoPalette p) => [
    _StatItem(
      label: '今日熟知',
      value: '${snapshot.todayFamiliar}',
      icon: LucideIcons.brain,
      color: p.primaryGlow,
    ),
    _StatItem(
      label: '今日认识',
      value: '${snapshot.todayKnown}',
      icon: LucideIcons.circleCheck,
      color: p.good,
    ),
    _StatItem(
      label: '今日模糊',
      value: '${snapshot.todayVague}',
      icon: LucideIcons.circleHelp,
      color: p.hard,
    ),
    _StatItem(
      label: '今日忘记',
      value: '${snapshot.todayForgot}',
      icon: LucideIcons.circleX,
      color: p.again,
    ),
    _StatItem(
      label: '今日待学',
      value: '${snapshot.todayDue}',
      icon: LucideIcons.bookOpen,
      color: p.textPrimary,
    ),
    _StatItem(
      label: '学习时长',
      value: '${snapshot.todayMinutes}m',
      icon: LucideIcons.clock3,
      color: p.primaryGlow,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = _items(p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '今日概览',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
                letterSpacing: -0.15,
              ),
            ),
            const Spacer(),
            Text(
              snapshot.todayConsolidations > 0
                  ? '已巩固 ${snapshot.todayConsolidations} 次 · 复习页自动计时'
                  : '复习页自动计时',
              style: TextStyle(
                fontSize: 11.5,
                color: p.textFaint,
                fontFeatures: MomoTypography.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.08,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            return SquircleCard(
              padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(item.icon, size: 16, color: item.color),
                  const SizedBox(height: 7),
                  Text(
                    item.value,
                    maxLines: 1,
                    softWrap: false,
                    style: MomoTypography.number(20, color: item.color),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _TrueRetentionCheckupCard extends StatelessWidget {
  const _TrueRetentionCheckupCard({
    required this.snapshot,
    required this.desiredRetention,
  });

  final StatsSnapshot snapshot;
  final double desiredRetention;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final actual = snapshot.trueRetention;
    final total = snapshot.crossDayTotal;
    final passed = snapshot.crossDayPassed;
    final targetPct = (desiredRetention * 100).round();
    final hasEnoughSamples = actual != null && total >= 10;

    final String statusLabel;
    final Color statusColor;
    final String advice;

    if (actual == null || !hasEnoughSamples) {
      statusLabel = total == 0 ? '待积累' : '积累中 $total/10';
      statusColor = p.textSecondary;
      advice = total == 0
          ? '完成跨天复习后，这里将对比真实回忆率与目标保留率，并给出 FSRS-7 调参建议。'
          : '已统计 $total 次跨天复习（成功 $passed 次），满 10 次后将生成精准调参建议。';
    } else {
      final diff = actual - desiredRetention;
      final diffPct = (diff.abs() * 100).toStringAsFixed(1);
      if (diff > 0.04) {
        statusLabel = '保留率偏高';
        statusColor = p.primaryGlow;
        advice =
            '实际跨天保留率高于目标 $diffPct%，记忆非常稳固；可在「我的」适度调低目标保留率以减轻每日复习压力。';
      } else if (diff < -0.04) {
        statusLabel = '保留率偏低';
        statusColor = p.again;
        advice =
            '实际跨天保留率低于目标 $diffPct%，建议在「我的」保持「强化 3 轮」阶梯巩固，或适当提高目标保留率。';
      } else {
        statusLabel = '节奏健康';
        statusColor = p.good;
        advice =
            '实际保留率与目标高度吻合（偏差 $diffPct%），当前 FSRS-7 调度强度非常均衡。';
      }
    }

    final actualDisplay = actual == null
        ? '--'
        : '${(actual * 100).toStringAsFixed(1)}%';
    final actualRatio = (actual ?? 0.0).clamp(0.0, 1.0);
    final targetRatio = desiredRetention.clamp(0.0, 1.0);

    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.heartPulse, size: 16, color: p.primaryGlow),
              const SizedBox(width: 7),
              Text(
                '真实保留率体检',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  letterSpacing: -0.15,
                ),
              ),
              const Spacer(),
              MomoPill(
                label: statusLabel,
                color: statusColor,
                background: statusColor.withValues(alpha: p.isLight ? 0.12 : 0.16),
                borderColor: statusColor.withValues(alpha: p.isLight ? 0.28 : 0.34),
                fontSize: 11,
                fontWeight: FontWeight.w600,
                tabular: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '实际跨天保留率',
                      style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          actualDisplay,
                          style: MomoTypography.number(
                            26,
                            color: actual == null ? p.textSecondary : statusColor,
                          ),
                        ),
                        if (total > 0) ...[
                          const SizedBox(width: 6),
                          Text(
                            '$passed/$total',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textFaint,
                              fontFeatures: MomoTypography.tabular,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Container(width: 0.6, height: 38, color: p.outline),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '目标保留率',
                      style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$targetPct%',
                      style: MomoTypography.number(26, color: p.primaryGlow),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final markerX = (width * targetRatio).clamp(4.0, width - 4.0);
              return SizedBox(
                height: 12,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 6,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(color: p.trackBg),
                            FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: actualRatio,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: actual == null
                                      ? p.trackBg
                                      : statusColor,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: markerX - 1.2,
                      child: Container(
                        width: 2.4,
                        height: 12,
                        decoration: BoxDecoration(
                          color: p.primaryGlow,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: ShapeDecoration(
              color: p.isLight
                  ? Colors.white.withValues(alpha: 0.36)
                  : Colors.white.withValues(alpha: 0.05),
              shape: squircleShape(
                radius: MomoRadius.concentric(MomoRadius.card, 12),
                color: p.isLight
                    ? Colors.white.withValues(alpha: 0.65)
                    : p.outline.withValues(alpha: 0.65),
                width: 0.5,
              ),
            ),
            child: Text(
              advice,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: p.textSecondary,
                fontFeatures: MomoTypography.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatItem {
  const _StatItem({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
}
