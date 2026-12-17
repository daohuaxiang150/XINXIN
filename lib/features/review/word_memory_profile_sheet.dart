import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../core/widgets/hairline.dart';
import '../../core/widgets/pill_tag.dart';
import '../../data/models/word.dart';
import '../../data/repositories/review_repository.dart';

/// Opens the Liquid Glass sheet displaying the real-time FSRS-7 memory profile
/// for [word] and [profile].
Future<void> showWordMemoryProfileSheet({
  required BuildContext context,
  required Word word,
  required WordMemoryProfile profile,
}) {
  return showFluidGlassSheet<void>(
    context: context,
    builder: (_) => _WordMemoryProfileSheet(word: word, profile: profile),
  );
}

class _WordMemoryProfileSheet extends StatelessWidget {
  const _WordMemoryProfileSheet({required this.word, required this.profile});

  final Word word;
  final WordMemoryProfile profile;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final innerRadius = MomoRadius.concentric(MomoRadius.sheet, 18);

    final rPercent = (profile.retrievability * 100).clamp(0.0, 100.0);
    final rColor = profile.isNew
        ? p.textSecondary
        : (rPercent >= 90
              ? p.good
              : (rPercent >= 75 ? p.hard : p.again));

    final tileBg = p.isLight
        ? Colors.white.withValues(alpha: 0.56)
        : Colors.white.withValues(alpha: 0.055);
    final tileBorder = p.isLight
        ? const Color(0xFF0F172A).withValues(alpha: 0.08)
        : p.outline.withValues(alpha: 0.75);

    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.86;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(18, 10, 18, math.max(16, bottomPad + 6)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              word.spelling,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 22,
                                height: 1.15,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                                letterSpacing: -0.35,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          MomoPill(
                            label: 'FSRS-7',
                            color: p.primaryGlow,
                            background: p.primarySoft,
                            borderColor: p.primaryBorder,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        profile.isNew
                            ? '新词记忆档案 · 尚未建立记忆轨迹'
                            : _statusSubtitle(profile),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                          fontFeatures: MomoTypography.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: '关闭记忆档案',
                  child: FluidPressable(
                    pressedScale: 0.9,
                    haptic: FluidHaptic.selection,
                    minHitSize: 44,
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: p.insetFill,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: p.outline,
                          width: 0.8 / dpr,
                        ),
                      ),
                      child: Icon(
                        LucideIcons.x,
                        size: 16,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
              decoration: ShapeDecoration(
                color: tileBg,
                shape: squircleShape(
                  radius: innerRadius,
                  color: tileBorder,
                  width: 0.8 / dpr,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前回忆概率 R',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          profile.isNew
                              ? '--'
                              : '${rPercent.toStringAsFixed(1)}%',
                          style: MomoTypography.number(30, color: rColor),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 0.6,
                    height: 44,
                    color: p.outline,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '预计遗忘临界日',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          profile.criticalDate == null
                              ? '首次评分后生成'
                              : _formatDate(profile.criticalDate!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                            fontFeatures: MomoTypography.tabular,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '目标保留 ${(profile.desiredRetention * 100).round()}%',
                          style: TextStyle(
                            fontSize: 11,
                            color: p.textFaint,
                            fontFeatures: MomoTypography.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    icon: LucideIcons.shieldCheck,
                    label: '长期稳定性 S_long',
                    value: _formatStability(profile.sLong),
                    detail: profile.s90 == null
                        ? '待建立'
                        : 'S₉₀ ≈ ${_formatStability(profile.s90)}',
                    accent: p.primaryGlow,
                    tileBg: tileBg,
                    tileBorder: tileBorder,
                    radius: innerRadius,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricTile(
                    icon: LucideIcons.zap,
                    label: '短期稳定性 S_short',
                    value: _formatStability(profile.sShort),
                    detail: profile.consolidation.hasPendingRounds
                        ? '巩固 ${profile.consolidation.step}/${profile.consolidation.target} 关'
                        : '同日衰减轨迹',
                    accent: p.hard,
                    tileBg: tileBg,
                    tileBorder: tileBorder,
                    radius: innerRadius,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    icon: LucideIcons.gauge,
                    label: '固有难度 D (1–10)',
                    value: profile.difficulty == null
                        ? '--'
                        : profile.difficulty!.toStringAsFixed(2),
                    detail: _difficultyLabel(profile.difficulty),
                    accent: p.warm,
                    tileBg: tileBg,
                    tileBorder: tileBorder,
                    radius: innerRadius,
                    progress: profile.difficulty == null
                        ? null
                        : ((profile.difficulty! - 1.0) / 9.0).clamp(0.0, 1.0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricTile(
                    icon: LucideIcons.history,
                    label: '复习 / 遗忘次数',
                    value: '${profile.reps} / ${profile.lapses}',
                    detail: profile.lastReview == null
                        ? '首次出现'
                        : '上次 ${_formatRelative(profile.lastReview!)}',
                    accent: p.textPrimary,
                    tileBg: tileBg,
                    tileBorder: tileBorder,
                    radius: innerRadius,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
              decoration: ShapeDecoration(
                color: tileBg,
                shape: squircleShape(
                  radius: innerRadius,
                  color: tileBorder,
                  width: 0.8 / dpr,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '未来 ${profile.horizonDays} 天 FSRS-7 回忆预测',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: p.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        profile.isNew
                            ? '待首次评估'
                            : '${profile.horizonDays}天后 ${(profile.curvePoints.last * 100).round()}%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.primaryGlow,
                          fontFeatures: MomoTypography.tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (profile.curvePoints.length >= 2)
                    SizedBox(
                      height: 74,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _MiniCurvePainter(
                          points: profile.curvePoints,
                          targetRetention: profile.desiredRetention,
                          lineColor: p.primaryGlow,
                          targetColor: p.hard,
                          gridColor: p.outline,
                          labelColor: p.textFaint,
                        ),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: Text(
                          '完成首次打分后，立即绘制双稳定性遗忘轨迹',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textFaint,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Hairline(),
            const SizedBox(height: 8),
            Text(
              'FSRS-7 使用精确小数天与双稳定性（S_long + S_short）联合建模，同日多次巩固不会虚高长期记忆周期。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: p.textFaint,
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  String _statusSubtitle(WordMemoryProfile profile) {
    if (profile.consolidation.hasPendingRounds) {
      return '当日阶梯巩固中 · 已通过 ${profile.consolidation.step}/${profile.consolidation.target} 关';
    }
    return '双稳定性已激活 · 下次到期 ${_formatDate(profile.due)}';
  }

  static String _formatStability(double? days) {
    if (days == null) return '--';
    if (days < 1.0) {
      final hours = days * 24.0;
      if (hours < 1.0) {
        final mins = math.max(1, (days * 1440.0).round());
        return '$mins 分钟';
      }
      return '${hours.toStringAsFixed(1)} 小时';
    }
    if (days < 10.0) return '${days.toStringAsFixed(2)} 天';
    if (days < 100.0) return '${days.toStringAsFixed(1)} 天';
    return '${days.round()} 天';
  }

  static String _difficultyLabel(double? d) {
    if (d == null) return '尚未评估';
    if (d <= 3.5) return '偏易掌握';
    if (d <= 6.5) return '中等难度';
    if (d <= 8.2) return '较易遗忘';
    return '高频难词';
  }

  static String _formatDate(DateTime utc) {
    final local = utc.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(local.year, local.month, local.day);
    final diff = target.difference(today).inDays;
    final dateStr =
        '${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
    if (diff <= 0) return '今日 ($dateStr)';
    if (diff == 1) return '明日 ($dateStr)';
    return '$dateStr · $diff天后';
  }

  static String _formatRelative(DateTime utc) {
    final diff = DateTime.now().toUtc().difference(utc);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    return '${diff.inDays} 天前';
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.accent,
    required this.tileBg,
    required this.tileBorder,
    required this.radius,
    this.progress,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final Color accent;
  final Color tileBg;
  final Color tileBorder;
  final double radius;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: ShapeDecoration(
        color: tileBg,
        shape: squircleShape(
          radius: radius,
          color: tileBorder,
          width: 0.8 / dpr,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13.5, color: accent),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MomoTypography.number(18, color: accent),
          ),
          const SizedBox(height: 4),
          if (progress != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 3.5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: p.trackBg),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress,
                      child: ColoredBox(color: accent),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: p.textFaint,
              fontFeatures: MomoTypography.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniCurvePainter extends CustomPainter {
  const _MiniCurvePainter({
    required this.points,
    required this.targetRetention,
    required this.lineColor,
    required this.targetColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<double> points;
  final double targetRetention;
  final Color lineColor;
  final Color targetColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const leftPad = 30.0;
    const topPad = 5.0;
    const bottomPad = 6.0;
    final chartW = math.max(10.0, size.width - leftPad);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);

    double yFor(double r) => topPad + (1.0 - r.clamp(0.0, 1.0)) * chartH;

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 0.6;
    canvas.drawLine(
      Offset(leftPad, topPad + chartH),
      Offset(size.width, topPad + chartH),
      gridPaint,
    );

    final targetY = yFor(targetRetention);
    final targetPaint = Paint()
      ..color = targetColor.withValues(alpha: 0.72)
      ..strokeWidth = 1.0;
    const dashW = 4.0;
    const gapW = 3.5;
    for (double x = leftPad; x < size.width; x += dashW + gapW) {
      canvas.drawLine(
        Offset(x, targetY),
        Offset(math.min(x + dashW, size.width), targetY),
        targetPaint,
      );
    }

    void drawLabel(String text, double y, Color color) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 9.5,
            height: 1.0,
            color: color,
            fontFeatures: MomoTypography.tabular,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 3);
      tp.paint(canvas, Offset(0, (y - tp.height / 2).clamp(0.0, size.height - tp.height)));
    }

    drawLabel('${(targetRetention * 100).round()}%', targetY, targetColor);
    drawLabel('0%', topPad + chartH, labelColor);

    final path = Path();
    final fillPath = Path();
    final dx = chartW / (points.length - 1);
    for (var i = 0; i < points.length; i++) {
      final x = leftPad + i * dx;
      final y = yFor(points[i]);
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, topPad + chartH);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, topPad + chartH);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.24),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(leftPad, topPad, chartW, chartH));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _MiniCurvePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.targetRetention != targetRetention ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.targetColor != targetColor ||
        oldDelegate.labelColor != labelColor;
  }
}
