import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../seed/sample_words.dart';

class AppDatabase {
  AppDatabase._();

  /// Testing constructor that wraps an already-open [Database] instance.
  AppDatabase.forTesting(Database database) : _database = database;

  static final AppDatabase instance = AppDatabase._();

  static const int currentVersion = 6;

  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null && existing.isOpen) return existing;
    final opened = await _open();
    _database = opened;
    return opened;
  }

  Future<Database> _open() async {
    final base = await getDatabasesPath();
    return openDatabase(
      path.join(base, 'momo.db'),
      version: currentVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        // Enable Write-Ahead Logging + NORMAL sync for 5x–10x faster review
        // commits on Android flash storage while remaining crash-safe.
        try {
          await db.rawQuery('PRAGMA journal_mode = WAL');
          await db.execute('PRAGMA synchronous = NORMAL');
        } catch (_) {
          // Safely ignore on platforms where WAL is unsupported.
        }
      },
      onCreate: createSchema,
      onUpgrade: upgradeSchema,
    );
  }

  /// Creates the latest schema (v2) for brand-new installations.
  static Future<void> createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE decks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        total INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE words (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        deck_id INTEGER NOT NULL,
        spelling TEXT NOT NULL,
        phonetic TEXT NOT NULL DEFAULT '',
        accent TEXT NOT NULL DEFAULT '美',
        definitions TEXT NOT NULL DEFAULT '[]',
        examples TEXT NOT NULL DEFAULT '[]',
        mnemonic TEXT NOT NULL DEFAULT '',
        mnemonic_tag TEXT NOT NULL DEFAULT '',
        mnemonic_custom INTEGER NOT NULL DEFAULT 0,
        forms TEXT NOT NULL DEFAULT '[]',
        tags TEXT NOT NULL DEFAULT '[]',
        audio_path TEXT,
        audio_uk_path TEXT,
        audio_us_path TEXT,
        category TEXT NOT NULL DEFAULT '',
        unit TEXT NOT NULL DEFAULT '',
        unit_order INTEGER NOT NULL DEFAULT 0,
        selected INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        UNIQUE(deck_id, spelling),
        FOREIGN KEY(deck_id) REFERENCES decks(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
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
        updated_at INTEGER NOT NULL,
        FOREIGN KEY(word_id) REFERENCES words(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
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
        reviewed_at INTEGER NOT NULL,
        FOREIGN KEY(word_id) REFERENCES words(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_revlog_reviewed_at ON revlog(reviewed_at)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_revlog_retention '
      'ON revlog(is_consolidation, elapsed_ms)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_review_states_due ON review_states(due)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_words_selected_deck ON words(selected, deck_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_words_deck_selected ON words(deck_id, selected)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_words_deck_category_unit '
      'ON words(deck_id, category, unit, unit_order)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_words_spelling_nocase ON words(spelling COLLATE NOCASE)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_review_states_difficult ON review_states(lapses, difficulty)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_review_states_consolidation '
      'ON review_states(consolidation_day, consolidation_target, consolidation_order)',
    );
    await db.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE ai_articles (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        style TEXT NOT NULL DEFAULT '',
        custom_topic TEXT NOT NULL DEFAULT '',
        length TEXT NOT NULL DEFAULT 'short',
        source TEXT NOT NULL DEFAULT 'today_focus',
        target_words TEXT NOT NULL DEFAULT '[]',
        covered_words TEXT NOT NULL DEFAULT '[]',
        paragraphs TEXT NOT NULL DEFAULT '[]',
        model TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ai_articles_created '
      'ON ai_articles(created_at DESC)',
    );
    await db.execute('''
      CREATE TABLE ai_word_cache (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word_id INTEGER NOT NULL,
        kind TEXT NOT NULL,
        input_hash TEXT NOT NULL DEFAULT '',
        content TEXT NOT NULL,
        model TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(word_id, kind, input_hash),
        FOREIGN KEY(word_id) REFERENCES words(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ai_word_cache_lookup '
      'ON ai_word_cache(word_id, kind)',
    );
  }

  /// Idempotent, lossless schema migration that preserves all user decks,
  /// words, FSRS review states, and review logs.
  static Future<void> upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _addColumnIfMissing(db, 'review_states', 's_short', 'REAL');
      await _addColumnIfMissing(
        db,
        'review_states',
        'consolidation_step',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'review_states',
        'consolidation_target',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await _addColumnIfMissing(
        db,
        'review_states',
        'consolidation_day',
        'TEXT',
      );
      await _addColumnIfMissing(
        db,
        'review_states',
        'consolidation_order',
        'INTEGER NOT NULL DEFAULT 0',
      );

      await _addColumnIfMissing(db, 'revlog', 's_short', 'REAL');
      await _addColumnIfMissing(
        db,
        'revlog',
        'is_consolidation',
        'INTEGER NOT NULL DEFAULT 0',
      );

      // Losslessly initialize FSRS-7 s_short from existing FSRS-6 stability
      // using the official FSRS-7 ratio: S_short,0 = 0.8 * S_long,0.
      await db.execute('''
        UPDATE review_states
        SET s_short = stability * 0.8
        WHERE s_short IS NULL AND stability IS NOT NULL
      ''');

      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_review_states_consolidation '
        'ON review_states(consolidation_day, consolidation_target, consolidation_order)',
      );
    }

    if (oldVersion < 3) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_revlog_retention '
        'ON revlog(is_consolidation, elapsed_ms)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_review_states_due ON review_states(due)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_words_selected_deck ON words(selected, deck_id)',
      );
    }

    if (oldVersion < 4) {
      await _addColumnIfMissing(
        db,
        'words',
        'mnemonic_tag',
        "TEXT NOT NULL DEFAULT ''",
      );
      await _addColumnIfMissing(
        db,
        'words',
        'mnemonic_custom',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_words_deck_selected ON words(deck_id, selected)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_words_spelling_nocase ON words(spelling COLLATE NOCASE)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_review_states_difficult ON review_states(lapses, difficulty)',
      );
    }

    if (oldVersion < 5) {
      await _addColumnIfMissing(db, 'words', 'audio_uk_path', 'TEXT');
      await _addColumnIfMissing(db, 'words', 'audio_us_path', 'TEXT');
      await _addColumnIfMissing(
        db,
        'words',
        'category',
        "TEXT NOT NULL DEFAULT ''",
      );
      await _addColumnIfMissing(
        db,
        'words',
        'unit',
        "TEXT NOT NULL DEFAULT ''",
      );
      await _addColumnIfMissing(
        db,
        'words',
        'unit_order',
        'INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_words_deck_category_unit '
        'ON words(deck_id, category, unit, unit_order)',
      );
    }

    if (oldVersion < 6) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ai_articles (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          style TEXT NOT NULL DEFAULT '',
          custom_topic TEXT NOT NULL DEFAULT '',
          length TEXT NOT NULL DEFAULT 'short',
          source TEXT NOT NULL DEFAULT 'today_focus',
          target_words TEXT NOT NULL DEFAULT '[]',
          covered_words TEXT NOT NULL DEFAULT '[]',
          paragraphs TEXT NOT NULL DEFAULT '[]',
          model TEXT NOT NULL DEFAULT '',
          created_at INTEGER NOT NULL
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ai_articles_created '
        'ON ai_articles(created_at DESC)',
      );
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ai_word_cache (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          word_id INTEGER NOT NULL,
          kind TEXT NOT NULL,
          input_hash TEXT NOT NULL DEFAULT '',
          content TEXT NOT NULL,
          model TEXT NOT NULL DEFAULT '',
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          UNIQUE(word_id, kind, input_hash),
          FOREIGN KEY(word_id) REFERENCES words(id) ON DELETE CASCADE
        )
      ''');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ai_word_cache_lookup '
        'ON ai_word_cache(word_id, kind)',
      );
    }
  }

  static Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final exists = columns.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> init() async {
    final db = await database;
    final count = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM decks'),
    );
    if ((count ?? 0) > 0) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final deckId = await txn.insert('decks', {
        'name': '核心英语 3000',
        'total': sampleWords.length,
        'created_at': now,
      });
      for (var i = 0; i < sampleWords.length; i++) {
        await txn.insert(
          'words',
          sampleWords[i].toDbMap(
            deckId: deckId,
            selected: i < 10,
            createdAt: now + i,
          ),
        );
      }
    });
  }

  Future<void> close() async {
    final db = _database;
    if (db == null) return;
    await db.close();
    _database = null;
  }
}
