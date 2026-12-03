import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const int _maxCacheBytes = 15 * 1024 * 1024; // 15 MB LRU cap

Future<Directory?> _cacheDir() async {
  try {
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'hecwa_tts_cache'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> readCachedVoiceClip(String key) async {
  final dir = await _cacheDir();
  if (dir == null) return null;
  try {
    final file = File(p.join(dir.path, '$key.wav'));
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    // Touch mtime so LRU retains frequently replayed clips.
    await file.setLastModified(DateTime.now()).catchError((_) => file);
    return bytes;
  } catch (_) {
    return null;
  }
}

Future<void> writeCachedVoiceClip(String key, Uint8List bytes) async {
  final dir = await _cacheDir();
  if (dir == null || bytes.isEmpty) return;
  try {
    final file = File(p.join(dir.path, '$key.wav'));
    await file.writeAsBytes(bytes, flush: false);

    // Enforce bounded 15 MB LRU cap asynchronously.
    final entries = <({File file, DateTime modified, int size})>[];
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        final stat = await entity.stat();
        total += stat.size;
        entries.add((file: entity, modified: stat.modified, size: stat.size));
      }
    }
    if (total > _maxCacheBytes) {
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (total <= _maxCacheBytes) break;
        await entry.file.delete().catchError((_) => entry.file);
        total -= entry.size;
      }
    }
  } catch (_) {
    // Non-fatal: in-memory cache still works.
  }
}
