import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:momo/core/theme/momo_theme.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/import/enrich_service.dart';
import 'package:momo/data/import/import_models.dart';
import 'package:momo/data/models/word.dart';
import 'package:momo/data/repositories/library_repository.dart';
import 'package:momo/data/repositories/profile_stats_repository.dart';
import 'package:momo/features/profile/study_heatmap_card.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  group('ProfileStatsRepository real revlog & streak aggregation', () {
    test('computes pending-today streak, longest streak, mastered words, and daily heatmap', () async {
      final raw = InMemorySqfliteDatabase.open();
      await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
      final db = AppDatabase.forTesting(raw);
      final lib = LibraryRepository(database: db);
      final statsRepo = ProfileStatsRepository(database: db);

      final deckId = await lib.createDeck('测试词书');
      await lib.importWords(
        const [
          Word(
            id: 0,
            spelling: 'alpha',
            phonetic: '',
            definitions: [WordDefinition(partOfSpeech: 'n.', meaning: '阿尔法')],
            examples: [],
            mnemonic: '',
            forms: [],
          ),
          Word(
            id: 0,
            spelling: 'beta',
            phonetic: '',
            definitions: [WordDefinition(partOfSpeech: 'n.', meaning: '贝塔')],
            examples: [],
            mnemonic: '',
            forms: [],
          ),
        ],
        deckId: deckId,
      );
      final words = await raw.query('words', orderBy: 'id ASC');
      final w1 = (words[0]['id'] as num).toInt();
      final w2 = (words[1]['id'] as num).toInt();

      // Anchor clock: 2026-12-01 15:00 local
      final anchor = DateTime(2026, 12, 1, 15, 0);

      Future<void> addLog(DateTime localTime, int durationMs) async {
        await raw.insert('revlog', {
          'word_id': w1,
          'rating': 3,
          'state': 2,
          'due': localTime.add(const Duration(days: 5)).millisecondsSinceEpoch,
          'stability': 10.0,
          's_short': 8.0,
          'difficulty': 5.0,
          'elapsed_ms': 86400000,
          'review_ms': durationMs,
          'is_consolidation': 0,
          'reviewed_at': localTime.millisecondsSinceEpoch,
        });
      }

      // Historical 4-day streak: Nov 10..13
      for (var d = 10; d <= 13; d++) {
        await addLog(DateTime(2026, 11, d, 10, 0), 120000);
      }
      // Recent 2-day streak ending yesterday (Nov 29, Nov 30) — NOT studied today yet
      await addLog(DateTime(2026, 11, 29, 9, 0), 180000);
      await addLog(DateTime(2026, 11, 30, 9, 0), 240000);
      await addLog(DateTime(2026, 11, 30, 21, 0), 60000);

      // w1 mastered (S_long=45, S_short=36 -> S_90 >= 30), w2 still fragile
      await raw.insert('review_states', {
        'word_id': w1,
        'state': 2,
        'stability': 45.0,
        's_short': 36.0,
        'difficulty': 4.0,
        'due': anchor.add(const Duration(days: 30)).millisecondsSinceEpoch,
        'last_review': anchor.millisecondsSinceEpoch,
        'reps': 8,
        'lapses': 0,
        'updated_at': anchor.millisecondsSinceEpoch,
      });
      await raw.insert('review_states', {
        'word_id': w2,
        'state': 2,
        'stability': 3.0,
        's_short': 2.4,
        'difficulty': 6.0,
        'due': anchor.add(const Duration(days: 2)).millisecondsSinceEpoch,
        'last_review': anchor.millisecondsSinceEpoch,
        'reps': 2,
        'lapses': 0,
        'updated_at': anchor.millisecondsSinceEpoch,
      });

      final beforeToday = await statsRepo.load(now: anchor);
      expect(beforeToday.studiedToday, isFalse);
      expect(beforeToday.currentStreak, 2);
      expect(beforeToday.longestStreak, 4);
      expect(beforeToday.totalStudyDays, 6);
      expect(beforeToday.totalReviews, 7);
      expect(beforeToday.masteredWords, 1);
      expect(beforeToday.totalStudyMs, 960000);
      expect(beforeToday.dailyActivity['2026-11-30']?.reviewCount, 2);
      expect(beforeToday.dailyActivity['2026-11-30']?.minutes, 5);

      // Complete 1 review today -> streak advances immediately to 3 & studiedToday=true
      await addLog(DateTime(2026, 12, 1, 14, 30), 120000);
      final afterToday = await statsRepo.load(now: anchor);
      expect(afterToday.studiedToday, isTrue);
      expect(afterToday.currentStreak, 3);
      expect(afterToday.totalStudyDays, 7);
      expect(afterToday.totalReviews, 8);

      await db.close();
    });

    testWidgets('StudyHeatmapCard renders in dark and light themes without overflow', (
      tester,
    ) async {
      final anchor = DateTime(2026, 12, 1);
      const snapshot = ProfileStatsSnapshot(
        currentStreak: 3,
        studiedToday: true,
        longestStreak: 12,
        totalStudyDays: 20,
        totalReviews: 320,
        masteredWords: 48,
        totalStudyMs: 5400000,
        dailyActivity: {
          '2026-12-01': ProfileDayActivity(
            dayKey: '2026-12-01',
            year: 2026,
            month: 12,
            day: 1,
            reviewCount: 42,
            durationMs: 720000,
          ),
        },
        maxDailyReviews: 42,
      );

      for (final theme in [MomoTheme.dark(), MomoTheme.light()]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: StudyHeatmapCard(snapshot: snapshot, now: anchor),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('学习热力图'), findsOneWidget);
      }
    });
  });

  group('EnrichService offline dictionary merger', () {
    test('fillEmptyOnly protects user custom mnemonics and fills blanks + audio', () async {
      final raw = InMemorySqfliteDatabase.open();
      await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
      final db = AppDatabase.forTesting(raw);
      final lib = LibraryRepository(database: db);
      final enrich = EnrichService(database: db);

      final deckId = await lib.createDeck('裸词表');
      await lib.importWords(
        const [
          Word(
            id: 0,
            spelling: 'ephemeral',
            phonetic: '',
            definitions: [WordDefinition(partOfSpeech: '', meaning: '（暂无释义）')],
            examples: [],
            mnemonic: '',
            forms: [],
          ),
          Word(
            id: 0,
            spelling: 'serene',
            phonetic: '/səˈriːn/',
            definitions: [WordDefinition(partOfSpeech: 'adj.', meaning: '宁静的')],
            examples: [],
            mnemonic: '',
            forms: [],
          ),
        ],
        deckId: deckId,
      );

      // User manually writes a custom mnemonic for "serene"
      final sereneHit = (await lib.searchWords('serene')).first;
      await lib.updateWordMnemonic(
        wordId: sereneHit.word.id,
        mnemonic: '我自己的手写助记',
        mnemonicTag: '笔记',
      );

      const sourceDict = [
        Word(
          id: 0,
          spelling: '  Ephemeral ',
          phonetic: '/ɪˈfemərəl/',
          definitions: [WordDefinition(partOfSpeech: 'adj.', meaning: '短暂的')],
          examples: [
            WordExample(en: 'Fame is ephemeral.', zh: '名声转瞬即逝。'),
          ],
          mnemonic: 'e(出) + phemer(天) -> 朝生暮死',
          forms: ['ephemerally'],
          audioPath: 'ephemeral.mp3',
        ),
        Word(
          id: 0,
          spelling: 'SERENE',
          phonetic: '/new_phonetic/',
          definitions: [WordDefinition(partOfSpeech: 'adj.', meaning: '新释义')],
          examples: [WordExample(en: 'A serene lake.', zh: '宁静的湖泊。')],
          mnemonic: '词典自带助记（不应覆盖手写）',
          forms: ['serenity'],
        ),
      ];

      final res = await enrich.enrichFromWords(
        sourceWords: sourceDict,
        targetFields: const {
          ImportField.phonetic,
          ImportField.definition,
          ImportField.example,
          ImportField.mnemonic,
          ImportField.forms,
          ImportField.audio,
        },
        strategy: EnrichStrategy.fillEmptyOnly,
        mediaPaths: const {'ephemeral.mp3': '/app/media/ephemeral.mp3'},
      );

      expect(res.matchedWords, 2);
      expect(res.updatedWords, 2);
      expect(res.enrichedPhonetics, 1); // serene kept existing phonetic
      expect(res.enrichedDefinitions, 1); // placeholder replaced on ephemeral
      expect(res.enrichedExamples, 2);
      expect(res.enrichedMnemonics, 1); // serene custom mnemonic protected
      expect(res.enrichedForms, 2);
      expect(res.enrichedAudio, 1);
      expect(res.protectedCustomMnemonics, 1);

      final updatedEphemeral = (await lib.searchWords('ephemeral')).first.word;
      expect(updatedEphemeral.phonetic, '/ɪˈfemərəl/');
      expect(updatedEphemeral.primaryMeaning, '短暂的');
      expect(updatedEphemeral.mnemonic, 'e(出) + phemer(天) -> 朝生暮死');
      expect(updatedEphemeral.audioPath, '/app/media/ephemeral.mp3');

      final updatedSerene = (await lib.searchWords('serene')).first.word;
      expect(updatedSerene.phonetic, '/səˈriːn/');
      expect(updatedSerene.mnemonic, '我自己的手写助记');
      expect(updatedSerene.mnemonicCustom, isTrue);
      expect(updatedSerene.examples.length, 1);

      // Now test overwriteSelected strategy on phonetic only
      final overwriteRes = await enrich.enrichFromWords(
        sourceWords: sourceDict,
        targetFields: const {ImportField.phonetic},
        strategy: EnrichStrategy.overwriteSelected,
      );
      expect(overwriteRes.enrichedPhonetics, 1); // only serene differed
      final overwrittenSerene = (await lib.searchWords('serene')).first.word;
      expect(overwrittenSerene.phonetic, '/new_phonetic/');
      // Unmapped mnemonic stays untouched
      expect(overwrittenSerene.mnemonic, '我自己的手写助记');

      await db.close();
    });
  });
}
