# Testing & Verification Rules

No feature change or bug fix is complete until static analysis and automated tests pass with **zero issues**.

---

## 1. Mandatory Verification Commands
Run these sequentially (never run `flutter analyze` and `flutter test` simultaneously on Windows, as they contend on Flutter's startup lock):

```powershell
# 1. Static analysis (must exit 0 with "No issues found!")
flutter analyze

# 2. Full Flutter unit & widget test suite
flutter test

# 3. Cloud Functions TypeScript compile & clinical engine tests (whenever functions/ changes)
cd functions; npm test
```

---

## 2. Test Suite Map (`test/`)
| File | Scope |
| :--- | :--- |
| `test/widget_test.dart` | SQLite seeding (85 medicines, 20 interactions), offline CRUD, Firestore schema alignment, Splash, Onboarding (no finger scroll, button-only Next), Auth |
| `test/phase2_clinical_test.dart` | `ClinicalSafetyEngine` (duplicate salt, allergies, interactions, dosage codes), `ScanResultScreen`, `HomeDashboardScreen` Urdu RTL + Bara Text, `ScheduleReviewScreen` |
| `test/phase3_tracker_sync_file_test.dart` | Notification IDs, adherence streak & vital delta math, offline sync queue, stock decrement, `TrackerScreen`, `SehatFileScreen` (`fl_chart` & scan delete) |
| `test/phase4_assistant_gemma_test.dart` | `EmergencyRedFlagGate` (zero `1122`), `HealthTopicGuard`, `AiAgentRouter` failover, `AssistantScreen` card-free replies, Care Navigation |
| `test/phase5_full_qa_audit_test.dart` | Offline sample audit, Firestore rules compliance, 5-language checks, **Full 9-screen Light & Dark QA sweep** at `360x780` Pashto RTL + Bara Text `1.28x` |
| `test/responsive_and_profile_test.dart` | Mobile/Tablet/Desktop `HecwaResponsiveLayout`, `HecwaShellScreen`, `HecwaSideBar`, AI FAB hiding bottom bar on Assistant, Profile User Card & Settings navigation |
| `test/settings_navigation_test.dart` | Auth error handling, Onboarding swipe-only Get Started, Settings Dark Mode toggle, Offline AI, Privacy, Sign Out confirmation dialog across `320x640`, `768x1024`, `1440x900` |
| `test/diet_guide_test.dart` | `DietGuide` v1/v2 parsing, post-scan auto diet persistence, tilted swipeable food cards, concise `toShortSpokenSummary()`, `ScanHubScreen` Dark + Bara Text |
| `test/wheel_and_quick_ai_test.dart` | Tracker 3D horizontal date wheel, bespoke `HecwaAiMark`, long-press in-screen Quick Command Overlay + live command execution, Multi-viewport matrix (`360x780`, `680x960`, `1024x1366`) |
| `test/illustrations_test.dart` | Bundled WebP illustrations loading in Light & Dark themes, Onboarding reduced-motion layout |
| `test/live_assistant_test.dart` | Live voice session, dictation clearing, offline model reminder |
| `test/teach_back_test.dart` | Urdu teach-back comprehension practice flow |
| `test/local_gemma_lifecycle_test.dart` | Offline Gemma 3 download/import/verify/delete state machine |

---

## 3. Widget Test Best Practices in Hecwa
- **ALWAYS** inject `sharedPrefsProvider.overrideWithValue(prefs)` and mock `familyProfilesProvider` / `connectivityOnlineProvider` in widget tests.
- **AVOID** running real `sqflite_common_ffi` isolate I/O directly inside `testWidgets(...)` FakeAsync zones — use an in-memory `LocalDbRepository` implementation for widget tests, and keep `sqflite_common_ffi` in pure `test(...)` database unit tests (or wrap in `tester.runAsync`).
- **ALWAYS** reset `tester.view.resetPhysicalSize()` and `tester.view.resetDevicePixelRatio()` in `addTearDown`.
- **ALWAYS** test new UI across at least:
  - Compact Mobile: `360x780` (with **Pashto RTL + Bara Text `1.28x`**)
  - Small Tablet: `680x960` / `768x1024`
  - Big Tablet: `1024x1366`
  - Dark Mode (`AppTheme.dark()`)
