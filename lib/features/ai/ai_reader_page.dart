import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ai/ai_article_parser.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/article_narrator.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/widgets/adaptive_glass_surface.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/hairline.dart';
import '../../data/ai/ai_article_service.dart';
import '../../data/models/ai_article.dart';
import '../../data/repositories/ai_word_selection_repository.dart';
import 'ai_word_sheet.dart';

class AiReaderPage extends ConsumerStatefulWidget {
  const AiReaderPage.generated({
    super.key,
    required this.request,
  }) : article = null;

  const AiReaderPage.saved({
    super.key,
    required this.article,
  }) : request = null;

  final AiArticleGenerationRequest? request;
  final AiArticle? article;

  @override
  ConsumerState<AiReaderPage> createState() => _AiReaderPageState();
}

class _AiReaderPageState extends ConsumerState<AiReaderPage> {
  late final ArticleNarrator _narrator;
  AiArticleSnapshot _snapshot = const AiArticleSnapshot(
    title: '',
    paragraphs: [],
  );
  bool _streaming = false;
  bool _saved = false;
  String? _error;
  bool _showChinese = true;
  double _speed = 1.0;
  int? _resumeIndex;
  StreamSubscription<AiArticleEvent>? _subscription;

  @override
  void initState() {
    super.initState();
    _narrator = ArticleNarrator();
    final article = widget.article;
    if (article != null) {
      _snapshot = AiArticleSnapshot(
        title: article.title,
        paragraphs: article.paragraphs,
      );
      _saved = true;
    } else if (widget.request != null) {
      _streaming = true;
      _startStreaming();
    }
  }

  void _startStreaming() {
    final request = widget.request;
    if (request == null) return;
    _subscription?.cancel();
    final service = AiArticleService();
    _subscription = service.generate(request).listen(
      (event) {
        if (!mounted) return;
        switch (event) {
          case AiArticleDeltaEvent(:final snapshot):
            setState(() => _snapshot = snapshot);
          case AiArticleCompletedEvent(:final snapshot):
            setState(() {
              _snapshot = snapshot;
              _streaming = false;
            });
            unawaited(_save(service, snapshot));
          case AiArticleFailedEvent(:final error):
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

  Future<void> _save(
    AiArticleService service,
    AiArticleSnapshot snapshot,
  ) async {
    if (_saved) return;
    final request = widget.request;
    if (request == null) return;
    _saved = true;
    try {
      await service.save(snapshot: snapshot, request: request);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已保存到文章本'),
          duration: Duration(milliseconds: 1500),
        ),
      );
    } catch (error) {
      _saved = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('保存失败：$error'),
          duration: const Duration(milliseconds: 1800),
        ),
      );
    }
  }

  List<String> get _englishParagraphs {
    return _snapshot.paragraphs
        .map(
          (paragraph) => AiArticleParser.tokenize(
            paragraph.en,
          ).map((token) => token.text).join(),
        )
        .where((text) => text.trim().isNotEmpty)
        .toList(growable: false);
  }

  Future<void> _togglePlay() async {
    final paragraphs = _englishParagraphs;
    if (paragraphs.isEmpty) return;
    if (_narrator.playing.value) {
      final index = _narrator.currentIndex.value;
      _resumeIndex = index < 0 ? 0 : index;
      await _narrator.pause();
      return;
    }
    final accent = ref.read(appSettingsProvider).accent;
    await _narrator.play(
      paragraphs,
      startIndex: _resumeIndex ?? 0,
      accent: accent,
      speed: _speed,
    );
    _resumeIndex = null;
  }

  Future<void> _setSpeed(double speed) async {
    final wasPlaying = _narrator.playing.value;
    final index = _narrator.currentIndex.value;
    setState(() => _speed = speed);
    if (!wasPlaying) return;
    await _narrator.pause();
    if (!mounted) return;
    final accent = ref.read(appSettingsProvider).accent;
    await _narrator.play(
      _englishParagraphs,
      startIndex: index < 0 ? 0 : index,
      accent: accent,
      speed: speed,
    );
  }

  Future<void> _share() async {
    if (_snapshot.paragraphs.isEmpty) return;
    final text = [
      if (_snapshot.title.isNotEmpty) _snapshot.title,
      ..._snapshot.paragraphs.map(
        (paragraph) => '${paragraph.en}\n${paragraph.zh}',
      ),
    ].join('\n\n');
    await SharePlus.instance.share(
      ShareParams(text: text, subject: _snapshot.title),
    );
  }

  Future<void> _openWord(String lemma, String display) async {
    final word = await AiWordSelectionRepository().findWordBySpelling(
      lemma.trim().isEmpty ? display : lemma,
    );
    if (!mounted) return;
    await showAiWordSheet(context: context, spelling: display, word: word);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _narrator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasContent = _snapshot.paragraphs.isNotEmpty;
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        title: Text(
          _snapshot.title.isEmpty ? 'AI 语境精读' : _snapshot.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        actions: [
          _ChinesePill(
            active: _showChinese,
            onTap: () => setState(() => _showChinese = !_showChinese),
          ),
          if (hasContent)
            IconButton(
              onPressed: _share,
              icon: Icon(
                LucideIcons.share2,
                size: 19,
                color: p.textSecondary,
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          if (_error != null)
            _ReaderError(
              message: _error!,
              onRetry: widget.request == null
                  ? null
                  : () {
                      setState(() {
                        _error = null;
                        _snapshot = const AiArticleSnapshot(
                          title: '',
                          paragraphs: [],
                        );
                        _streaming = true;
                      });
                      _startStreaming();
                    },
            )
          else if (_streaming && !hasContent)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: p.primaryGlow,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'AI 正在构思你的专属短文…',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                ],
              ),
            )
          else
            ValueListenableBuilder<int>(
              valueListenable: _narrator.currentIndex,
              builder: (context, currentIndex, _) {
                final children = <Widget>[
                  if (_snapshot.title.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
                      child: Text(
                        _snapshot.title,
                        style: TextStyle(
                          fontSize: 25,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  for (var i = 0; i < _snapshot.paragraphs.length; i++)
                    _ParagraphCard(
                      paragraph: _snapshot.paragraphs[i],
                      index: i,
                      showChinese: _showChinese,
                      isCurrent: currentIndex == i,
                      onWordTap: _openWord,
                    ),
                  if (_streaming)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: p.primaryGlow,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '生成中…',
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ];
                return ListView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    8,
                    20,
                    hasContent && !_streaming ? 138 : 40,
                  ),
                  children: children,
                );
              },
            ),
          if (hasContent && !_streaming)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: _narrator.playing,
                builder: (context, playing, _) {
                  return ValueListenableBuilder<int>(
                    valueListenable: _narrator.currentIndex,
                    builder: (context, currentIndex, _) {
                      return _NarrationBar(
                        playing: playing,
                        currentIndex: currentIndex,
                        total: _snapshot.paragraphs.length,
                        speed: _speed,
                        onToggle: _togglePlay,
                        onSpeed: _setSpeed,
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ReaderError extends StatelessWidget {
  const _ReaderError({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 60),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.triangleAlert, size: 30, color: p.again),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: p.textSecondary,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FluidPressable(
                pressedScale: 0.94,
                onTap: onRetry,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.primaryBorder, width: 0.6),
                  ),
                  child: Text(
                    '重新生成',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.primaryGlow,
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
}

class _ParagraphCard extends StatelessWidget {
  const _ParagraphCard({
    required this.paragraph,
    required this.index,
    required this.showChinese,
    required this.isCurrent,
    required this.onWordTap,
  });

  final AiArticleParagraph paragraph;
  final int index;
  final bool showChinese;
  final bool isCurrent;
  final void Function(String lemma, String display) onWordTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      decoration: BoxDecoration(
        color: isCurrent ? p.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AiMarkedText(
            text: paragraph.en,
            onWordTap: onWordTap,
          ),
          if (showChinese && paragraph.zh.isNotEmpty) ...[
            const SizedBox(height: 9),
            const Hairline(),
            const SizedBox(height: 9),
            Text(
              paragraph.zh,
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: p.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class AiMarkedText extends StatefulWidget {
  const AiMarkedText({
    super.key,
    required this.text,
    required this.onWordTap,
  });

  final String text;
  final void Function(String lemma, String display) onWordTap;

  @override
  State<AiMarkedText> createState() => _AiMarkedTextState();
}

class _AiMarkedTextState extends State<AiMarkedText> {
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    _disposeRecognizers();
    final tokens = AiArticleParser.tokenize(widget.text);
    final spans = <InlineSpan>[];
    for (final token in tokens) {
      if (token.isHighlighted) {
        final recognizer = TapGestureRecognizer()
          ..onTap = () => widget.onWordTap(token.lemma!, token.text);
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(
            text: token.text,
            recognizer: recognizer,
            style: TextStyle(
              color: p.primaryGlow,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.dashed,
              decorationColor: p.primaryGlow,
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: token.text));
      }
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 16.5,
          height: 1.65,
          color: p.textPrimary,
        ),
        children: spans,
      ),
    );
  }
}

class _ChinesePill extends StatelessWidget {
  const _ChinesePill({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: FluidPressable(
        pressedScale: 0.9,
        haptic: FluidHaptic.selection,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: ShapeDecoration(
            color: active ? p.primarySoft : p.insetFill,
            shape: StadiumBorder(
              side: BorderSide(
                color: active ? p.primaryBorder : p.outline,
                width: 1 / dpr,
              ),
            ),
          ),
          child: Text(
            'A中',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.1,
              fontWeight: FontWeight.w600,
              color: active ? p.primaryGlow : p.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _NarrationBar extends StatelessWidget {
  const _NarrationBar({
    required this.playing,
    required this.currentIndex,
    required this.total,
    required this.speed,
    required this.onToggle,
    required this.onSpeed,
  });

  final bool playing;
  final int currentIndex;
  final int total;
  final double speed;
  final VoidCallback onToggle;
  final ValueChanged<double> onSpeed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final current = currentIndex < 0 ? 0 : currentIndex + 1;
    final progress = total == 0 ? 0.0 : current / total;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: AdaptiveGlassSurface(
          variant: GlassVariant.chrome,
          radius: 22,
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          child: Row(
            children: [
              FluidPressable(
                pressedScale: 0.9,
                onTap: onToggle,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: p.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    playing ? LucideIcons.pause : LucideIcons.play,
                    size: 18,
                    color: p.onPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playing
                          ? '正在朗读 · $current / $total 段'
                          : '整篇变速听读',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 3,
                        child: Stack(
                          children: [
                            Container(color: p.outline),
                            FractionallySizedBox(
                              widthFactor: progress.clamp(0.0, 1.0),
                              child: ColoredBox(color: p.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              for (final value in const [0.8, 1.0, 1.2]) ...[
                _SpeedChip(
                  value: value,
                  selected: speed == value,
                  onTap: () => onSpeed(value),
                ),
                if (value != 1.2) const SizedBox(width: 4),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final double value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FluidPressable(
      pressedScale: 0.9,
      haptic: FluidHaptic.selection,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? p.primarySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '${value}x',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.primaryGlow : p.textSecondary,
          ),
        ),
      ),
    );
  }
}