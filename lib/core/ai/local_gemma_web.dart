import 'local_gemma_models.dart';

LocalGemmaPlatformBridge createLocalGemmaBridge() => _LocalGemmaWebStub();

/// Flutter Web stub — keeps native FFI & LiteRT-LM off Web builds.
class _LocalGemmaWebStub implements LocalGemmaPlatformBridge {
  @override
  bool get isSupported => false;

  @override
  Future<void> ensureInitialized({String? huggingFaceToken}) async {}

  @override
  String? getActiveInstalledFileName() => null;

  @override
  Future<String> downloadAndInstall({
    required GemmaModelOption option,
    String? huggingFaceToken,
    required void Function(int percent) onProgress,
  }) async {
    throw UnsupportedError('On-device Gemma 3 download is available on Android.');
  }

  @override
  Future<String> installFromLocalFile(String filePath) async {
    throw UnsupportedError('On-device Gemma 3 import is available on Android.');
  }

  @override
  Future<void> cancelActiveDownload() async {}

  @override
  Future<void> uninstallModel(String fileName) async {}

  @override
  Future<String> generateReply({
    required String systemInstruction,
    required String userPrompt,
  }) async {
    throw UnsupportedError('On-device Gemma 3 runs on Android.');
  }
}
