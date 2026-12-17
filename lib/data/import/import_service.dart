import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../models/word.dart';
import 'apkg_rich_parser.dart';
import 'import_models.dart';

class ImportService {
  const ImportService();

  Future<ImportPreview> buildPreview({
    required String fileName,
    Uint8List? bytes,
    String? sourcePath,
    String? tempRootDirOverride,
  }) async {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.apkg')) {
      return _buildApkgPreview(
        fileName: fileName,
        bytes: bytes,
        sourcePath: sourcePath,
        tempRootDirOverride: tempRootDirOverride,
      );
    }
    final Uint8List content;
    if (bytes != null) {
      content = bytes;
    } else if (sourcePath != null) {
      content = await File(sourcePath).readAsBytes();
    } else {
      throw const ImportException('无法读取文件内容。');
    }
    final format = _formatFor(fileName);
    final data = await Isolate.run(
      () => _textPreviewData(content, fileName, format),
    );
    final headers = (data['headers'] as List).cast<String>();
    final sampleRows = (data['sampleRows'] as List)
        .map((row) => (row as List).cast<String>())
        .toList(growable: false);
    final suggested = <int, ImportField>{
      for (final entry in (data['suggested'] as Map).entries)
        (entry.key as int): ImportField.values[entry.value as int],
    };
    return ImportPreview(
      format: format,
      fileName: fileName,
      headers: headers,
      sampleRows: sampleRows,
      totalRows: data['totalRows'] as int,
      columnCount: data['columnCount'] as int,
      suggestedMapping: suggested,
      deckName: _defaultDeckNameFromFileName(fileName),
    );
  }

  Future<List<Word>> parseWords({
    Uint8List? bytes,
    required String fileName,
    required ImportPreview preview,
    required Map<int, ImportField> mapping,
    ImportOptions options = const ImportOptions(),
    void Function(double progress, String stage)? onProgress,
    String? mediaRootDirOverride,
  }) async {
    if (preview.format == ImportFormat.apkg) {
      final path = preview.tempDatabasePath;
      if (path == null) {
        throw const ImportException('Anki 临时数据库不存在，请重新选择文件。');
      }
      final mappingIndices = <int, int>{
        for (final entry in mapping.entries) entry.key: entry.value.index,
      };
      onProgress?.call(0.08, '正在解析 Anki 词条与分类单元…');
      final parsed = await Isolate.run(
        () => _parseApkgWordsSync(
          databasePath: path,
          mappingIndices: mappingIndices,
          maxExamplesPerWord: options.maxExamplesPerWord,
          extractEtymologyMnemonic: options.extractEtymologyMnemonic,
        ),
      );
      final rawWords = (parsed['words'] as List)
          .cast<Map<String, Object?>>();
      final requestedAudio = (parsed['requestedAudio'] as List).cast<String>();

      var resolvedAudioMap = <String, String>{...preview.mediaPaths};
      if (options.extractDualAudio &&
          requestedAudio.isNotEmpty &&
          preview.sourcePath != null &&
          File(preview.sourcePath!).existsSync()) {
        onProgress?.call(
          0.35,
          '正在流式提取英/美真人音频（共 ${requestedAudio.length} 份）…',
        );
        final mediaDirPath = await _resolveMediaOutputDir(
          fileName: fileName,
          sourcePath: preview.sourcePath!,
          overrideRoot: mediaRootDirOverride,
        );
        final extracted = await _extractAudioInIsolate(
          apkgPath: preview.sourcePath!,
          requestedFilenames: requestedAudio,
          outputDirPath: mediaDirPath,
          onProgress: (done, total) {
            if (total > 0) {
              final ratio = 0.35 + 0.50 * (done / total);
              onProgress?.call(
                ratio,
                '正在提取真人音频（$done / $total）…',
              );
            }
          },
        );
        resolvedAudioMap.addAll(extracted);
      }

      onProgress?.call(0.88, '正在整理词条数据…');
      return _materializeParsedWords(rawWords, resolvedAudioMap);
    }

    if (bytes == null) {
      throw const ImportException('无法读取导入文件。');
    }
    onProgress?.call(0.2, '正在解析文本词库…');
    final data = await Isolate.run(
      () => _textPreviewData(bytes, fileName, preview.format),
    );
    final rows = (data['rows'] as List)
        .map((row) => (row as List).cast<String>())
        .toList(growable: false);
    return _rowsToWords(
      rows,
      mapping,
      maxExamplesPerWord: options.maxExamplesPerWord,
    );
  }

  Future<String> _resolveMediaOutputDir({
    required String fileName,
    required String sourcePath,
    String? overrideRoot,
  }) async {
    final baseRoot = overrideRoot ?? (await getApplicationSupportDirectory()).path;
    final stat = File(sourcePath).statSync();
    final fingerprint = '${fileName}_${stat.size}'.hashCode.toUnsigned(32);
    return p.join(baseRoot, 'momo_media', 'anki_$fingerprint');
  }

  Future<Map<String, String>> _extractAudioInIsolate({
    required String apkgPath,
    required List<String> requestedFilenames,
    required String outputDirPath,
    void Function(int done, int total)? onProgress,
  }) async {
    final receivePort = ReceivePort();
    final completer = Completer<Map<String, String>>();
    late final StreamSubscription<dynamic> sub;
    sub = receivePort.listen((message) {
      if (message is Map) {
        final type = message['type'];
        if (type == 'progress') {
          onProgress?.call(
            (message['done'] as num).toInt(),
            (message['total'] as num).toInt(),
          );
        } else if (type == 'done') {
          final map = Map<String, String>.from(message['result'] as Map);
          if (!completer.isCompleted) completer.complete(map);
          unawaited(sub.cancel());
          receivePort.close();
        } else if (type == 'error') {
          if (!completer.isCompleted) {
            completer.complete(const <String, String>{});
          }
          unawaited(sub.cancel());
          receivePort.close();
        }
      }
    });

    await Isolate.spawn(_audioExtractIsolateEntry, {
      'sendPort': receivePort.sendPort,
      'apkgPath': apkgPath,
      'requestedFilenames': requestedFilenames,
      'outputDirPath': outputDirPath,
    });
    return completer.future;
  }

  Future<void> cleanup(ImportPreview preview) async {
    final path = preview.tempDatabasePath;
    if (path == null) return;
    try {
      final file = File(path);
      final directory = file.parent;
      if (await file.exists()) await file.delete();
      if (await directory.exists()) await directory.delete(recursive: true);
    } catch (_) {}
  }

  ImportFormat _formatFor(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.tsv') || lower.endsWith('.tab')) {
      return ImportFormat.tsv;
    }
    if (lower.endsWith('.json')) return ImportFormat.json;
    return ImportFormat.csv;
  }

  Future<ImportPreview> _buildApkgPreview({
    required String fileName,
    Uint8List? bytes,
    String? sourcePath,
    String? tempRootDirOverride,
  }) async {
    final tempRoot = tempRootDirOverride != null
        ? Directory(tempRootDirOverride)
        : await getTemporaryDirectory();
    final workDir = await tempRoot.createTemp('momo_apkg_');
    final databasePath = p.join(workDir.path, 'collection.sqlite');
    var apkgPath = sourcePath;

    try {
      if (apkgPath == null) {
        if (bytes == null) {
          throw const ImportException('无法读取 APKG 文件。');
        }
        final tempApkg = File(p.join(workDir.path, 'import.apkg'));
        await tempApkg.writeAsBytes(bytes, flush: true);
        apkgPath = tempApkg.path;
      }

      final pathToExtract = apkgPath;
      final extractMeta = await Isolate.run(
        () => _extractAnkiDatabaseToFile(pathToExtract, databasePath),
      );
      final previewData = await Isolate.run(
        () => _readAnkiPreviewSync(databasePath),
      );
      final rows = (previewData['rows'] as List)
          .map((row) => (row as List).cast<String>())
          .toList(growable: false);
      final fieldNames = (previewData['fieldNames'] as List).cast<String>();
      final totalRows = previewData['totalRows'] as int;
      final isRichApkg = previewData['isRichApkg'] as bool;
      final rootDeckName = (previewData['rootDeckName'] as String?) ?? '';
      final categoryCount = previewData['categoryCount'] as int;
      final unitCount = previewData['unitCount'] as int;
      final hasEmbeddedAudio =
          (previewData['hasEmbeddedAudio'] as bool) ||
          (extractMeta['hasMediaManifest'] == true);

      if (rows.isEmpty || totalRows == 0) {
        throw const ImportException('Anki 数据库中没有可导入的笔记。');
      }

      final columnCount = math.max(
        fieldNames.length,
        rows.map((row) => row.length).reduce(math.max),
      );
      final headers = List<String>.generate(
        columnCount,
        (index) =>
            index < fieldNames.length && fieldNames[index].trim().isNotEmpty
            ? fieldNames[index]
            : '字段${index + 1}',
      );
      final sampleRows = rows
          .take(3)
          .map(
            (row) => List<String>.generate(
              columnCount,
              (index) => index < row.length ? row[index] : '',
            ),
          )
          .toList(growable: false);

      return ImportPreview(
        format: ImportFormat.apkg,
        fileName: fileName,
        headers: headers,
        sampleRows: sampleRows,
        totalRows: totalRows,
        columnCount: columnCount,
        suggestedMapping: _suggestMapping(headers, columnCount),
        tempDatabasePath: databasePath,
        sourcePath: pathToExtract,
        deckName: rootDeckName.isNotEmpty
            ? rootDeckName
            : _defaultDeckNameFromFileName(fileName),
        isRichApkg: isRichApkg,
        categoryCount: categoryCount,
        unitCount: unitCount,
        hasEmbeddedAudio: hasEmbeddedAudio,
      );
    } catch (error) {
      try {
        await workDir.delete(recursive: true);
      } catch (_) {}
      if (error is ImportException) rethrow;
      throw ImportException('APKG 解压/读取失败：$error');
    }
  }

  List<Word> _materializeParsedWords(
    List<Map<String, Object?>> rawWords,
    Map<String, String> audioMap,
  ) {
    final result = <Word>[];
    for (final item in rawWords) {
      final ukRef = item['ukAudioRef'] as String?;
      final usRef = item['usAudioRef'] as String?;
      final fbRef = item['fallbackAudioRef'] as String?;
      final directAudio = item['audioPath'] as String?;

      final ukPath = ukRef != null ? audioMap[ukRef] : null;
      final usPath = usRef != null ? audioMap[usRef] : null;
      final fbPath = fbRef != null ? audioMap[fbRef] : null;
      final primaryAudio =
          usPath ??
          ukPath ??
          fbPath ??
          ((directAudio != null && directAudio.isNotEmpty)
              ? directAudio
              : null);

      final defs = (item['definitions'] as List)
          .cast<Map<String, Object?>>()
          .map(
            (d) => WordDefinition(
              partOfSpeech: d['partOfSpeech'] as String? ?? '',
              meaning: d['meaning'] as String? ?? '',
            ),
          )
          .toList(growable: false);
      final examples = (item['examples'] as List)
          .cast<Map<String, Object?>>()
          .map(
            (e) => WordExample(
              en: e['en'] as String? ?? '',
              zh: e['zh'] as String? ?? '',
              source: e['source'] as String?,
            ),
          )
          .toList(growable: false);

      result.add(
        Word(
          id: 0,
          spelling: item['spelling'] as String? ?? '',
          phonetic: item['phonetic'] as String? ?? '',
          definitions: defs,
          examples: examples,
          mnemonic: item['mnemonic'] as String? ?? '',
          mnemonicTag: item['mnemonicTag'] as String? ?? '',
          mnemonicCustom: false,
          forms: (item['forms'] as List).cast<String>(),
          tags: (item['tags'] as List).cast<String>(),
          audioPath: primaryAudio,
          audioUkPath: ukPath,
          audioUsPath: usPath ?? fbPath,
          category: item['category'] as String? ?? '',
          unit: item['unit'] as String? ?? '',
          unitOrder: (item['unitOrder'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return result;
  }

  List<Word> _rowsToWords(
    List<List<String>> rows,
    Map<int, ImportField> mapping, {
    int maxExamplesPerWord = 5,
  }) {
    int? indexOf(ImportField field) {
      for (final entry in mapping.entries) {
        if (entry.value == field) return entry.key;
      }
      return null;
    }

    final wordIndex = indexOf(ImportField.word);
    if (wordIndex == null) {
      throw const ImportException('请先把某一列映射为「单词」。');
    }
    final phoneticIndex = indexOf(ImportField.phonetic);
    final definitionIndex = indexOf(ImportField.definition);
    final exampleIndex = indexOf(ImportField.example);
    final mnemonicIndex = indexOf(ImportField.mnemonic);
    final formsIndex = indexOf(ImportField.forms);
    final audioIndex = indexOf(ImportField.audio);
    final tagsIndex = indexOf(ImportField.tags);

    String valueAt(List<String> row, int? index) {
      if (index == null || index < 0 || index >= row.length) return '';
      return cleanImportText(row[index]);
    }

    final words = <Word>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final spelling = valueAt(row, wordIndex);
      if (spelling.isEmpty) continue;

      final rawDefinitions = valueAt(row, definitionIndex);
      final definitions = _parseDefinitionsPlain(rawDefinitions);
      if (definitions.isEmpty) {
        definitions.add(
          const WordDefinition(partOfSpeech: '', meaning: '（暂无释义）'),
        );
      }

      var examples = _parseExamplesPlain(valueAt(row, exampleIndex));
      if (maxExamplesPerWord > 0 && examples.length > maxExamplesPerWord) {
        examples = examples.sublist(0, maxExamplesPerWord);
      }

      final audio = valueAt(row, audioIndex);
      words.add(
        Word(
          id: 0,
          spelling: spelling,
          phonetic: valueAt(row, phoneticIndex),
          definitions: definitions,
          examples: examples,
          mnemonic: valueAt(row, mnemonicIndex),
          forms: _splitListPlain(valueAt(row, formsIndex))
              .where(
                (form) =>
                    !form.startsWith('词形变化') && !form.startsWith('派生词与词族'),
              )
              .toList(growable: false),
          tags: _splitListPlain(valueAt(row, tagsIndex)),
          audioPath: audio.isEmpty ? null : audio,
          unitOrder: i + 1,
        ),
      );
    }
    return words;
  }
}

void _audioExtractIsolateEntry(Map<String, Object?> args) async {
  final sendPort = args['sendPort'] as SendPort;
  try {
    final apkgPath = args['apkgPath'] as String;
    final requested = (args['requestedFilenames'] as List).cast<String>().toSet();
    final outputDirPath = args['outputDirPath'] as String;
    final result = await ApkgRichParser.extractRequestedAudioStreaming(
      apkgPath: apkgPath,
      requestedFilenames: requested,
      outputDirPath: outputDirPath,
      onProgress: (done, total) {
        sendPort.send({'type': 'progress', 'done': done, 'total': total});
      },
    );
    sendPort.send({'type': 'done', 'result': result});
  } catch (error) {
    sendPort.send({'type': 'error', 'message': error.toString()});
  }
}

String _defaultDeckNameFromFileName(String fileName) {
  final base = p.basenameWithoutExtension(fileName).trim();
  return base.isEmpty ? '导入词书' : base;
}

class _AnkiSchemaMeta {
  const _AnkiSchemaMeta({
    required this.fieldNames,
    required this.modelIds,
    required this.deckNamesById,
    required this.rootDeckName,
  });

  final List<String> fieldNames;
  final List<int> modelIds;
  final Map<int, String> deckNamesById;
  final String rootDeckName;
}

_AnkiSchemaMeta _inspectAnkiSchema(sqlite.Database db) {
  var fieldNames = <String>[];
  var modelIds = <int>[];
  final deckNamesById = <int, String>{};
  var rootDeckName = '';

  try {
    final colRows = db.select('SELECT models, decks FROM col LIMIT 1');
    if (colRows.isNotEmpty) {
      final models = jsonDecode(colRows.first['models']?.toString() ?? '{}');
      final counts = db.select(
        'SELECT mid, COUNT(*) AS c FROM notes '
        'GROUP BY mid ORDER BY c DESC LIMIT 1',
      );
      if (models is Map && counts.isNotEmpty) {
        final mainMid = (counts.first['mid'] as num).toInt();
        final model = models[mainMid.toString()];
        if (model is Map) {
          final fields = model['flds'];
          if (fields is List) {
            fieldNames = fields
                .whereType<Map>()
                .map((field) => (field['name'] ?? '').toString())
                .where((name) => name.isNotEmpty)
                .toList(growable: false);
          }
        }
        if (fieldNames.isNotEmpty) {
          final fieldCount = fieldNames.length;
          modelIds = models.entries
              .where((entry) {
                final model = entry.value;
                if (model is! Map) return false;
                final fields = model['flds'];
                return fields is List && fields.length == fieldCount;
              })
              .map((entry) => int.tryParse(entry.key.toString()))
              .whereType<int>()
              .toList(growable: false);
        }
      }

      final decksJson = jsonDecode(colRows.first['decks']?.toString() ?? '{}');
      if (decksJson is Map) {
        for (final entry in decksJson.entries) {
          final did = int.tryParse(entry.key.toString());
          if (did == null) continue;
          final val = entry.value;
          if (val is Map) {
            final name = (val['name'] ?? '').toString().trim();
            if (name.isNotEmpty) deckNamesById[did] = name;
          }
        }
      }
    }
  } catch (_) {}

  // Determine the common root deck name (ignoring "Default")
  final rootCounts = <String, int>{};
  for (final name in deckNamesById.values) {
    if (name == 'Default') continue;
    final root = name.split('::').first.trim();
    if (root.isNotEmpty) {
      rootCounts[root] = (rootCounts[root] ?? 0) + 1;
    }
  }
  if (rootCounts.isNotEmpty) {
    final sorted = rootCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    rootDeckName = sorted.first.key;
  }

  return _AnkiSchemaMeta(
    fieldNames: fieldNames,
    modelIds: modelIds,
    deckNamesById: deckNamesById,
    rootDeckName: rootDeckName,
  );
}

Map<String, Object?> _readAnkiPreviewSync(String path) {
  final sqlite.Database db;
  try {
    db = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
  } catch (error) {
    throw ImportException('无法打开 Anki 数据库：$error');
  }

  try {
    final meta = _inspectAnkiSchema(db);
    final whereClause = meta.modelIds.isEmpty
        ? ''
        : 'WHERE n.mid IN (${List.filled(meta.modelIds.length, '?').join(',')})';
    final countRows = db.select(
      'SELECT COUNT(*) AS c FROM notes n $whereClause',
      meta.modelIds,
    );
    final totalRows = (countRows.first['c'] as num?)?.toInt() ?? 0;

    // Count distinct categories & units used by these notes
    final categories = <String>{};
    final units = <String>{};
    try {
      final deckRows = db.select(
        'SELECT DISTINCT c.did FROM cards c '
        'JOIN notes n ON n.id = c.nid $whereClause',
        meta.modelIds,
      );
      for (final row in deckRows) {
        final did = (row['did'] as num?)?.toInt();
        if (did == null) continue;
        final full = meta.deckNamesById[did] ?? '';
        final parsed = ApkgRichParser.parseDeckHierarchy(
          fullDeckName: full,
          rootDeckPrefix: meta.rootDeckName,
          metaText: '',
          fallbackOrder: 0,
        );
        if (parsed.category.isNotEmpty) categories.add(parsed.category);
        if (parsed.unit.isNotEmpty) {
          units.add('${parsed.category}::${parsed.unit}');
        }
      }
    } catch (_) {}

    final previewRows = <List<String>>[];
    var isRichApkg = false;
    var hasEmbeddedAudio = false;

    final statement = db.prepare(
      'SELECT n.flds FROM notes n $whereClause ORDER BY n.id ASC LIMIT 12',
    );
    try {
      final cursor = statement.selectCursor(meta.modelIds);
      while (cursor.moveNext()) {
        final raw = cursor.current['flds'] as String? ?? '';
        final fields = raw.split('\x1f');
        if (meta.fieldNames.isNotEmpty &&
            fields.length != meta.fieldNames.length) {
          continue;
        }
        if (meta.fieldNames.isEmpty && fields.length < 2) continue;

        final rich = ApkgRichParser.isRichHtmlNote(fields);
        if (rich) isRichApkg = true;
        if (!hasEmbeddedAudio &&
            (raw.contains('<audio') || raw.contains('[sound:'))) {
          hasEmbeddedAudio = true;
        }

        final displayRow = <String>[];
        for (var i = 0; i < fields.length; i++) {
          final header = i < meta.fieldNames.length
              ? meta.fieldNames[i].toLowerCase()
              : '';
          displayRow.add(
            _formatPreviewCell(fields[i], header: header, isRich: rich),
          );
        }
        previewRows.add(displayRow);
        if (previewRows.length >= 3) break;
      }
    } finally {
      statement.dispose();
    }

    var fieldNames = meta.fieldNames;
    if (fieldNames.isEmpty) {
      final columnCount = previewRows.isEmpty
          ? 0
          : previewRows.map((row) => row.length).reduce(math.max);
      fieldNames = List<String>.generate(
        columnCount,
        (index) => '字段${index + 1}',
      );
    }

    return {
      'rows': previewRows,
      'fieldNames': fieldNames,
      'totalRows': totalRows,
      'isRichApkg': isRichApkg,
      'rootDeckName': meta.rootDeckName,
      'categoryCount': categories.length,
      'unitCount': units.length,
      'hasEmbeddedAudio': hasEmbeddedAudio,
    };
  } catch (error) {
    throw ImportException('Anki notes 表读取失败：$error');
  } finally {
    db.dispose();
  }
}

String _formatPreviewCell(
  String raw, {
  required String header,
  required bool isRich,
}) {
  if (raw.trim().isEmpty) return '';
  if (isRich) {
    if (header.contains('definition') || header.contains('meaning')) {
      final parsed = ApkgRichParser.parseDefinition(
        raw,
        extractEtymology: false,
      );
      if (parsed.definitions.isNotEmpty) {
        final first = parsed.definitions.first;
        final text = first.partOfSpeech.isEmpty
            ? first.meaning
            : '${first.partOfSpeech} ${first.meaning}';
        return parsed.frequencyTag.isEmpty
            ? text
            : '${parsed.frequencyTag} · $text';
      }
    } else if (header.contains('example')) {
      final examples = ApkgRichParser.parseExamples(raw, maxCount: 1);
      if (examples.isNotEmpty) return examples.first.en;
    } else if (header.contains('form')) {
      final forms = ApkgRichParser.parseWordForms(raw);
      if (forms.isNotEmpty) return forms.take(2).join(' · ');
    } else if (header.contains('level') || header.contains('tag')) {
      final tags = ApkgRichParser.parseLevelTags(raw);
      if (tags.isNotEmpty) return tags.join(' / ');
    } else if (header.contains('audio')) {
      final refs = ApkgRichParser.parseAudioRefs(raw);
      if (refs.ukFilename != null && refs.usFilename != null) {
        return '英音 + 美音真人录音';
      }
      if (refs.ukFilename != null) return '英音真人录音';
      if (refs.usFilename != null) return '美音真人录音';
      if (refs.fallbackFilename != null) return refs.fallbackFilename!;
    } else if (header.contains('phonetic')) {
      return ApkgRichParser.parsePhonetic(raw);
    }
  }
  final bounded = raw.length > 2000 ? raw.substring(0, 2000) : raw;
  return cleanImportText(bounded);
}

Map<String, Object?> _parseApkgWordsSync({
  required String databasePath,
  required Map<int, int> mappingIndices,
  required int maxExamplesPerWord,
  required bool extractEtymologyMnemonic,
}) {
  final mapping = <int, ImportField>{
    for (final entry in mappingIndices.entries)
      entry.key: ImportField.values[entry.value],
  };

  int? indexOf(ImportField field) {
    for (final entry in mapping.entries) {
      if (entry.value == field) return entry.key;
    }
    return null;
  }

  final wordIndex = indexOf(ImportField.word);
  if (wordIndex == null) {
    throw const ImportException('请先把某一列映射为「单词」。');
  }
  final phoneticIndex = indexOf(ImportField.phonetic);
  final definitionIndex = indexOf(ImportField.definition);
  final exampleIndex = indexOf(ImportField.example);
  final mnemonicIndex = indexOf(ImportField.mnemonic);
  final formsIndex = indexOf(ImportField.forms);
  final audioIndex = indexOf(ImportField.audio);
  final tagsIndex = indexOf(ImportField.tags);

  final sqlite.Database db;
  try {
    db = sqlite.sqlite3.open(databasePath, mode: sqlite.OpenMode.readOnly);
  } catch (error) {
    throw ImportException('无法打开 Anki 数据库：$error');
  }

  try {
    final meta = _inspectAnkiSchema(db);
    final metaColIndex = meta.fieldNames.indexWhere(
      (name) => name.toLowerCase() == 'meta',
    );
    final whereClause = meta.modelIds.isEmpty
        ? ''
        : 'WHERE n.mid IN (${List.filled(meta.modelIds.length, '?').join(',')})';

    final sql = '''
      SELECT n.flds, n.tags,
             (SELECT c.did FROM cards c WHERE c.nid = n.id ORDER BY c.ord ASC LIMIT 1) AS did
      FROM notes n
      $whereClause
      ORDER BY n.id ASC
    ''';

    final statement = db.prepare(sql);
    final words = <Map<String, Object?>>[];
    final requestedAudio = <String>{};
    var rowSeq = 0;

    try {
      final cursor = statement.selectCursor(meta.modelIds);
      while (cursor.moveNext()) {
        final rawFlds = cursor.current['flds'] as String? ?? '';
        final fields = rawFlds.split('\x1f');
        if (meta.fieldNames.isNotEmpty &&
            fields.length != meta.fieldNames.length) {
          continue;
        }
        if (meta.fieldNames.isEmpty && fields.length < 2) continue;

        String rawAt(int? idx) =>
            (idx == null || idx < 0 || idx >= fields.length) ? '' : fields[idx];

        final spelling = cleanImportText(rawAt(wordIndex));
        if (spelling.isEmpty) continue;
        rowSeq += 1;

        final isRich = ApkgRichParser.isRichHtmlNote(fields);

        // Phonetic
        final rawPhonetic = rawAt(phoneticIndex);
        final phonetic = isRich
            ? ApkgRichParser.parsePhonetic(rawPhonetic)
            : cleanImportText(rawPhonetic);

        // Definitions + Etymology Mnemonic + Frequency Tag
        final rawDef = rawAt(definitionIndex);
        List<WordDefinition> definitions;
        var etymologyMnemonic = '';
        var frequencyTag = '';
        if (isRich) {
          final parsedDef = ApkgRichParser.parseDefinition(
            rawDef,
            extractEtymology: extractEtymologyMnemonic,
          );
          definitions = parsedDef.definitions;
          etymologyMnemonic = parsedDef.etymologyMnemonic;
          frequencyTag = parsedDef.frequencyTag;
        } else {
          definitions = const [];
        }
        if (definitions.isEmpty && rawDef.isNotEmpty) {
          final bounded = rawDef.length > 40000
              ? rawDef.substring(0, 40000)
              : rawDef;
          definitions = _parseDefinitionsPlain(cleanImportText(bounded));
        }
        if (definitions.isEmpty) {
          definitions = const [
            WordDefinition(partOfSpeech: '', meaning: '（暂无释义）'),
          ];
        }

        // Examples (capped cleanly at maxExamplesPerWord)
        final rawExamples = rawAt(exampleIndex);
        var examples = isRich
            ? ApkgRichParser.parseExamples(
                rawExamples,
                maxCount: maxExamplesPerWord > 0 ? maxExamplesPerWord : 5,
              )
            : const <WordExample>[];
        if (examples.isEmpty && rawExamples.isNotEmpty && !isRich) {
          final bounded = rawExamples.length > 40000
              ? rawExamples.substring(0, 40000)
              : rawExamples;
          examples = _parseExamplesPlain(cleanImportText(bounded));
          if (maxExamplesPerWord > 0 && examples.length > maxExamplesPerWord) {
            examples = examples.sublist(0, maxExamplesPerWord);
          }
        }

        // Mnemonic: mapped column takes priority; fall back to etymology
        var mnemonic = cleanImportText(rawAt(mnemonicIndex));
        var mnemonicTag = '';
        if (mnemonic.isEmpty &&
            extractEtymologyMnemonic &&
            etymologyMnemonic.isNotEmpty) {
          mnemonic = etymologyMnemonic;
          mnemonicTag = '词根词源';
        }

        // Word forms
        final rawForms = rawAt(formsIndex);
        var forms = isRich
            ? ApkgRichParser.parseWordForms(rawForms)
            : const <String>[];
        if (forms.isEmpty && rawForms.isNotEmpty) {
          forms = _splitListPlain(cleanImportText(rawForms))
              .where(
                (form) =>
                    !form.startsWith('词形变化') && !form.startsWith('派生词与词族'),
              )
              .toList(growable: false);
        }

        // Deck hierarchy (Category + Unit + Order)
        final did = (cursor.current['did'] as num?)?.toInt();
        final fullDeckName = did == null ? '' : (meta.deckNamesById[did] ?? '');
        final metaText = metaColIndex >= 0
            ? cleanImportText(rawAt(metaColIndex))
            : '';
        final hierarchy = ApkgRichParser.parseDeckHierarchy(
          fullDeckName: fullDeckName,
          rootDeckPrefix: meta.rootDeckName,
          metaText: metaText,
          fallbackOrder: rowSeq,
        );

        // Tags (Level + exam frequency + note tags)
        final rawTags = rawAt(tagsIndex);
        final tagSet = <String>{};
        if (isRich && rawTags.contains('<li')) {
          tagSet.addAll(ApkgRichParser.parseLevelTags(rawTags));
        } else {
          tagSet.addAll(_splitListPlain(cleanImportText(rawTags)));
        }
        if (frequencyTag.isNotEmpty) {
          tagSet.add(frequencyTag);
        }
        final noteTags = (cursor.current['tags'] as String? ?? '').trim();
        if (noteTags.isNotEmpty) {
          for (final t in noteTags.split(RegExp(r'\s+'))) {
            if (t.isNotEmpty) tagSet.add(t);
          }
        }

        // Audio refs (1 UK + 1 US per word)
        final rawAudioSource = audioIndex != null ? rawAt(audioIndex) : rawFlds;
        var audioRefs = ApkgRichParser.parseAudioRefs(rawAudioSource);
        if (audioRefs.isEmpty && audioIndex != null) {
          audioRefs = ApkgRichParser.parseAudioRefs(rawFlds);
        }
        if (audioRefs.ukFilename != null) {
          requestedAudio.add(audioRefs.ukFilename!);
        }
        if (audioRefs.usFilename != null) {
          requestedAudio.add(audioRefs.usFilename!);
        }
        if (audioRefs.ukFilename == null &&
            audioRefs.usFilename == null &&
            audioRefs.fallbackFilename != null) {
          requestedAudio.add(audioRefs.fallbackFilename!);
        }

        final directAudio = (!isRich && audioIndex != null)
            ? cleanImportText(rawAt(audioIndex))
            : '';

        words.add({
          'spelling': spelling,
          'phonetic': phonetic,
          'definitions': definitions.map((d) => d.toJson()).toList(),
          'examples': examples.map((e) => e.toJson()).toList(),
          'mnemonic': mnemonic,
          'mnemonicTag': mnemonicTag,
          'forms': forms,
          'tags': tagSet.toList(growable: false),
          'audioPath': directAudio,
          'ukAudioRef': audioRefs.ukFilename,
          'usAudioRef': audioRefs.usFilename,
          'fallbackAudioRef': audioRefs.fallbackFilename,
          'category': hierarchy.category,
          'unit': hierarchy.unit,
          'unitOrder': hierarchy.unitOrder,
        });
      }
    } finally {
      statement.dispose();
    }

    return {
      'words': words,
      'requestedAudio': requestedAudio.toList(growable: false),
    };
  } catch (error) {
    if (error is ImportException) rethrow;
    throw ImportException('Anki 词条解析失败：$error');
  } finally {
    db.dispose();
  }
}

Future<Map<String, Object?>> _extractAnkiDatabaseToFile(
  String apkgPath,
  String databasePath,
) async {
  final input = InputFileStream(apkgPath);
  try {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } catch (_) {
      throw const ImportException('APKG 文件损坏，无法解压。');
    }

    final hasMediaManifest = archive.findFile('media') != null;

    ArchiveFile? databaseEntry;
    for (final name in const [
      'collection.anki21b',
      'collection.anki21',
      'collection.anki2',
    ]) {
      databaseEntry = archive.findFile(name);
      if (databaseEntry != null) break;
    }
    databaseEntry ??= archive.files
        .where(
          (file) =>
              file.name.endsWith('collection.anki21b') ||
              file.name.endsWith('collection.anki21') ||
              file.name.endsWith('collection.anki2'),
        )
        .firstOrNull;
    if (databaseEntry == null) {
      throw const ImportException('APKG 中未找到 Anki 数据库文件。');
    }

    final content = databaseEntry.getContent();
    if (content == null) {
      throw const ImportException('无法读取 APKG 数据库内容。');
    }
    final output = OutputFileStream(databasePath);
    try {
      if (databaseEntry.name.endsWith('.anki21b')) {
        final decoded = ZstdDecoder().decodeStream(
          content,
          output,
          throwOnError: true,
        );
        if (!decoded) {
          throw const ImportException('APKG 内嵌数据库解压失败。');
        }
      } else {
        output.writeStream(content);
      }
    } catch (error) {
      if (error is ImportException) rethrow;
      throw ImportException('APKG 数据库解压失败：$error');
    } finally {
      await output.close();
      await content.close();
    }

    return {'hasMediaManifest': hasMediaManifest};
  } finally {
    await input.close();
  }
}

List<WordDefinition> _parseDefinitionsPlain(String raw) {
  if (raw.isEmpty) return [];
  final result = <WordDefinition>[];
  final allLines = raw
      .split(RegExp(r'\n|\|'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList(growable: false);
  final posPattern = RegExp(r'^([a-zA-Z]+\.)\s*(.+)$');
  final posLines = allLines
      .where((line) => posPattern.hasMatch(line))
      .toList(growable: false);
  final lines = posLines.isNotEmpty ? posLines : allLines;
  for (final line in lines) {
    final match = posPattern.firstMatch(line);
    if (match != null) {
      var meaning = match.group(2)?.trim() ?? '';
      meaning = meaning.replaceFirst(RegExp(r'\s*\d+\s*次.*$'), '').trim();
      if (meaning.isEmpty) continue;
      result.add(
        WordDefinition(partOfSpeech: match.group(1) ?? '', meaning: meaning),
      );
    } else {
      result.add(WordDefinition(partOfSpeech: '', meaning: line));
    }
  }
  return result;
}

List<WordExample> _parseExamplesPlain(String raw) {
  if (raw.isEmpty) return [];
  final result = <WordExample>[];
  for (final line in raw.split('\n').map((value) => value.trim())) {
    if (line.isEmpty) continue;
    final parts = line.split('|');
    if (parts.length >= 2) {
      result.add(
        WordExample(
          en: parts.first.trim(),
          zh: parts.sublist(1).join('|').trim(),
        ),
      );
      continue;
    }
    final containsChinese = RegExp(r'[\u4e00-\u9fff]').hasMatch(line);
    if (containsChinese && result.isNotEmpty && result.last.zh.isEmpty) {
      final last = result.removeLast();
      result.add(WordExample(en: last.en, zh: line));
    } else {
      result.add(WordExample(en: line, zh: ''));
    }
  }
  return result;
}

List<String> _splitListPlain(String raw) {
  if (raw.isEmpty) return const [];
  return raw
      .split(RegExp(r'[|;\n]'))
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toList(growable: false);
}

Map<String, Object?> _textPreviewData(
  Uint8List bytes,
  String fileName,
  ImportFormat format,
) {
  final text = utf8
      .decode(bytes, allowMalformed: true)
      .replaceFirst('\uFEFF', '');
  List<String> headers;
  List<List<String>> rows;

  if (format == ImportFormat.json) {
    final decoded = jsonDecode(text);
    final extracted = _jsonRows(decoded);
    headers = extracted.$1;
    rows = extracted.$2;
  } else {
    final delimiter = format == ImportFormat.tsv ? '\t' : ',';
    final csvRows = Csv(
      fieldDelimiter: delimiter,
      autoDetect: format == ImportFormat.csv,
    ).decode(text);
    final stringRows = csvRows
        .map(
          (row) => row
              .map((cell) => cleanImportText(cell?.toString() ?? ''))
              .toList(growable: false),
        )
        .where((row) => row.any((cell) => cell.isNotEmpty))
        .toList(growable: false);
    if (stringRows.isEmpty) {
      throw const ImportException('文件中没有可导入的数据行。');
    }
    final hasHeader = _looksLikeHeader(stringRows.first);
    headers = hasHeader
        ? stringRows.first
        : List<String>.generate(
            stringRows.first.length,
            (index) => '列${index + 1}',
          );
    rows = hasHeader ? stringRows.skip(1).toList(growable: false) : stringRows;
  }

  if (rows.isEmpty) {
    throw const ImportException('文件中没有可导入的数据行。');
  }
  final columnCount = [
    headers.length,
    ...rows.map((row) => row.length),
  ].reduce(math.max);
  final normalizedHeaders = List<String>.generate(
    columnCount,
    (index) => index < headers.length && headers[index].isNotEmpty
        ? headers[index]
        : '列${index + 1}',
  );
  final normalizedRows = rows
      .map(
        (row) => List<String>.generate(
          columnCount,
          (index) => index < row.length ? row[index] : '',
        ),
      )
      .toList(growable: false);
  final suggested = _suggestMapping(normalizedHeaders, columnCount);
  return {
    'headers': normalizedHeaders,
    'rows': normalizedRows,
    'sampleRows': normalizedRows.take(3).toList(growable: false),
    'totalRows': normalizedRows.length,
    'columnCount': columnCount,
    'suggested': suggested.map((key, value) => MapEntry(key, value.index)),
  };
}

(List<String>, List<List<String>>) _jsonRows(dynamic decoded) {
  final rawList = switch (decoded) {
    List list => list,
    Map map when map['words'] is List => (map['words'] as List),
    Map map => [map],
    _ => <dynamic>[],
  };
  if (rawList.isEmpty) {
    throw const ImportException('JSON 中没有可导入的记录。');
  }
  final first = rawList.first;
  if (first is Map) {
    final headers = first.keys.map((key) => key.toString()).toList();
    final rows = rawList
        .whereType<Map>()
        .map(
          (item) => headers
              .map((key) => cleanImportText(_jsonCell(item[key])))
              .toList(growable: false),
        )
        .toList(growable: false);
    return (headers, rows);
  }
  if (first is List) {
    final columnCount = rawList
        .whereType<List>()
        .map((row) => row.length)
        .reduce(math.max);
    final headers = List<String>.generate(
      columnCount,
      (index) => '列${index + 1}',
    );
    final rows = rawList
        .whereType<List>()
        .map(
          (row) => List<String>.generate(
            columnCount,
            (index) => index < row.length
                ? cleanImportText(_jsonCell(row[index]))
                : '',
          ),
        )
        .toList(growable: false);
    return (headers, rows);
  }
  return (
    ['单词'],
    rawList.map((item) => [cleanImportText(item.toString())]).toList(),
  );
}

String _jsonCell(dynamic value) {
  if (value == null) return '';
  if (value is List) {
    if (value.every((item) => item is Map)) {
      return value
          .map((item) {
            final map = Map<String, dynamic>.from(item as Map);
            if (map.containsKey('partOfSpeech') || map.containsKey('meaning')) {
              return '${map['partOfSpeech'] ?? ''} ${map['meaning'] ?? ''}'
                  .trim();
            }
            if (map.containsKey('en') || map.containsKey('zh')) {
              return '${map['en'] ?? ''}|${map['zh'] ?? ''}'.trim();
            }
            return map.values.join(' ');
          })
          .join('\n');
    }
    return value.join('|');
  }
  if (value is Map) return value.values.join(' ');
  return value.toString();
}

bool _looksLikeHeader(List<String> row) {
  const keys = [
    'word',
    'spelling',
    '单词',
    '音标',
    'phonetic',
    'ipa',
    '释义',
    'meaning',
    'definition',
    '例句',
    'example',
    '助记',
    'mnemonic',
    '词形',
    'forms',
    'tags',
    '标签',
  ];
  final text = row.join(' ').toLowerCase();
  return keys.any(text.contains);
}

Map<int, ImportField> _suggestMapping(List<String> headers, int columnCount) {
  final result = <int, ImportField>{};
  final used = <ImportField>{};
  for (var index = 0; index < columnCount; index++) {
    final header = index < headers.length ? headers[index].toLowerCase() : '';
    final generatedHeader =
        header.isEmpty || RegExp(r'^(列|字段)\d+$').hasMatch(header);
    ImportField field;
    if (header.contains('phonetic') ||
        header.contains('ipa') ||
        header.contains('音标')) {
      field = ImportField.phonetic;
    } else if (header.contains('definition') ||
        header.contains('meaning') ||
        header.contains('释义')) {
      field = ImportField.definition;
    } else if (header.contains('example') ||
        header.contains('sentence') ||
        header.contains('例句')) {
      field = ImportField.example;
    } else if (header.contains('mnemonic') ||
        header.contains('助记') ||
        header.contains('note')) {
      field = ImportField.mnemonic;
    } else if (header.contains('form') || header.contains('词形')) {
      field = ImportField.forms;
    } else if (header.contains('audio') ||
        header.contains('sound') ||
        header.contains('音频')) {
      field = ImportField.audio;
    } else if (header.contains('tag') ||
        header.contains('标签') ||
        header.contains('level')) {
      field = ImportField.tags;
    } else if (header.contains('word') ||
        header.contains('spell') ||
        header.contains('单词')) {
      field = ImportField.word;
    } else if (generatedHeader) {
      field = switch (index) {
        0 => ImportField.word,
        1 => ImportField.phonetic,
        2 => ImportField.definition,
        3 => ImportField.example,
        4 => ImportField.mnemonic,
        5 => ImportField.forms,
        _ => ImportField.ignore,
      };
    } else {
      field = ImportField.ignore;
    }
    if (field != ImportField.ignore) {
      if (used.contains(field)) {
        field = ImportField.ignore;
      } else {
        used.add(field);
      }
    }
    result[index] = field;
  }
  return result;
}

String cleanImportText(String raw) {
  var text = raw
      .replaceAll(
        RegExp(r'<script\b[^>]*>[\s\S]*?</script>', caseSensitive: false),
        ' ',
      )
      .replaceAll(
        RegExp(r'<style\b[^>]*>[\s\S]*?</style>', caseSensitive: false),
        ' ',
      )
      .replaceAll(
        RegExp(r'<iframe\b[^>]*>[\s\S]*?</iframe>', caseSensitive: false),
        ' ',
      )
      .replaceAll(
        RegExp(r'<svg\b[^>]*>[\s\S]*?</svg>', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(
          r'</(p|div|h[1-6]|li|tr|section|blockquote)\s*>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]+>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\[sound:[^\]]+\]'), ' ');
  text = ApkgRichParser.decodeHtmlEntities(text)
      .replaceAll(RegExp(r'[ \t\u00A0]+'), ' ')
      .replaceAll(RegExp(r'\n\s*\n+'), '\n')
      .trim();
  if (text.length > 12000) {
    text = '${text.substring(0, 12000)}…';
  }
  return text;
}
