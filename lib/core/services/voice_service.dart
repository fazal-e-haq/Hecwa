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

/// Multilingual voice playback service powered by a single audio engine (`flutter_soloud`):
/// 1. Online primary: Firebase Functions v2 Vertex AI Gemini TTS (`ur-PK`, `ps-AF`,
///    `hi-IN`, `en-IN`) playing universal WAV bytes via `SoLoud` with persistent disk
///    + memory LRU caching (0 ms repeat playback, zero duplicate `audioplayers` binary).
/// 2. Seamless offline / failover: On-device [FlutterTts] so elderly users can
///    ALWAYS listen to health replies & food guides even without internet!
class VoiceServiceNotifier extends Notifier<VoicePlaybackState> {
  static const _maxSpeechChars = 1200;
  static const _maxCachedClips = 16;

  AudioSource? _activeSource;
  SoundHandle? _activeHandle;
  StreamSubscription<StreamSoundEvent>? _eventSub;
  FlutterTts? _localTts;
  final Map<String, Uint8List> _audioCache = {};
  int _generation = 0;

  FlutterTts _ensureLocalTts() {
    final existing = _localTts;
    if (existing != null) return existing;
    final created = FlutterTts();
    created.setCompletionHandler(() {
      state = const VoicePlaybackState(status: VoiceStatus.idle);
    });
    created.setCancelHandler(() {
      state = const VoicePlaybackState(status: VoiceStatus.idle);
    });
    _localTts = created;
    return created;
  }

  @override
  VoicePlaybackState build() {
    ref.onDispose(() {
      _generation++;
      unawaited(_stopEngines());
    });
    return const VoicePlaybackState();
  }

  /// Trims long responses cleanly to a sentence boundary instead of failing.
  static String _sanitizeForSpeech(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[•*#_`]+'), ' ').trim();
    if (cleaned.length <= _maxSpeechChars) return cleaned;
    final slice = cleaned.substring(0, _maxSpeechChars);
    final lastStop = slice.lastIndexOf(RegExp(r'[.!?۔]'));
    return lastStop > 200 ? slice.substring(0, lastStop + 1) : slice;
  }

  static String _cacheKey(String languageCode, String safeText) {
    final digest = sha256.convert(utf8.encode('$languageCode|$safeText'));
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
    bool strictLocale = false,
  }) async {
    if (state.activeId == id &&
        (state.status == VoiceStatus.playing ||
            state.status == VoiceStatus.loading)) {
      await stop();
      return;
    }

    final safeText = _sanitizeForSpeech(text);
    if (safeText.isEmpty) {
      state = const VoicePlaybackState(status: VoiceStatus.idle);
      return;
    }

    final generation = ++_generation;
    await _stopEngines();
    if (generation != _generation) return;
    state = VoicePlaybackState(status: VoiceStatus.loading, activeId: id);

    // 1. Try Cloud Vertex AI Gemini Neural TTS when online (with memory + disk cache)
    if (!preferOffline) {
      try {
        final key = _cacheKey(languageCode, safeText);
        Uint8List? wavBytes = _audioCache[key];
        if (wavBytes == null) {
          wavBytes = await VoiceDiskCache.read(key);
          if (wavBytes != null) {
            _putMemoryCache(key, wavBytes);
          }
        }
        if (wavBytes == null) {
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
          final base64Audio = (res.data['audioBase64'] ?? '').toString();
          if (base64Audio.isEmpty) {
            throw Exception('Empty audio returned by Vertex AI Gemini TTS.');
          }
          wavBytes = base64Decode(base64Audio);
          _putMemoryCache(key, wavBytes);
          unawaited(VoiceDiskCache.write(key, wavBytes));
        }

        if (generation != _generation) return;
        await _playWavViaSoLoud(key, wavBytes, generation);
        if (generation != _generation) return;
        state = VoicePlaybackState(status: VoiceStatus.playing, activeId: id);
        return;
      } catch (_) {
        // Fall through cleanly to on-device FlutterTts below.
      }
    }

    // 2. Seamless On-Device TTS Fallback (works 100% offline on Android/Web/Desktop)
    try {
      if (generation != _generation) return;
      final tts = _ensureLocalTts();
      final locale = speechLocale(languageCode);
      if (strictLocale) {
        final available = await tts.isLanguageAvailable(locale);
        if (available != true && available != 1) {
          throw StateError('Selected speech language is not available');
        }
        final selected = await tts.setLanguage(locale);
        if (selected != true && selected != 1) {
          throw StateError('Selected speech language could not be applied');
        }
      } else {
        try {
          await tts.setLanguage(locale);
        } catch (_) {
          if (!kIsWeb) {
            await tts.setLanguage('en-US');
          }
        }
      }
      await tts.setSpeechRate(0.46);
      await tts.setPitch(1.0);
      if (generation != _generation) return;
      state = VoicePlaybackState(status: VoiceStatus.playing, activeId: id);
      final spoken = await tts.speak(safeText);
      if (spoken != 1 && generation == _generation) {
        state = VoicePlaybackState(
          status: VoiceStatus.error,
          activeId: id,
          errorMessage:
              'Voice playback is unavailable on this device right now.',
        );
      }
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
    _generation++;
    await _stopEngines();
    state = const VoicePlaybackState(status: VoiceStatus.idle);
  }
}

final voiceServiceProvider =
    NotifierProvider<VoiceServiceNotifier, VoicePlaybackState>(
      VoiceServiceNotifier.new,
    );
