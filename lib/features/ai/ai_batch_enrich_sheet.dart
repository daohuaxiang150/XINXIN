import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/providers/ai_providers.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../data/ai/ai_batch_enrich_service.dart';
import '../../data/repositories/library_repository.dart';
import '../profile/ai_settings_page.dart';

Future<void> showAiBatchEnrichSheet({
  required BuildContext context,
  required DeckSummary deck,
}) {
  return showFluidGlassSheet<void>(
    context: context,
    builder: (_) => AiBatchEnrichSheet(deck: deck),
  );
}

class AiBatchEnrichSheet extends ConsumerStatefulWidget {
  const AiBatchEnrichSheet({super.key, required this.deck});

  final DeckSummary deck;

  @override
  ConsumerState<AiBatchEnrichSheet> createState() =>
      _AiBatchEnrichSheetState();
}

class _AiBatchEnrichSheetState extends ConsumerState<AiBatchEnrichSheet> {
  final AiBatchEnrichService _service = AiBatchEnrichService();
  int _batchSize = 10;
  bool _fillMnemonic = true;
  bool _fillExamples = true;
  int _eligible = 0;
  bool _loading = true;
  bool _running = false;
  bool _paused = false;
  AiBatchEnrichControl? _control;
  AiBatchEnrichProgress? _progress;
  AiBatchEnrichResult? _result;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshEligible());
  }

  Future<void> _refreshEligible() async {
    setState(() => _loading = true);
    final count = await _service.countEligible(
      deckId: widget.deck.id,
      fillMnemonic: _fillMnemonic,
      fillExamples: _fillExamples,
    );
    if (!mounted) return;
    setState(() {
      _eligible = count;
      _loading = false;
    });
  }

  void _toggleMnemonic() {
    HapticFeedback.selectionClick();
    setState(() => _fillMnemonic = !_fillMnemonic);
    unawaited(_refreshEligible());
  }

  void _toggleExamples() {
    HapticFeedback.selectionClick();
    setState(() => _fillExamples = !_fillExamples);
    unawaited(_refreshEligible());
  }

  Future<void> _start() async {
    if (_running) return;
    if (!_fillMnemonic && !_fillExamples) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请至少选择一种补全内容'),
          duration: Duration(milliseconds: 1500),
        ),
      );
      return;
    }
    if (_eligible == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('当前词书没有需要补全的词'),
          duration: Duration(milliseconds: 1500),
        ),
      );
      return;
    }

    final config = await ref.read(aiConfigProvider.future);
    if (!mounted) return;
    if (!config.isConfigured) {
      final go = await showFluidGlassDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final p = dialogContext.palette;
          return Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI 助手未配置',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '前往配置 Base URL、API Key 与模型后再使用批量补全。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: Text(
                        '取消',
                        style: TextStyle(color: p.textSecondary),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: Text(
                        '去配置',
                        style: TextStyle(
                          color: p.primaryGlow,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
      if (go == true && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
        );
      }
      return;
    }

    final control = AiBatchEnrichControl();
    setState(() {
      _control = control;
      _running = true;
      _paused = false;
      _progress = null;
      _result = null;
    });
    final result = await _service.run(
      config: config,
      options: AiBatchEnrichOptions(
        deckId: widget.deck.id,
        batchSize: _batchSize,
        fillMnemonic: _fillMnemonic,
        fillExamples: _fillExamples,
      ),
      control: control,
      onProgress: (progress) {
        if (!mounted) return;
        setState(() => _progress = progress);
      },
    );
    if (!mounted) return;
    setState(() {
      _running = false;
      _result = result;
    });
    if (result.updated > 0) {
      ref.invalidate(librarySnapshotProvider);
      ref.read(dataRevisionProvider.notifier).bump();
      unawaited(_refreshEligible());
    }
  }

  void _togglePause() {
    final control = _control;
    if (control == null || !_running) return;
    HapticFeedback.selectionClick();
    setState(() {
      _paused = !_paused;
      if (_paused) {
        control.pause();
      } else {
        control.resume();
      }
    });
  }

  void _cancel() {
    final control = _control;
    if (control == null) return;
    HapticFeedback.lightImpact();
    control.cancel();
    setState(() => _paused = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 12),
            Text(
              'AI 批量补全',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.deck.name} · 仅补空缺，绝不覆盖你手写的助记',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: p.textSecondary),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
              decoration: BoxDecoration(
                color: p.insetFill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _loading
                    ? '正在统计待补全词数…'
                    : '待补全 $_eligible 词（缺助记或例句）',
                style: TextStyle(
                  fontSize: 11,
                  color: p.textSecondary,
                  fontFeatures: MomoTypography.tabular,
                ),
              ),
            ),
            if (!_running) ...[
              const SizedBox(height: 16),
              Text(
                '每次处理',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 7,
                children: [
                  for (final size in const [10, 20, 50])
                    _OptionChip(
                      label: '$size 词',
                      selected: _batchSize == size,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _batchSize = size);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _ToggleRow(
                      label: '补全助记',
                      value: _fillMnemonic,
                      onTap: _toggleMnemonic,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ToggleRow(
                      label: '补全例句',
                      value: _fillExamples,
                      onTap: _toggleExamples,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FluidPressable(
                pressedScale: 0.97,
                onTap: _start,
                child: Container(
                  width: double.infinity,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.sparkles,
                        size: 16,
                        color: p.onPrimary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '开始补全',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: _progress?.fraction ?? 0,
                minHeight: 5,
                borderRadius: BorderRadius.circular(999),
                backgroundColor: p.insetFill,
                color: p.primary,
              ),
              const SizedBox(height: 9),
              Text(
                _progress == null
                    ? '准备中…'
                    : '${_progress!.completed}/${_progress!.total} · ${_progress!.currentWord}'
                          '${_paused ? ' · 已暂停' : ''}',
                style: TextStyle(
                  fontSize: 11,
                  color: p.textSecondary,
                  fontFeatures: MomoTypography.tabular,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FluidPressable(
                      pressedScale: 0.95,
                      onTap: _togglePause,
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.primarySoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: p.primaryBorder,
                            width: 0.6,
                          ),
                        ),
                        child: Text(
                          _paused ? '继续' : '暂停',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.primaryGlow,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FluidPressable(
                      pressedScale: 0.95,
                      onTap: _cancel,
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.insetFill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.outline, width: 0.6),
                        ),
                        child: Text(
                          '取消',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                decoration: BoxDecoration(
                  color: p.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.primaryBorder, width: 0.5),
                ),
                child: Text(
                  _result!.cancelled
                      ? '已取消：处理 ${_result!.processed} 词，更新 ${_result!.updated} 词，失败 ${_result!.failed} 词'
                      : '完成：处理 ${_result!.processed} 词，更新 ${_result!.updated} 词，失败 ${_result!.failed} 词',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: p.primaryGlow,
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

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.94,
      haptic: FluidHaptic.selection,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? p.primarySoft : p.insetFill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? p.primaryBorder : p.outline,
            width: 0.6,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.primaryGlow : p.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final bool value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.96,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 8, 11, 8),
        decoration: BoxDecoration(
          color: value ? p.primarySoft : p.insetFill,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: value ? p.primaryBorder : p.outline,
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Icon(
              value ? LucideIcons.circleCheck : LucideIcons.circle,
              size: 14,
              color: value ? p.primaryGlow : p.textFaint,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: value ? FontWeight.w600 : FontWeight.w500,
                color: value ? p.primaryGlow : p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}