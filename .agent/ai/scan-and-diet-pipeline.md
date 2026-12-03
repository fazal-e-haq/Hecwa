# Scan & Personalized Food Pipeline

Orchestrated by `CloudAgentService` (`lib/core/ai/cloud_agent_service.dart`).

---

## 1. Document Scan Flow (`ScanHubScreen` -> `CloudAgentService.analyzeDocument`)
1. **Document Type Hint**: User optionally selects `Auto`, `Prescription`, or `Lab Report` (`_ScanDocumentMode`) on `ScanHubScreen`.
2. **Capture / Upload**: Camera (`image_picker`), Gallery (`image_picker`), PDF/Image (`file_picker`), or preloaded Pakistani demo samples (`sample_parchi_1.jpg`, `sample_lab_report_1.jpg`).
3. **3G/4G Compression**: `ImageCompressionService.compressForScan(rawBytes)` shrinks large phone photos before upload and reports `Optimized X KB -> Y KB`.
4. **Cloud Vertex AI Analysis**: Calls `analyzeMedicalDocument` with active profile context + active meds; receives structured medicines, unclear handwriting flags, lab tests, safety audit, PKR same-salt alternatives, draft schedule, and `AgentTraceEntry[]`.
5. **Offline Demo Fallback**: `runOfflineDemoSampleAudit(...)` runs deterministic `ClinicalSafetyEngine` + sample extraction 100% offline.
6. **Auto Persistence**:
   - Saves `ScanRecord` locally & queues sync.
   - Auto-extracts numeric lab values (`sugar`, `hba1c`, `cholesterol`) into `VitalRecord`s for `SehatFileScreen` graphs.
   - Automatically triggers **`refreshDietGuide(...)`** using the freshly scanned report so `FamilyProfile.dietGuide` updates live!

---

## 2. Concise Diet Guide Generation (`refreshDietGuide`)
- Online: Calls Cloud Function `generateDietGuide` (Vertex AI `gemini-3.8-flash`), which enforces concise 1-sentence fields.
- Offline / Failover: Seamlessly falls back to `OfflineDietEngine.buildPersonalizedGuide(...)`.
- Stores v2 structured `DietGuide` (`<= 12` keys) on `FamilyProfile.dietGuide`, updates `localDb`, syncs to Firestore, and invalidates `familyProfilesProvider`.
- Every `FoodRecommendationItem` exposes `shortAiSummary`, `shortPortion`, `shortBestTime`, and `toShortSpokenSummary()` (~10–12s audio via Vertex AI Neural TTS or offline `FlutterTts`).
