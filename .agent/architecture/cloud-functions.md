# Cloud Functions v2 & Vertex AI Backend

Located in `functions/src/index.ts` (TypeScript, Firebase Functions v2, deployed to `us-central1` on GCP project `hecwa-ai`).

---

## 1. Global Runtime Guardrails
- `region: "us-central1"`
- `minInstances: 0` (scale-to-zero → `$0` idle cost)
- `maxInstances: 3`
- Authentication mandatory on every `onCall` endpoint (`if (!request.auth) throw new HttpsError("unauthenticated", ...)`).

---

## 2. Vertex AI Model Configuration (Nov 2026 Stable Models)
- **Primary Agent / Vision / Diet Model**: `gemini-3.8-flash`
- **Fallback Agent Model**: `gemini-3.5-flash`
- **Primary Neural TTS Model**: `gemini-3.8-flash-tts` (output wrapped in universal WAV via `pcmToWavBuffer` in `wavHelper.ts`)
- **Fallback Neural TTS Model**: `gemini-3.8-flash-lite-tts`

---

## 3. Callable Endpoints (`functions/src/index.ts`)
1. **`analyzeMedicalDocument`**: Multimodal Vision + clinical tool pipeline for handwritten Pakistani prescriptions (parchis) and lab reports. Extracts medicines, unclear handwriting items, lab values, runs `checkPrescriptionSafety`, `findSameSaltAlternatives`, and `draftMedicationSchedule`, and returns structured `DocumentAnalysisResult` + `AgentTraceStep[]`.
2. **`sehatAssistantChat`**: Multilingual family health assistant with profile context, tool-calling trace, conversational vital extraction (`vitalLogged`), Care Navigation (`specialistType`, `discussionLabs`, `doctorHandoverEn`), and strict health-only + clinical safety system instructions (zero `1122` mentions).
3. **`synthesizeSpeech`**: Vertex AI Gemini Neural TTS supporting `ur-PK`, `ps-AF`, `hi-IN`, `en-IN` returning base64 WAV audio (client falls back seamlessly to on-device `FlutterTts` if offline).
4. **`generateDietGuide`**: Generates structured 4-category (`cookedFood`, `fruits`, `vegetables`, `limitAvoid`) Pakistani household daily food guide incorporating profile conditions, allergies, active medications, recent vitals, and latest scanned reports. Prompt strictly enforces **short, crisp, scannable fields** (~1 sentence per field) for busy users.

---

## 4. Server-Side Clinical Engine (`functions/src/clinicalEngine.ts`)
- Mirrors `lib/core/ai/clinical_safety_engine.dart`:
  - `checkPrescriptionSafety`
  - `findSameSaltAlternatives` (sorted ascending by official PKR price)
  - `draftMedicationSchedule` (decodes `OD/BD/TDS/QID/HS/1+0+1/1+1+1/0+0+1`)
- Verified via `cd functions; npm test` (`tsc && node --test lib/clinicalEngine.test.js` — 4/4 tests).
