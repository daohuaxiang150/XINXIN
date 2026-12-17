import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DisplayInfo {
  const DisplayInfo({
    required this.refreshRate,
    required this.widthPx,
    required this.heightPx,
    required this.densityDpi,
    required this.density,
    required this.supportedRefreshRates,
  });

  final double refreshRate;
  final int widthPx;
  final int heightPx;
  final int densityDpi;
  final double density;
  final List<double> supportedRefreshRates;

  String get refreshLabel =>
      refreshRate > 0 ? '${refreshRate.round()} Hz' : '-- Hz';

  String get resolutionLabel =>
      widthPx > 0 && heightPx > 0 ? '$widthPx × $heightPx' : '-- × --';

  String get dprLabel =>
      density > 0 ? 'DPR ${density.toStringAsFixed(1)}' : 'DPR --';

  static const empty = DisplayInfo(
    refreshRate: 0,
    widthPx: 0,
    heightPx: 0,
    densityDpi: 0,
    density: 0,
    supportedRefreshRates: [],
  );
}

class DisplayInfoService {
  const DisplayInfoService();

  static const _channel = MethodChannel('com.codearts.momo/display');

  Future<DisplayInfo> fetch() async {
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>(
        'getDisplayInfo',
      );
      if (data == null) return DisplayInfo.empty;
      final rates = data['supportedRefreshRates'];
      return DisplayInfo(
        refreshRate: (data['refreshRate'] as num?)?.toDouble() ?? 0,
        widthPx: (data['widthPx'] as num?)?.toInt() ?? 0,
        heightPx: (data['heightPx'] as num?)?.toInt() ?? 0,
        densityDpi: (data['densityDpi'] as num?)?.toInt() ?? 0,
        density: (data['density'] as num?)?.toDouble() ?? 0,
        supportedRefreshRates: rates is List
            ? rates
                  .whereType<num>()
                  .map((rate) => rate.toDouble())
                  .toList(growable: false)
            : const [],
      );
    } on PlatformException {
      return DisplayInfo.empty;
    } on MissingPluginException {
      return DisplayInfo.empty;
    }
  }

  Future<void> setSystemBarLight(bool isLight) async {
    try {
      await _channel.invokeMethod<void>('setSystemBarLight', {
        'light': isLight,
      });
    } on PlatformException {
      // Ignore on unsupported platforms.
    } on MissingPluginException {
      // Ignore in widget tests.
    }
  }
}

final displayInfoProvider = FutureProvider<DisplayInfo>((ref) {
  return const DisplayInfoService().fetch();
});
