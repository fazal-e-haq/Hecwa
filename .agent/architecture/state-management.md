# State Management (`flutter_riverpod`)

All global application state lives in `lib/core/state/app_providers.dart` and is injected via `ProviderScope`.

---

## 1. Startup-Injected Providers (Must be Overridden)
- `sharedPrefsProvider` — `SharedPreferences` instance initialized in `main.dart`.
- `localDbProvider` (`lib/core/database/local_db_repository.dart`) — platform-specific `LocalDbRepository` initialized in `main.dart`.

---

## 2. Core Global Providers

| Provider | Type | Responsibility |
| :--- | :--- | :--- |
| `appSettingsProvider` | `NotifierProvider<AppSettingsNotifier, AppSettings>` | Language, `ThemeMode`, `baraText` (`1.28x`), onboarding state, demo mode, Gemma downloaded flag |
| `l10nProvider` | `Provider<HecwaL10n>` | Active multilingual dictionary derived from `appSettingsProvider.language` |
| `authServiceProvider` | `Provider<AuthService>` | Firebase Auth + Google Sign-In wrapper |
| `authStateProvider` | `StreamProvider<User?>` | Live Firebase auth stream |
| `connectivityOnlineProvider` | `StreamProvider<bool>` | Live `connectivity_plus` stream driving Cloud vs Offline failover |
| `syncServiceProvider` | `Provider<HecwaSyncService>` | Offline-first SQLite <-> Firestore sync coordinator |
| `syncCoordinatorProvider` | `Provider<void>` | Root lifecycle watcher: reconnect queue flush, live medication stream, notification action handler |
| `familyProfilesProvider` | `AsyncNotifierProvider<FamilyProfilesNotifier, List<FamilyProfile>>` | Household profiles list with cloud pull, demo seeding, save, delete |
| `activeProfileIdProvider` | `StateProvider<String?>` | Currently selected family member ID across all tabs |
| `activeProfileProvider` | `Provider<FamilyProfile?>` | Resolved active `FamilyProfile` (falls back to `profiles.first`) |
| `activeProfileMedicationsProvider` | `FutureProvider<List<MedicationRecord>>` | Active profile's medications from `localDbProvider` |
| `activeProfileDoseLogsProvider` | `FutureProvider<List<DoseLogRecord>>` | Active profile's dose logs |
| `activeProfileVitalsProvider` | `FutureProvider<List<VitalRecord>>` | Active profile's vitals |
| `activeProfileScansProvider` | `FutureProvider<List<ScanRecord>>` | Active profile's scanned documents |
| `totalEstimatedPkrSavingsProvider` | `FutureProvider<int>` | Sum of `estimatedPkrSavings` across all active household meds |
| `unsyncedCountProvider` | `FutureProvider<int>` | Count of local records (`is_synced = 0`) waiting for cloud sync |
| `latestScanResultProvider` | `StateProvider<DocumentAnalysisResult?>` | In-memory latest scan passed to `ScanResultScreen` & `ScheduleReviewScreen` |
| `localGemmaProvider` | `NotifierProvider<LocalGemmaController, LocalGemmaState>` | On-device Gemma 3 LiteRT-LM download/verify/inference state |
| `voiceServiceProvider` | `NotifierProvider<VoiceServiceNotifier, VoicePlaybackState>` | Active TTS playback status & audio cache |

---

## 3. SharedPreferences Persistence Keys (`AppSettingsNotifier`)
- `'hecwa_lang'` — language code (`en`, `ur`, `ps`, `hi`, `ur-Latn`)
- `'hecwa_theme_mode'` — `'light' | 'dark' | 'system'`
- `'hecwa_bara_text'` — `bool`
- `'hecwa_onboarded'` — `bool`
- `'hecwa_demo_mode'` — `bool`
- `'hecwa_gemma_downloaded'` — `bool`
