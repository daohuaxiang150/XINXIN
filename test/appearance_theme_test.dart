import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:momo/core/providers/app_providers.dart';
import 'package:momo/core/render/render_quality.dart';
import 'package:momo/core/theme/momo_colors.dart';
import 'package:momo/core/theme/momo_theme.dart';
import 'package:momo/core/widgets/adaptive_glass_surface.dart';

void main() {
  testWidgets('light/dark theme switching and performance zero-blur work live', (
    tester,
  ) async {
    late WidgetRef capturedRef;

    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, _) {
            capturedRef = ref;
            final settings = ref.watch(appSettingsProvider);
            return MaterialApp(
              theme: MomoTheme.light(),
              darkTheme: MomoTheme.dark(),
              themeMode: settings.themeMode.isLight
                  ? ThemeMode.light
                  : ThemeMode.dark,
              themeAnimationDuration: Duration.zero,
              home: Builder(
                builder: (context) {
                  final p = context.palette;
                  return Scaffold(
                    body: Column(
                      children: [
                        Text('isLight:${p.isLight}'),
                        Text('preset:${settings.lightGradient.storageKey}'),
                        Text(
                          'hasBg:${ref.watch(hasCustomBackgroundProvider)}',
                        ),
                        const AdaptiveGlassSurface(
                          variant: GlassVariant.chrome,
                          child: SizedBox(width: 160, height: 52),
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('isLight:false'), findsOneWidget);
    expect(find.text('preset:mint_dawn'), findsOneWidget);
    expect(find.text('hasBg:false'), findsOneWidget);

    // Switch to light mode & warm peach gradient
    capturedRef
        .read(appSettingsProvider.notifier)
        .setThemeMode(AppThemeMode.light);
    capturedRef
        .read(appSettingsProvider.notifier)
        .setLightGradient(LightGradientPreset.warmPeach);
    await tester.pumpAndSettle();

    expect(find.text('isLight:true'), findsOneWidget);
    expect(find.text('preset:warm_peach'), findsOneWidget);

    // Switch to performance tier in light mode -> zero BackdropFilter
    capturedRef
        .read(renderQualityProvider.notifier)
        .setQuality(RenderQuality.performance);
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  test('AppSettings enum parsing handles unknown keys safely', () {
    expect(AppThemeMode.fromKey('unknown'), AppThemeMode.dark);
    expect(AppThemeMode.fromKey('light'), AppThemeMode.light);
    expect(LightGradientPreset.fromKey('missing'), LightGradientPreset.mintDawn);
    expect(
      LightGradientPreset.fromKey('aurora_mist'),
      LightGradientPreset.auroraMist,
    );
    expect(BackgroundType.fromKey('bad'), BackgroundType.none);
    expect(BackgroundType.fromKey('video'), BackgroundType.video);
  });
}
