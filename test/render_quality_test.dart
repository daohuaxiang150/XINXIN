import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:momo/core/render/render_quality.dart';
import 'package:momo/core/theme/momo_theme.dart';
import 'package:momo/core/widgets/adaptive_glass_surface.dart';
import 'package:momo/core/widgets/fluid_pressable.dart';
import 'package:momo/core/widgets/fluid_segmented_control.dart';

void main() {
  testWidgets('renderQualityProvider switches all three tiers live', (
    tester,
  ) async {
    late WidgetRef capturedRef;
    var tapCount = 0;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MomoTheme.dark(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                final quality = ref.watch(renderQualityProvider);
                final config = ref.watch(fluidMotionConfigProvider);
                return Column(
                  children: [
                    Text('tier:${quality.storageKey}'),
                    Text('blur:${config.usesBackdropBlur}'),
                    Text('shader:${config.usesRefractionShader}'),
                    FluidSegmentedControl(
                      labels: const ['质量', '均衡', '性能'],
                      index: quality.index,
                      onChanged: (idx) {
                        ref
                            .read(renderQualityProvider.notifier)
                            .setQuality(RenderQuality.values[idx]);
                      },
                    ),
                    FluidPressable(
                      onTap: () => tapCount += 1,
                      child: const AdaptiveGlassSurface(
                        variant: GlassVariant.chrome,
                        child: SizedBox(width: 120, height: 48),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('tier:balanced'), findsOneWidget);
    expect(find.text('blur:true'), findsOneWidget);
    expect(find.text('shader:false'), findsOneWidget);

    // Switch to Quality
    capturedRef
        .read(renderQualityProvider.notifier)
        .setQuality(RenderQuality.quality);
    await tester.pumpAndSettle();
    expect(find.text('tier:quality'), findsOneWidget);
    expect(find.text('blur:true'), findsOneWidget);
    expect(find.text('shader:true'), findsOneWidget);

    // Switch to Performance (zero BackdropFilter)
    capturedRef
        .read(renderQualityProvider.notifier)
        .setQuality(RenderQuality.performance);
    await tester.pumpAndSettle();
    expect(find.text('tier:performance'), findsOneWidget);
    expect(find.text('blur:false'), findsOneWidget);
    expect(find.text('shader:false'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    // Verify FluidPressable responds to tap cleanly
    await tester.tap(find.byType(FluidPressable));
    await tester.pumpAndSettle();
    expect(tapCount, 1);
  });
}
