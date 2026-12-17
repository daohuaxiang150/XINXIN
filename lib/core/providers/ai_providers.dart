import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/ai_settings_repository.dart';
import '../ai/ai_config.dart';
import '../ai/openai_compatible_client.dart';

final aiSettingsRepositoryProvider = Provider<AiSettingsRepository>((ref) {
  return AiSettingsRepository();
});

final aiConfigProvider = FutureProvider<AiConfig>((ref) {
  return ref.watch(aiSettingsRepositoryProvider).load();
});

final aiChatClientProvider = Provider<AiChatClient>((ref) {
  return AiChatClient();
});