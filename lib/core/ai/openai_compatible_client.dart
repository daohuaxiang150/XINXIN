import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ai_config.dart';
import 'ai_error.dart';
import 'ai_message.dart';
import 'sse_parser.dart';

sealed class AiStreamEvent {
  const AiStreamEvent();
}

final class AiDelta extends AiStreamEvent {
  const AiDelta(this.text);

  final String text;
}

final class AiDone extends AiStreamEvent {
  const AiDone({required this.fullText, required this.latencyMs});

  final String fullText;
  final int latencyMs;
}

final class AiFailure extends AiStreamEvent {
  const AiFailure(this.error);

  final AiException error;
}

class AiChatClient {
  AiChatClient({
    this.httpClient,
    this.connectTimeout = const Duration(seconds: 15),
    this.idleTimeout = const Duration(seconds: 45),
  });

  final HttpClient? httpClient;
  final Duration connectTimeout;
  final Duration idleTimeout;

  Stream<AiStreamEvent> stream({
    required AiConfig config,
    required List<AiMessage> messages,
    double temperature = 0.7,
    int? maxTokens,
  }) async* {
    final stopwatch = Stopwatch()..start();
    final client = _createClient();
    try {
      final response = await _post(
        client: client,
        config: config,
        messages: messages,
        temperature: temperature,
        maxTokens: maxTokens,
        stream: true,
      );
      if (response.statusCode != HttpStatus.ok) {
        final body = await _readText(response);
        yield AiFailure(_httpError(response.statusCode, body));
        return;
      }

      final mime = response.headers.contentType?.mimeType.toLowerCase() ?? '';
      if (mime == 'application/json' || mime == 'application/x-json') {
        final body = await _readText(response);
        final content = _extractMessageContent(body);
        if (content == null || content.isEmpty) {
          yield const AiFailure(
            AiException(AiErrorKind.invalidResponse, '响应中没有可读取的内容'),
          );
          return;
        }
        yield AiDelta(content);
        yield AiDone(
          fullText: content,
          latencyMs: stopwatch.elapsedMilliseconds,
        );
        return;
      }

      final parser = SseParser();
      final buffer = StringBuffer();
      var sawDone = false;
      var sawContent = false;

      await for (final chunk in response.transform(utf8.decoder).timeout(
        idleTimeout,
      )) {
        for (final event in parser.feed(chunk)) {
          final data = event.data.trim();
          if (data.isEmpty) continue;
          if (data == '[DONE]') {
            sawDone = true;
            break;
          }
          final delta = _extractDelta(data);
          if (delta == null || delta.isEmpty) continue;
          sawContent = true;
          buffer.write(delta);
          yield AiDelta(delta);
        }
        if (sawDone) break;
      }

      if (!sawDone) {
        for (final event in parser.flush()) {
          final data = event.data.trim();
          if (data.isEmpty) continue;
          if (data == '[DONE]') {
            sawDone = true;
            break;
          }
          final delta = _extractDelta(data);
          if (delta == null || delta.isEmpty) continue;
          sawContent = true;
          buffer.write(delta);
          yield AiDelta(delta);
        }
      }

      if (!sawContent) {
        final content = await _requestNonStreaming(
          config: config,
          messages: messages,
          temperature: temperature,
          maxTokens: maxTokens,
        );
        if (content.isEmpty) {
          yield const AiFailure(
            AiException(AiErrorKind.invalidResponse, '响应中没有可读取的内容'),
          );
          return;
        }
        yield AiDelta(content);
        yield AiDone(
          fullText: content,
          latencyMs: stopwatch.elapsedMilliseconds,
        );
        return;
      }

      yield AiDone(
        fullText: buffer.toString(),
        latencyMs: stopwatch.elapsedMilliseconds,
      );
    } on TimeoutException {
      yield const AiFailure(AiException(AiErrorKind.timeout, '请求超时'));
    } on HandshakeException catch (error) {
      yield AiFailure(AiException(AiErrorKind.network, error.message));
    } on SocketException catch (error) {
      yield AiFailure(AiException(AiErrorKind.network, error.message));
    } on HttpException catch (error) {
      yield AiFailure(AiException(AiErrorKind.network, error.message));
    } catch (error) {
      yield AiFailure(AiException(AiErrorKind.invalidResponse, '$error'));
    } finally {
      if (httpClient == null) client.close(force: true);
    }
  }

  Future<AiConnectionTestResult> test(AiConfig config) async {
    final stopwatch = Stopwatch()..start();
    try {
      final content = await _requestNonStreaming(
        config: config,
        messages: [AiMessage.user('ping')],
        temperature: 0,
        maxTokens: 8,
      );
      if (content.trim().isEmpty) {
        return AiConnectionTestResult.failure('服务返回空响应');
      }
      return AiConnectionTestResult.success(stopwatch.elapsedMilliseconds);
    } on AiException catch (error) {
      return AiConnectionTestResult.failure(error.userMessage);
    } catch (error) {
      return AiConnectionTestResult.failure('连接失败：$error');
    }
  }

  HttpClient _createClient() {
    final injected = httpClient;
    if (injected != null) return injected;
    return HttpClient()..connectionTimeout = connectTimeout;
  }

  Future<HttpClientResponse> _post({
    required HttpClient client,
    required AiConfig config,
    required List<AiMessage> messages,
    required double temperature,
    required int? maxTokens,
    required bool stream,
  }) async {
    final request = await client
        .postUrl(endpointFor(config.baseUrl))
        .timeout(connectTimeout);
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${config.apiKey.trim()}',
    );
    request.headers.set(
      HttpHeaders.acceptHeader,
      stream ? 'text/event-stream' : 'application/json',
    );
    request.headers.contentType = ContentType.json;
    request.add(
      utf8.encode(
        jsonEncode({
          'model': config.model.trim(),
          'messages': messages.map((item) => item.toJson()).toList(),
          'stream': stream,
          'temperature': temperature,
          'max_tokens': ?maxTokens,
        }),
      ),
    );
    return request.close().timeout(connectTimeout);
  }

  Future<String> _requestNonStreaming({
    required AiConfig config,
    required List<AiMessage> messages,
    required double temperature,
    required int? maxTokens,
  }) async {
    final client = _createClient();
    try {
      final response = await _post(
        client: client,
        config: config,
        messages: messages,
        temperature: temperature,
        maxTokens: maxTokens,
        stream: false,
      );
      final body = await _readText(response);
      if (response.statusCode != HttpStatus.ok) {
        throw _httpError(response.statusCode, body);
      }
      final content = _extractMessageContent(body);
      if (content == null) {
        throw const AiException(AiErrorKind.invalidResponse, '响应中没有可读取的内容');
      }
      return content;
    } finally {
      if (httpClient == null) client.close(force: true);
    }
  }

  Future<String> _readText(HttpClientResponse response) {
    return response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 30));
  }

  static Uri endpointFor(String baseUrl) {
    var trimmed = baseUrl.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isEmpty) {
      throw const AiException(AiErrorKind.invalidResponse, 'Base URL 不能为空');
    }
    final path = trimmed.endsWith('/chat/completions')
        ? trimmed
        : '$trimmed/chat/completions';
    final uri = Uri.tryParse(path);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const AiException(AiErrorKind.invalidResponse, 'Base URL 格式不正确');
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw const AiException(AiErrorKind.invalidResponse, 'Base URL 仅支持 http/https');
    }
    return uri;
  }

  static String? _extractDelta(String data) {
    try {
      final decoded = jsonDecode(data);
      if (decoded is! Map) return null;
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return null;
      final choice = choices.first;
      if (choice is! Map) return null;
      final delta = choice['delta'];
      if (delta is Map) {
        final content = delta['content'];
        if (content is String) return content;
      }
      final message = choice['message'];
      if (message is Map) {
        final content = message['content'];
        if (content is String) return content;
      }
    } catch (_) {}
    return null;
  }

  static String? _extractMessageContent(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty) {
        final choice = choices.first;
        if (choice is Map) {
          final message = choice['message'];
          if (message is Map && message['content'] is String) {
            return message['content'] as String;
          }
          final text = choice['text'];
          if (text is String) return text;
        }
      }
    } catch (_) {}
    return null;
  }

  static AiException _httpError(int statusCode, String body) {
    var message = body.trim();
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map && error['message'] is String) {
          message = error['message'] as String;
        } else if (decoded['message'] is String) {
          message = decoded['message'] as String;
        }
      }
    } catch (_) {}
    if (message.isEmpty) message = 'HTTP $statusCode';
    if (message.length > 300) message = message.substring(0, 300);
    final kind = statusCode == 401 || statusCode == 403
        ? AiErrorKind.unauthorized
        : AiErrorKind.http;
    return AiException(kind, message, statusCode: statusCode);
  }
}