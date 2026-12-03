import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../router/app_router.dart';
import '../state/app_providers.dart';

/// Bridges Android system voice triggers (Digital Assistant `ACTION_ASSIST`,
/// Quick Settings Tile `Ask Hecwa`, pinned Home Shortcut, and `hecwa://voice`
/// deep links) directly into Hecwa's hands-free auto-listen voice flow.
class VoiceLauncherService {
  VoiceLauncherService._();

  static const _channel = MethodChannel('hecwa/voice_launcher');

  static bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Opens Android's Default Digital Assistant settings so the user can pick
  /// Hecwa for corner-swipe / power-button voice activation.
  static Future<bool> openSystemAssistantSettings() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('openAssistantSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }
}

final voiceLauncherProvider = Provider<void>((ref) {
  if (!VoiceLauncherService.isSupportedPlatform) return;
  final router = ref.read(appRouterProvider);
  var disposed = false;

  void dispatchVoiceLaunch(Map<dynamic, dynamic>? raw) {
    if (disposed || raw == null) return;
    final query = (raw['query'] ?? '').toString().trim();
    final autoListen = raw['autoListen'] == true;
    final speakReplies = raw['speakReplies'] != false;
    final ts = DateTime.now().millisecondsSinceEpoch.toString();

    // Bypass the replay onboarding tour when summoned directly by voice.
    ref.read(onboardingFinishedThisLaunchProvider.notifier).state = true;

    final params = <String, String>{
      if (query.isNotEmpty) 'q': query,
      if (autoListen && query.isEmpty) 'autolisten': '1',
      if (speakReplies) 'speak': '1',
      'ts': ts,
    };
    final uri = Uri(path: '/assistant', queryParameters: params);
    router.go(uri.toString());
  }

  VoiceLauncherService._channel.setMethodCallHandler((call) async {
    if (call.method == 'onVoiceLaunch' && call.arguments is Map) {
      dispatchVoiceLaunch(call.arguments as Map<dynamic, dynamic>);
    }
  });

  // Check if the app was cold-started while closed via Quick Tile / Shortcut / Assist.
  unawaited(() async {
    try {
      final pending = await VoiceLauncherService._channel
          .invokeMethod<Map<dynamic, dynamic>>('consumePendingLaunch');
      if (pending != null) {
        dispatchVoiceLaunch(pending);
      }
    } catch (_) {
      // Ignore in widget tests or unsupported shells.
    }
  }());

  ref.onDispose(() {
    disposed = true;
    VoiceLauncherService._channel.setMethodCallHandler(null);
  });
});
