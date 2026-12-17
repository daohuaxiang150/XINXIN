import '../../data/models/ai_article.dart';

class AiToken {
  const AiToken({required this.text, this.lemma});

  final String text;
  final String? lemma;

  bool get isHighlighted => lemma != null;
}

class AiArticleSnapshot {
  const AiArticleSnapshot({required this.title, required this.paragraphs});

  final String title;
  final List<AiArticleParagraph> paragraphs;

  bool get isEmpty => title.isEmpty && paragraphs.isEmpty;

  Set<String> get coveredLemmas {
    final lemmas = <String>{};
    for (final paragraph in paragraphs) {
      for (final token in AiArticleParser.tokenize(paragraph.en)) {
        final lemma = token.lemma;
        if (lemma != null && lemma.trim().isNotEmpty) {
          lemmas.add(lemma.trim().toLowerCase());
        }
      }
    }
    return lemmas;
  }
}

abstract final class AiArticleParser {
  static final RegExp _markerPattern = RegExp(r'【(TITLE|EN|ZH)】');
  static final RegExp _tokenPattern = RegExp(r'\[\[([^\]|]+)\|([^\]]+)\]\]');

  static AiArticleSnapshot parse(String raw) {
    final matches = _markerPattern.allMatches(raw).toList(growable: false);
    if (matches.isEmpty) {
      final text = raw.trim();
      return AiArticleSnapshot(
        title: '',
        paragraphs: text.isEmpty
            ? const []
            : [AiArticleParagraph(en: text, zh: '')],
      );
    }

    var title = '';
    String? pendingEnglish;
    final paragraphs = <AiArticleParagraph>[];

    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final end = i + 1 < matches.length ? matches[i + 1].start : raw.length;
      final content = raw.substring(match.end, end).trim();
      switch (match.group(1)) {
        case 'TITLE':
          title = content;
        case 'EN':
          if (pendingEnglish != null && pendingEnglish.isNotEmpty) {
            paragraphs.add(
              AiArticleParagraph(en: pendingEnglish, zh: ''),
            );
          }
          pendingEnglish = content;
        case 'ZH':
          if (pendingEnglish != null) {
            paragraphs.add(
              AiArticleParagraph(en: pendingEnglish, zh: content),
            );
            pendingEnglish = null;
          }
      }
    }

    if (pendingEnglish != null && pendingEnglish.isNotEmpty) {
      paragraphs.add(AiArticleParagraph(en: pendingEnglish, zh: ''));
    }

    return AiArticleSnapshot(title: title, paragraphs: paragraphs);
  }

  static List<AiToken> tokenize(String text) {
    final tokens = <AiToken>[];
    var cursor = 0;
    for (final match in _tokenPattern.allMatches(text)) {
      if (match.start > cursor) {
        tokens.add(AiToken(text: text.substring(cursor, match.start)));
      }
      final display = match.group(1) ?? '';
      final lemma = match.group(2) ?? '';
      if (display.isNotEmpty) {
        tokens.add(
          AiToken(text: display, lemma: lemma.isEmpty ? null : lemma),
        );
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      var rest = text.substring(cursor);
      final incomplete = rest.indexOf('[[');
      if (incomplete >= 0) {
        rest = rest.substring(0, incomplete);
      }
      if (rest.isNotEmpty) tokens.add(AiToken(text: rest));
    }
    return tokens;
  }
}