# Deterministic Clinical & Nutrition Engines

Both engines run 100% deterministically in pure Dart with zero network dependency.

---

## 1. `ClinicalSafetyEngine` (`lib/core/ai/clinical_safety_engine.dart`)
- **`auditPrescription({newMeds, profile, activeMedications})`**:
  1. Enriches scanned medicines against the bundled 85-medicine Pakistani catalog (`LocalDbRepository.searchMedicines`).
  2. **Duplicate Active Salt**: Splits multi-salt formulations (`[+/&,]`) and flags overlaps against active medications AND within the same prescription (`severity: 'danger'`).
  3. **Allergy Clash**: Matches `profile.allergies` using synonym tables (`penicillin`, `nsaid`, `aspirin`, `sulfa`, `cephalosporin`).
  4. **Drug-Salt Interactions**: Evaluates all new-vs-active and new-vs-new pairs against the 20 bundled interaction pairs (`high -> danger`, otherwise `caution`).
  5. **Age Cautions**: `age >= 65` NSAID caution; `0 < age < 12` fluoroquinolone/aspirin restriction.
  6. Appends `'Please confirm with your doctor or pharmacist.'` to every flag.
- **`parseDoseCode(String rawCode)`**:
  - Decodes Pakistani shorthand codes into concrete Subah / Dopahar / Shaam / Raat times:
    - Numeric (`1+0+1`, `1+1+1`, `0+0+1`, `0.5+0+0.5`) → `08:00`, `14:00`, `20:00`
    - `OD` → `08:00` (Subah)
    - `BD` / `BID` / `2X` → `08:00`, `20:00` (Subah, Raat)
    - `TDS` / `TID` / `3X` → `08:00`, `14:00`, `21:00` (Subah, Dopahar, Raat)
    - `QID` / `4X` → `08:00`, `13:00`, `18:00`, `22:00`
    - `HS` / `NIGHT` / `RAAT` → `21:30` (Raat)
    - `SOS` / `PRN` → `09:00` (As Needed)

---

## 2. `OfflineDietEngine` (`lib/core/ai/offline_diet_engine.dart`)
- **`buildPersonalizedGuide({profile, activeMedications, recentVitals, latestScan, languageCode})`**:
  - Extracts clinical signals: Diabetes (conditions, Metformin/Glimepiride/Insulin, Sugar >= 126, HbA1c >= 6.5), Hypertension (conditions, Amlodipine/Losartan, BP >= 135/85), High Cholesterol (Atorvastatin/Lipitor/Rosuvastatin, Chol >= 200), Gastric/Antibiotic, Low Hemoglobin (< 12.0).
  - Builds a structured v2 `DietGuide` (`cookedFood`, `fruits`, `vegetables`, `limitAvoid`) with real Pakistani household foods (Moong Daal, Jau ka Daliya, Guava/Amrood, Apple with peel, Anaar, Karela/Bhindi, Palak, Kachumber Salad, Achaar, Sugary Chai/Mithai, Grapefruit/Chakotra for statin/amlodipine clash, Fried Paratha).
  - Produces `shortAiSummary`, `shortPortion`, `shortBestTime`, and **`toShortSpokenSummary()`** (~10–12 seconds max for busy users).
