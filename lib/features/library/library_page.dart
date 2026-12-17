import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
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
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/import/import_models.dart';
import '../../data/import/import_service.dart';
import '../../data/models/word.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/stats_repository.dart';
import '../ai/ai_batch_enrich_sheet.dart';
import '../ai/ai_context_reading_page.dart';
import '../review/memory_mode_sheet.dart';
import 'deck_units_page.dart';
import 'enrich_flow.dart';
import 'import_mapping_page.dart';
import 'word_detail_sheet.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage>
    with AutomaticKeepAliveClientMixin<LibraryPage> {
  @override
  bool get wantKeepAlive => true;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1800),
      ),
    );
  }

  Future<void> _pickMemoryMode() async {
    HapticFeedback.selectionClick();
    final current = ref.read(appSettingsProvider).memoryMode;
    final picked = await showMemoryModeSheet(
      context: context,
      current: current,
    );
    if (picked == null || !mounted) return;
    ref.read(appSettingsProvider.notifier).setMemoryMode(picked);
  }

  Future<void> _editDailyGoal() async {
    final settings = ref.read(appSettingsProvider);
    final snapshot =
        ref.read(librarySnapshotProvider).asData?.value ??
        LibrarySnapshot.empty;
    final value = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DailyGoalSheet(
        current: settings.dailyGoal,
        due: snapshot.due,
        newSelected: snapshot.newSelected,
        unselected: snapshot.unselected,
      ),
    );
    if (value == null || !mounted) return;
    ref.read(appSettingsProvider.notifier).setDailyGoal(value);
    await LibraryRepository().rebalanceForDailyGoal(
      value,
      deckId: snapshot.activeDeckId,
    );
    ref.invalidate(librarySnapshotProvider);
    ref.invalidate(statsSnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    _showSnack('每日学习量已调整为 $value 词');
  }

  void _openWordPicker() {
    final settings = ref.read(appSettingsProvider);
    final snapshot =
        ref.read(librarySnapshotProvider).asData?.value ??
        LibrarySnapshot.empty;
    final remaining = math.max(
      0,
      settings.dailyGoal - snapshot.due - snapshot.newSelected,
    );
    HapticFeedback.lightImpact();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _WordPickerSheet(
        remaining: remaining,
        unselected: snapshot.unselected,
        onAuto: () async {
          Navigator.of(sheetContext).pop();
          await _autoSelect(remaining);
        },
        onManual: () async {
          Navigator.of(sheetContext).pop();
          await _manualSelect();
        },
      ),
    );
  }

  Future<void> _autoSelect(int count) async {
    final snapshot =
        ref.read(librarySnapshotProvider).asData?.value ??
        LibrarySnapshot.empty;
    final target = math.min(count, snapshot.unselected);
    if (target <= 0) {
      _showSnack('当前没有可加入的新词');
      return;
    }
    final added = await LibraryRepository().autoSelect(
      count: target,
      deckId: snapshot.activeDeckId,
    );
    ref.invalidate(librarySnapshotProvider);
    ref.invalidate(statsSnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    _showSnack('已加入 $added 个新词');
  }

  Future<void> _manualSelect() async {
    final snapshot =
        ref.read(librarySnapshotProvider).asData?.value ??
        LibrarySnapshot.empty;
    final words = await LibraryRepository().loadUnselectedWords(
      deckId: snapshot.activeDeckId,
    );
    if (!mounted) return;
    if (words.isEmpty) {
      _showSnack('词库中没有未选单词');
      return;
    }
    final selected = await showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ManualWordPickerSheet(words: words),
    );
    if (selected == null || selected.isEmpty) return;
    final changed = await LibraryRepository().selectWords(selected.toList());
    ref.invalidate(librarySnapshotProvider);
    ref.invalidate(statsSnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    _showSnack('已加入 $changed 个新词');
  }

  Future<void> _openGlobalSearch() async {
    HapticFeedback.selectionClick();
    await showFluidGlassSheet<void>(
      context: context,
      builder: (_) => const _GlobalSearchSheet(),
    );
  }

  void _startDifficultPractice(int count) {
    HapticFeedback.lightImpact();
    if (count <= 0) {
      _showSnack('当前暂无易错词，继续保持！');
      return;
    }
    ref.read(reviewSessionModeProvider.notifier).enterDifficult();
    ref.read(selectedTabProvider.notifier).select(0);
  }

  Future<void> _openDeckUnits(DeckSummary deck) async {
    HapticFeedback.selectionClick();
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => DeckUnitsPage(deck: deck)),
    );
    if (changed == true && mounted) {
      ref.invalidate(librarySnapshotProvider);
      ref.invalidate(statsSnapshotProvider);
    }
  }

  Future<void> _openDeckActions(DeckSummary deck) async {
    HapticFeedback.selectionClick();
    final activeDeckId = ref.read(appSettingsProvider).activeDeckId;
    final action = await showFluidGlassSheet<String>(
      context: context,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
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
                Text(
                  deck.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '共 ${deck.total} 词 · 已选 ${deck.selected} · 已学 ${deck.learned}'
                  '${deck.unitCount > 0 ? ' · ${deck.categoryCount} 分类 / ${deck.unitCount} 单元' : ''}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: p.textSecondary,
                    fontFeatures: MomoTypography.tabular,
                  ),
                ),
                const SizedBox(height: 14),
                _SheetActionItem(
                  icon: LucideIcons.folderTree,
                  label: '查看分类与单元',
                  onTap: () => Navigator.of(sheetCtx).pop('units'),
                ),
                if (activeDeckId != deck.id)
                  _SheetActionItem(
                    icon: LucideIcons.bookOpenCheck,
                    label: '设为当前在学词书',
                    onTap: () => Navigator.of(sheetCtx).pop('activate'),
                  ),
                _SheetActionItem(
                  icon: LucideIcons.sparkles,
                  label: 'AI 批量补全',
                  onTap: () => Navigator.of(sheetCtx).pop('ai_enrich'),
                ),
                _SheetActionItem(
                  icon: LucideIcons.pencil,
                  label: '重命名词书',
                  onTap: () => Navigator.of(sheetCtx).pop('rename'),
                ),
                _SheetActionItem(
                  icon: LucideIcons.trash2,
                  label: '删除词书',
                  destructive: true,
                  onTap: () => Navigator.of(sheetCtx).pop('delete'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (action == null || !mounted) return;
    if (action == 'units') {
      await _openDeckUnits(deck);
    } else if (action == 'activate') {
      ref.read(appSettingsProvider.notifier).setActiveDeckId(deck.id);
      ref.invalidate(librarySnapshotProvider);
      _showSnack('已切换至「${deck.name}」');
    } else if (action == 'ai_enrich') {
      await showAiBatchEnrichSheet(context: context, deck: deck);
      if (!mounted) return;
      ref.invalidate(librarySnapshotProvider);
      ref.read(dataRevisionProvider.notifier).bump();
    } else if (action == 'rename') {
      await _renameDeck(deck);
    } else if (action == 'delete') {
      await _deleteDeck(deck);
    }
  }

  Future<void> _renameDeck(DeckSummary deck) async {
    final controller = TextEditingController(text: deck.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (dialogCtx) {
        final p = dialogCtx.palette;
        return AlertDialog(
          backgroundColor: p.sheet,
          title: Text(
            '重命名词书',
            style: TextStyle(fontSize: 17, color: p.textPrimary),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: TextStyle(color: p.textPrimary),
            decoration: InputDecoration(
              hintText: '输入新名称',
              hintStyle: TextStyle(color: p.textFaint),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: Text('取消', style: TextStyle(color: p.textSecondary)),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogCtx).pop(controller.text.trim()),
              child: Text('保存', style: TextStyle(color: p.primaryGlow)),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (newName == null || newName.isEmpty || !mounted) return;
    await LibraryRepository().renameDeck(deck.id, newName);
    ref.invalidate(librarySnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    _showSnack('已重命名为「$newName」');
  }

  Future<void> _deleteDeck(DeckSummary deck) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final p = dialogCtx.palette;
        return AlertDialog(
          backgroundColor: p.sheet,
          title: Text(
            '删除词书',
            style: TextStyle(fontSize: 17, color: p.textPrimary),
          ),
          content: Text(
            '确定删除「${deck.name}」（共 ${deck.total} 词）及其复习记录吗？此操作无法撤销。',
            style: TextStyle(fontSize: 13, color: p.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: Text('取消', style: TextStyle(color: p.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: Text('删除', style: TextStyle(color: p.again)),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final activeDeckId = ref.read(appSettingsProvider).activeDeckId;
    await LibraryRepository().deleteDeck(deck.id);
    if (activeDeckId == deck.id) {
      ref.read(appSettingsProvider.notifier).setActiveDeckId(null);
    }
    ref.invalidate(librarySnapshotProvider);
    ref.invalidate(statsSnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    _showSnack('已删除「${deck.name}」');
  }

  Future<void> _importFile() async {
    HapticFeedback.lightImpact();
    final picked = await FilePicker.pickFile(
      dialogTitle: '选择词库文件（CSV / TSV / JSON / APKG）',
      type: FileType.any,
    );
    if (picked == null) return;
    final lowerName = picked.name.toLowerCase();
    final supported =
        lowerName.endsWith('.csv') ||
        lowerName.endsWith('.tsv') ||
        lowerName.endsWith('.txt') ||
        lowerName.endsWith('.json') ||
        lowerName.endsWith('.apkg');
    if (!supported) {
      _showSnack('不支持该文件类型，请选择 CSV / TSV / JSON / APKG。');
      return;
    }

    final isApkg = lowerName.endsWith('.apkg');
    final sourcePath = picked.path;
    Uint8List? bytes;
    if (!isApkg || sourcePath == null) {
      bytes = await picked.readAsBytes();
    }
    if (!mounted) return;
    final isLargeApkg =
        isApkg && ((picked.lengthSync() ?? 0) > 50 * 1024 * 1024);

    const service = ImportService();
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ImportBusyDialog(
        message: isLargeApkg ? '正在流式解压 Anki 数据库索引…' : '正在解析词库文件…',
      ),
    );
    ImportPreview preview;
    try {
      preview = isApkg && sourcePath != null
          ? await service.buildPreview(
              sourcePath: sourcePath,
              fileName: picked.name,
            )
          : await service.buildPreview(bytes: bytes, fileName: picked.name);
    } catch (error) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      _showSnack('解析失败：$error');
      return;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    final snapshot =
        ref.read(librarySnapshotProvider).asData?.value ??
        LibrarySnapshot.empty;
    final mappingResult = await Navigator.of(context).push<ImportMappingResult>(
      MaterialPageRoute(
        builder: (_) => ImportMappingPage(
          preview: preview,
          decks: snapshot.decks,
          initialDeckId: snapshot.activeDeckId,
        ),
      ),
    );
    if (mappingResult == null) {
      await service.cleanup(preview);
      return;
    }
    if (!mounted) return;

    final progress = ValueNotifier<double>(0.02);
    final stage = ValueNotifier<String>('正在准备导入…');
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ImportProgressDialog(progress: progress, stage: stage),
    );
    try {
      final words = await service.parseWords(
        bytes: bytes,
        fileName: picked.name,
        preview: preview,
        mapping: mappingResult.mapping,
        options: mappingResult.options,
        onProgress: (ratio, text) {
          progress.value = (ratio * 0.85).clamp(0.02, 0.85);
          stage.value = text;
        },
      );
      if (words.isEmpty) {
        throw const ImportException('没有解析到有效单词。');
      }

      final repository = LibraryRepository();
      int? targetDeckId = snapshot.activeDeckId;
      if (mappingResult.options.createNewDeck) {
        final deckName =
            mappingResult.options.deckName ?? preview.deckName ?? picked.name;
        targetDeckId = await repository.createDeck(deckName);
      }

      var imported = 0;
      const chunkSize = 250;
      for (var index = 0; index < words.length; index += chunkSize) {
        final end = math.min(index + chunkSize, words.length);
        final chunk = words.sublist(index, end);
        stage.value = '正在写入本地 SQLite（$end / ${words.length}）…';
        imported += await repository.importWords(
          chunk,
          deckId: targetDeckId,
          autoSelectFirst: index == 0 && mappingResult.options.createNewDeck,
        );
        progress.value = 0.85 + 0.15 * (end / words.length);
      }

      if (mappingResult.options.createNewDeck && targetDeckId != null) {
        ref.read(appSettingsProvider.notifier).setActiveDeckId(targetDeckId);
      }
      await Future<void>.delayed(const Duration(milliseconds: 160));
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      ref.invalidate(librarySnapshotProvider);
      ref.invalidate(statsSnapshotProvider);
      ref.read(dataRevisionProvider.notifier).bump();
      _showSnack('导入完成，新增 $imported 个单词');
    } catch (error) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      _showSnack('导入失败：$error');
    } finally {
      await service.cleanup(preview);
      progress.dispose();
      stage.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = context.palette;
    final settings = ref.watch(appSettingsProvider);
    final snapshot =
        ref.watch(librarySnapshotProvider).asData?.value ??
        LibrarySnapshot.empty;
    final newToSelect = math.max(
      0,
      settings.dailyGoal - snapshot.due - snapshot.newSelected,
    );
    final DeckSummary? currentDeck = snapshot.activeDeckId != null
        ? snapshot.decks
              .where((d) => d.id == snapshot.activeDeckId)
              .firstOrNull
        : (snapshot.decks.length == 1 ? snapshot.decks.first : null);

    return ColoredBox(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _LibraryHeader(
                    onImport: _importFile,
                    onEnrich: () => unawaited(runOfflineEnrichFlow(context, ref)),
                    onAiReading: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AiContextReadingPage(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  _SearchBar(onTap: _openGlobalSearch),
                  const SizedBox(height: 12),
                  _OverviewRow(
                    dailyGoal: settings.dailyGoal,
                    memoryModeLabel: settings.memoryMode.label,
                    onPickMode: _pickMemoryMode,
                    onEditGoal: _editDailyGoal,
                  ),
                  const SizedBox(height: 10),
                  _StatusRow(
                    snapshot: snapshot,
                    newToSelect: newToSelect,
                    onWordPicker: _openWordPicker,
                  ),
                  const SizedBox(height: 10),
                  _DifficultBannerCard(
                    count: snapshot.difficultCount,
                    onTap: () =>
                        _startDifficultPractice(snapshot.difficultCount),
                  ),
                  const SizedBox(height: 10),
                  _CurrentBookCard(
                    snapshot: snapshot,
                    dailyGoal: settings.dailyGoal,
                    onTap: currentDeck != null
                        ? () => _openDeckUnits(currentDeck)
                        : null,
                    onMore: currentDeck != null
                        ? () => _openDeckActions(currentDeck)
                        : null,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const _LibraryRibbon(),
                      const Spacer(),
                      if (snapshot.decks.length > 1)
                        FluidPressable(
                          pressedScale: 0.94,
                          onTap: () {
                            ref
                                .read(appSettingsProvider.notifier)
                                .setActiveDeckId(null);
                            ref.invalidate(librarySnapshotProvider);
                          },
                          child: MomoPill(
                            label: settings.activeDeckId == null
                                ? '✓ 全部合并'
                                : '全部合并',
                            color: settings.activeDeckId == null
                                ? p.primaryGlow
                                : p.textSecondary,
                            background: settings.activeDeckId == null
                                ? p.primarySoft
                                : p.insetFill,
                            borderColor: settings.activeDeckId == null
                                ? p.primaryBorder
                                : p.outline,
                            fontSize: 10.5,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ]),
              ),
            ),
            if (snapshot.decks.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverToBoxAdapter(
                  child: SquircleCard(
                    padding: const EdgeInsets.all(18),
                    onTap: _importFile,
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.filePlus2,
                          size: 20,
                          color: p.primaryGlow,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '点击导入 CSV / JSON / Anki APKG 词书',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList.builder(
                  itemCount: snapshot.decks.length,
                  itemBuilder: (context, index) {
                    final deck = snapshot.decks[index];
                    final isActive =
                        snapshot.activeDeckId == deck.id ||
                        (snapshot.activeDeckId == null &&
                            snapshot.decks.length == 1);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _DeckTile(
                        deck: deck,
                        isActive: isActive,
                        onTap: () => _openDeckUnits(deck),
                        onMore: () => _openDeckActions(deck),
                      ),
                    );
                  },
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 122)),
          ],
        ),
      ),
    );
  }
}

class _LibraryHeader extends StatelessWidget {
  const _LibraryHeader({
    required this.onImport,
    required this.onEnrich,
    required this.onAiReading,
  });

  final VoidCallback onImport;
  final VoidCallback onEnrich;
  final VoidCallback onAiReading;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '词库',
                style: TextStyle(
                  fontSize: 30,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '离线存储 · 点击词书浏览分类单元',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.textSecondary,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FluidPressable(
          pressedScale: 0.93,
          onTap: onAiReading,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: ShapeDecoration(
              color: p.primarySoft,
              shape: squircleShape(radius: 12, color: p.primaryBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.bookOpen,
                  size: 14,
                  color: p.primaryGlow,
                ),
                const SizedBox(width: 5),
                Text(
                  'AI 精读',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.primaryGlow,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        FluidPressable(
          pressedScale: 0.93,
          onTap: onEnrich,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: ShapeDecoration(
              color: p.primarySoft,
              shape: squircleShape(radius: 12, color: p.primaryBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.wandSparkles,
                  size: 14,
                  color: p.primaryGlow,
                ),
                const SizedBox(width: 5),
                Text(
                  '补全',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.primaryGlow,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        _SquareIconButton(icon: LucideIcons.download, onTap: onImport),
      ],
    );
  }
}

class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.9,
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: ShapeDecoration(
          color: p.surface,
          shape: squircleShape(radius: 12, color: p.outline),
        ),
        child: Icon(icon, size: 18, color: p.textSecondary),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return FluidPressable(
      pressedScale: 0.985,
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: ShapeDecoration(
          color: p.surface,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: p.outline, width: 1 / dpr),
          ),
        ),
        child: Row(
          children: [
            Icon(LucideIcons.search, size: 18, color: p.textSecondary),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                '搜索单词 / 中文释义 / 单元标签',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: p.textSecondary,
                  letterSpacing: 0.2,
                ),
              ),
            ),
            Icon(LucideIcons.slidersHorizontal, size: 16, color: p.textFaint),
          ],
        ),
      ),
    );
  }
}

class _OverviewRow extends StatelessWidget {
  const _OverviewRow({
    required this.dailyGoal,
    required this.memoryModeLabel,
    required this.onPickMode,
    required this.onEditGoal,
  });

  final int dailyGoal;
  final String memoryModeLabel;
  final VoidCallback onPickMode;
  final VoidCallback onEditGoal;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 7,
            child: SquircleCard(
              padding: const EdgeInsets.fromLTRB(15, 12, 12, 11),
              onTap: onEditGoal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '每日学习量',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: p.textSecondary,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$dailyGoal',
                        style: MomoTypography.number(30, color: p.primaryGlow),
                      ),
                      const SizedBox(width: 4),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '词 / 天',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        LucideIcons.maximize2,
                        size: 14,
                        color: p.textFaint,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  const SizedBox(width: 88, child: DottedUnderline()),
                  const SizedBox(height: 6),
                  Text(
                    '当日复习量 + 当日新学量',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      height: 1.3,
                      color: p.textFaint,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: SquircleCard(
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 11),
              onTap: onPickMode,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '记忆模式',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: p.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      memoryModeLabel,
                      style: TextStyle(
                        fontSize: 22,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: p.primaryGlow,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const SizedBox(width: 42, child: DottedUnderline()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DifficultBannerCard extends StatelessWidget {
  const _DifficultBannerCard({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasAny = count > 0;
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      borderColor: hasAny ? p.warm.withValues(alpha: 0.36) : null,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: hasAny
                  ? p.warm.withValues(alpha: 0.16)
                  : p.insetFill,
              shape: BoxShape.circle,
            ),
            child: Icon(
              LucideIcons.flame,
              size: 16,
              color: hasAny ? p.warm : p.textFaint,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '易错词专项',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hasAny ? '共 $count 个高遗忘/高难度词待强化' : '暂无高难度易错词',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                ),
              ],
            ),
          ),
          Icon(
            LucideIcons.chevronRight,
            size: 16,
            color: hasAny ? p.warm : p.textFaint,
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.snapshot,
    required this.newToSelect,
    required this.onWordPicker,
  });

  final LibrarySnapshot snapshot;
  final int newToSelect;
  final VoidCallback onWordPicker;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Expanded(
          child: _StatusCard(
            label: '待复习',
            value: '${snapshot.due}',
            accent: p.textSecondary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatusCard(
            label: '待新学',
            value: '${snapshot.newSelected}',
            accent: p.primaryGlow,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatusCard(
            label: '新词待选',
            value: '$newToSelect',
            accent: newToSelect > 0 ? p.warm : p.textSecondary,
            highlighted: newToSelect > 0,
            onTap: onWordPicker,
          ),
        ),
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.label,
    required this.value,
    required this.accent,
    this.highlighted = false,
    this.onTap,
  });

  final String label;
  final String value;
  final Color accent;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      color: highlighted ? p.warm.withValues(alpha: 0.13) : p.surface,
      borderColor: highlighted ? p.warm.withValues(alpha: 0.42) : p.outline,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: highlighted ? p.warm : p.textSecondary,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: MomoTypography.number(
              21,
              color: highlighted ? p.warm : accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrentBookCard extends StatelessWidget {
  const _CurrentBookCard({
    required this.snapshot,
    required this.dailyGoal,
    this.onTap,
    this.onMore,
  });

  final LibrarySnapshot snapshot;
  final int dailyGoal;
  final VoidCallback? onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final remaining = math.max(0, snapshot.total - snapshot.learned);
    final days = remaining == 0
        ? 0
        : (remaining / math.max(1, dailyGoal)).ceil();
    final estimate = days <= 8
        ? '预计还需 $days 天完成'
        : '预计还需 ${(days / 30).ceil()} 个月完成';
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 15),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: p.primary.withValues(alpha: 0.5),
                    width: 1,
                  ),
                ),
                child: Text(
                  '在学',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: p.primaryGlow,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.deckName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '离线词库 · ${snapshot.total} 词${onTap != null ? ' · 点击看单元' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              if (onMore != null)
                FluidPressable(
                  pressedScale: 0.9,
                  minHitSize: 36,
                  onTap: onMore,
                  child: Icon(
                    LucideIcons.ellipsisVertical,
                    size: 18,
                    color: p.textSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 5,
              child: Stack(
                children: [
                  Container(color: p.trackBg),
                  TweenAnimationBuilder<double>(
                    tween: Tween(
                      begin: 0,
                      end: snapshot.progress.clamp(0.0, 1.0),
                    ),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) {
                      return FractionallySizedBox(
                        widthFactor: value,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [p.primary, p.primaryGlow],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '已选未学 ${snapshot.newSelected}',
                style: TextStyle(fontSize: 11, color: p.textSecondary),
              ),
              Text(
                '未选 ${snapshot.unselected}',
                style: TextStyle(fontSize: 11, color: p.textSecondary),
              ),
              Text(
                '${snapshot.learned} / ${snapshot.total}',
                style: TextStyle(
                  fontSize: 11,
                  color: p.textPrimary,
                  fontFeatures: MomoTypography.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            estimate,
            style: TextStyle(fontSize: 10.5, color: p.textFaint),
          ),
        ],
      ),
    );
  }
}

class _LibraryRibbon extends StatelessWidget {
  const _LibraryRibbon();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ClipPath(
      clipper: const _RibbonClipper(),
      child: Container(
        height: 32,
        width: 128,
        padding: const EdgeInsets.only(left: 14),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [p.primaryGlow, p.primary]),
        ),
        child: Text(
          '我 的 词 书',
          style: TextStyle(
            fontSize: 12,
            height: 1,
            fontWeight: FontWeight.w700,
            color: p.onPrimary,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _RibbonClipper extends CustomClipper<Path> {
  const _RibbonClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width - 12, 0)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(size.width - 12, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _DeckTile extends StatelessWidget {
  const _DeckTile({
    required this.deck,
    required this.isActive,
    required this.onTap,
    required this.onMore,
  });

  final DeckSummary deck;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final letter = deck.name.trim().isEmpty
        ? 'M'
        : deck.name.trim().substring(0, 1).toUpperCase();
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      borderColor: isActive ? p.primaryBorder : null,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isActive ? p.primarySoft : p.insetFill,
              shape: BoxShape.circle,
              border: Border.all(
                color: isActive ? p.primaryBorder : p.outline,
                width: 0.6,
              ),
            ),
            child: Text(
              letter,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: p.primaryGlow,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        deck.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 6),
                      MomoPill(
                        label: '在学',
                        color: p.primaryGlow,
                        background: p.primarySoft,
                        borderColor: p.primaryBorder,
                        fontSize: 9.5,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${deck.total} 词 · 已学 ${deck.learned}'
                  '${deck.unitCount > 0 ? ' · ${deck.categoryCount} 分类 / ${deck.unitCount} 单元' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: p.textSecondary,
                    fontFeatures: MomoTypography.tabular,
                  ),
                ),
              ],
            ),
          ),
          FluidPressable(
            pressedScale: 0.88,
            minHitSize: 36,
            onTap: onMore,
            child: Icon(
              LucideIcons.ellipsisVertical,
              size: 17,
              color: p.textFaint,
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetActionItem extends StatelessWidget {
  const _SheetActionItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = destructive ? p.again : p.textPrimary;
    return FluidPressable(
      pressedScale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 18, color: destructive ? p.again : p.primaryGlow),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlobalSearchSheet extends ConsumerStatefulWidget {
  const _GlobalSearchSheet();

  @override
  ConsumerState<_GlobalSearchSheet> createState() => _GlobalSearchSheetState();
}

class _GlobalSearchSheetState extends ConsumerState<_GlobalSearchSheet> {
  final TextEditingController _controller = TextEditingController();
  final LibraryRepository _repo = LibraryRepository();
  List<WordSearchHit> _hits = const [];
  bool _searching = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _hits = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    final results = await _repo.searchWords(trimmed);
    if (!mounted) return;
    setState(() {
      _hits = results;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
          child: Column(
            children: [
              const FluidSheetGrabber(),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                autofocus: true,
                style: TextStyle(fontSize: 14.5, color: p.textPrimary),
                decoration: InputDecoration(
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 18,
                    color: p.textSecondary,
                  ),
                  hintText: '输入英文单词、中文释义或单元标签…',
                  hintStyle: TextStyle(fontSize: 13.5, color: p.textFaint),
                  filled: true,
                  fillColor: p.insetFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.outline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: p.outline),
                  ),
                ),
                onChanged: (value) => unawaited(_runSearch(value)),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: _searching
                    ? Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.primaryGlow,
                        ),
                      )
                    : _hits.isEmpty
                    ? Center(
                        child: Text(
                          _controller.text.trim().isEmpty
                              ? '支持全局搜索全部词书'
                              : '未找到匹配的单词',
                          style: TextStyle(
                            fontSize: 13,
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    : ListView.separated(
                        physics: const BouncingScrollPhysics(),
                        itemCount: _hits.length,
                        separatorBuilder: (_, _) => const Hairline(),
                        itemBuilder: (context, index) {
                          final hit = _hits[index];
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => unawaited(
                              showWordDetailSheet(context: context, hit: hit),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          hit.word.spelling,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          hit.word.primaryMeaning,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  MomoPill(
                                    label: hit.word.unit.isNotEmpty
                                        ? hit.word.unit
                                        : hit.deckName,
                                    color: p.textSecondary,
                                    background: p.insetFill,
                                    borderColor: p.outline,
                                    fontSize: 10,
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
      ),
    );
  }
}

class _DailyGoalSheet extends StatefulWidget {
  const _DailyGoalSheet({
    required this.current,
    required this.due,
    required this.newSelected,
    required this.unselected,
  });

  final int current;
  final int due;
  final int newSelected;
  final int unselected;

  @override
  State<_DailyGoalSheet> createState() => _DailyGoalSheetState();
}

class _DailyGoalSheetState extends State<_DailyGoalSheet> {
  late int _value = widget.current;
  String? _error;

  void _save() {
    if (_value < 1 || _value > 2000) {
      setState(() => _error = '请输入 1–2000 之间的整数');
      return;
    }
    Navigator.of(context).pop(_value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final desiredNew = math.max(0, _value - widget.due);
    final available = widget.newSelected + widget.unselected;
    final actualNew = math.min(desiredNew, available);
    final shortOfTarget = actualNew < desiredNew;
    final newToSelect = math.max(0, _value - widget.due - actualNew);

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: BoxDecoration(
        color: p.sheet,
        borderRadius: const BorderRadius.all(Radius.circular(MomoRadius.sheet)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 16),
            Text(
              '每日学习量',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '目标 = 当日复习量 + 当日新学量，保存后自动调整选词。',
              style: TextStyle(
                fontSize: 11,
                color: p.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: '${widget.current}',
              autofocus: false,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              style: MomoTypography.number(38, color: p.primaryGlow),
              decoration: InputDecoration(
                suffixText: '词 / 天',
                suffixStyle: TextStyle(fontSize: 12, color: p.textSecondary),
                filled: true,
                fillColor: p.insetFill,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: p.outline, width: 0.5),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: p.outline, width: 0.5),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: p.primary, width: 1),
                ),
              ),
              onChanged: (text) => setState(() {
                _value = int.tryParse(text) ?? 0;
                _error = null;
              }),
              onFieldSubmitted: (_) => _save(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 11, color: p.again),
                ),
              ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
              decoration: BoxDecoration(
                color: p.insetFill,
                borderRadius: const BorderRadius.all(Radius.circular(12)),
              ),
              child: Text(
                '调整后：复习 ${widget.due} + 新学 $actualNew ＝ ${widget.due + actualNew} 词／天\n'
                '今日新词待选：$newToSelect 个${shortOfTarget ? '（词库余量不足）' : ''}',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.55,
                  color: p.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 14),
            FluidPressable(
              pressedScale: 0.97,
              onTap: _save,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.primary,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  '保存学习量',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.onPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WordPickerSheet extends StatelessWidget {
  const _WordPickerSheet({
    required this.remaining,
    required this.unselected,
    required this.onAuto,
    required this.onManual,
  });

  final int remaining;
  final int unselected;
  final Future<void> Function() onAuto;
  final Future<void> Function() onManual;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final autoCount = math.min(remaining, unselected);
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
      decoration: BoxDecoration(
        color: p.sheet,
        borderRadius: const BorderRadius.all(Radius.circular(MomoRadius.sheet)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 16),
            Text(
              '新词待选',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              remaining > 0
                  ? '今日还可学习 $autoCount 个新词，选择加入方式：'
                  : '今日目标已完成，仍可调整学习计划：',
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _PickerOption(
                    icon: LucideIcons.zap,
                    title: '自动选词',
                    subtitle: autoCount > 0
                        ? '一键激活 $autoCount 个未选词'
                        : '暂无可激活的新词',
                    highlighted: true,
                    onTap: () => unawaited(onAuto()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PickerOption(
                    icon: LucideIcons.listChecks,
                    title: '手动选词',
                    subtitle: '勾选指定单词加入计划',
                    onTap: () => unawaited(onManual()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ManualWordPickerSheet extends StatefulWidget {
  const _ManualWordPickerSheet({required this.words});

  final List<Word> words;

  @override
  State<_ManualWordPickerSheet> createState() => _ManualWordPickerSheetState();
}

class _ManualWordPickerSheetState extends State<_ManualWordPickerSheet> {
  final Set<int> _selected = {};

  void _toggle(int id) {
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.78,
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
      decoration: BoxDecoration(
        color: p.sheet,
        borderRadius: const BorderRadius.all(Radius.circular(MomoRadius.sheet)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  '手动选词',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const Spacer(),
                MomoPill(
                  label: '已选 ${_selected.length}',
                  color: p.primaryGlow,
                  background: p.primarySoft,
                  borderColor: p.primaryBorder,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                physics: const BouncingScrollPhysics(),
                itemCount: widget.words.length,
                itemBuilder: (context, index) {
                  final word = widget.words[index];
                  final selected = _selected.contains(word.id);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggle(word.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  word.spelling,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  word.phonetic.isEmpty
                                      ? word.primaryMeaning
                                      : '${word.phonetic}  ${word.primaryMeaning}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: selected ? p.primary : Colors.transparent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? p.primary : p.outlineStrong,
                                width: 1,
                              ),
                            ),
                            child: selected
                                ? Icon(
                                    LucideIcons.check,
                                    size: 13,
                                    color: p.onPrimary,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            FluidPressable(
              pressedScale: 0.97,
              onTap: _selected.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(_selected),
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selected.isEmpty ? p.insetFill : p.primary,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  _selected.isEmpty ? '请选择单词' : '加入计划（${_selected.length}）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _selected.isEmpty ? p.textFaint : p.onPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickerOption extends StatelessWidget {
  const _PickerOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.96,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: ShapeDecoration(
          color: highlighted ? p.primarySoft : p.insetFill,
          shape: squircleShape(
            radius: MomoRadius.button,
            color: highlighted ? p.primaryBorder : p.outline,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 20,
              color: highlighted ? p.primaryGlow : p.textSecondary,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.35,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportBusyDialog extends StatelessWidget {
  const _ImportBusyDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      backgroundColor: p.sheet,
      content: Row(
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
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: p.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImportProgressDialog extends StatelessWidget {
  const _ImportProgressDialog({required this.progress, required this.stage});

  final ValueNotifier<double> progress;
  final ValueNotifier<String> stage;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      backgroundColor: p.sheet,
      title: Text(
        '正在导入词库',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
      ),
      content: ValueListenableBuilder<double>(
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
                  color: p.primaryGlow,
                ),
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<String>(
                valueListenable: stage,
                builder: (context, text, _) {
                  return Text(
                    '${(value * 100).round()}% · $text',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: p.textSecondary,
                      fontFeatures: MomoTypography.tabular,
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
