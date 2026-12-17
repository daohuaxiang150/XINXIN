import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/hairline.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/repositories/library_repository.dart';
import 'word_detail_sheet.dart';

/// Deck detail & collapsible Category -> Unit -> Word browser.
class DeckUnitsPage extends ConsumerStatefulWidget {
  const DeckUnitsPage({
    super.key,
    required this.deck,
    this.repository,
  });

  final DeckSummary deck;
  final LibraryRepository? repository;

  @override
  ConsumerState<DeckUnitsPage> createState() => _DeckUnitsPageState();
}

class _DeckUnitsPageState extends ConsumerState<DeckUnitsPage> {
  late final LibraryRepository _repo = widget.repository ?? LibraryRepository();

  List<DeckCategoryGroup> _groups = const [];
  bool _loading = true;
  bool _dirty = false;

  /// Expanded category keys (default: expand the first category on load).
  final Set<String> _expandedCategories = <String>{};

  /// Expanded unit keys (`"$category::$unit"`).
  final Set<String> _expandedUnits = <String>{};

  /// Lazily loaded words per unit key.
  final Map<String, List<WordSearchHit>> _unitWords = {};
  final Set<String> _loadingUnits = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_loadTree(expandFirst: true));
  }

  String _unitKey(String category, String unit) => '$category::$unit';

  Future<void> _loadTree({bool expandFirst = false}) async {
    final groups = await _repo.loadDeckCategoryTree(widget.deck.id);
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _loading = false;
      if (expandFirst && groups.isNotEmpty) {
        _expandedCategories.add(groups.first.category);
      }
    });
  }

  Future<void> _toggleCategory(String category) async {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_expandedCategories.add(category)) {
        _expandedCategories.remove(category);
      }
    });
  }

  void _toggleExpandAll() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_expandedCategories.length >= _groups.length) {
        _expandedCategories.clear();
        _expandedUnits.clear();
      } else {
        for (final g in _groups) {
          _expandedCategories.add(g.category);
        }
      }
    });
  }

  Future<void> _toggleUnit(DeckUnitSummary unit) async {
    HapticFeedback.selectionClick();
    final key = _unitKey(unit.category, unit.unit);
    final expanding = !_expandedUnits.contains(key);
    setState(() {
      if (expanding) {
        _expandedUnits.add(key);
      } else {
        _expandedUnits.remove(key);
      }
    });
    if (expanding && !_unitWords.containsKey(key)) {
      await _loadUnitWords(unit);
    }
  }

  Future<void> _loadUnitWords(DeckUnitSummary unit) async {
    final key = _unitKey(unit.category, unit.unit);
    if (_loadingUnits.contains(key)) return;
    setState(() => _loadingUnits.add(key));
    final hits = await _repo.loadUnitWords(
      deckId: widget.deck.id,
      category: unit.category,
      unit: unit.unit,
    );
    if (!mounted) return;
    setState(() {
      _unitWords[key] = hits;
      _loadingUnits.remove(key);
    });
  }

  Future<void> _toggleUnitSelection(DeckUnitSummary unit) async {
    HapticFeedback.lightImpact();
    final nextSelected = !unit.isFullySelected;
    await _repo.setUnitSelected(
      deckId: widget.deck.id,
      category: unit.category,
      unit: unit.unit,
      selected: nextSelected,
    );
    _dirty = true;
    final key = _unitKey(unit.category, unit.unit);
    _unitWords.remove(key);
    await _loadTree();
    if (_expandedUnits.contains(key)) {
      await _loadUnitWords(unit);
    }
    if (!mounted) return;
    ref.invalidate(librarySnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextSelected
              ? '已将「${unit.displayLabel}」全部 ${unit.total} 词加入学习计划'
              : '已将「${unit.displayLabel}」移出学习计划',
        ),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  Future<void> _toggleCategorySelection(DeckCategoryGroup group) async {
    HapticFeedback.lightImpact();
    final nextSelected = !group.isFullySelected;
    await _repo.setCategorySelected(
      deckId: widget.deck.id,
      category: group.category,
      selected: nextSelected,
    );
    _dirty = true;
    _unitWords.clear();
    await _loadTree();
    if (!mounted) return;
    ref.invalidate(librarySnapshotProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextSelected
              ? '已将「${group.displayLabel}」全部 ${group.total} 词加入学习计划'
              : '已将「${group.displayLabel}」移出学习计划',
        ),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  Future<void> _openWordDetail(
    DeckUnitSummary unit,
    WordSearchHit hit,
  ) async {
    final changed = await showWordDetailSheet(context: context, hit: hit);
    if (changed == true && mounted) {
      _dirty = true;
      final key = _unitKey(unit.category, unit.unit);
      _unitWords.remove(key);
      await _loadTree();
      if (_expandedUnits.contains(key)) {
        await _loadUnitWords(unit);
      }
    }
  }

  void _setAsActiveDeck() {
    HapticFeedback.lightImpact();
    ref.read(appSettingsProvider.notifier).setActiveDeckId(widget.deck.id);
    ref.invalidate(librarySnapshotProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已切换当前在学词书为「${widget.deck.name}」'),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final activeDeckId = ref.watch(
      appSettingsProvider.select((s) => s.activeDeckId),
    );
    final isActive = activeDeckId == widget.deck.id;

    final totalWords = _groups.fold<int>(0, (sum, g) => sum + g.total);
    final totalSelected = _groups.fold<int>(0, (sum, g) => sum + g.selected);
    final totalLearned = _groups.fold<int>(0, (sum, g) => sum + g.learned);
    final totalUnits = _groups.fold<int>(0, (sum, g) => sum + g.units.length);
    final allExpanded =
        _groups.isNotEmpty && _expandedCategories.length >= _groups.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_dirty);
      },
      child: Scaffold(
        backgroundColor: p.background,
        appBar: AppBar(
          backgroundColor: p.background,
          surfaceTintColor: Colors.transparent,
          titleSpacing: 4,
          title: Text(
            widget.deck.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          actions: [
            if (_groups.length > 1)
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Center(
                  child: FluidPressable(
                    pressedScale: 0.94,
                    onTap: _toggleExpandAll,
                    child: MomoPill(
                      label: allExpanded ? '全部收起' : '全部展开',
                      color: p.primaryGlow,
                      background: p.primarySoft,
                      borderColor: p.primaryBorder,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _loading
              ? Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: p.primaryGlow,
                  ),
                )
              : _groups.isEmpty
              ? Center(
                  child: Text(
                    '该词书暂无单词',
                    style: TextStyle(fontSize: 14, color: p.textSecondary),
                  ),
                )
              : CustomScrollView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      sliver: SliverToBoxAdapter(
                        child: SquircleCard(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${_groups.length} 个分类 · $totalUnits 个单元 · $totalWords 词',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.textPrimary,
                                        fontFeatures: MomoTypography.tabular,
                                      ),
                                    ),
                                  ),
                                  FluidPressable(
                                    pressedScale: 0.94,
                                    onTap: isActive ? null : _setAsActiveDeck,
                                    child: MomoPill(
                                      label: isActive ? '当前在学' : '设为当前词书',
                                      color: isActive
                                          ? p.primaryGlow
                                          : p.onPrimary,
                                      background: isActive
                                          ? p.primarySoft
                                          : p.primary,
                                      borderColor: isActive
                                          ? p.primaryBorder
                                          : Colors.transparent,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: SizedBox(
                                  height: 5,
                                  child: Stack(
                                    children: [
                                      Container(color: p.trackBg),
                                      FractionallySizedBox(
                                        widthFactor: totalWords == 0
                                            ? 0
                                            : (totalLearned / totalWords)
                                                  .clamp(0.0, 1.0),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                p.primary,
                                                p.primaryGlow,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '已选学习 $totalSelected · 已学 $totalLearned / $totalWords · 点击分类或单元可展开收起',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textSecondary,
                                  fontFeatures: MomoTypography.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                      sliver: SliverList.separated(
                        itemCount: _groups.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final group = _groups[index];
                          final isExpanded = _expandedCategories.contains(
                            group.category,
                          );
                          return _CategoryCard(
                            group: group,
                            isExpanded: isExpanded,
                            expandedUnits: _expandedUnits,
                            unitWords: _unitWords,
                            loadingUnits: _loadingUnits,
                            unitKeyOf: _unitKey,
                            onToggleCategory: () =>
                                _toggleCategory(group.category),
                            onToggleCategorySelect: () =>
                                _toggleCategorySelection(group),
                            onToggleUnit: _toggleUnit,
                            onToggleUnitSelect: _toggleUnitSelection,
                            onTapWord: _openWordDetail,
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

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.group,
    required this.isExpanded,
    required this.expandedUnits,
    required this.unitWords,
    required this.loadingUnits,
    required this.unitKeyOf,
    required this.onToggleCategory,
    required this.onToggleCategorySelect,
    required this.onToggleUnit,
    required this.onToggleUnitSelect,
    required this.onTapWord,
  });

  final DeckCategoryGroup group;
  final bool isExpanded;
  final Set<String> expandedUnits;
  final Map<String, List<WordSearchHit>> unitWords;
  final Set<String> loadingUnits;
  final String Function(String category, String unit) unitKeyOf;
  final VoidCallback onToggleCategory;
  final VoidCallback onToggleCategorySelect;
  final Future<void> Function(DeckUnitSummary unit) onToggleUnit;
  final Future<void> Function(DeckUnitSummary unit) onToggleUnitSelect;
  final Future<void> Function(DeckUnitSummary unit, WordSearchHit hit)
  onTapWord;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return SquircleCard(
      padding: EdgeInsets.zero,
      borderColor: isExpanded ? p.primaryBorder : null,
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggleCategory,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 14, 14, 14),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: isExpanded ? 0.25 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: isExpanded ? p.primaryGlow : p.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.displayLabel,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${group.units.length} 单元 · ${group.total} 词 · 已选 ${group.selected} · 已学 ${group.learned}',
                          style: TextStyle(
                            fontSize: 11,
                            color: p.textSecondary,
                            fontFeatures: MomoTypography.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FluidPressable(
                    pressedScale: 0.92,
                    onTap: onToggleCategorySelect,
                    child: MomoPill(
                      label: group.isFullySelected ? '已全选' : '全选本类',
                      color: group.isFullySelected
                          ? p.primaryGlow
                          : p.textSecondary,
                      background: group.isFullySelected
                          ? p.primarySoft
                          : p.insetFill,
                      borderColor: group.isFullySelected
                          ? p.primaryBorder
                          : p.outline,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !isExpanded
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      const Hairline(),
                      for (var i = 0; i < group.units.length; i++) ...[
                        if (i != 0) const Hairline(indent: 42),
                        _UnitAccordionTile(
                          unit: group.units[i],
                          isExpanded: expandedUnits.contains(
                            unitKeyOf(
                              group.units[i].category,
                              group.units[i].unit,
                            ),
                          ),
                          isLoading: loadingUnits.contains(
                            unitKeyOf(
                              group.units[i].category,
                              group.units[i].unit,
                            ),
                          ),
                          words: unitWords[unitKeyOf(
                            group.units[i].category,
                            group.units[i].unit,
                          )],
                          onToggleExpand: () => onToggleUnit(group.units[i]),
                          onToggleSelect: () =>
                              onToggleUnitSelect(group.units[i]),
                          onTapWord: (hit) => onTapWord(group.units[i], hit),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _UnitAccordionTile extends StatelessWidget {
  const _UnitAccordionTile({
    required this.unit,
    required this.isExpanded,
    required this.isLoading,
    required this.words,
    required this.onToggleExpand,
    required this.onToggleSelect,
    required this.onTapWord,
  });

  final DeckUnitSummary unit;
  final bool isExpanded;
  final bool isLoading;
  final List<WordSearchHit>? words;
  final VoidCallback onToggleExpand;
  final VoidCallback onToggleSelect;
  final void Function(WordSearchHit hit) onTapWord;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggleExpand,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 11, 14, 11),
            child: Row(
              children: [
                AnimatedRotation(
                  turns: isExpanded ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 15,
                    color: isExpanded ? p.primaryGlow : p.textFaint,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        unit.displayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${unit.total} 词 · 已选 ${unit.selected} · 已学 ${unit.learned}',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: p.textSecondary,
                          fontFeatures: MomoTypography.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FluidPressable(
                  pressedScale: 0.92,
                  onTap: onToggleSelect,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4.5,
                    ),
                    decoration: ShapeDecoration(
                      color: unit.isFullySelected
                          ? p.primarySoft
                          : p.insetFill,
                      shape: squircleShape(
                        radius: 10,
                        color: unit.isFullySelected
                            ? p.primaryBorder
                            : p.outline,
                      ),
                    ),
                    child: Text(
                      unit.isFullySelected ? '已加入' : '选入计划',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: unit.isFullySelected
                            ? p.primaryGlow
                            : p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !isExpanded
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 0, 14, 10),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: ShapeDecoration(
                    color: p.insetFill,
                    shape: squircleShape(
                      radius: 12,
                      color: p.outline,
                    ),
                  ),
                  child: isLoading || words == null
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: p.primaryGlow,
                              ),
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < words!.length; i++) ...[
                              if (i != 0) const Hairline(),
                              _UnitWordRow(
                                hit: words![i],
                                onTap: () => onTapWord(words![i]),
                              ),
                            ],
                          ],
                        ),
                ),
        ),
      ],
    );
  }
}

class _UnitWordRow extends StatelessWidget {
  const _UnitWordRow({required this.hit, required this.onTap});

  final WordSearchHit hit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final word = hit.word;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          word.spelling,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      if (word.phonetic.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            word.phonetic,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: p.textFaint,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    word.primaryMeaning,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (word.selected)
              Icon(
                LucideIcons.circleCheck,
                size: 14,
                color: p.primaryGlow,
              )
            else
              Icon(
                LucideIcons.chevronRight,
                size: 14,
                color: p.textFaint,
              ),
          ],
        ),
      ),
    );
  }
}
