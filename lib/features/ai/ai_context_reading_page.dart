import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_config.dart';
import '../../core/providers/ai_providers.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_segmented_control.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/ai/ai_article_service.dart';
import '../../data/models/ai_article.dart';
import '../../data/repositories/ai_word_selection_repository.dart';
import '../profile/ai_settings_page.dart';
import 'ai_article_book_list.dart';
import 'ai_reader_page.dart';

class AiContextReadingPage extends ConsumerStatefulWidget {
  const AiContextReadingPage({
    super.key,
    this.initialSource = AiWordSource.todayFocus,
  });

  final AiWordSource initialSource;

  @override
  ConsumerState<AiContextReadingPage> createState() =>
      _AiContextReadingPageState();
}

class _AiContextReadingPageState extends ConsumerState<AiContextReadingPage> {
  static const int _batchSize = 15;

  final TextEditingController _customTopicController = TextEditingController();
  late AiWordSource _source = widget.initialSource;
  AiArticleStyle _style = AiArticleStyle.dailyStory;
  AiArticleLength _length = AiArticleLength.short;
  List<AiWordCandidate> _candidates = const [];
  final Map<int, Set<int>> _selectedByBatch = {};
  int _batchIndex = 0;
  int _tabIndex = 0;
  bool _loading = true;
  bool _generating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCandidates();
  }

  @override
  void dispose() {
    _customTopicController.dispose();
    super.dispose();
  }

  List<List<AiWordCandidate>> get _batches {
    final result = <List<AiWordCandidate>>[];
    for (var i = 0; i < _candidates.length; i += _batchSize) {
      result.add(
        _candidates.sublist(
          i,
          math.min(i + _batchSize, _candidates.length),
        ),
      );
    }
    return result;
  }

  List<AiWordCandidate> get _currentBatch {
    final batches = _batches;
    if (batches.isEmpty) return const [];
    final index = _batchIndex.clamp(0, batches.length - 1);
    return batches[index];
  }

  Set<int> get _selectedIds =>
      _selectedByBatch[_batchIndex] ?? const <int>{};

  Future<void> _loadCandidates() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final candidates = await AiWordSelectionRepository().loadCandidates(
        _source,
      );
      if (!mounted) return;
      setState(() {
        _candidates = candidates;
        _batchIndex = 0;
        _selectedByBatch.clear();
        final firstIds = candidates
            .take(_batchSize)
            .map((candidate) => candidate.id)
            .toSet();
        if (firstIds.isNotEmpty) {
          _selectedByBatch[0] = firstIds;
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  void _changeSource(int index) {
    final next = AiWordSource.values[index];
    if (next == _source) return;
    HapticFeedback.selectionClick();
    setState(() => _source = next);
    _loadCandidates();
  }

  void _switchBatch(int delta) {
    final next = _batchIndex + delta;
    if (next < 0 || next >= _batches.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _batchIndex = next;
      _selectedByBatch.putIfAbsent(
        next,
        () => _batches[next]
            .take(_batchSize)
            .map((candidate) => candidate.id)
            .toSet(),
      );
    });
  }

  void _toggleWord(AiWordCandidate candidate) {
    HapticFeedback.selectionClick();
    final selected = _selectedByBatch.putIfAbsent(
      _batchIndex,
      () => <int>{},
    );
    setState(() {
      if (!selected.add(candidate.id)) {
        selected.remove(candidate.id);
      }
    });
  }

  Future<void> _generate() async {
    if (_generating) return;
    final selected = _currentBatch
        .where((candidate) => _selectedIds.contains(candidate.id))
        .toList(growable: false);
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请至少选择一个目标词'),
          duration: Duration(milliseconds: 1500),
        ),
      );
      return;
    }

    AiConfig config;
    try {
      config = await ref.read(aiConfigProvider.future);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('读取 AI 配置失败：$error'),
          duration: const Duration(milliseconds: 1800),
        ),
      );
      return;
    }
    if (!config.isConfigured) {
      await _promptConfigure();
      return;
    }

    if (!mounted) return;
    setState(() => _generating = true);
    final request = AiArticleGenerationRequest(
      config: config,
      words: selected,
      style: _style,
      customTopic: _customTopicController.text,
      length: _length,
      source: _source.storageKey,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiReaderPage.generated(request: request),
      ),
    );
    if (!mounted) return;
    setState(() {
      _generating = false;
      _tabIndex = 1;
    });
  }

  Future<void> _promptConfigure() async {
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
                '配置任意 OpenAI 兼容服务的 Base URL、API Key 与模型后，即可生成语境短文。未配置时 App 保持纯离线运行。',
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
                  const SizedBox(width: 6),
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
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        title: Text(
          'AI 语境精读',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AiSettingsPage(),
                ),
              );
            },
            icon: Icon(
              LucideIcons.settings2,
              size: 19,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
              child: FluidSegmentedControl(
                labels: const ['生成新短文', '历史文章本'],
                index: _tabIndex,
                height: 44,
                outerRadius: 16,
                useGlassContainer: true,
                onChanged: (index) => setState(() => _tabIndex = index),
              ),
            ),
            Expanded(
              child: _tabIndex == 0
                  ? _buildGenerator(context)
                  : const AiArticleBookList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGenerator(BuildContext context) {
    final p = context.palette;
    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 120),
      children: [
        SquircleCard(
          color: p.primary.withValues(alpha: 0.05),
          borderColor: p.primary.withValues(alpha: 0.22),
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: p.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.sparkles,
                  size: 19,
                  color: p.primaryGlow,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '用今天背过的词写一篇短文',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '生成后自动保存到本地文章本，支持点词查义、A中切换与整篇听读。',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const _SectionLabel(title: '词源'),
        const SizedBox(height: 8),
        FluidSegmentedControl(
          labels: AiWordSource.values.map((source) => source.label).toList(),
          index: _source.index,
          height: 40,
          outerRadius: 14,
          useGlassContainer: false,
          onChanged: _changeSource,
        ),
        const SizedBox(height: 14),
        _buildWordSection(context),
        const SizedBox(height: 20),
        const _SectionLabel(title: '风格'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final style in AiArticleStyle.values)
              _StyleChip(
                label: style.label,
                selected: _style == style,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _style = style);
                },
              ),
          ],
        ),
        if (_style == AiArticleStyle.custom) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _customTopicController,
            autocorrect: false,
            enableSuggestions: false,
            style: TextStyle(fontSize: 13, color: p.textPrimary),
            decoration: InputDecoration(
              hintText: '输入一行自定义主题，例如「雨天咖啡馆的偶遇」',
              hintStyle: TextStyle(fontSize: 12, color: p.textFaint),
              filled: true,
              fillColor: p.insetFill,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: p.outline, width: 0.5),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: p.outline, width: 0.5),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: p.primary, width: 1),
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        const _SectionLabel(title: '篇幅'),
        const SizedBox(height: 8),
        FluidSegmentedControl(
          labels: AiArticleLength.values
              .map((length) => '${length.label} ${length.summary}')
              .toList(),
          index: _length.index,
          height: 40,
          outerRadius: 14,
          useGlassContainer: false,
          onChanged: (index) {
            HapticFeedback.selectionClick();
            setState(() => _length = AiArticleLength.values[index]);
          },
        ),
        const SizedBox(height: 24),
        FluidPressable(
          pressedScale: 0.97,
          onTap: _generating ? null : _generate,
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.primary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: _generating
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.onPrimary,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.sparkles,
                        size: 18,
                        color: p.onPrimary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '生成强化短文',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: p.onPrimary,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildWordSection(BuildContext context) {
    final p = context.palette;
    final batches = _batches;
    final batch = _currentBatch;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '目标词',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '已选 ${_selectedIds.length} / ${batch.length}',
              style: TextStyle(fontSize: 10.5, color: p.textFaint),
            ),
            const Spacer(),
            if (batches.length > 1)
              Row(
                children: [
                  _BatchButton(
                    icon: LucideIcons.chevronLeft,
                    enabled: _batchIndex > 0,
                    onTap: () => _switchBatch(-1),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '第 ${_batchIndex + 1}/${batches.length} 批',
                      style: TextStyle(
                        fontSize: 10,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                  _BatchButton(
                    icon: LucideIcons.chevronRight,
                    enabled: _batchIndex < batches.length - 1,
                    onTap: () => _switchBatch(1),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 9),
        if (_loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: p.primaryGlow,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '正在读取今日学习记录…',
                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                ),
              ],
            ),
          )
        else if (_error != null)
          Text(
            '读取失败：$_error',
            style: TextStyle(fontSize: 11, color: p.again),
          )
        else if (batch.isEmpty)
          Text(
            '这里还没有可用的单词，先去复习几个词吧。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: p.textSecondary,
            ),
          )
        else
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final candidate in batch)
                _WordChip(
                  label: candidate.spelling,
                  selected: _selectedIds.contains(candidate.id),
                  onTap: () => _toggleWord(candidate),
                ),
            ],
          ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _WordChip extends StatelessWidget {
  const _WordChip({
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
      pressedScale: 0.93,
      haptic: FluidHaptic.selection,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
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
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.primaryGlow : p.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _StyleChip extends StatelessWidget {
  const _StyleChip({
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
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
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
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.primaryGlow : p.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _BatchButton extends StatelessWidget {
  const _BatchButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.9,
      onTap: enabled ? onTap : null,
      child: SizedBox(
        width: 26,
        height: 26,
        child: Icon(
          icon,
          size: 15,
          color: enabled ? p.textSecondary : p.textFaint.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}