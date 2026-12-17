import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:momo/data/backup/backup_service.dart';
import 'package:momo/data/db/app_database.dart';

import 'helpers/in_memory_sqflite.dart';

Future<void> _seedMinimalLibrary(InMemorySqfliteDatabase raw) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  await raw.insert('decks', {
    'id': 1,
    'name': '测试词书',
    'total': 1,
    'created_at': now,
  });
  await raw.insert('words', {
    'id': 1,
    'deck_id': 1,
    'spelling': 'adapt',
    'created_at': now,
  });
}

void main() {
  test('export excludes ai_api_key but includes ai articles', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    await _seedMinimalLibrary(raw);

    final now = DateTime.now().millisecondsSinceEpoch;
    await raw.insert('settings', {
      'key': 'ai_api_key',
      'value': 'sk-super-secret',
    });
    await raw.insert('settings', {
      'key': 'ai_base_url',
      'value': 'https://api.deepseek.com/v1',
    });
    await raw.insert('ai_articles', {
      'title': 'A Quiet Morning',
      'style': '日常故事',
      'custom_topic': '',
      'length': 'short',
      'source': 'today_focus',
      'target_words': '["adapt"]',
      'covered_words': '["adapt"]',
      'paragraphs': '[]',
      'model': 'deepseek-chat',
      'created_at': now,
    });

    final bytes = await BackupService(
      database: AppDatabase.forTesting(raw),
    ).exportJson();
    final text = utf8.decode(bytes);
    final payload = jsonDecode(text) as Map<String, dynamic>;
    final settings = (payload['settings'] as List)
        .cast<Map<String, dynamic>>();

    expect(payload['version'], 4);
    expect(settings.any((row) => row['key'] == 'ai_api_key'), isFalse);
    expect(settings.any((row) => row['key'] == 'ai_base_url'), isTrue);
    expect(text.contains('sk-super-secret'), isFalse);
    expect(payload['aiArticles'], hasLength(1));
  });

  test('restore keeps the local ai_api_key and restores articles', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    await raw.insert('settings', {
      'key': 'ai_api_key',
      'value': 'sk-local-only',
    });

    final now = DateTime.now().millisecondsSinceEpoch;
    final payload = {
      'app': 'momo',
      'version': 4,
      'decks': [
        {'id': 1, 'name': '恢复词书', 'total': 1, 'created_at': now},
      ],
      'words': [
        {'id': 1, 'deck_id': 1, 'spelling': 'adapt', 'created_at': now},
      ],
      'reviewStates': <Object?>[],
      'revlog': <Object?>[],
      'settings': [
        {'key': 'daily_goal', 'value': '50'},
      ],
      'aiArticles': [
        {
          'id': 1,
          'title': 'Restored Article',
          'style': '科技前沿',
          'custom_topic': '',
          'length': 'long',
          'source': 'today_focus',
          'target_words': '["adapt"]',
          'covered_words': '["adapt"]',
          'paragraphs': '[]',
          'model': 'deepseek-chat',
          'created_at': now,
        },
      ],
      'aiWordCache': <Object?>[],
    };

    final result = await BackupService(
      database: AppDatabase.forTesting(raw),
    ).restore(Uint8List.fromList(utf8.encode(jsonEncode(payload))));

    expect(result.words, 1);
    final keyRows = await raw.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['ai_api_key'],
    );
    expect(keyRows.single['value'], 'sk-local-only');
    final articles = await raw.query('ai_articles');
    expect(articles.single['title'], 'Restored Article');
    final dailyGoal = await raw.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['daily_goal'],
    );
    expect(dailyGoal.single['value'], '50');
  });
}

