import 'package:flutter_test/flutter_test.dart';
import 'package:momo/data/db/app_database.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  test('v5 to v6 migration is lossless and idempotent', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());

    await raw.execute(
      'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
    await raw.execute(
      'CREATE TABLE words (id INTEGER PRIMARY KEY AUTOINCREMENT, spelling TEXT NOT NULL)',
    );
    await raw.execute(
      "INSERT INTO settings (key, value) VALUES ('daily_goal', '30')",
    );
    await raw.execute("INSERT INTO words (spelling) VALUES ('adapt')");

    await AppDatabase.upgradeSchema(raw, 5, 6);
    await AppDatabase.upgradeSchema(raw, 5, 6);

    final settings = await raw.query('settings');
    expect(settings.single['value'], '30');
    final words = await raw.query('words');
    expect(words.single['spelling'], 'adapt');

    final articleTables = await raw.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'ai_articles'",
    );
    expect(articleTables, hasLength(1));
    final cacheTables = await raw.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'ai_word_cache'",
    );
    expect(cacheTables, hasLength(1));

    final articleColumns = await raw.rawQuery('PRAGMA table_info(ai_articles)');
    final articleNames = articleColumns
        .map((row) => row['name'])
        .whereType<String>()
        .toSet();
    expect(articleNames, containsAll(['title', 'paragraphs', 'created_at']));
  });
}