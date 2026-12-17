import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fsrs/fsrs7_engine.dart';
import '../db/app_database.dart';

class StatsSnapshot {
  const StatsSnapshot({
    required this.todayFamiliar,
    required this.todayKnown,
    required this.todayVague,
    required this.todayForgot,
    required this.todayConsolidations,
    required this.todayDue,
    required this.todayMinutes,
    required this.barValues,
    required this.retentionCurve,
    required this.memoryRetention,
    required this.stablePercent,
    required this.reviewPercent,
    required this.fragilePercent,
    required this.trueRetention,
    required this.crossDayTotal,
    required this.crossDayPassed,
    required this.averageSLong,
    required this.averageSShort,
    required this.averageDifficulty,
  });

  final int todayFamiliar;
  final int todayKnown;
  final int todayVague;
  final int todayForgot;
  final int todayConsolidations;
  final int todayDue;
  final int todayMinutes;
  final List<double> barValues;
  final List<double> retentionCurve;
  final double memoryRetention;
  final double stablePercent;
  final double reviewPercent;
  final double fragilePercent;

  /// Empirical cross-day recall rate (`passed / total`) from `revlog`, or `null`
  /// when no cross-day reviews exist yet.
  final double? trueRetention;
  final int crossDayTotal;
  final int crossDayPassed;
  final double averageSLong;
  final double averageSShort;
  final double averageDifficulty;

  static const empty = StatsSnapshot(
    todayFamiliar: 0,
    todayKnown: 0,
    todayVague: 0,
    todayForgot: 0,
    todayConsolidations: 0,
    todayDue: 0,
    todayMinutes: 0,
    barValues: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    retentionCurve: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    memoryRetention: 0,
    stablePercent: 0,
    reviewPercent: 0,
    fragilePercent: 0,
    trueRetention: null,
    crossDayTotal: 0,
    crossDayPassed: 0,
    averageSLong: 0,
    averageSShort: 0,
    averageDifficulty: 0,
  );
}

final statsSnapshotProvider = FutureProvider<StatsSnapshot>((ref) {
  return StatsRepository().load();
});

class StatsRepository {
  StatsRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  /// Minimum elapsed interval (6 hours) to count a non-consolidation review as
  /// genuine cross-session / cross-day recall (covers overnight rollover like
  /// 23:00 → 08:00 while excluding first-seen `elapsed_ms == 0` and intra-session
  /// consolidation).
  static const int crossDayMinElapsedMs = 6 * 3600 * 1000;

  Future<StatsSnapshot> load({DateTime? now}) async {
    final db = await _database.database;
    final current = now ?? DateTime.now();
    final todayStart = DateTime(current.year, current.month, current.day);
    final todayStartMs = todayStart.millisecondsSinceEpoch;
    final nowMs = current.millisecondsSinceEpoch;

    // Primary (non-consolidation) ratings today keep word-level overview honest,
    // while consolidation passes are tracked separately.
    final todayRows = await db.rawQuery(
      '''
      SELECT rating, is_consolidation, COUNT(*) AS c
      FROM revlog
      WHERE reviewed_at >= ?
      GROUP BY rating, is_consolidation
      ''',
      [todayStartMs],
    );
    var familiar = 0;
    var known = 0;
    var vague = 0;
    var forgot = 0;
    var consolidations = 0;
    for (final row in todayRows) {
      final rating = (row['rating'] as num?)?.toInt() ?? 0;
      final isConsol = ((row['is_consolidation'] as num?)?.toInt() ?? 0) == 1;
      final count = (row['c'] as num?)?.toInt() ?? 0;
      if (isConsol) {
        consolidations += count;
        continue;
      }
      switch (rating) {
        case 4:
          familiar += count;
        case 3:
          known += count;
        case 2:
          vague += count;
        case 1:
          forgot += count;
      }
    }

    final durationRow = await db.rawQuery(
      'SELECT SUM(review_ms) AS total FROM revlog WHERE reviewed_at >= ?',
      [todayStartMs],
    );
    final totalMs = (durationRow.first['total'] as num?)?.toInt() ?? 0;

    final dueRow = await db.rawQuery(
      '''
      SELECT COUNT(*) AS c
      FROM words w
      LEFT JOIN review_states rs ON rs.word_id = w.id
      WHERE w.selected = 1 AND (rs.word_id IS NULL OR rs.due <= ?)
      ''',
      [nowMs],
    );
    final dueCount = (dueRow.first['c'] as num?)?.toInt() ?? 0;

    // Empirical True Retention from genuine cross-day non-consolidation reviews.
    final retentionRow = await db.rawQuery(
      '''
      SELECT
        COUNT(*) AS total,
        SUM(CASE WHEN rating >= 2 THEN 1 ELSE 0 END) AS passed
      FROM revlog
      WHERE is_consolidation = 0 AND elapsed_ms >= ?
      ''',
      [crossDayMinElapsedMs],
    );
    final crossDayTotal = (retentionRow.first['total'] as num?)?.toInt() ?? 0;
    final crossDayPassed = (retentionRow.first['passed'] as num?)?.toInt() ?? 0;
    final trueRetention = crossDayTotal > 0
        ? crossDayPassed / crossDayTotal
        : null;

    // Collapse 11 daily bar queries into 2 fast range queries + in-memory bucketing.
    final barValues = List<double>.filled(11, 0);
    final pastStartMs = todayStart
        .subtract(const Duration(days: 2))
        .millisecondsSinceEpoch;
    final tomorrowStart = todayStart.add(const Duration(days: 1));
    final tomorrowStartMs = tomorrowStart.millisecondsSinceEpoch;
    final futureEndMs = todayStart
        .add(const Duration(days: 9))
        .millisecondsSinceEpoch;

    final pastLogs = await db.rawQuery(
      '''
      SELECT reviewed_at
      FROM revlog
      WHERE reviewed_at >= ? AND reviewed_at < ?
      ''',
      [pastStartMs, tomorrowStartMs],
    );
    for (final row in pastLogs) {
      final ts = (row['reviewed_at'] as num?)?.toInt();
      if (ts == null) continue;
      final local = DateTime.fromMillisecondsSinceEpoch(ts);
      final day = DateTime(local.year, local.month, local.day);
      final offset = day.difference(todayStart).inDays;
      final idx = offset + 2;
      if (idx >= 0 && idx <= 2) {
        barValues[idx] += 1;
      }
    }

    final futureRows = await db.rawQuery(
      '''
      SELECT rs.due
      FROM review_states rs
      JOIN words w ON w.id = rs.word_id
      WHERE w.selected = 1 AND rs.due >= ? AND rs.due < ?
      ''',
      [tomorrowStartMs, futureEndMs],
    );
    for (final row in futureRows) {
      final dueMs = (row['due'] as num?)?.toInt();
      if (dueMs == null) continue;
      final local = DateTime.fromMillisecondsSinceEpoch(dueMs);
      final day = DateTime(local.year, local.month, local.day);
      final offset = day.difference(todayStart).inDays;
      final idx = offset + 2;
      if (idx >= 3 && idx < barValues.length) {
        barValues[idx] += 1;
      }
    }

    final stateRows = await db.query(
      'review_states',
      columns: ['state', 'stability', 's_short', 'difficulty', 'last_review'],
      where: 'last_review IS NOT NULL AND stability IS NOT NULL',
    );
    final rawStates = stateRows
        .map(
          (row) => <String, Object?>{
            'state': (row['state'] as num?)?.toInt() ?? 1,
            'stability': (row['stability'] as num?)?.toDouble(),
            'sShort': (row['s_short'] as num?)?.toDouble(),
            'difficulty': (row['difficulty'] as num?)?.toDouble(),
            'lastReview': (row['last_review'] as num?)?.toInt(),
          },
        )
        .toList(growable: false);
    final computed = await Isolate.run(
      () => _computeMemoryFsrs7(rawStates: rawStates, nowMs: nowMs),
    );

    final curve = (computed['curve'] as List)
        .cast<num>()
        .map((v) => v.toDouble())
        .toList();
    return StatsSnapshot(
      todayFamiliar: familiar,
      todayKnown: known,
      todayVague: vague,
      todayForgot: forgot,
      todayConsolidations: consolidations,
      todayDue: dueCount,
      todayMinutes: (totalMs / 60000).round(),
      barValues: barValues,
      retentionCurve: curve,
      memoryRetention: (computed['retention'] as num?)?.toDouble() ?? 0,
      stablePercent: (computed['stable'] as num?)?.toDouble() ?? 0,
      reviewPercent: (computed['review'] as num?)?.toDouble() ?? 0,
      fragilePercent: (computed['fragile'] as num?)?.toDouble() ?? 0,
      trueRetention: trueRetention,
      crossDayTotal: crossDayTotal,
      crossDayPassed: crossDayPassed,
      averageSLong: (computed['avgSLong'] as num?)?.toDouble() ?? 0,
      averageSShort: (computed['avgSShort'] as num?)?.toDouble() ?? 0,
      averageDifficulty: (computed['avgD'] as num?)?.toDouble() ?? 0,
    );
  }
}

Map<String, Object> _computeMemoryFsrs7({
  required List<Map<String, Object?>> rawStates,
  required int nowMs,
}) {
  final engine = Fsrs7Engine(desiredRetention: 0.90, enableFuzzing: false);
  final cards = <Fsrs7Card>[];
  for (final raw in rawStates) {
    final lastReview = (raw['lastReview'] as num?)?.toInt();
    final sLong = (raw['stability'] as num?)?.toDouble();
    final difficulty = (raw['difficulty'] as num?)?.toDouble();
    if (lastReview == null || sLong == null || difficulty == null) continue;
    final sShort = (raw['sShort'] as num?)?.toDouble() ?? (sLong * 0.8);
    cards.add(
      Fsrs7Card(
        cardId: cards.length + 1,
        state: FsrsCardState.fromValue((raw['state'] as num?)?.toInt() ?? 1),
        sLong: sLong,
        sShort: sShort,
        difficulty: difficulty,
        due: DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true),
        lastReview: DateTime.fromMillisecondsSinceEpoch(
          lastReview,
          isUtc: true,
        ),
      ),
    );
  }

  final now = DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true);
  final curve = <double>[];
  for (var day = 0; day < 12; day++) {
    if (cards.isEmpty) {
      curve.add(0);
      continue;
    }
    final target = now.add(Duration(days: day));
    var total = 0.0;
    for (final card in cards) {
      total += engine.retrievabilityAt(card, now: target);
    }
    curve.add(total / cards.length);
  }

  if (cards.isEmpty) {
    return {
      'curve': curve,
      'retention': 0.0,
      'stable': 0.0,
      'review': 0.0,
      'fragile': 0.0,
      'avgSLong': 0.0,
      'avgSShort': 0.0,
      'avgD': 0.0,
    };
  }

  var retention = 0.0;
  var sumSLong = 0.0;
  var sumSShort = 0.0;
  var sumD = 0.0;
  var stable = 0;
  var review = 0;
  var fragile = 0;

  for (final card in cards) {
    final sLong = card.sLong!;
    final sShort = card.effectiveShortStability!;
    final d = card.difficulty!;
    retention += engine.retrievabilityAt(card, now: now);
    sumSLong += sLong;
    sumSShort += sShort;
    sumD += d;

    final s90 = engine.computeS90(
      sLong: sLong,
      sShort: sShort,
      difficulty: d,
    );
    if (s90 >= 30) {
      stable++;
    } else if (s90 >= 7) {
      review++;
    } else {
      fragile++;
    }
  }

  final count = math.max(1, cards.length);
  return {
    'curve': curve,
    'retention': retention / count,
    'stable': stable * 100 / count,
    'review': review * 100 / count,
    'fragile': fragile * 100 / count,
    'avgSLong': sumSLong / count,
    'avgSShort': sumSShort / count,
    'avgD': sumD / count,
  };
}
