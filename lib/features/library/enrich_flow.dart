import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../core/widgets/hairline.dart';
import '../../data/import/enrich_service.dart';
import '../../data/import/import_models.dart';
import '../../data/import/import_service.dart';
import '../../data/repositories/library_repository.dart';
import 'import_mapping_page.dart';

/// Shared end-to-end offline dictionary enricher launcher, callable from both
/// LibraryPage and ProfilePage.
Future<void> runOfflineEnrichFlow(BuildContext context, WidgetRef ref) async {
  void showSnack(String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(milliseconds: 2000)),
    );
  }

  final picked = await FilePicker.pickFile(
    dialogTitle: '选择离线补全词典（APKG / JSON / CSV / TSV）',
    type: FileType.any,
  );
  if (picked == null || !context.mounted) return;
  final lowerName = picked.name.toLowerCase();
  final supported =
      lowerName.endsWith('.csv') ||
      lowerName.endsWith('.tsv') ||
      lowerName.endsWith('.txt') ||
      lowerName.endsWith('.json') ||
      lowerName.endsWith('.apkg');
  if (!supported) {
    showSnack('不支持该文件类型，请选择 APKG / JSON / CSV / TSV。');
    return;
  }

  final isApkg = lowerName.endsWith('.apkg');
  final sourcePath = picked.path;
  Uint8List? bytes;
  if (!isApkg || sourcePath == null) {
    bytes = await picked.readAsBytes();
  }
  if (!context.mounted) return;

  const importService = ImportService();
  showFluidGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _EnrichBusyDialog(message: '正在解析补全词典源…'),
  );

  ImportPreview preview;
  try {
    preview = isApkg && sourcePath != null
        ? await importService.buildPreview(
            sourcePath: sourcePath,
            fileName: picked.name,
          )
        : await importService.buildPreview(bytes: bytes, fileName: picked.name);
  } catch (error) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    showSnack('词典解析失败：$error');
    return;
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();

  final snapshot =
      ref.read(librarySnapshotProvider).asData?.value ?? LibrarySnapshot.empty;
  final config = await Navigator.of(context).push<EnrichMappingResult>(
    MaterialPageRoute(
      builder: (_) => ImportMappingPage(
        preview: preview,
        isEnrichMode: true,
        decks: snapshot.decks,
        initialDeckId: snapshot.activeDeckId,
      ),
    ),
  );
  if (config == null || !context.mounted) {
    await importService.cleanup(preview);
    return;
  }

  final progress = ValueNotifier<double>(0.05);
  showFluidGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _EnrichProgressDialog(progress: progress),
  );

  try {
    final sourceWords = await importService.parseWords(
      bytes: bytes,
      fileName: picked.name,
      preview: preview,
      mapping: config.mapping,
      options: ImportOptions(
        maxExamplesPerWord: 5,
        extractDualAudio: preview.hasEmbeddedAudio,
        extractEtymologyMnemonic: true,
      ),
      onProgress: (value, _) {
        progress.value = (0.05 + value * 0.10).clamp(0.05, 0.15);
      },
    );
    progress.value = 0.14;
    const enrichService = EnrichService();
    final result = await enrichService.enrichFromWords(
      sourceWords: sourceWords,
      targetFields: config.mapping.values
          .where((f) => f != ImportField.ignore && f != ImportField.word)
          .toSet(),
      strategy: config.strategy,
      deckId: config.targetDeckId,
      mediaPaths: preview.mediaPaths,
      onProgress: (value) => progress.value = value,
    );
    await Future<void>.delayed(const Duration(milliseconds: 160));
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    ref.invalidate(librarySnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();

    await showFluidGlassDialog<void>(
      context: context,
      builder: (_) => _EnrichSummaryDialog(result: result),
    );
  } catch (error) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    showSnack('词条补全失败：$error');
  } finally {
    await importService.cleanup(preview);
    progress.dispose();
  }
}

class _EnrichBusyDialog extends StatelessWidget {
  const _EnrichBusyDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: p.primaryGlow,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            message,
            style: TextStyle(fontSize: 14, height: 1.45, color: p.textPrimary),
          ),
        ),
      ],
    );
  }
}

class _EnrichProgressDialog extends StatelessWidget {
  const _EnrichProgressDialog({required this.progress});

  final ValueNotifier<double> progress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '正在智能补全词条',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 14),
        ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (context, value, _) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: value.clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: p.trackBg,
                    color: p.primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${(value * 100).round()}% · 后台 Isolate 匹配并写入本地词库',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.textSecondary,
                    fontFeatures: MomoTypography.tabular,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _EnrichSummaryDialog extends StatelessWidget {
  const _EnrichSummaryDialog({required this.result});

  final EnrichResult result;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final rows = <(String, int)>[
      ('源词典总条目', result.sourceTotal),
      ('成功匹配词数', result.matchedWords),
      ('实际更新词数', result.updatedWords),
      if (result.enrichedMnemonics > 0) ('补全助记', result.enrichedMnemonics),
      if (result.enrichedExamples > 0) ('补全例句', result.enrichedExamples),
      if (result.enrichedPhonetics > 0) ('补全音标', result.enrichedPhonetics),
      if (result.enrichedDefinitions > 0) ('补全释义', result.enrichedDefinitions),
      if (result.enrichedForms > 0) ('补全词形', result.enrichedForms),
      if (result.enrichedAudio > 0) ('关联音频', result.enrichedAudio),
      if (result.enrichedTags > 0) ('补全标签', result.enrichedTags),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(LucideIcons.circleCheck, size: 20, color: p.primaryGlow),
            const SizedBox(width: 8),
            Text(
              '离线补全完成',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < rows.length; i++) ...[
          if (i == 3) ...[
            const SizedBox(height: 6),
            const Hairline(),
            const SizedBox(height: 6),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3.5),
            child: Row(
              children: [
                Text(
                  rows[i].$1,
                  style: TextStyle(fontSize: 13.5, color: p.textSecondary),
                ),
                const Spacer(),
                Text(
                  '${rows[i].$2}',
                  style: MomoTypography.number(
                    15,
                    color: i < 3 ? p.primaryGlow : p.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (result.protectedCustomMnemonics > 0) ...[
          const SizedBox(height: 10),
          Text(
            '已自动保护 ${result.protectedCustomMnemonics} 条用户手写助记未被覆盖。',
            style: TextStyle(
              fontSize: 11.5,
              color: p.textSecondary,
              fontFeatures: MomoTypography.tabular,
            ),
          ),
        ],
        const SizedBox(height: 16),
        FluidPressable(
          pressedScale: 0.96,
          onTap: () => Navigator.of(context).pop(),
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: p.primary,
              shape: squircleShape(radius: 13),
            ),
            child: Text(
              '完成',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: p.onPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
