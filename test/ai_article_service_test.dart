import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/ai/ai_article_parser.dart';
import 'package:momo/core/ai/ai_config.dart';
import 'package:momo/data/ai/ai_article_service.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/models/ai_article.dart';
import 'package:momo/data/models/word.dart';
import 'package:momo/data/repositories/ai_article_repository.dart';
import 'package:momo/data/repositories/ai_word_selection_repository.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  test('saves generated article with ordered covered words', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    final repository = AiArticleRepository(
      database: AppDatabase.forTesting(raw),
    );
    final service = AiArticleService(repository: repository);

    const wordA = Word(
      id: 1,
      spelling: 'adapt',
      phonetic: '',
      definitions: [],
      examples: [],
      mnemonic: '',
      forms: [],
    );
    const wordB = Word(
      id: 2,
      spelling: 'focus',
      phonetic: '',
      definitions: [],
      examples: [],
      mnemonic: '',
      forms: [],
    );
    final request = AiArticleGenerationRequest(
      config: const AiConfig(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-chat',
      ),
      words: const [
        AiWordCandidate(word: wordA),
        AiWordCandidate(word: wordB),
      ],
      style: AiArticleStyle.dailyStory,
      customTopic: '',
      length: AiArticleLength.short,
      source: 'today_focus',
    );
    const snapshot = AiArticleSnapshot(
      title: 'A Quiet Morning',
      paragraphs: [
        AiArticleParagraph(
          en: 'She [[adapted|adapt]] quickly.',
          zh: '她很快适应了。',
        ),
      ],
    );

    await service.save(snapshot: snapshot, request: request);
    final articles = await repository.list();
    expect(articles, hasLength(1));
    expect(articles.single.targetWords, ['adapt', 'focus']);
    expect(articles.single.coveredWords, ['adapt']);
    expect(articles.single.styleLabel, '日常故事');
  });
}