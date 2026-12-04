import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode, immutable;
import 'package:shared_preferences/shared_preferences.dart';

import '../database/local_db_repository.dart';
import '../localization/hecwa_l10n.dart';
import '../models/hecwa_models.dart';
import '../services/auth_service.dart';
import '../services/hecwa_sync_service.dart';
import '../services/notification_service.dart';

/// SharedPreferences instance injected at startup.
final sharedPrefsProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPrefsProvider must be overridden in main.dart',
  );
});

final authServiceProvider = Provider<AuthService>((ref) => AuthService());

final syncServiceProvider = Provider<HecwaSyncService>((ref) {
  return HecwaSyncService(localDb: ref.watch(localDbProvider));
});

/// Live Firebase Authentication state stream.
final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

/// Live online/offline connectivity status (drives Cloud Gemini vs Offline Gemma pill).
/// BUG-07 FIX: `ConnectivityResult.wifi` does NOT mean actual internet — a device
/// can be connected to WiFi with no upstream route (captive portal, ISP cut, etc.).
/// We use connectivity_plus as a fast pre-filter only; the real internet check is
/// performed by [AiAgentRouter.sendMessage] which catches the cloud call exception
/// and transparently falls over to Offline Gemma. The provider therefore remains
/// a lightweight signal for UI chrome (pill label, spinner text) — never a gate.
final connectivityOnlineProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  final initial = await connectivity.checkConnectivity();
  yield _hasConnection(initial);
  await for (final results in connectivity.onConnectivityChanged) {
    yield _hasConnection(results);
  }
});

bool _hasConnection(List<ConnectivityResult> results) {
  return results.any((r) => r != ConnectivityResult.none);
}

/// Persisted locally so onboarding is shown only until the first skip or finish.
const onboardingCompleteKey = 'hecwa_onboarding_complete';
final onboardingFinishedThisLaunchProvider = StateProvider<bool>(
  (ref) => ref.read(sharedPrefsProvider).getBool(onboardingCompleteKey) ?? false,
);

/// Global UI preferences. The product UI is English-only; each family profile
/// independently controls its AI reply and voice language.
@immutable
class AppSettings {
  const AppSettings({
    this.language = HecwaLanguage.english,
    this.themeMode = ThemeMode.light,
    this.baraText = false,
    this.isDemoMode = false,
  });

  final HecwaLanguage language;
  final ThemeMode themeMode;
  final bool baraText;
  final bool isDemoMode;

  double get textScaleFactor => 1.0;

  AppSettings copyWith({
    HecwaLanguage? language,
    ThemeMode? themeMode,
    bool? baraText,
    bool? isDemoMode,
  }) {
    return AppSettings(
      language: language ?? this.language,
      themeMode: themeMode ?? this.themeMode,
      baraText: baraText ?? this.baraText,
      isDemoMode: isDemoMode ?? this.isDemoMode,
    );
  }
}

class AppSettingsNotifier extends Notifier<AppSettings> {
  static const _themeKey = 'hecwa_theme_mode';
  static const _demoKey = 'hecwa_demo_mode';

  static ThemeMode _parseThemeMode(String? raw) {
    switch (raw) {
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.light;
    }
  }

  static String _serializeThemeMode(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
      case ThemeMode.light:
        return 'light';
    }
  }

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return AppSettings(
      language: HecwaLanguage.english,
      themeMode: _parseThemeMode(prefs.getString(_themeKey)),
      baraText: false,
      isDemoMode: prefs.getBool(_demoKey) ?? false,
    );
  }

  Future<void> setLanguage(HecwaLanguage lang) async {
    // Compatibility no-op for older callers. App chrome is always English.
    state = state.copyWith(language: HecwaLanguage.english);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await ref
        .read(sharedPrefsProvider)
        .setString(_themeKey, _serializeThemeMode(mode));
  }

  Future<void> toggleDarkMode({required bool currentlyDark}) async {
    await setThemeMode(currentlyDark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> setBaraText(bool enabled) async {
    // Compatibility no-op after removing app-wide text scaling.
    state = state.copyWith(baraText: false);
  }

  Future<void> setDemoMode(bool isDemo) async {
    state = state.copyWith(isDemoMode: isDemo);
    await ref.read(sharedPrefsProvider).setBool(_demoKey, isDemo);
  }
}

final appSettingsProvider = NotifierProvider<AppSettingsNotifier, AppSettings>(
  AppSettingsNotifier.new,
);

/// Active localization helper derived from selected profile or global language.
final l10nProvider = Provider<HecwaL10n>((ref) {
  final settings = ref.watch(appSettingsProvider);
  return HecwaL10n(settings.language);
});

/// Selected family member ID across Dashboard, Tracker, Assistant, Sehat File, Profile.
final activeProfileIdProvider = StateProvider<String?>((ref) => null);

/// Language override strictly for AI Assistant chat & live voice (does NOT change app UI chrome).
/// When `null`, defaults to the active family profile's `preferredLanguage`.
final assistantLanguageOverrideProvider = StateProvider<HecwaLanguage?>(
  (ref) => null,
);

/// Effective language used by AI Assistant text chat, voice dictation, and TTS playback.
final assistantLanguageProvider = Provider<HecwaLanguage>((ref) {
  final override = ref.watch(assistantLanguageOverrideProvider);
  if (override != null) return override;
  final profileLang = ref.watch(activeProfileProvider)?.preferredLanguage;
  return HecwaLanguage.fromCode(profileLang ?? 'en');
});

/// Family profiles AsyncNotifier backed by SQLite/Web cache + Firestore sync.
class FamilyProfilesNotifier extends AsyncNotifier<List<FamilyProfile>> {
  @override
  Future<List<FamilyProfile>> build() async {
    final user = ref.watch(authStateProvider).valueOrNull;
    final localDb = ref.watch(localDbProvider);
    if (user == null) {
      return localDb.getProfiles();
    }

    final sync = ref.read(syncServiceProvider);
    final demo = ref.read(appSettingsProvider).isDemoMode && user.isAnonymous;
    final List<FamilyProfile> profiles;
    if (demo) {
      final prefs = ref.read(sharedPrefsProvider);
      final seedKey = 'hecwa_demo_seeded_${user.uid}';
      if (prefs.getBool(seedKey) == true) {
        profiles = await localDb.getProfiles();
      } else {
        profiles = await sync.seedAmmiDemoFamily(
          preferredLanguage: ref.read(appSettingsProvider).language.code,
        );
        await prefs.setBool(seedKey, true);
      }
    } else {
      profiles = await sync.pullAndMergeProfiles();
    }
    final selected = ref.read(activeProfileIdProvider);
    if (profiles.isNotEmpty && !profiles.any((p) => p.id == selected)) {
      ref
          .read(activeProfileIdProvider.notifier)
          .state = demo && profiles.any((p) => p.id == 'profile_ammi')
          ? 'profile_ammi'
          : profiles.first.id;
    }
    return profiles;
  }

  Future<void> refreshFromCloud() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final profiles = await ref
          .read(syncServiceProvider)
          .pullAndMergeProfiles();
      if (profiles.isNotEmpty && ref.read(activeProfileIdProvider) == null) {
        ref.read(activeProfileIdProvider.notifier).state = profiles.first.id;
      }
      return profiles;
    });
  }

  Future<void> seedDemoHousehold() async {
    await ref.read(appSettingsProvider.notifier).setDemoMode(true);
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final profiles = await ref
          .read(syncServiceProvider)
          .seedAmmiDemoFamily(
            preferredLanguage: ref.read(appSettingsProvider).language.code,
          );
      if (profiles.isNotEmpty) {
        ref.read(activeProfileIdProvider.notifier).state = profiles.first.id;
      }
      return profiles;
    });
    ref.invalidate(activeProfileMedicationsProvider);
    ref.invalidate(activeProfileDoseLogsProvider);
    ref.invalidate(activeProfileVitalsProvider);
    ref.invalidate(totalEstimatedPkrSavingsProvider);
  }

  Future<void> saveProfile(FamilyProfile profile) async {
    await ref.read(syncServiceProvider).saveProfile(profile);
    final updated = await ref.read(localDbProvider).getProfiles();
    state = AsyncData(updated);
    ref.read(activeProfileIdProvider.notifier).state ??= profile.id;
  }

  Future<void> deleteProfile(String profileId) async {
    await ref.read(syncServiceProvider).deleteProfile(profileId);
    final updated = await ref.read(localDbProvider).getProfiles();
    state = AsyncData(updated);
    if (ref.read(activeProfileIdProvider) == profileId) {
      ref.read(activeProfileIdProvider.notifier).state = updated.isEmpty
          ? null
          : updated.first.id;
    }
  }
}

final familyProfilesProvider =
    AsyncNotifierProvider<FamilyProfilesNotifier, List<FamilyProfile>>(
      FamilyProfilesNotifier.new,
    );

final activeProfileProvider = Provider<FamilyProfile?>((ref) {
  final profiles = ref.watch(familyProfilesProvider).valueOrNull ?? const [];
  if (profiles.isEmpty) return null;
  final activeId = ref.watch(activeProfileIdProvider);
  return profiles.firstWhere(
    (p) => p.id == activeId,
    orElse: () => profiles.first,
  );
});

final activeProfileMedicationsProvider = FutureProvider<List<MedicationRecord>>(
  (ref) async {
    final profile = ref.watch(activeProfileProvider);
    if (profile == null) return const [];
    return ref.watch(localDbProvider).getMedications(profile.id);
  },
);

final activeProfileDoseLogsProvider = FutureProvider<List<DoseLogRecord>>((
  ref,
) async {
  final profile = ref.watch(activeProfileProvider);
  if (profile == null) return const [];
  return ref.watch(localDbProvider).getDoseLogs(profile.id);
});

final activeProfileVitalsProvider = FutureProvider<List<VitalRecord>>((
  ref,
) async {
  final profile = ref.watch(activeProfileProvider);
  if (profile == null) return const [];
  return ref.watch(localDbProvider).getVitals(profile.id);
});

final activeProfileHealthMemoriesProvider =
    FutureProvider<List<HealthMemoryRecord>>((ref) async {
      final profile = ref.watch(activeProfileProvider);
      if (profile == null) return const [];
      return ref.watch(localDbProvider).getHealthMemories(profile.id);
    });

/// Total estimated PKR savings identified across all active household medications.
final totalEstimatedPkrSavingsProvider = FutureProvider<int>((ref) async {
  ref.watch(familyProfilesProvider);
  final meds = await ref.watch(localDbProvider).getAllMedications();
  return meds
      .where((m) => m.active)
      .fold<int>(0, (sum, m) => sum + m.estimatedPkrSavings);
});

/// Count of local records (`is_synced = 0`) waiting to sync to Cloud Firestore.
final unsyncedCountProvider = FutureProvider<int>((ref) async {
  ref.watch(familyProfilesProvider);
  ref.watch(activeProfileMedicationsProvider);
  ref.watch(activeProfileDoseLogsProvider);
  ref.watch(activeProfileVitalsProvider);
  return ref.watch(localDbProvider).getUnsyncedCount();
});

/// Background lifecycle coordinator mounted at root [HecwaApp]:
/// 1. Drains offline `is_synced = 0` queue whenever internet reconnects.
/// 2. Subscribes to live Firestore medications so Web-confirmed schedules sync
///    to Android and schedule exact alarms in real time.
/// 3. Processes foreground Android notification actions (Taken / Skip).
final syncCoordinatorProvider = Provider<void>((ref) {
  StreamSubscription? medStreamSub;
  StreamSubscription<DoseNotificationEvent>? notifSub;

  // 1. Auto-flush offline SQLite sync queue when connectivity comes online.
  ref.listen<AsyncValue<bool>>(connectivityOnlineProvider, (prev, next) {
    final nowOnline = next.valueOrNull ?? false;
    final wasOnline = prev?.valueOrNull ?? false;
    if (nowOnline && !wasOnline) {
      unawaited(() async {
        final synced = await ref.read(syncServiceProvider).syncPendingRecords();
        if (synced > 0) {
          ref.invalidate(unsyncedCountProvider);
          ref.invalidate(familyProfilesProvider);
          ref.invalidate(activeProfileMedicationsProvider);
          ref.invalidate(activeProfileDoseLogsProvider);
          ref.invalidate(activeProfileVitalsProvider);
          ref.invalidate(activeProfileHealthMemoriesProvider);
        }
      }());
    }
  });

  // 2. Real-time Web ↔ Android medication schedule sync for active profile.
  void attachMedListener(FamilyProfile? profile) {
    medStreamSub?.cancel();
    medStreamSub = null;
    if (profile == null) return;
    medStreamSub = ref
        .read(syncServiceProvider)
        .subscribeProfileMedications(
          profileId: profile.id,
          profileName: profile.name,
          onUpdated: () {
            ref.invalidate(activeProfileMedicationsProvider);
            ref.invalidate(totalEstimatedPkrSavingsProvider);
          },
        );
  }

  attachMedListener(ref.read(activeProfileProvider));
  ref.listen<FamilyProfile?>(activeProfileProvider, (_, next) {
    attachMedListener(next);
  });

  // 3. Foreground Android notification action listener (Taken / Skip).
  notifSub = ref.read(notificationServiceProvider).actionStream.listen((
    event,
  ) async {
    if (event.actionId != 'taken' && event.actionId != 'skip') return;
    final meds = await ref
        .read(localDbProvider)
        .getMedications(event.profileId);
    final med = meds.where((m) => m.id == event.medId).firstOrNull;
    if (med == null) return;

    await ref
        .read(syncServiceProvider)
        .logDoseAction(
          medication: med,
          date: DateTime.now(),
          slotTime: event.slotTime,
          nextStatus: event.actionId == 'taken' ? 'taken' : 'skipped',
        );
    ref.invalidate(activeProfileDoseLogsProvider);
    ref.invalidate(activeProfileMedicationsProvider);
    ref.invalidate(unsyncedCountProvider);
  });

  ref.onDispose(() {
    medStreamSub?.cancel();
    notifSub?.cancel();
  });
});
