import '../../core/ai/ai_article_parser.dart';
import '../../core/ai/ai_config.dart';
import '../../core/ai/ai_error.dart';
import '../../core/ai/ai_message.dart';
import '../../core/ai/openai_compatible_client.dart';
import '../models/ai_article.dart';
import '../repositories/ai_article_repository.dart';
import '../repositories/ai_word_selection_repository.dart';

sealed class AiArticleEvent {
  const AiArticleEvent();
}

final class AiArticleDeltaEvent extends AiArticleEvent {
  const AiArticleDeltaEvent({required this.snapshot, required this.raw});

  final AiArticleSnapshot snapshot;
  final String raw;
}

final class AiArticleCompletedEvent extends AiArticleEvent {
  const AiArticleCompletedEvent({required this.snapshot, required this.raw});

  final AiArticleSnapshot snapshot;
  final String raw;
}

final class AiArticleFailedEvent extends AiArticleEvent {
  const AiArticleFailedEvent(this.error);

  final AiException error;
}

class AiArticleGenerationRequest {
  const AiArticleGenerationRequest({
    required this.config,
    required this.words,
    required this.style,
    required this.customTopic,
    required this.length,
    required this.source,
  });

  final AiConfig config;
  final List<AiWordCandidate> words;
  final AiArticleStyle style;
  final String customTopic;
  final AiArticleLength length;
  final String source;
}

class AiArticleService {
  AiArticleService({AiChatClient? client, AiArticleRepository? repository})
    : _client = client ?? AiChatClient(),
      _repository = repository ?? AiArticleRepository();

  final AiChatClient _client;
  final AiArticleRepository _repository;

  Stream<AiArticleEvent> generate(AiArticleGenerationRequest request) async* {
    final buffer = StringBuffer();
    final messages = [
      AiMessage.system(_systemPrompt),
      AiMessage.user(_userPrompt(request)),
    ];

    await for (final event in _client.stream(
      config: request.config,
      messages: messages,
      temperature: 0.8,
      maxTokens: request.length == AiArticleLength.long ? 1800 : 1100,
    )) {
      switch (event) {
        case AiDelta(:final text):
          buffer.write(text);
          yield AiArticleDeltaEvent(
            snapshot: AiArticleParser.parse(buffer.toString()),
            raw: buffer.toString(),
          );
        case AiDone(:final fullText):
          final raw = fullText.isEmpty ? buffer.toString() : fullText;
          yield AiArticleCompletedEvent(
            snapshot: AiArticleParser.parse(raw),
            raw: raw,
          );
        case AiFailure(:final error):
          yield AiArticleFailedEvent(error);
      }
    }
  }

  Future<int> save({
    required AiArticleSnapshot snapshot,
    required AiArticleGenerationRequest request,
  }) {
    final covered = snapshot.coveredLemmas;
    final orderedCovered = <String>[];
    for (final candidate in request.words) {
      final spelling = candidate.word.spelling;
      if (covered.contains(spelling.toLowerCase()) &&
          !orderedCovered.contains(spelling)) {
        orderedCovered.add(spelling);
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final article = AiArticle(
      title: snapshot.title.trim().isEmpty
          ? 'AI 语境精读'
          : snapshot.title.trim(),
      style: request.style,
      customTopic: request.customTopic.trim(),
      length: request.length,
      source: request.source,
      targetWords: request.words
          .map((candidate) => candidate.word.spelling)
          .toList(growable: false),
      coveredWords: orderedCovered,
      paragraphs: snapshot.paragraphs,
      model: request.config.model,
      createdAt: now,
    );
    return _repository.save(article);
  }

  static const String _systemPrompt = '''
你是一位英语学习内容作者。请使用用户给出的目标词创作一篇地道自然的英文短文，并提供逐段中文翻译。

必须严格遵循以下输出格式，禁止输出任何额外说明或思考过程：
【TITLE】英文标题
【EN】第一段英文
【ZH】第一段中文翻译
【EN】第二段英文
【ZH】第二段中文翻译

要求：
1. 目标词在英文中首次出现时，使用 [[文章中实际词形|原型词]] 标记，例如 [[adapted|adapt]]；非目标词不要标记。
2. 覆盖尽可能多的目标词，词形可以自然变化（时态、单复数、派生词等）。
3. 英文必须地道自然、有画面感，避免逐词硬凑；中文翻译要准确流畅。
4. 每段 2–4 句，共 2–4 段；所有内容必须使用上述标记格式。
''';

  static String _userPrompt(AiArticleGenerationRequest request) {
    final words = request.words
        .map((candidate) {
          final meaning = candidate.word.primaryMeaning.trim();
          return meaning.isEmpty
              ? candidate.word.spelling
              : '${candidate.word.spelling}（$meaning）';
        })
        .join('、');
    final styleHint = _styleHint(request.style);
    final topic = request.style == AiArticleStyle.custom
        ? (request.customTopic.trim().isEmpty
              ? '自由发挥'
              : request.customTopic.trim())
        : request.style.label;
    final length = request.length == AiArticleLength.short ? 130 : 240;
    return '目标词（共 ${request.words.length} 个）：$words\n'
        '风格：$topic（$styleHint）\n'
        '篇幅：${request.length.label}，约 $length 词\n'
        '请确保短文自然连贯，并尽量覆盖全部目标词。';
  }

  static String _styleHint(AiArticleStyle style) {
    return switch (style) {
      AiArticleStyle.dailyStory => '温暖细腻的日常故事',
      AiArticleStyle.suspense => '带有反转的悬疑脑洞',
      AiArticleStyle.tech => '有科技前沿感的报道或畅想',
      AiArticleStyle.drama => '自然口语化的美剧对白',
      AiArticleStyle.exam => '考研或雅思阅读风格',
      AiArticleStyle.custom => '按用户给出的主题写作',
    };
  }
}