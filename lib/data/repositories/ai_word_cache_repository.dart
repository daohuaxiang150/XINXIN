import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/ai_word_cache.dart';

class AiWordCacheRepository {
  AiWordCacheRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<AiWordCacheEntry?> find({
    required int wordId,
    required String kind,
    String inputHash = '',
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'ai_word_cache',
      where: 'word_id = ? AND kind = ? AND input_hash = ?',
      whereArgs: [wordId, kind, inputHash],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AiWordCacheEntry.fromDbMap(rows.first);
  }

  Future<void> save({
    required int wordId,
    required String kind,
    required String content,
    String inputHash = '',
    String model = '',
  }) async {
    final db = await _database.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await find(
      wordId: wordId,
      kind: kind,
      inputHash: inputHash,
    );
    await db.insert(
      'ai_word_cache',
      {
        'word_id': wordId,
        'kind': kind,
        'input_hash': inputHash,
        'content': content,
        'model': model,
        'created_at': existing?.createdAt ?? now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> remove({
    required int wordId,
    required String kind,
    String inputHash = '',
  }) async {
    final db = await _database.database;
    await db.delete(
      'ai_word_cache',
      where: 'word_id = ? AND kind = ? AND input_hash = ?',
      whereArgs: [wordId, kind, inputHash],
    );
  }
}