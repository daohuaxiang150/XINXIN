import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../models/word.dart';

class ParsedRichDefinition {
  const ParsedRichDefinition({
    required this.definitions,
    this.etymologyMnemonic = '',
    this.frequencyTag = '',
  });

  final List<WordDefinition> definitions;
  final String etymologyMnemonic;
  final String frequencyTag;
}

class ParsedAudioRefs {
  const ParsedAudioRefs({
    this.ukFilename,
    this.usFilename,
    this.fallbackFilename,
  });

  final String? ukFilename;
  final String? usFilename;
  final String? fallbackFilename;

  bool get isEmpty =>
      ukFilename == null && usFilename == null && fallbackFilename == null;
}

class ParsedDeckHierarchy {
  const ParsedDeckHierarchy({
    this.category = '',
    this.unit = '',
    this.unitOrder = 0,
  });

  final String category;
  final String unit;
  final int unitOrder;
}

/// Structured parser for rich HTML Anki packages
/// and modern Anki `collection.anki21b` zstd + Protobuf media manifests.
class ApkgRichParser {
  ApkgRichParser._();

  static const int _zstdMagic0 = 0x28;
  static const int _zstdMagic1 = 0xB5;
  static const int _zstdMagic2 = 0x2F;
  static const int _zstdMagic3 = 0xFD;

  static bool isZstdCompressed(List<int> bytes) {
    return bytes.length >= 4 &&
        bytes[0] == _zstdMagic0 &&
        bytes[1] == _zstdMagic1 &&
        bytes[2] == _zstdMagic2 &&
        bytes[3] == _zstdMagic3;
  }

  static Uint8List decompressIfZstd(Uint8List bytes) {
    if (!isZstdCompressed(bytes)) return bytes;
    return ZstdDecoder().decodeBytes(bytes);
  }

  /// Decodes either legacy JSON `media` manifest or modern Anki21b
  /// zstd-compressed Protobuf `MediaEntries` manifest into a map of
  /// `originalFileName -> zipEntryName` (e.g. `"dict_oxford_xxx.mp3" -> "16"`).
  static Map<String, String> parseMediaManifest(Uint8List rawBytes) {
    if (rawBytes.isEmpty) return const {};
    final data = decompressIfZstd(rawBytes);
    if (data.isEmpty) return const {};

    // Try JSON manifest first (`{"0": "foo.mp3", ...}` or `{"foo.mp3": "0"}`).
    final firstByte = data.first;
    if (firstByte == 0x7B /* '{' */ || firstByte == 0x20 || firstByte == 0x0A) {
      try {
        final decoded = jsonDecode(utf8.decode(data, allowMalformed: true));
        if (decoded is Map) {
          final result = <String, String>{};
          for (final entry in decoded.entries) {
            final k = entry.key.toString();
            final v = entry.value.toString();
            if (RegExp(r'^\d+$').hasMatch(k)) {
              result[v] = k;
            } else {
              result[k] = v;
            }
          }
          if (result.isNotEmpty) return result;
        }
      } catch (_) {
        // Fall through to Protobuf decoding.
      }
    }

    // Protobuf `MediaEntries { repeated MediaEntry entries = 1; }`
    // `MediaEntry { string name = 1; uint32 size = 2; bytes sha1 = 3; }`
    final result = <String, String>{};
    var pos = 0;
    final len = data.length;
    var index = 0;

    (int, int) readVarint(Uint8List buf, int offset) {
      var value = 0;
      var shift = 0;
      var cursor = offset;
      while (cursor < buf.length) {
        final b = buf[cursor++];
        value |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0) return (value, cursor);
        shift += 7;
        if (shift > 63) break;
      }
      return (value, cursor);
    }

    while (pos < len) {
      final (tag, nextPos) = readVarint(data, pos);
      pos = nextPos;
      final fieldNumber = tag >> 3;
      final wireType = tag & 0x07;
      if (wireType == 2) {
        final (length, afterLen) = readVarint(data, pos);
        pos = afterLen;
        if (length < 0 || pos + length > len) break;
        final end = pos + length;
        if (fieldNumber == 1) {
          var subPos = pos;
          String? name;
          while (subPos < end) {
            final (subTag, afterSubTag) = readVarint(data, subPos);
            subPos = afterSubTag;
            final subField = subTag >> 3;
            final subWire = subTag & 0x07;
            if (subWire == 2) {
              final (subLen, afterSubLen) = readVarint(data, subPos);
              subPos = afterSubLen;
              if (subLen < 0 || subPos + subLen > end) break;
              if (subField == 1) {
                name = utf8.decode(
                  data.sublist(subPos, subPos + subLen),
                  allowMalformed: true,
                );
              }
              subPos += subLen;
            } else if (subWire == 0) {
              final (_, afterVal) = readVarint(data, subPos);
              subPos = afterVal;
            } else if (subWire == 5) {
              subPos += 4;
            } else if (subWire == 1) {
              subPos += 8;
            } else {
              break;
            }
          }
          if (name != null && name.isNotEmpty) {
            result[name] = '$index';
          }
          index += 1;
        }
        pos = end;
      } else if (wireType == 0) {
        final (_, afterVal) = readVarint(data, pos);
        pos = afterVal;
      } else if (wireType == 5) {
        pos += 4;
      } else if (wireType == 1) {
        pos += 8;
      } else {
        break;
      }
    }
    return result;
  }

  /// Detects whether a raw Anki note's fields come from a rich structured HTML
  /// dictionary deck.
  static bool isRichHtmlNote(List<String> rawFields) {
    for (final field in rawFields) {
      if (field.contains('class="sf-meaning"') ||
          field.contains('class="exam-frequency"') ||
          field.contains('class="example-card"') ||
          field.contains('data-accent-playback=') ||
          field.contains('class="etymology-section"')) {
        return true;
      }
    }
    return false;
  }

  static final RegExp _examFreqRegex = RegExp(
    r'<section[^>]*class="exam-frequency"[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _occurrencesAttrRegex = RegExp(
    r'data-occurrences="(\d+)"',
  );
  static final RegExp _starsAttrRegex = RegExp(r'data-stars="([0-9.]+)"');
  static final RegExp _sfMeaningRegex = RegExp(
    r'<span[^>]*class="sf-meaning"[^>]*>\s*(?:<span[^>]*class="sf-pos"[^>]*>([\s\S]*?)</span>)?([\s\S]*?)</span>',
    caseSensitive: false,
  );
  static final RegExp _etymologySrcdocRegex = RegExp(
    r'<section[^>]*class="etymology-section"[^>]*>[\s\S]*?srcdoc="([^"]+)"',
    caseSensitive: false,
  );
  static final RegExp _treePartRegex = RegExp(
    r'<div[^>]*class="[^"]*etymology_1[^"]*"[^>]*>[\s\S]*?<p[^>]*class="part"[^>]*>([\s\S]*?)</p>',
    caseSensitive: false,
  );
  static final RegExp _rootAffixLiRegex = RegExp(
    r'<li[^>]*class="rootAffixLi"[^>]*>\s*<span[^>]*class="prefix"[^>]*>([\s\S]*?)</span>\s*<span[^>]*class="preCont"[^>]*>([\s\S]*?)</span>\s*</li>',
    caseSensitive: false,
  );
  static final RegExp _rootMemoryBlockRegex = RegExp(
    r'<span[^>]*class="title"[^>]*>\s*词根记忆\s*</span>[\s\S]*?<div[^>]*class="sameRoot"[^>]*>([\s\S]*?)</div>',
    caseSensitive: false,
  );

  static ParsedRichDefinition parseDefinition(
    String rawHtml, {
    bool extractEtymology = true,
  }) {
    if (rawHtml.isEmpty) {
      return const ParsedRichDefinition(definitions: []);
    }

    // 1. Exam frequency tag
    var frequencyTag = '';
    final freqMatch = _examFreqRegex.firstMatch(rawHtml);
    if (freqMatch != null) {
      final tagHtml = freqMatch.group(0) ?? '';
      final occ = int.tryParse(
        _occurrencesAttrRegex.firstMatch(tagHtml)?.group(1) ?? '',
      );
      final stars = _starsAttrRegex.firstMatch(tagHtml)?.group(1);
      if (occ != null && occ > 0) {
        frequencyTag = (stars != null && stars != '0' && stars != '0.0')
            ? '真题$occ次·$stars★'
            : '真题$occ次';
      }
    }

    // 2. Structured Oxford / Reviewed `sf-meaning` senses
    final definitions = <WordDefinition>[];
    final seen = <String>{};
    for (final match in _sfMeaningRegex.allMatches(rawHtml)) {
      final rawPos = _stripTagsInline(match.group(1) ?? '');
      final pos = _compactPartOfSpeech(rawPos);
      final meaning = _stripTagsInline(match.group(2) ?? '');
      if (meaning.isEmpty) continue;
      final dedupeKey = '$pos|$meaning';
      if (seen.add(dedupeKey)) {
        definitions.add(WordDefinition(partOfSpeech: pos, meaning: meaning));
      }
    }

    // 3. Etymology mnemonic from `<iframe srcdoc="...">`
    var etymologyMnemonic = '';
    if (extractEtymology && rawHtml.contains('etymology-section')) {
      etymologyMnemonic = extractEtymologyMnemonic(rawHtml);
    }

    return ParsedRichDefinition(
      definitions: definitions,
      etymologyMnemonic: etymologyMnemonic,
      frequencyTag: frequencyTag,
    );
  }

  static String _compactPartOfSpeech(String pos) {
    final trimmed = pos.trim();
    if (trimmed.isEmpty) return '';
    switch (trimmed.toLowerCase()) {
      case 'indefinite article':
        return 'art.';
      case 'definite article':
        return 'art.';
      case 'exclamation':
        return 'excl.';
      case 'preposition':
        return 'prep.';
      case 'conjunction':
        return 'conj.';
      case 'determiner':
        return 'det.';
      case 'pronoun':
        return 'pron.';
      case 'auxiliary verb':
        return 'aux. v.';
      case 'modal verb':
        return 'modal v.';
      case 'phrasal verb':
        return 'phr. v.';
      default:
        return trimmed;
    }
  }

  static String extractEtymologyMnemonic(String rawHtml) {
    final match = _etymologySrcdocRegex.firstMatch(rawHtml);
    if (match == null) return '';
    final decodedDoc = decodeHtmlEntities(match.group(1) ?? '');
    if (decodedDoc.isEmpty) return '';

    final lines = <String>[];

    // Affix breakdown line (e.g. `rad- + -ical`)
    final treeMatch = _treePartRegex.firstMatch(decodedDoc);
    if (treeMatch != null) {
      final breakdown = _stripTagsInline(treeMatch.group(1) ?? '')
          .replaceAll(RegExp(r'\s*\+\s*'), ' + ')
          .trim();
      if (breakdown.isNotEmpty) {
        lines.add('拆解：$breakdown');
      }
    }

    // Root & affix explanations
    for (final li in _rootAffixLiRegex.allMatches(decodedDoc)) {
      final prefix = _stripTagsInline(li.group(1) ?? '');
      final content = _stripTagsInline(li.group(2) ?? '');
      if (content.isEmpty) continue;
      final formatted = prefix.isEmpty ? content : '$prefix：$content';
      lines.add(formatted);
      if (lines.length >= 5) break;
    }

    // Fallback: extract `词根记忆` (`sameRoot` mnemonic block) when standard
    // `etymology_1` / `rootAffixLi` breakdown is absent.
    if (lines.isEmpty) {
      final memoryMatch = _rootMemoryBlockRegex.firstMatch(decodedDoc);
      if (memoryMatch != null) {
        final rawBlock = (memoryMatch.group(1) ?? '')
            .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
            .replaceAll(RegExp(r'<[^>]+>'), '');
        final rawLines = decodeHtmlEntities(rawBlock)
            .split('\n')
            .map((line) => line.replaceAll(RegExp(r'[\s\u00A0]+'), ' ').trim())
            .where((line) => line.isNotEmpty)
            .toList(growable: false);
        for (var i = 0; i < rawLines.length; i++) {
          final current = rawLines[i];
          if (RegExp(r'^[a-zA-Z]{1,5}\.$').hasMatch(current) &&
              i + 1 < rawLines.length) {
            final next = rawLines[++i];
            lines.add(
              next.startsWith('/') ? '$current$next' : '$current $next',
            );
          } else {
            lines.add(current);
          }
          if (lines.length >= 6) break;
        }
      }
    }

    if (lines.isEmpty) return '';
    final joined = lines.join('\n').trim();
    return joined.length > 360 ? '${joined.substring(0, 360)}…' : joined;
  }

  static final RegExp _exampleCardRegex = RegExp(
    r'<li[^>]*class="example-card"[^>]*>([\s\S]*?)</li>',
    caseSensitive: false,
  );
  static final RegExp _exampleTextRegex = RegExp(
    r'<span[^>]*class="example-text"[^>]*>([\s\S]*?)</span>(?=\s*<a|\s*</div>)',
    caseSensitive: false,
  );
  static final RegExp _exampleTranslationRegex = RegExp(
    r'<span[^>]*class="example-translation"[^>]*>([\s\S]*?)</span>(?=\s*<span[^>]*class="example-source"|\s*</li>)',
    caseSensitive: false,
  );
  static final RegExp _translateTagRegex = RegExp(
    r'<span[^>]*class="translate-tag"[^>]*>[\s\S]*?</span>',
    caseSensitive: false,
  );
  static final RegExp _exampleSourceRegex = RegExp(
    r'<span[^>]*class="example-source"[^>]*>([\s\S]*?)</span>',
    caseSensitive: false,
  );
  static final RegExp _usageLabelRegex = RegExp(
    r'<span[^>]*class="exam-usage-labels"[^>]*>([\s\S]*?)</span>',
    caseSensitive: false,
  );

  /// Parses up to [maxCount] structured `<li class="example-card">` items
  /// without touching the rest of a potentially huge HTML string.
  static List<WordExample> parseExamples(
    String rawHtml, {
    int maxCount = 5,
  }) {
    if (rawHtml.isEmpty || maxCount <= 0) return const [];
    if (!rawHtml.contains('example-card')) return const [];

    final result = <WordExample>[];
    final seenEn = <String>{};
    for (final match in _exampleCardRegex.allMatches(rawHtml)) {
      final card = match.group(1) ?? '';
      final enMatch = _exampleTextRegex.firstMatch(card);
      final en = enMatch == null
          ? ''
          : _stripTagsInline(enMatch.group(1) ?? '');
      if (en.isEmpty) continue;
      if (!seenEn.add(en)) continue;

      final zhMatch = _exampleTranslationRegex.firstMatch(card);
      var zh = '';
      if (zhMatch != null) {
        final rawZh = (zhMatch.group(1) ?? '').replaceAll(
          _translateTagRegex,
          '',
        );
        zh = _stripTagsInline(rawZh);
      }

      final rawSource = _stripTagsInline(
        _exampleSourceRegex.firstMatch(card)?.group(1) ?? '',
      );
      final usage = _stripTagsInline(
        _usageLabelRegex.firstMatch(card)?.group(1) ?? '',
      );
      final compactSource = _compactExamSource(rawSource, usage);

      result.add(
        WordExample(
          en: en,
          zh: zh,
          source: compactSource.isEmpty ? null : compactSource,
        ),
      );
      if (result.length >= maxCount) break;
    }
    return result;
  }

  static String _compactExamSource(String rawSource, String usage) {
    if (rawSource.isEmpty && usage.isEmpty) return '';
    var short = rawSource
        .replaceAll('年考研英语一', '英一')
        .replaceAll('年考研英语二', '英二')
        .replaceAll('年考研英语', '考研')
        .replaceAll('Section I Use of English', '完形')
        .replaceAll('Section II Reading Comprehension', '阅读')
        .replaceAll('Section III Translation', '翻译')
        .replaceAll('Section III Writing', '写作')
        .replaceAll(RegExp(r'\s*➫\s*'), ' · ')
        .trim();
    if (short.length > 36) {
      final parts = short.split(' · ');
      short = parts.take(3).join(' · ');
    }
    if (usage.isNotEmpty && !short.contains(usage)) {
      return short.isEmpty ? usage : '$short · $usage';
    }
    return short;
  }

  static final RegExp _formRowRegex = RegExp(
    r'<dl[^>]*class="[^"]*form-row[^"]*"[^>]*>\s*<dt[^>]*>([\s\S]*?)</dt>\s*<dd[^>]*>([\s\S]*?)</dd>\s*</dl>',
    caseSensitive: false,
  );

  static List<String> parseWordForms(String rawHtml) {
    if (rawHtml.isEmpty || !rawHtml.contains('form-row')) return const [];
    final result = <String>[];
    final seen = <String>{};
    for (final match in _formRowRegex.allMatches(rawHtml)) {
      final label = _stripTagsInline(match.group(1) ?? '');
      final value = _stripTagsInline(match.group(2) ?? '');
      if (value.isEmpty) continue;
      final item = label.isEmpty ? value : '$label: $value';
      if (seen.add(item)) result.add(item);
    }
    return result;
  }

  static final RegExp _levelLiRegex = RegExp(
    r'<li[^>]*>([\s\S]*?)</li>',
    caseSensitive: false,
  );

  static List<String> parseLevelTags(String rawHtml) {
    if (rawHtml.isEmpty || !rawHtml.contains('<li')) return const [];
    final result = <String>[];
    final seen = <String>{};
    for (final match in _levelLiRegex.allMatches(rawHtml)) {
      final tag = _stripTagsInline(match.group(1) ?? '');
      if (tag.isNotEmpty && seen.add(tag)) {
        result.add(tag);
      }
    }
    return result;
  }

  static final RegExp _mergedPhoneticSectionRegex = RegExp(
    r'<section[^>]*>\s*<strong[^>]*>([\s\S]*?)</strong>\s*<p[^>]*>([\s\S]*?)</p>\s*</section>',
    caseSensitive: false,
  );

  static String parsePhonetic(String rawHtml) {
    if (rawHtml.isEmpty) return '';
    if (rawHtml.contains('<section')) {
      final parts = <String>[];
      for (final match in _mergedPhoneticSectionRegex.allMatches(rawHtml)) {
        final head = _stripTagsInline(match.group(1) ?? '');
        final body = _stripTagsInline(match.group(2) ?? '');
        if (body.isNotEmpty) {
          parts.add(head.isEmpty ? body : '$head $body');
        }
      }
      if (parts.isNotEmpty) return parts.join(' · ');
    }
    return _stripTagsInline(rawHtml);
  }

  static final RegExp _audioTagRegex = RegExp(
    r'<audio\b([^>]*)>',
    caseSensitive: false,
  );
  static final RegExp _srcAttrRegex = RegExp(
    r'''src=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _accentAttrRegex = RegExp(
    r'''data-dictionary-accent=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _sourceAttrRegex = RegExp(
    r'''data-dictionary-source=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _ariaLabelAttrRegex = RegExp(
    r'''aria-label=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _soundTagRegex = RegExp(r'\[sound:([^\]]+)\]');

  /// Picks at most **1 UK** and **1 US** MP3 reference per word from `<audio>`
  /// tags (preferring `oxford` > `cambridge`/`webster` > others) or `[sound:]`.
  static ParsedAudioRefs parseAudioRefs(String rawHtml) {
    if (rawHtml.isEmpty) return const ParsedAudioRefs();

    String? bestUk;
    var bestUkScore = -1;
    String? bestUs;
    var bestUsScore = -1;
    String? fallback;

    for (final match in _audioTagRegex.allMatches(rawHtml)) {
      final attrs = match.group(1) ?? '';
      final src = _srcAttrRegex.firstMatch(attrs)?.group(1)?.trim();
      if (src == null || src.isEmpty) continue;
      fallback ??= src;

      final accentAttr =
          (_accentAttrRegex.firstMatch(attrs)?.group(1) ?? '').toLowerCase();
      final sourceAttr =
          (_sourceAttrRegex.firstMatch(attrs)?.group(1) ?? '').toLowerCase();
      final ariaLabel =
          (_ariaLabelAttrRegex.firstMatch(attrs)?.group(1) ?? '');

      final isUk = accentAttr == 'uk' ||
          ariaLabel.contains('英式') ||
          src.toLowerCase().contains('_uk_');
      final isUs = accentAttr == 'us' ||
          ariaLabel.contains('美式') ||
          src.toLowerCase().contains('_us_');

      if (isUk) {
        final score = switch (sourceAttr) {
          'oxford' => 30,
          'cambridge' => 25,
          _ => ariaLabel.contains('牛津')
              ? 30
              : (ariaLabel.contains('剑桥') ? 25 : 10),
        };
        if (score > bestUkScore) {
          bestUkScore = score;
          bestUk = src;
        }
      } else if (isUs) {
        final score = switch (sourceAttr) {
          'oxford' => 30,
          'webster' => 25,
          _ => ariaLabel.contains('牛津')
              ? 30
              : (ariaLabel.contains('韦氏') ? 25 : 10),
        };
        if (score > bestUsScore) {
          bestUsScore = score;
          bestUs = src;
        }
      }
    }

    if (bestUk == null && bestUs == null) {
      final soundMatch = _soundTagRegex.firstMatch(rawHtml);
      if (soundMatch != null) {
        fallback = soundMatch.group(1)?.trim();
      }
    }

    return ParsedAudioRefs(
      ukFilename: bestUk,
      usFilename: bestUs,
      fallbackFilename: fallback,
    );
  }

  /// Extracts clean category, unit, and original order number from Anki
  /// deck hierarchy (`root::01 必考词::Unit 01`) and/or `Meta` (`必考词 Unit 01 ➫ 3`).
  static ParsedDeckHierarchy parseDeckHierarchy({
    required String fullDeckName,
    required String rootDeckPrefix,
    required String metaText,
    required int fallbackOrder,
  }) {
    var category = '';
    var unit = '';
    var unitOrder = fallbackOrder;

    // Try extracting numeric sequence from Meta (e.g. `必考词 Unit 01 ➫ 3`)
    final orderMatch = RegExp(r'[➫→#]\s*(\d+)\s*$').firstMatch(metaText.trim());
    if (orderMatch != null) {
      unitOrder = int.tryParse(orderMatch.group(1)!) ?? fallbackOrder;
    }

    var relative = fullDeckName.trim();
    if (rootDeckPrefix.isNotEmpty && relative.startsWith('$rootDeckPrefix::')) {
      relative = relative.substring(rootDeckPrefix.length + 2);
    } else if (relative == rootDeckPrefix) {
      relative = '';
    }

    if (relative.isNotEmpty) {
      final parts = relative
          .split('::')
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toList(growable: false);
      if (parts.length >= 2) {
        category = _cleanCategoryLabel(parts[0]);
        unit = parts.sublist(1).join(' · ');
      } else if (parts.length == 1) {
        category = _cleanCategoryLabel(parts[0]);
      }
    }

    // Fallback to parsing `Meta` if Anki deck path had no subdeck
    if (category.isEmpty && metaText.isNotEmpty) {
      final beforeArrow = metaText.split(RegExp(r'[➫→]')).first.trim();
      final metaParts = beforeArrow.split(RegExp(r'\s+'));
      if (metaParts.length >= 2) {
        category = _cleanCategoryLabel(metaParts.first);
        unit = metaParts.sublist(1).join(' ');
      } else if (metaParts.isNotEmpty) {
        category = _cleanCategoryLabel(metaParts.first);
      }
    }

    return ParsedDeckHierarchy(
      category: category,
      unit: unit,
      unitOrder: unitOrder,
    );
  }

  static String _cleanCategoryLabel(String raw) {
    return raw.replaceFirst(RegExp(r'^\d{1,2}\s+'), '').trim();
  }

  /// Streams the APKG zip file from disk and extracts ONLY the requested audio
  /// filenames (skipping tens of thousands of `.js`/`.css`/`.png` files),
  /// automatically zstd-decompressing individual Anki21b media entries.
  static Future<Map<String, String>> extractRequestedAudioStreaming({
    required String apkgPath,
    required Set<String> requestedFilenames,
    required String outputDirPath,
    void Function(int extracted, int total)? onProgress,
  }) async {
    if (requestedFilenames.isEmpty) return const {};

    final input = InputFileStream(apkgPath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final mediaEntry = archive.findFile('media');
      if (mediaEntry == null) return const {};
      final mediaBytes = mediaEntry.readBytes();
      if (mediaBytes == null || mediaBytes.isEmpty) return const {};

      final manifest = parseMediaManifest(mediaBytes);
      if (manifest.isEmpty) return const {};

      // Invert ONLY the needed entries: zipEntryName -> originalFilename
      final neededZipToName = <String, String>{};
      for (final filename in requestedFilenames) {
        final zipEntryName = manifest[filename];
        if (zipEntryName != null && zipEntryName.isNotEmpty) {
          neededZipToName[zipEntryName] = filename;
        }
      }
      if (neededZipToName.isEmpty) return const {};

      final outputDir = Directory(outputDirPath);
      if (!await outputDir.exists()) {
        await outputDir.create(recursive: true);
      }

      final result = <String, String>{};
      final totalNeeded = neededZipToName.length;
      var processed = 0;

      for (final file in archive.files) {
        final originalName = neededZipToName[file.name];
        if (originalName == null) continue;

        final safeName = originalName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final destPath = p.join(outputDirPath, safeName);
        final destFile = File(destPath);
        if (!destFile.existsSync()) {
          final rawEntryBytes = file.readBytes();
          if (rawEntryBytes != null && rawEntryBytes.isNotEmpty) {
            final finalBytes = decompressIfZstd(rawEntryBytes);
            if (finalBytes.isNotEmpty) {
              destFile.writeAsBytesSync(finalBytes, flush: false);
              result[originalName] = destPath;
            }
          }
        } else {
          result[originalName] = destPath;
        }
        processed += 1;
        if (onProgress != null &&
            (processed % 120 == 0 || processed == totalNeeded)) {
          onProgress(processed, totalNeeded);
        }
        if (processed >= totalNeeded) break;
      }
      return result;
    } finally {
      await input.close();
    }
  }

  static String _stripTagsInline(String html) {
    if (html.isEmpty) return '';
    final stripped = html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    return decodeHtmlEntities(
      stripped,
    ).replaceAll(RegExp(r'[\s\u00A0]+'), ' ').trim();
  }

  static String decodeHtmlEntities(String input) {
    const named = <String, String>{
      'nbsp': ' ',
      'ensp': ' ',
      'emsp': ' ',
      'thinsp': ' ',
      'amp': '&',
      'lt': '<',
      'gt': '>',
      'quot': '"',
      'apos': "'",
      'mdash': '—',
      'ndash': '–',
      'hellip': '…',
      'ldquo': '“',
      'rdquo': '”',
      'lsquo': '‘',
      'rsquo': '’',
      'middot': '·',
      'bull': '•',
      'times': '×',
      'divide': '÷',
      'deg': '°',
      'copy': '©',
      'reg': '®',
      'trade': '™',
    };
    return input.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (
      match,
    ) {
      final token = match.group(1) ?? '';
      try {
        if (token.startsWith('#x') || token.startsWith('#X')) {
          return String.fromCharCode(int.parse(token.substring(2), radix: 16));
        }
        if (token.startsWith('#')) {
          return String.fromCharCode(int.parse(token.substring(1)));
        }
        return named[token] ?? match.group(0) ?? '';
      } catch (_) {
        return match.group(0) ?? '';
      }
    });
  }
}
