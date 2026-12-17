import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/providers/app_providers.dart';
import '../core/render/render_quality.dart';
import '../core/theme/momo_colors.dart';
import '../core/widgets/custom_background_layer.dart';
import '../core/widgets/glass_nav_bar.dart';
import '../data/repositories/library_repository.dart';
import '../data/repositories/profile_stats_repository.dart';
import '../data/repositories/stats_repository.dart';
import '../features/library/library_page.dart';
import '../features/profile/profile_page.dart';
import '../features/review/review_page.dart';
import '../features/stats/stats_page.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      initialPage: ref.read(selectedTabProvider),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _refreshForTab(int index) {
    if (index == 1) {
      ref.invalidate(librarySnapshotProvider);
    } else if (index == 2) {
      ref.invalidate(statsSnapshotProvider);
    } else if (index == 3) {
      ref.invalidate(profileStatsProvider);
    }
  }

  void _goTo(int index) {
    ref.read(selectedTabProvider.notifier).select(index);
    _refreshForTab(index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _handleBackgroundMediaError(String message) {
    if (!mounted) return;
    ref
        .read(appSettingsProvider.notifier)
        .setCustomBackground(type: BackgroundType.none);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 2200),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(selectedTabProvider, (previous, next) {
      if (!_pageController.hasClients) return;
      final currentPage = _pageController.page?.round();
      if (currentPage != next) {
        _refreshForTab(next);
        _pageController.animateToPage(
          next,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
    });

    final p = context.palette;
    final index = ref.watch(selectedTabProvider);
    final settings = ref.watch(appSettingsProvider);
    final motion = ref.watch(fluidMotionConfigProvider);
    final hasCustomBg = ref.watch(hasCustomBackgroundProvider);
    final library =
        ref.watch(librarySnapshotProvider).asData?.value ??
        LibrarySnapshot.empty;
    final newToSelect = math.max(
      0,
      settings.dailyGoal - library.due - library.newSelected,
    );
    final badges = <int, int>{
      if (library.due + library.newSelected > 0)
        0: library.due + library.newSelected,
      if (newToSelect > 0) 1: newToSelect,
    };

    final overlayStyle = p.isLight
        ? SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
          )
        : SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor: p.isLight
            ? settings.lightGradient.baseColor
            : p.background,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (!hasCustomBg && motion.enableAmbientGround)
              _AmbientGroundBackdrop(
                isLight: p.isLight,
                preset: settings.lightGradient,
              ),
            if (hasCustomBg)
              CustomBackgroundLayer(onMediaError: _handleBackgroundMediaError),
            PageView(
              controller: _pageController,
              physics: const BouncingScrollPhysics(),
              onPageChanged: (value) {
                ref.read(selectedTabProvider.notifier).select(value);
                _refreshForTab(value);
              },
              children: const [
                ReviewPage(),
                LibraryPage(),
                StatsPage(),
                ProfilePage(),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: GlassNavBar(
                  currentIndex: index,
                  onChanged: _goTo,
                  badges: badges,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft ambient multi-blob backdrop powering the v1.3 "浅色流光" presets and
/// subtle dark mode depth (automatically skipped in Performance tier).
class _AmbientGroundBackdrop extends StatelessWidget {
  const _AmbientGroundBackdrop({
    required this.isLight,
    required this.preset,
  });

  final bool isLight;
  final LightGradientPreset preset;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _AmbientGroundPainter(isLight: isLight, preset: preset),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _AmbientGroundPainter extends CustomPainter {
  const _AmbientGroundPainter({
    required this.isLight,
    required this.preset,
  });

  final bool isLight;
  final LightGradientPreset preset;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (isLight) {
      canvas.drawRect(rect, Paint()..color = preset.baseColor);
      _drawBlob(
        canvas,
        Offset(size.width * 0.16, size.height * 0.12),
        size.width * 0.78,
        preset.blobA.withValues(alpha: 0.72),
      );
      _drawBlob(
        canvas,
        Offset(size.width * 0.88, size.height * 0.26),
        size.width * 0.72,
        preset.blobB.withValues(alpha: 0.66),
      );
      _drawBlob(
        canvas,
        Offset(size.width * 0.42, size.height * 0.84),
        size.width * 0.86,
        preset.blobC.withValues(alpha: 0.75),
      );
    } else {
      canvas.drawRect(rect, Paint()..color = MomoColors.background);
      _drawBlob(
        canvas,
        Offset(size.width * 0.18, size.height * 0.10),
        size.width * 0.76,
        MomoColors.primary.withValues(alpha: 0.085),
      );
      _drawBlob(
        canvas,
        Offset(size.width * 0.88, size.height * 0.78),
        size.width * 0.72,
        const Color(0xFF4F82D8).withValues(alpha: 0.065),
      );
    }
  }

  void _drawBlob(Canvas canvas, Offset center, double radius, Color color) {
    final shader = RadialGradient(
      colors: [color, color.withValues(alpha: 0.0)],
      stops: const [0.0, 1.0],
    ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _AmbientGroundPainter oldDelegate) {
    return oldDelegate.isLight != isLight || oldDelegate.preset != preset;
  }
}
