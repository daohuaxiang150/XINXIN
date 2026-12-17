import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/providers/app_providers.dart';
import '../db/app_database.dart';
import '../models/word.dart';

class DeckSummary {
  const DeckSummary({
    required this.id,
    required this.name,
    required this.total,
    required this.selected,
    required this.learned,
    required this.due,
    this.categoryCount = 0,
    this.unitCount = 0,
  });

  final int id;
  final String name;
  final int total;
  final int selected;
  final int learned;
  final int due;
  final int categoryCount;
  final int unitCount;

  double get progress => total == 0 ? 0 : learned / total;
}

class DeckUnitSummary {
  const DeckUnitSummary({
    required this.category,
    required this.unit,
    required this.total,
    required this.selected,
    required this.learned,
    required this.minOrder,
  });

  final String category;
  final String unit;
  final int total;
  final int selected;
  final int learned;
  final int minOrder;

  String get displayLabel => unit.isEmpty ? '默认单元' : unit;

  bool get isFullySelected => total > 0 && selected >= total;

  double get progress => total == 0 ? 0 : learned / total;
}

class DeckCategoryGroup {
  const DeckCategoryGroup({
    required this.category,
    required this.units,
    required this.total,
    required this.selected,
    required this.learned,
    required this.minOrder,
  });

  final String category;
  final List<DeckUnitSummary> units;
  final int total;
  final int selected;
  final int learned;
  final int minOrder;

  String get displayLabel => category.isEmpty ? '全部词汇' : category;

  bool get isFullySelected => total > 0 && selected >= total;

  double get progress => total == 0 ? 0 : learned / total;
}

class WordSearchHit {
  const WordSearchHit({
    required this.word,
    required this.deckName,
    this.isDifficult = false,
  });

  final Word word;
  final String deckName;
  final bool isDifficult;
}

class LibrarySnapshot {
  const LibrarySnapshot({
    required this.deckName,
    this.activeDeckId,
    this.decks = const [],
    required this.total,
    required this.selected,
    required this.unselected,
    required this.newSelected,
    required this.due,
    required this.learned,
    this.difficultCount = 0,
  });

  final String deckName;
  final int? activeDeckId;
  final List<DeckSummary> decks;
  final int total;
  final int selected;
  final int unselected;
  final int newSelected;
  final int due;
  final int learned;
  final int difficultCount;

  double get progress => total == 0 ? 0 : learned / total;

  static const empty = LibrarySnapshot(
    deckName: '核心英语 3000',
    activeDeckId: null,
    decks: [],
    total: 0,
    selected: 0,
    unselected: 0,
    newSelected: 0,
    due: 0,
    learned: 0,
    difficultCount: 0,
  );
}

final librarySnapshotProvider = FutureProvider<LibrarySnapshot>((ref) {
  ref.watch(dataRevisionProvider);
  final activeDeckId = ref.watch(
    appSettingsProvider.select((settings) => settings.activeDeckId),
  );
  return LibraryRepository().loadSnapshot(activeDeckId: activeDeckId);
});

class LibraryRepository {
  LibraryRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<int> _resolveDefaultDeckId(Database db) async {
    final rows = await db.query('decks', orderBy: 'id ASC', limit: 1);
    if (rows.isNotEmpty) return (rows.first['id'] as num).toInt();
    return db.insert('decks', {
      'name': '核心英语 3000',
      'total': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<DeckSummary>> listDecks() async {
    final db = await _database.database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final deckRows = await db.query('decks', orderBy: 'id ASC');
    if (deckRows.isEmpty) return const [];

    final statsRows = await db.rawQuery(
      '''
      SELECT
        w.deck_id AS deck_id,
        COUNT(*) AS total,
        SUM(CASE WHEN w.selected = 1 THEN 1 ELSE 0 END) AS selected,
        SUM(CASE WHEN rs.word_id IS NOT NULL THEN 1 ELSE 0 END) AS learned,
        SUM(CASE WHEN w.selected = 1 AND rs.word_id IS NOT NULL AND rs.due <= ? THEN 1 ELSE 0 END) AS due,
        COUNT(DISTINCT CASE WHEN w.category != '' THEN w.category END) AS cat_count,
        COUNT(DISTINCT CASE WHEN w.unit != '' THEN w.category || '::' || w.unit END) AS unit_count
      FROM words w
      LEFT JOIN review_states rs ON rs.word_id = w.id
      GROUP BY w.deck_id
      ''',
      [nowMs],
    );
    final statsByDeck = <int, Map<String, Object?>>{
      for (final row in statsRows) (row['deck_id'] as num).toInt(): row,
    };

    return deckRows
        .map((deck) {
          final id = (deck['id'] as num).toInt();
          final stat = statsByDeck[id];
          return DeckSummary(
            id: id,
            name: deck['name'] as String? ?? '未命名词书',
            total: (stat?['total'] as num?)?.toInt() ?? 0,
            selected: (stat?['selected'] as num?)?.toInt() ?? 0,
            learned: (stat?['learned'] as num?)?.toInt() ?? 0,
            due: (stat?['due'] as num?)?.toInt() ?? 0,
            categoryCount: (stat?['cat_count'] as num?)?.toInt() ?? 0,
            unitCount: (stat?['unit_count'] as num?)?.toInt() ?? 0,
          );
        })
        .toList(growable: false);
  }

  Future<int> createDeck(String name) async {
    final db = await _database.database;
    final trimmed = name.trim().isEmpty ? '新建词书' : name.trim();
    return db.insert('decks', {
      'name': trimmed,
      'total': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> renameDeck(int deckId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final db = await _database.database;
    await db.update(
      'decks',
      {'name': trimmed},
      where: 'id = ?',
      whereArgs: [deckId],
    );
  }

  Future<void> deleteDeck(int deckId) async {
    final db = await _database.database;
    await db.delete('decks', where: 'id = ?', whereArgs: [deckId]);
  }

  Future<LibrarySnapshot> loadSnapshot({int? activeDeckId}) async {
    final db = await _database.database;
    final decks = await listDecks();
    if (decks.isEmpty) {
      return LibrarySnapshot.empty;
    }

    int? scopedDeckId;
    String deckName;
    if (activeDeckId != null && decks.any((d) => d.id == activeDeckId)) {
      scopedDeckId = activeDeckId;
      deckName = decks.firstWhere((d) => d.id == activeDeckId).name;
    } else if (activeDeckId == null && decks.length == 1) {
      scopedDeckId = decks.first.id;
      deckName = decks.first.name;
    } else {
      scopedDeckId = null;
      deckName = '全部词书（${decks.length} 本）';
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final whereDeck = scopedDeckId == null ? '' : 'WHERE w.deck_id = ?';
    final whereDeckAnd = scopedDeckId == null
        ? 'WHERE '
        : 'WHERE w.deck_id = ? AND ';
    final deckArgs = scopedDeckId == null ? <Object?>[] : <Object?>[scopedDeckId];

    Future<int> count(String sql, List<Object?> args) async {
      final value = Sqflite.firstIntValue(await db.rawQuery(sql, args));
      return value ?? 0;
    }

    final total = await count(
      'SELECT COUNT(*) FROM words w $whereDeck',
      deckArgs,
    );
    final selected = await count(
      'SELECT COUNT(*) FROM words w ${whereDeckAnd}w.selected = 1',
      deckArgs,
    );
    final unselected = math.max(0, total - selected);
    final newSelected = await count(
      '''
      SELECT COUNT(*) FROM words w
      LEFT JOIN review_states rs ON rs.word_id = w.id
      ${whereDeckAnd}w.selected = 1 AND rs.word_id IS NULL
      ''',
      deckArgs,
    );
    final due = await count(
      '''
      SELECT COUNT(*) FROM words w
      JOIN review_states rs ON rs.word_id = w.id
      ${whereDeckAnd}w.selected = 1 AND rs.due <= ?
      ''',
      [...deckArgs, nowMs],
    );
    final learned = await count(
      '''
      SELECT COUNT(*) FROM words w
      JOIN review_states rs ON rs.word_id = w.id
      $whereDeck
      ''',
      deckArgs,
    );
    final difficultCount = await countDifficultWords(deckId: scopedDeckId);

    return LibrarySnapshot(
      deckName: deckName,
      activeDeckId: scopedDeckId,
      decks: decks,
      total: total,
      selected: selected,
      unselected: unselected,
      newSelected: newSelected,
      due: due,
      learned: learned,
      difficultCount: difficultCount,
    );
  }

  Future<int> countDifficultWords({int? deckId}) async {
    final db = await _database.database;
    final sql = deckId == null
        ? '''
          SELECT COUNT(*) FROM words w
          JOIN review_states rs ON rs.word_id = w.id
          WHERE rs.lapses > 0 OR rs.difficulty >= 7.0
          '''
        : '''
          SELECT COUNT(*) FROM words w
          JOIN review_states rs ON rs.word_id = w.id
          WHERE w.deck_id = ? AND (rs.lapses > 0 OR rs.difficulty >= 7.0)
          ''';
    final args = deckId == null ? <Object?>[] : <Object?>[deckId];
    return Sqflite.firstIntValue(await db.rawQuery(sql, args)) ?? 0;
  }

  /// Loads collapsible Category -> Unit tree for a specific [deckId],
  /// preserving the original book order via `MIN(unit_order)`.
  Future<List<DeckCategoryGroup>> loadDeckCategoryTree(int deckId) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT
        w.category AS category,
        w.unit AS unit,
        COUNT(*) AS total,
        SUM(CASE WHEN w.selected = 1 THEN 1 ELSE 0 END) AS selected,
        SUM(CASE WHEN rs.word_id IS NOT NULL THEN 1 ELSE 0 END) AS learned,
        MIN(CASE WHEN w.unit_order > 0 THEN w.unit_order ELSE w.id END) AS min_order
      FROM words w
      LEFT JOIN review_states rs ON rs.word_id = w.id
      WHERE w.deck_id = ?
      GROUP BY w.category, w.unit
      ORDER BY min_order ASC, w.category ASC, w.unit ASC
      ''',
      [deckId],
    );
    if (rows.isEmpty) return const [];

    final byCategory = <String, List<DeckUnitSummary>>{};
    for (final row in rows) {
      final category = (row['category'] as String?) ?? '';
      final unit = (row['unit'] as String?) ?? '';
      final item = DeckUnitSummary(
        category: category,
        unit: unit,
        total: (row['total'] as num?)?.toInt() ?? 0,
        selected: (row['selected'] as num?)?.toInt() ?? 0,
        learned: (row['learned'] as num?)?.toInt() ?? 0,
        minOrder: (row['min_order'] as num?)?.toInt() ?? 0,
      );
      byCategory.putIfAbsent(category, () => <DeckUnitSummary>[]).add(item);
    }

    final groups = <DeckCategoryGroup>[];
    for (final entry in byCategory.entries) {
      final units = entry.value
        ..sort((a, b) => a.minOrder.compareTo(b.minOrder));
      var total = 0;
      var selected = 0;
      var learned = 0;
      var minOrder = units.first.minOrder;
      for (final u in units) {
        total += u.total;
        selected += u.selected;
        learned += u.learned;
        if (u.minOrder < minOrder) minOrder = u.minOrder;
      }
      groups.add(
        DeckCategoryGroup(
          category: entry.key,
          units: units,
          total: total,
          selected: selected,
          learned: learned,
          minOrder: minOrder,
        ),
      );
    }
    groups.sort((a, b) => a.minOrder.compareTo(b.minOrder));
    return groups;
  }

  /// Loads words inside a specific [deckId] + [category] + [unit], preserving
  /// original book order and including deck name & difficulty badge.
  Future<List<WordSearchHit>> loadUnitWords({
    required int deckId,
    required String category,
    required String unit,
    int limit = 1000,
  }) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT
        w.*,
        d.name AS deck_name,
        CASE WHEN rs.lapses > 0 OR rs.difficulty >= 7.0 THEN 1 ELSE 0 END AS is_difficult
      FROM words w
      JOIN decks d ON d.id = w.deck_id
      LEFT JOIN review_states rs ON rs.word_id = w.id
      WHERE w.deck_id = ? AND w.category = ? AND w.unit = ?
      ORDER BY CASE WHEN w.unit_order > 0 THEN w.unit_order ELSE w.id END ASC, w.id ASC
      LIMIT ?
      ''',
      [deckId, category, unit, limit],
    );
    return rows
        .map(
          (row) => WordSearchHit(
            word: Word.fromDbMap(row),
            deckName: row['deck_name'] as String? ?? '',
            isDifficult: ((row['is_difficult'] as num?)?.toInt() ?? 0) == 1,
          ),
        )
        .toList(growable: false);
  }

  Future<int> setUnitSelected({
    required int deckId,
    required String category,
    required String unit,
    required bool selected,
  }) async {
    final db = await _database.database;
    return db.update(
      'words',
      {'selected': selected ? 1 : 0},
      where: 'deck_id = ? AND category = ? AND unit = ?',
      whereArgs: [deckId, category, unit],
    );
  }

  Future<int> setCategorySelected({
    required int deckId,
    required String category,
    required bool selected,
  }) async {
    final db = await _database.database;
    return db.update(
      'words',
      {'selected': selected ? 1 : 0},
      where: 'deck_id = ? AND category = ?',
      whereArgs: [deckId, category],
    );
  }

  Future<List<WordSearchHit>> searchWords(
    String query, {
    int? deckId,
    int limit = 60,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final db = await _database.database;
    final lower = trimmed.toLowerCase();
    final containsPattern = '%$trimmed%';
    final prefixPattern = '$lower%';

    final deckFilter = deckId == null ? '' : 'AND w.deck_id = ?';
    final args = <Object?>[
      containsPattern,
      containsPattern,
      containsPattern,
      containsPattern,
      ?deckId,
      lower,
      prefixPattern,
      limit,
    ];

    final rows = await db.rawQuery(
      '''
      SELECT
        w.*,
        d.name AS deck_name,
        CASE WHEN rs.lapses > 0 OR rs.difficulty >= 7.0 THEN 1 ELSE 0 END AS is_difficult
      FROM words w
      JOIN decks d ON d.id = w.deck_id
      LEFT JOIN review_states rs ON rs.word_id = w.id
      WHERE (
        w.spelling LIKE ? COLLATE NOCASE
        OR w.definitions LIKE ?
        OR w.tags LIKE ?
        OR w.unit LIKE ?
      )
      $deckFilter
      ORDER BY
        CASE
          WHEN LOWER(w.spelling) = ? THEN 0
          WHEN LOWER(w.spelling) LIKE ? THEN 1
          ELSE 2
        END ASC,
        LENGTH(w.spelling) ASC,
        w.spelling COLLATE NOCASE ASC
      LIMIT ?
      ''',
      args,
    );

    return rows
        .map(
          (row) => WordSearchHit(
            word: Word.fromDbMap(row),
            deckName: row['deck_name'] as String? ?? '',
            isDifficult: ((row['is_difficult'] as num?)?.toInt() ?? 0) == 1,
          ),
        )
        .toList(growable: false);
  }

  Future<List<Word>> loadUnselectedWords({int? deckId}) async {
    final db = await _database.database;
    final where = deckId == null ? 'selected = 0' : 'deck_id = ? AND selected = 0';
    final args = deckId == null ? null : [deckId];
    final rows = await db.query(
      'words',
      where: where,
      whereArgs: args,
      orderBy: 'CASE WHEN unit_order > 0 THEN unit_order ELSE id END ASC, id ASC',
    );
    return rows.map(Word.fromDbMap).toList(growable: false);
  }

  Future<int> autoSelect({required int count, int? deckId}) async {
    if (count <= 0) return 0;
    final db = await _database.database;
    final where = deckId == null ? 'selected = 0' : 'deck_id = ? AND selected = 0';
    final args = deckId == null ? null : [deckId];
    final rows = await db.query(
      'words',
      columns: ['id'],
      where: where,
      whereArgs: args,
      orderBy: 'CASE WHEN unit_order > 0 THEN unit_order ELSE id END ASC, id ASC',
      limit: count,
    );
    return selectWords(rows.map((row) => (row['id'] as num).toInt()).toList());
  }

  Future<int> selectWords(List<int> wordIds) async {
    if (wordIds.isEmpty) return 0;
    final db = await _database.database;
    final batch = db.batch();
    for (final id in wordIds) {
      batch.update('words', {'selected': 1}, where: 'id = ?', whereArgs: [id]);
    }
    final results = await batch.commit(noResult: false);
    var changed = 0;
    for (final result in results) {
      if (result is int && result > 0) changed += result;
    }
    return changed;
  }

  Future<void> setWordSelected(int wordId, bool selected) async {
    final db = await _database.database;
    await db.update(
      'words',
      {'selected': selected ? 1 : 0},
      where: 'id = ?',
      whereArgs: [wordId],
    );
  }

  Future<void> updateWordMnemonic({
    required int wordId,
    required String mnemonic,
    String mnemonicTag = '',
  }) async {
    final db = await _database.database;
    final trimmed = mnemonic.trim();
    await db.update(
      'words',
      {
        'mnemonic': trimmed,
        'mnemonic_tag': mnemonicTag.trim(),
        'mnemonic_custom': trimmed.isNotEmpty ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [wordId],
    );
  }

  Future<void> rebalanceForDailyGoal(int dailyGoal, {int? deckId}) async {
    final db = await _database.database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final wherePrefix = deckId == null ? '' : 'w.deck_id = ? AND ';
    final deckArgs = deckId == null ? <Object?>[] : <Object?>[deckId];

    final due =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(*) FROM words w
            JOIN review_states rs ON rs.word_id = w.id
            WHERE ${wherePrefix}w.selected = 1 AND rs.due <= ?
            ''',
            [...deckArgs, nowMs],
          ),
        ) ??
        0;
    final newSelected =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(*) FROM words w
            LEFT JOIN review_states rs ON rs.word_id = w.id
            WHERE ${wherePrefix}w.selected = 1 AND rs.word_id IS NULL
            ''',
            deckArgs,
          ),
        ) ??
        0;
    final desiredNew = math.max(0, dailyGoal - due);

    if (newSelected < desiredNew) {
      final rows = await db.query(
        'words',
        columns: ['id'],
        where: deckId == null ? 'selected = 0' : 'deck_id = ? AND selected = 0',
        whereArgs: deckId == null ? null : [deckId],
        orderBy:
            'CASE WHEN unit_order > 0 THEN unit_order ELSE id END ASC, id ASC',
        limit: desiredNew - newSelected,
      );
      await selectWords(rows.map((row) => (row['id'] as num).toInt()).toList());
    } else if (newSelected > desiredNew) {
      final rows = await db.query(
        'words',
        columns: ['id'],
        where: deckId == null
            ? 'selected = 1 AND id NOT IN (SELECT word_id FROM review_states)'
            : 'deck_id = ? AND selected = 1 AND '
                  'id NOT IN (SELECT word_id FROM review_states)',
        whereArgs: deckId == null ? null : [deckId],
        orderBy: 'id DESC',
        limit: newSelected - desiredNew,
      );
      final batch = db.batch();
      for (final row in rows) {
        batch.update(
          'words',
          {'selected': 0},
          where: 'id = ?',
          whereArgs: [(row['id'] as num).toInt()],
        );
      }
      await batch.commit(noResult: true);
    }
  }

  Future<int> importWords(
    List<Word> words, {
    int? deckId,
    bool autoSelectFirst = false,
    int autoSelectCount = 20,
  }) async {
    if (words.isEmpty) return 0;
    final db = await _database.database;
    final targetDeckId = deckId ?? await _resolveDefaultDeckId(db);
    final before =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM words WHERE deck_id = ?', [
            targetDeckId,
          ]),
        ) ??
        0;

    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = db.batch();
    for (var i = 0; i < words.length; i++) {
      final shouldSelect = autoSelectFirst && i < autoSelectCount;
      batch.insert(
        'words',
        words[i].toDbMap(
          deckId: targetDeckId,
          selected: shouldSelect,
          createdAt: now + i,
        ),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
    final after =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM words WHERE deck_id = ?', [
            targetDeckId,
          ]),
        ) ??
        0;
    await db.update(
      'decks',
      {'total': after},
      where: 'id = ?',
      whereArgs: [targetDeckId],
    );
    return after - before;
  }
}
