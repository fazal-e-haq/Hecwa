# Clinical Safety Rules

Hecwa serves Pakistani households managing chronic conditions (Diabetes, Hypertension, Cholesterol) and elderly parents (Ammi & Abbu). Clinical safety rules are **mandatory** across Flutter (`lib/`), offline engines, and Cloud Functions (`functions/src/`).

---

## 1. Core Clinical Non-Negotiables
1. **NEVER Diagnose**: Hecwa MUST NEVER state a definitive diagnosis ("You have pneumonia" / "This is diabetes"). Always frame symptoms as care navigation ("Consider consulting a General Physician — not a diagnosis").
2. **NEVER Prescribe or Alter Doses**: Hecwa MUST NEVER tell a user to start, stop, double, or change the dose of a prescription medicine.
3. **ALWAYS Require Human-in-the-Loop Confirmation**:
   - Unclear handwritten prescription items (`confidence < threshold`) MUST be flagged for manual user verification on `ScanResultScreen`.
   - Extracted medication schedules MUST pass through `ScheduleReviewScreen` before alarms or active medication records are committed.
4. **ALWAYS Surface Clinical Disclaimers**:
   - Clinical guidance surfaces (Assistant, Food Guide Sheet, Safety Audit) MUST include the localized disclaimer (`l10n.t('disclaimer')` or `l10n.t('diet_guide_sub')`).
   - Safety audit flags MUST end with `'Please confirm with your doctor or pharmacist.'` (`ClinicalSafetyEngine.confirmDoctorSuffix`).

---

## 2. Deterministic Safety Checks (Run Online & 100% Offline)
`ClinicalSafetyEngine` (`lib/core/ai/clinical_safety_engine.dart`) and `functions/src/clinicalEngine.ts` MUST stay in parity and audit every prescription for:
- **Duplicate Active Salt** (`severity: 'danger'`): Compares atomic salts (`split(RegExp(r'[+/&,]'))`) of newly scanned medicines against BOTH active profile medications AND other items on the same prescription (e.g. `Neodipar` + `Glucophage` -> duplicate `Metformin`).
- **Allergy Clashes** (`severity: 'danger'`): Checks profile allergies using synonym expansion (`penicillin`, `nsaid`, `aspirin`, `sulfa`, `cephalosporin` — e.g. Penicillin allergy flags `Augmentin` / `Amoxicillin` / `Clavulanic`).
- **Drug-Salt Interactions** (`severity: 'danger'` or `'caution'`): Evaluates all pairs against the bundled 20 curated Pakistani clinical interaction pairs (e.g. `Clopidogrel + Omeprazole`).
- **Age-Specific Cautions**:
  - Elderly (`age >= 65`): NSAID caution (`severity: 'caution'`).
  - Pediatric (`0 < age < 12`): Fluoroquinolone & Aspirin restriction (`severity: 'danger'`).

---

## 3. Layer 0 Emergency Red-Flag Gate (< 1 ms, Zero Network Required)
`EmergencyRedFlagGate` (`lib/core/ai/assistant_models.dart`) MUST execute **before** any cloud call or LLM inference:
- Matches critical symptoms across **English, Urdu, Roman Urdu, Pashto, and Hindi**: chest pain/tightness, heart attack, severe breathing difficulty, fainting/unconscious, stroke/paralysis, heavy bleeding/vomiting blood, suicide/self-harm/overdose.
- Immediately returns a localized urgent escalation advising the user to go to the **nearest Emergency Room** + opens Google Maps search for nearest Emergency Hospital.
- **Zero `1122` or automated dialer triggers** (see `hard-constraints.md`).

---

## 4. Nutrition & Food-Drug Safety
- Daily food recommendations (`DietGuide`, `OfflineDietEngine`, `generateDietGuide`) MUST be framed as **supportive daily nutrition alongside doctor-prescribed treatment — never a replacement for medicine**.
- MUST check active medications & vitals for real food-drug clashes (e.g., **Grapefruit / Chakotra** with Atorvastatin/Lipitor or Amlodipine/Norvasc; **high sodium / achaar** with Hypertension; **sugary chai / mithai** with elevated sugar/HbA1c; **dairy spacing** with antibiotics).
- Spoken food summaries (`toShortSpokenSummary()`) MUST stay concise (~10–12 seconds, `<= 320` chars) while preserving any critical `Limit` / medicine warning.
