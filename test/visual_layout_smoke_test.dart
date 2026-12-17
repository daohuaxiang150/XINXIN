import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:momo/core/providers/app_providers.dart';
import 'package:momo/core/theme/momo_theme.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/import/import_models.dart';
import 'package:momo/data/repositories/library_repository.dart';
import 'package:momo/data/repositories/profile_stats_repository.dart';
import 'package:momo/data/repositories/review_repository.dart';
import 'package:momo/data/seed/sample_words.dart';
import 'package:momo/features/library/import_mapping_page.dart';
import 'package:momo/features/library/library_page.dart';
import 'package:momo/features/profile/profile_page.dart';
import 'package:momo/features/review/mnemonic_editor_sheet.dart';
import 'package:momo/features/review/review_page.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  testWidgets(
    'all new screens render with zero overflow on 360x640 across dark/light and 3 quality tiers',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final raw = InMemorySqfliteDatabase.open();
      await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
      final db = AppDatabase.forTesting(raw);
      final libRepo = LibraryRepository(database: db);
      final revRepo = ReviewRepository(database: db);
      final deckId = await libRepo.createDeck('核心英语 3000');
      await libRepo.importWords(
        sampleWords.take(4).toList(),
        deckId: deckId,
        autoSelectFirst: true,
      );

      final fakeProfile = ProfileStatsSnapshot(
        currentStreak: 5,
        studiedToday: false,
        longestStreak: 14,
        totalStudyDays: 22,
        totalReviews: 410,
        masteredWords: 36,
        totalStudyMs: 5400000,
        dailyActivity: {
          ProfileStatsSnapshot.localDayKey(
            DateTime.now().subtract(const Duration(days: 1)),
          ): ProfileDayActivity(
            dayKey: ProfileStatsSnapshot.localDayKey(
              DateTime.now().subtract(const Duration(days: 1)),
            ),
            year: DateTime.now().year,
            month: DateTime.now().month,
            day: DateTime.now().day,
            reviewCount: 48,
            durationMs: 780000,
          ),
        },
        maxDailyReviews: 48,
      );

      final snap = await libRepo.loadSnapshot(activeDeckId: deckId);

      for (final themeMode in AppThemeMode.values) {
        for (final quality in RenderQuality.values) {
          final settings = AppSettings(
            themeMode: themeMode,
            renderQuality: quality,
            memoryMode: MemoryMode.listening,
            autoPronounce: false,
            haptics: false,
          );

          // 1. ReviewPage (Listening + top mode capsule)
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                initialSettingsProvider.overrideWithValue(settings),
                librarySnapshotProvider.overrideWith((_) async => snap),
              ],
              child: MaterialApp(
                theme: MomoTheme.light(),
                darkTheme: MomoTheme.dark(),
                themeMode: themeMode.isLight ? ThemeMode.light : ThemeMode.dark,
                home: Scaffold(
                  body: ReviewPage(
                    repository: revRepo,
                    libraryRepository: libRepo,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 2. LibraryPage (Search + Difficult + Multi-deck + Enrich entry)
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                initialSettingsProvider.overrideWithValue(settings),
                librarySnapshotProvider.overrideWith((_) async => snap),
              ],
              child: MaterialApp(
                theme: MomoTheme.light(),
                darkTheme: MomoTheme.dark(),
                themeMode: themeMode.isLight ? ThemeMode.light : ThemeMode.dark,
                home: const Scaffold(body: LibraryPage()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('易错词专项'), findsOneWidget);
          expect(find.text('补全'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 3. ProfilePage (Real pending-today streak + Heatmap + Enrich tool)
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                initialSettingsProvider.overrideWithValue(settings),
                profileStatsProvider.overrideWith((_) async => fakeProfile),
              ],
              child: MaterialApp(
                theme: MomoTheme.light(),
                darkTheme: MomoTheme.dark(),
                themeMode: themeMode.isLight ? ThemeMode.light : ThemeMode.dark,
                home: const Scaffold(body: ProfilePage()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('已连学 5 天 · 今日待打卡'), findsOneWidget);
          expect(find.text('学习热力图'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }

      // 4. ImportMappingPage in Enrich mode
      const preview = ImportPreview(
        format: ImportFormat.csv,
        fileName: 'dict.csv',
        headers: ['word', 'mnemonic', 'example'],
        sampleRows: [
          ['ephemeral', '词根助记', 'Fame is ephemeral.|名声转瞬即逝。'],
        ],
        totalRows: 1,
        columnCount: 3,
        suggestedMapping: {
          0: ImportField.word,
          1: ImportField.mnemonic,
          2: ImportField.example,
        },
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: MaterialApp(
            theme: MomoTheme.light(),
            home: ImportMappingPage(
              preview: preview,
              isEnrichMode: true,
              decks: snap.decks,
              initialDeckId: deckId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('词条补全映射'), findsOneWidget);
      expect(find.text('仅补全空缺'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 5. Mnemonic editor sheet
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: MaterialApp(
            theme: MomoTheme.dark(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showMnemonicEditorSheet(
                    context: context,
                    word: sampleWords.first,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('保存助记'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await db.close();
    },
  );
}
