import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

class BackupResult {
  const BackupResult({
    required this.decks,
    required this.words,
    required this.reviewStates,
    required this.revlog,
  });

  final int decks;
  final int words;
  final int reviewStates;
  final int revlog;
}

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

class BackupService {
  const BackupService({this.database});

  final AppDatabase? database;

  AppDatabase get _db => database ?? AppDatabase.instance;

  static const Set<String> _deckColumns = {'id', 'name', 'total', 'created_at'};
  static const Set<String> _wordColumns = {
    'id',
    'deck_id',
    'spelling',
    'phonetic',
    'accent',
    'definitions',
    'examples',
    'mnemonic',
    'mnemonic_tag',
    'mnemonic_custom',
    'forms',
    'tags',
    'audio_path',
    'audio_uk_path',
    'audio_us_path',
    'category',
    'unit',
    'unit_order',
    'selected',
    'created_at',
  };
  static const Set<String> _reviewStateColumns = {
    'word_id',
    'state',
    'step',
    'stability',
    's_short',
    'difficulty',
    'due',
    'last_review',
    'reps',
    'lapses',
    'consolidation_step',
    'consolidation_target',
    'consolidation_day',
    'consolidation_order',
    'updated_at',
  };
  static const Set<String> _revlogColumns = {
    'id',
    'word_id',
    'rating',
    'state',
    'due',
    'stability',
    's_short',
    'difficulty',
    'elapsed_ms',
    'review_ms',
    'is_consolidation',
    'reviewed_at',
  };
  static const Set<String> _settingsColumns = {'key', 'value'};
  static const Set<String> _aiArticleColumns = {
    'id',
    'title',
    'style',
    'custom_topic',
    'length',
    'source',
    'target_words',
    'covered_words',
    'paragraphs',
    'model',
    'created_at',
  };
  static const Set<String> _aiWordCacheColumns = {
    'id',
    'word_id',
    'kind',
    'input_hash',
    'content',
    'model',
    'created_at',
    'updated_at',
  };

  Future<Uint8List> exportJson() async {
    final db = await _db.database;
    final settings = await db.query('settings');
    final payload = <String, Object?>{
      'app': 'momo',
      'version': 4,
      'exportedAt': DateTime.now().toIso8601String(),
      'decks': await db.query('decks'),
      'words': await db.query('words'),
      'reviewStates': await db.query('review_states'),
      'revlog': await db.query('revlog'),
      'settings': settings
          .where((row) => row['key'] != 'ai_api_key')
          .toList(growable: false),
      'aiArticles': await db.query('ai_articles'),
      'aiWordCache': await db.query('ai_word_cache'),
    };
    final text = await Isolate.run(
      () => const JsonEncoder.withIndent('  ').convert(payload),
    );
    return Uint8List.fromList(utf8.encode(text));
  }

  Future<BackupResult> restore(Uint8List bytes) async {
    final Map<String, dynamic> payload;
    try {
      payload = await Isolate.run(() {
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) {
          throw const BackupException('备份文件格式不正确。');
        }
        return decoded;
      });
    } on FormatException {
      throw const BackupException('备份文件不是有效的 JSON。');
    }

    if (payload['app'] != 'xinxin' && payload['app'] != 'momo') {
      throw const BackupException('不是「XINXIN」的备份文件。');
    }
    final version = payload['version'];
    if (version != 1 && version != 2 && version != 3 && version != 4) {
      throw const BackupException('备份版本不受支持。');
    }

    final decks = _asList(payload['decks']);
    final words = _asList(payload['words']);
    final reviewStates = _asList(payload['reviewStates']);
    final revlog = _asList(payload['revlog']);
    final settings = _asList(payload['settings']);
    final aiArticles = _asList(payload['aiArticles']);
    final aiWordCache = _asList(payload['aiWordCache']);
    if (decks.isEmpty || words.isEmpty) {
      throw const BackupException('备份内容不完整，已取消恢复。');
    }

    final db = await _db.database;
    final existingApiKeyRows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['ai_api_key'],
      limit: 1,
    );
    final existingApiKey = existingApiKeyRows.isEmpty
        ? ''
        : (existingApiKeyRows.first['value'] as String?) ?? '';

    await db.transaction((txn) async {
      await txn.delete('revlog');
      await txn.delete('review_states');
      await txn.delete('words');
      await txn.delete('decks');
      await txn.delete('settings');
      if (version >= 4) {
        await txn.delete('ai_word_cache');
        await txn.delete('ai_articles');
      }

      final deckBatch = txn.batch();
      for (final row in decks) {
        deckBatch.insert(
          'decks',
          _filterColumns(row, _deckColumns),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await deckBatch.commit(noResult: true);

      final wordBatch = txn.batch();
      for (final row in words) {
        wordBatch.insert(
          'words',
          normalizeWordRow(row),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await wordBatch.commit(noResult: true);

      final stateBatch = txn.batch();
      for (final row in reviewStates) {
        stateBatch.insert(
          'review_states',
          normalizeReviewStateRow(row),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await stateBatch.commit(noResult: true);

      final revlogBatch = txn.batch();
      for (final row in revlog) {
        revlogBatch.insert(
          'revlog',
          normalizeRevlogRow(row),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await revlogBatch.commit(noResult: true);

      final settingsBatch = txn.batch();
      for (final row in settings) {
        settingsBatch.insert(
          'settings',
          _filterColumns(row, _settingsColumns),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (existingApiKey.isNotEmpty) {
        settingsBatch.insert(
          'settings',
          {'key': 'ai_api_key', 'value': existingApiKey},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await settingsBatch.commit(noResult: true);

      if (version >= 4) {
        final articleBatch = txn.batch();
        for (final row in aiArticles) {
          articleBatch.insert(
            'ai_articles',
            _filterColumns(row, _aiArticleColumns),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await articleBatch.commit(noResult: true);

        final cacheBatch = txn.batch();
        for (final row in aiWordCache) {
          cacheBatch.insert(
            'ai_word_cache',
            _filterColumns(row, _aiWordCacheColumns),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await cacheBatch.commit(noResult: true);
      }
    });

    return BackupResult(
      decks: decks.length,
      words: words.length,
      reviewStates: reviewStates.length,
      revlog: revlog.length,
    );
  }

  /// Normalizes a `words` backup row (including v1/v2 backups) into a lossless
  /// v3/v4 row with default mnemonic metadata.
  static Map<String, Object?> normalizeWordRow(Map<String, Object?> raw) {
    final row = _filterColumns(raw, _wordColumns);
    row['mnemonic_tag'] = (row['mnemonic_tag'] as String?) ?? '';
    row['mnemonic_custom'] = (row['mnemonic_custom'] as num?)?.toInt() ?? 0;
    row['category'] = (row['category'] as String?) ?? '';
    row['unit'] = (row['unit'] as String?) ?? '';
    row['unit_order'] = (row['unit_order'] as num?)?.toInt() ?? 0;
    return row;
  }

  /// Normalizes a `review_states` backup row (including v1 FSRS-6 backups) into
  /// a lossless v2 FSRS-7 row.
  static Map<String, Object?> normalizeReviewStateRow(
    Map<String, Object?> raw,
  ) {
    final row = _filterColumns(raw, _reviewStateColumns);
    final stability = (row['stability'] as num?)?.toDouble();
    final sShort = (row['s_short'] as num?)?.toDouble();
    if (sShort == null && stability != null) {
      row['s_short'] = stability * 0.8;
    }
    row['consolidation_step'] = (row['consolidation_step'] as num?)?.toInt() ?? 0;
    row['consolidation_target'] =
        (row['consolidation_target'] as num?)?.toInt() ?? 0;
    row['consolidation_order'] =
        (row['consolidation_order'] as num?)?.toInt() ?? 0;
    return row;
  }

  /// Normalizes a `revlog` backup row (including v1 backups) into a v2 row.
  static Map<String, Object?> normalizeRevlogRow(Map<String, Object?> raw) {
    final row = _filterColumns(raw, _revlogColumns);
    row['is_consolidation'] = (row['is_consolidation'] as num?)?.toInt() ?? 0;
    return row;
  }

  static Map<String, Object?> _filterColumns(
    Map<String, Object?> raw,
    Set<String> allowed,
  ) {
    final filtered = <String, Object?>{};
    for (final entry in raw.entries) {
      if (allowed.contains(entry.key)) {
        filtered[entry.key] = entry.value;
      }
    }
    return filtered;
  }

  List<Map<String, Object?>> _asList(Object? value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, Object?>.from(item))
        .toList(growable: false);
  }
}
