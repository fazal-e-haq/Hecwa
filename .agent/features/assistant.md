# Feature: Hecwa Assistant (Full Chat, Voice, Quick AI & Teach-Back)

Files:
- `lib/features/assistant/presentation/assistant_screen.dart`
- `lib/features/assistant/presentation/hecwa_quick_command_overlay.dart`
- `lib/features/assistant/presentation/live_talk_screen.dart`
- `lib/features/assistant/presentation/teach_back_screen.dart`
- `lib/features/assistant/presentation/voice_waveform.dart`

---

## 1. Full Hecwa Assistant (`AssistantScreen`)
- **Naming & Chrome**: Titled **`Hecwa Assistant`** (`l10n.t('sehat_assistant')`). **No Cloud Gemini subtitle, no suggestion chips on open, no bottom bar on mobile.**
- **Navigation**: Pushed via `HecwaAiFab` tap (`_slideUpFadePage`); Back button pops directly to the origin tab (`context.canPop() ? context.pop() : context.go('/home')`).
- **Card-Free AI Answers**: User messages appear in emerald bubbles; AI responses render **directly on the canvas with zero card chrome and zero engine-name headers**.
- **Inline Capabilities**:
  - Multilingual voice dictation (`speech_to_text`) & audio playback (`VoiceService` — Vertex AI Gemini Neural TTS with offline `FlutterTts` fallback).
  - Conversational vital logging with live delta alert + shortcut to Sehat File.
  - Symptom Care Navigation (Suggested Specialist, Discussion Labs, Open Nearby Care via Google Places/Maps, one-tap Copyable English Doctor Handover Note).
  - Collapsible `Agent Trace` row showing verified tool steps and timings.
  - Emergency Red-Flag responses show Nearest Emergency Room Maps button (zero `1122` references).

---

## 2. Long-Press Quick AI Overlay (`hecwa_quick_command_overlay.dart`)
- Invoked by **long-pressing `HecwaAiFab`** from any screen without navigating away.
- Displays Siri / Hey Google-style **`HecwaAiWakeEdgeGlow`** + animated **`HecwaAiOrb`** (with bespoke **`HecwaAiMark`**) and executes live in-app commands (`HecwaCommandExecutor`).

---

## 3. Teach-Back Comprehension Practice (`TeachBackScreen`)
- Guided practice helping patients/caregivers confirm they understand their medication instructions in their preferred language (including Urdu voice playback & dictation), and save confirmed pharmacist questions privately.
