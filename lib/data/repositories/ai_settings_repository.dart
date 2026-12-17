import 'package:sqflite/sqflite.dart';

import '../../core/ai/ai_config.dart';
import '../db/app_database.dart';

class AiSettingsRepository {
  AiSettingsRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  static const String baseUrlKey = 'ai_base_url';
  static const String apiKeyKey = 'ai_api_key';
  static const String modelKey = 'ai_model';
  static const String providerKey = 'ai_provider';

  Future<AiConfig> load() async {
    final db = await _database.database;
    final rows = await db.query(
      'settings',
      columns: ['key', 'value'],
      where: 'key IN (?, ?, ?, ?)',
      whereArgs: [baseUrlKey, apiKeyKey, modelKey, providerKey],
    );
    final values = <String, String>{
      for (final row in rows)
        row['key'] as String: (row['value'] as String?) ?? '',
    };
    final provider = values[providerKey] ?? '';
    return AiConfig(
      providerId: provider.isEmpty ? 'custom' : provider,
      baseUrl: values[baseUrlKey] ?? '',
      apiKey: values[apiKeyKey] ?? '',
      model: values[modelKey] ?? '',
    );
  }

  Future<void> save(AiConfig config) async {
    final db = await _database.database;
    final batch = db.batch();
    final values = <String, String>{
      baseUrlKey: config.baseUrl.trim(),
      apiKeyKey: config.apiKey.trim(),
      modelKey: config.model.trim(),
      providerKey: config.providerId,
    };
    for (final entry in values.entries) {
      batch.insert(
        'settings',
        {'key': entry.key, 'value': entry.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<String> loadApiKey() async {
    final db = await _database.database;
    final rows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [apiKeyKey],
      limit: 1,
    );
    if (rows.isEmpty) return '';
    return (rows.first['value'] as String?) ?? '';
  }
}