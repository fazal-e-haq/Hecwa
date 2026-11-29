# Hecwa — Health care with AI

**GDG Live Pakistan · DevFest 2026 Buildathon (`#AgentsOfChange`)**

> **Live Web Judge Demo (Zero Login):** **https://hecwa-ai.web.app** — click **Try Instant Demo (Ammi Profile)** to test the complete agentic workflow in under 2 minutes.

Hecwa is a stateful, tool-calling, multilingual Pakistani family health AI agent built from **one shared Flutter codebase (Android APK + Flutter Web)**. It helps Pakistani households understand handwritten doctor prescriptions (*parchis*) and English lab reports in **Pashto (`ps`, RTL), Urdu (`ur`, RTL), Roman Urdu (`ur-Latn`), Hindi (`hi`), and English (`en`)**, catches dangerous duplicate salts and allergy clashes before a single dose is taken, surfaces verified cheaper Pakistani same-salt brands in **PKR**, manages human-in-the-loop *Subah / Dopahar / Raat* medication alarms, tracks family BP & sugar trends, routes symptoms to specialists and nearby open clinics, and continues working in **Airplane Mode** using Android SQLite + on-demand **Gemma 3 Edge AI**.

---

## Non-Negotiable Clinical Safety Boundary

> *This information is for guidance only — always consult a qualified doctor or pharmacist.*

* Hecwa **never** diagnoses diseases, prescribes new medicines, alters prescribed doses, or declares a doctor wrong.
* Every safety warning ends with *"Please confirm with your doctor or pharmacist."*
* Low-confidence handwriting (`< 78%`) is surfaced in `unclearItems` for explicit human verification rather than guessed.
* No schedule writes to local SQLite, Cloud Firestore, or Android AlarmManager until the user taps **Confirm & Set Reminders** (strict Human-in-the-Loop gate).
* Critical symptoms across English, Urdu, Roman Urdu, Pashto, and Hindi immediately trigger the deterministic **1122 Emergency Red-Flag Gate** (`tel:1122` + nearest Emergency Room).

---

## Hybrid Cloud + Edge Architecture

```mermaid
flowchart TD
    UI["Shared Flutter UI (Android APK + Flutter Web · Hecwa 2.0 Calm Clinical Theme)"] --> Router{"AiAgentRouter (Online vs Offline)"}
    Router -- "Online (Android & Web)" --> CF["Cloud Functions v2 on Cloud Run (hecwa-ai · us-central1)"]
    CF --> Gemini["Vertex AI Gemini 3.8 Flash (Multimodal + Tool Calling)"]
    CF --> TTS["Vertex AI Gemini 3.8 Flash TTS (ur-PK, ps-AF, hi-IN, en-IN -> WAV)"]
    CF --> Places["Google Places API (New) Proxy (Open Clinics & ERs)"]

    Router -- "Offline (Android Airplane Mode)" --> Gemma["LocalGemmaService (flutter_edge_ai + LiteRT-LM · On-Demand Gemma 3 270M/1B)"]
    Router -- "Deterministic Safety & Schedules" --> Engine["ClinicalSafetyEngine + SQLite (85 PK Brands + 20 Interactions)"]

    UI --> Sync["HecwaSyncService (is_synced = 0 Offline Queue + Realtime Web<->Android Stream)"]
    Sync --> Firestore["Cloud Firestore (Strict Owner-Only firestore.rules)"]
    Sync --> LocalDB["Conditional LocalDB (sqflite Android / SharedPrefs Web)"]
    UI --> Alarms["HecwaNotificationService (Android Exact Alarms: Taken / Snooze 15m / Skip)"]
```

---

## Complete Table of All 11 AI Agent Tools

| # | Tool Name | Where Executed | Exact Role & Clinical Responsibility |
| :- | :--- | :--- | :--- |
| **1** | `get_profile_context` | Cloud Functions v2 + Local SQLite | Loads active family member's age, gender, preferred language, known allergies, chronic conditions, and active medications (`functions/src/index.ts`, `lib/core/ai/ai_agent_router.dart`). |
| **2** | `find_same_salt_alternatives` | Grounded Pakistani DRAP Dataset (`medicines_pk.json`) | Queries 85 verified Pakistani medicine brands by active salt, strength, and form sorted ascending by official PKR price to compute real savings — never invents brands (`functions/src/clinicalEngine.ts`, `lib/core/database/local_db_mobile.dart`). |
| **3** | `check_prescription_safety` | Deterministic Code Engine (Online + Offline) | Cross-checks newly scanned medicines against stored active medications for **duplicate active salts** (e.g., *Neodipar* vs *Glucophage*), **profile allergies** (e.g., *Penicillin* vs *Augmentin*), **20 curated drug-salt interactions** (`interactions.json`), and **elderly NSAID cautions** (`functions/src/clinicalEngine.ts`, `lib/core/ai/clinical_safety_engine.dart`). |
| **4** | `draft_medication_schedule` | Cloud Functions v2 + Dart Engine | Parses Pakistani prescription shorthand (`OD`, `BD`, `TDS`, `QID`, `HS`, `SOS`, `1+0+1`, `1+1+1`, `0+0+1`) into editable *Subah / Dopahar / Raat* draft reminders (`lib/features/tracker/presentation/schedule_review_screen.dart`). |
| **5** | `save_medication_schedule` | **Human-in-the-Loop Gate** (`HecwaSyncService` + `HecwaNotificationService`) | Persists confirmed schedules to SQLite + Cloud Firestore and arms daily exact Android notifications with **Taken / Snooze 15m / Skip** actions strictly after user confirmation (`lib/core/services/notification_service.dart`). |
| **6** | `save_scan_record` | `CloudAgentService` + Firestore + Firebase Storage | Saves structured extraction JSON, localized & English summaries, safety audit, and Agent Trace into the family member's Sehat File with 1-tap full cascade deletion (`lib/core/ai/cloud_agent_service.dart`). |
| **7** | `update_vital_reading` | `sehatAssistantChat` + `HecwaSyncService` + `VitalTrendEvaluator` | Logs BP, Blood Sugar, HbA1c, or Cholesterol from chat, glucometer/BP photo OCR, or manual input; computes delta vs baseline and surfaces elevated threshold guidance (`lib/core/services/tracker_and_vital_analytics.dart`). |
| **8** | `get_vital_trend` | Local SQLite / Firestore + `fl_chart` | Retrieves chronological vital history to plot interactive Blood Sugar, dual-line BP, HbA1c, and Cholesterol trend charts with dashed danger alert bands (`lib/features/records/presentation/sehat_file_screen.dart`). |
| **9** | `find_nearby_care` | Cloud Function v2 `findNearbyCare` + `PlacesService` | Uses `geolocator` (with city fallback) to query Google Places API (New) server-side for up to 3 closest open hospitals, specialist clinics, labs, or pharmacies with ratings and 1-tap Google Maps links (`lib/core/services/places_service.dart`). |
| **10** | `get_today_doses` | `TrackerAnalytics` + Local SQLite | Returns today's scheduled *Subah / Dopahar / Raat* dose slots, `taken / skipped / pending` adherence state, multi-day streaks, and low-stock refill warnings (`lib/core/services/tracker_and_vital_analytics.dart`). |
| **11** | `generate_diet_guide` | Cloud Function v2 `generateDietGuide` + Offline Cache | Generates and caches a localized 4-category Pakistani household daily diet guide (*Cooked Food*, *Fruits*, *Vegetables*, *Limit / Avoid*) with Gemini-TTS audio playback, framed strictly alongside prescribed treatment (`lib/features/profile/presentation/profile_settings_screen.dart`). |

---

## Key Features & Accessibility Highlights

1. **Multilingual Scan & Explain (Mobile + Web Split-Screen):** Camera, gallery, and PDF upload with automatic 3G/4G image compression (`maxWidth: 1280`, quality `85`), progressive-disclosure medicine cards, low-confidence `unclearItems` verification, verified PKR same-salt alternatives, native Urdu (`ur-PK`) & Pashto (`ps-AF`) Gemini-TTS playback, and expandable **Agent Trace**.
2. **Automatic Prescription Safety Audit:** Catches duplicate active salts, allergy clashes, and curated drug interactions both online and offline.
3. **Human-in-the-Loop Medicine Tracker & Exact Android Alarms:** Editable times, food timing, duration & stock steppers, 7-day interactive calendar timeline, adherence ring & streak, automatic stock decrement on `Taken`, reboot-persistent exact Android alarms (`Taken` / `Snooze 15m` / `Skip`), and real-time Web ↔ Android Firestore sync.
4. **Stateful Sehat Assistant & Symptom Care Navigation:** Multilingual voice STT (`speech_to_text`), strict Health-Only Topic Guard, instant `< 1ms` **1122 Emergency Red-Flag Banner**, conversational vital logging, suggested specialist & discussion labs (zero diagnosis), open nearby clinics, and 1-tap copyable **English Doctor Handover Note**.
5. **Sehat File (`fl_chart` + Meter OCR + Search/Delete):** Interactive vital trend charts with danger thresholds, glucometer/BP monitor photo OCR, live keyword scan search, tap-to-reopen past analyses, and 1-tap delete across SQLite, Firestore, and Storage.
6. **Hybrid Online + On-Demand Offline Gemma 3 Edge AI:** Zero-signal Android support backed by SQLite (`is_synced = 0` auto-draining reconnect queue) and optional on-demand download of **Gemma 3 270M (Q8 · ~304 MB)** or **Gemma 3 1B (INT4 · ~555 MB)** via `flutter_edge_ai` + `flutter_edge_ai_litertlm` — **never bundled inside the APK**.
7. **Elderly-First Inclusion:** True **RTL** layout for Urdu & Pashto, **Bara Text (`1.28x`)** global large-font mode verified overflow-free across all 9 screens at `360px` width, and Light-Only Calm Clinical Emerald UI.

---

## Google Cloud & Firebase Services Used (`hecwa-ai`)

All cloud workloads run on GCP/Firebase project **`hecwa-ai`** provisioned with **GDG Live Pakistan Google Cloud Credits**:
* **Vertex AI (`aiplatform.googleapis.com`):** `gemini-3.8-flash` (multimodal prescription/lab reasoning & stateful assistant) and `gemini-3.8-flash-tts` (native `ur-PK`, `ps-AF`, `hi-IN`, `en-IN` audio synthesis).
* **Firebase Cloud Functions v2 (Cloud Run, `us-central1`, `minInstances: 0`):** `analyzeDocumentAgent`, `synthesizeSpeech`, `findNearbyCare`, `generateDietGuide`, `sehatAssistantChat`.
* **Cloud Firestore:** Strictly isolated per-user subcollections (`users/{uid}/profiles/{profileId}/...`) guarded by schema-validated owner-only [firestore.rules](firestore.rules).
* **Firebase Authentication:** Google Sign-In + Anonymous Auth (powering Zero-Login Web Try Demo).
* **Firebase Hosting:** Live Flutter Web deployment at **https://hecwa-ai.web.app**.
* **Firebase Storage & Google Places API (New):** Scoped scan image storage ([storage.rules](storage.rules)) and server-side nearby open care discovery.

---

## Local Setup, Tests & Build Verification

### Prerequisites
* Flutter `3.50+` / Dart `3.14+`
* Node.js `22+` (for Cloud Functions v2 in `functions/`)

### Run Static Analysis, Unit/Widget Tests & Builds
```bash
# Install Flutter dependencies
flutter pub get

# Static analysis (must report 0 issues)
flutter analyze

# Full unit, SQLite, clinical safety, sync, fl_chart, and 9-screen RTL + Bara Text QA test suite
flutter test

# Cloud Functions TypeScript clinical safety unit tests
cd functions && npm test && cd ..

# Build Flutter Web release
flutter build web --release

# Build Android Release APK (Gemma weights are NEVER bundled — downloaded on demand in Settings)
flutter build apk --release
```

### Demo Script
See [docs/DEMO_SCRIPT.md](docs/DEMO_SCRIPT.md) for the exact 5-act 90-second DevFest Buildathon demo script.
