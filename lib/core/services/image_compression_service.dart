import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Cross-platform image compression (`maxWidth: 1280`, JPEG quality `85`)
/// minimizing upload latency on Pakistani 3G/4G mobile connections across Android & Web.
class ImageCompressionService {
  ImageCompressionService._();

  static Future<({Uint8List bytes, int originalKb, int compressedKb})>
  compressForScan(Uint8List rawBytes) async {
    final originalKb = (rawBytes.length / 1024).round();
    final compressed = kIsWeb
        ? _compressSync(rawBytes)
        : await compute(_compressSync, rawBytes);
    final compressedKb = (compressed.length / 1024).round();
    return (
      bytes: compressed,
      originalKb: originalKb,
      compressedKb: compressedKb,
    );
  }

  static Uint8List _compressSync(Uint8List rawBytes) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return rawBytes;

    final resized = decoded.width > 1280
        ? img.copyResize(
            decoded,
            width: 1280,
            interpolation: img.Interpolation.linear,
          )
        : decoded;

    final encoded = img.encodeJpg(resized, quality: 85);
    return Uint8List.fromList(encoded);
  }
}
