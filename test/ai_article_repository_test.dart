import 'package:flutter_test/flutter_test.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/models/ai_article.dart';
import 'package:momo/data/repositories/ai_article_repository.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  test('saves, lists, loads and deletes AI articles', () async {
    final raw = InMemorySqfliteDatabase.open();
    addTearDown(() => raw.close());
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    final repository = AiArticleRepository(
      database: AppDatabase.forTesting(raw),
    );
    final article = AiArticle(
      title: 'A Quiet Morning',
      style: AiArticleStyle.dailyStory,
      customTopic: '',
      length: AiArticleLength.short,
      source: 'today_focus',
      targetWords: const ['adapt', 'focus'],
      coveredWords: const ['adapt'],
      paragraphs: const [
        AiArticleParagraph(
          en: 'She [[adapted|adapt]] quickly.',
          zh: '她很快适应了。',
        ),
      ],
      model: 'deepseek-chat',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    final id = await repository.save(article);
    expect(id, greaterThan(0));

    final articles = await repository.list();
    expect(articles, hasLength(1));
    expect(articles.single.title, 'A Quiet Morning');
    expect(articles.single.targetCount, 2);
    expect(articles.single.coveredCount, 1);
    expect(articles.single.paragraphs.single.zh, '她很快适应了。');

    final loaded = await repository.load(id);
    expect(loaded, isNotNull);
    expect(loaded!.style, AiArticleStyle.dailyStory);
    expect(loaded.length, AiArticleLength.short);

    await repository.delete(id);
    expect(await repository.list(), isEmpty);
  });
}