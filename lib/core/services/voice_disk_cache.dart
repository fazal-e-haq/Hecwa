import 'dart:typed_data';

import 'voice_disk_cache_web.dart'
    if (dart.library.io) 'voice_disk_cache_io.dart'
    as impl;

/// Platform-split persistent disk cache for synthesized Cloud TTS WAV clips.
/// Keeps repeated "Listen" taps at 0 ms with zero network calls and a 15 MB LRU cap.
abstract final class VoiceDiskCache {
  static Future<Uint8List?> read(String key) => impl.readCachedVoiceClip(key);

  static Future<void> write(String key, Uint8List bytes) =>
      impl.writeCachedVoiceClip(key, bytes);
}
