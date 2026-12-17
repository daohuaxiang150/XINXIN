enum AiRole { system, user, assistant }

class AiMessage {
  const AiMessage({required this.role, required this.content});

  final AiRole role;
  final String content;

  factory AiMessage.system(String content) =>
      AiMessage(role: AiRole.system, content: content);

  factory AiMessage.user(String content) =>
      AiMessage(role: AiRole.user, content: content);

  factory AiMessage.assistant(String content) =>
      AiMessage(role: AiRole.assistant, content: content);

  Map<String, String> toJson() => {'role': role.name, 'content': content};
}