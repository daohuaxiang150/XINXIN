import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/adaptive_glass_surface.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_segmented_control.dart';
import '../../core/widgets/hairline.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/import/enrich_service.dart';
import '../../data/import/import_models.dart';
import '../../data/repositories/library_repository.dart';

class EnrichMappingResult {
  const EnrichMappingResult({
    required this.mapping,
    required this.strategy,
    required this.targetDeckId,
  });

  final Map<int, ImportField> mapping;
  final EnrichStrategy strategy;
  final int? targetDeckId;
}

class ImportMappingPage extends StatefulWidget {
  const ImportMappingPage({
    super.key,
    required this.preview,
    this.isEnrichMode = false,
    this.decks = const [],
    this.initialDeckId,
  });

  final ImportPreview preview;
  final bool isEnrichMode;
  final List<DeckSummary> decks;
  final int? initialDeckId;

  @override
  State<ImportMappingPage> createState() => _ImportMappingPageState();
}

class _ImportMappingPageState extends State<ImportMappingPage> {
  late Map<int, ImportField> _mapping;
  EnrichStrategy _strategy = EnrichStrategy.fillEmptyOnly;
  int? _targetDeckId;
  bool _createNewDeck = true;
  late final TextEditingController _deckNameController;
  int _maxExamplesPerWord = 5;
  bool _extractDualAudio = true;
  bool _extractEtymologyMnemonic = true;

  @override
  void initState() {
    super.initState();
    _mapping = Map<int, ImportField>.from(widget.preview.suggestedMapping);
    _targetDeckId = widget.initialDeckId;
    _deckNameController = TextEditingController(
      text: widget.preview.deckName ?? widget.preview.fileName,
    );
  }

  @override
  void dispose() {
    _deckNameController.dispose();
    super.dispose();
  }

  bool get _hasWord =>
      _mapping.values.where((field) => field == ImportField.word).length == 1;

  bool get _hasEnrichTarget =>
      _mapping.values.any(
        (field) => field != ImportField.ignore && field != ImportField.word,
      ) ||
      widget.preview.mediaPaths.isNotEmpty ||
      widget.preview.hasEmbeddedAudio;

  bool get _canSubmit =>
      widget.isEnrichMode ? (_hasWord && _hasEnrichTarget) : _hasWord;

  String get _formatLabel {
    switch (widget.preview.format) {
      case ImportFormat.csv:
        return 'CSV';
      case ImportFormat.tsv:
        return 'TSV';
      case ImportFormat.json:
        return 'JSON';
      case ImportFormat.apkg:
        return 'Anki APKG';
    }
  }

  void _selectField(int column, ImportField? value) {
    if (value == null) return;
    setState(() {
      if (value != ImportField.ignore) {
        for (final key in _mapping.keys.toList()) {
          if (key != column && _mapping[key] == value) {
            _mapping[key] = ImportField.ignore;
          }
        }
      }
      _mapping[column] = value;
    });
  }

  void _submit() {
    if (!_canSubmit) return;
    if (widget.isEnrichMode) {
      Navigator.of(context).pop(
        EnrichMappingResult(
          mapping: _mapping,
          strategy: _strategy,
          targetDeckId: _targetDeckId,
        ),
      );
    } else {
      final customDeckName = _deckNameController.text.trim();
      Navigator.of(context).pop(
        ImportMappingResult(
          mapping: _mapping,
          options: ImportOptions(
            maxExamplesPerWord: _maxExamplesPerWord,
            extractDualAudio: _extractDualAudio,
            extractEtymologyMnemonic: _extractEtymologyMnemonic,
            deckName: customDeckName.isEmpty
                ? widget.preview.deckName
                : customDeckName,
            createNewDeck: _createNewDeck,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isEnrich = widget.isEnrichMode;
    final isOverwrite = _strategy == EnrichStrategy.overwriteSelected;

    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        title: Text(
          isEnrich ? '词条补全映射' : '字段映射',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: MomoPill(
                label: _formatLabel,
                color: p.primaryGlow,
                background: p.primarySoft,
                borderColor: p.primaryBorder,
                useGlass: true,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: SquircleCard(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: p.primarySoft,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isEnrich
                                    ? LucideIcons.wandSparkles
                                    : LucideIcons.fileSpreadsheet,
                                size: 19,
                                color: p.primaryGlow,
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.preview.fileName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '共 ${widget.preview.totalRows} 条记录 · ${widget.preview.columnCount} 个字段'
                                    '${widget.preview.categoryCount > 0 ? ' · ${widget.preview.categoryCount} 分类 / ${widget.preview.unitCount} 单元' : ''}'
                                    '${widget.preview.hasEmbeddedAudio ? ' · 含英/美音频' : (widget.preview.mediaPaths.isNotEmpty ? ' · 含 ${widget.preview.mediaPaths.length} 个音频媒体' : '')}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textSecondary,
                                      fontFeatures: MomoTypography.tabular,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!isEnrich) ...[
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: SquircleCard(
                          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                          borderColor: widget.preview.isRichApkg
                              ? p.primaryBorder
                              : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    widget.preview.isRichApkg
                                        ? '富文本词典卡片智能适配'
                                        : '导入设置',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (widget.preview.isRichApkg)
                                    MomoPill(
                                      label: '结构化解析',
                                      color: p.primaryGlow,
                                      background: p.primarySoft,
                                      borderColor: p.primaryBorder,
                                      fontSize: 10.5,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              FluidSegmentedControl(
                                labels: const ['新建独立词书', '合并到当前词书'],
                                index: _createNewDeck ? 0 : 1,
                                height: 36,
                                outerRadius: 12,
                                inset: 3,
                                onChanged: (idx) {
                                  setState(() => _createNewDeck = idx == 0);
                                },
                              ),
                              if (_createNewDeck) ...[
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _deckNameController,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: p.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: '新词书名称',
                                    labelStyle: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textSecondary,
                                    ),
                                    filled: true,
                                    fillColor: p.insetFill,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(11),
                                      borderSide: BorderSide(color: p.outline),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(11),
                                      borderSide: BorderSide(color: p.outline),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Text(
                                    '每词例句上限',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  const Spacer(),
                                  for (final limit in const [3, 5, 10]) ...[
                                    if (limit != 3) const SizedBox(width: 6),
                                    FluidPressable(
                                      pressedScale: 0.94,
                                      onTap: () => setState(
                                        () => _maxExamplesPerWord = limit,
                                      ),
                                      child: MomoPill(
                                        label: '$limit 条',
                                        color: _maxExamplesPerWord == limit
                                            ? p.primaryGlow
                                            : p.textSecondary,
                                        background: _maxExamplesPerWord == limit
                                            ? p.primarySoft
                                            : p.insetFill,
                                        borderColor: _maxExamplesPerWord == limit
                                            ? p.primaryBorder
                                            : p.outline,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (widget.preview.hasEmbeddedAudio ||
                                  widget.preview.isRichApkg) ...[
                                const SizedBox(height: 9),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    if (widget.preview.hasEmbeddedAudio)
                                      FluidPressable(
                                        pressedScale: 0.95,
                                        onTap: () => setState(
                                          () => _extractDualAudio =
                                              !_extractDualAudio,
                                        ),
                                        child: MomoPill(
                                          label: _extractDualAudio
                                              ? '✓ 英/美真人音频各 1 份'
                                              : '不提取内嵌音频',
                                          color: _extractDualAudio
                                              ? p.primaryGlow
                                              : p.textSecondary,
                                          background: _extractDualAudio
                                              ? p.primarySoft
                                              : p.insetFill,
                                          borderColor: _extractDualAudio
                                              ? p.primaryBorder
                                              : p.outline,
                                          fontSize: 11,
                                        ),
                                      ),
                                    if (widget.preview.isRichApkg)
                                      FluidPressable(
                                        pressedScale: 0.95,
                                        onTap: () => setState(
                                          () => _extractEtymologyMnemonic =
                                              !_extractEtymologyMnemonic,
                                        ),
                                        child: MomoPill(
                                          label: _extractEtymologyMnemonic
                                              ? '✓ 词源自动转助记'
                                              : '忽略词源助记',
                                          color: _extractEtymologyMnemonic
                                              ? p.primaryGlow
                                              : p.textSecondary,
                                          background: _extractEtymologyMnemonic
                                              ? p.primarySoft
                                              : p.insetFill,
                                          borderColor: _extractEtymologyMnemonic
                                              ? p.primaryBorder
                                              : p.outline,
                                          fontSize: 11,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (isEnrich) ...[
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: SquircleCard(
                          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                          borderColor: isOverwrite
                              ? p.warm.withValues(alpha: 0.42)
                              : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '合并策略',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (widget.decks.length > 1)
                                    DropdownButtonHideUnderline(
                                      child: DropdownButton<int?>(
                                        value: _targetDeckId,
                                        isDense: true,
                                        dropdownColor: p.sheet,
                                        borderRadius: BorderRadius.circular(12),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: p.primaryGlow,
                                        ),
                                        items: [
                                          const DropdownMenuItem<int?>(
                                            value: null,
                                            child: Text('补全全部词书'),
                                          ),
                                          for (final deck in widget.decks)
                                            DropdownMenuItem<int?>(
                                              value: deck.id,
                                              child: Text('仅「${deck.name}」'),
                                            ),
                                        ],
                                        onChanged: (value) {
                                          setState(() => _targetDeckId = value);
                                        },
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              FluidSegmentedControl(
                                labels: const ['仅补全空缺', '覆写所选字段'],
                                index: _strategy.index,
                                height: 38,
                                outerRadius: 13,
                                inset: 3,
                                onChanged: (idx) {
                                  setState(
                                    () => _strategy = EnrichStrategy.values[idx],
                                  );
                                },
                              ),
                              const SizedBox(height: 9),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    isOverwrite
                                        ? LucideIcons.triangleAlert
                                        : LucideIcons.shieldCheck,
                                    size: 14,
                                    color: isOverwrite ? p.warm : p.primaryGlow,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      _strategy.description,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        height: 1.4,
                                        color: isOverwrite
                                            ? p.warm
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Text(
                            '预览前 3 条',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            isEnrich ? '指定「单词」匹配列与待补全字段' : '为每列指定目标字段',
                            style: TextStyle(fontSize: 11.5, color: p.textFaint),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 9),
                    SizedBox(
                      height: 266,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: widget.preview.columnCount,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final field = _mapping[index] ?? ImportField.ignore;
                          final isMapped = field != ImportField.ignore;
                          return SizedBox(
                            width: 162,
                            child: SquircleCard(
                              padding: const EdgeInsets.fromLTRB(
                                12,
                                11,
                                12,
                                11,
                              ),
                              borderColor: isMapped
                                  ? p.primaryGlow.withValues(alpha: 0.4)
                                  : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '第 ${index + 1} 列',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textFaint,
                                      fontFeatures: MomoTypography.tabular,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  DropdownButtonHideUnderline(
                                    child: DropdownButton<ImportField>(
                                      value: field,
                                      isExpanded: true,
                                      dropdownColor: p.sheet,
                                      borderRadius: BorderRadius.circular(14),
                                      icon: Icon(
                                        LucideIcons.chevronDown,
                                        size: 15,
                                        color: p.textSecondary,
                                      ),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: isMapped
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: isMapped
                                            ? p.primaryGlow
                                            : p.textSecondary,
                                      ),
                                      items: [
                                        for (final option in ImportField.values)
                                          DropdownMenuItem(
                                            value: option,
                                            child: Text(option.label),
                                          ),
                                      ],
                                      onChanged: (value) =>
                                          _selectField(index, value),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Hairline(),
                                  const SizedBox(height: 8),
                                  for (final row in widget.preview.sampleRows)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 7),
                                      child: Text(
                                        index < row.length &&
                                                row[index].isNotEmpty
                                            ? row[index]
                                            : '—',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          height: 1.42,
                                          color: p.textSecondary,
                                        ),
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
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: AdaptiveGlassSurface(
                variant: GlassVariant.chrome,
                radius: 26,
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          _canSubmit
                              ? LucideIcons.circleCheck
                              : LucideIcons.circleAlert,
                          size: 16,
                          color: _canSubmit ? p.primaryGlow : p.hard,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            !_hasWord
                                ? '请先把其中一列映射为「单词」'
                                : (isEnrich && !_hasEnrichTarget
                                      ? '请至少再映射一个待补全字段（如助记、例句或音标）'
                                      : (isEnrich
                                            ? '已就绪 · 将按标准化英文单词离线匹配补全'
                                            : '字段已就绪，可以开始导入')),
                            style: TextStyle(
                              fontSize: 12,
                              color: _canSubmit ? p.textSecondary : p.hard,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    FluidPressable(
                      pressedScale: 0.97,
                      onTap: _canSubmit ? _submit : null,
                      child: Container(
                        height: 50,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: _canSubmit ? p.primary : p.insetFill,
                          shape: squircleShape(radius: 14),
                        ),
                        child: Text(
                          _canSubmit
                              ? (isEnrich
                                    ? '开始离线补全（扫描 ${widget.preview.totalRows} 条）'
                                    : '开始导入 ${widget.preview.totalRows} 条')
                              : '等待字段映射',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: _canSubmit ? p.onPrimary : p.textFaint,
                            fontFeatures: MomoTypography.tabular,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
