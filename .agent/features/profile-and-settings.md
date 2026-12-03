# Feature: Profile & Settings

Files:
- `lib/features/profile/presentation/profile_settings_screen.dart`
- `lib/features/profile/presentation/settings_screen.dart`
- `lib/features/profile/presentation/offline_ai_screen.dart`
- `lib/features/profile/presentation/privacy_screen.dart`

---

## 1. Profile Screen (`ProfileSettingsScreen`)
- **AppBar**: Clean title + circular **`Settings`** icon button (`LucideIcons.settings` -> `context.push('/settings')`). `showBackButton: false`, zero theme icons or `userPlus` icons in AppBar.
- **User Account Card**: Single elevated surface showing the signed-in account avatar/name/email (defensively guarded for null/mock users), member count, and the horizontal family avatar strip with **`Add Profile` (`LucideIcons.plus`) ALWAYS first** (even when `profiles` is empty).
- **Tilted Family Member Stack**: Positioned cleanly outside the User Card (below on Mobile/Small Tablet, side-by-side on Big Tablet/Desktop `>= 760px` — zero nested cards!).
  - Uses `HecwaTiltedCardStack<FamilyProfile>` so swiping left/right switches `activeProfileIdProvider` live across the entire app, synced bidirectionally with the avatar strip.
  - Front card shows name, relation, age, AI language, conditions, allergy `SemanticTag`, and quick Edit / Delete actions.

---

## 2. Settings Screen (`SettingsScreen`)
Full-screen pushed route preserving Profile underneath (`showNavigation: false`, `showAiFab: false`):
- **Appearance & Accessibility**:
  - **Dark Mode** switch (`appSettingsProvider.notifier.toggleDarkMode`) — preserves router stack without resetting!
  - **Bara Text (Large Font)** switch (`setBaraText`, `1.28x` typography)
  - **App Language** bottom sheet (all 5 languages: English, Urdu, Pashto, Hindi, Roman Urdu)
- **AI, Privacy & Care**:
  - **Offline Edge AI (Gemma 3)** → `/settings/offline-ai`
  - **Privacy & Data** → `/privacy` (chat history clear & private family vault info)
  - **Reminders & Notifications** → `/notifications`
  - **Cloud Sync** → live `unsyncedCountProvider` status + one-tap `syncPendingRecords()`
  - **About Hecwa** → version & clinical disclaimer dialog
- **Sign Out Confirmation Dialog**:
  - Tapping **Sign Out** MUST open **`AlertDialog`** (`Sign out of Hecwa?` with `Cancel` and danger `Sign Out` button) before clearing local user data (`clearUserData()`), signing out of Firebase Auth, and navigating to `/auth`.
  - **MUST NOT** include a "Replay onboarding" option.
