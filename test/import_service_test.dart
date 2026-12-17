import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:momo/data/import/import_models.dart';
import 'package:momo/data/import/import_service.dart';

void main() {
  const service = ImportService();

  test('csv preview and parse maps all fields', () async {
    const csvText =
        'word,phonetic,definition,example,mnemonic,forms,tags\n'
        'abandon,/əˈbændən/,"v. 放弃；抛弃","She refused to abandon her dream.|她拒绝放弃梦想。",a + band + on,abandoned|abandoning,CET4\n'
        'candid,/ˈkændɪd/,"adj. 坦率的","To be candid, I disagree.|坦率地说，我不同意。",cand + id,candidly| candor,CET6';
    final preview = await service.buildPreview(
      bytes: Uint8List.fromList(utf8.encode(csvText)),
      fileName: 'sample.csv',
    );

    expect(preview.totalRows, 2);
    expect(preview.headers.first, 'word');
    expect(preview.suggestedMapping[0], ImportField.word);
    expect(preview.suggestedMapping[2], ImportField.definition);

    final words = await service.parseWords(
      bytes: Uint8List.fromList(utf8.encode(csvText)),
      fileName: 'sample.csv',
      preview: preview,
      mapping: preview.suggestedMapping,
    );
    expect(words, hasLength(2));
    expect(words.first.spelling, 'abandon');
    expect(words.first.phonetic, '/əˈbændən/');
    expect(words.first.definitions.first.partOfSpeech, 'v.');
    expect(words.first.examples.first.zh, '她拒绝放弃梦想。');
    expect(words.first.forms, ['abandoned', 'abandoning']);
  });

  test('json array preview is supported', () async {
    const jsonText =
        '[{"word":"thrive","phonetic":"/θraɪv/",'
        '"definition":"v. 茁壮成长","example":"Plants thrive here.|植物在这里茂盛生长。",'
        '"mnemonic":"drive","forms":["thrived","thriving"]}]';
    final preview = await service.buildPreview(
      bytes: Uint8List.fromList(utf8.encode(jsonText)),
      fileName: 'sample.json',
    );

    expect(preview.totalRows, 1);
    expect(preview.suggestedMapping[0], ImportField.word);
    final words = await service.parseWords(
      bytes: Uint8List.fromList(utf8.encode(jsonText)),
      fileName: 'sample.json',
      preview: preview,
      mapping: preview.suggestedMapping,
    );
    expect(words.single.spelling, 'thrive');
    expect(words.single.forms, ['thrived', 'thriving']);
  });
}
