# Feature: Sehat File (Vitals & Scan Records)

File: `lib/features/records/presentation/sehat_file_screen.dart`

---

## 1. Two-Tab Health Vault
1. **Vitals Tab**:
   - Metric selector: `Sugar`, `BP`, `HbA1c`, `Chol`.
   - Interactive **`fl_chart`** trend graphs (single-line Sugar/HbA1c/Cholesterol, dual-line Systolic/Diastolic BP, safe handling for 1-point baseline readings).
   - Clinical danger threshold overlays & automated baseline delta notes (`VitalTrendEvaluator`).
   - **Manual Vital Entry** sheet + **Glucometer / BP Monitor Photo OCR** (`extractVitalFromMeterPhoto` with graceful fallback to manual confirmation sheet).
2. **Scans Tab**:
   - Chronological scanned prescriptions & lab reports for the active family member.
   - Live keyword search across scan type, localized/English summaries, and extracted JSON.
   - Tap any scan to reopen full `ScanResultScreen`; one-tap delete with confirmation (removes from SQLite, Firestore, and Storage).
