import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/app_providers.dart';
import '../render/render_quality.dart';
import 'adaptive_glass_surface.dart';

enum FluidHaptic { none, light, selection, medium }

/// Zero-latency pressable with interruptible physics spring, optional
/// finger-tracked specular notifier, and harmonized haptics on pointer-down.
class FluidPressable extends ConsumerStatefulWidget {
  const FluidPressable({
    super.key,
    this.child,
    this.builder,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.haptic = FluidHaptic.light,
    this.behavior = HitTestBehavior.opaque,
    this.minHitSize,
    this.touchNotifier,
    this.enableSoftMorph = true,
  }) : assert(child != null || builder != null);

  final Widget? child;
  final Widget Function(
    BuildContext context,
    ValueNotifier<GlassTouchState> touchState,
  )? builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final FluidHaptic haptic;
  final HitTestBehavior behavior;
  final double? minHitSize;
  final ValueNotifier<GlassTouchState>? touchNotifier;
  final bool enableSoftMorph;

  @override
  ConsumerState<FluidPressable> createState() => _FluidPressableState();
}

class _FluidPressableState extends ConsumerState<FluidPressable>
    with TickerProviderStateMixin {
  late final AnimationController _scaleController;
  late final AnimationController _glowController;
  late final ValueNotifier<GlassTouchState> _internalTouch;

  bool _pointerDown = false;
  int? _activePointer;
  Offset? _downGlobalPos;
  Offset _lastNormalizedPos = const Offset(0.5, 0.5);

  ValueNotifier<GlassTouchState> get _touch =>
      widget.touchNotifier ?? _internalTouch;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  @override
  void initState() {
    super.initState();
    _internalTouch = ValueNotifier<GlassTouchState>(GlassTouchState.idle);
    _scaleController = AnimationController.unbounded(
      vsync: this,
      value: 1.0,
    );
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 0.0,
    )..addListener(_syncTouchNotifier);
  }

  @override
  void dispose() {
    _glowController.removeListener(_syncTouchNotifier);
    _scaleController.dispose();
    _glowController.dispose();
    _internalTouch.dispose();
    super.dispose();
  }

  void _syncTouchNotifier() {
    _touch.value = GlassTouchState(
      position: _lastNormalizedPos,
      intensity: _glowController.value,
    );
  }

  Offset _normalizeLocal(Offset localPosition) {
    final renderBox = context.findRenderObject();
    if (renderBox is RenderBox && renderBox.hasSize) {
      final w = renderBox.size.width;
      final h = renderBox.size.height;
      if (w > 0 && h > 0) {
        return Offset(
          (localPosition.dx / w).clamp(0.0, 1.0),
          (localPosition.dy / h).clamp(0.0, 1.0),
        );
      }
    }
    return const Offset(0.5, 0.5);
  }

  void _animateScaleTo(double target, {required bool pressing}) {
    final config = ref.read(fluidMotionConfigProvider);
    final spring = pressing ? config.pressSpring : config.releaseSpring;
    final velocity = _scaleController.velocity;
    _scaleController.animateWith(
      SpringSimulation(spring, _scaleController.value, target, velocity),
    );
  }

  void _triggerHaptic() {
    if (widget.haptic == FluidHaptic.none) return;
    final hapticsEnabled = ref.read(
      appSettingsProvider.select((s) => s.haptics),
    );
    if (!hapticsEnabled) return;
    switch (widget.haptic) {
      case FluidHaptic.none:
        break;
      case FluidHaptic.light:
        HapticFeedback.lightImpact();
      case FluidHaptic.selection:
        HapticFeedback.selectionClick();
      case FluidHaptic.medium:
        HapticFeedback.mediumImpact();
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_enabled) return;
    _activePointer = event.pointer;
    _downGlobalPos = event.position;
    _pointerDown = true;
    _lastNormalizedPos = _normalizeLocal(event.localPosition);

    // 0ms immediate physical response on pointer-down.
    _animateScaleTo(widget.pressedScale, pressing: true);

    final config = ref.read(fluidMotionConfigProvider);
    if (config.enableTouchSpecular) {
      _syncTouchNotifier();
      _glowController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
      );
    }
    _triggerHaptic();
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_pointerDown || event.pointer != _activePointer) return;
    final config = ref.read(fluidMotionConfigProvider);
    if (config.enableTouchSpecular) {
      _lastNormalizedPos = _normalizeLocal(event.localPosition);
      _syncTouchNotifier();
    }

    final start = _downGlobalPos;
    if (start != null && (event.position - start).distance > 16.0) {
      _cancelPress();
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (!_pointerDown || event.pointer != _activePointer) return;
    _releasePress();
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (!_pointerDown || event.pointer != _activePointer) return;
    _cancelPress();
  }

  void _releasePress() {
    _pointerDown = false;
    _activePointer = null;
    _downGlobalPos = null;
    _animateScaleTo(1.0, pressing: false);
    if (_glowController.value > 0) {
      _glowController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _cancelPress() {
    if (!_pointerDown) return;
    _releasePress();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(fluidMotionConfigProvider);
    final inner = widget.builder != null
        ? widget.builder!(context, _touch)
        : widget.child!;

    Widget content = AnimatedBuilder(
      animation: _scaleController,
      child: inner,
      builder: (context, child) {
        final s = _scaleController.value.clamp(0.84, 1.06);
        final pressProgress = widget.pressedScale < 1.0
            ? ((1.0 - s) / (1.0 - widget.pressedScale)).clamp(0.0, 1.0)
            : 0.0;
        final softMorph =
            widget.enableSoftMorph && config.enableTouchSpecular;
        final sx = softMorph ? s * (1.0 + 0.010 * pressProgress) : s;
        final sy = softMorph ? s * (1.0 - 0.008 * pressProgress) : s;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(sx, sy, 1.0),
          child: child,
        );
      },
    );

    if (widget.minHitSize != null) {
      content = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: widget.minHitSize!,
          minHeight: widget.minHitSize!,
        ),
        child: Center(widthFactor: 1.0, heightFactor: 1.0, child: content),
      );
    }

    return Listener(
      behavior: widget.behavior,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: GestureDetector(
        behavior: widget.behavior,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: content,
      ),
    );
  }
}
