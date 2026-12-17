class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.label,
    required this.defaultBaseUrl,
    required this.defaultModel,
  });

  final String id;
  final String label;
  final String defaultBaseUrl;
  final String defaultModel;

  static const deepSeek = AiProviderPreset(
    id: 'deepseek',
    label: 'DeepSeek',
    defaultBaseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-chat',
  );

  static const qwen = AiProviderPreset(
    id: 'qwen',
    label: '通义千问',
    defaultBaseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-plus',
  );

  static const siliconFlow = AiProviderPreset(
    id: 'siliconflow',
    label: '硅基流动',
    defaultBaseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: 'deepseek-ai/DeepSeek-V3',
  );

  static const gemini = AiProviderPreset(
    id: 'gemini',
    label: 'Gemini (OpenAI 兼容)',
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    defaultModel: 'gemini-2.0-flash',
  );

  static const openAi = AiProviderPreset(
    id: 'openai',
    label: 'OpenAI',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4o-mini',
  );

  static const custom = AiProviderPreset(
    id: 'custom',
    label: '自定义',
    defaultBaseUrl: '',
    defaultModel: '',
  );

  static const List<AiProviderPreset> all = [
    deepSeek,
    qwen,
    siliconFlow,
    gemini,
    openAi,
    custom,
  ];

  static AiProviderPreset fromId(String? id) {
    for (final preset in all) {
      if (preset.id == id) return preset;
    }
    return custom;
  }
}

class AiConfig {
  const AiConfig({
    this.providerId = 'custom',
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
  });

  final String providerId;
  final String baseUrl;
  final String apiKey;
  final String model;

  static const empty = AiConfig();

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  String get displayModel {
    final trimmed = model.trim();
    return trimmed.isEmpty ? '未选择模型' : trimmed;
  }

  AiConfig copyWith({
    String? providerId,
    String? baseUrl,
    String? apiKey,
    String? model,
  }) {
    return AiConfig(
      providerId: providerId ?? this.providerId,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AiConfig &&
        other.providerId == providerId &&
        other.baseUrl == baseUrl &&
        other.apiKey == apiKey &&
        other.model == model;
  }

  @override
  int get hashCode => Object.hash(providerId, baseUrl, apiKey, model);
}