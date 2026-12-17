import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/ai/ai_config.dart';
import 'package:momo/core/ai/ai_message.dart';
import 'package:momo/core/ai/openai_compatible_client.dart';
import 'package:momo/data/ai/ai_batch_enrich_service.dart';
import 'package:momo/data/db/app_database.dart';

import 'helpers/in_memory_sqflite.dart';

class _FakeAiChatClient extends AiChatClient {
  _FakeAiChatClient(this.response);

  final String response;

  @override
  Stream<AiStreamEvent> stream({
    required AiConfig config,
    required List<AiMessage> messages,
    double temperature = 0.7,
    int? maxTokens,
  }) async* {
    yield AiDelta(response);
    yield AiDone(fullText: response, latencyMs: 1);
  }
}

void main() {
  test('fills only missing fields and protects user mnemonics', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    final now = DateTime.now().millisecondsSinceEpoch;
    await raw.insert('decks', {
      'id': 1,
      'name': '测试词书',
      'total': 3,
      'created_at': now,
    });
    await raw.insert('words', {
      'id': 1,
      'deck_id': 1,
      'spelling': 'adapt',
      'created_at': now,
    });
    await raw.insert('words', {
      'id': 2,
      'deck_id': 1,
      'spelling': 'focus',
      'mnemonic': '用户手写助记',
      'mnemonic_custom': 1,
      'created_at': now,
    });
    await raw.insert('words', {
      'id': 3,
      'deck_id': 1,
      'spelling': 'legacy',
      'examples': jsonEncode([
        {'en': 'Old example.', 'zh': '旧例句'},
      ]),
      'created_at': now,
    });

    final response = jsonEncode({
      'mnemonic': 'AI 助记内容',
      'examples': [
        {'en': 'AI example one.', 'zh': 'AI 例句一'},
        {'en': 'AI example two.', 'zh': 'AI 例句二'},
      ],
    });
    final service = AiBatchEnrichService(
      database: AppDatabase.forTesting(raw),
      client: _FakeAiChatClient(response),
    );

    expect(
      await service.countEligible(
        deckId: 1,
        fillMnemonic: true,
        fillExamples: true,
      ),
      3,
    );

    final progress = <AiBatchEnrichProgress>[];
    final result = await service.run(
      config: const AiConfig(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-chat',
      ),
      options: const AiBatchEnrichOptions(
        deckId: 1,
        batchSize: 3,
        fillMnemonic: true,
        fillExamples: true,
      ),
      control: AiBatchEnrichControl(),
      onProgress: progress.add,
    );

    expect(result.processed, 3);
    expect(result.updated, 3);
    expect(result.failed, 0);
    expect(progress, hasLength(3));

    final rows = await raw.query('words', orderBy: 'id ASC');
    final adapt = rows.firstWhere((row) => row['id'] == 1);
    expect(adapt['mnemonic'], 'AI 助记内容');
    expect(adapt['mnemonic_tag'], 'AI');
    expect(jsonDecode(adapt['examples'] as String), hasLength(2));

    final focus = rows.firstWhere((row) => row['id'] == 2);
    expect(focus['mnemonic'], '用户手写助记');
    expect(focus['mnemonic_custom'], 1);
    expect(jsonDecode(focus['examples'] as String), hasLength(2));

    final legacy = rows.firstWhere((row) => row['id'] == 3);
    expect(legacy['mnemonic'], 'AI 助记内容');
    expect(
      (jsonDecode(legacy['examples'] as String) as List).single['en'],
      'Old example.',
    );
  });

  test('supports cancellation before processing', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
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
    final service = AiBatchEnrichService(
      database: AppDatabase.forTesting(raw),
      client: _FakeAiChatClient('{}'),
    );
    final control = AiBatchEnrichControl()..cancel();
    final result = await service.run(
      config: const AiConfig(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-chat',
      ),
      options: const AiBatchEnrichOptions(
        deckId: 1,
        batchSize: 10,
        fillMnemonic: true,
        fillExamples: true,
      ),
      control: control,
      onProgress: (_) {},
    );
    expect(result.cancelled, isTrue);
    expect(result.processed, 0);
  });
}