import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:momo/core/fsrs/consolidation_scheduler.dart';
import 'package:momo/core/fsrs/fsrs7_engine.dart';
import 'package:momo/data/backup/backup_service.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/models/word.dart';
import 'package:momo/data/repositories/review_repository.dart';
import 'package:momo/data/repositories/stats_repository.dart';

import 'helpers/in_memory_sqflite.dart';

Future<AppDatabase> _createSeededV2Db({int wordCount = 40}) async {
  final rawDb = InMemorySqfliteDatabase.open();
  await AppDatabase.createSchema(rawDb, AppDatabase.currentVersion);
  final now = DateTime.utc(2026, 12, 1, 9, 0).millisecondsSinceEpoch;
  final deckId = await rawDb.insert('decks', {
    'name': '测试词库',
    'total': wordCount,
    'created_at': now,
  });
  for (var i = 1; i <= wordCount; i++) {
    final word = Word(
      id: i,
      spelling: 'word_$i',
      phonetic: '/wɜːrd/',
      definitions: const [WordDefinition(partOfSpeech: 'n.', meaning: '测试词')],
      examples: const [WordExample(en: 'A sample word.', zh: '示例。')],
      mnemonic: '',
      forms: const [],
    );
    await rawDb.insert(
      'words',
      word.toDbMap(deckId: deckId, selected: true, createdAt: now + i),
    );
  }
  return AppDatabase.forTesting(rawDb);
}

void main() {
  group('1. FSRS-7 engine numerical accuracy & dual-stability evolution', () {
    test('uses official 34 default weights and exact first-review init', () {
      expect(Fsrs7Engine.defaultParameters, hasLength(34));
      final engine = Fsrs7Engine(enableFuzzing: false);

      for (final rating in FsrsRating.values) {
        final state = engine.stepState(
          previous: null,
          elapsedDays: 0.0,
          rating: rating,
        );
        final expectedSLong = Fsrs7Engine.defaultParameters[rating.value - 1];
        final expectedSShort = 0.8 * expectedSLong;
        final expectedD = (6.1686 - math.exp(0.6457 * (rating.value - 1)) + 1.0)
            .clamp(1.0, 10.0);

        expect(state.sLong, closeTo(expectedSLong, 1e-9));
        expect(state.sShort, closeTo(expectedSShort, 1e-9));
        expect(state.difficulty, closeTo(expectedD, 1e-9));
      }
    });

    test(
      'same-day fractional reviews evolve S_short without exploding S_long',
      () {
        final engine = Fsrs7Engine(enableFuzzing: false);
        var state = engine.stepState(
          previous: null,
          elapsedDays: 0.0,
          rating: FsrsRating.again,
        );
        final initialSLong = state.sLong;

        // Simulate 3 rapid same-day consolidation passes spaced 3 minutes apart.
        const threeMinDays = 180.0 / 86400.0;
        for (var i = 0; i < 3; i++) {
          state = engine.stepState(
            previous: state,
            elapsedDays: threeMinDays,
            rating: FsrsRating.good,
          );
        }

        // Because elapsed time is tiny (3 min), mixed R stays high so S_long
        // grows modestly instead of exploding into weeks.
        expect(state.sLong, greaterThanOrEqualTo(initialSLong));
        expect(state.sLong, lessThan(2.0));
        expect(state.sShort, greaterThan(0.0));
      },
    );

    test(
      'cross-day recall grows S_long significantly and lapse caps S_short <= 0.8 * S_long',
      () {
        final engine = Fsrs7Engine(enableFuzzing: false);
        final s0 = engine.stepState(
          previous: null,
          elapsedDays: 0.0,
          rating: FsrsRating.good,
        );
        final s1 = engine.stepState(
          previous: s0,
          elapsedDays: 4.0,
          rating: FsrsRating.good,
        );
        final s2 = engine.stepState(
          previous: s1,
          elapsedDays: 12.0,
          rating: FsrsRating.good,
        );

        expect(s1.sLong, greaterThan(s0.sLong * 1.5));
        expect(s2.sLong, greaterThan(s1.sLong * 1.5));

        // Now lapse on an easy-to-recall card (high R -> stronger surprise penalty).
        final afterLapse = engine.stepState(
          previous: s2,
          elapsedDays: 3.0,
          rating: FsrsRating.again,
        );
        expect(afterLapse.sLong, lessThan(s2.sLong));
        expect(afterLapse.sShort, lessThanOrEqualTo(0.8 * afterLapse.sLong + 1e-9));
        expect(afterLapse.difficulty, greaterThan(s2.difficulty));
      },
    );

    test('forgetting curve is strictly monotonic and solver inverts accurately', () {
      final engine = Fsrs7Engine(desiredRetention: 0.90, enableFuzzing: false);
      const sLong = 18.5;
      const sShort = 6.2;
      const d = 5.4;

      var prev = engine.forgettingCurveRaw(0.0, sLong, sShort, d);
      expect(prev, closeTo(1.0, 1e-9));
      for (final day in [0.01, 0.25, 1.0, 5.0, 15.0, 45.0, 120.0]) {
        final next = engine.forgettingCurveRaw(day, sLong, sShort, d);
        expect(next, lessThan(prev));
        prev = next;
      }

      for (final target in [0.80, 0.85, 0.90, 0.95, 0.97]) {
        final solvedDays = engine.solveIntervalDays(
          sLong: sLong,
          sShort: sShort,
          difficulty: d,
          targetRetention: target,
        );
        final checkR = engine.forgettingCurveRaw(solvedDays, sLong, sShort, d);
        expect(checkR, closeTo(target, 1e-6));
      }
    });

    test('gentle fuzz only activates > 2.5 days and stays within tight bounds', () {
      final engine = Fsrs7Engine(enableFuzzing: true, random: math.Random(42));
      for (var i = 0; i < 30; i++) {
        expect(engine.scheduleCrossDayInterval(2.0), equals(2));
        expect(engine.scheduleCrossDayInterval(2.5), equals(3));
      }

      final samples = <int>{};
      for (var i = 0; i < 200; i++) {
        final fuzzed = engine.scheduleCrossDayInterval(30.0);
        expect(fuzzed, inInclusiveRange(28, 32));
        samples.add(fuzzed);
      }
      // Must actually spread across multiple neighboring days to prevent clumping.
      expect(samples.length, greaterThanOrEqualTo(3));
    });
  });

  group('2. MoMo-grade stepped consolidation queue rules', () {
    test(
      'Again enters N-round consolidation (N=3), widens gaps, and resets to 1/3 on mid-way Again',
      () {
        final scheduler = ConsolidationScheduler(random: math.Random(7));
        final now = DateTime.utc(2026, 12, 1, 10, 0);

        // First tap Again -> enters 3-round consolidation, gap 3..5.
        final d0 = scheduler.evaluate(
          isNewCard: false,
          currentProgress: ConsolidationProgress.none,
          rating: FsrsRating.again,
          consolidationRounds: 3,
          now: now,
        );
        expect(d0.graduated, isFalse);
        expect(d0.nextProgress.step, 0);
        expect(d0.nextProgress.target, 3);
        expect(d0.reinsertDelay, inInclusiveRange(3, 5));

        // Pass round 1 -> MUST NOT graduate, gap 12..20.
        final d1 = scheduler.evaluate(
          isNewCard: false,
          currentProgress: d0.nextProgress,
          rating: FsrsRating.good,
          consolidationRounds: 3,
          now: now,
        );
        expect(d1.graduated, isFalse);
        expect(d1.nextProgress.step, 1);
        expect(d1.nextProgress.target, 3);
        expect(d1.reinsertDelay, inInclusiveRange(12, 20));

        // Tap Hard during round 2 -> stays at step=1, gap 6..10.
        final dHard = scheduler.evaluate(
          isNewCard: false,
          currentProgress: d1.nextProgress,
          rating: FsrsRating.hard,
          consolidationRounds: 3,
          now: now,
        );
        expect(dHard.graduated, isFalse);
        expect(dHard.nextProgress.step, 1);
        expect(dHard.nextProgress.target, 3);
        expect(dHard.reinsertDelay, inInclusiveRange(6, 10));

        // Tap Again during round 2 -> resets back to step=0, gap 3..5!
        final dReset = scheduler.evaluate(
          isNewCard: false,
          currentProgress: dHard.nextProgress,
          rating: FsrsRating.again,
          consolidationRounds: 3,
          now: now,
        );
        expect(dReset.graduated, isFalse);
        expect(dReset.nextProgress.step, 0);
        expect(dReset.nextProgress.target, 3);
        expect(dReset.reinsertDelay, inInclusiveRange(3, 5));

        // Now pass 3 consecutive Good rounds: 1/3 -> 2/3 -> 3/3 graduate!
        final pass1 = scheduler.evaluate(
          isNewCard: false,
          currentProgress: dReset.nextProgress,
          rating: FsrsRating.good,
          consolidationRounds: 3,
          now: now,
        );
        expect(pass1.graduated, isFalse);
        expect(pass1.nextProgress.step, 1);
        expect(pass1.reinsertDelay, inInclusiveRange(12, 20));

        final pass2 = scheduler.evaluate(
          isNewCard: false,
          currentProgress: pass1.nextProgress,
          rating: FsrsRating.good,
          consolidationRounds: 3,
          now: now,
        );
        expect(pass2.graduated, isFalse);
        expect(pass2.nextProgress.step, 2);
        expect(pass2.reinsertDelay, inInclusiveRange(25, 35));

        final pass3 = scheduler.evaluate(
          isNewCard: false,
          currentProgress: pass2.nextProgress,
          rating: FsrsRating.good,
          consolidationRounds: 3,
          now: now,
        );
        expect(pass3.graduated, isTrue);
        expect(pass3.nextProgress.target, 0);
      },
    );

    test('new word Good requires 1 confirmation round; old word Good graduates directly', () {
      final scheduler = ConsolidationScheduler(random: math.Random(1));
      final now = DateTime.utc(2026, 12, 1, 10, 0);

      final newGood = scheduler.evaluate(
        isNewCard: true,
        currentProgress: ConsolidationProgress.none,
        rating: FsrsRating.good,
        consolidationRounds: 3,
        now: now,
      );
      expect(newGood.graduated, isFalse);
      expect(newGood.nextProgress.target, 1);
      expect(newGood.nextProgress.step, 0);
      expect(newGood.reinsertDelay, inInclusiveRange(12, 20));

      final confirmPass = scheduler.evaluate(
        isNewCard: false,
        currentProgress: newGood.nextProgress,
        rating: FsrsRating.good,
        consolidationRounds: 3,
        now: now,
      );
      expect(confirmPass.graduated, isTrue);

      final oldGood = scheduler.evaluate(
        isNewCard: false,
        currentProgress: ConsolidationProgress.none,
        rating: FsrsRating.good,
        consolidationRounds: 3,
        now: now,
      );
      expect(oldGood.graduated, isTrue);
    });

    test('Easy skips all remaining consolidation rounds immediately', () {
      final scheduler = ConsolidationScheduler(random: math.Random(1));
      final now = DateTime.utc(2026, 12, 1, 10, 0);
      final progress = ConsolidationProgress(
        step: 0,
        target: 3,
        day: ConsolidationScheduler.dayKey(now),
        order: 4,
      );
      final res = scheduler.evaluate(
        isNewCard: false,
        currentProgress: progress,
        rating: FsrsRating.easy,
        consolidationRounds: 3,
        now: now,
      );
      expect(res.graduated, isTrue);
      expect(res.nextProgress.target, 0);
    });

    test('button hints honestly reflect first-encounter and mid-consolidation states', () {
      final engine = Fsrs7Engine(enableFuzzing: false);
      final now = DateTime.utc(2026, 12, 1, 10, 0);
      final newCard = Fsrs7Card(cardId: 1, due: now);

      final firstHints = ConsolidationScheduler.previewHints(
        engine: engine,
        card: newCard,
        currentProgress: ConsolidationProgress.none,
        consolidationRounds: 3,
        now: now,
      );
      expect(firstHints.good, '今日再巩固');
      expect(firstHints.again, startsWith('今日 / '));

      final afterAgain = engine.review(
        newCard,
        FsrsRating.again,
        now: now,
        graduating: false,
      );
      final round1Hints = ConsolidationScheduler.previewHints(
        engine: engine,
        card: afterAgain.card,
        currentProgress: ConsolidationProgress(
          step: 0,
          target: 3,
          day: ConsolidationScheduler.dayKey(now),
          order: 4,
        ),
        consolidationRounds: 3,
        now: now,
      );
      expect(round1Hints.good, '继续巩固 1/3');

      final round2Hints = ConsolidationScheduler.previewHints(
        engine: engine,
        card: afterAgain.card,
        currentProgress: ConsolidationProgress(
          step: 1,
          target: 3,
          day: ConsolidationScheduler.dayKey(now),
          order: 15,
        ),
        consolidationRounds: 3,
        now: now,
      );
      expect(round2Hints.good, '继续巩固 2/3');

      final finalHints = ConsolidationScheduler.previewHints(
        engine: engine,
        card: afterAgain.card,
        currentProgress: ConsolidationProgress(
          step: 2,
          target: 3,
          day: ConsolidationScheduler.dayKey(now),
          order: 30,
        ),
        consolidationRounds: 3,
        now: now,
      );
      expect(finalHints.good, startsWith('完成今日 · '));
    });
  });

  group('3. Kill-and-restore persistence, Undo rollback & v1->v2 lossless migration', () {
    test('persists consolidation progress across simulated app kill and restore', () async {
      final appDb = await _createSeededV2Db(wordCount: 30);
      final now = DateTime.utc(2026, 12, 1, 10, 0);
      final repo1 = ReviewRepository(
        database: appDb,
        random: math.Random(11),
      );

      final queue1 = await repo1.loadQueue(limit: 20, now: now);
      final firstWord = queue1.first;
      expect(firstWord.word.spelling, 'word_1');

      // Tap Again -> enters 3-round consolidation (step=0, target=3, delay 3..5).
      final r1 = await repo1.rate(
        item: firstWord,
        rating: FsrsRating.again,
        reviewMs: 1200,
        desiredRetention: 0.90,
        consolidationRounds: 3,
        now: now,
      );
      expect(r1.decision.graduated, isFalse);
      final savedDelay = r1.decision.reinsertDelay;

      // Simulate reviewing 2 other cards (Easy), then killing the app and reopening.
      final secondCard = queue1[1];
      final thirdCard = queue1[2];
      await repo1.rate(
        item: secondCard,
        rating: FsrsRating.easy,
        reviewMs: 600,
        desiredRetention: 0.90,
        consolidationRounds: 3,
        now: now.add(const Duration(seconds: 30)),
      );
      await repo1.rate(
        item: thirdCard,
        rating: FsrsRating.easy,
        reviewMs: 600,
        desiredRetention: 0.90,
        consolidationRounds: 3,
        now: now.add(const Duration(seconds: 60)),
      );

      // Today graduated count should be 2 across restarts!
      final repo2 = ReviewRepository(
        database: appDb,
        random: math.Random(12),
      );
      expect(
        await repo2.loadTodayGraduatedCount(
          now: now.add(const Duration(minutes: 2)),
        ),
        2,
      );

      final restored = await repo2.loadQueue(
        limit: 20,
        now: now.add(const Duration(minutes: 2)),
      );
      final restoredIndex = restored.indexWhere(
        (item) => item.word.id == firstWord.word.id,
      );
      // Because 2 other reviews occurred after firstWord was pushed back by savedDelay,
      // remaining distance is exactly savedDelay - 2 (no drift on restart!).
      expect(restoredIndex, equals(math.max(0, savedDelay - 2)));
      expect(restored[restoredIndex].consolidation.step, 0);
      expect(restored[restoredIndex].consolidation.target, 3);

      // Complete round 1 -> step becomes 1, kill & restore again -> still in queue with step=1!
      final r2 = await repo2.rate(
        item: restored[restoredIndex],
        rating: FsrsRating.good,
        reviewMs: 900,
        desiredRetention: 0.90,
        consolidationRounds: 3,
        now: now.add(const Duration(minutes: 4)),
      );
      expect(r2.decision.graduated, isFalse);
      expect(r2.decision.nextProgress.step, 1);

      // Stats separates primary ratings from consolidation passes!
      final stats = await StatsRepository(database: appDb).load(
        now: now.add(const Duration(minutes: 5)),
      );
      expect(stats.todayFamiliar, 2); // 2 Easy graduations
      expect(stats.todayForgot, 1); // 1 initial Again
      expect(stats.todayKnown, 0); // Round 1 Good is counted as consolidation, not inflated!
      expect(stats.todayConsolidations, 1);

      final restoredAfterRound1 = await repo2.loadQueue(
        limit: 20,
        now: now.add(const Duration(minutes: 5)),
      );
      final recovered = restoredAfterRound1.firstWhere(
        (item) => item.word.id == firstWord.word.id,
      );
      expect(recovered.consolidation.step, 1);
      expect(recovered.consolidation.target, 3);

      await appDb.close();
    });

    test('inspectCard adapts prediction horizon (14d / 30d / 90d) based on card maturity', () async {
      final appDb = await _createSeededV2Db(wordCount: 3);
      final repo = ReviewRepository(database: appDb);
      final now = DateTime.utc(2026, 12, 1, 10, 0);
      final queue = await repo.loadQueue(limit: 3, now: now);

      // Brand-new -> 14d default, empty curve.
      final newProfile = repo.inspectCard(
        queue[0],
        desiredRetention: 0.90,
        now: now,
      );
      expect(newProfile.isNew, isTrue);
      expect(newProfile.horizonDays, 14);

      // Mature card (S_long = 80d) -> adapts to 90-day horizon!
      final matureItem = ReviewQueueItem(
        word: queue[1].word,
        card: Fsrs7Card(
          cardId: queue[1].word.id,
          state: FsrsCardState.review,
          sLong: 80.0,
          sShort: 64.0,
          difficulty: 4.0,
          due: now.add(const Duration(days: 60)),
          lastReview: now.subtract(const Duration(days: 5)),
        ),
        reps: 8,
        lapses: 0,
      );
      final matureProfile = repo.inspectCard(
        matureItem,
        desiredRetention: 0.90,
        now: now,
      );
      expect(matureProfile.horizonDays, 90);
      expect(matureProfile.curvePoints, hasLength(15));
      expect(matureProfile.curvePoints.first, greaterThan(matureProfile.curvePoints.last));

      await appDb.close();
    });

    test('Undo tracelessly reverts both brand-new cards and existing review cards', () async {
      final appDb = await _createSeededV2Db(wordCount: 10);
      final db = await appDb.database;
      final now = DateTime.utc(2026, 12, 1, 10, 0);
      final repo = ReviewRepository(database: appDb, random: math.Random(5));

      final queue = await repo.loadQueue(limit: 10, now: now);
      final brandNew = queue.first;

      // 1) Rate a brand-new word as Easy, then Undo -> both review_states and revlog disappear.
      final easyRes = await repo.rate(
        item: brandNew,
        rating: FsrsRating.easy,
        reviewMs: 800,
        desiredRetention: 0.90,
        consolidationRounds: 3,
        now: now,
      );
      expect(
        (await db.query('review_states', where: 'word_id = ?', whereArgs: [brandNew.word.id]))
            .length,
        1,
      );
      expect((await db.query('revlog')).length, 1);

      await repo.undo(easyRes.undoEntry);
      expect(
        await db.query('review_states', where: 'word_id = ?', whereArgs: [brandNew.word.id]),
        isEmpty,
      );
      expect(await db.query('revlog'), isEmpty);

      // 2) Rate an existing card, capture exact row, rate again as Again, then Undo ->
      //    exact prior state, stability, s_short, due, lapses, and revlog count restored!
      final reloaded = (await repo.loadQueue(limit: 10, now: now)).first;
      await repo.rate(
        item: reloaded,
        rating: FsrsRating.easy,
        reviewMs: 700,
        desiredRetention: 0.90,
        consolidationRounds: 3,
        now: now,
      );
      final stateBeforeSecond = Map<String, Object?>.from(
        (await db.query('review_states', where: 'word_id = ?', whereArgs: [reloaded.word.id]))
            .single,
      );
      expect((await db.query('revlog')).length, 1);

      final secondRes = await repo.rate(
        item: reloaded,
        rating: FsrsRating.again,
        reviewMs: 1500,
        desiredRetention: 0.90,
        consolidationRounds: 3,
        now: now.add(const Duration(days: 5)),
      );
      expect((await db.query('revlog')).length, 2);

      await repo.undo(secondRes.undoEntry);
      final stateAfterUndo = (await db.query(
        'review_states',
        where: 'word_id = ?',
        whereArgs: [reloaded.word.id],
      ))
          .single;
      expect(stateAfterUndo, equals(stateBeforeSecond));
      expect((await db.query('revlog')).length, 1);

      await appDb.close();
    });

    test('idempotent v1 -> v2 SQLite migration preserves all legacy FSRS-6 data and backfills s_short', () async {
      final rawDb = InMemorySqfliteDatabase.open();
      // Create legacy v1 schema verbatim.
      await rawDb.execute('''
        CREATE TABLE decks (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          total INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL
        )
      ''');
      await rawDb.execute('''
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
          created_at INTEGER NOT NULL
        )
      ''');
      await rawDb.execute('''
        CREATE TABLE review_states (
          word_id INTEGER PRIMARY KEY,
          state INTEGER NOT NULL DEFAULT 1,
          step INTEGER,
          stability REAL,
          difficulty REAL,
          due INTEGER NOT NULL,
          last_review INTEGER,
          reps INTEGER NOT NULL DEFAULT 0,
          lapses INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL
        )
      ''');
      await rawDb.execute('''
        CREATE TABLE revlog (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          word_id INTEGER NOT NULL,
          rating INTEGER NOT NULL,
          state INTEGER NOT NULL,
          due INTEGER,
          stability REAL,
          difficulty REAL,
          elapsed_ms INTEGER NOT NULL DEFAULT 0,
          review_ms INTEGER NOT NULL DEFAULT 0,
          reviewed_at INTEGER NOT NULL
        )
      ''');
      await rawDb.execute(
        'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );

      final t0 = DateTime.utc(2026, 11, 20, 8, 0).millisecondsSinceEpoch;
      final deckId = await rawDb.insert('decks', {
        'name': '旧版词库',
        'total': 1,
        'created_at': t0,
      });
      final wordId = await rawDb.insert('words', {
        'deck_id': deckId,
        'spelling': 'legacy',
        'created_at': t0,
      });
      await rawDb.insert('review_states', {
        'word_id': wordId,
        'state': 2,
        'stability': 15.0,
        'difficulty': 5.2,
        'due': t0,
        'last_review': t0,
        'reps': 4,
        'lapses': 1,
        'updated_at': t0,
      });
      await rawDb.insert('revlog', {
        'word_id': wordId,
        'rating': 3,
        'state': 2,
        'due': t0,
        'stability': 15.0,
        'difficulty': 5.2,
        'elapsed_ms': 86400000 * 3,
        'review_ms': 1000,
        'reviewed_at': t0,
      });

      // Run upgrade twice to verify complete idempotency through v3.
      await AppDatabase.upgradeSchema(rawDb, 1, AppDatabase.currentVersion);
      await AppDatabase.upgradeSchema(rawDb, 1, AppDatabase.currentVersion);

      final indexes = await rawDb.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      );
      final indexNames = {for (final r in indexes) r['name'] as String};
      expect(indexNames, contains('idx_review_states_due'));
      expect(indexNames, contains('idx_words_selected_deck'));
      expect(indexNames, contains('idx_revlog_retention'));

      final row = (await rawDb.query('review_states')).single;
      expect(row['stability'], 15.0);
      expect(row['s_short'], closeTo(12.0, 1e-9)); // 0.8 * 15.0
      expect(row['difficulty'], 5.2);
      expect(row['reps'], 4);
      expect(row['lapses'], 1);
      expect(row['consolidation_step'], 0);
      expect(row['consolidation_target'], 0);

      final logs = await rawDb.query('revlog');
      expect(logs, hasLength(1));
      expect(logs.single['is_consolidation'], 0);

      await rawDb.close();
    });

    test('BackupService restores legacy v1 JSON cleanly and StatsRepository computes True Retention', () async {
      final appDb = await _createSeededV2Db(wordCount: 2);
      final backupService = BackupService(database: appDb);

      final t0 = DateTime.utc(2026, 11, 25, 9, 0).millisecondsSinceEpoch;
      final t1 = DateTime.utc(2026, 11, 30, 9, 0).millisecondsSinceEpoch;
      final v1Json = jsonEncode({
        'app': 'momo',
        'version': 1,
        'exportedAt': '2026-11-30T09:00:00Z',
        'decks': [
          {'id': 1, 'name': '旧备份词书', 'total': 2, 'created_at': t0},
        ],
        'words': [
          {'id': 1, 'deck_id': 1, 'spelling': 'alpha', 'selected': 1, 'created_at': t0},
          {'id': 2, 'deck_id': 1, 'spelling': 'beta', 'selected': 1, 'created_at': t0},
        ],
        'reviewStates': [
          {
            'word_id': 1,
            'state': 2,
            'stability': 10.0,
            'difficulty': 4.8,
            'due': t1,
            'last_review': t0,
            'reps': 3,
            'lapses': 0,
            'updated_at': t0,
          },
        ],
        'revlog': [
          // Cross-day recall (Good) -> passed
          {
            'id': 1,
            'word_id': 1,
            'rating': 3,
            'state': 2,
            'due': t1,
            'stability': 10.0,
            'difficulty': 4.8,
            'elapsed_ms': 86400000 * 2,
            'review_ms': 1200,
            'reviewed_at': t1,
          },
          // Cross-day lapse (Again) -> failed
          {
            'id': 2,
            'word_id': 1,
            'rating': 1,
            'state': 3,
            'due': t1,
            'stability': 3.0,
            'difficulty': 6.0,
            'elapsed_ms': 86400000 * 4,
            'review_ms': 1500,
            'reviewed_at': t1 + 1000,
          },
          // First-seen review (elapsed_ms = 0) -> excluded from True Retention
          {
            'id': 3,
            'word_id': 2,
            'rating': 3,
            'state': 1,
            'due': t1,
            'stability': 3.9,
            'difficulty': 5.0,
            'elapsed_ms': 0,
            'review_ms': 900,
            'reviewed_at': t1 + 2000,
          },
        ],
        'settings': [
          {'key': 'daily_goal', 'value': '25'},
        ],
      });

      final restored = await backupService.restore(
        Uint8List.fromList(utf8.encode(v1Json)),
      );
      expect(restored.words, 2);
      expect(restored.reviewStates, 1);
      expect(restored.revlog, 3);

      final db = await appDb.database;
      final stateRow = (await db.query('review_states')).single;
      expect(stateRow['s_short'], closeTo(8.0, 1e-9));

      final stats = await StatsRepository(database: appDb).load(
        now: DateTime.utc(2026, 12, 1, 9, 0),
      );
      // 1 passed / 2 cross-day reviews = 50%
      expect(stats.crossDayTotal, 2);
      expect(stats.crossDayPassed, 1);
      expect(stats.trueRetention, closeTo(0.5, 1e-9));
      expect(stats.retentionCurve, hasLength(12));
      expect(stats.memoryRetention, inInclusiveRange(0.0, 1.0));

      await appDb.close();
    });
  });
}
