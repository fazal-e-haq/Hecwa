import 'dart:typed_data';

/// Web relies on in-memory LRU caching inside `VoiceServiceNotifier`.
Future<Uint8List?> readCachedVoiceClip(String key) async => null;

Future<void> writeCachedVoiceClip(String key, Uint8List bytes) async {}
