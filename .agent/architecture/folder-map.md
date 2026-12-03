# Repository & Folder Map

```
Hecwa/
├── .agent/                          # Strict AI & human engineering specification
├── assets/
│   ├── data/                        # Seeded Pakistani medicines (85) & drug interactions (20) JSON
│   ├── demo_samples/                # Preloaded Al-Shifa parchi & Chughtai lab report JPGs
│   ├── fonts/ibm_plex_sans/         # Bundled IBMPlexSans weights 100-700 + italics
│   ├── illustrations/               # Bundled WebP illustrations & brand_logo.webp
│   └── logos/                       # Platform launcher assets
├── functions/                       # Firebase Cloud Functions v2 (TypeScript, Node)
│   └── src/
│       ├── index.ts                 # Vertex AI endpoints (scan, chat, diet, TTS)
│       ├── clinicalEngine.ts        # Server-side clinical safety & PK alternatives engine
│       ├── clinicalEngine.test.ts   # Node unit tests (4/4)
│       └── wavHelper.ts             # PCM-to-WAV audio wrapper for neural TTS
├── lib/
│   ├── main.dart                    # App bootstrap: Firebase, LocalDb, SharedPrefs, ProviderScope
│   ├── app.dart                     # HecwaApp root: MaterialApp.router, ThemeMode, RTL, Bara Text
│   ├── core/
│   │   ├── ai/                      # AiAgentRouter, ClinicalSafetyEngine, OfflineDietEngine,
│   │   │                            # CloudAgentService, LocalGemma (IO/Web), LiveHealthSession,
│   │   │                            # TeachBack, Assistant/Scan models
│   │   ├── database/                # LocalDbRepository + local_db_mobile.dart / local_db_web.dart
│   │   ├── localization/            # HecwaLanguage (5 languages) & HecwaL10n dictionary
│   │   ├── models/                  # HecwaModels (Profile, Med, DoseLog, Vital, Scan) & DietGuide
│   │   ├── responsive/              # HecwaBreakpoints, HecwaResponsiveLayout, MobileLayout, TabletLayout
│   │   ├── router/                  # GoRouter config & page transitions
│   │   ├── services/                # Auth, Sync, Notifications, Voice TTS, Places, Compression, Analytics
│   │   ├── state/                   # Global Riverpod providers & syncCoordinatorProvider
│   │   ├── theme/                   # AppTheme facade, HecwaColors, light/, dark/
│   │   └── widgets/                 # Shared UI primitives:
│   │       ├── card/                #   HecwaTiltedCardStack
│   │       ├── navigation/appBar/   #   HecwaAppBar
│   │       ├── navigation/bottomBar/#   HecwaBottomBar & HecwaAiFab
│   │       ├── navigation/sideBar/  #   HecwaSideBar
│   │       ├── text/                #   AccentHeading
│   │       ├── hecwa_ai_orb.dart    #   HecwaAiMark, HecwaAiOrb, HecwaAiWakeEdgeGlow
│   │       ├── hecwa_common_widgets.dart
│   │       ├── hecwa_illustration.dart
│   │       └── reminder_time_picker.dart
│   └── features/
│       ├── splash/presentation/     # SplashScreen
│       ├── onboarding/presentation/ # OnboardingScreen (cardless curved circle + swipe-only start)
│       ├── auth/presentation/       # AuthScreen (Welcome, Sign In, Create Account, Instant Demo)
│       ├── shell/presentation/      # HecwaShellScreen (Mobile / Tablet / Desktop chrome)
│       ├── home/presentation/       # HomeDashboardScreen, FoodGuideDetailSheet, NotificationsScreen
│       ├── scan/presentation/       # ScanHubScreen, ScanResultScreen
│       ├── tracker/presentation/    # TrackerScreen (3D date wheel), ScheduleReviewScreen
│       ├── assistant/presentation/  # AssistantScreen, HecwaQuickCommandOverlay, LiveTalk, TeachBack
│       ├── records/presentation/    # SehatFileScreen (fl_chart vitals + scan history)
│       └── profile/presentation/    # ProfileSettingsScreen, SettingsScreen, OfflineAiScreen, PrivacyScreen
├── test/                            # 13 comprehensive Flutter unit & widget test suites
├── firestore.rules                  # Strict per-user Firestore security rules
└── pubspec.yaml                     # Flutter SDK & package manifest
```
