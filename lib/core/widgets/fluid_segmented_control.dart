import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/app_providers.dart';
import '../render/render_quality.dart';
import '../theme/momo_colors.dart';
import '../theme/momo_shapes.dart';
import 'adaptive_glass_surface.dart';

/// Rounded Squircle segmented control with 1:1 horizontal thumb dragging,
/// momentum projection, and velocity handoff into an interruptible spring.
class FluidSegmentedControl extends ConsumerStatefulWidget {
  const FluidSegmentedControl({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.height = 44,
    this.outerRadius = 16,
    this.inset = 4,
    this.useGlassContainer = false,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final double height;
  final double outerRadius;
  final double inset;
  final bool useGlassContainer;

  @override
  ConsumerState<FluidSegmentedControl> createState() =>
      _FluidSegmentedControlState();
}

class _FluidSegmentedControlState extends ConsumerState<FluidSegmentedControl>
    with SingleTickerProviderStateMixin {
  late final AnimationController _thumbController;
  final ValueNotifier<GlassTouchState> _touchState =
      ValueNotifier<GlassTouchState>(GlassTouchState.idle);

  bool _dragging = false;
  double _segmentWidth = 1.0;

  @override
  void initState() {
    super.initState();
    _thumbController = AnimationController.unbounded(
      vsync: this,
      value: widget.index.toDouble(),
    );
  }

  @override
  void didUpdateWidget(covariant FluidSegmentedControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && !_dragging) {
      _animateThumbTo(widget.index.toDouble());
    }
  }

  @override
  void dispose() {
    _thumbController.dispose();
    _touchState.dispose();
    super.dispose();
  }

  void _animateThumbTo(
    double target, {
    double? initialVelocityInUnits,
    bool momentum = false,
  }) {
    final config = ref.read(fluidMotionConfigProvider);
    final spring = momentum ? config.momentumSpring : config.uiSpring;
    final velocity = initialVelocityInUnits ?? _thumbController.velocity;
    _thumbController.animateWith(
      SpringSimulation(spring, _thumbController.value, target, velocity),
    );
  }

  void _hapticSelect() {
    if (ref.read(appSettingsProvider.select((s) => s.haptics))) {
      HapticFeedback.selectionClick();
    }
  }

  void _selectIndex(int target, {double? velocityUnits, bool momentum = false}) {
    final clamped = target.clamp(0, widget.labels.length - 1);
    _animateThumbTo(
      clamped.toDouble(),
      initialVelocityInUnits: velocityUnits,
      momentum: momentum,
    );
    if (clamped != widget.index) {
      _hapticSelect();
      widget.onChanged(clamped);
    }
  }

  void _handleDragStart(DragStartDetails details) {
    _dragging = true;
    _thumbController.stop();
    final config = ref.read(fluidMotionConfigProvider);
    if (config.enableTouchSpecular) {
      _touchState.value = const GlassTouchState(
        position: Offset(0.5, 0.5),
        intensity: 1.0,
      );
    }
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragging || _segmentWidth <= 0) return;
    final maxIdx = (widget.labels.length - 1).toDouble();
    final raw = _thumbController.value + details.delta.dx / _segmentWidth;
    double mapped = raw;
    if (raw < 0) {
      mapped = rubberBand(raw, 1.0, constant: 0.22);
    } else if (raw > maxIdx) {
      mapped = maxIdx + rubberBand(raw - maxIdx, 1.0, constant: 0.22);
    }
    _thumbController.value = mapped;
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    _touchState.value = GlassTouchState.idle;
    final velocityPx = details.velocity.pixelsPerSecond.dx;
    final projectedPx =
        _thumbController.value * _segmentWidth +
        projectMomentum(velocityPx, deceleration: 0.992);
    final targetIndex = (projectedPx / _segmentWidth)
        .round()
        .clamp(0, widget.labels.length - 1);
    final velocityUnits = velocityPx / math.max(1.0, _segmentWidth);
    _selectIndex(targetIndex, velocityUnits: velocityUnits, momentum: true);
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _touchState.value = GlassTouchState.idle;
    _animateThumbTo(widget.index.toDouble());
  }

  Widget _buildThumb(
    MomoPalette p,
    RenderQuality quality,
    double innerRadius,
    double dpr,
  ) {
    return ValueListenableBuilder<GlassTouchState>(
      valueListenable: _touchState,
      builder: (context, touch, _) {
        final glow = quality == RenderQuality.quality ? touch.intensity : 0.0;

        if (p.isLight) {
          return switch (quality) {
            RenderQuality.quality => DecoratedBox(
              decoration: ShapeDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.72 + 0.16 * glow),
                    Colors.white.withValues(alpha: 0.42 + 0.12 * glow),
                  ],
                ),
                shape: squircleShape(
                  radius: innerRadius,
                  color: Colors.white.withValues(alpha: 0.96),
                  width: 1.2 / dpr,
                ),
                shadows: [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.10),
                    blurRadius: 10,
                    spreadRadius: -1,
                    offset: const Offset(0, 3),
                  ),
                  BoxShadow(
                    color: p.primary.withValues(alpha: 0.08 + 0.08 * glow),
                    blurRadius: 12,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
            ),
            RenderQuality.balanced => DecoratedBox(
              decoration: ShapeDecoration(
                color: Colors.white.withValues(alpha: 0.86),
                shape: squircleShape(
                  radius: innerRadius,
                  color: Colors.white.withValues(alpha: 0.92),
                  width: 1.0 / dpr,
                ),
                shadows: const [
                  BoxShadow(
                    color: Color(0x120F172A),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                  BoxShadow(
                    color: Color(0x080F172A),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
            RenderQuality.performance => DecoratedBox(
              decoration: ShapeDecoration(
                color: Colors.white,
                shape: squircleShape(
                  radius: innerRadius,
                  color: const Color(0x160F172A),
                  width: 0.8 / dpr,
                ),
                shadows: const [
                  BoxShadow(
                    color: Color(0x120F172A),
                    blurRadius: 6,
                    offset: Offset(0, 1.5),
                  ),
                ],
              ),
            ),
          };
        }

        // Dark mode thumb
        return switch (quality) {
          RenderQuality.quality => DecoratedBox(
            decoration: ShapeDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.primaryGlow.withValues(alpha: 0.28 + 0.10 * glow),
                  p.primary.withValues(alpha: 0.16 + 0.08 * glow),
                ],
              ),
              shape: squircleShape(
                radius: innerRadius,
                color: p.glassRim.withValues(alpha: 0.36 + 0.14 * glow),
                width: 1.15 / dpr,
              ),
              shadows: [
                BoxShadow(
                  color: p.primary.withValues(alpha: 0.18 + 0.12 * glow),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
          ),
          RenderQuality.balanced => DecoratedBox(
            decoration: ShapeDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.primaryGlow.withValues(alpha: 0.22),
                  p.primary.withValues(alpha: 0.15),
                ],
              ),
              shape: squircleShape(
                radius: innerRadius,
                color: p.primaryGlow.withValues(alpha: 0.30),
                width: 1 / dpr,
              ),
            ),
          ),
          RenderQuality.performance => DecoratedBox(
            decoration: ShapeDecoration(
              color: Color.alphaBlend(
                p.primary.withValues(alpha: 0.22),
                p.surfaceElevated,
              ),
              shape: squircleShape(
                radius: innerRadius,
                color: p.primaryBorder,
                width: 0.8 / dpr,
              ),
            ),
          ),
        };
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final quality = ref.watch(renderQualityProvider);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final count = widget.labels.length;
    final innerRadius = MomoRadius.concentric(widget.outerRadius, widget.inset);

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = constraints.maxWidth - widget.inset * 2;
        _segmentWidth = math.max(1.0, trackWidth / count);

        final trackBody = SizedBox(
          height: widget.height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: _handleDragStart,
            onHorizontalDragUpdate: _handleDragUpdate,
            onHorizontalDragEnd: _handleDragEnd,
            onHorizontalDragCancel: _handleDragCancel,
            child: Padding(
              padding: EdgeInsets.all(widget.inset),
              child: Stack(
                children: [
                  AnimatedBuilder(
                    animation: _thumbController,
                    builder: (context, child) {
                      final left = _thumbController.value * _segmentWidth;
                      return Positioned(
                        left: left,
                        top: 0,
                        bottom: 0,
                        width: _segmentWidth,
                        child: child!,
                      );
                    },
                    child: _buildThumb(p, quality, innerRadius, dpr),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (_) {
                              if (i != widget.index) {
                                _selectIndex(i);
                              }
                            },
                            child: Center(
                              child: AnimatedBuilder(
                                animation: _thumbController,
                                builder: (context, _) {
                                  final proximity =
                                      (1.0 - (_thumbController.value - i).abs())
                                          .clamp(0.0, 1.0);
                                  final color = Color.lerp(
                                    p.textSecondary,
                                    p.primaryGlow,
                                    proximity,
                                  )!;
                                  return Text(
                                    widget.labels[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.15,
                                      fontWeight: proximity > 0.5
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: color,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );

        if (widget.useGlassContainer) {
          return AdaptiveGlassSurface(
            variant: GlassVariant.chrome,
            radius: widget.outerRadius,
            shadow: p.isLight,
            touchState: _touchState,
            repaintListenable: _thumbController,
            child: trackBody,
          );
        }

        if (p.isLight) {
          final trackColor = switch (quality) {
            RenderQuality.quality => const Color(0x0D0F172A),
            RenderQuality.balanced => const Color(0x100F172A),
            RenderQuality.performance => const Color(0x120F172A),
          };
          final trackBorder = switch (quality) {
            RenderQuality.quality => Colors.white.withValues(alpha: 0.55),
            RenderQuality.balanced => Colors.white.withValues(alpha: 0.35),
            RenderQuality.performance => Colors.transparent,
          };
          return DecoratedBox(
            decoration: ShapeDecoration(
              color: trackColor,
              shape: squircleShape(
                radius: widget.outerRadius,
                color: trackBorder,
                width: 0.9 / dpr,
              ),
            ),
            child: trackBody,
          );
        }

        final darkTrackColor = switch (quality) {
          RenderQuality.quality => Colors.white.withValues(alpha: 0.055),
          RenderQuality.balanced => p.surface.withValues(alpha: 0.72),
          RenderQuality.performance => p.insetFill,
        };
        final darkTrackBorder = switch (quality) {
          RenderQuality.quality => p.glassRim.withValues(alpha: 0.14),
          RenderQuality.balanced => p.outline.withValues(alpha: 0.85),
          RenderQuality.performance => p.outline,
        };
        return DecoratedBox(
          decoration: ShapeDecoration(
            color: darkTrackColor,
            shape: squircleShape(
              radius: widget.outerRadius,
              color: darkTrackBorder,
              width: 0.9 / dpr,
            ),
          ),
          child: trackBody,
        );
      },
    );
  }
}
