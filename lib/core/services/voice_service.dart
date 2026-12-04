import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'voice_disk_cache.dart';

/// Maps Hecwa language codes to standard BCP-47 speech/TTS locale identifiers.
String speechLocale(String language) => switch (language) {
  'ur' || 'ur-Latn' => 'ur-PK',
  'ps' => 'ps-PK',
  'pa' => 'pa-PK',
  'sd' => 'sd-PK',
  'hi' => 'hi-IN',
  _ => 'en-US',
};

enum VoiceStatus { idle, loading, playing, error }

class VoicePlaybackState {
  const VoicePlaybackState({
    this.status = VoiceStatus.idle,
    this.activeId,
    this.errorMessage,
  });

  final VoiceStatus status;
  final String? activeId;
  final String? errorMessage;
}

/// Plays cached speech, cloud speech, or an installed device voice.
class VoiceServiceNotifier extends Notifier<VoicePlaybackState> {
  static const _maxSpeechChars = 1200;
  static const _maxCachedClips = 16;

  AudioSource? _activeSource;
  SoundHandle? _activeHandle;
  StreamSubscription<StreamSoundEvent>? _eventSub;
  FlutterTts? _localTts;
  final Map<String, Uint8List> _audioCache = {};
  int _generation = 0;

  @override
  VoicePlaybackState build() {
    ref.onDispose(() {
      _generation++;
      unawaited(_stopEngines());
    });
    return const VoicePlaybackState();
  }

  /// Keep the end of long answers, which can include important instructions.
  static Iterable<String> _speechParts(String text) sync* {
    while (text.length > _maxSpeechChars) {
      final window = text.substring(0, _maxSpeechChars);
      var end = window.lastIndexOf(RegExp(r'[.!?۔।]\s'));
      if (end < 200) end = window.lastIndexOf(RegExp(r'\s'));
      if (end < 0) end = window.length - 1;
      yield text.substring(0, end + 1).trim();
      text = text.substring(end + 1).trimLeft();
    }
    if (text.isNotEmpty) yield text;
  }

  static String _cacheKey(String languageCode, String safeText) {
    final digest = sha256.convert(utf8.encode('v2|$languageCode|$safeText'));
    return digest.toString().substring(0, 24);
  }

  void _putMemoryCache(String key, Uint8List bytes) {
    if (_audioCache.length >= _maxCachedClips) {
      _audioCache.remove(_audioCache.keys.first);
    }
    _audioCache[key] = bytes;
  }

  Future<void> _playWavViaSoLoud(
    String cacheKey,
    Uint8List wavBytes,
    int generation,
  ) async {
    final soloud = SoLoud.instance;
    if (!soloud.isInitialized) {
      await soloud.init();
    }
    if (generation != _generation) return;

    final source = await soloud.loadMem(
      'hecwa_tts_${cacheKey}_$generation.wav',
      wavBytes,
    );
    if (generation != _generation) {
      await soloud.disposeSource(source).catchError((_) {});
      return;
    }

    _activeSource = source;
    _eventSub = source.soundEvents.listen((event) {
      if (event.event == SoundEventType.handleIsNoMoreValid ||
          event.event == SoundEventType.soundDisposed) {
        if (generation == _generation) {
          final finishedSource = _activeSource;
          _activeSource = null;
          _activeHandle = null;
          unawaited(_eventSub?.cancel());
          _eventSub = null;
          if (finishedSource != null && soloud.isInitialized) {
            unawaited(soloud.disposeSource(finishedSource).catchError((_) {}));
          }
          state = const VoicePlaybackState(status: VoiceStatus.idle);
        }
      }
    });

    _activeHandle = soloud.play(source);
  }

  Future<void> toggleSpeak({
    required String id,
    required String text,
    required String languageCode,
    bool preferOffline = false,
  }) async {
    if (state.activeId == id &&
        (state.status == VoiceStatus.playing ||
            state.status == VoiceStatus.loading)) {
      await stop();
      return;
    }

    final safeText = text.replaceAll(RegExp(r'[•*#_`]+'), ' ').trim();
    if (safeText.isEmpty) {
      await stop();
      return;
    }

    final generation = ++_generation;
    await _stopEngines();
    if (generation != _generation) return;
    state = VoicePlaybackState(status: VoiceStatus.loading, activeId: id);

    // Previously generated audio is also available without a connection.
    if (safeText.length <= _maxSpeechChars) {
      try {
        final key = _cacheKey(languageCode, safeText);
        Uint8List? wavBytes = _audioCache[key];
        if (wavBytes == null) {
          wavBytes = await VoiceDiskCache.read(key);
          if (wavBytes != null) {
            _putMemoryCache(key, wavBytes);
          }
        }
        if (generation != _generation) return;
        if (wavBytes == null && !preferOffline) {
          final functions = FirebaseFunctions.instanceFor(
            region: 'us-central1',
          );
          final callable = functions.httpsCallable(
            'synthesizeSpeech',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 8)),
          );
          final res = await callable.call<Map<String, dynamic>>({
            'text': safeText,
            'language': languageCode,
            'voiceName': 'Aoede',
          });
          if (generation != _generation) return;
          final base64Audio = (res.data['audioBase64'] ?? '').toString();
          if (base64Audio.isEmpty) {
            throw Exception('Empty audio returned by Vertex AI Gemini TTS.');
          }
          wavBytes = base64Decode(base64Audio);
          _putMemoryCache(key, wavBytes);
          unawaited(VoiceDiskCache.write(key, wavBytes));
        }

        if (wavBytes != null) {
          await _playWavViaSoLoud(key, wavBytes, generation);
          if (generation == _generation && _activeSource != null) {
            state = VoicePlaybackState(
              status: VoiceStatus.playing,
              activeId: id,
            );
          }
          return;
        }
      } catch (_) {
        // Fall through cleanly to on-device FlutterTts below.
      }
    }

    // Tie completion to the request instead of a global TTS callback. An old
    // cancellation must not change the status of a newer clip.
    try {
      if (generation != _generation) return;
      final tts = _localTts ??= FlutterTts();
      await tts.awaitSpeakCompletion(true);
      if (generation != _generation) return;
      final languageSet = await tts.setLanguage(speechLocale(languageCode));
      if (generation != _generation) return;
      if (languageSet == 0 && !kIsWeb) {
        state = VoicePlaybackState(
          status: VoiceStatus.error,
          activeId: id,
          errorMessage:
              'Install a device voice for this language or try online.',
        );
        return;
      }
      await tts.setSpeechRate(0.46);
      await tts.setPitch(1.0);
      if (generation != _generation) return;
      state = VoicePlaybackState(status: VoiceStatus.playing, activeId: id);
      for (final part in _speechParts(safeText)) {
        final spoken = await tts.speak(part);
        if (generation != _generation) return;
        if (spoken == 0) throw StateError('Speech playback failed');
      }
      state = const VoicePlaybackState();
    } catch (_) {
      if (generation != _generation) return;
      state = VoicePlaybackState(
        status: VoiceStatus.error,
        activeId: id,
        errorMessage: 'Voice playback is unavailable on this device right now.',
      );
    }
  }

  Future<void> _stopEngines() async {
    final sub = _eventSub;
    final handle = _activeHandle;
    final source = _activeSource;
    final tts = _localTts;
    _eventSub = null;
    _activeHandle = null;
    _activeSource = null;

    await Future.wait([
      if (sub != null) sub.cancel(),
      if (handle != null && SoLoud.instance.isInitialized)
        SoLoud.instance.stop(handle).catchError((_) {}),
      if (source != null && SoLoud.instance.isInitialized)
        SoLoud.instance.disposeSource(source).catchError((_) {}),
      if (tts != null) tts.stop().catchError((_) {}),
    ]);
  }

  Future<void> stop() async {
    final generation = ++_generation;
    await _stopEngines();
    if (generation == _generation) state = const VoicePlaybackState();
  }
}

final voiceServiceProvider =
    NotifierProvider<VoiceServiceNotifier, VoicePlaybackState>(
      VoiceServiceNotifier.new,
    );
