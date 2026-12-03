# Hecwa `.agent` Engineering Specification

> **MANDATORY FOR ALL AI AGENTS:** Read `rules/hard-constraints.md` and `rules/clinical-safety.md` **BEFORE** modifying any file in this repository. Never assume or guess architecture, theme tokens, or UX rules — every file below is the authoritative source of truth.

---

## Quick Reading Order for AI Agents
1. **Non-Negotiable Rules** → `rules/`
2. **Design System & Anti-AI-Slop UX** → `design-system/`
3. **Architecture & Data Flow** → `architecture/`
4. **AI Pipelines & Quick Commands** → `ai/`
5. **Screen-by-Screen Contracts** → `features/`
6. **Product Context & Stack** → `context/`

---

## Folder Index

### `rules/` — Mandatory Guardrails
- [`rules/hard-constraints.md`](rules/hard-constraints.md) — Absolute MUST / MUST NEVER rules (no `1122`, no GoogleFonts, no nested cards, no AI slop, swipe-only onboarding, sign-out dialog)
- [`rules/clinical-safety.md`](rules/clinical-safety.md) — Never diagnose/prescribe, duplicate salt, allergy, interaction & food-drug rules
- [`rules/coding-standards.md`](rules/coding-standards.md) — Dart, Flutter, `material_ui`, Riverpod, GoRouter, async & 30–120 fps rules
- [`rules/localization-rtl.md`](rules/localization-rtl.md) — 5 languages (`en`, `ur`, `ps`, `hi`, `ur-Latn`), RTL layout & Bara Text (`1.28x`) rules
- [`rules/testing-verification.md`](rules/testing-verification.md) — Mandatory `flutter analyze`, `flutter test`, `npm test` gates & viewport matrix

### `design-system/` — Visual Language & Responsiveness
- [`design-system/tokens-and-themes.md`](design-system/tokens-and-themes.md) — Exact `HecwaColors` Light & Dark hex values & `IBMPlexSans` typography
- [`design-system/ux-principles.md`](design-system/ux-principles.md) — Anti-AI-slop, calm human UX, grouped surfaces & concise caregiver summaries
- [`design-system/components.md`](design-system/components.md) — `HecwaSurface`, `HecwaTiltedCardStack`, `HecwaAiMark`, `HecwaAiOrb`, `BouncyTap`, `SemanticTag`
- [`design-system/navigation.md`](design-system/navigation.md) — 4-tab `HecwaBottomBar`, `HecwaSideBar`, `HecwaAppBar`, dual-action `HecwaAiFab`, Desktop rail
- [`design-system/responsive-breakpoints.md`](design-system/responsive-breakpoints.md) — Compact Mobile, Mobile, Small Tablet, Big Tablet & Desktop contracts

### `architecture/` — System Structure
- [`architecture/overview.md`](architecture/overview.md) — Offline-first layered architecture & parity guarantees
- [`architecture/folder-map.md`](architecture/folder-map.md) — Complete `lib/`, `functions/`, `assets/`, `test/` directory map
- [`architecture/state-management.md`](architecture/state-management.md) — Riverpod providers, invalidation rules & `SharedPreferences` keys
- [`architecture/routing.md`](architecture/routing.md) — GoRouter route tree, `ShellRoute`, transitions & stability rules
- [`architecture/database-and-sync.md`](architecture/database-and-sync.md) — SQLite/Web `LocalDbRepository`, Firestore schema & offline sync queue
- [`architecture/cloud-functions.md`](architecture/cloud-functions.md) — Firebase Functions v2 (`us-central1`) endpoints & Vertex AI models

### `ai/` — Hybrid Cloud + Offline Intelligence
- [`ai/assistant-router.md`](ai/assistant-router.md) — Layer 0 Emergency Gate, Layer 1 Vertex AI Gemini 3.8 Flash, Layer 2 Offline Gemma / SQLite
- [`ai/clinical-engine.md`](ai/clinical-engine.md) — Deterministic `ClinicalSafetyEngine`, Pakistani dose shorthand & `OfflineDietEngine`
- [`ai/quick-command-overlay.md`](ai/quick-command-overlay.md) — Long-press `HecwaAiFab` Siri/Google-style in-screen overlay & `HecwaCommandExecutor`
- [`ai/offline-gemma.md`](ai/offline-gemma.md) — On-device Gemma 3 LiteRT-LM Android lifecycle & context injection
- [`ai/scan-and-diet-pipeline.md`](ai/scan-and-diet-pipeline.md) — Document compression, Vision scan, auto vital extraction & concise diet refresh

### `features/` — Screen Specifications
- [`features/onboarding-and-auth.md`](features/onboarding-and-auth.md) — Cardless curved-circle Onboarding (button-only + swipe-to-start) & Auth
- [`features/home-and-food.md`](features/home-and-food.md) — Home Dashboard, Dose Stack, tilted swipeable Recommended Food deck & ~10s audio guide
- [`features/scan.md`](features/scan.md) — Scan Hub capture studio & split-screen Scan Result
- [`features/tracker.md`](features/tracker.md) — 3D horizontal wheel date picker, inline adherence bar, grouped Timeline & Medicines
- [`features/assistant.md`](features/assistant.md) — Card-free Hecwa Assistant chat, voice STT/TTS, Quick AI & Teach-Back
- [`features/records.md`](features/records.md) — Sehat File (`fl_chart` vitals, meter OCR, scan search & delete)
- [`features/profile-and-settings.md`](features/profile-and-settings.md) — Profile User Card + tilted family stack; Settings Dark Mode, Bara Text, Language & Sign-Out dialog

### `context/` — Product & Operations
- [`context/app-overview.md`](context/app-overview.md) — Product mission, Pakistani family personas & core problems solved
- [`context/tech-stack.md`](context/tech-stack.md) — Verified `pubspec.yaml` & `functions/` package versions
- [`context/deployment.md`](context/deployment.md) — Web/Hosting, Android APK/AAB, Cloud Functions & Firestore deploy commands
