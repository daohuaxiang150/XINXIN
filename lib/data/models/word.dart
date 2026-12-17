import 'dart:convert';

class WordDefinition {
  const WordDefinition({required this.partOfSpeech, required this.meaning});

  final String partOfSpeech;
  final String meaning;

  Map<String, dynamic> toJson() => {
    'partOfSpeech': partOfSpeech,
    'meaning': meaning,
  };

  factory WordDefinition.fromJson(Map<String, dynamic> json) {
    return WordDefinition(
      partOfSpeech: json['partOfSpeech'] as String? ?? '',
      meaning: json['meaning'] as String? ?? '',
    );
  }
}

class WordExample {
  const WordExample({
    required this.en,
    required this.zh,
    this.audioPath,
    this.source,
  });

  final String en;
  final String zh;
  final String? audioPath;
  final String? source;

  Map<String, dynamic> toJson() => {
    'en': en,
    'zh': zh,
    if (audioPath != null && audioPath!.isNotEmpty) 'audioPath': audioPath,
    if (source != null && source!.isNotEmpty) 'source': source,
  };

  factory WordExample.fromJson(Map<String, dynamic> json) {
    final rawAudio = json['audioPath'] as String?;
    final rawSource = json['source'] as String?;
    return WordExample(
      en: json['en'] as String? ?? '',
      zh: json['zh'] as String? ?? '',
      audioPath: (rawAudio == null || rawAudio.isEmpty) ? null : rawAudio,
      source: (rawSource == null || rawSource.isEmpty) ? null : rawSource,
    );
  }
}

class Word {
  const Word({
    required this.id,
    this.deckId = 0,
    required this.spelling,
    required this.phonetic,
    this.accent = '美',
    required this.definitions,
    required this.examples,
    required this.mnemonic,
    this.mnemonicTag = '',
    this.mnemonicCustom = false,
    required this.forms,
    this.tags = const [],
    this.audioPath,
    this.audioUkPath,
    this.audioUsPath,
    this.category = '',
    this.unit = '',
    this.unitOrder = 0,
    this.selected = false,
  });

  final int id;
  final int deckId;
  final String spelling;
  final String phonetic;
  final String accent;
  final List<WordDefinition> definitions;
  final List<WordExample> examples;
  final String mnemonic;
  final String mnemonicTag;
  final bool mnemonicCustom;
  final List<String> forms;
  final List<String> tags;
  final String? audioPath;
  final String? audioUkPath;
  final String? audioUsPath;
  final String category;
  final String unit;
  final int unitOrder;
  final bool selected;

  String get primaryMeaning =>
      definitions.isEmpty ? '' : definitions.first.meaning;

  /// Returns candidate local audio paths ordered by the requested [accent]
  /// (`英` or `美`), with graceful fallback to the alternate accent and legacy
  /// single [audioPath].
  List<String> audioCandidatesForAccent(String accent) {
    final ordered = accent == '英'
        ? [audioUkPath, audioPath, audioUsPath]
        : [audioUsPath, audioPath, audioUkPath];
    final seen = <String>{};
    final result = <String>[];
    for (final candidate in ordered) {
      final trimmed = candidate?.trim();
      if (trimmed != null && trimmed.isNotEmpty && seen.add(trimmed)) {
        result.add(trimmed);
      }
    }
    return result;
  }

  String? audioPathForAccent(String accent) {
    final candidates = audioCandidatesForAccent(accent);
    return candidates.isEmpty ? null : candidates.first;
  }

  Word copyWith({
    int? id,
    int? deckId,
    String? spelling,
    String? phonetic,
    String? accent,
    List<WordDefinition>? definitions,
    List<WordExample>? examples,
    String? mnemonic,
    String? mnemonicTag,
    bool? mnemonicCustom,
    List<String>? forms,
    List<String>? tags,
    String? audioPath,
    String? audioUkPath,
    String? audioUsPath,
    String? category,
    String? unit,
    int? unitOrder,
    bool? selected,
  }) {
    return Word(
      id: id ?? this.id,
      deckId: deckId ?? this.deckId,
      spelling: spelling ?? this.spelling,
      phonetic: phonetic ?? this.phonetic,
      accent: accent ?? this.accent,
      definitions: definitions ?? this.definitions,
      examples: examples ?? this.examples,
      mnemonic: mnemonic ?? this.mnemonic,
      mnemonicTag: mnemonicTag ?? this.mnemonicTag,
      mnemonicCustom: mnemonicCustom ?? this.mnemonicCustom,
      forms: forms ?? this.forms,
      tags: tags ?? this.tags,
      audioPath: audioPath ?? this.audioPath,
      audioUkPath: audioUkPath ?? this.audioUkPath,
      audioUsPath: audioUsPath ?? this.audioUsPath,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      unitOrder: unitOrder ?? this.unitOrder,
      selected: selected ?? this.selected,
    );
  }

  Map<String, Object?> toDbMap({
    required int deckId,
    required bool selected,
    required int createdAt,
  }) {
    final resolvedPrimaryAudio =
        (audioPath != null && audioPath!.isNotEmpty)
        ? audioPath
        : (audioUsPath != null && audioUsPath!.isNotEmpty
              ? audioUsPath
              : audioUkPath);
    return {
      'deck_id': deckId,
      'spelling': spelling,
      'phonetic': phonetic,
      'accent': accent,
      'definitions': jsonEncode(
        definitions.map((item) => item.toJson()).toList(),
      ),
      'examples': jsonEncode(examples.map((item) => item.toJson()).toList()),
      'mnemonic': mnemonic,
      'mnemonic_tag': mnemonicTag,
      'mnemonic_custom': mnemonicCustom ? 1 : 0,
      'forms': jsonEncode(forms),
      'tags': jsonEncode(tags),
      'audio_path': resolvedPrimaryAudio,
      'audio_uk_path': audioUkPath,
      'audio_us_path': audioUsPath,
      'category': category,
      'unit': unit,
      'unit_order': unitOrder,
      'selected': selected ? 1 : 0,
      'created_at': createdAt,
    };
  }

  factory Word.fromDbMap(Map<String, Object?> map) {
    final rawAudio = map['audio_path'] as String?;
    final rawUk = map['audio_uk_path'] as String?;
    final rawUs = map['audio_us_path'] as String?;
    return Word(
      id: (map['id'] as num?)?.toInt() ?? 0,
      deckId: (map['deck_id'] as num?)?.toInt() ?? 0,
      spelling: map['spelling'] as String? ?? '',
      phonetic: map['phonetic'] as String? ?? '',
      accent: map['accent'] as String? ?? '美',
      definitions: _decodeList(
        map['definitions'],
        (json) => WordDefinition.fromJson(json),
      ),
      examples: _decodeList(
        map['examples'],
        (json) => WordExample.fromJson(json),
      ),
      mnemonic: map['mnemonic'] as String? ?? '',
      mnemonicTag: map['mnemonic_tag'] as String? ?? '',
      mnemonicCustom: ((map['mnemonic_custom'] as num?)?.toInt() ?? 0) == 1,
      forms: _decodeStrings(map['forms']),
      tags: _decodeStrings(map['tags']),
      audioPath: (rawAudio == null || rawAudio.isEmpty) ? null : rawAudio,
      audioUkPath: (rawUk == null || rawUk.isEmpty) ? null : rawUk,
      audioUsPath: (rawUs == null || rawUs.isEmpty) ? null : rawUs,
      category: map['category'] as String? ?? '',
      unit: map['unit'] as String? ?? '',
      unitOrder: (map['unit_order'] as num?)?.toInt() ?? 0,
      selected: ((map['selected'] as num?)?.toInt() ?? 0) == 1,
    );
  }

  static List<T> _decodeList<T>(
    Object? raw,
    T Function(Map<String, dynamic>) builder,
  ) {
    if (raw is! String || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((item) => builder(Map<String, dynamic>.from(item)))
          .toList(growable: false);
    } on FormatException {
      return [];
    }
  }

  static List<String> _decodeStrings(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.whereType<String>().toList(growable: false);
    } on FormatException {
      return const [];
    }
  }
}
