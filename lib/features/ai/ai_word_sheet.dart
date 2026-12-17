import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/services/audio_service.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../data/models/word.dart';
import '../../data/repositories/ai_word_selection_repository.dart';

Future<void> showAiWordSheet({
  required BuildContext context,
  required String spelling,
  Word? word,
}) {
  return showFluidGlassSheet<void>(
    context: context,
    builder: (_) => AiWordSheet(spelling: spelling, word: word),
  );
}

class AiWordSheet extends ConsumerStatefulWidget {
  const AiWordSheet({super.key, required this.spelling, this.word});

  final String spelling;
  final Word? word;

  @override
  ConsumerState<AiWordSheet> createState() => _AiWordSheetState();
}

class _AiWordSheetState extends ConsumerState<AiWordSheet> {
  bool _saving = false;

  Future<void> _markDifficult() async {
    final word = widget.word;
    if (word == null || _saving) return;
    setState(() => _saving = true);
    try {
      await AiWordSelectionRepository().markWordDifficult(word.id);
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已加入易错巩固'),
          duration: Duration(milliseconds: 1500),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('操作失败：$error'),
          duration: const Duration(milliseconds: 1800),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final word = widget.word;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.spelling,
                        style: TextStyle(
                          fontSize: 23,
                          height: 1.1,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      if (word != null && word.phonetic.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          word.phonetic,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (word != null)
                  FluidPressable(
                    pressedScale: 0.9,
                    haptic: FluidHaptic.selection,
                    minHitSize: 40,
                    onTap: () => unawaited(
                      AudioService.instance.speak(
                        word,
                        accent: ref.read(appSettingsProvider).accent,
                      ),
                    ),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: p.primarySoft,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.primaryBorder, width: 0.5),
                      ),
                      child: Icon(
                        LucideIcons.volume2,
                        size: 17,
                        color: p.primaryGlow,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (word == null)
              Text(
                '本地词库中未找到该词，可能已被删除或来自其他词书。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: p.textSecondary,
                ),
              )
            else ...[
              if (word.definitions.isNotEmpty)
                for (final definition in word.definitions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (definition.partOfSpeech.isNotEmpty) ...[
                          Text(
                            definition.partOfSpeech,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.primaryGlow,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            definition.meaning,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.5,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
              else
                Text(
                  '暂无释义',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              if (word.mnemonic.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                  decoration: BoxDecoration(
                    color: p.insetFill,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          LucideIcons.sparkles,
                          size: 14,
                          color: p.primaryGlow,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          word.mnemonic,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FluidPressable(
                pressedScale: 0.97,
                onTap: _saving ? null : _markDifficult,
                child: Container(
                  width: double.infinity,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.primaryBorder, width: 0.6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.flame, size: 15, color: p.warm),
                      const SizedBox(width: 6),
                      Text(
                        _saving ? '正在添加…' : '有点模糊 · 加入易错巩固',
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
          ],
        ),
      ),
    );
  }
}