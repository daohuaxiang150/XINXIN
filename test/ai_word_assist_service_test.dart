import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/ai/ai_config.dart';
import 'package:momo/core/ai/ai_message.dart';
import 'package:momo/core/ai/openai_compatible_client.dart';
import 'package:momo/data/ai/ai_word_assist_service.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/models/word.dart';
import 'package:momo/data/repositories/ai_word_cache_repository.dart';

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
  test('streams AI assist text and stores it in local cache', () async {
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
    final cache = AiWordCacheRepository(
      database: AppDatabase.forTesting(raw),
    );
    final service = AiWordAssistService(
      client: _FakeAiChatClient('词根 + 联想 + 搭配'),
      repository: cache,
    );
    const word = Word(
      id: 1,
      spelling: 'adapt',
      phonetic: '/əˈdæpt/',
      definitions: [],
      examples: [],
      mnemonic: '',
      forms: [],
    );
    const request = AiWordAssistRequest(
      config: AiConfig(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-chat',
      ),
      word: word,
      skill: AiWordSkill.mnemonic,
    );

    final events = await service.generate(request).toList();
    expect(events.whereType<AiWordAssistDeltaEvent>().last.text, '词根 + 联想 + 搭配');
    expect(
      events.whereType<AiWordAssistCompletedEvent>().single.text,
      '词根 + 联想 + 搭配',
    );

    await service.saveCache(
      request: request,
      content: '词根 + 联想 + 搭配',
    );
    final cached = await cache.find(wordId: 1, kind: 'mnemonic');
    expect(cached?.content, '词根 + 联想 + 搭配');
  });

  test('correction cache key changes with the user sentence', () {
    const word = Word(
      id: 1,
      spelling: 'adapt',
      phonetic: '',
      definitions: [],
      examples: [],
      mnemonic: '',
      forms: [],
    );
    const requestA = AiWordAssistRequest(
      config: AiConfig(),
      word: word,
      skill: AiWordSkill.correction,
      userSentence: 'I adapt to it.',
    );
    const requestB = AiWordAssistRequest(
      config: AiConfig(),
      word: word,
      skill: AiWordSkill.correction,
      userSentence: 'She adapts well.',
    );
    expect(requestA.inputHash, isNotEmpty);
    expect(requestA.inputHash, isNot(requestB.inputHash));
  });
}