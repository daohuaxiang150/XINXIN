import 'dart:convert';

enum AiArticleStyle {
  dailyStory('daily_story', '日常故事'),
  suspense('suspense', '悬疑脑洞'),
  tech('tech', '科技前沿'),
  drama('drama', '美剧对话'),
  exam('exam', '考研/雅思风'),
  custom('custom', '自定义主题');

  const AiArticleStyle(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static AiArticleStyle fromKey(String? raw) {
    for (final value in AiArticleStyle.values) {
      if (value.storageKey == raw) return value;
    }
    return AiArticleStyle.dailyStory;
  }
}

enum AiArticleLength {
  short('short', '短篇精读', '~130 词'),
  long('long', '进阶长文', '~240 词');

  const AiArticleLength(this.storageKey, this.label, this.summary);

  final String storageKey;
  final String label;
  final String summary;

  static AiArticleLength fromKey(String? raw) {
    for (final value in AiArticleLength.values) {
      if (value.storageKey == raw) return value;
    }
    return AiArticleLength.short;
  }
}

class AiArticleParagraph {
  const AiArticleParagraph({required this.en, required this.zh});

  final String en;
  final String zh;

  Map<String, dynamic> toJson() => {'en': en, 'zh': zh};

  factory AiArticleParagraph.fromJson(Map<String, dynamic> json) {
    return AiArticleParagraph(
      en: json['en'] as String? ?? '',
      zh: json['zh'] as String? ?? '',
    );
  }
}

class AiArticle {
  const AiArticle({
    this.id,
    required this.title,
    required this.style,
    required this.customTopic,
    required this.length,
    required this.source,
    required this.targetWords,
    required this.coveredWords,
    required this.paragraphs,
    required this.model,
    required this.createdAt,
  });

  final int? id;
  final String title;
  final AiArticleStyle style;
  final String customTopic;
  final AiArticleLength length;
  final String source;
  final List<String> targetWords;
  final List<String> coveredWords;
  final List<AiArticleParagraph> paragraphs;
  final String model;
  final int createdAt;

  int get targetCount => targetWords.length;
  int get coveredCount => coveredWords.length;

  String get styleLabel {
    if (style == AiArticleStyle.custom && customTopic.trim().isNotEmpty) {
      return customTopic.trim();
    }
    return style.label;
  }

  String get dateLabel {
    final date = DateTime.fromMillisecondsSinceEpoch(createdAt);
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}.$month.$day';
  }

  String get plainText {
    return [
      title,
      ...paragraphs.map((paragraph) => '${paragraph.en}\n${paragraph.zh}'),
    ].where((part) => part.trim().isNotEmpty).join('\n\n');
  }

  Map<String, Object?> toDbMap() {
    return {
      if (id != null) 'id': id,
      'title': title,
      'style': style.storageKey,
      'custom_topic': customTopic,
      'length': length.storageKey,
      'source': source,
      'target_words': jsonEncode(targetWords),
      'covered_words': jsonEncode(coveredWords),
      'paragraphs': jsonEncode(
        paragraphs.map((paragraph) => paragraph.toJson()).toList(),
      ),
      'model': model,
      'created_at': createdAt,
    };
  }

  factory AiArticle.fromDbMap(Map<String, Object?> map) {
    return AiArticle(
      id: (map['id'] as num?)?.toInt(),
      title: map['title'] as String? ?? '',
      style: AiArticleStyle.fromKey(map['style'] as String?),
      customTopic: map['custom_topic'] as String? ?? '',
      length: AiArticleLength.fromKey(map['length'] as String?),
      source: map['source'] as String? ?? 'today_focus',
      targetWords: _decodeStrings(map['target_words']),
      coveredWords: _decodeStrings(map['covered_words']),
      paragraphs: _decodeParagraphs(map['paragraphs']),
      model: map['model'] as String? ?? '',
      createdAt: (map['created_at'] as num?)?.toInt() ?? 0,
    );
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

  static List<AiArticleParagraph> _decodeParagraphs(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (item) => AiArticleParagraph.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(growable: false);
    } on FormatException {
      return const [];
    }
  }
}