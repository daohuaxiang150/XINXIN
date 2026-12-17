enum AiErrorKind {
  network,
  timeout,
  unauthorized,
  http,
  invalidResponse,
  cancelled,
}

class AiException implements Exception {
  const AiException(this.kind, this.message, {this.statusCode});

  final AiErrorKind kind;
  final String message;
  final int? statusCode;

  String get userMessage {
    return switch (kind) {
      AiErrorKind.network => '网络连接失败，请检查网络或 Base URL',
      AiErrorKind.timeout => '请求超时，请稍后重试',
      AiErrorKind.unauthorized => 'API Key 无效或已过期',
      AiErrorKind.http =>
        statusCode == null ? '服务返回错误：$message' : '服务返回错误（$statusCode）：$message',
      AiErrorKind.invalidResponse => '服务响应格式异常：$message',
      AiErrorKind.cancelled => '请求已取消',
    };
  }

  @override
  String toString() => message;
}

class AiConnectionTestResult {
  const AiConnectionTestResult._({
    required this.ok,
    required this.message,
    this.latencyMs,
  });

  factory AiConnectionTestResult.success(int latencyMs) {
    return AiConnectionTestResult._(
      ok: true,
      message: '连接成功',
      latencyMs: latencyMs,
    );
  }

  factory AiConnectionTestResult.failure(String message) {
    return AiConnectionTestResult._(ok: false, message: message);
  }

  final bool ok;
  final String message;
  final int? latencyMs;
}