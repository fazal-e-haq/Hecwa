# Coding Standards & Engineering Rules

Strict Dart, Flutter, Riverpod, and TypeScript rules enforced across `lib/`, `functions/src/`, and `test/`.

---

## 1. Material UI & Imports
- **MUST** import `package:material_ui/material_ui.dart` for Material widgets across `lib/` and `test/` (do not mix raw `package:flutter/material.dart` unless a specific symbol is absent).
- **MUST** import icons from `package:lucide_icons_flutter/lucide_icons.dart` (except Hecwa's bespoke AI mark `HecwaAiMark` from `lib/core/widgets/hecwa_ai_orb.dart`).
- **MUST** keep imports ordered: Dart SDK → external packages → relative project imports, with zero unused imports (`flutter analyze` must report `0 issues`).

## 2. State Management (`flutter_riverpod`)
- **MUST** use `flutter_riverpod` exclusively (`ConsumerWidget`, `ConsumerStatefulWidget`, `NotifierProvider`, `AsyncNotifierProvider`, `FutureProvider`, `StreamProvider`, `StateProvider`).
- **MUST** inject startup dependencies (`sharedPrefsProvider`, `localDbProvider`) via `ProviderScope(overrides: [...])` in `main.dart` and in tests.
- **MUST** call `ref.invalidate(...)` immediately after mutations that affect derived providers:
  - Dose logged → invalidate `activeProfileDoseLogsProvider`, `activeProfileMedicationsProvider`, `unsyncedCountProvider`.
  - Vital logged → invalidate `activeProfileVitalsProvider`, `unsyncedCountProvider`.
  - Medication edited/saved → invalidate `activeProfileMedicationsProvider`, `totalEstimatedPkrSavingsProvider`, `unsyncedCountProvider`.
  - Profile/diet updated → invalidate `familyProfilesProvider`, `unsyncedCountProvider`.
- **MUST NEVER** hold mutable global singletons for user profile or settings state outside Riverpod.

## 3. Navigation (`go_router`)
- **MUST** use `go_router` (`context.go(...)`, `context.push(...)`, `context.pop()`) for all screen-to-screen navigation.
- **Primary tab switches** (`Home`, `Scan`, `Tracker`, `Profile`) use `context.go(...)`.
- **Detail / modal-feel routes** (`/assistant`, `/scan/result`, `/schedule/review`, `/settings`, `/privacy`, `/notifications`) use `context.push(...)` so Back returns to the exact origin tab.
- `Navigator.of(context).pop(...)` is permitted **ONLY** for dismissing dialogs (`AlertDialog`), `showGeneralDialog` overlays, and modal bottom sheets (`showModalBottomSheet`).

## 4. Async Safety & BuildContext Discipline
- **MUST** check `if (!mounted) return;` after every `await` in a `State` class before calling `setState`, reading `context`, or showing a `SnackBar`.
- **MUST** capture values derived from `context` (e.g. `final currentlyDark = context.isDark;`) **before** any `await` gap to satisfy `use_build_context_synchronously`.
- **MUST** dispose every `TextEditingController`, `ScrollController`, `PageController`, `AnimationController`, `Timer`, and `StreamSubscription` in `dispose()` or `ref.onDispose()`.

## 5. Animation & Performance Rules (30 fps – 120 fps)
- **MUST** drive custom animations from elapsed `Ticker` time (`AnimationController`) — never frame counts — so 30 fps budget Android phones and 120 fps flagship phones share identical wall-clock timing.
- **MUST** wrap animated `CustomPaint` subtrees and swipeable stacks in `RepaintBoundary`.
- **MUST** gate continuous/repeating ambient animations behind `shouldRunAmbientMotion(context)` (`lib/core/widgets/hecwa_ai_orb.dart`) so:
  1. System "Reduce Motion" (`MediaQuery.disableAnimationsOf(context)`) is respected.
  2. Automated widget tests using `tester.pumpAndSettle()` never hang indefinitely on infinite tickers.

## 6. Widget Decomposition & Defensive Code
- Keep `build()` methods clean and shallow; extract cohesive private widgets (`_Header`, `_DateWheel3DPicker`, `_FamilyMemberStackCard`).
- Guard optional Firebase `User` properties (`displayName`, `email`) defensively so mock/fake `User` objects in tests never throw `UnimplementedError`.
- Always specify `maxLines` and `overflow: TextOverflow.ellipsis` on dynamic labels (names, clinic titles, medicine strings, tags) to guarantee zero `RenderFlex` overflows under **Bara Text (`1.28x`)** and **RTL**.

## 7. Cloud Functions (`functions/src/`)
- Strict TypeScript (`npm run build` / `tsc` must pass with 0 errors).
- Always validate `request.auth` on every `onCall` endpoint (`throw new HttpsError("unauthenticated", ...)`).
- Keep global options at `region: "us-central1"`, `minInstances: 0` (scale-to-zero), `maxInstances: 3`.
