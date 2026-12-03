# Routing & Transitions (`go_router`)

Defined in `lib/core/router/app_router.dart` via `appRouterProvider`.

---

## 1. Route Tree

### Top-Level Pre-Shell Routes
- `/splash` → `SplashScreen`
- `/onboarding` → `OnboardingScreen` (shown on fresh launch; button-driven slides + swipe-only finish)
- `/auth` → `AuthScreen` (Welcome / Sign In / Create Account / Try Instant Demo)

### Shell Routes (Wrapped in `HecwaShellScreen`)
- `/home` → `HomeDashboardScreen` (Primary Tab 0)
- `/scan` → `ScanHubScreen` (Primary Tab 1)
- `/scan/result` → `ScanResultScreen` (Pushed; hides bottom/side nav)
- `/schedule/review` → `ScheduleReviewScreen` (Pushed; Human-in-the-Loop schedule confirmation; hides nav)
- `/tracker` → `TrackerScreen` (Primary Tab 2)
- `/assistant` → `AssistantScreen` (Pushed via `HecwaAiFab` tap with `_slideUpFadePage`; hides Mobile bottom bar & FAB)
- `/assistant/teach-back` → `TeachBackScreen` (Pushed comprehension practice)
- `/records` → `SehatFileScreen` (Vitals & Scan History)
- `/profile` → `ProfileSettingsScreen` (Primary Tab 3)

### Settings & Utility Pushed Routes
- `/settings` → `SettingsScreen` (Full-screen slide-up route, preserves Profile underneath)
- `/settings/offline-ai` → `OfflineAiScreen` (On-device Gemma 3 manager)
- `/privacy` → `PrivacyScreen` (Chat history clear & vault privacy controls)
- `/notifications` → `NotificationsScreen` (Recent dose activity & scheduled reminders)

---

## 2. Page Transitions
- Standard tab switches: `_fadePage` (`240ms`).
- `/assistant`: `_slideUpFadePage` (`280ms easeOutCubic` enter / `220ms easeInCubic` reverse, `Offset(0, 0.08) -> Offset.zero`) so the chat view rises smoothly from `HecwaAiFab` and pops back to the exact origin tab on Back.
- `/settings`: Full-screen vertical slide transition (`settingsPage`) preserving underlying tab state without being a `BottomSheet`.
- **Important**: `appRouterProvider` MUST keep a stable `GoRouter` instance across `ThemeMode` switches (switching Dark Mode inside `SettingsScreen` MUST NOT rebuild/reset the router stack).
