import 'dart:async';
import 'dart:convert';

import '../../core/ai/ai_config.dart';
import '../../core/ai/ai_message.dart';
import '../../core/ai/openai_compatible_client.dart';
import '../db/app_database.dart';
import '../models/word.dart';

class AiBatchEnrichOptions {
  const AiBatchEnrichOptions({
    required this.deckId,
    required this.batchSize,
    required this.fillMnemonic,
    required this.fillExamples,
  });

  final int deckId;
  final int batchSize;
  final bool fillMnemonic;
  final bool fillExamples;
}

class AiBatchEnrichProgress {
  const AiBatchEnrichProgress({
    required this.completed,
    required this.total,
    required this.currentWord,
    required this.updated,
    required this.failed,
    required this.cancelled,
  });

  final int completed;
  final int total;
  final String currentWord;
  final int updated;
  final int failed;
  final bool cancelled;

  double get fraction => total == 0 ? 0 : completed / total;
}

class AiBatchEnrichResult {
  const AiBatchEnrichResult({
    required this.processed,
    required this.updated,
    required this.failed,
    required this.cancelled,
    required this.errors,
  });

  final int processed;
  final int updated;
  final int failed;
  final bool cancelled;
  final List<String> errors;
}

class AiBatchEnrichControl {
  bool _paused = false;
  bool _cancelled = false;

  bool get isPaused => _paused;
  bool get isCancelled => _cancelled;

  void pause() => _paused = true;
  void resume() => _paused = false;
  void cancel() => _cancelled = true;

  Future<void> waitIfPaused() async {
    while (_paused && !_cancelled) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }
}

class AiBatchEnrichService {
  AiBatchEnrichService({AppDatabase? database, AiChatClient? client})
    : _database = database ?? AppDatabase.instance,
      _client = client ?? AiChatClient();

  final AppDatabase _database;
  final AiChatClient _client;

  static const Duration requestInterval = Duration(milliseconds: 450);

  Future<int> countEligible({
    required int deckId,
    required bool fillMnemonic,
    required bool fillExamples,
  }) async {
    final db = await _database.database;
    final clauses = <String>[];
    if (fillMnemonic) {
      clauses.add("(mnemonic IS NULL OR TRIM(mnemonic) = '')");
    }
    if (fillExamples) {
      clauses.add(
        "(examples IS NULL OR TRIM(examples) = '' OR TRIM(examples) = '[]' OR TRIM(examples) = 'null')",
      );
    }
    if (clauses.isEmpty) return 0;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM words WHERE deck_id = ? AND (${clauses.join(' OR ')})',
      [deckId],
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  Future<AiBatchEnrichResult> run({
    required AiConfig config,
    required AiBatchEnrichOptions options,
    required AiBatchEnrichControl control,
    required void Function(AiBatchEnrichProgress) onProgress,
  }) async {
    final db = await _database.database;
    final clauses = <String>[];
    if (options.fillMnemonic) {
      clauses.add("(mnemonic IS NULL OR TRIM(mnemonic) = '')");
    }
    if (options.fillExamples) {
      clauses.add(
        "(examples IS NULL OR TRIM(examples) = '' OR TRIM(examples) = '[]' OR TRIM(examples) = 'null')",
      );
    }
    if (clauses.isEmpty) {
      return const AiBatchEnrichResult(
        processed: 0,
        updated: 0,
        failed: 0,
        cancelled: false,
        errors: [],
      );
    }

    final rows = await db.rawQuery(
      'SELECT * FROM words WHERE deck_id = ? AND (${clauses.join(' OR ')}) '
      'ORDER BY id ASC LIMIT ?',
      [options.deckId, options.batchSize],
    );
    final words = rows.map(Word.fromDbMap).toList(growable: false);
    var processed = 0;
    var updated = 0;
    var failed = 0;
    final errors = <String>[];

    for (var i = 0; i < words.length; i++) {
      if (control.isCancelled) break;
      await control.waitIfPaused();
      if (control.isCancelled) break;
      final word = words[i];
      try {
        final rawText = await _generateOne(
          config: config,
          word: word,
          options: options,
        );
        final content = _parseContent(rawText);
        final didUpdate = await _applyContent(
          word: word,
          content: content,
          options: options,
        );
        if (didUpdate) {
          updated += 1;
        }
      } catch (error) {
        failed += 1;
        errors.add('${word.spelling}: $error');
      }
      processed += 1;
      onProgress(
        AiBatchEnrichProgress(
          completed: processed,
          total: words.length,
          currentWord: word.spelling,
          updated: updated,
          failed: failed,
          cancelled: control.isCancelled,
        ),
      );
      if (i < words.length - 1 && !control.isCancelled) {
        await Future<void>.delayed(requestInterval);
      }
    }

    return AiBatchEnrichResult(
      processed: processed,
      updated: updated,
      failed: failed,
      cancelled: control.isCancelled,
      errors: errors,
    );
  }

  Future<String> _generateOne({
    required AiConfig config,
    required Word word,
    required AiBatchEnrichOptions options,
  }) async {
    final missing = <String>[
      if (options.fillMnemonic && word.mnemonic.trim().isEmpty) '助记',
      if (options.fillExamples && word.examples.isEmpty) '例句',
    ];
    final buffer = StringBuffer();
    await for (final event in _client.stream(
      config: config,
      messages: [
        AiMessage.system(
          '你是一位严谨的英语词汇编辑。请只输出严格 JSON，不要 Markdown 代码块，不要解释。',
        ),
        AiMessage.user(
          '请为以下英语单词补全学习资料：\n'
          '单词：${word.spelling}\n'
          '音标：${word.phonetic}\n'
          '现有释义：${word.primaryMeaning}\n'
          '需要补全：${missing.join('、')}\n\n'
          '输出格式：\n'
          '{"mnemonic":"词根词缀拆解 + 脑洞联想 + 常用搭配（中文，200字内）",'
          '"examples":[{"en":"地道英文例句","zh":"中文翻译"}]}\n'
          '如果只需要补全例句，可省略 mnemonic；如果只需要补全助记，可省略 examples。'
          '不要覆盖已有内容。',
        ),
      ],
      temperature: 0.7,
      maxTokens: 800,
    )) {
      switch (event) {
        case AiDelta(:final text):
          buffer.write(text);
        case AiDone(:final fullText):
          return fullText.isEmpty ? buffer.toString() : fullText;
        case AiFailure(:final error):
          throw error;
      }
    }
    return buffer.toString();
  }

  static Map<String, dynamic> _parseContent(String raw) {
    var text = raw.trim();
    if (text.startsWith('```')) {
      text = text.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      text = text.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const FormatException('AI 未返回 JSON 格式内容');
    }
    final decoded = jsonDecode(text.substring(start, end + 1));
    if (decoded is! Map) throw const FormatException('AI 返回内容不是对象');
    return Map<String, dynamic>.from(decoded);
  }

  Future<bool> _applyContent({
    required Word word,
    required Map<String, dynamic> content,
    required AiBatchEnrichOptions options,
  }) async {
    final db = await _database.database;
    final values = <String, Object?>{};
    if (options.fillMnemonic && word.mnemonic.trim().isEmpty) {
      final mnemonic = content['mnemonic'];
      if (mnemonic is String && mnemonic.trim().isNotEmpty) {
        values['mnemonic'] = mnemonic.trim();
        values['mnemonic_tag'] = 'AI';
        values['mnemonic_custom'] = 0;
      }
    }
    if (options.fillExamples && word.examples.isEmpty) {
      final examples = content['examples'];
      if (examples is List && examples.isNotEmpty) {
        final parsed = <Map<String, String>>[];
        for (final item in examples) {
          if (item is Map) {
            final en = (item['en'] as String?)?.trim() ?? '';
            final zh = (item['zh'] as String?)?.trim() ?? '';
            if (en.isNotEmpty) parsed.add({'en': en, 'zh': zh});
          }
        }
        if (parsed.isNotEmpty) {
          values['examples'] = jsonEncode(parsed);
        }
      }
    }
    if (values.isEmpty) return false;
    await db.update(
      'words',
      values,
      where: 'id = ?',
      whereArgs: [word.id],
    );
    return true;
  }
}