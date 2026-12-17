import 'package:flutter_test/flutter_test.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/repositories/ai_word_cache_repository.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  test('saves, finds, updates and removes cached AI content', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    await raw.insert('decks', {
      'id': 1,
      'name': '测试词书',
      'total': 1,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    await raw.insert('words', {
      'id': 1,
      'deck_id': 1,
      'spelling': 'adapt',
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    final repository = AiWordCacheRepository(
      database: AppDatabase.forTesting(raw),
    );

    await repository.save(
      wordId: 1,
      kind: 'mnemonic',
      content: '第一版助记',
      model: 'deepseek-chat',
    );
    final first = await repository.find(wordId: 1, kind: 'mnemonic');
    expect(first?.content, '第一版助记');

    await repository.save(
      wordId: 1,
      kind: 'mnemonic',
      content: '第二版助记',
      model: 'deepseek-chat',
    );
    final second = await repository.find(wordId: 1, kind: 'mnemonic');
    expect(second?.content, '第二版助记');
    expect(second?.createdAt, first?.createdAt);

    await repository.save(
      wordId: 1,
      kind: 'correction',
      inputHash: 'abc',
      content: '批改结果',
    );
    expect(
      (await repository.find(
        wordId: 1,
        kind: 'correction',
        inputHash: 'abc',
      ))?.content,
      '批改结果',
    );
    expect(
      await repository.find(wordId: 1, kind: 'correction'),
      isNull,
    );

    await repository.remove(wordId: 1, kind: 'mnemonic');
    expect(await repository.find(wordId: 1, kind: 'mnemonic'), isNull);
  });
}