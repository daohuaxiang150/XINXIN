import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../render/render_quality.dart';
import '../theme/momo_colors.dart';
import '../theme/momo_shapes.dart';
import 'adaptive_glass_surface.dart';

Future<T?> showFluidGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  return Navigator.of(context, rootNavigator: false).push<T>(
    _FluidGlassSheetRoute<T>(
      builder: builder,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
    ),
  );
}

Future<T?> showFluidGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    _FluidGlassDialogRoute<T>(
      builder: builder,
      allowBarrierDismiss: barrierDismissible,
    ),
  );
}

class _FluidGlassSheetRoute<T> extends PopupRoute<T> {
  _FluidGlassSheetRoute({
    required this.builder,
    required this.isDismissible,
    required this.enableDrag,
  });

  final WidgetBuilder builder;
  final bool isDismissible;
  final bool enableDrag;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => '关闭弹窗';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 240);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _FluidSheetHost<T>(
      routeAnimation: animation,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      child: builder(context),
    );
  }
}

class _FluidSheetHost<T> extends ConsumerStatefulWidget {
  const _FluidSheetHost({
    required this.routeAnimation,
    required this.isDismissible,
    required this.enableDrag,
    required this.child,
  });

  final Animation<double> routeAnimation;
  final bool isDismissible;
  final bool enableDrag;
  final Widget child;

  @override
  ConsumerState<_FluidSheetHost<T>> createState() => _FluidSheetHostState<T>();
}

class _FluidSheetHostState<T> extends ConsumerState<_FluidSheetHost<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dragOffset;
  final GlobalKey _sheetKey = GlobalKey();
  bool _dragging = false;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _dragOffset = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _dragOffset.dispose();
    super.dispose();
  }

  double get _sheetHeight {
    final renderBox = _sheetKey.currentContext?.findRenderObject();
    if (renderBox is RenderBox && renderBox.hasSize && renderBox.size.height > 0) {
      return renderBox.size.height;
    }
    return 360.0;
  }

  void _handleDragStart(DragStartDetails details) {
    if (!widget.enableDrag || _dismissing) return;
    _dragging = true;
    _dragOffset.stop();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final next = _dragOffset.value + details.delta.dy;
    if (next < 0) {
      _dragOffset.value = rubberBand(next, _sheetHeight, constant: 0.35);
    } else {
      _dragOffset.value = next;
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final velocityY = details.velocity.pixelsPerSecond.dy;
    final height = _sheetHeight;
    final projectedY =
        _dragOffset.value + projectMomentum(velocityY, deceleration: 0.996);

    if (widget.isDismissible && (projectedY > height * 0.34 || velocityY > 950)) {
      _dismissing = true;
      final config = ref.read(fluidMotionConfigProvider);
      _dragOffset
          .animateWith(
            SpringSimulation(
              config.sheetSpring,
              _dragOffset.value,
              height + 48,
              math.max(velocityY, 450),
            ),
          )
          .whenComplete(() {
            if (mounted) Navigator.of(context).pop();
          });
      return;
    }

    final config = ref.read(fluidMotionConfigProvider);
    _dragOffset.animateWith(
      SpringSimulation(config.sheetSpring, _dragOffset.value, 0.0, velocityY),
    );
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    final config = ref.read(fluidMotionConfigProvider);
    _dragOffset.animateWith(
      SpringSimulation(config.sheetSpring, _dragOffset.value, 0.0, 0.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final config = ref.watch(fluidMotionConfigProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final combined = Listenable.merge([widget.routeAnimation, _dragOffset]);
    final maxBarrierAlpha = p.isLight ? 0.20 : 0.54;

    return AnimatedBuilder(
      animation: combined,
      builder: (context, child) {
        final routeT = Curves.easeOutCubic.transform(
          widget.routeAnimation.value.clamp(0.0, 1.0),
        );
        final dragFraction = (1.0 - (_dragOffset.value / _sheetHeight)).clamp(
          0.0,
          1.0,
        );
        final visibility = (routeT * dragFraction).clamp(0.0, 1.0);
        final blurSigma = config.modalBackdropBlur * visibility;

        Widget scrim = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.isDismissible ? () => Navigator.of(context).pop() : null,
          child: ColoredBox(
            color: (p.isLight ? const Color(0xFF0F172A) : Colors.black)
                .withValues(alpha: maxBarrierAlpha * visibility),
          ),
        );

        if (blurSigma > 0.2) {
          scrim = BackdropFilter(
            filter: ui.ImageFilter.blur(
              sigmaX: blurSigma,
              sigmaY: blurSigma,
              tileMode: TileMode.clamp,
            ),
            child: scrim,
          );
        }

        final enterSlide = (1.0 - routeT) * 140.0;
        final totalDy = enterSlide + _dragOffset.value;

        return Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: scrim),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottomInset),
                  child: Transform.translate(
                    offset: Offset(0, totalDy),
                    child: Opacity(
                      opacity: routeT.clamp(0.0, 1.0),
                      child: child,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      child: GestureDetector(
        onVerticalDragStart: _handleDragStart,
        onVerticalDragUpdate: _handleDragUpdate,
        onVerticalDragEnd: _handleDragEnd,
        onVerticalDragCancel: _handleDragCancel,
        child: Padding(
          key: _sheetKey,
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: AdaptiveGlassSurface(
            variant: GlassVariant.sheet,
            radius: MomoRadius.sheet,
            repaintListenable: combined,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _FluidGlassDialogRoute<T> extends PopupRoute<T> {
  _FluidGlassDialogRoute({
    required this.builder,
    required this.allowBarrierDismiss,
  });

  final WidgetBuilder builder;
  final bool allowBarrierDismiss;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => '关闭对话框';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Consumer(
      builder: (context, ref, _) {
        final p = context.palette;
        final config = ref.watch(fluidMotionConfigProvider);
        final maxBarrierAlpha = p.isLight ? 0.20 : 0.54;
        return AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            final t = Curves.easeOutCubic.transform(
              animation.value.clamp(0.0, 1.0),
            );
            final blurSigma = config.modalBackdropBlur * t;
            Widget scrim = GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: allowBarrierDismiss
                  ? () => Navigator.of(context).pop()
                  : null,
              child: ColoredBox(
                color: (p.isLight ? const Color(0xFF0F172A) : Colors.black)
                    .withValues(alpha: maxBarrierAlpha * t),
              ),
            );
            if (blurSigma > 0.2) {
              scrim = BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                  tileMode: TileMode.clamp,
                ),
                child: scrim,
              );
            }
            return Material(
              type: MaterialType.transparency,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(child: scrim),
                  Center(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        24,
                        24,
                        24 + MediaQuery.viewInsetsOf(context).bottom,
                      ),
                      child: Transform.scale(
                        scale: 0.94 + 0.06 * t,
                        child: Opacity(opacity: t, child: child),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: AdaptiveGlassSurface(
              variant: GlassVariant.sheet,
              radius: MomoRadius.dialog,
              repaintListenable: animation,
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: builder(context),
            ),
          ),
        );
      },
    );
  }
}

/// Standard pill grabber bar used at the top of bottom sheets.
class FluidSheetGrabber extends StatelessWidget {
  const FluidSheetGrabber({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Container(
        width: 38,
        height: 4,
        decoration: BoxDecoration(
          color: p.textFaint.withValues(alpha: p.isLight ? 0.35 : 0.7),
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}
