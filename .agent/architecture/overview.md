# Architecture Overview

Hecwa uses a **Feature-First, Offline-First Modular Architecture** built on Flutter, Riverpod, GoRouter, platform-split local storage (SQLite on Android/IO, JSON/SharedPreferences on Web), and Firebase Functions v2 + Vertex AI.

---

## High-Level Layers

```
┌──────────────────────────────────────────────────────────────────────┐
│ Presentation Layer (lib/features/*/presentation/)                    │
│  HecwaShellScreen + HecwaResponsiveLayout (Mobile / Tablet / Desktop)│
├──────────────────────────────────────────────────────────────────────┤
│ State & Coordination Layer (lib/core/state/app_providers.dart)       │
│  Riverpod Providers + syncCoordinatorProvider (reconnect & alarms)   │
├──────────────────────────────────────────────────────────────────────┤
│ Domain, AI & Clinical Safety Layer (lib/core/ai/, lib/core/services/)│
│  AiAgentRouter · ClinicalSafetyEngine · OfflineDietEngine ·          │
│  HecwaCommandExecutor · CloudAgentService · VoiceService · Places    │
├──────────────────────────────────────────────────────────────────────┤
│ Local Persistence Layer (lib/core/database/)                         │
│  LocalDbRepository -> SQLite (Android/IO) | SharedPrefs Cache (Web)  │
│  Bundled 85 Pakistani Medicines + 20 Drug-Salt Interactions          │
├──────────────────────────────────────────────────────────────────────┤
│ Cloud Backend Layer (Firebase + functions/src/)                      │
│  Firebase Auth · Firestore · Storage · Cloud Functions v2 (Vertex AI)│
└──────────────────────────────────────────────────────────────────────┘
```

---

## Key Architectural Principles
1. **Offline-First Source of Truth**: UI reads from `LocalDbRepository` first so every screen (Home, Tracker, Sehat File, Profile, Offline Safety Audit, Offline Gemma) opens instantaneously even with zero mobile signal.
2. **Eventual Cloud Sync**: Local writes mark `is_synced = 0`. `syncCoordinatorProvider` listens to `connectivityOnlineProvider` and drains pending records to Firestore automatically upon reconnect, while subscribing to live Firestore medication updates so Web-confirmed schedules trigger exact Android alarms in real time.
3. **Deterministic Clinical Parity**: Both Dart (`ClinicalSafetyEngine`, `OfflineDietEngine`) and TypeScript (`functions/src/clinicalEngine.ts`) run identical duplicate-salt, allergy, interaction, and dosage shorthand rules.
4. **Platform-Safe Conditional Exports**: SQLite (`local_db_mobile.dart` vs `local_db_web.dart`), On-Device Gemma (`local_gemma_io.dart` vs `local_gemma_web.dart`), and Live Camera (`camera_frame_io.dart` vs `camera_frame_web.dart`) isolate native plugins cleanly so Flutter Web compiles with zero stub crashes.
