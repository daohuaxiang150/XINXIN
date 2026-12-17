import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';

export '../../data/models/app_settings.dart' show RenderQuality;

/// Converts Apple's intuitive (dampingRatio, response) pair into Flutter's
/// [SpringDescription] (mass = 1.0).
SpringDescription appleSpring({
  required double dampingRatio,
  required double response,
  double mass = 1.0,
}) {
  final safeResponse = math.max(0.06, response);
  final omega = (2 * math.pi) / safeResponse;
  final stiffness = omega * omega * mass;
  final damping = 2 * dampingRatio * omega * mass;
  return SpringDescription(mass: mass, stiffness: stiffness, damping: damping);
}

/// Apple exponential momentum projection from WWDC Designing Fluid Interfaces.
double projectMomentum(double velocityPxPerSec, {double deceleration = 0.998}) {
  return (velocityPxPerSec / 1000.0) * deceleration / (1.0 - deceleration);
}

/// Progressive rubber-band boundary resistance.
double rubberBand(double overshoot, double dimension, {double constant = 0.55}) {
  if (dimension <= 0) return 0;
  return (overshoot * dimension * constant) /
      (dimension + constant * overshoot.abs());
}

/// Unified motion and visual budget derived strictly from [RenderQuality].
class FluidMotionConfig {
  const FluidMotionConfig({
    required this.quality,
    required this.pressSpring,
    required this.releaseSpring,
    required this.uiSpring,
    required this.momentumSpring,
    required this.sheetSpring,
    required this.enableStagger,
    required this.staggerStepMs,
    required this.modalBackdropBlur,
    required this.enableTouchSpecular,
    required this.enableAmbientGround,
    required this.enableCardSpecularEdge,
    required this.quickTransitionDuration,
  });

  final RenderQuality quality;
  final SpringDescription pressSpring;
  final SpringDescription releaseSpring;
  final SpringDescription uiSpring;
  final SpringDescription momentumSpring;
  final SpringDescription sheetSpring;
  final bool enableStagger;
  final int staggerStepMs;
  final double modalBackdropBlur;
  final bool enableTouchSpecular;
  final bool enableAmbientGround;
  final bool enableCardSpecularEdge;
  final Duration quickTransitionDuration;

  bool get usesRefractionShader => quality == RenderQuality.quality;
  bool get usesBackdropBlur => quality != RenderQuality.performance;

  static final FluidMotionConfig qualityPreset = FluidMotionConfig(
    quality: RenderQuality.quality,
    pressSpring: appleSpring(dampingRatio: 0.95, response: 0.14),
    releaseSpring: appleSpring(dampingRatio: 0.72, response: 0.34),
    uiSpring: appleSpring(dampingRatio: 0.92, response: 0.36),
    momentumSpring: appleSpring(dampingRatio: 0.80, response: 0.34),
    sheetSpring: appleSpring(dampingRatio: 0.84, response: 0.36),
    enableStagger: true,
    staggerStepMs: 42,
    modalBackdropBlur: 10.0,
    enableTouchSpecular: true,
    enableAmbientGround: true,
    enableCardSpecularEdge: true,
    quickTransitionDuration: const Duration(milliseconds: 220),
  );

  static final FluidMotionConfig balancedPreset = FluidMotionConfig(
    quality: RenderQuality.balanced,
    pressSpring: appleSpring(dampingRatio: 1.0, response: 0.12),
    releaseSpring: appleSpring(dampingRatio: 0.82, response: 0.28),
    uiSpring: appleSpring(dampingRatio: 1.0, response: 0.30),
    momentumSpring: appleSpring(dampingRatio: 0.84, response: 0.28),
    sheetSpring: appleSpring(dampingRatio: 0.88, response: 0.30),
    enableStagger: true,
    staggerStepMs: 24,
    modalBackdropBlur: 0.0,
    enableTouchSpecular: false,
    enableAmbientGround: true,
    enableCardSpecularEdge: false,
    quickTransitionDuration: const Duration(milliseconds: 180),
  );

  static final FluidMotionConfig performancePreset = FluidMotionConfig(
    quality: RenderQuality.performance,
    pressSpring: appleSpring(dampingRatio: 1.0, response: 0.10),
    releaseSpring: appleSpring(dampingRatio: 1.0, response: 0.20),
    uiSpring: appleSpring(dampingRatio: 1.0, response: 0.22),
    momentumSpring: appleSpring(dampingRatio: 0.95, response: 0.22),
    sheetSpring: appleSpring(dampingRatio: 0.96, response: 0.24),
    enableStagger: false,
    staggerStepMs: 0,
    modalBackdropBlur: 0.0,
    enableTouchSpecular: false,
    enableAmbientGround: false,
    enableCardSpecularEdge: false,
    quickTransitionDuration: const Duration(milliseconds: 130),
  );

  static FluidMotionConfig of(RenderQuality quality) {
    return switch (quality) {
      RenderQuality.quality => qualityPreset,
      RenderQuality.balanced => balancedPreset,
      RenderQuality.performance => performancePreset,
    };
  }
}

final renderQualityProvider =
    NotifierProvider<RenderQualityController, RenderQuality>(
      RenderQualityController.new,
    );

class RenderQualityController extends Notifier<RenderQuality> {
  @override
  RenderQuality build() {
    return ref.watch(appSettingsProvider.select((s) => s.renderQuality));
  }

  void setQuality(RenderQuality quality) {
    if (state == quality) return;
    state = quality;
    ref.read(appSettingsProvider.notifier).setRenderQuality(quality);
  }
}

final fluidMotionConfigProvider = Provider<FluidMotionConfig>((ref) {
  return FluidMotionConfig.of(ref.watch(renderQualityProvider));
});
