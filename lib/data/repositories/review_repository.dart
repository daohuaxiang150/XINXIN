import 'dart:math' as math;

import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import '../../core/fsrs/consolidation_scheduler.dart';
import '../../core/fsrs/fsrs7_engine.dart';
import '../db/app_database.dart';
import '../models/word.dart';

class ReviewQueueItem {
  ReviewQueueItem({
    required this.word,
    required this.card,
    required this.reps,
    required this.lapses,
    this.consolidation = ConsolidationProgress.none,
  });

  Word word;
  Fsrs7Card card;
  int reps;
  int lapses;
  ConsolidationProgress consolidation;

  bool get isNew => card.isNew;

  bool isConsolidatingOn(DateTime now) {
    final today = ConsolidationScheduler.dayKey(now);
    return ConsolidationScheduler.normalizeForDay(consolidation, today)
        .isActiveForDay(today);
  }

  ReviewQueueItem copySnapshot() {
    return ReviewQueueItem(
      word: word,
      card: card.copyWith(),
      reps: reps,
      lapses: lapses,
      consolidation: consolidation,
    );
  }
}

/// Complete, traceless snapshot enabling single-tap Undo of the last rating.
class ReviewUndoEntry {
  const ReviewUndoEntry({
    required this.wordId,
    required this.spelling,
    required this.hadReviewStateRow,
    required this.previousReviewStateRow,
    required this.insertedRevlogId,
    required this.previousCard,
    required this.previousReps,
    required this.previousLapses,
    required this.previousConsolidation,
    required this.appliedRating,
    required this.graduated,
  });

  final int wordId;
  final String spelling;
  final bool hadReviewStateRow;
  final Map<String, Object?>? previousReviewStateRow;
  final int insertedRevlogId;
  final Fsrs7Card previousCard;
  final int previousReps;
  final int previousLapses;
  final ConsolidationProgress previousConsolidation;
  final FsrsRating appliedRating;
  final bool graduated;
}

class ReviewRateResult {
  const ReviewRateResult({
    required this.decision,
    required this.fsrsResult,
    required this.undoEntry,
  });

  final ConsolidationDecision decision;
  final Fsrs7ReviewResult fsrsResult;
  final ReviewUndoEntry undoEntry;
}

/// Real-time FSRS-7 memory profile for the current word sheet.
class WordMemoryProfile {
  const WordMemoryProfile({
    required this.isNew,
    required this.retrievability,
    required this.sLong,
    required this.sShort,
    required this.s90,
    required this.difficulty,
    required this.reps,
    required this.lapses,
    required this.lastReview,
    required this.due,
    required this.criticalDate,
    required this.desiredRetention,
    required this.consolidation,
    required this.horizonDays,
    required this.curvePoints,
  });

  final bool isNew;
  final double retrievability;
  final double? sLong;
  final double? sShort;
  final double? s90;
  final double? difficulty;
  final int reps;
  final int lapses;
  final DateTime? lastReview;
  final DateTime due;
  final DateTime? criticalDate;
  final double desiredRetention;
  final ConsolidationProgress consolidation;

  /// Adaptive prediction span in days (`14`, `30`, or `90`) tailored to `S_90`.
  final int horizonDays;

  /// 15 evenly spaced predicted FSRS-7 retrievability points across `0..horizonDays`.
  final List<double> curvePoints;
}

class ReviewRepository {
  ReviewRepository({
    AppDatabase? database,
    ConsolidationScheduler? consolidationScheduler,
    math.Random? random,
  }) : _database = database ?? AppDatabase.instance,
       _consolidation =
           consolidationScheduler ?? ConsolidationScheduler(random: random),
       _random = random;

  final AppDatabase _database;
  final ConsolidationScheduler _consolidation;
  final math.Random? _random;

  Fsrs7Engine engineFor(double desiredRetention, {bool enableFuzzing = true}) {
    return Fsrs7Engine(
      desiredRetention: desiredRetention.clamp(0.80, 0.97),
      enableFuzzing: enableFuzzing,
      random: _random,
    );
  }

  /// Number of distinct words that have already graduated cross-day today.
  /// Used to keep top progress (`今日 X / Y`) continuous across app restarts.
  Future<int> loadTodayGraduatedCount({int? deckId, DateTime? now}) async {
    final db = await _database.database;
    final localNow = (now ?? DateTime.now()).toLocal();
    final todayStart = DateTime(localNow.year, localNow.month, localNow.day);
    final tomorrowStart = todayStart.add(const Duration(days: 1));
    final sql = StringBuffer('''
      SELECT COUNT(DISTINCT r.word_id) AS c
      FROM revlog r
    ''');
    final args = <Object?>[
      todayStart.millisecondsSinceEpoch,
      tomorrowStart.millisecondsSinceEpoch,
    ];
    if (deckId != null) {
      sql.write('JOIN words w ON w.id = r.word_id ');
      sql.write('WHERE r.reviewed_at >= ? AND r.due >= ? AND w.deck_id = ?');
      args.add(deckId);
    } else {
      sql.write('WHERE r.reviewed_at >= ? AND r.due >= ?');
    }
    final rows = await db.rawQuery(sql.toString(), args);
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  Future<List<ReviewQueueItem>> loadQueue({
    required int limit,
    int? deckId,
    double desiredRetention = 0.90,
    DateTime? now,
  }) async {
    final db = await _database.database;
    final nowUtc = (now ?? DateTime.now().toUtc()).toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final localNow = nowUtc.toLocal();
    final todayStartMs = DateTime(
      localNow.year,
      localNow.month,
      localNow.day,
    ).millisecondsSinceEpoch;
    final todayKey = ConsolidationScheduler.dayKey(nowUtc);

    int? validDeckId;
    if (deckId != null) {
      final exists = await db.query(
        'decks',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [deckId],
        limit: 1,
      );
      if (exists.isNotEmpty) validDeckId = deckId;
    }
    final deckClause = validDeckId == null ? '' : ' AND w.deck_id = ?';

    final seqRow = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM revlog WHERE reviewed_at >= ?',
      [todayStartMs],
    );
    final currentSeq = (seqRow.first['c'] as num?)?.toInt() ?? 0;

    // 1. Always load today's unfinished consolidation cards first (never truncated
    //    by daily limit so killing the app mid-consolidation never drops progress).
    final consolidatingRows = await db.rawQuery(
      '''
      SELECT w.*,
             rs.state AS rs_state,
             rs.step AS rs_step,
             rs.stability AS rs_stability,
             rs.s_short AS rs_s_short,
             rs.difficulty AS rs_difficulty,
             rs.due AS rs_due,
             rs.last_review AS rs_last_review,
             rs.reps AS rs_reps,
             rs.lapses AS rs_lapses,
             rs.consolidation_step AS rs_c_step,
             rs.consolidation_target AS rs_c_target,
             rs.consolidation_day AS rs_c_day,
             rs.consolidation_order AS rs_c_order
      FROM words w
      JOIN review_states rs ON rs.word_id = w.id
      WHERE w.selected = 1$deckClause
        AND rs.consolidation_target > 0
        AND rs.consolidation_day = ?
        AND rs.consolidation_step < rs.consolidation_target
      ORDER BY rs.consolidation_order ASC, rs.updated_at ASC
      ''',
      [?validDeckId, todayKey],
    );
    final consolidatingItems = consolidatingRows
        .map((row) => _itemFromStateRow(row, nowMs: nowMs, todayKey: todayKey))
        .toList();
    final consolidatingIds = {
      for (final item in consolidatingItems) item.word.id,
    };

    // 2. Load normal due cards (not already in today's active consolidation).
    final normalBudget = math.max(0, limit - consolidatingItems.length);
    final baseQueue = <ReviewQueueItem>[];
    if (normalBudget > 0) {
      final dueRows = await db.rawQuery(
        '''
        SELECT w.*,
               rs.state AS rs_state,
               rs.step AS rs_step,
               rs.stability AS rs_stability,
               rs.s_short AS rs_s_short,
               rs.difficulty AS rs_difficulty,
               rs.due AS rs_due,
               rs.last_review AS rs_last_review,
               rs.reps AS rs_reps,
               rs.lapses AS rs_lapses,
               rs.consolidation_step AS rs_c_step,
               rs.consolidation_target AS rs_c_target,
               rs.consolidation_day AS rs_c_day,
               rs.consolidation_order AS rs_c_order
        FROM words w
        JOIN review_states rs ON rs.word_id = w.id
        WHERE w.selected = 1$deckClause
          AND rs.due <= ?
          AND NOT (
            rs.consolidation_target > 0
            AND rs.consolidation_day = ?
            AND rs.consolidation_step < rs.consolidation_target
          )
        ORDER BY rs.due ASC
        LIMIT ?
        ''',
        [?validDeckId, nowMs, todayKey, normalBudget],
      );
      for (final row in dueRows) {
        final item = _itemFromStateRow(row, nowMs: nowMs, todayKey: todayKey);
        if (!consolidatingIds.contains(item.word.id)) {
          baseQueue.add(item);
        }
      }

      // 3. Fill remaining budget with selected brand-new words.
      final remaining = math.max(0, normalBudget - baseQueue.length);
      if (remaining > 0) {
        final newRows = await db.rawQuery(
          '''
          SELECT w.*
          FROM words w
          LEFT JOIN review_states rs ON rs.word_id = w.id
          WHERE w.selected = 1$deckClause AND rs.word_id IS NULL
          ORDER BY w.id ASC
          LIMIT ?
          ''',
          [?validDeckId, remaining],
        );
        for (final row in newRows) {
          final word = Word.fromDbMap(row);
          baseQueue.add(
            ReviewQueueItem(
              word: word,
              card: Fsrs7Card(cardId: word.id, due: nowUtc),
              reps: 0,
              lapses: 0,
            ),
          );
        }
      }
    }

    // 4. Re-insert active consolidating cards at their exact remaining distance
    //    using the monotonic today sequence (`targetSeq - currentSeq`).
    for (final item in consolidatingItems) {
      final remainingOffset = item.consolidation.order - currentSeq;
      final idx = remainingOffset <= 0
          ? 0
          : ConsolidationScheduler.computeInsertIndex(
              remainingQueueLength: baseQueue.length,
              delay: remainingOffset,
            );
      baseQueue.insert(idx, item);
    }

    return baseQueue;
  }

  /// Loads difficult / error-prone words (`lapses > 0` or `difficulty >= 7.0`)
  /// for the dedicated difficult-words focused review session.
  Future<List<ReviewQueueItem>> loadDifficultQueue({
    int? deckId,
    int limit = 80,
    double difficultThreshold = 7.0,
    DateTime? now,
  }) async {
    final db = await _database.database;
    final nowUtc = (now ?? DateTime.now().toUtc()).toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final todayKey = ConsolidationScheduler.dayKey(nowUtc);

    int? validDeckId;
    if (deckId != null) {
      final exists = await db.query(
        'decks',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [deckId],
        limit: 1,
      );
      if (exists.isNotEmpty) validDeckId = deckId;
    }
    final deckClause = validDeckId == null ? '' : ' AND w.deck_id = ?';

    final rows = await db.rawQuery(
      '''
      SELECT w.*,
             rs.state AS rs_state,
             rs.step AS rs_step,
             rs.stability AS rs_stability,
             rs.s_short AS rs_s_short,
             rs.difficulty AS rs_difficulty,
             rs.due AS rs_due,
             rs.last_review AS rs_last_review,
             rs.reps AS rs_reps,
             rs.lapses AS rs_lapses,
             rs.consolidation_step AS rs_c_step,
             rs.consolidation_target AS rs_c_target,
             rs.consolidation_day AS rs_c_day,
             rs.consolidation_order AS rs_c_order
      FROM words w
      JOIN review_states rs ON rs.word_id = w.id
      WHERE (rs.lapses > 0 OR rs.difficulty >= ?)$deckClause
      ORDER BY rs.lapses DESC, rs.difficulty DESC, rs.due ASC
      LIMIT ?
      ''',
      [difficultThreshold, ?validDeckId, limit],
    );

    return rows
        .map((row) => _itemFromStateRow(row, nowMs: nowMs, todayKey: todayKey))
        .toList();
  }

  /// Loads a single word with its current FSRS-7 review state (if any) for
  /// inspection in the global search detail sheet.
  Future<ReviewQueueItem?> loadQueueItemByWordId(
    int wordId, {
    DateTime? now,
  }) async {
    final db = await _database.database;
    final nowUtc = (now ?? DateTime.now().toUtc()).toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final todayKey = ConsolidationScheduler.dayKey(nowUtc);

    final rows = await db.rawQuery(
      '''
      SELECT w.*,
             rs.word_id AS rs_word_id,
             rs.state AS rs_state,
             rs.step AS rs_step,
             rs.stability AS rs_stability,
             rs.s_short AS rs_s_short,
             rs.difficulty AS rs_difficulty,
             rs.due AS rs_due,
             rs.last_review AS rs_last_review,
             rs.reps AS rs_reps,
             rs.lapses AS rs_lapses,
             rs.consolidation_step AS rs_c_step,
             rs.consolidation_target AS rs_c_target,
             rs.consolidation_day AS rs_c_day,
             rs.consolidation_order AS rs_c_order
      FROM words w
      LEFT JOIN review_states rs ON rs.word_id = w.id
      WHERE w.id = ?
      LIMIT 1
      ''',
      [wordId],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    if (row['rs_word_id'] == null) {
      final word = Word.fromDbMap(row);
      return ReviewQueueItem(
        word: word,
        card: Fsrs7Card(cardId: word.id, due: nowUtc),
        reps: 0,
        lapses: 0,
      );
    }
    return _itemFromStateRow(row, nowMs: nowMs, todayKey: todayKey);
  }

  RatingButtonHints previewHints(
    ReviewQueueItem item, {
    required double desiredRetention,
    required int consolidationRounds,
    DateTime? now,
  }) {
    final engine = engineFor(desiredRetention, enableFuzzing: false);
    return ConsolidationScheduler.previewHints(
      engine: engine,
      card: item.card,
      currentProgress: item.consolidation,
      consolidationRounds: consolidationRounds,
      now: (now ?? DateTime.now().toUtc()).toUtc(),
    );
  }

  WordMemoryProfile inspectCard(
    ReviewQueueItem item, {
    required double desiredRetention,
    DateTime? now,
  }) {
    final nowUtc = (now ?? DateTime.now().toUtc()).toUtc();
    final engine = engineFor(desiredRetention, enableFuzzing: false);
    final state = item.card.memoryState;
    final todayKey = ConsolidationScheduler.dayKey(nowUtc);
    final normalizedConsolidation = ConsolidationScheduler.normalizeForDay(
      item.consolidation,
      todayKey,
    );

    if (state == null || item.card.lastReview == null) {
      return WordMemoryProfile(
        isNew: true,
        retrievability: 0.0,
        sLong: null,
        sShort: null,
        s90: null,
        difficulty: null,
        reps: item.reps,
        lapses: item.lapses,
        lastReview: null,
        due: item.card.due,
        criticalDate: null,
        desiredRetention: desiredRetention,
        consolidation: normalizedConsolidation,
        horizonDays: 14,
        curvePoints: const [],
      );
    }

    final retrNow = engine.retrievabilityAt(item.card, now: nowUtc);
    final s90 = engine.computeS90(
      sLong: state.sLong,
      sShort: state.sShort,
      difficulty: state.difficulty,
    );
    final criticalDate = engine.criticalForgettingDate(item.card);
    final baseElapsed = Fsrs7Engine.elapsedDaysBetween(
      item.card.lastReview!,
      nowUtc,
    );
    final horizonDays = s90 < 14.0 ? 14 : (s90 < 45.0 ? 30 : 90);
    const pointCount = 15;
    final curve = <double>[
      for (var i = 0; i < pointCount; i++)
        engine.forgettingCurveRaw(
          baseElapsed + (horizonDays * i / (pointCount - 1)),
          state.sLong,
          state.sShort,
          state.difficulty,
        ),
    ];

    return WordMemoryProfile(
      isNew: false,
      retrievability: retrNow,
      sLong: state.sLong,
      sShort: state.sShort,
      s90: s90,
      difficulty: state.difficulty,
      reps: item.reps,
      lapses: item.lapses,
      lastReview: item.card.lastReview,
      due: item.card.due,
      criticalDate: criticalDate,
      desiredRetention: desiredRetention,
      consolidation: normalizedConsolidation,
      horizonDays: horizonDays,
      curvePoints: curve,
    );
  }

  Future<ReviewRateResult> rate({
    required ReviewQueueItem item,
    required FsrsRating rating,
    required int reviewMs,
    required double desiredRetention,
    required int consolidationRounds,
    DateTime? now,
    bool enableFuzzing = true,
  }) async {
    final db = await _database.database;
    final nowUtc = (now ?? DateTime.now().toUtc()).toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;

    // Capture full pre-rating snapshot for traceless Undo.
    final prevRows = await db.query(
      'review_states',
      where: 'word_id = ?',
      whereArgs: [item.word.id],
      limit: 1,
    );
    final previousRow = prevRows.isEmpty
        ? null
        : Map<String, Object?>.from(prevRows.first);
    final previousCard = item.card.copyWith();
    final previousReps = item.reps;
    final previousLapses = item.lapses;
    final previousConsolidation = item.consolidation;
    final lastReview = item.card.lastReview;

    final decision = _consolidation.evaluate(
      isNewCard: item.isNew,
      currentProgress: item.consolidation,
      rating: rating,
      consolidationRounds: consolidationRounds,
      now: nowUtc,
    );

    final engine = engineFor(desiredRetention, enableFuzzing: enableFuzzing);
    final fsrsResult = engine.review(
      item.card,
      rating,
      now: nowUtc,
      applyFuzz: enableFuzzing && decision.graduated,
      graduating: decision.graduated,
    );
    final updatedCard = fsrsResult.card;

    item.card = updatedCard;
    item.reps += 1;
    if (rating == FsrsRating.again &&
        previousCard.state == FsrsCardState.review &&
        !decision.wasConsolidationReview) {
      item.lapses += 1;
    }
    item.consolidation = decision.nextProgress;

    final elapsedMs = lastReview == null
        ? 0
        : math.max(0, nowUtc.difference(lastReview).inMilliseconds);
    final localNow = nowUtc.toLocal();
    final todayStartMs = DateTime(
      localNow.year,
      localNow.month,
      localNow.day,
    ).millisecondsSinceEpoch;

    late int insertedRevlogId;
    var persistedProgress = decision.nextProgress;
    await db.transaction((txn) async {
      final seqRow = await txn.rawQuery(
        'SELECT COUNT(*) AS c FROM revlog WHERE reviewed_at >= ?',
        [todayStartMs],
      );
      final seqAfter = ((seqRow.first['c'] as num?)?.toInt() ?? 0) + 1;
      final targetOrder = decision.graduated
          ? 0
          : seqAfter + decision.reinsertDelay;
      persistedProgress = decision.nextProgress.copyWith(order: targetOrder);

      await txn.insert('review_states', {
        'word_id': item.word.id,
        'state': updatedCard.state.value,
        'step': updatedCard.step,
        'stability': updatedCard.sLong,
        's_short': updatedCard.sShort,
        'difficulty': updatedCard.difficulty,
        'due': updatedCard.due.millisecondsSinceEpoch,
        'last_review': nowMs,
        'reps': item.reps,
        'lapses': item.lapses,
        'consolidation_step': persistedProgress.step,
        'consolidation_target': persistedProgress.target,
        'consolidation_day': persistedProgress.day,
        'consolidation_order': persistedProgress.order,
        'updated_at': nowMs,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      insertedRevlogId = await txn.insert('revlog', {
        'word_id': item.word.id,
        'rating': rating.value,
        'state': updatedCard.state.value,
        'due': updatedCard.due.millisecondsSinceEpoch,
        'stability': updatedCard.sLong,
        's_short': updatedCard.sShort,
        'difficulty': updatedCard.difficulty,
        'elapsed_ms': elapsedMs,
        'review_ms': reviewMs,
        'is_consolidation': decision.wasConsolidationReview ? 1 : 0,
        'reviewed_at': nowMs,
      });
    });
    item.consolidation = persistedProgress;

    final undoEntry = ReviewUndoEntry(
      wordId: item.word.id,
      spelling: item.word.spelling,
      hadReviewStateRow: previousRow != null,
      previousReviewStateRow: previousRow,
      insertedRevlogId: insertedRevlogId,
      previousCard: previousCard,
      previousReps: previousReps,
      previousLapses: previousLapses,
      previousConsolidation: previousConsolidation,
      appliedRating: rating,
      graduated: decision.graduated,
    );

    return ReviewRateResult(
      decision: decision,
      fsrsResult: fsrsResult,
      undoEntry: undoEntry,
    );
  }

  /// Tracelessly reverts the last review in a single SQLite transaction.
  Future<void> undo(ReviewUndoEntry entry) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete(
        'revlog',
        where: 'id = ?',
        whereArgs: [entry.insertedRevlogId],
      );
      if (entry.hadReviewStateRow && entry.previousReviewStateRow != null) {
        await txn.insert(
          'review_states',
          entry.previousReviewStateRow!,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        await txn.delete(
          'review_states',
          where: 'word_id = ?',
          whereArgs: [entry.wordId],
        );
      }
    });
  }

  ReviewQueueItem _itemFromStateRow(
    Map<String, Object?> row, {
    required int nowMs,
    required String todayKey,
  }) {
    final word = Word.fromDbMap(row);
    final dueMs = (row['rs_due'] as num?)?.toInt() ?? nowMs;
    final lastReviewMs = (row['rs_last_review'] as num?)?.toInt();
    final sLong = (row['rs_stability'] as num?)?.toDouble();
    final sShort =
        (row['rs_s_short'] as num?)?.toDouble() ??
        (sLong != null ? sLong * 0.8 : null);
    final card = Fsrs7Card(
      cardId: word.id,
      state: FsrsCardState.fromValue((row['rs_state'] as num?)?.toInt() ?? 1),
      step: (row['rs_step'] as num?)?.toInt(),
      sLong: sLong,
      sShort: sShort,
      difficulty: (row['rs_difficulty'] as num?)?.toDouble(),
      due: DateTime.fromMillisecondsSinceEpoch(dueMs, isUtc: true),
      lastReview: lastReviewMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastReviewMs, isUtc: true),
    );
    final rawConsolidation = ConsolidationProgress(
      step: (row['rs_c_step'] as num?)?.toInt() ?? 0,
      target: (row['rs_c_target'] as num?)?.toInt() ?? 0,
      day: row['rs_c_day'] as String?,
      order: (row['rs_c_order'] as num?)?.toInt() ?? 0,
    );
    return ReviewQueueItem(
      word: word,
      card: card,
      reps: (row['rs_reps'] as num?)?.toInt() ?? 0,
      lapses: (row['rs_lapses'] as num?)?.toInt() ?? 0,
      consolidation: ConsolidationScheduler.normalizeForDay(
        rawConsolidation,
        todayKey,
      ),
    );
  }
}
