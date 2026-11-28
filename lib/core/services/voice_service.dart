import 'dart:convert';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// Multilingual voice playback service backed by Firebase Functions v2
/// Vertex AI Gemini 3.8 Flash TTS (`ur-PK`, `ps-AF`, `hi-IN`, `en-IN`).
/// Plays universal WAV bytes cleanly on both Android and Flutter Web.
class VoiceServiceNotifier extends Notifier<VoicePlaybackState> {
  final AudioPlayer _player = AudioPlayer();
  final Map<String, Uint8List> _audioCache = {};
  bool _listenerBound = false;

  @override
  VoicePlaybackState build() {
    if (!_listenerBound) {
      _listenerBound = true;
      _player.onPlayerComplete.listen((_) {
        state = const VoicePlaybackState(status: VoiceStatus.idle);
      });
    }
    ref.onDispose(() {
      _player.dispose();
    });
    return const VoicePlaybackState();
  }

  Future<void> toggleSpeak({
    required String id,
    required String text,
    required String languageCode,
  }) async {
    if (state.activeId == id && state.status == VoiceStatus.playing) {
      await stop();
      return;
    }

    await _player.stop();
    state = VoicePlaybackState(status: VoiceStatus.loading, activeId: id);

    try {
      final cacheKey = '${languageCode}_${text.hashCode}';
      Uint8List wavBytes;
      if (_audioCache.containsKey(cacheKey)) {
        wavBytes = _audioCache[cacheKey]!;
      } else {
        final functions = FirebaseFunctions.instanceFor(region: 'us-central1');
        final callable = functions.httpsCallable(
          'synthesizeSpeech',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
        );
        final res = await callable.call<Map<String, dynamic>>({
          'text': text,
          'language': languageCode,
          'voiceName': 'Kore',
        });
        final base64Audio = (res.data['audioBase64'] ?? '').toString();
        if (base64Audio.isEmpty) {
          throw Exception('Empty audio returned by Vertex AI Gemini TTS.');
        }
        wavBytes = base64Decode(base64Audio);
        _audioCache[cacheKey] = wavBytes;
      }

      await _player.play(BytesSource(wavBytes, mimeType: 'audio/wav'));
      state = VoicePlaybackState(status: VoiceStatus.playing, activeId: id);
    } catch (e) {
      state = VoicePlaybackState(
        status: VoiceStatus.error,
        activeId: id,
        errorMessage: 'Voice playback unavailable right now: $e',
      );
    }
  }

  Future<void> stop() async {
    await _player.stop();
    state = const VoicePlaybackState(status: VoiceStatus.idle);
  }
}

final voiceServiceProvider =
    NotifierProvider<VoiceServiceNotifier, VoicePlaybackState>(
      VoiceServiceNotifier.new,
    );
