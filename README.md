# Hecwa — Health care with AI

**GDG Live Pakistan · DevFest 2026 Buildathon (`#AgentsOfChange`)**

Hecwa is a multilingual Pakistani family health AI agent built from one shared Flutter codebase (**Android APK + Flutter Web**). It reads handwritten prescriptions (*parchis*) and English lab reports, runs deterministic code-level duplicate-salt & allergy safety audits, surfaces verified cheaper Pakistani same-salt alternatives in PKR, confirms human-in-the-loop *Subah / Dopahar / Raat* medication alarms, routes symptoms to specialists & nearby open clinics, and continues working offline with Android SQLite + on-demand Gemma 3 Edge AI.

---

## Live Links & Identifiers
- **Firebase / GCP Project:** `hecwa-ai`
- **Live Web Demo:** `https://hecwa-ai.web.app` (Zero-Login **Try Instant Demo** with pre-seeded *Ammi* profile)
- **Android Package ID:** `com.hecwa.app`
- **Supported Languages:** Pashto (`ps`), Urdu (`ur`), Hindi (`hi`), English (`en`), Roman Urdu (`ur-Latn`) — including live RTL support & *Bara Text* elderly accessibility mode

---

## Architecture (Feature-First + Lightweight MVVM)
- **State & Navigation:** `flutter_riverpod` (`Notifier` / `AsyncNotifier`) + `go_router` responsive mobile/web shell
- **Local Offline Persistence:** Conditional export (`lib/core/database/local_db.dart`) routing Android/IO to `sqflite` (`local_db_mobile.dart`) with `is_synced` queue columns and Flutter Web to `local_db_web.dart`
- **Cloud Persistence & Auth:** Firebase Authentication (Google Sign-In + Anonymous Auth) + Cloud Firestore locked down via strict owner-only `firestore.rules`
- **Seeded Grounded Datasets:**
  - `assets/data/medicines_pk.json` — 85 verified Pakistani medicine brands with active salts, strengths, DRAP registration numbers, and PKR prices
  - `assets/data/interactions.json` — 20 curated clinical drug-salt interaction pairs
  - `assets/demo_samples/` — realistic Pakistani prescription (`sample_parchi_1.jpg`) and pathology lab report (`sample_lab_report_1.jpg`)

---

## Clinical Safety Boundary
> *This information is for guidance only — always consult a qualified doctor or pharmacist.*

Hecwa never diagnoses diseases, prescribes new medicines, alters doses, or declares a doctor wrong. Emergencies immediately escalate to **1122**.

---

## Local Development & Verification
```bash
flutter pub get
flutter analyze
flutter test
flutter build web --release
```
