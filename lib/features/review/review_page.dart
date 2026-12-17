import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/fsrs/consolidation_scheduler.dart';
import '../../core/fsrs/fsrs7_engine.dart';
import '../../core/providers/app_providers.dart';
import '../../core/render/render_quality.dart';
import '../../core/services/audio_service.dart';
import '../../core/theme/momo_colors.dart';
import '../../core/theme/momo_shapes.dart';
import '../../core/theme/momo_theme.dart';
import '../../core/widgets/adaptive_glass_surface.dart';
import '../../core/widgets/fluid_pressable.dart';
import '../../core/widgets/hairline.dart';
import '../../core/widgets/pill_tag.dart';
import '../../core/widgets/squircle_card.dart';
import '../../data/ai/ai_word_assist_service.dart';
import '../../data/models/word.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/review_repository.dart';
import '../ai/ai_context_reading_page.dart';
import '../ai/ai_word_assist_sheet.dart';
import 'memory_mode_sheet.dart';
import 'mnemonic_editor_sheet.dart';
import 'spelling_diff.dart';
import 'study_mode_front_views.dart';
import 'word_memory_profile_sheet.dart';

class ReviewPage extends ConsumerStatefulWidget {
  const ReviewPage({super.key, this.repository, this.libraryRepository});

  final ReviewRepository? repository;
  final LibraryRepository? libraryRepository;

  @override
  ConsumerState<ReviewPage> createState() => _ReviewPageState();
}

class _NormalSessionBackup {
  const _NormalSessionBackup({
    required this.queue,
    required this.undoStack,
    required this.finished,
    required this.sessionTotal,
    required this.revealed,
    required this.deckId,
  });

  final List<ReviewQueueItem> queue;
  final List<_SessionUndoFrame> undoStack;
  final int finished;
  final int sessionTotal;
  final bool revealed;
  final int? deckId;
}

class _SessionUndoFrame {
  const _SessionUndoFrame({
    required this.entry,
    required this.queueBefore,
    required this.finishedBefore,
    required this.revealedBefore,
  });

  final ReviewUndoEntry entry;
  final List<ReviewQueueItem> queueBefore;
  final int finishedBefore;
  final bool revealedBefore;
}

class _ReviewPageState extends ConsumerState<ReviewPage>
    with
        AutomaticKeepAliveClientMixin<ReviewPage>,
        SingleTickerProviderStateMixin {
  late final ReviewRepository _repository =
      widget.repository ?? ReviewRepository();
  late final LibraryRepository _libraryRepository =
      widget.libraryRepository ?? LibraryRepository();
  final ScrollController _answerScrollController = ScrollController();
  final TextEditingController _spellingController = TextEditingController();
  final FocusNode _spellingFocusNode = FocusNode();

  late final AnimationController _ratingBarController;

  List<ReviewQueueItem> _queue = [];
  final List<_SessionUndoFrame> _undoStack = [];
  _NormalSessionBackup? _savedNormalSession;
  bool _isDifficultSession = false;
  bool _loading = true;
  bool _revealed = false;
  bool _showChinese = true;
  bool _slowListening = false;
  bool _showPhoneticHint = false;
  SpellingEvalResult? _spellingResult;
  Timer? _spellingRevealTimer;
  bool _busy = false;
  String? _error;
  String? _floatingNotice;
  Timer? _noticeTimer;
  int _sessionTotal = 0;
  int _finished = 0;
  int _cardTurn = 0;
  DateTime _cardShownAt = DateTime.now();
  RatingButtonHints _hints = const RatingButtonHints(
    good: '今日',
    hard: '今日',
    again: '今日',
  );

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ratingBarController = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    );
    unawaited(_loadQueue());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _spellingRevealTimer?.cancel();
    _spellingController.dispose();
    _spellingFocusNode.dispose();
    _answerScrollController.dispose();
    _ratingBarController.dispose();
    super.dispose();
  }

  void _resetSpellingState({bool keepText = false}) {
    _spellingRevealTimer?.cancel();
    _spellingRevealTimer = null;
    if (!keepText) {
      _spellingController.clear();
    }
    _spellingResult = null;
    _showPhoneticHint = false;
  }

  void _autoSpeakIfListening({bool force = false}) {
    if (_queue.isEmpty || _revealed) return;
    final settings = ref.read(appSettingsProvider);
    if (settings.memoryMode != MemoryMode.listening) return;
    if (!force && ref.read(selectedTabProvider) != 0) return;
    final speed = _slowListening ? 0.75 : 1.0;
    unawaited(_speakCurrent(speed: speed));
  }

  Future<void> _selectMemoryMode() async {
    final current = ref.read(appSettingsProvider).memoryMode;
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showMemoryModeSheet(
      context: context,
      current: current,
    );
    if (picked == null || picked == current || !mounted) return;
    ref.read(appSettingsProvider.notifier).setMemoryMode(picked);
  }

  void _handleMemoryModeChanged(MemoryMode next) {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(AudioService.instance.stop());
    _resetAnswerScroll();
    _animateRatingBar(false);
    setState(() {
      _revealed = false;
      _resetSpellingState();
    });
    _showFloatingNotice('记忆模式：${next.label}');
    if (next == MemoryMode.listening && _queue.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _autoSpeakIfListening(force: true);
      });
    }
  }

  void _submitSpelling() {
    if (_queue.isEmpty || _revealed) return;
    final word = _queue.first.word;
    final input = _spellingController.text;
    if (normalizeSpellingInput(input).isEmpty) {
      _showFloatingNotice('请先输入拼写，或点击下方直接查看答案');
      return;
    }
    final result = evaluateSpelling(input, word.spelling);
    final settings = ref.read(appSettingsProvider);
    _spellingRevealTimer?.cancel();
    setState(() => _spellingResult = result);

    if (result.isCorrect) {
      if (settings.haptics) {
        HapticFeedback.mediumImpact();
      }
      FocusManager.instance.primaryFocus?.unfocus();
      if (settings.autoPronounce) {
        unawaited(_speakCurrent());
      }
      _spellingRevealTimer = Timer(const Duration(milliseconds: 340), () {
        if (!mounted || _revealed) return;
        _revealAnswer(skipAutoPronounce: true);
      });
    } else {
      if (settings.haptics) {
        HapticFeedback.heavyImpact();
      }
    }
  }

  void _retrySpelling() {
    _spellingRevealTimer?.cancel();
    setState(() {
      _spellingController.clear();
      _spellingResult = null;
    });
    _spellingFocusNode.requestFocus();
  }

  void _toggleSlowListening() {
    setState(() => _slowListening = !_slowListening);
    if (_queue.isNotEmpty) {
      unawaited(_speakCurrent(speed: _slowListening ? 0.75 : 1.0));
    }
  }

  void _showFloatingNotice(String message) {
    _noticeTimer?.cancel();
    setState(() => _floatingNotice = message);
    _noticeTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!mounted) return;
      setState(() => _floatingNotice = null);
    });
  }

  RatingButtonHints _computeHints(
    List<ReviewQueueItem> queue, {
    required double desiredRetention,
    required int consolidationRounds,
  }) {
    if (queue.isEmpty) {
      return const RatingButtonHints(
        good: '今日',
        hard: '今日',
        again: '今日',
      );
    }
    return _repository.previewHints(
      queue.first,
      desiredRetention: desiredRetention,
      consolidationRounds: consolidationRounds,
    );
  }

  void _resetAnswerScroll() {
    if (_answerScrollController.hasClients) {
      _answerScrollController.jumpTo(0.0);
    }
  }

  void _animateRatingBar(bool visible) {
    final config = ref.read(fluidMotionConfigProvider);
    final target = visible ? 1.0 : 0.0;
    final spring = visible ? config.uiSpring : config.releaseSpring;
    _ratingBarController.animateWith(
      SpringSimulation(
        spring,
        _ratingBarController.value,
        target,
        _ratingBarController.velocity,
      ),
    );
  }

  Future<void> _loadQueue({bool? difficultMode}) async {
    final settings = ref.read(appSettingsProvider);
    final targetDifficult =
        difficultMode ??
        (ref.read(reviewSessionModeProvider) == ReviewSessionMode.difficult);
    setState(() {
      _loading = true;
      _error = null;
      _isDifficultSession = targetDifficult;
    });
    try {
      final List<ReviewQueueItem> queue;
      final int todayGraduated;
      if (targetDifficult) {
        queue = await _repository.loadDifficultQueue(
          deckId: settings.activeDeckId,
        );
        todayGraduated = 0;
      } else {
        final results = await Future.wait([
          _repository.loadQueue(
            limit: settings.dailyGoal,
            deckId: settings.activeDeckId,
            desiredRetention: settings.desiredRetention,
          ),
          _repository.loadTodayGraduatedCount(deckId: settings.activeDeckId),
        ]);
        queue = results[0] as List<ReviewQueueItem>;
        todayGraduated = results[1] as int;
      }
      if (!mounted) return;
      unawaited(AudioService.instance.stop());
      FocusManager.instance.primaryFocus?.unfocus();
      _resetAnswerScroll();
      _animateRatingBar(false);
      setState(() {
        _queue = queue;
        _undoStack.clear();
        _finished = todayGraduated;
        _sessionTotal = todayGraduated + queue.length;
        _cardTurn += 1;
        _loading = false;
        _revealed = false;
        _showChinese = true;
        _resetSpellingState();
        _cardShownAt = DateTime.now();
        _hints = _computeHints(
          queue,
          desiredRetention: settings.desiredRetention,
          consolidationRounds: settings.consolidationRounds,
        );
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _autoSpeakIfListening();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _handleSessionModeChanged(ReviewSessionMode next) async {
    final settings = ref.read(appSettingsProvider);
    if (next == ReviewSessionMode.difficult) {
      if (!_isDifficultSession && !_loading && _error == null) {
        _savedNormalSession = _NormalSessionBackup(
          queue: _queue.map((e) => e.copySnapshot()).toList(),
          undoStack: List<_SessionUndoFrame>.from(_undoStack),
          finished: _finished,
          sessionTotal: _sessionTotal,
          revealed: _revealed,
          deckId: settings.activeDeckId,
        );
      }
      await _loadQueue(difficultMode: true);
      if (mounted) {
        _showFloatingNotice(
          _queue.isEmpty ? '当前词书暂无易错词' : '已进入易错专项（${_queue.length} 词）',
        );
      }
    } else {
      final saved = _savedNormalSession;
      _savedNormalSession = null;
      if (saved != null && saved.deckId == settings.activeDeckId) {
        unawaited(AudioService.instance.stop());
        FocusManager.instance.primaryFocus?.unfocus();
        _resetAnswerScroll();
        setState(() {
          _isDifficultSession = false;
          _loading = false;
          _error = null;
          _queue = saved.queue;
          _undoStack
            ..clear()
            ..addAll(saved.undoStack);
          _finished = saved.finished;
          _sessionTotal = saved.sessionTotal;
          _revealed = saved.revealed;
          _showChinese = true;
          _cardTurn += 1;
          _resetSpellingState();
          _cardShownAt = DateTime.now();
          _hints = _computeHints(
            _queue,
            desiredRetention: settings.desiredRetention,
            consolidationRounds: settings.consolidationRounds,
          );
        });
        _animateRatingBar(_revealed);
        _showFloatingNotice('已返回常规复习队列');
      } else {
        await _loadQueue(difficultMode: false);
      }
    }
  }

  Future<void> _editCurrentMnemonic() async {
    if (_queue.isEmpty) return;
    final currentWord = _queue.first.word;
    final edited = await showMnemonicEditorSheet(
      context: context,
      word: currentWord,
    );
    if (edited == null || !mounted) return;
    await _libraryRepository.updateWordMnemonic(
      wordId: currentWord.id,
      mnemonic: edited.content,
      mnemonicTag: edited.tag,
    );
    if (!mounted) return;
    final updatedWord = currentWord.copyWith(
      mnemonic: edited.content,
      mnemonicTag: edited.tag,
      mnemonicCustom: edited.content.isNotEmpty,
    );
    setState(() {
      for (final item in _queue) {
        if (item.word.id == updatedWord.id) {
          item.word = updatedWord;
        }
      }
    });
    _showFloatingNotice(edited.content.isEmpty ? '已清空助记笔记' : '我的助记已保存');
  }

  void _revealAnswer({bool skipAutoPronounce = false}) {
    if (_revealed || _queue.isEmpty) return;
    _spellingRevealTimer?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    final settings = ref.read(appSettingsProvider);
    if (settings.haptics) {
      HapticFeedback.selectionClick();
    }
    if (!skipAutoPronounce && settings.autoPronounce) {
      unawaited(_speakCurrent());
    }
    _resetAnswerScroll();
    setState(() => _revealed = true);
    _animateRatingBar(true);
  }

  Future<void> _speakCurrent({double speed = 1.0}) async {
    if (_queue.isEmpty) return;
    final settings = ref.read(appSettingsProvider);
    await AudioService.instance.speak(
      _queue.first.word,
      accent: settings.accent,
      speed: speed,
    );
  }

  Future<void> _speakExample(Word word, int index) async {
    if (index < 0 || index >= word.examples.length) return;
    final settings = ref.read(appSettingsProvider);
    await AudioService.instance.speakExample(
      word.examples[index],
      wordId: word.id,
      exampleIndex: index,
      accent: settings.accent,
    );
  }

  Future<void> _openMemoryProfile() async {
    if (_queue.isEmpty) return;
    final settings = ref.read(appSettingsProvider);
    final item = _queue.first;
    final profile = _repository.inspectCard(
      item,
      desiredRetention: settings.desiredRetention,
    );
    await showWordMemoryProfileSheet(
      context: context,
      word: item.word,
      profile: profile,
    );
  }

  Future<void> _rate(FsrsRating rating) async {
    if (_queue.isEmpty || _busy) return;
    _busy = true;
    final item = _queue.first;
    final settings = ref.read(appSettingsProvider);
    final queueBefore = _queue.map((e) => e.copySnapshot()).toList();
    final finishedBefore = _finished;
    final revealedBefore = _revealed;
    final reviewMs = DateTime.now()
        .difference(_cardShownAt)
        .inMilliseconds
        .clamp(0, 10 * 60 * 1000);
    final ReviewRateResult result;
    try {
      result = await _repository.rate(
        item: item,
        rating: rating,
        reviewMs: reviewMs,
        desiredRetention: settings.desiredRetention,
        consolidationRounds: settings.consolidationRounds,
      );
    } catch (error) {
      _busy = false;
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存复习记录失败：$error')));
      return;
    }
    _busy = false;
    if (!mounted) return;
    unawaited(AudioService.instance.stop());
    FocusManager.instance.primaryFocus?.unfocus();
    if (rating == FsrsRating.easy && settings.haptics) {
      HapticFeedback.mediumImpact();
    }
    _resetAnswerScroll();
    _animateRatingBar(false);
    setState(() {
      _undoStack.add(
        _SessionUndoFrame(
          entry: result.undoEntry,
          queueBefore: queueBefore,
          finishedBefore: finishedBefore,
          revealedBefore: revealedBefore,
        ),
      );
      if (_undoStack.length > 10) {
        _undoStack.removeAt(0);
      }

      _queue.removeAt(0);
      if (result.decision.graduated) {
        _finished += 1;
      } else {
        final insertAt = ConsolidationScheduler.computeInsertIndex(
          remainingQueueLength: _queue.length,
          delay: result.decision.reinsertDelay,
        );
        _queue.insert(insertAt, item);
      }
      _cardTurn += 1;
      _revealed = false;
      _showChinese = true;
      _resetSpellingState();
      _cardShownAt = DateTime.now();
      _hints = _computeHints(
        _queue,
        desiredRetention: settings.desiredRetention,
        consolidationRounds: settings.consolidationRounds,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _autoSpeakIfListening(force: true);
    });

    if (rating == FsrsRating.easy) {
      final daysLabel = ConsolidationScheduler.formatDays(
        result.fsrsResult.scheduledDays,
      );
      _showFloatingNotice('已标熟「${item.word.spelling}」· $daysLabel复习');
    } else if (!result.decision.graduated &&
        _queue.length == 1 &&
        _queue.first.word.id == item.word.id) {
      _showFloatingNotice(
        '本组仅剩 1 词 · 进入巩固 ${item.consolidation.step + 1}/${item.consolidation.target}',
      );
    }

    // StatsPage refreshes on tab entry (HomeShell._refreshForTab); avoid spawning
    // a background Isolate + SQLite scan during every card-rating animation.
    ref.invalidate(librarySnapshotProvider);
  }

  Future<void> _undoLast() async {
    if (_undoStack.isEmpty || _busy) return;
    _busy = true;
    final frame = _undoStack.last;
    final settings = ref.read(appSettingsProvider);
    try {
      await _repository.undo(frame.entry);
    } catch (error) {
      _busy = false;
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('撤回失败：$error')));
      return;
    }
    _busy = false;
    if (!mounted) return;
    unawaited(AudioService.instance.stop());
    FocusManager.instance.primaryFocus?.unfocus();
    if (settings.haptics) {
      HapticFeedback.lightImpact();
    }
    _resetAnswerScroll();
    setState(() {
      _undoStack.removeLast();
      _queue = frame.queueBefore;
      _finished = frame.finishedBefore;
      _cardTurn += 1;
      _revealed = frame.revealedBefore;
      _showChinese = true;
      _resetSpellingState();
      _cardShownAt = DateTime.now();
      _hints = _computeHints(
        _queue,
        desiredRetention: settings.desiredRetention,
        consolidationRounds: settings.consolidationRounds,
      );
    });
    _animateRatingBar(_revealed);
    _showFloatingNotice('已撤回「${frame.entry.spelling}」的上次打分');
    if (!_revealed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _autoSpeakIfListening(force: true);
      });
    }
    // StatsPage refreshes on tab entry (HomeShell._refreshForTab); avoid spawning
    // a background Isolate + SQLite scan during every card-rating animation.
    ref.invalidate(librarySnapshotProvider);
  }

  Widget _buildContent(
    double bottomPadding, {
    required MemoryMode memoryMode,
    double topPadding = 10,
  }) {
    final p = context.palette;
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: p.primaryGlow,
          ),
        ),
      );
    }
    if (_error != null) {
      return _ReviewErrorState(message: _error!, onRetry: _loadQueue);
    }
    if (_queue.isEmpty) {
      final difficultCount =
          ref.watch(librarySnapshotProvider).asData?.value.difficultCount ?? 0;
      return _ReviewCompleteState(
        finished: _finished,
        isDifficultSession: _isDifficultSession,
        difficultCount: difficultCount,
        canUndo: _undoStack.isNotEmpty,
        onUndo: _undoLast,
        onAgain: _isDifficultSession
            ? () => ref.read(reviewSessionModeProvider.notifier).exitDifficult()
            : _loadQueue,
        onStartDifficult: () =>
            ref.read(reviewSessionModeProvider.notifier).enterDifficult(),
        onGenerateArticle: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const AiContextReadingPage(),
            ),
          );
        },
      );
    }

    final item = _queue.first;
    final word = item.word;
    final config = ref.watch(fluidMotionConfigProvider);
    final Widget activeChild;
    if (_revealed) {
      activeChild = _AnswerView(
        key: ValueKey('answer-${word.id}-$_cardTurn'),
        word: word,
        controller: _answerScrollController,
        topPadding: topPadding,
        bottomPadding: bottomPadding,
        showChinese: _showChinese,
        onToggleChinese: () {
          setState(() => _showChinese = !_showChinese);
        },
        onSpeakExample: (idx) => unawaited(_speakExample(word, idx)),
        onEditMnemonic: () => unawaited(_editCurrentMnemonic()),
        onOpenAiAssist: (skill) => unawaited(
          showAiWordAssistSheet(
            context: context,
            word: word,
            initialSkill: skill,
          ),
        ),
      );
    } else {
      activeChild = switch (memoryMode) {
        MemoryMode.enToZh => _RecallPrompt(
          key: ValueKey('prompt-en-${word.id}-$_cardTurn'),
          topInset: topPadding,
          bottomInset: bottomPadding,
          onTap: _revealAnswer,
        ),
        MemoryMode.zhToEn => ZhToEnFrontView(
          key: ValueKey('prompt-zh-${word.id}-$_cardTurn'),
          word: word,
          consolidation: item.consolidation,
          topInset: topPadding,
          bottomInset: bottomPadding,
          onReveal: _revealAnswer,
        ),
        MemoryMode.listening => ListeningFrontView(
          key: ValueKey('prompt-listen-${word.id}-$_cardTurn'),
          word: word,
          consolidation: item.consolidation,
          slowSpeed: _slowListening,
          topInset: topPadding,
          bottomInset: bottomPadding,
          onReplay: () => unawaited(
            _speakCurrent(speed: _slowListening ? 0.75 : 1.0),
          ),
          onToggleSlow: _toggleSlowListening,
          onReveal: _revealAnswer,
        ),
        MemoryMode.spelling => SpellingFrontView(
          key: ValueKey('prompt-spell-${word.id}-$_cardTurn'),
          word: word,
          consolidation: item.consolidation,
          controller: _spellingController,
          focusNode: _spellingFocusNode,
          evalResult: _spellingResult,
          showPhoneticHint: _showPhoneticHint,
          topInset: topPadding,
          bottomInset: bottomPadding,
          onTogglePhonetic: () {
            setState(() => _showPhoneticHint = !_showPhoneticHint);
          },
          onSpeak: _speakCurrent,
          onSubmit: _submitSpelling,
          onRetry: _retrySpelling,
          onReveal: _revealAnswer,
          onInputChanged: (_) {
            if (_spellingResult != null) {
              _spellingRevealTimer?.cancel();
              setState(() => _spellingResult = null);
            }
          },
        ),
      };
    }

    return AnimatedSwitcher(
      duration: config.quickTransitionDuration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(fade),
            child: child,
          ),
        );
      },
      child: activeChild,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<int>(dataRevisionProvider, (previous, next) {
      if (previous != next) {
        _savedNormalSession = null;
        unawaited(_loadQueue());
      }
    });
    ref.listen<int?>(appSettingsProvider.select((value) => value.activeDeckId), (
      previous,
      next,
    ) {
      if (previous != next) {
        _savedNormalSession = null;
        unawaited(_loadQueue());
      }
    });
    ref.listen<ReviewSessionMode>(reviewSessionModeProvider, (previous, next) {
      if (previous != null && previous != next) {
        unawaited(_handleSessionModeChanged(next));
      }
    });
    ref.listen<int>(appSettingsProvider.select((value) => value.dailyGoal), (
      previous,
      next,
    ) {
      if (previous != next && !_isDifficultSession) unawaited(_loadQueue());
    });
    ref.listen<MemoryMode>(
      appSettingsProvider.select((value) => value.memoryMode),
      (previous, next) {
        if (previous != null && previous != next) {
          _handleMemoryModeChanged(next);
        }
      },
    );
    ref.listen<double>(
      appSettingsProvider.select((value) => value.desiredRetention),
      (previous, next) {
        if (previous != next && _queue.isNotEmpty) {
          final rounds = ref.read(appSettingsProvider).consolidationRounds;
          setState(() {
            _hints = _computeHints(
              _queue,
              desiredRetention: next,
              consolidationRounds: rounds,
            );
          });
        }
      },
    );
    ref.listen<int>(
      appSettingsProvider.select((value) => value.consolidationRounds),
      (previous, next) {
        if (previous != next && _queue.isNotEmpty) {
          final retention = ref.read(appSettingsProvider).desiredRetention;
          setState(() {
            _hints = _computeHints(
              _queue,
              desiredRetention: retention,
              consolidationRounds: next,
            );
          });
        }
      },
    );

    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final memoryMode = ref.watch(
      appSettingsProvider.select((s) => s.memoryMode),
    );
    final hasCard = !_loading && _error == null && _queue.isNotEmpty;
    final showWordHeader =
        hasCard && (_revealed || memoryMode == MemoryMode.enToZh);
    // Rating dock floats cleanly above GlassNavBar (62 + 8 + 8 gap = 78).
    final ratingDockBottom = bottomInset + 78;
    // Full bottom clearance: nav (70) + gap (8) + rating dock (64) + breathing room (32).
    final answerBottomPadding = bottomInset + 174;
    final headerTotalHeight =
        topInset + (showWordHeader ? 200 : 62) + (_isDifficultSession ? 38 : 0);
    final p = context.palette;
    final lightBaseColor = ref.watch(
      appSettingsProvider.select((s) => s.lightGradient.baseColor),
    );
    final hasCustomBg = ref.watch(hasCustomBackgroundProvider);
    final headerVeilBase = p.isLight ? lightBaseColor : p.background;
    final currentItem = hasCard ? _queue.first : null;

    return Stack(
      children: [
        if (hasCard)
          Positioned.fill(
            child: _buildContent(
              answerBottomPadding,
              memoryMode: memoryMode,
              topPadding: headerTotalHeight + 8,
            ),
          )
        else
          Positioned.fill(
            child: SafeArea(
              bottom: false,
              child: _buildContent(
                answerBottomPadding,
                memoryMode: memoryMode,
              ),
            ),
          ),
        if (hasCard)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: AnimatedBuilder(
              animation: _answerScrollController,
              builder: (context, child) {
                final offset = _answerScrollController.hasClients
                    ? _answerScrollController.offset
                    : 0.0;
                final fade = (_revealed ? (offset / 28.0) : 0.0).clamp(
                  0.0,
                  1.0,
                );
                return DecoratedBox(
                  decoration: fade > 0.01
                      ? BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: hasCustomBg
                                ? [
                                    (p.isLight ? Colors.white : Colors.black)
                                        .withValues(alpha: 0.42 * fade),
                                    (p.isLight ? Colors.white : Colors.black)
                                        .withValues(alpha: 0.22 * fade),
                                    Colors.transparent,
                                  ]
                                : [
                                    headerVeilBase.withValues(
                                      alpha: 0.94 * fade,
                                    ),
                                    headerVeilBase.withValues(
                                      alpha: 0.78 * fade,
                                    ),
                                    headerVeilBase.withValues(alpha: 0.0),
                                  ],
                            stops: const [0.0, 0.78, 1.0],
                          ),
                        )
                      : const BoxDecoration(),
                  child: child,
                );
              },
              child: Padding(
                padding: EdgeInsets.only(top: topInset, bottom: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ReviewTopBar(
                      current: math.min(_sessionTotal, _finished + 1),
                      total: _sessionTotal,
                      finished: _finished,
                      remaining: _queue.length,
                      isDifficultSession: _isDifficultSession,
                      memoryMode: memoryMode,
                      canUndo: _undoStack.isNotEmpty,
                      onSelectMode: () => unawaited(_selectMemoryMode()),
                      onExitDifficult: () => ref
                          .read(reviewSessionModeProvider.notifier)
                          .exitDifficult(),
                      onUndo: _undoLast,
                      onEasy: () => unawaited(_rate(FsrsRating.easy)),
                      onInspectMemory: () => unawaited(_openMemoryProfile()),
                    ),
                    if (showWordHeader)
                      _WordHeader(
                        word: currentItem!.word,
                        turnKey: '${currentItem.word.id}-$_cardTurn',
                        consolidation: currentItem.consolidation,
                        onSpeak: _speakCurrent,
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (hasCard)
          Positioned(
            left: 16,
            right: 16,
            bottom: ratingDockBottom,
            child: AnimatedBuilder(
              animation: _ratingBarController,
              builder: (context, child) {
                final t = _ratingBarController.value;
                final opacity = t.clamp(0.0, 1.0);
                if (opacity <= 0.005 && !_revealed) {
                  return const SizedBox.shrink();
                }
                final dy = (1.0 - t) * 28.0;
                final scale = 0.96 + 0.04 * opacity;
                return IgnorePointer(
                  ignoring: !_revealed,
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(scale: scale, child: child),
                    ),
                  ),
                );
              },
              child: _FloatingRatingDock(
                hints: _hints,
                repaintListenable: _ratingBarController,
                onRate: _rate,
              ),
            ),
          ),
        Positioned(
          left: 20,
          right: 20,
          bottom: _revealed ? ratingDockBottom + 76 : ratingDockBottom + 10,
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.22),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: _floatingNotice == null
                  ? const SizedBox.shrink()
                  : Center(
                      key: ValueKey(_floatingNotice),
                      child: AdaptiveGlassSurface(
                        variant: GlassVariant.chip,
                        radius: MomoRadius.pill,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Text(
                          _floatingNotice!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: p.textPrimary,
                            fontFeatures: MomoTypography.tabular,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReviewTopBar extends StatelessWidget {
  const _ReviewTopBar({
    required this.current,
    required this.total,
    required this.finished,
    required this.remaining,
    required this.isDifficultSession,
    required this.memoryMode,
    required this.canUndo,
    required this.onSelectMode,
    required this.onExitDifficult,
    required this.onUndo,
    required this.onEasy,
    required this.onInspectMemory,
  });

  final int current;
  final int total;
  final int finished;
  final int remaining;
  final bool isDifficultSession;
  final MemoryMode memoryMode;
  final bool canUndo;
  final VoidCallback onSelectMode;
  final VoidCallback onExitDifficult;
  final VoidCallback onUndo;
  final VoidCallback onEasy;
  final VoidCallback onInspectMemory;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ratio = total <= 0 ? 0.0 : (finished / total).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isDifficultSession) ...[
            Row(
              children: [
                AdaptiveGlassSurface(
                  variant: GlassVariant.chip,
                  radius: MomoRadius.pill,
                  tintColor: p.warm.withValues(alpha: p.isLight ? 0.14 : 0.22),
                  borderColor: p.warm.withValues(alpha: 0.42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.flame, size: 13.5, color: p.warm),
                      const SizedBox(width: 5),
                      Text(
                        '易错专项 · 剩余 $remaining 词',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.warm,
                          fontFeatures: MomoTypography.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _TopGlassChipButton(
                  icon: LucideIcons.logOut,
                  label: '退出专项',
                  semanticLabel: '退出易错词专项，返回常规复习',
                  iconColor: p.textSecondary,
                  onTap: onExitDifficult,
                ),
              ],
            ),
            const SizedBox(height: 7),
          ],
          Row(
            children: [
              SizedBox(
                height: 34,
                child: AdaptiveGlassSurface(
                  variant: GlassVariant.chip,
                  radius: MomoRadius.pill,
                  shadow: p.isLight,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child: Text(
                      '${current.toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                        fontFeatures: MomoTypography.tabular,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _TopGlassChipButton(
                icon: memoryModeIcon(memoryMode),
                label: memoryMode.label,
                semanticLabel: '切换记忆模式，当前为${memoryMode.label}',
                iconColor: p.primaryGlow,
                onTap: onSelectMode,
              ),
              const Spacer(),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.90,
                        end: 1.0,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: canUndo
                    ? Padding(
                        key: const ValueKey('undo-chip'),
                        padding: const EdgeInsets.only(right: 6),
                        child: _TopGlassIconButton(
                          icon: LucideIcons.undo2,
                          semanticLabel: '撤销上次打分',
                          onTap: onUndo,
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('undo-empty')),
              ),
              _TopGlassChipButton(
                icon: LucideIcons.sparkles,
                label: '太简单',
                semanticLabel: '太简单，跳过巩固并标熟',
                iconColor: p.primaryGlow,
                onTap: onEasy,
              ),
              const SizedBox(width: 6),
              _TopGlassIconButton(
                icon: LucideIcons.activity,
                semanticLabel: '查看 FSRS-7 记忆档案',
                onTap: onInspectMemory,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 3.5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: p.trackBg),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: ratio),
                    duration: const Duration(milliseconds: 360),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) {
                      return FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: value,
                        child: ColoredBox(color: p.primary),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopGlassChipButton extends StatelessWidget {
  const _TopGlassChipButton({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final Color? iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: FluidPressable(
        pressedScale: 0.92,
        haptic: FluidHaptic.selection,
        minHitSize: 44,
        onTap: onTap,
        builder: (context, touchState) {
          return SizedBox(
            height: 34,
            child: AdaptiveGlassSurface(
              variant: GlassVariant.chip,
              radius: MomoRadius.pill,
              touchState: touchState,
              shadow: p.isLight,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 13.5, color: iconColor ?? p.textPrimary),
                  const SizedBox(width: 4.5),
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TopGlassIconButton extends StatelessWidget {
  const _TopGlassIconButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: FluidPressable(
        pressedScale: 0.92,
        haptic: FluidHaptic.selection,
        minHitSize: 44,
        onTap: onTap,
        builder: (context, touchState) {
          return SizedBox(
            width: 34,
            height: 34,
            child: AdaptiveGlassSurface(
              variant: GlassVariant.chip,
              radius: MomoRadius.pill,
              touchState: touchState,
              shadow: p.isLight,
              child: Center(
                child: Icon(icon, size: 15, color: p.textPrimary),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WordHeader extends ConsumerWidget {
  const _WordHeader({
    required this.word,
    required this.turnKey,
    required this.consolidation,
    required this.onSpeak,
  });

  final Word word;
  final String turnKey;
  final ConsolidationProgress consolidation;
  final Future<void> Function() onSpeak;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final config = ref.watch(fluidMotionConfigProvider);
    final activeConsolidation = consolidation.hasPendingRounds;
    return SizedBox(
      height: 140,
      width: double.infinity,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedSwitcher(
            duration: config.quickTransitionDuration,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.04, 0),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: Padding(
              key: ValueKey(turnKey),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                word.spelling,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 36,
                  height: 1.08,
                  fontWeight: FontWeight.w600,
                  color: p.primaryGlow,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FluidPressable(
                pressedScale: 0.94,
                haptic: FluidHaptic.selection,
                minHitSize: 44,
                onTap: () => unawaited(onSpeak()),
                builder: (context, touchState) {
                  return AdaptiveGlassSurface(
                    variant: GlassVariant.chip,
                    radius: MomoRadius.pill,
                    touchState: touchState,
                    shadow: p.isLight,
                    padding: const EdgeInsets.fromLTRB(7, 5, 11, 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: ShapeDecoration(
                            color: p.primarySoft,
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            word.accent,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                              color: p.primaryGlow,
                            ),
                          ),
                        ),
                        if (word.phonetic.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 165),
                            child: Text(
                              word.phonetic,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                height: 1.2,
                                color: p.textPrimary,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Icon(
                          LucideIcons.volume2,
                          size: 17,
                          color: p.primaryGlow,
                        ),
                      ],
                    ),
                  );
                },
              ),
              if (activeConsolidation) ...[
                const SizedBox(width: 8),
                MomoPill(
                  label:
                      '巩固 ${consolidation.step + 1}/${consolidation.target}',
                  color: p.hard,
                  background: p.hard.withValues(alpha: p.isLight ? 0.14 : 0.18),
                  borderColor: p.hard.withValues(alpha: p.isLight ? 0.30 : 0.38),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  tabular: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RecallPrompt extends StatelessWidget {
  const _RecallPrompt({
    super.key,
    this.topInset = 0,
    required this.bottomInset,
    required this.onTap,
  });

  final double topInset;
  final double bottomInset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.only(
          top: topInset,
          bottom: math.max(96, bottomInset * 0.55),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '请回忆单词发音和释义',
                style: TextStyle(
                  fontSize: 20,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary.withValues(alpha: 0.9),
                  letterSpacing: -0.15,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '轻触屏幕显示释义与例句',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: p.textSecondary,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewErrorState extends StatelessWidget {
  const _ReviewErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.databaseZap, size: 34, color: p.again),
            const SizedBox(height: 14),
            Text(
              '复习数据加载失败',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              message,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            FluidPressable(
              pressedScale: 0.95,
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                decoration: ShapeDecoration(
                  color: p.primary,
                  shape: squircleShape(radius: MomoRadius.button),
                ),
                child: Text(
                  '重新加载',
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

class _ReviewCompleteState extends StatelessWidget {
  const _ReviewCompleteState({
    required this.finished,
    required this.isDifficultSession,
    required this.difficultCount,
    required this.canUndo,
    required this.onUndo,
    required this.onAgain,
    required this.onStartDifficult,
    required this.onGenerateArticle,
  });

  final int finished;
  final bool isDifficultSession;
  final int difficultCount;
  final bool canUndo;
  final VoidCallback onUndo;
  final VoidCallback onAgain;
  final VoidCallback onStartDifficult;
  final VoidCallback onGenerateArticle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 108),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: p.primarySoft,
                shape: BoxShape.circle,
                border: Border.all(color: p.primaryBorder, width: 0.8),
              ),
              child: Icon(
                LucideIcons.circleCheck,
                size: 32,
                color: p.primaryGlow,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              isDifficultSession ? '易错专项已完成' : '今日复习完成',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
                letterSpacing: -0.25,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isDifficultSession
                  ? (finished > 0
                        ? '本轮已攻克 $finished 个易错词，FSRS-7 进度已同步。'
                        : '当前词书没有待攻克的易错词。')
                  : (finished > 0
                        ? '已牢记 $finished 个单词，保持节奏。'
                        : '今日队列为空，去词库选择新词吧。'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: p.textSecondary,
                fontFeatures: MomoTypography.tabular,
              ),
            ),
            const SizedBox(height: 22),
            if (!isDifficultSession)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: FluidPressable(
                  pressedScale: 0.96,
                  onTap: onGenerateArticle,
                  child: AdaptiveGlassSurface(
                    variant: GlassVariant.prominent,
                    radius: MomoRadius.button,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 13,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.sparkles,
                          size: 16,
                          color: p.primaryGlow,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          '用今日背过的词生成强化短文',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                if (canUndo)
                  _TopGlassChipButton(
                    icon: LucideIcons.undo2,
                    label: '撤回上词',
                    semanticLabel: '撤回最后一个单词的打分',
                    onTap: onUndo,
                  ),
                if (!isDifficultSession && difficultCount > 0)
                  _TopGlassChipButton(
                    icon: LucideIcons.flame,
                    label: '易错专项 ($difficultCount)',
                    semanticLabel: '进入易错词专项复习',
                    iconColor: p.warm,
                    onTap: onStartDifficult,
                  ),
                FluidPressable(
                  pressedScale: 0.95,
                  onTap: onAgain,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 26,
                      vertical: 13,
                    ),
                    decoration: ShapeDecoration(
                      color: p.primary,
                      shape: squircleShape(radius: MomoRadius.button),
                    ),
                    child: Text(
                      isDifficultSession ? '返回常规复习' : '再复习一组',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: p.onPrimary,
                      ),
                    ),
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

class _AnswerView extends StatelessWidget {
  const _AnswerView({
    super.key,
    required this.word,
    required this.controller,
    required this.topPadding,
    required this.bottomPadding,
    required this.showChinese,
    required this.onToggleChinese,
    required this.onSpeakExample,
    required this.onEditMnemonic,
    required this.onOpenAiAssist,
  });

  final Word word;
  final ScrollController controller;
  final double topPadding;
  final double bottomPadding;
  final bool showChinese;
  final VoidCallback onToggleChinese;
  final ValueChanged<int> onSpeakExample;
  final VoidCallback onEditMnemonic;
  final ValueChanged<AiWordSkill> onOpenAiAssist;

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      _AiAssistStrip(onOpen: onOpenAiAssist),
      _DefinitionCard(word: word),
      if (word.examples.isNotEmpty)
        _ExampleCard(
          word: word,
          showChinese: showChinese,
          onToggleChinese: onToggleChinese,
          onSpeakExample: onSpeakExample,
        ),
      if (word.mnemonic.isNotEmpty)
        _MnemonicCard(word: word, onEdit: onEditMnemonic),
      if (word.forms.isNotEmpty) _FormsCard(word: word),
      if (word.mnemonic.isEmpty) _AddMnemonicButton(onTap: onEditMnemonic),
    ];

    // Edge-to-Edge scrolling without ShaderMask so BackdropFilter liquid-glass
    // cards freely sample and refract the full-screen gradient/video backdrop.
    return SingleChildScrollView(
      controller: controller,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(20, topPadding, 20, bottomPadding),
      child: _SpringStaggeredReveal(children: cards),
    );
  }
}

class _AiAssistStrip extends StatelessWidget {
  const _AiAssistStrip({required this.onOpen});

  final ValueChanged<AiWordSkill> onOpen;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _TopGlassChipButton(
            icon: LucideIcons.sparkles,
            label: 'AI 助记',
            semanticLabel: 'AI 生成助记',
            onTap: () => onOpen(AiWordSkill.mnemonic),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _TopGlassChipButton(
            icon: LucideIcons.split,
            label: '形近辨析',
            semanticLabel: 'AI 形近词近义词辨析',
            onTap: () => onOpen(AiWordSkill.discrimination),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _TopGlassChipButton(
            icon: LucideIcons.quote,
            label: 'AI 例句',
            semanticLabel: 'AI 生成新例句',
            onTap: () => onOpen(AiWordSkill.examples),
          ),
        ),
      ],
    );
  }
}

class _SpringStaggeredReveal extends ConsumerStatefulWidget {
  const _SpringStaggeredReveal({required this.children});

  final List<Widget> children;

  @override
  ConsumerState<_SpringStaggeredReveal> createState() =>
      _SpringStaggeredRevealState();
}

class _SpringStaggeredRevealState extends ConsumerState<_SpringStaggeredReveal>
    with TickerProviderStateMixin {
  final List<AnimationController> _controllers = [];
  final List<Timer> _timers = [];

  @override
  void initState() {
    super.initState();
    _initControllers();
  }

  @override
  void didUpdateWidget(covariant _SpringStaggeredReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    while (_controllers.length < widget.children.length) {
      _controllers.add(AnimationController.unbounded(vsync: this, value: 1.0));
    }
  }

  void _initControllers() {
    final config = ref.read(fluidMotionConfigProvider);
    for (var i = 0; i < widget.children.length; i++) {
      final controller = AnimationController.unbounded(vsync: this, value: 0.0);
      _controllers.add(controller);
      final delayMs = config.enableStagger ? i * config.staggerStepMs : 0;
      if (delayMs <= 0) {
        controller.animateWith(SpringSimulation(config.uiSpring, 0.0, 1.0, 0.0));
      } else {
        _timers.add(
          Timer(Duration(milliseconds: delayMs), () {
            if (!mounted) return;
            controller.animateWith(
              SpringSimulation(config.uiSpring, 0.0, 1.0, 0.0),
            );
          }),
        );
      }
    }
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < widget.children.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controllers[i],
                child: widget.children[i],
                builder: (context, child) {
                  final v = _controllers[i].value;
                  return Opacity(
                    opacity: v.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1.0 - v)),
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.15,
            fontWeight: FontWeight.w600,
            color: p.textSecondary,
            letterSpacing: 0.1,
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    );
  }
}

class _DefinitionCard extends StatelessWidget {
  const _DefinitionCard({required this.word});

  final Word word;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      color: p.isLight ? null : p.surfaceElevated,
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardTitle(title: '释义'),
          const SizedBox(height: 12),
          for (var i = 0; i < word.definitions.length; i++) ...[
            if (i != 0) const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                MomoPill(
                  label: word.definitions[i].partOfSpeech,
                  color: p.primaryGlow,
                  background: p.primarySoft,
                  borderColor: p.primaryBorder,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3.5,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    word.definitions[i].meaning,
                    style: TextStyle(
                      fontSize: 16.5,
                      height: 1.46,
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
    );
  }
}

class _ExampleCard extends ConsumerWidget {
  const _ExampleCard({
    required this.word,
    required this.showChinese,
    required this.onToggleChinese,
    required this.onSpeakExample,
  });

  final Word word;
  final bool showChinese;
  final VoidCallback onToggleChinese;
  final ValueChanged<int> onSpeakExample;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final config = ref.watch(fluidMotionConfigProvider);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 16),
      child: ValueListenableBuilder<AudioPlaybackState>(
        valueListenable: AudioService.instance.playbackState,
        builder: (context, audioState, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CardTitle(
                title: '例句 · 轻点朗读',
                trailing: FluidPressable(
                  pressedScale: 0.9,
                  haptic: FluidHaptic.selection,
                  onTap: onToggleChinese,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: ShapeDecoration(
                      color: showChinese ? p.primarySoft : p.insetFill,
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: showChinese ? p.primaryBorder : p.outline,
                          width: 1 / dpr,
                        ),
                      ),
                    ),
                    child: Text(
                      'A中',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: showChinese ? p.primaryGlow : p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < word.examples.length; i++) ...[
                if (i != 0) ...[
                  const SizedBox(height: 13),
                  const Hairline(),
                  const SizedBox(height: 13),
                ],
                _ExampleSentenceRow(
                  word: word,
                  index: i,
                  isPlaying: audioState.isExample(word.id, i),
                  showChinese: showChinese,
                  quickDuration: config.quickTransitionDuration,
                  dpr: dpr,
                  onSpeak: () => onSpeakExample(i),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ExampleSentenceRow extends StatelessWidget {
  const _ExampleSentenceRow({
    required this.word,
    required this.index,
    required this.isPlaying,
    required this.showChinese,
    required this.quickDuration,
    required this.dpr,
    required this.onSpeak,
  });

  final Word word;
  final int index;
  final bool isPlaying;
  final bool showChinese;
  final Duration quickDuration;
  final double dpr;
  final VoidCallback onSpeak;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final example = word.examples[index];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onSpeak,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, right: 6),
                  child: _HighlightedSentence(
                    text: example.en,
                    word: word.spelling,
                  ),
                ),
              ),
            ),
            Semantics(
              button: true,
              label: isPlaying ? '正在朗读例句' : '朗读该例句',
              child: FluidPressable(
                pressedScale: 0.88,
                haptic: FluidHaptic.selection,
                minHitSize: 44,
                onTap: onSpeak,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: isPlaying ? p.primarySoft : p.insetFill,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isPlaying ? p.primaryBorder : p.outline,
                      width: (isPlaying ? 1.2 : 0.9) / dpr,
                    ),
                  ),
                  child: AnimatedScale(
                    scale: isPlaying ? 1.08 : 1.0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      isPlaying ? LucideIcons.audioLines : LucideIcons.volume2,
                      size: 16,
                      color: isPlaying ? p.primaryGlow : p.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        AnimatedSwitcher(
          duration: quickDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) {
            return Stack(
              alignment: Alignment.topLeft,
              children: [
                ...previousChildren,
                ?currentChild,
              ],
            );
          },
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: SizeTransition(
                sizeFactor: animation,
                alignment: Alignment.topLeft,
                child: child,
              ),
            );
          },
          child: (showChinese && example.zh.isNotEmpty)
              ? SizedBox(
                  key: ValueKey('zh-$index'),
                  width: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      example.zh,
                      textAlign: TextAlign.left,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.52,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                )
              : const SizedBox(
                  key: ValueKey('zh-hidden'),
                  width: double.infinity,
                ),
        ),
      ],
    );
  }
}

class _HighlightedSentence extends StatelessWidget {
  const _HighlightedSentence({required this.text, required this.word});

  final String text;
  final String word;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final matches = RegExp(
      RegExp.escape(word),
      caseSensitive: false,
    ).allMatches(text).toList();
    final baseStyle = TextStyle(
      fontSize: 15.5,
      height: 1.54,
      color: p.textPrimary,
    );
    if (matches.isEmpty) {
      return Text(text, style: baseStyle);
    }

    final spans = <TextSpan>[];
    var cursor = 0;
    final highlightStyle = TextStyle(
      fontSize: 15.5,
      height: 1.54,
      color: p.primaryGlow,
      fontWeight: FontWeight.w600,
    );
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: highlightStyle,
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return RichText(
      text: TextSpan(style: baseStyle, children: spans),
    );
  }
}

class _MnemonicCard extends StatelessWidget {
  const _MnemonicCard({required this.word, required this.onEdit});

  final Word word;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      color: p.isLight
          ? Color.alphaBlend(p.primary.withValues(alpha: 0.05), p.surface)
          : Color.alphaBlend(p.primary.withValues(alpha: 0.065), p.surface),
      borderColor: p.primary.withValues(alpha: p.isLight ? 0.20 : 0.22),
      padding: const EdgeInsets.fromLTRB(18, 13, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '助记',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                  letterSpacing: 0.1,
                ),
              ),
              if (word.mnemonicTag.isNotEmpty) ...[
                const SizedBox(width: 7),
                MomoPill(
                  label: word.mnemonicTag,
                  color: p.primaryGlow,
                  background: p.primarySoft,
                  borderColor: p.primaryBorder,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                ),
              ],
              const Spacer(),
              Semantics(
                button: true,
                label: '编辑我的助记笔记',
                child: FluidPressable(
                  pressedScale: 0.88,
                  haptic: FluidHaptic.selection,
                  minHitSize: 38,
                  onTap: onEdit,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: p.primarySoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.pencil,
                      size: 13.5,
                      color: p.primaryGlow,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2.5),
                child: Icon(
                  LucideIcons.sparkles,
                  size: 16,
                  color: p.primaryGlow,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  word.mnemonic,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.56,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddMnemonicButton extends StatelessWidget {
  const _AddMnemonicButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(LucideIcons.plus, size: 15, color: p.primaryGlow),
          const SizedBox(width: 6),
          Text(
            '添加我的助记',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _FormsCard extends StatelessWidget {
  const _FormsCard({required this.word});

  final Word word;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SquircleCard(
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardTitle(title: '词形变化'),
          const SizedBox(height: 11),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final form in word.forms)
                MomoPill(
                  label: form,
                  color: p.textPrimary,
                  background: p.insetFill,
                  borderColor: p.outline,
                  fontSize: 12,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FloatingRatingDock extends StatelessWidget {
  const _FloatingRatingDock({
    required this.hints,
    required this.repaintListenable,
    required this.onRate,
  });

  final RatingButtonHints hints;
  final Listenable repaintListenable;
  final ValueChanged<FsrsRating> onRate;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const outerRadius = 22.0;
    const dockPadding = 5.0;
    final buttonRadius = MomoRadius.concentric(outerRadius, dockPadding);

    return AdaptiveGlassSurface(
      variant: GlassVariant.chrome,
      radius: outerRadius,
      padding: const EdgeInsets.all(dockPadding),
      repaintListenable: repaintListenable,
      child: Row(
        children: [
          _RatingButton(
            title: '认识',
            interval: hints.good,
            accent: p.good,
            radius: buttonRadius,
            onTap: () => onRate(FsrsRating.good),
          ),
          const SizedBox(width: 5),
          _RatingButton(
            title: '不确定',
            interval: hints.hard,
            accent: p.hard,
            radius: buttonRadius,
            onTap: () => onRate(FsrsRating.hard),
          ),
          const SizedBox(width: 5),
          _RatingButton(
            title: '不认识',
            interval: hints.again,
            accent: p.again,
            radius: buttonRadius,
            onTap: () => onRate(FsrsRating.again),
          ),
        ],
      ),
    );
  }
}

class _RatingButton extends ConsumerWidget {
  const _RatingButton({
    required this.title,
    required this.interval,
    required this.accent,
    required this.radius,
    required this.onTap,
  });

  final String title;
  final String interval;
  final Color accent;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final quality = ref.watch(renderQualityProvider);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final isQuality = quality == RenderQuality.quality;
    return Expanded(
      child: FluidPressable(
        pressedScale: 0.94,
        haptic: FluidHaptic.light,
        onTap: onTap,
        builder: (context, touchState) {
          return ValueListenableBuilder(
            valueListenable: touchState,
            builder: (context, touch, _) {
              final glow = isQuality ? touch.intensity : 0.0;
              return Container(
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: ShapeDecoration(
                  gradient: isQuality
                      ? LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color.alphaBlend(
                              Colors.white.withValues(
                                alpha: (p.isLight ? 0.34 : 0.12) + 0.16 * glow,
                              ),
                              accent.withValues(
                                alpha: p.isLight ? 0.14 : 0.20,
                              ),
                            ),
                            accent.withValues(alpha: p.isLight ? 0.10 : 0.13),
                          ],
                        )
                      : null,
                  color: isQuality
                      ? null
                      : accent.withValues(alpha: p.isLight ? 0.12 : 0.15),
                  shape: squircleShape(
                    radius: radius,
                    color: accent.withValues(
                      alpha: p.isLight
                          ? (isQuality ? 0.34 : 0.24)
                          : (isQuality ? 0.50 : 0.40),
                    ),
                    width: (isQuality ? 1.1 : 1.0) / dpr,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.12,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 3.5),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        interval,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.1,
                          fontWeight: FontWeight.w500,
                          color: accent.withValues(alpha: 0.90),
                          fontFeatures: MomoTypography.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
