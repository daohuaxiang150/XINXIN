import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/ai/ai_article_parser.dart';

void main() {
  group('AiArticleParser', () {
    test('parses title and bilingual paragraphs', () {
      const raw = '【TITLE】A Quiet Morning\n'
          '【EN】She [[adapted|adapt]] quickly to the new schedule.\n'
          '【ZH】她很快适应了新的日程。\n'
          '【EN】The [[laboratory|laboratory]] was quiet and bright.\n'
          '【ZH】实验室安静而明亮。';
      final snapshot = AiArticleParser.parse(raw);
      expect(snapshot.title, 'A Quiet Morning');
      expect(snapshot.paragraphs, hasLength(2));
      expect(snapshot.paragraphs.first.en, contains('[[adapted|adapt]]'));
      expect(snapshot.paragraphs.first.zh, '她很快适应了新的日程。');
      expect(snapshot.coveredLemmas, {'adapt', 'laboratory'});
    });

    test('tolerates partial streaming markers', () {
      final partial = AiArticleParser.parse(
        '【TITLE】Morning\n【EN】She [[ada',
      );
      expect(partial.title, 'Morning');
      expect(partial.paragraphs, hasLength(1));
      expect(partial.paragraphs.first.en, contains('[[ada'));
      expect(partial.paragraphs.first.zh, isEmpty);
    });

    test('tokenizes highlighted words and strips incomplete markers', () {
      final tokens = AiArticleParser.tokenize(
        'She [[adapted|adapt]] quickly and [[foc',
      );
      expect(tokens.first.text, 'She ');
      expect(tokens[1].text, 'adapted');
      expect(tokens[1].lemma, 'adapt');
      expect(tokens.last.text, ' quickly and ');
    });

    test('falls back to plain text when no protocol markers exist', () {
      final snapshot = AiArticleParser.parse('Just a plain sentence.');
      expect(snapshot.title, isEmpty);
      expect(snapshot.paragraphs.single.en, 'Just a plain sentence.');
    });
  });
}