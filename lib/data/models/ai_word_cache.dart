class AiWordCacheEntry {
  const AiWordCacheEntry({
    this.id,
    required this.wordId,
    required this.kind,
    required this.inputHash,
    required this.content,
    required this.model,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final int wordId;
  final String kind;
  final String inputHash;
  final String content;
  final String model;
  final int createdAt;
  final int updatedAt;

  factory AiWordCacheEntry.fromDbMap(Map<String, Object?> map) {
    return AiWordCacheEntry(
      id: (map['id'] as num?)?.toInt(),
      wordId: (map['word_id'] as num?)?.toInt() ?? 0,
      kind: map['kind'] as String? ?? '',
      inputHash: map['input_hash'] as String? ?? '',
      content: map['content'] as String? ?? '',
      model: map['model'] as String? ?? '',
      createdAt: (map['created_at'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updated_at'] as num?)?.toInt() ?? 0,
    );
  }
}