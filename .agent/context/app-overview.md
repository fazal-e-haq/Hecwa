# Hecwa — App Overview & Product Context

**Hecwa** (*"Health care with AI"*) is a multilingual, offline-first family health companion designed specifically for Pakistani households (Android, iOS, and Flutter Web).

---

## Target Users
- **Family Caregivers** (adult children managing prescriptions, lab reports, and medicine budgets for aging parents).
- **Elderly Parents (Ammi & Abbu)** managing chronic conditions (Type 2 Diabetes, Hypertension, High Cholesterol) who need clear Urdu/Pashto/Hindi/Roman Urdu voice guidance and **Bara Text (`1.28x`)** readability.

## Core Problems Solved
1. **Illegible Handwritten Prescriptions ("Parchis")**: Digitizes Pakistani prescriptions and English lab slips, flags unclear handwriting for human confirmation, and explains every medicine in plain local language + audio.
2. **Medication Safety Gaps**: Automatically detects duplicate active salts across brands (e.g. `Neodipar` + `Glucophage`), allergy clashes (e.g. Penicillin + `Augmentin`), drug-salt interactions, and age cautions — even 100% offline.
3. **High Medicine Costs**: Identifies verified cheaper Pakistani same-salt alternatives sorted by official PKR prices.
4. **Daily Adherence & Vitals**: 3D wheel medication tracker (Subah / Dopahar / Raat) with exact Android alarms, stock alerts, `fl_chart` BP/Sugar/HbA1c/Cholesterol trends, and personalized Pakistani household food recommendations with ~10s concise spoken summaries.
5. **Low Connectivity & Zero-Signal Reliability**: Offline SQLite vault, background Firestore sync, deterministic local safety/nutrition engines, and optional on-device **Gemma 3 LiteRT-LM** on Android.
