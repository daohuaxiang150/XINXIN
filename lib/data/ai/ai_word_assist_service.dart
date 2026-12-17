import 'dart:convert';

import '../../core/ai/ai_config.dart';
import '../../core/ai/ai_error.dart';
import '../../core/ai/ai_message.dart';
import '../../core/ai/openai_compatible_client.dart';
import '../models/word.dart';
import '../repositories/ai_word_cache_repository.dart';

enum AiWordSkill {
  mnemonic('mnemonic', 'AI 助记'),
  discrimination('discrimination', '形近辨析'),
  examples('examples', 'AI 例句'),
  correction('correction', '造句批改');

  const AiWordSkill(this.storageKey, this.label);

  final String storageKey;
  final String label;
}

class AiWordAssistRequest {
  const AiWordAssistRequest({
    required this.config,
    required this.word,
    required this.skill,
    this.userSentence = '',
  });

  final AiConfig config;
  final Word word;
  final AiWordSkill skill;
  final String userSentence;

  String get inputHash {
    if (skill != AiWordSkill.correction) return '';
    return hashText(userSentence.trim());
  }

  static String hashText(String input) {
    var hash = 0xcbf29ce484222325;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toRadixString(16);
  }
}

sealed class AiWordAssistEvent {
  const AiWordAssistEvent();
}

final class AiWordAssistDeltaEvent extends AiWordAssistEvent {
  const AiWordAssistDeltaEvent(this.text);

  final String text;
}

final class AiWordAssistCompletedEvent extends AiWordAssistEvent {
  const AiWordAssistCompletedEvent(this.text);

  final String text;
}

final class AiWordAssistFailedEvent extends AiWordAssistEvent {
  const AiWordAssistFailedEvent(this.error);

  final AiException error;
}

class AiWordAssistService {
  AiWordAssistService({
    AiChatClient? client,
    AiWordCacheRepository? repository,
  }) : _client = client ?? AiChatClient(),
       _repository = repository ?? AiWordCacheRepository();

  final AiChatClient _client;
  final AiWordCacheRepository _repository;

  Stream<AiWordAssistEvent> generate(AiWordAssistRequest request) async* {
    final buffer = StringBuffer();
    await for (final event in _client.stream(
      config: request.config,
      messages: [
        AiMessage.system(_systemPrompt),
        AiMessage.user(_userPrompt(request)),
      ],
      temperature: 0.7,
      maxTokens: 900,
    )) {
      switch (event) {
        case AiDelta(:final text):
          buffer.write(text);
          yield AiWordAssistDeltaEvent(buffer.toString());
        case AiDone(:final fullText):
          yield AiWordAssistCompletedEvent(
            fullText.isEmpty ? buffer.toString() : fullText,
          );
        case AiFailure(:final error):
          yield AiWordAssistFailedEvent(error);
      }
    }
  }

  Future<void> saveCache({
    required AiWordAssistRequest request,
    required String content,
  }) {
    return _repository.save(
      wordId: request.word.id,
      kind: request.skill.storageKey,
      content: content,
      inputHash: request.inputHash,
      model: request.config.model,
    );
  }

  static const String _systemPrompt =
      '你是一位专业英语词汇教学助手。请直接输出中文为主的学习内容，'
      '语言简洁准确、排版清晰，不要输出与任务无关的说明或思考过程。';

  static String _userPrompt(AiWordAssistRequest request) {
    final word = request.word;
    final meaning = word.primaryMeaning.trim();
    final base =
        '单词：${word.spelling}\n'
        '音标：${word.phonetic}\n'
        '释义：${meaning.isEmpty ? '暂无' : meaning}\n'
        '现有助记：${word.mnemonic.trim().isEmpty ? '暂无' : word.mnemonic.trim()}\n';

    return switch (request.skill) {
      AiWordSkill.mnemonic =>
        '$base\n请生成一份高质量助记，严格包含三部分：\n'
            '1. 词根词缀拆解（说明各部分含义）\n'
            '2. 脑洞谐音或画面联想（要具体、好记）\n'
            '3. 常用短语搭配（2 条）\n'
            '每个部分用简短标题分隔，总长度控制在 220 字以内。',
      AiWordSkill.discrimination =>
        '$base\n请给出 2–4 个最容易与 target word 混淆的形近词或近义词。'
            '每一项使用以下结构：\n'
            '### 单词\n'
            '- 核心差异：...\n'
            '- 一句话锚点：...\n'
            '- 对比短句：英文短句 + 中文\n'
            '最后给出一句话记忆提示。',
      AiWordSkill.examples =>
        '$base\n请生成 2 条地道、自然、符合当代英语习惯的新例句，'
            '每条包含英文原句和中文翻译，并尽量覆盖该词的不同常见搭配。'
            '使用「1. 英文 / 中文」和「2. 英文 / 中文」的格式。',
      AiWordSkill.correction =>
        '$base\n用户用该词造的句子：${request.userSentence.trim()}\n\n'
            '请像私人外教一样批改：\n'
            '1. 语法问题（没有则写明「无明显语法问题」）\n'
            '2. 地道度与用词点评\n'
            '3. 母语者升级版表达（英文 + 中文）\n'
            '4. 一句话改进建议',
    };
  }
}