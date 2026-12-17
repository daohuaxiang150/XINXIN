import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/models/word.dart';

enum AudioPlaybackKind { idle, word, example }

@immutable
class AudioPlaybackState {
  const AudioPlaybackState({
    required this.kind,
    this.wordId,
    this.exampleIndex,
  });

  static const idle = AudioPlaybackState(kind: AudioPlaybackKind.idle);

  final AudioPlaybackKind kind;
  final int? wordId;
  final int? exampleIndex;

  bool get isPlaying => kind != AudioPlaybackKind.idle;

  bool isWord(int id) => kind == AudioPlaybackKind.word && wordId == id;

  bool isExample(int id, int index) =>
      kind == AudioPlaybackKind.example &&
      wordId == id &&
      exampleIndex == index;

  @override
  bool operator ==(Object other) {
    return other is AudioPlaybackState &&
        other.kind == kind &&
        other.wordId == wordId &&
        other.exampleIndex == exampleIndex;
  }

  @override
  int get hashCode => Object.hash(kind, wordId, exampleIndex);
}

class AudioService {
  AudioService._();

  static final AudioService instance = AudioService._();

  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _player = AudioPlayer(
    handleAudioSessionActivation: false,
    handleInterruptions: false,
  );
  final ValueNotifier<AudioPlaybackState> playbackState =
      ValueNotifier<AudioPlaybackState>(AudioPlaybackState.idle);

  bool _ttsInitialized = false;
  bool _playerListenerBound = false;
  int _playToken = 0;
  int _activeTtsToken = -1;
  int _activePlayerToken = -1;

  void _ensurePlayerListener() {
    if (_playerListenerBound) return;
    _playerListenerBound = true;
    _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed &&
          _activePlayerToken == _playToken &&
          playbackState.value.isPlaying) {
        playbackState.value = AudioPlaybackState.idle;
      }
    });
  }

  Future<void> _ensureTtsInitialized(String accent, {double speed = 1.0}) async {
    if (!_ttsInitialized) {
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(false);
      _tts.setCompletionHandler(() {
        if (_activeTtsToken == _playToken) {
          playbackState.value = AudioPlaybackState.idle;
        }
      });
      _tts.setCancelHandler(() {
        // Ignore stale cancels triggered when interrupting for a newer clip.
      });
      _tts.setErrorHandler((_) {
        if (_activeTtsToken == _playToken) {
          playbackState.value = AudioPlaybackState.idle;
        }
      });
      _ttsInitialized = true;
    }
    final rate = (0.45 * speed).clamp(0.22, 0.72);
    await _tts.setSpeechRate(rate);
    await _tts.setLanguage(accent == '英' ? 'en-GB' : 'en-US');
  }

  Future<void> _stopInternal() async {
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> _playSource({
    required AudioPlaybackState targetState,
    required String text,
    List<String> audioCandidates = const [],
    String accent = '美',
    double speed = 1.0,
  }) async {
    final token = ++_playToken;
    _ensurePlayerListener();
    await _stopInternal();
    if (token != _playToken) return;

    for (final candidate in audioCandidates) {
      if (candidate.isEmpty || !File(candidate).existsSync()) continue;
      try {
        _activePlayerToken = token;
        _activeTtsToken = -1;
        playbackState.value = targetState;
        await _player.setFilePath(candidate);
        await _player.setSpeed(speed.clamp(0.5, 1.5));
        if (token != _playToken) return;
        await _player.play();
        return;
      } catch (_) {
        if (token != _playToken) return;
        // Try the next candidate or fall through to offline TTS.
      }
    }

    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      if (token == _playToken) {
        playbackState.value = AudioPlaybackState.idle;
      }
      return;
    }

    try {
      _activeTtsToken = token;
      _activePlayerToken = -1;
      playbackState.value = targetState;
      await _ensureTtsInitialized(accent, speed: speed);
      if (token != _playToken) return;
      final result = await _tts.speak(trimmed);
      if (result == 0 && token == _playToken) {
        playbackState.value = AudioPlaybackState.idle;
      }
    } catch (_) {
      // The TTS engine may be unavailable on stripped-down emulators or unit tests.
      if (token == _playToken) {
        playbackState.value = AudioPlaybackState.idle;
      }
    }
  }

  Future<void> speak(
    Word word, {
    String accent = '美',
    double speed = 1.0,
  }) {
    return _playSource(
      targetState: AudioPlaybackState(
        kind: AudioPlaybackKind.word,
        wordId: word.id,
      ),
      text: word.spelling,
      audioCandidates: word.audioCandidatesForAccent(accent),
      accent: accent,
      speed: speed,
    );
  }

  Future<void> speakExample(
    WordExample example, {
    required int wordId,
    required int exampleIndex,
    String accent = '美',
    double speed = 1.0,
  }) {
    return _playSource(
      targetState: AudioPlaybackState(
        kind: AudioPlaybackKind.example,
        wordId: wordId,
        exampleIndex: exampleIndex,
      ),
      text: example.en,
      audioCandidates: example.audioPath == null
          ? const []
          : [example.audioPath!],
      accent: accent,
      speed: speed,
    );
  }

  Future<void> stop() async {
    _playToken++;
    playbackState.value = AudioPlaybackState.idle;
    await _stopInternal();
  }
}
