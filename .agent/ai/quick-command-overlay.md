# Long-Press In-Screen Quick Command Overlay

Located in `lib/features/assistant/presentation/hecwa_quick_command_overlay.dart`.

---

## 1. Invocation & Visual Behavior
- Triggered by **long-pressing `HecwaAiFab`** (or the Desktop Assistant rail item).
- Opens via `showHecwaQuickCommandOverlay(context)` (`showGeneralDialog` with translucent backdrop — **stays strictly on the current screen, NEVER navigates away**).
- Renders:
  - Full-screen **`HecwaAiWakeEdgeGlow`** (Siri / Hey Google-style flowing emerald-mint-cyan luminous perimeter stroke & rising bottom wave aura).
  - Animated **`HecwaAiOrb`** with Hecwa's bespoke **`HecwaAiMark`** at its center (`idle`, `listening`, `thinking`, `speaking`).
  - Tap orb or mic button for `speech_to_text` voice dictation, tap a quick chip, or type a command.

---

## 2. Real Live Command Execution (`HecwaCommandExecutor.execute`)
Resolves the active family profile safely (`_resolveActiveProfile(ref)` — awaits `familyProfilesProvider.future` if not yet watched on the current screen) and executes live actions:

| Category | Example Commands | Live Effect |
| :--- | :--- | :--- |
| **Theme** | `"dark mode"`, `"light mode"`, `"toggle theme"` | Updates `appSettingsProvider` live on current screen |
| **Accessibility** | `"bara text"`, `"large text on/off"` | Toggles `setBaraText` (`1.28x`) live |
| **Language** | `"switch to urdu"`, `"pashto"`, `"hindi"`, `"roman urdu"`, `"english"` | Updates `setLanguage` + RTL live |
| **Vital Logging** | `"log bp 128/82"`, `"log sugar 145"` | Saves `VitalRecord` via `syncServiceProvider` & invalidates vitals |
| **Dose Logging** | `"mark next dose taken"`, `"take glucophage"`, `"skip next dose"`, `"dawai le li"` | Logs dose action via `syncServiceProvider` & refreshes Home/Tracker live |
| **Profile Switch** | `"switch to abbu"`, `"switch to ammi"` | Updates `activeProfileIdProvider` live |
| **Food Guide** | `"update food guide"`, `"refresh diet"` | Runs `cloudAgentServiceProvider.refreshDietGuide` |
| **Navigation** | `"open scan"`, `"open tracker"`, `"open settings"`, `"open profile"`, `"open records"`, `"open notifications"`, `"open assistant"` | Closes overlay and navigates cleanly via `GoRouter` |
| **Health Q&A** | Any other medical/health question | Routes through `aiAgentRouterProvider.sendMessage` and displays answer inline |
