import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import '../db/app_database.dart';
import '../models/word.dart';
import 'import_models.dart';

enum EnrichStrategy {
  fillEmptyOnly('仅补全空缺', '默认策略 · 严禁覆盖用户手写助记及已有内容'),
  overwriteSelected('覆写所选字段', '高风险 · 将以源文件非空值覆盖已选映射字段');

  const EnrichStrategy(this.label, this.description);

  final String label;
  final String description;
}

class EnrichResult {
  const EnrichResult({
    required this.sourceTotal,
    required this.matchedWords,
    required this.updatedWords,
    required this.enrichedPhonetics,
    required this.enrichedDefinitions,
    required this.enrichedExamples,
    required this.enrichedMnemonics,
    required this.enrichedForms,
    required this.enrichedAudio,
    required this.enrichedTags,
    required this.protectedCustomMnemonics,
  });

  final int sourceTotal;
  final int matchedWords;
  final int updatedWords;
  final int enrichedPhonetics;
  final int enrichedDefinitions;
  final int enrichedExamples;
  final int enrichedMnemonics;
  final int enrichedForms;
  final int enrichedAudio;
  final int enrichedTags;
  final int protectedCustomMnemonics;
}

class EnrichService {
  const EnrichService({this.database});

  final AppDatabase? database;

  AppDatabase get _db => database ?? AppDatabase.instance;

  /// Normalizes English words for cross-dictionary matching: trims outer
  /// whitespace, collapses internal spaces, and lowercases.
  static String normalizeKey(String spelling) {
    return spelling.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  Future<EnrichResult> enrichFromWords({
    required List<Word> sourceWords,
    required Set<ImportField> targetFields,
    required EnrichStrategy strategy,
    int? deckId,
    Map<String, String> mediaPaths = const {},
    void Function(double progress)? onProgress,
  }) async {
    if (sourceWords.isEmpty) {
      onProgress?.call(1.0);
      return const EnrichResult(
        sourceTotal: 0,
        matchedWords: 0,
        updatedWords: 0,
        enrichedPhonetics: 0,
        enrichedDefinitions: 0,
        enrichedExamples: 0,
        enrichedMnemonics: 0,
        enrichedForms: 0,
        enrichedAudio: 0,
        enrichedTags: 0,
        protectedCustomMnemonics: 0,
      );
    }

    final db = await _db.database;
    final localRows = await db.query(
      'words',
      columns: [
        'id',
        'spelling',
        'phonetic',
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
      ],
      where: deckId == null ? null : 'deck_id = ?',
      whereArgs: deckId == null ? null : [deckId],
    );

    final serializedLocal = localRows
        .map((row) => Map<String, Object?>.from(row))
        .toList(growable: false);
    final serializedSource = sourceWords
        .map(
          (w) => <String, Object?>{
            'spelling': w.spelling,
            'phonetic': w.phonetic,
            'definitions': w.definitions.map((d) => d.toJson()).toList(),
            'examples': w.examples.map((e) => e.toJson()).toList(),
            'mnemonic': w.mnemonic,
            'mnemonicTag': w.mnemonicTag,
            'forms': w.forms,
            'tags': w.tags,
            'audioPath': w.audioPath,
            'audioUkPath': w.audioUkPath,
            'audioUsPath': w.audioUsPath,
          },
        )
        .toList(growable: false);
    final fieldIndices = targetFields.map((f) => f.index).toList(growable: false);
    final overwrite = strategy == EnrichStrategy.overwriteSelected;

    onProgress?.call(0.15);

    final plan = await Isolate.run(
      () => _computeEnrichPlan(
        localRows: serializedLocal,
        sourceRows: serializedSource,
        fieldIndices: fieldIndices,
        overwrite: overwrite,
        mediaPaths: mediaPaths,
      ),
    );

    final updates = (plan['updates'] as List).cast<Map<String, Object?>>();
    if (updates.isNotEmpty) {
      const chunkSize = 150;
      for (var i = 0; i < updates.length; i += chunkSize) {
        final end = math.min(i + chunkSize, updates.length);
        final chunk = updates.sublist(i, end);
        await db.transaction((txn) async {
          final batch = txn.batch();
          for (final entry in chunk) {
            final id = entry['id'] as int;
            final values = Map<String, Object?>.from(
              entry['values'] as Map<Object?, Object?>,
            );
            batch.update('words', values, where: 'id = ?', whereArgs: [id]);
          }
          await batch.commit(noResult: true);
        });
        onProgress?.call(0.20 + 0.80 * (end / updates.length));
      }
    } else {
      onProgress?.call(1.0);
    }

    return EnrichResult(
      sourceTotal: sourceWords.length,
      matchedWords: plan['matchedWords'] as int,
      updatedWords: updates.length,
      enrichedPhonetics: plan['enrichedPhonetics'] as int,
      enrichedDefinitions: plan['enrichedDefinitions'] as int,
      enrichedExamples: plan['enrichedExamples'] as int,
      enrichedMnemonics: plan['enrichedMnemonics'] as int,
      enrichedForms: plan['enrichedForms'] as int,
      enrichedAudio: plan['enrichedAudio'] as int,
      enrichedTags: plan['enrichedTags'] as int,
      protectedCustomMnemonics: plan['protectedCustomMnemonics'] as int,
    );
  }
}

Map<String, Object?> _computeEnrichPlan({
  required List<Map<String, Object?>> localRows,
  required List<Map<String, Object?>> sourceRows,
  required List<int> fieldIndices,
  required bool overwrite,
  required Map<String, String> mediaPaths,
}) {
  final fields = {for (final idx in fieldIndices) ImportField.values[idx]};
  final sourceByKey = <String, Map<String, Object?>>{};
  for (final src in sourceRows) {
    final key = EnrichService.normalizeKey((src['spelling'] as String?) ?? '');
    if (key.isEmpty) continue;
    // Keep the richest entry if duplicates exist in the source dictionary.
    sourceByKey.putIfAbsent(key, () => src);
  }

  final hasApkgAudio = mediaPaths.isNotEmpty;
  final wantPhonetic = fields.contains(ImportField.phonetic);
  final wantDefinition = fields.contains(ImportField.definition);
  final wantExample = fields.contains(ImportField.example);
  final wantMnemonic = fields.contains(ImportField.mnemonic);
  final wantForms = fields.contains(ImportField.forms);
  final wantTags = fields.contains(ImportField.tags);
  final wantAudio = fields.contains(ImportField.audio) || hasApkgAudio;

  final updates = <Map<String, Object?>>[];
  var matchedWords = 0;
  var enrichedPhonetics = 0;
  var enrichedDefinitions = 0;
  var enrichedExamples = 0;
  var enrichedMnemonics = 0;
  var enrichedForms = 0;
  var enrichedAudio = 0;
  var enrichedTags = 0;
  var protectedCustomMnemonics = 0;

  for (final local in localRows) {
    final key = EnrichService.normalizeKey((local['spelling'] as String?) ?? '');
    final src = sourceByKey[key];
    if (src == null) continue;
    matchedWords += 1;

    final values = <String, Object?>{};

    // 1. Phonetic
    if (wantPhonetic) {
      final srcPhonetic = ((src['phonetic'] as String?) ?? '').trim();
      final localPhonetic = ((local['phonetic'] as String?) ?? '').trim();
      if (srcPhonetic.isNotEmpty && (overwrite || localPhonetic.isEmpty)) {
        if (srcPhonetic != localPhonetic) {
          values['phonetic'] = srcPhonetic;
          enrichedPhonetics += 1;
        }
      }
    }

    // 2. Definitions
    if (wantDefinition) {
      final srcDefs = (src['definitions'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .where(
            (m) =>
                ((m['meaning'] as String?) ?? '').trim().isNotEmpty &&
                ((m['meaning'] as String?) ?? '').trim() != '（暂无释义）',
          )
          .toList(growable: false);
      if (srcDefs.isNotEmpty) {
        final localEmpty = _definitionsAreEmpty(local['definitions'] as String?);
        if (overwrite || localEmpty) {
          final encoded = jsonEncode(srcDefs);
          if (encoded != local['definitions']) {
            values['definitions'] = encoded;
            enrichedDefinitions += 1;
          }
        }
      }
    }

    // 3. Examples
    if (wantExample) {
      final srcExamples = (src['examples'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .where((m) => ((m['en'] as String?) ?? '').trim().isNotEmpty)
          .toList(growable: false);
      if (srcExamples.isNotEmpty) {
        final localEmpty = _jsonListIsEmpty(local['examples'] as String?);
        if (overwrite || localEmpty) {
          final encoded = jsonEncode(srcExamples);
          if (encoded != local['examples']) {
            values['examples'] = encoded;
            enrichedExamples += 1;
          }
        }
      }
    }

    // 4. Mnemonic (strictly protects user-authored custom mnemonics in default mode)
    if (wantMnemonic) {
      final srcMnemonic = ((src['mnemonic'] as String?) ?? '').trim();
      final localMnemonic = ((local['mnemonic'] as String?) ?? '').trim();
      final isCustom = ((local['mnemonic_custom'] as num?)?.toInt() ?? 0) == 1;
      if (srcMnemonic.isNotEmpty) {
        if (!overwrite && isCustom) {
          protectedCustomMnemonics += 1;
        } else if (overwrite || localMnemonic.isEmpty) {
          if (srcMnemonic != localMnemonic) {
            values['mnemonic'] = srcMnemonic;
            final srcTag = ((src['mnemonicTag'] as String?) ?? '').trim();
            if (srcTag.isNotEmpty) {
              values['mnemonic_tag'] = srcTag;
            }
            if (overwrite && isCustom) {
              values['mnemonic_custom'] = 0;
            }
            enrichedMnemonics += 1;
          }
        }
      }
    }

    // 5. Forms
    if (wantForms) {
      final srcForms = (src['forms'] as List? ?? const [])
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      if (srcForms.isNotEmpty) {
        final localEmpty = _jsonListIsEmpty(local['forms'] as String?);
        if (overwrite || localEmpty) {
          final encoded = jsonEncode(srcForms);
          if (encoded != local['forms']) {
            values['forms'] = encoded;
            enrichedForms += 1;
          }
        }
      }
    }

    // 6. Tags
    if (wantTags) {
      final srcTags = (src['tags'] as List? ?? const [])
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      if (srcTags.isNotEmpty) {
        final localEmpty = _jsonListIsEmpty(local['tags'] as String?);
        if (overwrite || localEmpty) {
          final encoded = jsonEncode(srcTags);
          if (encoded != local['tags']) {
            values['tags'] = encoded;
            enrichedTags += 1;
          }
        }
      }
    }

    // 7. Audio path (including dual UK/US paths and resolved .apkg media paths)
    if (wantAudio) {
      var srcAudio = ((src['audioPath'] as String?) ?? '').trim();
      if (srcAudio.isNotEmpty && mediaPaths.containsKey(srcAudio)) {
        srcAudio = mediaPaths[srcAudio]!;
      }
      final srcUk = ((src['audioUkPath'] as String?) ?? '').trim();
      final srcUs = ((src['audioUsPath'] as String?) ?? '').trim();
      final localAudio = ((local['audio_path'] as String?) ?? '').trim();
      final localUk = ((local['audio_uk_path'] as String?) ?? '').trim();
      final localUs = ((local['audio_us_path'] as String?) ?? '').trim();
      var audioUpdated = false;
      if (srcAudio.isNotEmpty && (overwrite || localAudio.isEmpty)) {
        if (srcAudio != localAudio) {
          values['audio_path'] = srcAudio;
          audioUpdated = true;
        }
      }
      if (srcUk.isNotEmpty && (overwrite || localUk.isEmpty)) {
        if (srcUk != localUk) {
          values['audio_uk_path'] = srcUk;
          audioUpdated = true;
        }
      }
      if (srcUs.isNotEmpty && (overwrite || localUs.isEmpty)) {
        if (srcUs != localUs) {
          values['audio_us_path'] = srcUs;
          audioUpdated = true;
        }
      }
      if (audioUpdated) {
        enrichedAudio += 1;
      }
    }

    if (values.isNotEmpty) {
      updates.add({'id': (local['id'] as num).toInt(), 'values': values});
    }
  }

  return {
    'updates': updates,
    'matchedWords': matchedWords,
    'enrichedPhonetics': enrichedPhonetics,
    'enrichedDefinitions': enrichedDefinitions,
    'enrichedExamples': enrichedExamples,
    'enrichedMnemonics': enrichedMnemonics,
    'enrichedForms': enrichedForms,
    'enrichedAudio': enrichedAudio,
    'enrichedTags': enrichedTags,
    'protectedCustomMnemonics': protectedCustomMnemonics,
  };
}

bool _jsonListIsEmpty(String? raw) {
  if (raw == null || raw.trim().isEmpty) return true;
  try {
    final decoded = jsonDecode(raw);
    return decoded is! List || decoded.isEmpty;
  } catch (_) {
    return true;
  }
}

bool _definitionsAreEmpty(String? raw) {
  if (raw == null || raw.trim().isEmpty) return true;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List || decoded.isEmpty) return true;
    return decoded.every((item) {
      if (item is! Map) return true;
      final meaning = ((item['meaning'] as String?) ?? '').trim();
      return meaning.isEmpty || meaning == '（暂无释义）';
    });
  } catch (_) {
    return true;
  }
}
