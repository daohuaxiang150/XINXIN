import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/ai/ai_config.dart';
import 'package:momo/core/ai/ai_error.dart';
import 'package:momo/core/ai/ai_message.dart';
import 'package:momo/core/ai/openai_compatible_client.dart';

AiConfig _configFor(HttpServer server) {
  return AiConfig(
    providerId: 'custom',
    baseUrl: 'http://${server.address.host}:${server.port}/v1',
    apiKey: 'test-key',
    model: 'test-model',
  );
}

void main() {
  group('AiChatClient', () {
    test('normalizes chat completions endpoint', () {
      expect(
        AiChatClient.endpointFor('https://api.deepseek.com/v1/').toString(),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        AiChatClient.endpointFor(
          'https://api.deepseek.com/v1/chat/completions',
        ).toString(),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        () => AiChatClient.endpointFor(''),
        throwsA(isA<AiException>()),
      );
    });

    test('streams SSE deltas and completes', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(request.method, 'POST');
        expect(request.uri.path, '/v1/chat/completions');
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer test-key',
        );
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"你"}}]}\n\n',
        );
        await request.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 5));
        request.response.write(
          'data: {"choices":[{"delta":{"content":"好"}}]}\n\n'
          'data: [DONE]\n\n',
        );
        await request.response.close();
      });

      final events = await AiChatClient(
        connectTimeout: const Duration(seconds: 5),
        idleTimeout: const Duration(seconds: 5),
      ).stream(
        config: _configFor(server),
        messages: [AiMessage.user('hi')],
      ).toList();

      expect(
        events.whereType<AiDelta>().map((event) => event.text).join(),
        '你好',
      );
      expect(events.whereType<AiDone>().single.fullText, '你好');
      expect(events.whereType<AiFailure>(), isEmpty);
    });

    test('falls back to non-streaming JSON when server ignores stream', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'hello from json'},
              },
            ],
          }),
        );
        await request.response.close();
      });

      final events = await AiChatClient(
        connectTimeout: const Duration(seconds: 5),
        idleTimeout: const Duration(seconds: 5),
      ).stream(
        config: _configFor(server),
        messages: [AiMessage.user('hi')],
      ).toList();

      expect(events.whereType<AiDelta>().single.text, 'hello from json');
      expect(events.whereType<AiDone>().single.fullText, 'hello from json');
    });

    test('retries non-streaming when an empty SSE response arrives', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        requests += 1;
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        if (requests == 1) {
          expect(body['stream'], true);
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          await request.response.close();
          return;
        }
        expect(body['stream'], false);
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'fallback'},
              },
            ],
          }),
        );
        await request.response.close();
      });

      final events = await AiChatClient(
        connectTimeout: const Duration(seconds: 5),
        idleTimeout: const Duration(seconds: 5),
      ).stream(
        config: _configFor(server),
        messages: [AiMessage.user('hi')],
      ).toList();

      expect(events.whereType<AiDelta>().single.text, 'fallback');
      expect(events.whereType<AiDone>().single.fullText, 'fallback');
      expect(requests, 2);
    });

    test('reports unauthorized errors with a readable message', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'error': {'message': 'Invalid API key'},
          }),
        );
        await request.response.close();
      });

      final events = await AiChatClient(
        connectTimeout: const Duration(seconds: 5),
        idleTimeout: const Duration(seconds: 5),
      ).stream(
        config: _configFor(server),
        messages: [AiMessage.user('hi')],
      ).toList();

      final failure = events.whereType<AiFailure>().single;
      expect(failure.error.kind, AiErrorKind.unauthorized);
      expect(failure.error.userMessage, contains('API Key'));
    });

    test('connection test reports latency on success', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        expect(body['stream'], false);
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'pong'},
              },
            ],
          }),
        );
        await request.response.close();
      });

      final result = await AiChatClient(
        connectTimeout: const Duration(seconds: 5),
      ).test(_configFor(server));

      expect(result.ok, isTrue);
      expect(result.latencyMs, isNotNull);
      expect(result.message, '连接成功');
    });
  });
}