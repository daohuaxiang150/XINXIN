import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_config.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/ai_providers.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/fluid_sheet.dart';
import '../../data/ai/ai_word_assist_service.dart';
import '../../data/models/word.dart';
import '../../data/repositories/ai_word_cache_repository.dart';
import '../../data/repositories/library_repository.dart';

Future<void> showAiWordAssistSheet({
  required BuildContext context,
  required Word word,
  AiWordSkill initialSkill = AiWordSkill.mnemonic,
}) {
  return showFluidGlassSheet<void>(
    context: context,
    builder: (_) => AiWordAssistSheet(word: word, initialSkill: initialSkill),
  );
}

class AiWordAssistSheet extends ConsumerStatefulWidget {
  const AiWordAssistSheet({
    super.key,
    required this.word,
    this.initialSkill = AiWordSkill.mnemonic,
  });

  final Word word;
  final AiWordSkill initialSkill;

  @override
  ConsumerState<AiWordAssistSheet> createState() => _AiWordAssistSheetState();
}

class _AiWordAssistSheetState extends ConsumerState<AiWordAssistSheet> {
  late AiWordSkill _skill = widget.initialSkill;
  final TextEditingController _sentenceController = TextEditingController();
  final AiWordCacheRepository _cacheRepository = AiWordCacheRepository();
  StreamSubscription<AiWordAssistEvent>? _subscription;
  String _text = '';
  bool _loading = false;
  bool _streaming = false;
  bool _fromCache = false;
  bool _adopting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadForSkill());
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _sentenceController.dispose();
    super.dispose();
  }

  AiWordAssistRequest _request(AiConfig config) {
    return AiWordAssistRequest(
      config: config,
      word: widget.word,
      skill: _skill,
      userSentence: _sentenceController.text.trim(),
    );
  }

  Future<void> _loadForSkill({bool force = false}) async {
    _subscription?.cancel();
    setState(() {
      _text = '';
      _error = null;
      _fromCache = false;
      _streaming = false;
      _loading = true;
    });
    if (_skill == AiWordSkill.correction &&
        _sentenceController.text.trim().isEmpty) {
      setState(() => _loading = false);
      return;
    }

    AiConfig config;
    try {
      config = await ref.read(aiConfigProvider.future);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '读取 AI 配置失败：$error';
      });
      return;
    }
    if (!config.isConfigured) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'AI 助手未配置，请先前往「我的 → AI 助手」完成配置。';
      });
      return;
    }

    final request = _request(config);
    if (!force) {
      final cached = await _cacheRepository.find(
        wordId: widget.word.id,
        kind: _skill.storageKey,
        inputHash: request.inputHash,
      );
      if (!mounted) return;
      if (cached != null && cached.content.trim().isNotEmpty) {
        setState(() {
          _text = cached.content;
          _loading = false;
          _fromCache = true;
        });
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _loading = false;
      _streaming = true;
    });
    _startStreaming(request);
  }

  void _startStreaming(AiWordAssistRequest request) {
    final service = AiWordAssistService();
    _subscription = service.generate(request).listen(
      (event) {
        if (!mounted) return;
        switch (event) {
          case AiWordAssistDeltaEvent(:final text):
            setState(() => _text = text);
          case AiWordAssistCompletedEvent(:final text):
            setState(() {
              _text = text;
              _streaming = false;
              _fromCache = false;
            });
            unawaited(service.saveCache(request: request, content: text));
          case AiWordAssistFailedEvent(:final error):
            setState(() {
              _streaming = false;
              _error = error.userMessage;
            });
        }
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _streaming = false;
          _error = '$error';
        });
      },
    );
  }

  void _selectSkill(AiWordSkill skill) {
    if (_skill == skill) return;
    HapticFeedback.selectionClick();
    setState(() => _skill = skill);
    unawaited(_loadForSkill());
  }

  Future<void> _submitCorrection() async {
    if (_sentenceController.text.trim().isEmpty) {
      setState(() => _error = '请先输入你造的英文句子');
      return;
    }
    await _loadForSkill(force: true);
  }

  Future<void> _copy() async {
    if (_text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制'),
        duration: Duration(milliseconds: 1200),
      ),
    );
  }

  Future<void> _adopt() async {
    if (_text.trim().isEmpty || _adopting) return;
    setState(() => _adopting = true);
    final existing = widget.word.mnemonic.trim();
    final content = _text.trim();
    final next = _skill == AiWordSkill.mnemonic || existing.isEmpty
        ? content
        : '$existing\n\n$content';
    try {
      await LibraryRepository().updateWordMnemonic(
        wordId: widget.word.id,
        mnemonic: next,
        mnemonicTag: 'AI',
      );
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已写入我的助记'),
          duration: Duration(milliseconds: 1500),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _adopting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('写入失败：$error'),
          duration: const Duration(milliseconds: 1800),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FluidSheetGrabber(),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(
                    widget.word.spelling,
                    style: TextStyle(
                      fontSize: 23,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                if (widget.word.phonetic.isNotEmpty)
                  Text(
                    widget.word.phonetic,
                    style: TextStyle(fontSize: 11.5, color: p.textFaint),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final skill in AiWordSkill.values) ...[
                    _SkillChip(
                      label: skill.label,
                      selected: _skill == skill,
                      onTap: () => _selectSkill(skill),
                    ),
                    if (skill != AiWordSkill.values.last)
                      const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            if (_skill == AiWordSkill.correction) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _sentenceController,
                minLines: 2,
                maxLines: 3,
                autofocus: false,
                style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                decoration: InputDecoration(
                  hintText: '输入你用这个单词造的英文句子…',
                  hintStyle: TextStyle(fontSize: 12, color: p.textFaint),
                  filled: true,
                  fillColor: p.insetFill,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: p.outline, width: 0.5),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: p.outline, width: 0.5),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: p.primary, width: 1),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FluidPressable(
                pressedScale: 0.95,
                onTap: _submitCorrection,
                child: Container(
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.primaryBorder, width: 0.5),
                  ),
                  child: Text(
                    '开始批改',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.primaryGlow,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: _buildContent(context),
              ),
            ),
            if (_text.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (_fromCache)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: p.insetFill,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '本地缓存',
                        style: TextStyle(fontSize: 9.5, color: p.textFaint),
                      ),
                    ),
                  const Spacer(),
                  if (_fromCache)
                    TextButton(
                      onPressed: () => _loadForSkill(force: true),
                      child: Text(
                        '重新生成',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.primaryGlow,
                        ),
                      ),
                    ),
                  TextButton(
                    onPressed: _copy,
                    child: Text(
                      '复制',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              FluidPressable(
                pressedScale: 0.97,
                onTap: _adopting ? null : _adopt,
                child: Container(
                  width: double.infinity,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: _adopting
                      ? SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.onPrimary,
                          ),
                        )
                      : Text(
                          _skill == AiWordSkill.mnemonic
                              ? '采纳写入我的助记'
                              : '追加到我的助记',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.onPrimary,
                          ),
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final p = context.palette;
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 34),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: p.primaryGlow,
            ),
          ),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          children: [
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: p.again,
              ),
            ),
            const SizedBox(height: 10),
            if (_skill != AiWordSkill.correction)
              TextButton(
                onPressed: () => _loadForSkill(force: true),
                child: Text(
                  '重试',
                  style: TextStyle(color: p.primaryGlow),
                ),
              ),
          ],
        ),
      );
    }
    if (_text.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            _skill == AiWordSkill.correction && !_streaming
                ? '输入句子后开始批改'
                : '正在生成…',
            style: TextStyle(fontSize: 12, color: p.textSecondary),
          ),
        ),
      );
    }
    return SelectableText(
      _text,
      style: TextStyle(
        fontSize: 12.5,
        height: 1.65,
        color: p.textPrimary,
      ),
    );
  }
}

class _SkillChip extends StatelessWidget {
  const _SkillChip({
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
        duration: const Duration(milliseconds: 160),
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
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.primaryGlow : p.textSecondary,
          ),
        ),
      ),
    );
  }
}