import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/fsrs/consolidation_scheduler.dart';
import '../../core/render/render_quality.dart';
import '../../core/services/audio_service.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/adaptive_glass_surface.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/models/word.dart';
import 'spelling_diff.dart';

class ZhToEnFrontView extends StatelessWidget {
  const ZhToEnFrontView({
    super.key,
    required this.word,
    required this.consolidation,
    required this.topInset,
    required this.bottomInset,
    required this.onReveal,
  });

  final Word word;
  final ConsolidationProgress consolidation;
  final double topInset;
  final double bottomInset;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final firstExample = word.examples.isNotEmpty ? word.examples.first : null;
    final maskedExample = firstExample == null
        ? null
        : maskWordInSentence(firstExample.en, word.spelling);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onReveal,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              topInset + 12,
              20,
              math.max(108, bottomInset),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(
                  0,
                  constraints.maxHeight - topInset - bottomInset - 24,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (consolidation.hasPendingRounds) ...[
                    Center(
                      child: _ConsolidationBadge(consolidation: consolidation),
                    ),
                    const SizedBox(height: 14),
                  ],
                  SquircleCard(
                    color: p.isLight ? null : p.surfaceElevated,
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '中英回忆',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                            const Spacer(),
                            MomoPill(
                              label: '根据释义想拼写',
                              color: p.primaryGlow,
                              background: p.primarySoft,
                              borderColor: p.primaryBorder,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        for (var i = 0; i < word.definitions.length; i++) ...[
                          if (i != 0) const SizedBox(height: 11),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              if (word.definitions[i].partOfSpeech.isNotEmpty) ...[
                                MomoPill(
                                  label: word.definitions[i].partOfSpeech,
                                  color: p.primaryGlow,
                                  background: p.primarySoft,
                                  borderColor: p.primaryBorder,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3.5,
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Text(
                                  word.definitions[i].meaning,
                                  style: TextStyle(
                                    fontSize: 18,
                                    height: 1.46,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (maskedExample != null &&
                            maskedExample.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                            decoration: ShapeDecoration(
                              color: p.insetFill,
                              shape: squircleShape(
                                radius: 13,
                                color: p.outline,
                                width: 0.7,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '例句语境提示',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: p.textFaint,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                _MaskedSentenceText(sentence: maskedExample),
                                if (firstExample!.zh.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    firstExample.zh,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.45,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '请回忆英文单词与发音',
                          style: TextStyle(
                            fontSize: 17,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            color: p.textPrimary.withValues(alpha: 0.9),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          '轻触屏幕揭晓单词、音标与例句',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class ListeningFrontView extends ConsumerStatefulWidget {
  const ListeningFrontView({
    super.key,
    required this.word,
    required this.consolidation,
    required this.slowSpeed,
    required this.topInset,
    required this.bottomInset,
    required this.onReplay,
    required this.onToggleSlow,
    required this.onReveal,
  });

  final Word word;
  final ConsolidationProgress consolidation;
  final bool slowSpeed;
  final double topInset;
  final double bottomInset;
  final VoidCallback onReplay;
  final VoidCallback onToggleSlow;
  final VoidCallback onReveal;

  @override
  ConsumerState<ListeningFrontView> createState() => _ListeningFrontViewState();
}

class _ListeningFrontViewState extends ConsumerState<ListeningFrontView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _syncPulse(bool active, RenderQuality quality) {
    final shouldRun = active && quality != RenderQuality.performance;
    if (shouldRun) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat();
      }
    } else if (_pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.value = 0.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final quality = ref.watch(renderQualityProvider);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onReveal,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          widget.topInset,
          24,
          math.max(96, widget.bottomInset * 0.65),
        ),
        child: Center(
          child: ValueListenableBuilder<AudioPlaybackState>(
            valueListenable: AudioService.instance.playbackState,
            builder: (context, audioState, _) {
              final isPlayingWord = audioState.isWord(widget.word.id);
              _syncPulse(isPlayingWord, quality);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.consolidation.hasPendingRounds) ...[
                    _ConsolidationBadge(consolidation: widget.consolidation),
                    const SizedBox(height: 18),
                  ],
                  SizedBox(
                    width: 176,
                    height: 176,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (isPlayingWord &&
                            quality != RenderQuality.performance)
                          AnimatedBuilder(
                            animation: _pulseController,
                            builder: (context, _) {
                              final t1 = _pulseController.value;
                              final t2 = (_pulseController.value + 0.5) % 1.0;
                              return Stack(
                                alignment: Alignment.center,
                                children: [
                                  _AcousticRing(
                                    progress: t1,
                                    color: p.primaryGlow,
                                  ),
                                  _AcousticRing(
                                    progress: t2,
                                    color: p.primaryGlow,
                                  ),
                                ],
                              );
                            },
                          ),
                        Semantics(
                          button: true,
                          label: '重播单词发音',
                          child: FluidPressable(
                            pressedScale: 0.92,
                            haptic: FluidHaptic.light,
                            minHitSize: 112,
                            onTap: widget.onReplay,
                            builder: (context, touchState) {
                              return SizedBox(
                                width: 114,
                                height: 114,
                                child: AdaptiveGlassSurface(
                                  variant: GlassVariant.prominent,
                                  radius: MomoRadius.pill,
                                  touchState: touchState,
                                  tintColor: p.primary.withValues(
                                    alpha: isPlayingWord
                                        ? (p.isLight ? 0.24 : 0.34)
                                        : (p.isLight ? 0.14 : 0.22),
                                  ),
                                  borderColor: p.primaryGlow.withValues(
                                    alpha: isPlayingWord ? 0.72 : 0.42,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        isPlayingWord
                                            ? LucideIcons.audioLines
                                            : LucideIcons.volume2,
                                        size: 36,
                                        color: p.primaryGlow,
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        isPlayingWord ? '朗读中' : '点按重播',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.primaryGlow,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Semantics(
                    button: true,
                    toggled: widget.slowSpeed,
                    label: '切换 0.75 倍慢速朗读',
                    child: FluidPressable(
                      pressedScale: 0.94,
                      haptic: FluidHaptic.selection,
                      minHitSize: 44,
                      onTap: widget.onToggleSlow,
                      builder: (context, touchState) {
                        return AdaptiveGlassSurface(
                          variant: GlassVariant.chip,
                          radius: MomoRadius.pill,
                          touchState: touchState,
                          tintColor: widget.slowSpeed ? p.primarySoft : null,
                          borderColor: widget.slowSpeed
                              ? p.primaryBorder
                              : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.gauge,
                                size: 14,
                                color: widget.slowSpeed
                                    ? p.primaryGlow
                                    : p.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                widget.slowSpeed
                                    ? '0.75x 慢速 · 开'
                                    : '0.75x 慢速',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: widget.slowSpeed
                                      ? p.primaryGlow
                                      : p.textPrimary,
                                  fontFeatures: MomoTypography.tabular,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    '请听音回忆拼写与释义',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 19,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      color: p.textPrimary.withValues(alpha: 0.92),
                      letterSpacing: -0.15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '点击屏幕显示答案',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AcousticRing extends StatelessWidget {
  const _AcousticRing({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final size = 114.0 + progress * 62.0;
    final opacity = (1.0 - progress).clamp(0.0, 1.0) * 0.42;
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color.withValues(alpha: opacity),
            width: 1.6,
          ),
        ),
      ),
    );
  }
}

class SpellingFrontView extends StatelessWidget {
  const SpellingFrontView({
    super.key,
    required this.word,
    required this.consolidation,
    required this.controller,
    required this.focusNode,
    required this.evalResult,
    required this.showPhoneticHint,
    required this.topInset,
    required this.bottomInset,
    required this.onTogglePhonetic,
    required this.onSpeak,
    required this.onSubmit,
    required this.onRetry,
    required this.onReveal,
    required this.onInputChanged,
  });

  final Word word;
  final ConsolidationProgress consolidation;
  final TextEditingController controller;
  final FocusNode focusNode;
  final SpellingEvalResult? evalResult;
  final bool showPhoneticHint;
  final double topInset;
  final double bottomInset;
  final VoidCallback onTogglePhonetic;
  final Future<void> Function() onSpeak;
  final VoidCallback onSubmit;
  final VoidCallback onRetry;
  final VoidCallback onReveal;
  final ValueChanged<String> onInputChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final effectiveBottom = math.max(bottomInset, viewInsetsBottom + 24);
    final result = evalResult;
    final borderColor = result == null
        ? p.outline
        : (result.isCorrect ? p.good : p.again);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(20, topInset + 10, 20, effectiveBottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (consolidation.hasPendingRounds) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: _ConsolidationBadge(consolidation: consolidation),
              ),
              const SizedBox(height: 10),
            ],
            SquircleCard(
              color: p.isLight ? null : p.surfaceElevated,
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '拼写测试',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${word.spelling.length} 字母',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textFaint,
                          fontFeatures: MomoTypography.tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < word.definitions.length; i++) ...[
                    if (i != 0) const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        if (word.definitions[i].partOfSpeech.isNotEmpty) ...[
                          MomoPill(
                            label: word.definitions[i].partOfSpeech,
                            color: p.primaryGlow,
                            background: p.primarySoft,
                            borderColor: p.primaryBorder,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7.5,
                              vertical: 3,
                            ),
                          ),
                          const SizedBox(width: 9),
                        ],
                        Expanded(
                          child: Text(
                            word.definitions[i].meaning,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.42,
                              fontWeight: FontWeight.w500,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ValueListenableBuilder<AudioPlaybackState>(
                        valueListenable: AudioService.instance.playbackState,
                        builder: (context, audioState, _) {
                          final speaking = audioState.isWord(word.id);
                          return FluidPressable(
                            pressedScale: 0.94,
                            haptic: FluidHaptic.selection,
                            minHitSize: 38,
                            onTap: () => unawaited(onSpeak()),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6.5,
                              ),
                              decoration: ShapeDecoration(
                                color: speaking ? p.primarySoft : p.insetFill,
                                shape: StadiumBorder(
                                  side: BorderSide(
                                    color: speaking
                                        ? p.primaryBorder
                                        : p.outlineStrong,
                                    width: 1 / dpr,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    speaking
                                        ? LucideIcons.audioLines
                                        : LucideIcons.volume2,
                                    size: 14,
                                    color: p.primaryGlow,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '听发音',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      if (word.phonetic.isNotEmpty)
                        FluidPressable(
                          pressedScale: 0.94,
                          haptic: FluidHaptic.selection,
                          minHitSize: 38,
                          onTap: onTogglePhonetic,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6.5,
                            ),
                            decoration: ShapeDecoration(
                              color: showPhoneticHint
                                  ? p.primarySoft
                                  : p.insetFill,
                              shape: StadiumBorder(
                                side: BorderSide(
                                  color: showPhoneticHint
                                      ? p.primaryBorder
                                      : p.outlineStrong,
                                  width: 1 / dpr,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  showPhoneticHint
                                      ? LucideIcons.eye
                                      : LucideIcons.eyeOff,
                                  size: 13.5,
                                  color: showPhoneticHint
                                      ? p.primaryGlow
                                      : p.textSecondary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  showPhoneticHint ? word.phonetic : '音标提示',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: showPhoneticHint
                                        ? p.primaryGlow
                                        : p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SquircleCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              borderColor: result != null
                  ? borderColor.withValues(alpha: 0.65)
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          focusNode: focusNode,
                          autocorrect: false,
                          enableSuggestions: false,
                          spellCheckConfiguration:
                              const SpellCheckConfiguration.disabled(),
                          textCapitalization: TextCapitalization.none,
                          keyboardType: TextInputType.visiblePassword,
                          obscureText: false,
                          textInputAction: TextInputAction.done,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                            letterSpacing: 0.4,
                          ),
                          decoration: InputDecoration(
                            hintText: '输入英文拼写…',
                            hintStyle: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w400,
                              color: p.textFaint,
                            ),
                            filled: true,
                            fillColor: p.insetFill,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: borderColor,
                                width: 1 / dpr,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: borderColor,
                                width: result != null ? 1.2 : 1 / dpr,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: result == null
                                    ? p.primary
                                    : borderColor,
                                width: 1.4,
                              ),
                            ),
                          ),
                          onChanged: onInputChanged,
                          onSubmitted: (_) => onSubmit(),
                        ),
                      ),
                      const SizedBox(width: 9),
                      FluidPressable(
                        pressedScale: 0.94,
                        haptic: FluidHaptic.light,
                        minHitSize: 48,
                        onTap: onSubmit,
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: p.primary,
                            shape: squircleShape(radius: 14),
                          ),
                          child: Text(
                            '校验',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: p.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (result != null) ...[
                    const SizedBox(height: 13),
                    if (result.isCorrect)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        decoration: ShapeDecoration(
                          color: p.good.withValues(
                            alpha: p.isLight ? 0.12 : 0.18,
                          ),
                          shape: squircleShape(
                            radius: 13,
                            color: p.good.withValues(alpha: 0.45),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.circleCheck,
                              size: 18,
                              color: p.good,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '拼写完全正确 · 正在展开详解…',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.good,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      Container(
                        padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
                        decoration: ShapeDecoration(
                          color: p.insetFill,
                          shape: squircleShape(
                            radius: 14,
                            color: p.again.withValues(alpha: 0.35),
                            width: 0.9,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  LucideIcons.circleAlert,
                                  size: 15,
                                  color: p.again,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '拼写有偏差，已标出差异字母',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.again,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '你的拼写',
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textFaint,
                              ),
                            ),
                            const SizedBox(height: 3),
                            _SpellingDiffRichText(
                              cells: result.inputCells,
                              isStandardRow: false,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '标准拼写',
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textFaint,
                              ),
                            ),
                            const SizedBox(height: 3),
                            _SpellingDiffRichText(
                              cells: result.targetCells,
                              isStandardRow: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 11),
                      Row(
                        children: [
                          Expanded(
                            child: FluidPressable(
                              pressedScale: 0.96,
                              haptic: FluidHaptic.selection,
                              onTap: onRetry,
                              child: Container(
                                height: 44,
                                alignment: Alignment.center,
                                decoration: ShapeDecoration(
                                  color: p.insetFill,
                                  shape: squircleShape(
                                    radius: 13,
                                    color: p.outlineStrong,
                                    width: 1 / dpr,
                                  ),
                                ),
                                child: Text(
                                  '原地重拼',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: FluidPressable(
                              pressedScale: 0.96,
                              haptic: FluidHaptic.light,
                              onTap: onReveal,
                              child: Container(
                                height: 44,
                                alignment: Alignment.center,
                                decoration: ShapeDecoration(
                                  color: p.primarySoft,
                                  shape: squircleShape(
                                    radius: 13,
                                    color: p.primaryBorder,
                                    width: 1 / dpr,
                                  ),
                                ),
                                child: Text(
                                  '展开答案打分',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.primaryGlow,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ] else ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FluidPressable(
                        pressedScale: 0.95,
                        haptic: FluidHaptic.selection,
                        minHitSize: 38,
                        onTap: onReveal,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Text(
                            '想不起来？直接查看答案',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpellingDiffRichText extends StatelessWidget {
  const _SpellingDiffRichText({
    required this.cells,
    required this.isStandardRow,
  });

  final List<SpellingCharCell> cells;
  final bool isStandardRow;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (cells.isEmpty) {
      return Text(
        '（未输入）',
        style: TextStyle(fontSize: 15, color: p.textFaint),
      );
    }

    final spans = <InlineSpan>[];
    for (final cell in cells) {
      final Color color;
      final Color? bg;
      final FontWeight weight;
      final TextDecoration? decoration;
      if (!isStandardRow) {
        if (cell.status == SpellingCharStatus.correct) {
          color = p.good;
          bg = null;
          weight = FontWeight.w600;
          decoration = null;
        } else {
          color = p.again;
          bg = p.again.withValues(alpha: p.isLight ? 0.14 : 0.20);
          weight = FontWeight.w700;
          decoration = cell.status == SpellingCharStatus.extra
              ? TextDecoration.lineThrough
              : TextDecoration.underline;
        }
      } else {
        if (cell.status == SpellingCharStatus.correct) {
          color = p.textPrimary;
          bg = null;
          weight = FontWeight.w600;
          decoration = null;
        } else {
          color = p.primaryGlow;
          bg = p.primarySoft;
          weight = FontWeight.w700;
          decoration = null;
        }
      }
      spans.add(
        TextSpan(
          text: cell.char,
          style: TextStyle(
            fontSize: 19,
            height: 1.35,
            letterSpacing: 0.7,
            fontWeight: weight,
            color: color,
            backgroundColor: bg,
            decoration: decoration,
            decorationColor: color,
          ),
        ),
      );
    }

    return RichText(text: TextSpan(children: spans));
  }
}

class _MaskedSentenceText extends StatelessWidget {
  const _MaskedSentenceText({required this.sentence});

  final String sentence;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const blank = '______';
    final parts = sentence.split(blank);
    final baseStyle = TextStyle(
      fontSize: 14,
      height: 1.5,
      color: p.textPrimary,
    );
    if (parts.length == 1) {
      return Text(sentence, style: baseStyle);
    }
    final spans = <TextSpan>[];
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isNotEmpty) {
        spans.add(TextSpan(text: parts[i]));
      }
      if (i != parts.length - 1) {
        spans.add(
          TextSpan(
            text: ' ______ ',
            style: TextStyle(
              color: p.primaryGlow,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        );
      }
    }
    return RichText(
      text: TextSpan(style: baseStyle, children: spans),
    );
  }
}

class _ConsolidationBadge extends StatelessWidget {
  const _ConsolidationBadge({required this.consolidation});

  final ConsolidationProgress consolidation;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MomoPill(
      label: '巩固 ${consolidation.step + 1}/${consolidation.target}',
      color: p.hard,
      background: p.hard.withValues(alpha: p.isLight ? 0.14 : 0.18),
      borderColor: p.hard.withValues(alpha: p.isLight ? 0.30 : 0.38),
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      tabular: true,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    );
  }
}
