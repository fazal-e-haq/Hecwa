import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';
import 'local_gemma_models.dart';

LocalGemmaPlatformBridge createLocalGemmaBridge() => _LocalGemmaIoBridge();

/// Real Android / Native LiteRT-LM Gemma 3 bridge (`flutter_edge_ai 2.8.0` +
/// `flutter_edge_ai_litertlm 1.22.1`). Weights are NEVER bundled in the APK —
/// downloaded on demand or imported from local storage in Settings.
class _LocalGemmaIoBridge implements LocalGemmaPlatformBridge {
  bool _initialized = false;
  CancelToken? _activeCancelToken;

  @override
  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> ensureInitialized({String? huggingFaceToken}) async {
    if (!isSupported) return;
    if (_initialized && (huggingFaceToken == null || huggingFaceToken.isEmpty)) {
      return;
    }
    await FlutterEdgeAi.initialize(
      inferenceEngines: [LiteRtLmEngine()],
      huggingFaceToken:
          (huggingFaceToken != null && huggingFaceToken.trim().isNotEmpty)
              ? huggingFaceToken.trim()
              : null,
    );
    _initialized = true;
  }

  @override
  String? getActiveInstalledFileName() {
    if (!isSupported || !_initialized) return null;
    try {
      final spec = FlutterEdgeAi.activeModelSpec;
      if (spec == null || spec.files.isEmpty) return null;
      return spec.files.first.filename;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> downloadAndInstall({
    required GemmaModelOption option,
    String? huggingFaceToken,
    required void Function(int percent) onProgress,
  }) async {
    await ensureInitialized(huggingFaceToken: huggingFaceToken);
    _activeCancelToken = CancelToken();

    final install = await FlutterEdgeAi.installModel(
      modelType: ModelType.gemmaIt,
      fileType: ModelFileType.litertlm,
    )
        .fromNetwork(
          option.downloadUrl,
          token:
              (huggingFaceToken != null && huggingFaceToken.trim().isNotEmpty)
                  ? huggingFaceToken.trim()
                  : null,
          filename: option.fileName,
        )
        .withProgress(onProgress)
        .withCancelToken(_activeCancelToken!)
        .install();

    _activeCancelToken = null;
    return install.spec.files.isNotEmpty
        ? install.spec.files.first.filename
        : option.fileName;
  }

  @override
  Future<String> installFromLocalFile(String filePath) async {
    await ensureInitialized();
    final install = await FlutterEdgeAi.installModel(
      modelType: ModelType.gemmaIt,
      fileType: ModelFileType.litertlm,
    ).fromFile(filePath).install();

    return install.spec.files.isNotEmpty
        ? install.spec.files.first.filename
        : filePath.split(RegExp(r'[/\\]')).last;
  }

  @override
  Future<void> cancelActiveDownload() async {
    _activeCancelToken?.cancel('Cancelled by user');
    _activeCancelToken = null;
  }

  @override
  Future<void> uninstallModel(String fileName) async {
    if (!isSupported) return;
    await ensureInitialized();
    try {
      await FlutterEdgeAi.uninstallModel(fileName);
    } catch (_) {
      await FlutterEdgeAi.clearActiveInferenceIdentity();
    }
  }

  @override
  Future<String> generateReply({
    required String systemInstruction,
    required String userPrompt,
  }) async {
    await ensureInitialized();
    final model = await FlutterEdgeAi.getActiveModel(maxTokens: 1024);
    final session = await model.openSession(
      systemInstruction: systemInstruction,
      maxOutputTokens: 280,
      temperature: 0.25,
    );
    try {
      await session.addQueryChunk(Message.text(text: userPrompt, isUser: true));
      final reply = await session.getResponse();
      return reply.trim();
    } finally {
      await session.close();
    }
  }
}
