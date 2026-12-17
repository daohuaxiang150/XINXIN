import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/word.dart';

enum AiWordSource {
  todayFocus('today_focus', '今日重点词'),
  todayWrong('today_wrong', '今日错词'),
  todayNew('today_new', '今日新学'),
  difficult('difficult', '易错词库');

  const AiWordSource(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static AiWordSource fromKey(String? raw) {
    for (final value in AiWordSource.values) {
      if (value.storageKey == raw) return value;
    }
    return AiWordSource.todayFocus;
  }
}

class AiWordCandidate {
  const AiWordCandidate({
    required this.word,
    this.todayWrongCount = 0,
    this.isNewToday = false,
    this.lapses = 0,
    this.todayFirstAt = 0,
  });

  final Word word;
  final int todayWrongCount;
  final bool isNewToday;
  final int lapses;
  final int todayFirstAt;

  int get id => word.id;
  String get spelling => word.spelling;
}

class AiWordSelectionRepository {
  AiWordSelectionRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<List<AiWordCandidate>> loadCandidates(
    AiWordSource source, {
    int limit = 60,
    DateTime? now,
  }) async {
    final db = await _database.database;
    if (source == AiWordSource.difficult) {
      final rows = await db.rawQuery(
        '''
        SELECT w.*,
               rs.lapses AS word_lapses,
               rs.difficulty AS word_difficulty
        FROM words w
        JOIN review_states rs ON rs.word_id = w.id
        WHERE rs.lapses > 0
        ORDER BY rs.lapses DESC, rs.difficulty DESC, w.id ASC
        LIMIT ?
        ''',
        [limit],
      );
      return rows
          .map(
            (row) => AiWordCandidate(
              word: Word.fromDbMap(row),
              lapses: (row['word_lapses'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList(growable: false);
    }

    final localNow = (now ?? DateTime.now()).toLocal();
    final start = DateTime(
      localNow.year,
      localNow.month,
      localNow.day,
    ).millisecondsSinceEpoch;
    final end = DateTime(
      localNow.year,
      localNow.month,
      localNow.day,
    ).add(const Duration(days: 1)).millisecondsSinceEpoch;

    final rows = await db.rawQuery(
      '''
      SELECT w.*,
             MIN(r.rating) AS today_min_rating,
             SUM(CASE WHEN r.rating <= 2 THEN 1 ELSE 0 END) AS today_wrong_count,
             MIN(r.reviewed_at) AS today_first_at,
             (SELECT COUNT(*) FROM revlog older
              WHERE older.word_id = w.id AND older.reviewed_at < ?) AS prior_review_count
      FROM revlog r
      JOIN words w ON w.id = r.word_id
      WHERE r.reviewed_at >= ? AND r.reviewed_at < ?
      GROUP BY w.id
      ORDER BY today_first_at ASC
      ''',
      [start, start, end],
    );

    final all = rows
        .map(
          (row) => AiWordCandidate(
            word: Word.fromDbMap(row),
            todayWrongCount:
                (row['today_wrong_count'] as num?)?.toInt() ?? 0,
            isNewToday:
                ((row['prior_review_count'] as num?)?.toInt() ?? 0) == 0,
            todayFirstAt: (row['today_first_at'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList(growable: false);

    final filtered = switch (source) {
      AiWordSource.todayWrong => all
          .where((candidate) => candidate.todayWrongCount > 0)
          .toList(growable: false),
      AiWordSource.todayNew => all
          .where((candidate) => candidate.isNewToday)
          .toList(growable: false),
      _ => all,
    };

    final sorted = [...filtered];
    if (source == AiWordSource.todayFocus) {
      int rank(AiWordCandidate candidate) {
        if (candidate.todayWrongCount > 0) return 0;
        if (candidate.isNewToday) return 1;
        return 2;
      }

      sorted.sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        if (byRank != 0) return byRank;
        return a.todayFirstAt.compareTo(b.todayFirstAt);
      });
    }
    return sorted.take(limit).toList(growable: false);
  }

  Future<Word?> findWordBySpelling(String spelling) async {
    final db = await _database.database;
    final rows = await db.query(
      'words',
      where: 'spelling = ? COLLATE NOCASE',
      whereArgs: [spelling],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Word.fromDbMap(rows.first);
  }

  Future<void> markWordDifficult(int wordId) async {
    final db = await _database.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated = await db.rawUpdate(
      'UPDATE review_states SET lapses = lapses + 1, updated_at = ? WHERE word_id = ?',
      [now, wordId],
    );
    if (updated > 0) return;
    await db.insert(
      'review_states',
      {
        'word_id': wordId,
        'state': 1,
        'due': now,
        'reps': 0,
        'lapses': 1,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}