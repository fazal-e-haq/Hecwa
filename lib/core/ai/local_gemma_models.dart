import 'package:flutter/foundation.dart';

/// Selectable on-demand Gemma 3 `.litertlm` models (NEVER bundled inside APK).
@immutable
class GemmaModelOption {
  const GemmaModelOption({
    required this.id,
    required this.displayName,
    required this.sizeLabel,
    required this.description,
    required this.fileName,
    required this.downloadUrl,
  });

  final String id;
  final String displayName;
  final String sizeLabel;
  final String description;
  final String fileName;
  final String downloadUrl;

  static const gemma3_270m = GemmaModelOption(
    id: 'gemma3_270m_q8',
    displayName: 'Gemma 3 270M (Q8)',
    sizeLabel: '~304 MB',
    description: 'Fast & lightweight — recommended for most Pakistani Android phones',
    fileName: 'gemma3-270m-it-q8.litertlm',
    downloadUrl:
        'https://huggingface.co/litert-community/gemma-3-270m-it/resolve/main/gemma3-270m-it-q8.litertlm',
  );

  static const gemma3_1b = GemmaModelOption(
    id: 'gemma3_1b_int4',
    displayName: 'Gemma 3 1B (INT4)',
    sizeLabel: '~555 MB',
    description: 'Richer multilingual reasoning for devices with 6 GB+ RAM',
    fileName: 'gemma3-1b-it-int4.litertlm',
    downloadUrl:
        'https://huggingface.co/litert-community/Gemma3-1B-IT/resolve/main/gemma3-1b-it-int4.litertlm',
  );

  static const List<GemmaModelOption> all = [gemma3_270m, gemma3_1b];

  static GemmaModelOption byId(String id) {
    return all.firstWhere((m) => m.id == id, orElse: () => gemma3_270m);
  }
}

enum LocalGemmaStatus {
  unsupportedPlatform,
  notDownloaded,
  downloading,
  ready,
  error,
}

@immutable
class LocalGemmaState {
  const LocalGemmaState({
    required this.status,
    required this.selectedModelId,
    this.progressPercent = 0,
    this.installedFileName,
    this.errorMessage,
    this.hasSavedToken = false,
  });

  final LocalGemmaStatus status;
  final String selectedModelId;
  final int progressPercent;
  final String? installedFileName;
  final String? errorMessage;
  final bool hasSavedToken;

  bool get isReady => status == LocalGemmaStatus.ready;
  bool get isDownloading => status == LocalGemmaStatus.downloading;
  GemmaModelOption get selectedOption => GemmaModelOption.byId(selectedModelId);

  LocalGemmaState copyWith({
    LocalGemmaStatus? status,
    String? selectedModelId,
    int? progressPercent,
    String? installedFileName,
    bool clearInstalledFile = false,
    String? errorMessage,
    bool clearError = false,
    bool? hasSavedToken,
  }) {
    return LocalGemmaState(
      status: status ?? this.status,
      selectedModelId: selectedModelId ?? this.selectedModelId,
      progressPercent: progressPercent ?? this.progressPercent,
      installedFileName: clearInstalledFile
          ? null
          : (installedFileName ?? this.installedFileName),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      hasSavedToken: hasSavedToken ?? this.hasSavedToken,
    );
  }
}

/// Platform-agnostic contract implemented via `flutter_edge_ai` + `LiteRtLmEngine`
/// on Android/IO and a lightweight stub on Flutter Web.
abstract class LocalGemmaPlatformBridge {
  bool get isSupported;
  Future<void> ensureInitialized({String? huggingFaceToken});
  String? getActiveInstalledFileName();
  Future<String> downloadAndInstall({
    required GemmaModelOption option,
    String? huggingFaceToken,
    required void Function(int percent) onProgress,
  });
  Future<String> installFromLocalFile(String filePath);
  Future<void> cancelActiveDownload();
  Future<void> uninstallModel(String fileName);
  Future<String> generateReply({
    required String systemInstruction,
    required String userPrompt,
  });
}
