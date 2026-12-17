import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Globally preloaded Impeller FragmentProgram for the Liquid Glass shader.
abstract final class LiquidGlassShader {
  static const String assetPath = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static bool _loadAttempted = false;

  static ui.FragmentProgram? get program => _program;

  static bool get isAvailable =>
      _program != null && ui.ImageFilter.isShaderFilterSupported;

  static Future<void> preload() async {
    if (_loadAttempted) return;
    _loadAttempted = true;
    try {
      _program = await ui.FragmentProgram.fromAsset(assetPath);
    } catch (error) {
      debugPrint('LiquidGlassShader preload skipped: $error');
      _program = null;
    }
  }
}
