import 'package:flutter_test/flutter_test.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/repositories/ai_word_selection_repository.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  test('loads today focus, wrong, new and difficult candidates', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);

    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    final createdAt = todayStart - 86400000;

    await raw.insert('decks', {
      'id': 1,
      'name': '测试词书',
      'total': 3,
      'created_at': createdAt,
    });
    for (final item in [
      {'id': 1, 'spelling': 'adapt'},
      {'id': 2, 'spelling': 'focus'},
      {'id': 3, 'spelling': 'legacy'},
    ]) {
      await raw.insert('words', {
        'id': item['id'],
        'deck_id': 1,
        'spelling': item['spelling'],
        'created_at': createdAt,
      });
    }

    await raw.insert('revlog', {
      'word_id': 1,
      'rating': 1,
      'state': 2,
      'reviewed_at': todayStart + 1000,
    });
    await raw.insert('revlog', {
      'word_id': 2,
      'rating': 4,
      'state': 2,
      'reviewed_at': todayStart + 3000,
    });
    await raw.insert('revlog', {
      'word_id': 3,
      'rating': 4,
      'state': 2,
      'reviewed_at': todayStart - 86400000,
    });
    await raw.insert('revlog', {
      'word_id': 3,
      'rating': 2,
      'state': 2,
      'reviewed_at': todayStart + 2000,
    });
    await raw.insert('review_states', {
      'word_id': 3,
      'state': 2,
      'due': todayStart + 86400000,
      'reps': 4,
      'lapses': 2,
      'updated_at': todayStart,
    });

    final repository = AiWordSelectionRepository(
      database: AppDatabase.forTesting(raw),
    );

    final focus = await repository.loadCandidates(AiWordSource.todayFocus);
    expect(focus.map((candidate) => candidate.spelling), [
      'adapt',
      'legacy',
      'focus',
    ]);

    final wrong = await repository.loadCandidates(AiWordSource.todayWrong);
    expect(wrong.map((candidate) => candidate.spelling), ['adapt', 'legacy']);

    final newWords = await repository.loadCandidates(AiWordSource.todayNew);
    expect(newWords.map((candidate) => candidate.spelling), ['adapt', 'focus']);

    final difficult = await repository.loadCandidates(
      AiWordSource.difficult,
    );
    expect(difficult.map((candidate) => candidate.spelling), ['legacy']);
    expect(difficult.single.lapses, 2);

    final found = await repository.findWordBySpelling('ADAPT');
    expect(found?.id, 1);

    await repository.markWordDifficult(1);
    final state = await raw.query(
      'review_states',
      where: 'word_id = ?',
      whereArgs: [1],
    );
    expect((state.single['lapses'] as num).toInt(), 1);
  });
}