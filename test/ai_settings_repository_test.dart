import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/ai/ai_config.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/repositories/ai_settings_repository.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  test('saves and loads AI configuration from settings table', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    final repository = AiSettingsRepository(
      database: AppDatabase.forTesting(raw),
    );

    const config = AiConfig(
      providerId: 'deepseek',
      baseUrl: 'https://api.deepseek.com/v1',
      apiKey: 'sk-test',
      model: 'deepseek-chat',
    );
    await repository.save(config);

    final loaded = await repository.load();
    expect(loaded, config);
    expect(await repository.loadApiKey(), 'sk-test');
  });

  test('allows clearing all AI configuration', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    final repository = AiSettingsRepository(
      database: AppDatabase.forTesting(raw),
    );

    await repository.save(
      const AiConfig(
        providerId: 'openai',
        baseUrl: 'https://api.openai.com/v1',
        apiKey: 'sk-test',
        model: 'gpt-4o-mini',
      ),
    );
    await repository.save(AiConfig.empty);

    final loaded = await repository.load();
    expect(loaded.isConfigured, isFalse);
    expect(loaded.baseUrl, isEmpty);
    expect(loaded.apiKey, isEmpty);
    expect(loaded.model, isEmpty);
  });
}