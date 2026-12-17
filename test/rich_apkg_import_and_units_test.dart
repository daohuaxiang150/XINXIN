import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:momo/core/theme/momo_theme.dart';
import 'package:momo/data/db/app_database.dart';
import 'package:momo/data/import/apkg_rich_parser.dart';
import 'package:momo/data/import/import_models.dart';
import 'package:momo/data/import/import_service.dart';
import 'package:momo/data/models/word.dart';
import 'package:momo/data/repositories/library_repository.dart';
import 'package:momo/features/library/deck_units_page.dart';

import 'helpers/in_memory_sqflite.dart';

void main() {
  group('v1.4 rich HTML Anki parser & dual audio', () {
    test('parses sf-meaning, exam-frequency, and iframe srcdoc etymology', () {
      const sampleHtml = '''
<section class="exam-frequency" data-occurrences="9" data-stars="2.5" data-paper-count="7"></section>
<div class="sf-report">
  <details class="sf-sense">
    <summary class="sf-row">
      <span class="sf-meaning"><span class="sf-pos">adj.</span> 根本的；彻底的</span>
      <span class="sf-count">3 次</span>
    </summary>
  </details>
  <div class="sf-row sf-empty">
    <span class="sf-meaning"><span class="sf-pos">n.</span> 激进分子</span>
    <span class="sf-count">0 次</span>
  </div>
</div>
<section class="etymology-section"><iframe srcdoc="&lt;div class=&quot;treePart etymology_1&quot;&gt;&lt;p class=&quot;part&quot;&gt;&lt;span class=&quot;affixWord&quot;&gt;rad-&lt;/span&gt; &lt;i class=&quot;add&quot;&gt;+&lt;/i&gt; &lt;span class=&quot;affixWord&quot;&gt;-ical&lt;/span&gt;&lt;/p&gt;&lt;/div&gt;&lt;li class=&quot;rootAffixLi&quot;&gt;&lt;span class=&quot;prefix&quot;&gt;词根&lt;/span&gt;&lt;span class=&quot;preCont&quot;&gt;rad-,radic- = root，表示“根”。&lt;/span&gt;&lt;/li&gt;"></iframe></section>
''';
      final parsed = ApkgRichParser.parseDefinition(sampleHtml);
      expect(parsed.frequencyTag, '真题9次·2.5★');
      expect(parsed.definitions.length, 2);
      expect(parsed.definitions[0].partOfSpeech, 'adj.');
      expect(parsed.definitions[0].meaning, '根本的；彻底的');
      expect(parsed.definitions[1].partOfSpeech, 'n.');
      expect(parsed.definitions[1].meaning, '激进分子');
      expect(parsed.etymologyMnemonic, contains('拆解：rad- + -ical'));
      expect(parsed.etymologyMnemonic, contains('词根：rad-,radic- = root'));

      // Also verify `词根记忆` fallback block extraction
      const memoryHtml = '''
<section class="etymology-section"><iframe srcdoc="&lt;div class=&quot;wordSection&quot;&gt;&lt;div class=&quot;sectionHead&quot;&gt;&lt;span class=&quot;title&quot;&gt;词根记忆&lt;/span&gt;&lt;/div&gt;&lt;div class=&quot;sectionCont&quot;&gt;&lt;div class=&quot;sameRoot&quot;&gt;&lt;font&gt;n.&lt;/font&gt;&lt;br&gt;质量,品质,特性&lt;br&gt;Qualified quality and adequate quantity are equally important.&lt;br&gt;合格的质量和足够的数量同等重要.&lt;/div&gt;&lt;/div&gt;&lt;/div&gt;"></iframe></section>
''';
      final memParsed = ApkgRichParser.parseDefinition(memoryHtml);
      expect(memParsed.etymologyMnemonic, contains('n. 质量,品质,特性'));
      expect(
        memParsed.etymologyMnemonic,
        contains('Qualified quality and adequate quantity'),
      );
      expect(memParsed.etymologyMnemonic, contains('合格的质量和足够的数量同等重要'));
    });

    test('parses example-card cleanly and caps at 5 items', () {
      final cards = List.generate(
        8,
        (i) => '''
<li class="example-card">
  <div class="example-heading">
    <span class="index-tag">${i + 1}</span>
    <span class="example-text"><span class="card-chunk">Radical sentence number ${i + 1}.</span></span>
    <a class="sentence-jump"></a>
  </div>
  <span class="example-translation"><span class="translate-tag">翻译</span> 第 ${i + 1} 句中文译文。</span>
  <span class="example-source">2020年考研英语一 ➫ Section II Reading Comprehension ➫ Part C</span>
  <span data-native-example-usage="v1"><span class="exam-usage-labels">阅读正文</span></span>
</li>''',
      ).join('\n');

      final examples = ApkgRichParser.parseExamples(cards, maxCount: 5);
      expect(examples, hasLength(5));
      expect(examples.first.en, 'Radical sentence number 1.');
      expect(examples.first.zh, '第 1 句中文译文。');
      expect(examples.first.source, '2020英一 · 阅读 · Part C · 阅读正文');
      expect(examples.last.en, 'Radical sentence number 5.');
    });

    test('picks 1 best UK and 1 best US audio per word', () {
      const audioHtml = '''
<div class="_r26">
  <audio data-dictionary-source="cambridge" data-dictionary-accent="uk" src="cambridge_uk.mp3"></audio>
  <audio data-dictionary-source="oxford" data-dictionary-accent="uk" src="oxford_uk.mp3"></audio>
  <audio data-dictionary-source="webster" data-dictionary-accent="us" src="webster_us.mp3"></audio>
  <audio data-dictionary-source="oxford" data-dictionary-accent="us" src="oxford_us.mp3"></audio>
</div>
''';
      final refs = ApkgRichParser.parseAudioRefs(audioHtml);
      expect(refs.ukFilename, 'oxford_uk.mp3');
      expect(refs.usFilename, 'oxford_us.mp3');

      const word = Word(
        id: 1,
        spelling: 'radical',
        phonetic: '',
        definitions: [],
        examples: [],
        mnemonic: '',
        forms: [],
        audioUkPath: '/tmp/oxford_uk.mp3',
        audioUsPath: '/tmp/oxford_us.mp3',
      );
      expect(word.audioPathForAccent('英'), '/tmp/oxford_uk.mp3');
      expect(word.audioPathForAccent('美'), '/tmp/oxford_us.mp3');
    });

    test('parses word forms, deck hierarchy, and JSON/Protobuf manifests', () {
      const formsHtml =
          '<dl class="form-row"><dt>复数</dt><dd>radicals</dd></dl>'
          '<dl class="form-row derived-word"><dt>副词</dt><dd>radically</dd></dl>';
      expect(ApkgRichParser.parseWordForms(formsHtml), [
        '复数: radicals',
        '副词: radically',
      ]);

      final h = ApkgRichParser.parseDeckHierarchy(
        fullDeckName: '考研核心词库::01 必考词::Unit 01',
        rootDeckPrefix: '考研核心词库',
        metaText: '必考词 Unit 01 ➫ 3',
        fallbackOrder: 1,
      );
      expect(h.category, '必考词');
      expect(h.unit, 'Unit 01');
      expect(h.unitOrder, 3);

      final jsonManifest = ApkgRichParser.parseMediaManifest(
        Uint8List.fromList(utf8.encode('{"0":"a.mp3","1":"b.mp3"}')),
      );
      expect(jsonManifest['a.mp3'], '0');
      expect(jsonManifest['b.mp3'], '1');
    });
  });

  group('SQLite v4 -> v5 migration & collapsible DeckUnitsPage', () {
    test('v4 -> v5 upgrade is lossless and idempotent', () async {
      final raw = InMemorySqfliteDatabase.open();
      await AppDatabase.createSchema(raw, 4);
      final now = DateTime.now().millisecondsSinceEpoch;
      final deckId = await raw.insert('decks', {
        'name': '旧版 v4 词书',
        'total': 1,
        'created_at': now,
      });
      await raw.insert('words', {
        'deck_id': deckId,
        'spelling': 'radiate',
        'phonetic': '/ˈreɪ.di.eɪt/',
        'definitions': jsonEncode([
          {'partOfSpeech': 'v.', 'meaning': '辐射'},
        ]),
        'examples': '[]',
        'mnemonic': '',
        'mnemonic_tag': '',
        'mnemonic_custom': 0,
        'forms': '[]',
        'tags': '[]',
        'selected': 1,
        'created_at': now,
      });

      await AppDatabase.upgradeSchema(raw, 4, 5);
      await AppDatabase.upgradeSchema(raw, 4, 5);

      final rows = await raw.query('words');
      final word = Word.fromDbMap(rows.first);
      expect(word.spelling, 'radiate');
      expect(word.category, '');
      expect(word.unit, '');
      expect(word.audioUkPath, isNull);
      expect(word.audioUsPath, isNull);
      await raw.close();
    });

    testWidgets(
      'DeckUnitsPage expands/collapses categories and units cleanly',
      (tester) async {
        final raw = InMemorySqfliteDatabase.open();
        await AppDatabase.createSchema(raw, AppDatabase.currentVersion);
        final db = AppDatabase.forTesting(raw);
        final repo = LibraryRepository(database: db);
        final deckId = await repo.createDeck('考研核心词库');

        await repo.importWords(
          const [
            Word(
              id: 0,
              spelling: 'radiate',
              phonetic: '英:/ˈreɪ.di.eɪt/',
              definitions: [WordDefinition(partOfSpeech: 'v.', meaning: '辐射')],
              examples: [],
              mnemonic: '',
              forms: [],
              category: '必考词',
              unit: 'Unit 01',
              unitOrder: 1,
            ),
            Word(
              id: 0,
              spelling: 'radical',
              phonetic: '英:/ˈræd.ɪ.kᵊl/',
              definitions: [
                WordDefinition(partOfSpeech: 'adj.', meaning: '根本的'),
              ],
              examples: [],
              mnemonic: '',
              forms: [],
              category: '必考词',
              unit: 'Unit 02',
              unitOrder: 2,
            ),
            Word(
              id: 0,
              spelling: 'apple',
              phonetic: '/ˈæp.l/',
              definitions: [WordDefinition(partOfSpeech: 'n.', meaning: '苹果')],
              examples: [],
              mnemonic: '',
              forms: [],
              category: '基础词',
              unit: 'Unit 01',
              unitOrder: 3,
            ),
          ],
          deckId: deckId,
        );

        final decks = await repo.listDecks();
        expect(decks.single.categoryCount, 2);
        expect(decks.single.unitCount, 3);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: MomoTheme.dark(),
              home: DeckUnitsPage(deck: decks.single, repository: repo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First category ('必考词') starts expanded, second ('基础词') starts collapsed
        expect(find.text('必考词'), findsOneWidget);
        expect(find.text('基础词'), findsOneWidget);
        expect(find.text('Unit 01'), findsOneWidget);
        expect(find.text('Unit 02'), findsOneWidget);

        // Expand Unit 01 -> shows 'radiate'
        await tester.tap(find.text('Unit 01'));
        await tester.pumpAndSettle();
        expect(find.text('radiate'), findsOneWidget);

        // Collapse '必考词' -> hides Unit 01 and Unit 02
        await tester.tap(find.text('必考词'));
        await tester.pumpAndSettle();
        expect(find.text('Unit 02'), findsNothing);

        // Expand '基础词' -> shows its Unit 01
        await tester.tap(find.text('基础词'));
        await tester.pumpAndSettle();
        expect(find.text('Unit 01'), findsOneWidget);

        expect(tester.takeException(), isNull);
        await db.close();
      },
    );
  });

  group('Optional local rich APKG end-to-end verification', () {
    final localApkgPath = Platform.environment['LOCAL_RICH_APKG_PATH'] ?? '';

    test(
      'parses local rich APKG accurately and extracts valid UK+US MP3 bytes when provided',
      () async {
        if (localApkgPath.isEmpty) return;
        final file = File(localApkgPath);
        if (!file.existsSync()) return;

        final tempDir = await Directory.systemTemp.createTemp('xinxin_apkg_test_');
        addTearDown(() async {
          if (tempDir.existsSync()) {
            await tempDir.delete(recursive: true);
          }
        });

        const service = ImportService();
        final preview = await service.buildPreview(
          sourcePath: localApkgPath,
          fileName: file.uri.pathSegments.last,
          tempRootDirOverride: tempDir.path,
        );

        expect(preview.totalRows, 6531);
        expect(preview.isRichApkg, isTrue);
        expect(preview.categoryCount, 3);
        expect(preview.unitCount, 81);
        expect(preview.hasEmbeddedAudio, isTrue);

        final words = await service.parseWords(
          fileName: preview.fileName,
          preview: preview,
          mapping: preview.suggestedMapping,
          options: const ImportOptions(
            maxExamplesPerWord: 5,
            extractDualAudio: false,
            extractEtymologyMnemonic: true,
          ),
        );

        expect(words.length, 6531);
        final radical = words.firstWhere((w) => w.spelling == 'radical');
        expect(radical.category, '必考词');
        expect(radical.unit, 'Unit 01');
        expect(radical.unitOrder, 3);
        expect(radical.definitions, isNotEmpty);
        expect(radical.definitions.first.partOfSpeech, 'adj.');
        expect(radical.examples.length, 5);
        expect(radical.examples.first.en, isNotEmpty);
        expect(radical.examples.first.zh, isNotEmpty);
        expect(radical.examples.first.source, isNotNull);
        expect(radical.mnemonic, contains('rad- + -ical'));
        expect(radical.mnemonicTag, '词根词源');
        expect(radical.forms, contains('复数: radicals'));
        expect(radical.tags, contains('真题9次·2.5★'));

        // Verify 100% coverage of all 6,334 etymology sections (rootAffixLi + 词根记忆)
        final mnemonicCount = words.where((w) => w.mnemonic.isNotEmpty).length;
        expect(mnemonicCount, 6334);
        final qualityWord = words.firstWhere((w) => w.spelling == 'quality');
        expect(qualityWord.mnemonic, contains('Qualified quality'));
        expect(qualityWord.mnemonicTag, '词根词源');

        // Verify streaming audio extraction for radical's 1 UK + 1 US MP3!
        final extracted = await ApkgRichParser.extractRequestedAudioStreaming(
          apkgPath: localApkgPath,
          requestedFilenames: {
            'dict_oxford_2b00d902a86d53b86da357d5966113c8cd0f91a033bc5e814ab44dd86cff2297.mp3',
            'dict_oxford_d78acde685355ff6ba5ab388beb58092fd7d3c7fd2911275fd36892d33544e28.mp3',
          },
          outputDirPath: '${tempDir.path}/audio',
        );
        expect(extracted.length, 2);
        for (final path in extracted.values) {
          final mp3Bytes = File(path).readAsBytesSync();
          expect(mp3Bytes.length, greaterThan(1000));
          // Must NOT still be zstd compressed!
          expect(ApkgRichParser.isZstdCompressed(mp3Bytes), isFalse);
        }
        await service.cleanup(preview);
      },
      timeout: const Timeout(Duration(seconds: 90)),
    );
  });
}
