import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/fsrs/fsrs7_engine.dart';
import 'package:momo/data/backup/backup_service.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/models/word.dart';
import 'package:momo/data/repositories/library_repository.dart';
import 'package:momo/data/repositories/review_repository.dart';

import 'helpers/in_memory_sqflite.dart';

Word _word(String spelling, String zh, {String mnemonic = ''}) {
  return Word(
    id: 0,
    spelling: spelling,
    phonetic: '/$spelling/',
    definitions: [WordDefinition(partOfSpeech: 'n.', meaning: zh)],
    examples: [WordExample(en: 'This is $spelling.', zh: '这是$zh。')],
    mnemonic: mnemonic,
    forms: const [],
  );
}

void main() {
  test('SQLite v3 -> v4 upgrade is lossless and idempotent', () async {
    final raw = InMemorySqfliteDatabase.open();
    // Build a v3 schema (without mnemonic_tag / mnemonic_custom columns)
    await raw.execute('''
      CREATE TABLE decks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        total INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
    await raw.execute('''
      CREATE TABLE words (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        deck_id INTEGER NOT NULL,
        spelling TEXT NOT NULL,
        phonetic TEXT NOT NULL DEFAULT '',
        accent TEXT NOT NULL DEFAULT '美',
        definitions TEXT NOT NULL DEFAULT '[]',
        examples TEXT NOT NULL DEFAULT '[]',
        mnemonic TEXT NOT NULL DEFAULT '',
        forms TEXT NOT NULL DEFAULT '[]',
        tags TEXT NOT NULL DEFAULT '[]',
        audio_path TEXT,
        selected INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        UNIQUE(deck_id, spelling)
      )
    ''');
    await raw.execute('''
      CREATE TABLE review_states (
        word_id INTEGER PRIMARY KEY,
        state INTEGER NOT NULL DEFAULT 1,
        step INTEGER,
        stability REAL,
        s_short REAL,
        difficulty REAL,
        due INTEGER NOT NULL,
        last_review INTEGER,
        reps INTEGER NOT NULL DEFAULT 0,
        lapses INTEGER NOT NULL DEFAULT 0,
        consolidation_step INTEGER NOT NULL DEFAULT 0,
        consolidation_target INTEGER NOT NULL DEFAULT 0,
        consolidation_day TEXT,
        consolidation_order INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
    await raw.execute('''
      CREATE TABLE revlog (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word_id INTEGER NOT NULL,
        rating INTEGER NOT NULL,
        state INTEGER NOT NULL,
        due INTEGER,
        stability REAL,
        s_short REAL,
        difficulty REAL,
        elapsed_ms INTEGER NOT NULL DEFAULT 0,
        review_ms INTEGER NOT NULL DEFAULT 0,
        is_consolidation INTEGER NOT NULL DEFAULT 0,
        reviewed_at INTEGER NOT NULL
      )
    ''');
    await raw.execute(
      'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    final deckId = await raw.insert('decks', {
      'name': '旧版词书',
      'total': 1,
      'created_at': now,
    });
    await raw.insert('words', {
      'deck_id': deckId,
      'spelling': 'resilient',
      'phonetic': '/rɪˈzɪliənt/',
      'definitions': jsonEncode([
        {'partOfSpeech': 'adj.', 'meaning': '有韧性的'},
      ]),
      'examples': '[]',
      'mnemonic': 're(再) + sil(跳) -> 弹回来',
      'forms': '[]',
      'tags': '[]',
      'selected': 1,
      'created_at': now,
    });

    // Run upgrade twice to guarantee idempotency
    await AppDatabase.upgradeSchema(raw, 3, 4);
    await AppDatabase.upgradeSchema(raw, 3, 4);

    final rows = await raw.query('words');
    expect(rows.length, 1);
    final word = Word.fromDbMap(rows.first);
    expect(word.spelling, 'resilient');
    expect(word.mnemonic, 're(再) + sil(跳) -> 弹回来');
    expect(word.mnemonicTag, '');
    expect(word.mnemonicCustom, isFalse);

    await raw.close();
  });

  test('Multi-deck switch, rename, delete, global search & difficult queue', () async {
    final raw = InMemorySqfliteDatabase.open();
    await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
    final db = AppDatabase.forTesting(raw);
    final libRepo = LibraryRepository(database: db);
    final revRepo = ReviewRepository(database: db);

    final d1 = await libRepo.createDeck('核心四级');
    final d2 = await libRepo.createDeck('雅思高频');

    await libRepo.importWords(
      [_word('apple', '苹果'), _word('application', '应用；申请')],
      deckId: d1,
      autoSelectFirst: true,
    );
    await libRepo.importWords(
      [_word('ephemeral', '短暂的；瞬息的'), _word('serene', '宁静的')],
      deckId: d2,
      autoSelectFirst: true,
    );

    // Rename deck 2
    await libRepo.renameDeck(d2, '雅思核心');
    final snapAll = await libRepo.loadSnapshot(activeDeckId: null);
    expect(snapAll.decks.length, 2);
    expect(snapAll.total, 4);
    expect(snapAll.decks.last.name, '雅思核心');

    // Deck-scoped review queue only returns active deck's words
    final q2 = await revRepo.loadQueue(limit: 20, deckId: d2);
    expect(q2.map((e) => e.word.spelling).toSet(), {'ephemeral', 'serene'});

    // Global search: prefix match ranks ahead of substring & Chinese match works
    final enHits = await libRepo.searchWords('app');
    expect(enHits.map((h) => h.word.spelling).toList(), [
      'apple',
      'application',
    ]);
    final zhHits = await libRepo.searchWords('短暂');
    expect(zhHits.length, 1);
    expect(zhHits.first.word.spelling, 'ephemeral');

    // Simulate difficult words (1 via lapses > 0, 1 via difficulty >= 7.0)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final ephemeralId = zhHits.first.word.id;
    final appleId = enHits.first.word.id;
    await raw.insert('review_states', {
      'word_id': ephemeralId,
      'state': 2,
      'stability': 2.0,
      's_short': 1.6,
      'difficulty': 5.5,
      'due': nowMs + 86400000,
      'last_review': nowMs,
      'reps': 3,
      'lapses': 2,
      'updated_at': nowMs,
    });
    await raw.insert('review_states', {
      'word_id': appleId,
      'state': 2,
      'stability': 1.5,
      's_short': 1.2,
      'difficulty': 7.8,
      'due': nowMs + 86400000,
      'last_review': nowMs,
      'reps': 2,
      'lapses': 0,
      'updated_at': nowMs,
    });

    expect(await libRepo.countDifficultWords(), 2);
    expect(await libRepo.countDifficultWords(deckId: d2), 1);

    final diffQueue = await revRepo.loadDifficultQueue();
    expect(diffQueue.map((e) => e.word.spelling).toList(), [
      'ephemeral',
      'apple',
    ]);

    // Rate a difficult word -> syncs revlog & review_states cleanly
    await revRepo.rate(
      item: diffQueue.first,
      rating: FsrsRating.good,
      reviewMs: 1200,
      desiredRetention: 0.90,
      consolidationRounds: 3,
    );
    final revlogCount = await raw.rawQuery('SELECT COUNT(*) AS c FROM revlog');
    expect((revlogCount.first['c'] as num).toInt(), 1);

    // Edit mnemonic & verify backup export/restore preserves custom mnemonic
    await libRepo.updateWordMnemonic(
      wordId: ephemeralId,
      mnemonic: 'e(出) + phemer(天) -> 朝生暮死',
      mnemonicTag: '词根',
    );
    final backupBytes = await BackupService(database: db).exportJson();
    final decoded = jsonDecode(utf8.decode(backupBytes)) as Map<String, dynamic>;
    expect(decoded['version'], 4);

    // Delete deck 1 -> deck 2 stays intact
    await libRepo.deleteDeck(d1);
    final remainingDecks = await libRepo.listDecks();
    expect(remainingDecks.length, 1);
    expect(remainingDecks.first.id, d2);
    expect(remainingDecks.first.total, 2);

    // Restore full v3 backup -> both decks and custom mnemonic restored
    await BackupService(database: db).restore(backupBytes);
    final restoredHits = await libRepo.searchWords('ephemeral');
    expect(restoredHits.length, 1);
    expect(restoredHits.first.word.mnemonicTag, '词根');
    expect(restoredHits.first.word.mnemonicCustom, isTrue);
    expect(
      restoredHits.first.word.mnemonic,
      'e(出) + phemer(天) -> 朝生暮死',
    );

    // Also verify v2 legacy backup (without mnemonic_tag/mnemonic_custom) restores safely
    final legacyMap = Map<String, dynamic>.from(decoded)..['version'] = 2;
    for (final w in (legacyMap['words'] as List)) {
      (w as Map).remove('mnemonic_tag');
      w.remove('mnemonic_custom');
    }
    final legacyBytes = Uint8List.fromList(utf8.encode(jsonEncode(legacyMap)));
    final legacyResult = await BackupService(database: db).restore(legacyBytes);
    expect(legacyResult.words, 4);

    await db.close();
  });
}
