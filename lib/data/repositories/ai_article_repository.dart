import 'package:sqflite/sqflite.dart';

import '../../data/db/app_database.dart';
import '../models/ai_article.dart';

class AiArticleRepository {
  AiArticleRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<List<AiArticle>> list({int limit = 100}) async {
    final db = await _database.database;
    final rows = await db.query(
      'ai_articles',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(AiArticle.fromDbMap).toList(growable: false);
  }

  Future<AiArticle?> load(int id) async {
    final db = await _database.database;
    final rows = await db.query(
      'ai_articles',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AiArticle.fromDbMap(rows.first);
  }

  Future<int> save(AiArticle article) async {
    final db = await _database.database;
    final id = article.id;
    if (id != null) {
      final updated = await db.update(
        'ai_articles',
        article.toDbMap(),
        where: 'id = ?',
        whereArgs: [id],
      );
      if (updated > 0) return id;
    }
    return db.insert(
      'ai_articles',
      article.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> delete(int id) async {
    final db = await _database.database;
    await db.delete('ai_articles', where: 'id = ?', whereArgs: [id]);
  }
}