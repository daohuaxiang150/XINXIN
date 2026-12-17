import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fsrs/fsrs7_engine.dart';
import '../../core/providers/app_providers.dart';
import '../db/app_database.dart';

class ProfileDayActivity {
  const ProfileDayActivity({
    required this.dayKey,
    required this.year,
    required this.month,
    required this.day,
    required this.reviewCount,
    required this.durationMs,
  });

  final String dayKey;
  final int year;
  final int month;
  final int day;
  final int reviewCount;
  final int durationMs;

  int get minutes => durationMs <= 0 ? 0 : math.max(1, (durationMs / 60000).round());
}

class ProfileStatsSnapshot {
  const ProfileStatsSnapshot({
    required this.currentStreak,
    required this.studiedToday,
    required this.longestStreak,
    required this.totalStudyDays,
    required this.totalReviews,
    required this.masteredWords,
    required this.totalStudyMs,
    required this.dailyActivity,
    required this.maxDailyReviews,
  });

  final int currentStreak;
  final bool studiedToday;
  final int longestStreak;
  final int totalStudyDays;
  final int totalReviews;
  final int masteredWords;
  final int totalStudyMs;

  /// Keyed by local calendar date `YYYY-MM-DD`.
  final Map<String, ProfileDayActivity> dailyActivity;
  final int maxDailyReviews;

  /// Learner level derived organically from real cumulative study days.
  int get level {
    if (totalStudyDays < 3) return 1;
    if (totalStudyDays < 7) return 2;
    if (totalStudyDays < 15) return 3;
    if (totalStudyDays < 30) return 4;
    if (totalStudyDays < 60) return 5;
    if (totalStudyDays < 100) return 6;
    if (totalStudyDays < 180) return 7;
    return 8 + (totalStudyDays - 180) ~/ 90;
  }

  double get levelProgress {
    const thresholds = [0, 3, 7, 15, 30, 60, 100, 180];
    for (var i = 0; i < thresholds.length - 1; i++) {
      if (totalStudyDays < thresholds[i + 1]) {
        final span = thresholds[i + 1] - thresholds[i];
        return ((totalStudyDays - thresholds[i]) / span).clamp(0.0, 1.0);
      }
    }
    return (((totalStudyDays - 180) % 90) / 90.0).clamp(0.0, 1.0);
  }

  int get daysToNextLevel {
    const thresholds = [3, 7, 15, 30, 60, 100, 180];
    for (final t in thresholds) {
      if (totalStudyDays < t) return t - totalStudyDays;
    }
    return 90 - ((totalStudyDays - 180) % 90);
  }

  String get formattedDuration {
    if (totalStudyMs <= 0) return '0m';
    final totalMinutes = math.max(1, (totalStudyMs / 60000).round());
    if (totalMinutes < 60) return '${totalMinutes}m';
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hours >= 100 || mins == 0) return '${hours}h';
    return '${hours}h${mins}m';
  }

  static const empty = ProfileStatsSnapshot(
    currentStreak: 0,
    studiedToday: false,
    longestStreak: 0,
    totalStudyDays: 0,
    totalReviews: 0,
    masteredWords: 0,
    totalStudyMs: 0,
    dailyActivity: {},
    maxDailyReviews: 0,
  );

  static String localDayKey(DateTime local) {
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '${local.year}-$m-$d';
  }
}

final profileStatsProvider = FutureProvider<ProfileStatsSnapshot>((ref) {
  ref.watch(dataRevisionProvider);
  return ProfileStatsRepository().load();
});

class ProfileStatsRepository {
  ProfileStatsRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<ProfileStatsSnapshot> load({DateTime? now}) async {
    final db = await _database.database;
    final localNow = (now ?? DateTime.now()).toLocal();
    final todayLocal = DateTime(localNow.year, localNow.month, localNow.day);

    // Fetch minimal numeric columns from revlog (uses idx_revlog_reviewed_at)
    // and review_states, then offload all calendar & FSRS-7 mastery aggregation
    // to a background Isolate so the 120Hz UI thread never stalls.
    final revlogRows = await db.rawQuery(
      'SELECT reviewed_at, review_ms FROM revlog ORDER BY reviewed_at ASC',
    );
    final stateRows = await db.query(
      'review_states',
      columns: ['stability', 's_short', 'difficulty'],
      where: 'stability IS NOT NULL AND difficulty IS NOT NULL',
    );

    final timestamps = List<int>.generate(
      revlogRows.length,
      (i) => (revlogRows[i]['reviewed_at'] as num?)?.toInt() ?? 0,
      growable: false,
    );
    final durations = List<int>.generate(
      revlogRows.length,
      (i) => math.max(0, (revlogRows[i]['review_ms'] as num?)?.toInt() ?? 0),
      growable: false,
    );
    final statesPayload = stateRows
        .map(
          (row) => <double>[
            (row['stability'] as num).toDouble(),
            (row['s_short'] as num?)?.toDouble() ??
                ((row['stability'] as num).toDouble() * 0.8),
            (row['difficulty'] as num).toDouble(),
          ],
        )
        .toList(growable: false);

    final tzOffsetMs = localNow.timeZoneOffset.inMilliseconds;
    final todayY = todayLocal.year;
    final todayM = todayLocal.month;
    final todayD = todayLocal.day;

    return Isolate.run(
      () => _aggregateProfileStats(
        timestamps: timestamps,
        durations: durations,
        statesPayload: statesPayload,
        tzOffsetMs: tzOffsetMs,
        todayYear: todayY,
        todayMonth: todayM,
        todayDay: todayD,
      ),
    );
  }
}

ProfileStatsSnapshot _aggregateProfileStats({
  required List<int> timestamps,
  required List<int> durations,
  required List<List<double>> statesPayload,
  required int tzOffsetMs,
  required int todayYear,
  required int todayMonth,
  required int todayDay,
}) {
  final dayCounts = <String, int>{};
  final dayDurations = <String, int>{};
  final dayDates = <String, DateTime>{};

  var totalStudyMs = 0;
  for (var i = 0; i < timestamps.length; i++) {
    final ts = timestamps[i];
    if (ts <= 0) continue;
    final dur = durations[i];
    totalStudyMs += dur;
    // Shift UTC epoch by local offset to reconstruct local civil calendar date
    // safely inside a background isolate.
    final shifted = DateTime.fromMillisecondsSinceEpoch(
      ts + tzOffsetMs,
      isUtc: true,
    );
    final date = DateTime.utc(shifted.year, shifted.month, shifted.day);
    final key = ProfileStatsSnapshot.localDayKey(date);
    dayCounts[key] = (dayCounts[key] ?? 0) + 1;
    dayDurations[key] = (dayDurations[key] ?? 0) + dur;
    dayDates[key] = date;
  }

  final sortedDates = dayDates.values.toList()..sort();
  var longestStreak = 0;
  var run = 0;
  DateTime? prevDate;
  for (final date in sortedDates) {
    if (prevDate != null && date.difference(prevDate).inDays == 1) {
      run += 1;
    } else {
      run = 1;
    }
    if (run > longestStreak) longestStreak = run;
    prevDate = date;
  }

  final todayUtc = DateTime.utc(todayYear, todayMonth, todayDay);
  final todayKey = ProfileStatsSnapshot.localDayKey(todayUtc);
  final yesterdayUtc = todayUtc.subtract(const Duration(days: 1));
  final yesterdayKey = ProfileStatsSnapshot.localDayKey(yesterdayUtc);

  final studiedToday = dayCounts.containsKey(todayKey);
  var currentStreak = 0;
  DateTime? cursor;
  if (studiedToday) {
    cursor = todayUtc;
  } else if (dayCounts.containsKey(yesterdayKey)) {
    cursor = yesterdayUtc;
  }
  while (cursor != null) {
    final key = ProfileStatsSnapshot.localDayKey(cursor);
    if (!dayCounts.containsKey(key)) break;
    currentStreak += 1;
    cursor = cursor.subtract(const Duration(days: 1));
  }

  // Keep daily activity for the trailing 370 days (~53 weeks) for heatmap.
  final cutoff = todayUtc.subtract(const Duration(days: 370));
  final dailyActivity = <String, ProfileDayActivity>{};
  var maxDaily = 0;
  for (final entry in dayCounts.entries) {
    final date = dayDates[entry.key]!;
    if (date.isBefore(cutoff)) continue;
    final count = entry.value;
    if (count > maxDaily) maxDaily = count;
    dailyActivity[entry.key] = ProfileDayActivity(
      dayKey: entry.key,
      year: date.year,
      month: date.month,
      day: date.day,
      reviewCount: count,
      durationMs: dayDurations[entry.key] ?? 0,
    );
  }

  // Count mastered words using exact FSRS-7 S_90 >= 30 days (matches StatsPage).
  final engine = Fsrs7Engine(desiredRetention: 0.90, enableFuzzing: false);
  var mastered = 0;
  for (final triple in statesPayload) {
    final s90 = engine.computeS90(
      sLong: triple[0],
      sShort: triple[1],
      difficulty: triple[2],
    );
    if (s90 >= 30.0) {
      mastered += 1;
    }
  }

  return ProfileStatsSnapshot(
    currentStreak: currentStreak,
    studiedToday: studiedToday,
    longestStreak: longestStreak,
    totalStudyDays: dayCounts.length,
    totalReviews: timestamps.length,
    masteredWords: mastered,
    totalStudyMs: totalStudyMs,
    dailyActivity: dailyActivity,
    maxDailyReviews: maxDaily,
  );
}
