import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../providers/app_providers.dart';
import '../render/render_quality.dart';
import '../theme/momo_colors.dart';

/// Full-screen Edge-to-Edge custom background renderer supporting static images
/// and hardware-decoded muted looping videos with audio-focus safety
/// (`mixWithOthers: true`), foreground/background lifecycle pausing,
/// performance-tier first-frame freeze, adjustable blur, and eye-care scrim.
class CustomBackgroundLayer extends ConsumerWidget {
  const CustomBackgroundLayer({
    super.key,
    required this.onMediaError,
  });

  final ValueChanged<String> onMediaError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasCustomBg = ref.watch(
      appSettingsProvider.select((s) => s.hasCustomBackground),
    );
    if (!hasCustomBg) {
      return const SizedBox.shrink();
    }

    final filePath = ref.watch(backgroundFilePathProvider).asData?.value;
    if (filePath == null || filePath.isEmpty) {
      return const SizedBox.shrink();
    }

    final bgType = ref.watch(
      appSettingsProvider.select((s) => s.backgroundType),
    );
    final bgScrimOpacity = ref.watch(
      appSettingsProvider.select((s) => s.backgroundScrimOpacity),
    );
    final bgBlurSigma = ref.watch(
      appSettingsProvider.select((s) => s.backgroundBlurSigma),
    );
    final pauseVideoInPerf = ref.watch(
      appSettingsProvider.select((s) => s.pauseVideoInPerformance),
    );
    final lightBaseColor = ref.watch(
      appSettingsProvider.select((s) => s.lightGradient.baseColor),
    );
    final quality = ref.watch(renderQualityProvider);
    final p = context.palette;
    final blurSigma = quality == RenderQuality.performance
        ? 0.0
        : bgBlurSigma.clamp(0.0, 12.0);
    final scrimColor = (p.isLight ? lightBaseColor : p.background).withValues(
      alpha: bgScrimOpacity.clamp(0.0, 0.85),
    );

    Widget media = switch (bgType) {
      BackgroundType.image => _StaticImageBackdrop(
        key: ValueKey('img-$filePath'),
        filePath: filePath,
        onError: onMediaError,
      ),
      BackgroundType.video => _LoopingVideoBackdrop(
        key: ValueKey('vid-$filePath'),
        filePath: filePath,
        pauseForPerformance:
            quality == RenderQuality.performance && pauseVideoInPerf,
        onError: onMediaError,
      ),
      BackgroundType.none => const SizedBox.shrink(),
    };

    if (blurSigma > 0.1) {
      media = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: TileMode.mirror,
        ),
        child: media,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: media),
        if (bgScrimOpacity > 0.005) ColoredBox(color: scrimColor),
      ],
    );
  }
}

class _StaticImageBackdrop extends StatefulWidget {
  const _StaticImageBackdrop({
    super.key,
    required this.filePath,
    required this.onError,
  });

  final String filePath;
  final ValueChanged<String> onError;

  @override
  State<_StaticImageBackdrop> createState() => _StaticImageBackdropState();
}

class _StaticImageBackdropState extends State<_StaticImageBackdrop> {
  bool _reportedError = false;

  void _notifyOnce() {
    if (_reportedError) return;
    _reportedError = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onError('背景图片读取失败，已自动回退为默认渐变');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final file = File(widget.filePath);
    final mqSize = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Decode at exact physical display width so 12MP–48MP gallery photos never
    // bloat GPU VRAM (cuts wallpaper texture memory ~10x–20x with zero loss).
    final targetWidthPx = (mqSize.width * dpr).round().clamp(360, 2160);
    return Image.file(
      file,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: targetWidthPx,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: child,
        );
      },
      errorBuilder: (context, error, stackTrace) {
        _notifyOnce();
        return const SizedBox.shrink();
      },
    );
  }
}

class _LoopingVideoBackdrop extends StatefulWidget {
  const _LoopingVideoBackdrop({
    super.key,
    required this.filePath,
    required this.pauseForPerformance,
    required this.onError,
  });

  final String filePath;
  final bool pauseForPerformance;
  final ValueChanged<String> onError;

  @override
  State<_LoopingVideoBackdrop> createState() => _LoopingVideoBackdropState();
}

class _LoopingVideoBackdropState extends State<_LoopingVideoBackdrop>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _inForeground = true;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initController(widget.filePath));
  }

  @override
  void didUpdateWidget(covariant _LoopingVideoBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      unawaited(_initController(widget.filePath));
    } else if (oldWidget.pauseForPerformance != widget.pauseForPerformance) {
      _syncPlaybackState();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_inForeground == foreground) return;
    _inForeground = foreground;
    _syncPlaybackState();
  }

  Future<void> _initController(String path) async {
    final old = _controller;
    _controller = null;
    if (mounted && _ready) {
      setState(() => _ready = false);
    }
    if (old != null) {
      try {
        await old.pause();
        await old.dispose();
      } catch (_) {}
    }

    if (_disposed) return;
    final file = File(path);
    if (!await file.exists()) {
      _reportError('背景视频文件已丢失，已自动回退为默认渐变');
      return;
    }

    // Iron Rule #1: mixWithOthers: true + volume 0.0 so word TTS / audio and
    // background music are NEVER interrupted or ducked.
    final controller = VideoPlayerController.file(
      file,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;

    try {
      await controller.initialize();
      if (_disposed || _controller != controller) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(0.0);
      if (mounted) {
        setState(() => _ready = true);
      }
      _syncPlaybackState();
    } catch (error) {
      debugPrint('LoopingVideoBackdrop initialize failed: $error');
      if (_controller == controller) {
        _controller = null;
      }
      try {
        await controller.dispose();
      } catch (_) {}
      _reportError('该视频编码不受支持或文件已损坏，已回退为默认渐变');
    }
  }

  void _syncPlaybackState() {
    final controller = _controller;
    if (controller == null || !_ready || !controller.value.isInitialized) {
      return;
    }
    final shouldPlay = _inForeground && !widget.pauseForPerformance;
    if (shouldPlay) {
      if (!controller.value.isPlaying) {
        unawaited(controller.play().catchError((Object _) {}));
      }
    } else {
      if (controller.value.isPlaying) {
        unawaited(controller.pause().catchError((Object _) {}));
      }
    }
  }

  void _reportError(String message) {
    if (_disposed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onError(message);
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(controller.dispose().catchError((Object _) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (!_ready || controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    final videoSize = controller.value.size;
    final width = videoSize.width > 0 ? videoSize.width : 1080.0;
    final height = videoSize.height > 0 ? videoSize.height : 1920.0;

    return AnimatedOpacity(
      opacity: _ready ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: width,
            height: height,
            child: VideoPlayer(controller),
          ),
        ),
      ),
    );
  }
}
