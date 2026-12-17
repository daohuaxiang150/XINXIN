import 'dart:math' as math;

/// Review rating aligned with FSRS-7 grades (1=Again, 2=Hard, 3=Good, 4=Easy).
enum FsrsRating {
  again(1),
  hard(2),
  good(3),
  easy(4);

  const FsrsRating(this.value);

  final int value;

  static FsrsRating fromValue(int value) {
    return switch (value) {
      1 => FsrsRating.again,
      2 => FsrsRating.hard,
      3 => FsrsRating.good,
      4 => FsrsRating.easy,
      _ => throw ArgumentError('Invalid FSRS rating value: $value'),
    };
  }
}

/// Card lifecycle state compatible with persisted SQLite `review_states.state`.
enum FsrsCardState {
  learning(1),
  review(2),
  relearning(3);

  const FsrsCardState(this.value);

  final int value;

  static FsrsCardState fromValue(int value) {
    return switch (value) {
      1 => FsrsCardState.learning,
      2 => FsrsCardState.review,
      3 => FsrsCardState.relearning,
      _ => FsrsCardState.learning,
    };
  }
}

/// Core 3-variable FSRS-7 memory state: `(S_long, S_short, D)`.
class Fsrs7MemoryState {
  const Fsrs7MemoryState({
    required this.sLong,
    required this.sShort,
    required this.difficulty,
  });

  final double sLong;
  final double sShort;
  final double difficulty;
}

/// Persistent FSRS-7 card snapshot.
class Fsrs7Card {
  Fsrs7Card({
    required this.cardId,
    this.state = FsrsCardState.learning,
    this.step,
    this.sLong,
    this.sShort,
    this.difficulty,
    DateTime? due,
    this.lastReview,
  }) : due = (due ?? DateTime.now().toUtc()).toUtc();

  final int cardId;
  final FsrsCardState state;
  final int? step;

  /// Long-term stability (`S_long`, stored in `review_states.stability`).
  final double? sLong;

  /// Short-term stability (`S_short`, stored in `review_states.s_short`).
  final double? sShort;

  /// Intrinsic difficulty `D` in `[1.0, 10.0]`.
  final double? difficulty;

  /// Next scheduled review timestamp in UTC.
  final DateTime due;

  /// Exact timestamp of last review in UTC (used for fractional-day elapsed time).
  final DateTime? lastReview;

  bool get isNew => lastReview == null || sLong == null || difficulty == null;

  /// Effective short-term stability (falls back to official `0.8 * S_long`
  /// when migrating legacy FSRS-6 rows that lacked `s_short`).
  double? get effectiveShortStability {
    if (sShort != null) return sShort;
    if (sLong != null) return sLong! * 0.8;
    return null;
  }

  Fsrs7MemoryState? get memoryState {
    if (isNew) return null;
    return Fsrs7MemoryState(
      sLong: sLong!,
      sShort: effectiveShortStability!,
      difficulty: difficulty!,
    );
  }

  Fsrs7Card copyWith({
    int? cardId,
    FsrsCardState? state,
    int? step,
    bool clearStep = false,
    double? sLong,
    double? sShort,
    double? difficulty,
    DateTime? due,
    DateTime? lastReview,
    bool clearLastReview = false,
  }) {
    return Fsrs7Card(
      cardId: cardId ?? this.cardId,
      state: state ?? this.state,
      step: clearStep ? null : (step ?? this.step),
      sLong: sLong ?? this.sLong,
      sShort: sShort ?? this.sShort,
      difficulty: difficulty ?? this.difficulty,
      due: due ?? this.due,
      lastReview: clearLastReview ? null : (lastReview ?? this.lastReview),
    );
  }
}

/// Output of a single FSRS-7 review calculation.
class Fsrs7ReviewResult {
  const Fsrs7ReviewResult({
    required this.card,
    required this.elapsedDays,
    required this.retrievabilityBefore,
    required this.rawIntervalDays,
    required this.scheduledDays,
    required this.s90Days,
  });

  final Fsrs7Card card;

  /// Exact elapsed time in fractional days (`elapsedSeconds / 86400.0`).
  final double elapsedDays;

  /// Raw retrievability `R(t)` right before the review (`0.0` for first review).
  final double retrievabilityBefore;

  /// Exact unrounded interval (days) where `R(t) = desiredRetention`.
  final double rawIntervalDays;

  /// Final cross-day integer interval (days >= 1, with optional gentle fuzz).
  final int scheduledDays;

  /// Effective `S_90` (days until `R` drops to 90% on the mixed FSRS-7 curve).
  final double s90Days;
}

/// Pure-Dart, zero-dependency FSRS-7 engine aligned with the official 34-parameter
/// dual-stability specification in:
/// - `open-spaced-repetition/awesome-fsrs/wiki/The-Algorithm.md`
/// - `open-spaced-repetition/srs-benchmark/blob/main/models/fsrs_v7.py`
class Fsrs7Engine {
  Fsrs7Engine({
    List<double> parameters = defaultParameters,
    double desiredRetention = 0.90,
    this.maximumInterval = 36500,
    this.enableFuzzing = true,
    math.Random? random,
  }) : assert(parameters.length == 34, 'FSRS-7 requires exactly 34 parameters'),
       parameters = List<double>.unmodifiable(parameters),
       desiredRetention = desiredRetention.clamp(0.70, 0.99),
       _random = random ?? math.Random();

  /// Official 34 default FSRS-7 weights (`init_w` in `srs-benchmark/models/fsrs_v7.py`).
  static const List<double> defaultParameters = <double>[
    // w[0..3]: Initial S_long (Again, Hard, Good, Easy)
    0.1104,
    2.2395,
    3.9221,
    11.7841,
    // w[4..6]: Difficulty (D0 base, exp slope, delta_d step)
    6.1686,
    0.6457,
    3.6807,
    // w[7..14]: Long-term stability update block (start = 7)
    1.9795,
    0.0,
    1.3826,
    0.7024,
    0.5999,
    0.8146,
    0.6398,
    1.0,
    // w[15..22]: Short-term stability update block (start = 15)
    1.3207,
    0.6707,
    3.8668,
    0.4416,
    0.0934,
    1.8631,
    0.6162,
    1.0869,
    // w[23..33]: 11-parameter dual-trace forgetting curve
    0.1567,
    0.0801,
    0.2421,
    0.9464,
    0.1433,
    0.7145,
    0.0,
    0.5667,
    0.3734,
    0.5333,
    0.3048,
  ];

  static const double sMin = 1e-6;
  static const double sMax = 36500.0;
  static const double dMin = 1.0;
  static const double dMax = 10.0;

  /// Minimum solvable interval: 1 second in days.
  static const double minIntervalDays = 1.0 / 86400.0;

  static const double _secondsPerDay = 86400.0;
  static const double _millisecondsPerDay = 86400000.0;

  final List<double> parameters;
  final double desiredRetention;
  final int maximumInterval;
  final bool enableFuzzing;
  final math.Random _random;

  /// Short-term recall component `R_short(t)` (shared by the mixed curve and
  /// the short-term stability update).
  double shortComponentRecall(double elapsedDays, double sShort) {
    final t = elapsedDays <= 0.0 ? 0.0 : elapsedDays;
    final ss = sShort.clamp(sMin, sMax);
    final decay1Mag = (parameters[23] * math.pow(ss, parameters[33] - 0.3))
        .clamp(0.01, 0.95);
    final decay1 = -decay1Mag;
    final logBase1 = math.log(math.max(parameters[25], 1e-9));
    final expArg = math.min(logBase1 / decay1, 60.0);
    final factor1 = math.exp(expArg) - 1.0;
    return math.pow((t / ss) * factor1 + 1.0, decay1).toDouble();
  }

  /// Long-term recall component `R_long(t)` with difficulty-modulated timescale.
  double longComponentRecall(
    double elapsedDays,
    double sLong,
    double difficulty,
  ) {
    final t = elapsedDays <= 0.0 ? 0.0 : elapsedDays;
    final sl = sLong.clamp(sMin, sMax);
    final d = difficulty.clamp(dMin, dMax);
    final decay2 = -parameters[24].clamp(0.01, 0.95);
    final factor2 =
        math.pow(math.max(parameters[26], 1e-9), 1.0 / decay2).toDouble() - 1.0;
    final dTimescale = math.exp((d - 5.0) * (parameters[32] - 0.3));
    return math.pow((t / sl) * factor2 * dTimescale + 1.0, decay2).toDouble();
  }

  /// Raw dual-trace mixed forgetting curve `R(t)` in `[0.0, 1.0]`.
  double forgettingCurveRaw(
    double elapsedDays,
    double sLong,
    double sShort,
    double difficulty,
  ) {
    final sl = sLong.clamp(sMin, sMax);
    final ss = sShort.clamp(sMin, sMax);
    final d = difficulty.clamp(dMin, dMax);

    final r1 = shortComponentRecall(elapsedDays, ss);
    final r2 = longComponentRecall(elapsedDays, sl, d);

    final weight1 = parameters[27] * math.pow(ss, -parameters[29]).toDouble();
    final weight2 =
        parameters[28] *
        math.pow(sl, parameters[30]).toDouble() *
        math.exp((d - 5.0) * (parameters[31] - 0.5));
    final wtSum = weight1 + weight2;
    if (wtSum <= 0.0) return 0.0;
    return ((weight1 * r1 + weight2 * r2) / wtSum).clamp(0.0, 1.0);
  }

  /// Official rescaled retrievability (`1e-5 + (1 - 2e-5) * R`) used inside the
  /// stability and difficulty recurrence (`fsrs_v7.py` line 221).
  double forgettingCurveForUpdate(
    double elapsedDays,
    double sLong,
    double sShort,
    double difficulty,
  ) {
    final raw = forgettingCurveRaw(elapsedDays, sLong, sShort, difficulty);
    return raw * (1.0 - 2e-5) + 1e-5;
  }

  /// Computes exact fractional days between two timestamps.
  static double elapsedDaysBetween(DateTime from, DateTime to) {
    final diffMs =
        to.toUtc().millisecondsSinceEpoch - from.toUtc().millisecondsSinceEpoch;
    if (diffMs <= 0) return 0.0;
    return diffMs / _millisecondsPerDay;
  }

  /// Computes exact fractional days from elapsed seconds.
  static double elapsedDaysFromSeconds(double elapsedSeconds) {
    if (elapsedSeconds <= 0.0) return 0.0;
    return elapsedSeconds / _secondsPerDay;
  }

  /// Current retrievability `R(t)` of [card] at [now] (UTC or local).
  double retrievabilityAt(Fsrs7Card card, {DateTime? now}) {
    final state = card.memoryState;
    if (state == null || card.lastReview == null) return 0.0;
    final t = elapsedDaysBetween(card.lastReview!, now ?? DateTime.now().toUtc());
    return forgettingCurveRaw(t, state.sLong, state.sShort, state.difficulty);
  }

  /// Advances `(S_long, S_short, D)` by one review event using exact fractional
  /// [elapsedDays]. Pass `previous == null` for a card's very first review.
  Fsrs7MemoryState stepState({
    required Fsrs7MemoryState? previous,
    required double elapsedDays,
    required FsrsRating rating,
  }) {
    final g = rating.value;
    if (previous == null) {
      final initSLong = parameters[g - 1].clamp(sMin, sMax);
      final initSShort = (0.8 * initSLong).clamp(sMin, sMax);
      final initD = _initDifficultyRaw(g).clamp(dMin, dMax);
      return Fsrs7MemoryState(
        sLong: initSLong,
        sShort: initSShort,
        difficulty: initD,
      );
    }

    final t = elapsedDays < 0.0 ? 0.0 : elapsedDays;
    final lastSLong = previous.sLong.clamp(sMin, sMax);
    final lastSShort = previous.sShort.clamp(sMin, sMax);
    final lastD = previous.difficulty.clamp(dMin, dMax);

    final retr = forgettingCurveForUpdate(t, lastSLong, lastSShort, lastD);
    final updSLong = _nextStability(lastSLong, lastD, retr, g, 7);

    final r1 = shortComponentRecall(t, lastSShort);
    var updSShort = _nextStability(lastSShort, lastD, r1, g, 15);
    if (rating == FsrsRating.again) {
      updSShort = math.min(updSShort, 0.8 * updSLong);
    }

    final updD = _nextDifficulty(lastD, g, retr);

    return Fsrs7MemoryState(
      sLong: updSLong.clamp(sMin, sMax),
      sShort: updSShort.clamp(sMin, sMax),
      difficulty: updD.clamp(dMin, dMax),
    );
  }

  /// Numerically inverts `R(t, sLong, sShort, difficulty) = targetRetention`
  /// using safeguarded Newton-Raphson in `u = ln(t)` space with bisection
  /// fallback. Always converges monotonically in ~6–12 iterations.
  double solveIntervalDays({
    required double sLong,
    required double sShort,
    required double difficulty,
    double? targetRetention,
  }) {
    final target = (targetRetention ?? desiredRetention).clamp(0.01, 0.9999);
    final sl = sLong.clamp(sMin, sMax);
    final ss = sShort.clamp(sMin, sMax);
    final d = difficulty.clamp(dMin, dMax);
    final maxT = maximumInterval.toDouble();

    final decay1Mag = (parameters[23] * math.pow(ss, parameters[33] - 0.3))
        .clamp(0.01, 0.95);
    final decay1 = -decay1Mag;
    final factor1 =
        math.exp(math.min(math.log(math.max(parameters[25], 1e-9)) / decay1, 60.0)) -
        1.0;
    final a1 = factor1 / ss;

    final decay2 = -parameters[24].clamp(0.01, 0.95);
    final factor2 =
        math.pow(math.max(parameters[26], 1e-9), 1.0 / decay2).toDouble() - 1.0;
    final dTimescale = math.exp((d - 5.0) * (parameters[32] - 0.3));
    final a2 = factor2 * dTimescale / sl;

    final weight1 = parameters[27] * math.pow(ss, -parameters[29]).toDouble();
    final weight2 =
        parameters[28] *
        math.pow(sl, parameters[30]).toDouble() *
        math.exp((d - 5.0) * (parameters[31] - 0.5));
    final wtSum = math.max(weight1 + weight2, 1e-12);

    double evalR(double t) {
      final i1 = math.max(a1 * t + 1.0, 1e-12);
      final i2 = math.max(a2 * t + 1.0, 1e-12);
      return (weight1 * math.pow(i1, decay1) + weight2 * math.pow(i2, decay2)) /
          wtSum;
    }

    if (evalR(minIntervalDays) <= target) return minIntervalDays;
    if (evalR(maxT) >= target) return maxT;

    var lo = math.log(minIntervalDays);
    var hi = math.log(maxT);
    var u = math.log(sl.clamp(minIntervalDays, maxT));

    for (var iter = 0; iter < 40; iter++) {
      final t = math.exp(u);
      final i1 = math.max(a1 * t + 1.0, 1e-12);
      final i2 = math.max(a2 * t + 1.0, 1e-12);
      final r1 = math.pow(i1, decay1).toDouble();
      final r2 = math.pow(i2, decay2).toDouble();
      final r = (weight1 * r1 + weight2 * r2) / wtSum;
      final diff = r - target;

      if (diff.abs() < 1e-9 || (hi - lo) < 1e-9) {
        return t.clamp(minIntervalDays, maxT);
      }

      if (diff > 0) {
        lo = u;
      } else {
        hi = u;
      }

      final dr1 = decay1 * math.pow(i1, decay1 - 1.0).toDouble() * a1;
      final dr2 = decay2 * math.pow(i2, decay2 - 1.0).toDouble() * a2;
      final drDt = (weight1 * dr1 + weight2 * dr2) / wtSum;
      final dfDu = drDt * t;

      final double nextU;
      if (dfDu.isFinite && dfDu < -1e-14) {
        final newtonU = u - diff / dfDu;
        if (newtonU.isFinite && newtonU > lo && newtonU < hi) {
          nextU = newtonU;
        } else {
          nextU = 0.5 * (lo + hi);
        }
      } else {
        nextU = 0.5 * (lo + hi);
      }
      u = nextU;
    }

    return math.exp(0.5 * (lo + hi)).clamp(minIntervalDays, maxT);
  }

  /// Effective `S_90` (days for retrievability to fall from 100% to 90%).
  double computeS90({
    required double sLong,
    required double sShort,
    required double difficulty,
  }) {
    return solveIntervalDays(
      sLong: sLong,
      sShort: sShort,
      difficulty: difficulty,
      targetRetention: 0.90,
    );
  }

  /// Expected critical forgetting date where `R(t)` reaches [desiredRetention].
  DateTime? criticalForgettingDate(Fsrs7Card card) {
    final state = card.memoryState;
    if (state == null || card.lastReview == null) return null;
    final days = solveIntervalDays(
      sLong: state.sLong,
      sShort: state.sShort,
      difficulty: state.difficulty,
    );
    final ms = (days * _millisecondsPerDay).round();
    return card.lastReview!.add(Duration(milliseconds: ms));
  }

  /// Gentle FSRS-style fuzzing for cross-day intervals > 2.5 days (±3%~5%)
  /// to prevent review clumping without distorting monotonicity.
  int scheduleCrossDayInterval(
    double rawIntervalDays, {
    bool applyFuzz = true,
    int minDays = 1,
  }) {
    final clampedRaw = rawIntervalDays.clamp(0.0, maximumInterval.toDouble());
    final baseDays = clampedRaw.round().clamp(minDays, maximumInterval);
    if (!applyFuzz || !enableFuzzing || clampedRaw <= 2.5) {
      return baseDays;
    }

    final pct = clampedRaw < 10.0
        ? 0.05
        : (clampedRaw < 30.0 ? 0.04 : 0.035);
    final span = math.max(clampedRaw * pct, clampedRaw >= 5.0 ? 0.6 : 0.0);
    final minAllowed = math.max(
      math.max(minDays, 2),
      (clampedRaw - span).round(),
    );
    final maxAllowed = math.min(maximumInterval, (clampedRaw + span).round());
    if (maxAllowed <= minAllowed) return minAllowed;
    return minAllowed + _random.nextInt(maxAllowed - minAllowed + 1);
  }

  /// Computes local calendar midnight [daysFromToday] days after [nowUtc],
  /// converted back to UTC, so cards become due at day rollover while keeping
  /// `lastReview` exact to the millisecond for fractional-day FSRS-7 math.
  static DateTime crossDayDueUtc(DateTime nowUtc, int daysFromToday) {
    final local = nowUtc.toLocal();
    final targetLocalDay = DateTime(
      local.year,
      local.month,
      local.day,
    ).add(Duration(days: math.max(1, daysFromToday)));
    return targetLocalDay.toUtc();
  }

  /// Reviews [card] at [now] and returns the updated FSRS-7 state and interval.
  ///
  /// When [graduating] is `false` (card stays in same-day consolidation), `due`
  /// stays at [now] so the card remains immediately eligible after restart, and
  /// `state` transitions to `learning`/`relearning`. When [graduating] is `true`,
  /// `due` is scheduled to the cross-day date (`scheduledDays` >= 1) and `state`
  /// becomes `FsrsCardState.review`.
  Fsrs7ReviewResult review(
    Fsrs7Card card,
    FsrsRating rating, {
    DateTime? now,
    bool applyFuzz = true,
    bool graduating = true,
    int? minScheduledDays,
  }) {
    final nowUtc = (now ?? DateTime.now().toUtc()).toUtc();
    final previous = card.memoryState;
    final elapsedDays = card.lastReview == null
        ? 0.0
        : elapsedDaysBetween(card.lastReview!, nowUtc);
    final retrBefore = previous == null
        ? 0.0
        : forgettingCurveRaw(
            elapsedDays,
            previous.sLong,
            previous.sShort,
            previous.difficulty,
          );

    final nextState = stepState(
      previous: previous,
      elapsedDays: elapsedDays,
      rating: rating,
    );

    final rawInterval = solveIntervalDays(
      sLong: nextState.sLong,
      sShort: nextState.sShort,
      difficulty: nextState.difficulty,
    );
    final s90 = computeS90(
      sLong: nextState.sLong,
      sShort: nextState.sShort,
      difficulty: nextState.difficulty,
    );

    final minDays = minScheduledDays ?? 1;
    final scheduledDays = rating == FsrsRating.again
        ? math.max(minDays, 1)
        : scheduleCrossDayInterval(
            rawInterval,
            applyFuzz: applyFuzz,
            minDays: minDays,
          );

    final FsrsCardState nextCardState;
    final DateTime nextDue;
    if (graduating) {
      nextCardState = FsrsCardState.review;
      nextDue = crossDayDueUtc(nowUtc, scheduledDays);
    } else {
      nextCardState = card.state == FsrsCardState.review ||
              rating == FsrsRating.again
          ? (card.isNew ? FsrsCardState.learning : FsrsCardState.relearning)
          : card.state;
      nextDue = nowUtc;
    }

    final updatedCard = card.copyWith(
      state: nextCardState,
      clearStep: graduating,
      sLong: nextState.sLong,
      sShort: nextState.sShort,
      difficulty: nextState.difficulty,
      due: nextDue,
      lastReview: nowUtc,
    );

    return Fsrs7ReviewResult(
      card: updatedCard,
      elapsedDays: elapsedDays,
      retrievabilityBefore: retrBefore,
      rawIntervalDays: rawInterval,
      scheduledDays: scheduledDays,
      s90Days: s90,
    );
  }

  double _initDifficultyRaw(int ratingValue) {
    return parameters[4] - math.exp(parameters[5] * (ratingValue - 1)) + 1.0;
  }

  double _nextDifficulty(double lastD, int ratingValue, double retention) {
    var deltaD = -parameters[6] * (ratingValue - 3);
    if (ratingValue == 1) {
      deltaD = deltaD * (retention + 0.1);
    }
    final damped = lastD + deltaD * (10.0 - lastD) / 9.0;
    final reverted = 0.01 * _initDifficultyRaw(4) + 0.99 * damped;
    return reverted.clamp(dMin, dMax);
  }

  double _nextStability(
    double lastS,
    double lastD,
    double r,
    int ratingValue,
    int start,
  ) {
    final hardPenalty = ratingValue == 2 ? parameters[start + 6] : 1.0;
    final easyBonus = ratingValue == 4 ? parameters[start + 7] : 1.0;

    final newSFail =
        parameters[start + 3] *
        (math.pow(lastS + 1.0, parameters[start + 4]).toDouble() - 1.0) *
        math.exp((1.0 - r) * parameters[start + 5]);
    final pls = math.min(lastS, newSFail);

    if (ratingValue == 1) {
      return pls;
    }

    final sInc =
        math.exp(parameters[start] - 1.5) *
            (11.0 - lastD) *
            math.pow(lastS, -parameters[start + 1]).toDouble() *
            (math.exp((1.0 - r) * parameters[start + 2]) - 1.0) *
            hardPenalty *
            easyBonus +
        1.0;
    return math.max(pls, lastS * sInc);
  }
}
