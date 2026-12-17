import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

class ArticleNarrator {
  final FlutterTts _tts = FlutterTts();
  final ValueNotifier<int> currentIndex = ValueNotifier<int>(-1);
  final ValueNotifier<bool> playing = ValueNotifier<bool>(false);

  bool _initialized = false;
  bool _cancelled = false;

  Future<void> play(
    List<String> paragraphs, {
    int startIndex = 0,
    String accent = '美',
    double speed = 1.0,
  }) async {
    if (paragraphs.isEmpty) return;
    _cancelled = true;
    try {
      await _tts.stop();
    } catch (_) {}
    _cancelled = false;
    playing.value = true;

    if (!_initialized) {
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
      _initialized = true;
    }

    final rate = (0.45 * speed).clamp(0.22, 0.72);
    await _tts.setSpeechRate(rate);
    await _tts.setLanguage(accent == '英' ? 'en-GB' : 'en-US');

    final first = startIndex < 0 || startIndex >= paragraphs.length
        ? 0
        : startIndex;
    for (var i = first; i < paragraphs.length; i++) {
      if (_cancelled) break;
      currentIndex.value = i;
      try {
        await _tts.speak(paragraphs[i]);
      } catch (_) {
        break;
      }
    }
    if (!_cancelled) {
      currentIndex.value = -1;
    }
    playing.value = false;
  }

  Future<void> pause() async {
    _cancelled = true;
    try {
      await _tts.stop();
    } catch (_) {}
    playing.value = false;
    currentIndex.value = -1;
  }

  void dispose() {
    _cancelled = true;
    unawaited(_tts.stop());
    currentIndex.dispose();
    playing.dispose();
  }
}