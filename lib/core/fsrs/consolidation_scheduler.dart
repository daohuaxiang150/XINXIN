import 'dart:math' as math;

import 'fsrs7_engine.dart';

/// Persisted same-day consolidation progress for a single word.
class ConsolidationProgress {
  const ConsolidationProgress({
    this.step = 0,
    this.target = 0,
    this.day,
    this.order = 0,
  });

  static const none = ConsolidationProgress();

  /// Completed rounds so far in the current consolidation cycle (`0..target`).
  final int step;

  /// Total rounds required today (`0` means not consolidating / graduated).
  final int target;

  /// Local calendar day (`YYYY-MM-DD`) when this consolidation cycle started.
  final String? day;

  /// Desired re-insertion offset (in cards) used both in-memory and to restore
  /// approximate spacing if the app is killed mid-session.
  final int order;

  bool isActiveForDay(String todayKey) => target > 0 && day == todayKey;

  /// Whether the card is actively in a consolidation sequence (ignoring stale
  /// previous-day rows, which reset cleanly on a new calendar day).
  bool get hasPendingRounds => target > 0 && step < target;

  ConsolidationProgress copyWith({
    int? step,
    int? target,
    String? day,
    bool clearDay = false,
    int? order,
  }) {
    return ConsolidationProgress(
      step: step ?? this.step,
      target: target ?? this.target,
      day: clearDay ? null : (day ?? this.day),
      order: order ?? this.order,
    );
  }
}

/// Outcome of applying a user rating under MoMo-grade stepped consolidation.
class ConsolidationDecision {
  const ConsolidationDecision({
    required this.graduated,
    required this.nextProgress,
    required this.reinsertDelay,
    required this.wasConsolidationReview,
  });

  /// `true` when the card finishes today's session and schedules cross-day via FSRS-7.
  final bool graduated;

  /// New consolidation state to persist into `review_states`.
  final ConsolidationProgress nextProgress;

  /// Number of cards to skip before showing this card again (`0` when graduated).
  final int reinsertDelay;

  /// `true` when this review happened during same-day consolidation (stored as
  /// `revlog.is_consolidation = 1` so True Retention measures genuine cross-day recall).
  final bool wasConsolidationReview;
}

/// Honest, transparent subtitles rendered under the three rating buttons.
class RatingButtonHints {
  const RatingButtonHints({
    required this.good,
    required this.hard,
    required this.again,
  });

  final String good;
  final String hard;
  final String again;
}

/// MoMo-grade multi-round stepped consolidation scheduler designed to work
/// hand-in-hand with [Fsrs7Engine].
class ConsolidationScheduler {
  ConsolidationScheduler({math.Random? random})
    : _random = random ?? math.Random();

  final math.Random _random;

  /// Canonical local calendar day key `YYYY-MM-DD`.
  static String dayKey(DateTime time) {
    final local = time.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '${local.year}-$m-$d';
  }

  /// Normalizes persisted progress against [todayKey]: stale incomplete
  /// consolidation from a previous day clears so the card is evaluated freshly.
  static ConsolidationProgress normalizeForDay(
    ConsolidationProgress progress,
    String todayKey,
  ) {
    if (!progress.isActiveForDay(todayKey) || !progress.hasPendingRounds) {
      return ConsolidationProgress.none;
    }
    return progress;
  }

  /// Decides whether the card graduates cross-day or re-enters today's queue
  /// with stepped spacing.
  ConsolidationDecision evaluate({
    required bool isNewCard,
    required ConsolidationProgress currentProgress,
    required FsrsRating rating,
    required int consolidationRounds,
    required DateTime now,
  }) {
    final rounds = consolidationRounds == 2 ? 2 : 3;
    final today = dayKey(now);
    final active = normalizeForDay(currentProgress, today);
    final inConsolidation = active.isActiveForDay(today);

    // Easy ("太简单 / 标熟"): immediately skips all remaining consolidation rounds.
    if (rating == FsrsRating.easy) {
      return ConsolidationDecision(
        graduated: true,
        nextProgress: ConsolidationProgress.none,
        reinsertDelay: 0,
        wasConsolidationReview: inConsolidation,
      );
    }

    // Again ("不认识"): always forces/resets to round 1 of N (3~5 cards later).
    if (rating == FsrsRating.again) {
      final delay = _randomInRange(3, 5);
      return ConsolidationDecision(
        graduated: false,
        nextProgress: ConsolidationProgress(
          step: 0,
          target: rounds,
          day: today,
          order: delay,
        ),
        reinsertDelay: delay,
        wasConsolidationReview: inConsolidation,
      );
    }

    // Hard ("不确定"):
    if (rating == FsrsRating.hard) {
      if (inConsolidation) {
        // Stay at the current round, re-test after 6~10 cards.
        final delay = _randomInRange(6, 10);
        return ConsolidationDecision(
          graduated: false,
          nextProgress: active.copyWith(order: delay),
          reinsertDelay: delay,
          wasConsolidationReview: true,
        );
      }
      // First encounter: old word -> 1 round; new word -> 2 rounds.
      final target = isNewCard ? 2 : 1;
      final delay = _randomInRange(3, 5);
      return ConsolidationDecision(
        graduated: false,
        nextProgress: ConsolidationProgress(
          step: 0,
          target: target,
          day: today,
          order: delay,
        ),
        reinsertDelay: delay,
        wasConsolidationReview: false,
      );
    }

    // Good ("认识"):
    if (inConsolidation) {
      final nextStep = active.step + 1;
      if (nextStep >= active.target) {
        return const ConsolidationDecision(
          graduated: true,
          nextProgress: ConsolidationProgress.none,
          reinsertDelay: 0,
          wasConsolidationReview: true,
        );
      }
      // Stepped widening gap:
      // Passing round 1 (nextStep == 1) -> 12~20 cards later
      // Passing round 2 (nextStep >= 2) -> 25~35 cards later
      final delay = nextStep == 1
          ? _randomInRange(12, 20)
          : _randomInRange(25, 35);
      return ConsolidationDecision(
        graduated: false,
        nextProgress: active.copyWith(step: nextStep, order: delay),
        reinsertDelay: delay,
        wasConsolidationReview: true,
      );
    }

    // First encounter Good:
    if (isNewCard) {
      // New word must pass 1 long-spaced confirmation round to avoid false familiarity.
      final delay = _randomInRange(12, 20);
      return ConsolidationDecision(
        graduated: false,
        nextProgress: ConsolidationProgress(
          step: 0,
          target: 1,
          day: today,
          order: delay,
        ),
        reinsertDelay: delay,
        wasConsolidationReview: false,
      );
    }

    // Old word first encounter Good -> graduate directly cross-day!
    return const ConsolidationDecision(
      graduated: true,
      nextProgress: ConsolidationProgress.none,
      reinsertDelay: 0,
      wasConsolidationReview: false,
    );
  }

  /// Computes insertion index into the remaining queue (after removing head).
  /// Guarantees interleaving with other cards whenever at least 1 other card remains.
  static int computeInsertIndex({
    required int remainingQueueLength,
    required int delay,
  }) {
    if (remainingQueueLength <= 0) return 0;
    return delay.clamp(1, remainingQueueLength);
  }

  /// Computes honest, deterministic labels for all 4 rating actions.
  static RatingButtonHints previewHints({
    required Fsrs7Engine engine,
    required Fsrs7Card card,
    required ConsolidationProgress currentProgress,
    required int consolidationRounds,
    required DateTime now,
  }) {
    final rounds = consolidationRounds == 2 ? 2 : 3;
    final today = dayKey(now);
    final active = normalizeForDay(currentProgress, today);
    final inConsolidation = active.isActiveForDay(today);

    final goodPreview = engine.review(
      card,
      FsrsRating.good,
      now: now,
      applyFuzz: false,
      graduating: true,
    );
    final hardPreview = engine.review(
      card,
      FsrsRating.hard,
      now: now,
      applyFuzz: false,
      graduating: true,
    );
    final againPreview = engine.review(
      card,
      FsrsRating.again,
      now: now,
      applyFuzz: false,
      graduating: true,
    );

    if (inConsolidation) {
      final nextStep = active.step + 1;
      final goodHint = nextStep >= active.target
          ? '完成今日 · ${formatDays(goodPreview.scheduledDays)}'
          : '继续巩固 $nextStep/${active.target}';
      final hardHint = '本关再练 ${active.step + 1}/${active.target}';
      final againHint = '重回巩固 1/$rounds';
      return RatingButtonHints(
        good: goodHint,
        hard: hardHint,
        again: againHint,
      );
    }

    // First encounter today:
    final goodHint = card.isNew
        ? '今日再巩固'
        : formatDays(goodPreview.scheduledDays);
    final hardHint = '今日 / ${formatDays(hardPreview.scheduledDays)}';
    final againHint = '今日 / ${formatDays(againPreview.scheduledDays)}';
    return RatingButtonHints(
      good: goodHint,
      hard: hardHint,
      again: againHint,
    );
  }

  /// Human-readable cross-day interval label.
  static String formatDays(int days) {
    if (days <= 0) return '今日';
    if (days == 1) return '1 天后';
    if (days < 30) return '$days 天后';
    if (days < 365) {
      final months = (days / 30).round();
      return '$months 个月后';
    }
    final years = (days / 365).toStringAsFixed(1);
    return '$years 年后';
  }

  int _randomInRange(int min, int max) {
    if (max <= min) return min;
    return min + _random.nextInt(max - min + 1);
  }
}
