import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:momo/core/providers/app_providers.dart';
import 'package:momo/core/theme/momo_theme.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/models/word.dart';
import 'package:momo/data/repositories/review_repository.dart';
import 'package:momo/data/repositories/settings_repository.dart';
import 'package:momo/data/seed/sample_words.dart';
import 'package:momo/features/review/review_page.dart';
import 'package:momo/features/review/spelling_diff.dart';

import 'helpers/in_memory_sqflite.dart';

Future<AppDatabase> _openSeededDb() async {
  final raw = InMemorySqfliteDatabase.open();
  await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
  final db = AppDatabase.forTesting(raw);
  final now = DateTime.now().millisecondsSinceEpoch;
  final deckId = await raw.insert('decks', {
    'name': '核心英语 3000',
    'total': 3,
    'created_at': now,
  });
  for (var i = 0; i < 3; i++) {
    await raw.insert(
      'words',
      sampleWords[i].toDbMap(deckId: deckId, selected: true, createdAt: now + i),
    );
  }
  return db;
}

void main() {
  group('MemoryMode settings persistence', () {
    test('persists and reloads all 4 memory modes in SQLite settings', () async {
      final raw = InMemorySqfliteDatabase.open();
      await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
      final db = AppDatabase.forTesting(raw);
      final repo = SettingsRepository(database: db);

      for (final mode in MemoryMode.values) {
        await repo.save(AppSettings(memoryMode: mode));
        final loaded = await repo.load();
        expect(loaded.memoryMode, mode);
      }

      expect(MemoryMode.fromKey('invalid_mode'), MemoryMode.enToZh);
      await db.close();
    });
  });

  group('Spelling evaluation & sentence masking', () {
    test('exact match ignores leading/trailing whitespace and casing', () {
      final result = evaluateSpelling('  Ephemeral ', 'ephemeral');
      expect(result.isCorrect, isTrue);
      expect(
        result.inputCells.every((c) => c.status == SpellingCharStatus.correct),
        isTrue,
      );
    });

    test('highlights wrong, extra, and missing characters accurately', () {
      final wrong = evaluateSpelling('efemeral', 'ephemeral');
      expect(wrong.isCorrect, isFalse);
      expect(
        wrong.inputCells.any((c) => c.status == SpellingCharStatus.wrong),
        isTrue,
      );
      expect(
        wrong.targetCells.any((c) => c.status == SpellingCharStatus.missing),
        isTrue,
      );

      final extra = evaluateSpelling('ephemerall', 'ephemeral');
      expect(extra.isCorrect, isFalse);
      expect(
        extra.inputCells.any((c) => c.status == SpellingCharStatus.extra),
        isTrue,
      );
      expect(
        extra.inputCells
            .where((c) => c.status == SpellingCharStatus.correct)
            .length,
        9,
      );
    });

    test('maskWordInSentence blanks exact and inflected target words', () {
      expect(
        maskWordInSentence('Fame in pop culture is often ephemeral.', 'ephemeral'),
        'Fame in pop culture is often ______.',
      );
      expect(
        maskWordInSentence('She serenely handled the crisis.', 'serene'),
        'She ______ handled the crisis.',
      );
      expect(
        maskWordInSentence('Unrelated sentence without target.', 'ephemeral'),
        'Unrelated sentence without target.',
      );
    });

    test('WordExample preserves optional audioPath losslessly', () {
      const plain = WordExample(en: 'Hello world.', zh: '你好世界。');
      expect(plain.toJson().containsKey('audioPath'), isFalse);
      expect(WordExample.fromJson(plain.toJson()).audioPath, isNull);

      const withAudio = WordExample(
        en: 'Hello world.',
        zh: '你好世界。',
        audioPath: '/data/audio/ex1.mp3',
      );
      final decoded = WordExample.fromJson(withAudio.toJson());
      expect(decoded.audioPath, '/data/audio/ex1.mp3');
    });
  });

  group('ReviewPage 4 study modes & keyboard safety', () {
    testWidgets('switches across all 4 modes cleanly and avoids keyboard overflow', (
      tester,
    ) async {
      final db = await _openSeededDb();
      final repo = ReviewRepository(database: db);
      late WidgetRef capturedRef;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialSettingsProvider.overrideWithValue(
              const AppSettings(
                memoryMode: MemoryMode.zhToEn,
                autoPronounce: false,
                haptics: false,
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return MaterialApp(
                theme: MomoTheme.dark(),
                home: Scaffold(body: ReviewPage(repository: repo)),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Mode 2: 中英 hides English spelling on front and masks example sentence
      expect(find.text('中英回忆'), findsOneWidget);
      expect(find.text(sampleWords.first.spelling), findsNothing);

      // Switch to Mode 3: 听音
      capturedRef
          .read(appSettingsProvider.notifier)
          .setMemoryMode(MemoryMode.listening);
      await tester.pumpAndSettle();
      expect(find.text('0.75x 慢速'), findsOneWidget);
      expect(find.text('请听音回忆拼写与释义'), findsOneWidget);

      // Switch to Mode 4: 拼写 and simulate a 320px tall soft keyboard
      capturedRef
          .read(appSettingsProvider.notifier)
          .setMemoryMode(MemoryMode.spelling);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            viewInsets: EdgeInsets.only(bottom: 320),
          ),
          child: ProviderScope(
            overrides: [
              initialSettingsProvider.overrideWithValue(
                const AppSettings(
                  memoryMode: MemoryMode.spelling,
                  autoPronounce: false,
                  haptics: false,
                ),
              ),
            ],
            child: MaterialApp(
              theme: MomoTheme.dark(),
              home: Scaffold(
                resizeToAvoidBottomInset: false,
                body: ReviewPage(repository: repo),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('拼写测试'), findsOneWidget);
      // Enter wrong spelling and submit -> diff feedback shown without overflow
      await tester.enterText(find.byType(TextField), 'wrongword');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('原地重拼'), findsOneWidget);
      expect(find.text('展开答案打分'), findsOneWidget);

      // Tap reveal -> answer cards with clickable example audio appear
      await tester.ensureVisible(find.text('展开答案打分'));
      await tester.tap(find.text('展开答案打分'));
      await tester.pumpAndSettle();
      expect(find.text('例句 · 轻点朗读'), findsOneWidget);
      expect(find.text(sampleWords.first.spelling), findsOneWidget);

      await db.close();
    });
  });
}
