import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/services/audio_service.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../core/widgets/hairline.dart';
import '../../core/widgets/pill_tag.dart';
import '../../data/models/word.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/review_repository.dart';
import '../review/mnemonic_editor_sheet.dart';
import '../review/word_memory_profile_sheet.dart';

/// Opens the Liquid Glass word detail sheet from global search results.
/// Returns `true` if the word's plan status or mnemonic was modified.
Future<bool?> showWordDetailSheet({
  required BuildContext context,
  required WordSearchHit hit,
}) {
  return showFluidGlassSheet<bool>(
    context: context,
    builder: (_) => _WordDetailSheet(hit: hit),
  );
}

class _WordDetailSheet extends ConsumerStatefulWidget {
  const _WordDetailSheet({required this.hit});

  final WordSearchHit hit;

  @override
  ConsumerState<_WordDetailSheet> createState() => _WordDetailSheetState();
}

class _WordDetailSheetState extends ConsumerState<_WordDetailSheet> {
  final LibraryRepository _libraryRepo = LibraryRepository();
  final ReviewRepository _reviewRepo = ReviewRepository();

  late Word _word = widget.hit.word;
  bool _dirty = false;
  bool _busy = false;
  ReviewQueueItem? _queueItem;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMemoryItem());
  }

  Future<void> _loadMemoryItem() async {
    final loaded = await _reviewRepo.loadQueueItemByWordId(_word.id);
    if (!mounted) return;
    setState(() {
      _queueItem = loaded;
      if (loaded != null) _word = loaded.word;
    });
  }

  Future<void> _speakWord() async {
    final accent = ref.read(appSettingsProvider).accent;
    await AudioService.instance.speak(_word, accent: accent);
  }

  Future<void> _speakExample(int index) async {
    final accent = ref.read(appSettingsProvider).accent;
    await AudioService.instance.speakExample(
      _word.examples[index],
      wordId: _word.id,
      exampleIndex: index,
      accent: accent,
    );
  }

  Future<void> _toggleSelected() async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = !_word.selected;
    await _libraryRepo.setWordSelected(_word.id, next);
    if (!mounted) return;
    setState(() {
      _word = _word.copyWith(selected: next);
      _dirty = true;
      _busy = false;
    });
    ref.invalidate(librarySnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
  }

  Future<void> _editMnemonic() async {
    final edited = await showMnemonicEditorSheet(context: context, word: _word);
    if (edited == null || !mounted) return;
    await _libraryRepo.updateWordMnemonic(
      wordId: _word.id,
      mnemonic: edited.content,
      mnemonicTag: edited.tag,
    );
    if (!mounted) return;
    setState(() {
      _word = _word.copyWith(
        mnemonic: edited.content,
        mnemonicTag: edited.tag,
        mnemonicCustom: edited.content.isNotEmpty,
      );
      _dirty = true;
    });
    ref.read(dataRevisionProvider.notifier).bump();
  }

  Future<void> _openMemoryProfile() async {
    final item =
        _queueItem ?? await _reviewRepo.loadQueueItemByWordId(_word.id);
    if (item == null || !mounted) return;
    final desired = ref.read(appSettingsProvider).desiredRetention;
    final profile = _reviewRepo.inspectCard(item, desiredRetention: desired);
    await showWordMemoryProfileSheet(
      context: context,
      word: _word,
      profile: profile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    const innerRadius = MomoRadius.sheetInner;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_dirty);
      },
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              18,
              10,
              18,
              math.max(16, bottomPad + 6),
            ),
            child: ValueListenableBuilder<AudioPlaybackState>(
              valueListenable: AudioService.instance.playbackState,
              builder: (context, audioState, _) {
                final playingWord = audioState.isWord(_word.id);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const FluidSheetGrabber(),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _word.spelling,
                                style: TextStyle(
                                  fontSize: 28,
                                  height: 1.12,
                                  fontWeight: FontWeight.w600,
                                  color: p.primaryGlow,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Wrap(
                                spacing: 7,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  FluidPressable(
                                    pressedScale: 0.94,
                                    haptic: FluidHaptic.selection,
                                    minHitSize: 38,
                                    onTap: () => unawaited(_speakWord()),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5.5,
                                      ),
                                      decoration: ShapeDecoration(
                                        color: playingWord
                                            ? p.primarySoft
                                            : p.insetFill,
                                        shape: StadiumBorder(
                                          side: BorderSide(
                                            color: playingWord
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
                                            playingWord
                                                ? LucideIcons.audioLines
                                                : LucideIcons.volume2,
                                            size: 14.5,
                                            color: p.primaryGlow,
                                          ),
                                          if (_word.phonetic.isNotEmpty) ...[
                                            const SizedBox(width: 6),
                                            Text(
                                              _word.phonetic,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (widget.hit.deckName.isNotEmpty)
                                    MomoPill(
                                      label: widget.hit.deckName,
                                      color: p.textSecondary,
                                      background: p.insetFill,
                                      borderColor: p.outline,
                                      fontSize: 11,
                                    ),
                                  if (_word.category.isNotEmpty ||
                                      _word.unit.isNotEmpty)
                                    MomoPill(
                                      label: [
                                        if (_word.category.isNotEmpty)
                                          _word.category,
                                        if (_word.unit.isNotEmpty) _word.unit,
                                      ].join(' · '),
                                      color: p.primaryGlow,
                                      background: p.primarySoft,
                                      borderColor: p.primaryBorder,
                                      fontSize: 11,
                                    ),
                                  if (widget.hit.isDifficult)
                                    MomoPill(
                                      label: '易错词',
                                      color: p.warm,
                                      background: p.warm.withValues(
                                        alpha: p.isLight ? 0.12 : 0.18,
                                      ),
                                      borderColor: p.warm.withValues(
                                        alpha: 0.32,
                                      ),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FluidPressable(
                          pressedScale: 0.9,
                          haptic: FluidHaptic.selection,
                          minHitSize: 44,
                          onTap: () => Navigator.of(context).pop(_dirty),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: p.insetFill,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: p.outline,
                                width: 0.8 / dpr,
                              ),
                            ),
                            child: Icon(
                              LucideIcons.x,
                              size: 16,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FluidPressable(
                            pressedScale: 0.96,
                            haptic: FluidHaptic.light,
                            onTap: _busy ? null : _toggleSelected,
                            child: Container(
                              height: 44,
                              alignment: Alignment.center,
                              decoration: ShapeDecoration(
                                color: _word.selected
                                    ? p.insetFill
                                    : p.primary,
                                shape: squircleShape(
                                  radius: innerRadius,
                                  color: _word.selected
                                      ? p.outlineStrong
                                      : Colors.transparent,
                                  width: _word.selected ? 1 / dpr : 0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _word.selected
                                        ? LucideIcons.circleMinus
                                        : LucideIcons.circlePlus,
                                    size: 15,
                                    color: _word.selected
                                        ? p.textSecondary
                                        : p.onPrimary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _word.selected ? '移出学习计划' : '加入学习计划',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: _word.selected
                                          ? p.textPrimary
                                          : p.onPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        FluidPressable(
                          pressedScale: 0.95,
                          haptic: FluidHaptic.selection,
                          onTap: _openMemoryProfile,
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            alignment: Alignment.center,
                            decoration: ShapeDecoration(
                              color: p.primarySoft,
                              shape: squircleShape(
                                radius: innerRadius,
                                color: p.primaryBorder,
                                width: 1 / dpr,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.activity,
                                  size: 15,
                                  color: p.primaryGlow,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'FSRS-7',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.primaryGlow,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _DetailSectionBox(
                      title: '释义',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < _word.definitions.length; i++) ...[
                            if (i != 0) const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                if (_word.definitions[i].partOfSpeech.isNotEmpty) ...[
                                  MomoPill(
                                    label: _word.definitions[i].partOfSpeech,
                                    color: p.primaryGlow,
                                    background: p.primarySoft,
                                    borderColor: p.primaryBorder,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: Text(
                                    _word.definitions[i].meaning,
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      height: 1.45,
                                      fontWeight: FontWeight.w500,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _DetailSectionBox(
                      title: _word.mnemonicTag.isEmpty
                          ? '助记'
                          : '助记 · ${_word.mnemonicTag}',
                      trailing: FluidPressable(
                        pressedScale: 0.92,
                        haptic: FluidHaptic.selection,
                        minHitSize: 36,
                        onTap: _editMnemonic,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.pencil,
                              size: 13.5,
                              color: p.primaryGlow,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _word.mnemonic.isEmpty ? '添加' : '编辑',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.primaryGlow,
                              ),
                            ),
                          ],
                        ),
                      ),
                      child: Text(
                        _word.mnemonic.isEmpty
                            ? '尚未添加助记，点击右上角写下你的记忆窍门。'
                            : _word.mnemonic,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: _word.mnemonic.isEmpty
                              ? p.textFaint
                              : p.textPrimary,
                        ),
                      ),
                    ),
                    if (_word.examples.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _DetailSectionBox(
                        title: '例句 · 点击朗读',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < _word.examples.length; i++) ...[
                              if (i != 0) ...[
                                const SizedBox(height: 10),
                                const Hairline(),
                                const SizedBox(height: 10),
                              ],
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => unawaited(_speakExample(i)),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _word.examples[i].en,
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              height: 1.5,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          if (_word.examples[i].zh.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              _word.examples[i].zh,
                                              style: TextStyle(
                                                fontSize: 13,
                                                height: 1.45,
                                                color: p.textSecondary,
                                              ),
                                            ),
                                          ],
                                          if (_word.examples[i].source != null &&
                                              _word
                                                  .examples[i]
                                                  .source!
                                                  .isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              _word.examples[i].source!,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: p.textFaint,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FluidPressable(
                                    pressedScale: 0.9,
                                    haptic: FluidHaptic.selection,
                                    minHitSize: 38,
                                    onTap: () => unawaited(_speakExample(i)),
                                    child: Icon(
                                      audioState.isExample(_word.id, i)
                                          ? LucideIcons.audioLines
                                          : LucideIcons.volume2,
                                      size: 16,
                                      color: audioState.isExample(_word.id, i)
                                          ? p.primaryGlow
                                          : p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (_word.forms.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _DetailSectionBox(
                        title: '词形变化与派生',
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final form in _word.forms)
                              MomoPill(
                                label: form,
                                color: p.textSecondary,
                                background: p.surface,
                                borderColor: p.outline,
                                fontSize: 11,
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (_word.tags.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _DetailSectionBox(
                        title: '标签与词频',
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final tag in _word.tags)
                              MomoPill(
                                label: tag,
                                color: tag.startsWith('真题')
                                    ? p.warm
                                    : p.primaryGlow,
                                background: tag.startsWith('真题')
                                    ? p.warm.withValues(alpha: 0.14)
                                    : p.primarySoft,
                                borderColor: tag.startsWith('真题')
                                    ? p.warm.withValues(alpha: 0.34)
                                    : p.primaryBorder,
                                fontSize: 11,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailSectionBox extends StatelessWidget {
  const _DetailSectionBox({
    required this.title,
    this.trailing,
    required this.child,
  });

  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: ShapeDecoration(
        color: p.insetFill,
        shape: squircleShape(
          radius: MomoRadius.sheetInner,
          color: p.outline,
          width: 0.8 / dpr,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const Spacer(),
              ?trailing,
            ],
          ),
          const SizedBox(height: 9),
          child,
        ],
      ),
    );
  }
}
