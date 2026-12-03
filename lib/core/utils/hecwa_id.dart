import 'dart:math';

/// Lightweight zero-dependency secure ID generator replacing `package:uuid`.
abstract final class HecwaId {
  static final Random _rng = _createRandom();

  static Random _createRandom() {
    try {
      return Random.secure();
    } catch (_) {
      return Random();
    }
  }

  /// Generates a random lowercase hex token of [length] characters.
  static String short([int length = 8]) {
    final buf = StringBuffer();
    while (buf.length < length) {
      buf.write(_rng.nextInt(0x100000000).toRadixString(16).padLeft(8, '0'));
    }
    return buf.toString().substring(0, length);
  }

  /// Generates a standard RFC-4122-shaped v4 UUID string without external deps.
  static String v4() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) => bytes
        .sublist(start, end)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  /// Generates a prefixed short unique identifier like `msg_3f9a1c0b`.
  static String prefixed(String prefix, [int length = 8]) =>
      '${prefix}_${short(length)}';
}
