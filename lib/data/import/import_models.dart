enum ImportFormat { csv, tsv, json, apkg }

enum ImportField {
  ignore,
  word,
  phonetic,
  definition,
  example,
  mnemonic,
  forms,
  audio,
  tags,
}

extension ImportFieldLabel on ImportField {
  String get label {
    switch (this) {
      case ImportField.ignore:
        return '忽略';
      case ImportField.word:
        return '单词';
      case ImportField.phonetic:
        return '音标';
      case ImportField.definition:
        return '释义';
      case ImportField.example:
        return '例句';
      case ImportField.mnemonic:
        return '助记';
      case ImportField.forms:
        return '词形变化';
      case ImportField.audio:
        return '音频路径';
      case ImportField.tags:
        return '标签';
    }
  }
}

class ImportOptions {
  const ImportOptions({
    this.maxExamplesPerWord = 5,
    this.extractDualAudio = true,
    this.extractEtymologyMnemonic = true,
    this.deckName,
    this.createNewDeck = true,
  });

  final int maxExamplesPerWord;
  final bool extractDualAudio;
  final bool extractEtymologyMnemonic;
  final String? deckName;
  final bool createNewDeck;
}

class ImportMappingResult {
  const ImportMappingResult({
    required this.mapping,
    this.options = const ImportOptions(),
  });

  final Map<int, ImportField> mapping;
  final ImportOptions options;
}

class ImportPreview {
  const ImportPreview({
    required this.format,
    required this.fileName,
    required this.headers,
    required this.sampleRows,
    required this.totalRows,
    required this.columnCount,
    required this.suggestedMapping,
    this.tempDatabasePath,
    this.mediaPaths = const {},
    this.sourcePath,
    this.deckName,
    this.isRichApkg = false,
    this.categoryCount = 0,
    this.unitCount = 0,
    this.hasEmbeddedAudio = false,
  });

  final ImportFormat format;
  final String fileName;
  final List<String> headers;
  final List<List<String>> sampleRows;
  final int totalRows;
  final int columnCount;
  final Map<int, ImportField> suggestedMapping;
  final String? tempDatabasePath;
  final Map<String, String> mediaPaths;
  final String? sourcePath;
  final String? deckName;
  final bool isRichApkg;
  final int categoryCount;
  final int unitCount;
  final bool hasEmbeddedAudio;
}

class ImportException implements Exception {
  const ImportException(this.message);

  final String message;

  @override
  String toString() => message;
}
