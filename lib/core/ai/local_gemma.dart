import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_providers.dart';
import 'local_gemma_models.dart';
import 'local_gemma_web.dart' if (dart.library.io) 'local_gemma_io.dart';

export 'local_gemma_models.dart';

/// Riverpod Notifier managing on-demand Gemma 3 270M / 1B download, optional
/// Hugging Face token persistence, local `.litertlm` import, and model deletion.
class LocalGemmaController extends Notifier<LocalGemmaState> {
  static const _selectedModelKey = 'hecwa_gemma_selected_model';
  static const _installedFileKey = 'hecwa_gemma_installed_file';
  static const _hfTokenKey = 'hecwa_gemma_hf_token';

  late final LocalGemmaPlatformBridge _bridge = createLocalGemmaBridge();

  @override
  LocalGemmaState build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final selectedId =
        prefs.getString(_selectedModelKey) ?? GemmaModelOption.gemma3_270m.id;
    final installedFile = prefs.getString(_installedFileKey);
    final savedToken = prefs.getString(_hfTokenKey) ?? '';

    if (!_bridge.isSupported) {
      return LocalGemmaState(
        status: LocalGemmaStatus.unsupportedPlatform,
        selectedModelId: selectedId,
        hasSavedToken: savedToken.isNotEmpty,
      );
    }

    return LocalGemmaState(
      status: installedFile != null && installedFile.isNotEmpty
          ? LocalGemmaStatus.ready
          : LocalGemmaStatus.notDownloaded,
      selectedModelId: selectedId,
      installedFileName: installedFile,
      progressPercent: installedFile != null ? 100 : 0,
      hasSavedToken: savedToken.isNotEmpty,
    );
  }

  String get savedHfToken =>
      ref.read(sharedPrefsProvider).getString(_hfTokenKey) ?? '';

  Future<void> selectModel(String modelId) async {
    await ref.read(sharedPrefsProvider).setString(_selectedModelKey, modelId);
    state = state.copyWith(selectedModelId: modelId, clearError: true);
  }

  Future<void> saveHfToken(String token) async {
    final trimmed = token.trim();
    await ref.read(sharedPrefsProvider).setString(_hfTokenKey, trimmed);
    state = state.copyWith(hasSavedToken: trimmed.isNotEmpty, clearError: true);
  }

  Future<void> downloadSelectedModel({String? tokenOverride}) async {
    if (!_bridge.isSupported) return;
    final option = state.selectedOption;
    final token = (tokenOverride ?? savedHfToken).trim();
    if (tokenOverride != null) {
      await saveHfToken(token);
    }

    state = state.copyWith(
      status: LocalGemmaStatus.downloading,
      progressPercent: 1,
      clearError: true,
    );

    try {
      final installedName = await _bridge.downloadAndInstall(
        option: option,
        huggingFaceToken: token.isNotEmpty ? token : null,
        onProgress: (pct) {
          state = state.copyWith(
            status: LocalGemmaStatus.downloading,
            progressPercent: pct.clamp(0, 100),
          );
        },
      );
      await ref
          .read(sharedPrefsProvider)
          .setString(_installedFileKey, installedName);
      state = state.copyWith(
        status: LocalGemmaStatus.ready,
        installedFileName: installedName,
        progressPercent: 100,
        clearError: true,
      );
    } catch (e) {
      final msg = e.toString();
      final friendly = msg.contains('401') || msg.contains('403')
          ? 'Hugging Face requires accepting Google\'s Gemma 3 license and entering a free HF read token (hf_...), or you can import a local .litertlm file.'
          : 'Download did not complete: ${msg.length > 140 ? '${msg.substring(0, 140)}...' : msg}';
      state = state.copyWith(
        status: LocalGemmaStatus.error,
        progressPercent: 0,
        errorMessage: friendly,
      );
    }
  }

  Future<void> importLocalLitertlmFile(String filePath) async {
    if (!_bridge.isSupported) return;
    state = state.copyWith(
      status: LocalGemmaStatus.downloading,
      progressPercent: 50,
      clearError: true,
    );
    try {
      final installedName = await _bridge.installFromLocalFile(filePath);
      await ref
          .read(sharedPrefsProvider)
          .setString(_installedFileKey, installedName);
      state = state.copyWith(
        status: LocalGemmaStatus.ready,
        installedFileName: installedName,
        progressPercent: 100,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        status: LocalGemmaStatus.error,
        progressPercent: 0,
        errorMessage: 'Could not load .litertlm file: $e',
      );
    }
  }

  Future<void> cancelDownload() async {
    await _bridge.cancelActiveDownload();
    state = state.copyWith(
      status: state.installedFileName != null
          ? LocalGemmaStatus.ready
          : LocalGemmaStatus.notDownloaded,
      progressPercent: state.installedFileName != null ? 100 : 0,
    );
  }

  Future<void> deleteInstalledModel() async {
    final file = state.installedFileName ?? _bridge.getActiveInstalledFileName();
    if (file != null && file.isNotEmpty) {
      await _bridge.uninstallModel(file);
    }
    await ref.read(sharedPrefsProvider).remove(_installedFileKey);
    state = state.copyWith(
      status: _bridge.isSupported
          ? LocalGemmaStatus.notDownloaded
          : LocalGemmaStatus.unsupportedPlatform,
      progressPercent: 0,
      clearInstalledFile: true,
      clearError: true,
    );
  }

  /// Runs real on-device Gemma 3 inference when installed & ready on Android.
  Future<String?> runOfflineInference({
    required String systemInstruction,
    required String userPrompt,
  }) async {
    if (!_bridge.isSupported || !state.isReady) return null;
    try {
      return await _bridge.generateReply(
        systemInstruction: systemInstruction,
        userPrompt: userPrompt,
      );
    } catch (_) {
      return null;
    }
  }
}

final localGemmaProvider =
    NotifierProvider<LocalGemmaController, LocalGemmaState>(
      LocalGemmaController.new,
    );
