import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/ai/sse_parser.dart';

void main() {
  group('SseParser', () {
    test('parses data events split across chunks', () {
      final parser = SseParser();
      final events = <SseEvent>[];
      events.addAll(parser.feed('data: {"choices":'));
      events.addAll(parser.feed('[{"delta":{"content":"你"}}]}\n\n'));
      expect(events, hasLength(1));
      expect(events.single.data, '{"choices":[{"delta":{"content":"你"}}]}');
    });

    test('parses CRLF and multi-line data', () {
      final parser = SseParser();
      final events = parser.feed('data: line1\r\ndata: line2\r\n\r\n');
      expect(events, hasLength(1));
      expect(events.single.data, 'line1\nline2');
    });

    test('ignores comments and keeps event and id fields', () {
      final parser = SseParser();
      final events = parser.feed(
        ': keepalive\nevent: message\nid: 7\ndata: hello\n\n',
      );
      expect(events, hasLength(1));
      expect(events.single.data, 'hello');
      expect(events.single.event, 'message');
      expect(events.single.id, '7');
    });

    test('flush emits a trailing event without a blank line', () {
      final parser = SseParser();
      expect(parser.feed('data: tail'), isEmpty);
      expect(parser.flush().single.data, 'tail');
    });

    test('ignores empty dispatch blocks', () {
      final parser = SseParser();
      expect(parser.feed('\n\n\n'), isEmpty);
    });
  });
}