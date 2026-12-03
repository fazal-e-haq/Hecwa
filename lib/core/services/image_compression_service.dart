import 'dart:typed_data';

/// Lightweight zero-dependency scan payload helper.
///
/// Camera & gallery captures already use native hardware JPEG compression
/// (`maxWidth: 1280, imageQuality: 85`) inside `image_picker`, eliminating the
/// heavy pure-Dart `package:image` re-encoding bottleneck on mobile & web.
class ImageCompressionService {
  ImageCompressionService._();

  static Future<({Uint8List bytes, int originalKb, int compressedKb})>
  compressForScan(Uint8List rawBytes) async {
    final kb = (rawBytes.length / 1024).round();
    return (bytes: rawBytes, originalKb: kb, compressedKb: kb);
  }
}
