# Hecwa — 90-Second DevFest 2026 Buildathon Demo Script

**Target Duration:** 90–105 seconds · **Voice:** Builder's clear voice (English or Urdu) · **Live Web URL:** `https://hecwa-ai.web.app`

---

## Pre-Recording Checklist (2 Minutes Before Recording)
1. Open **https://hecwa-ai.web.app** in a fresh **Incognito Chrome** window (Desktop Split-Screen ready).
2. Keep an **Android device** running Hecwa (signed into the same account or ready for Airplane Mode Offline Gemma + interactive `Taken / Snooze 15m / Skip` notification).
3. Ensure `hecwa-ai` GCP credit billing & Vertex AI API are active so live OCR + Urdu/Pashto audio respond cleanly.

---

## Act 1 — The Problem & Zero-Login Judge Entry (0:00 – 0:15)
* **Screen:** `hecwa-ai.web.app` → Onboarding (show instant switch to **اردو RTL** + **Bara Text** toggle) → click **Try Instant Demo (Ammi Profile)**.
* **Voiceover:**
  > *"Millions of Pakistani families struggle to read handwritten English prescriptions and lab reports for elderly parents—leading to dangerous duplicate medicines and overpaying for brand names. Meet **Hecwa — Health care with AI**, built from one Flutter codebase for Android and Web in Pashto, Urdu, Hindi, and English."*

---

## Act 2 — Multilingual Scan, Deterministic Safety Audit & PKR Savings (0:15 – 0:40)
* **Screen:** Tap the Emerald **Scan** CTA → tap **Al-Shifa Handwritten Parchi** sample.
* **Highlight on Desktop Split-Screen:**
  1. Original handwritten *parchi* left; plain-language localized explanation right.
  2. Tap the circular **Listen** button → play 3 seconds of native Urdu (`ur-PK`) Gemini-TTS audio.
  3. Point to the red **Critical Safety Audit Alert**: *Duplicate Active Salt: Metformin* (*Neodipar* vs *Ammi's active Glucophage*) + *Penicillin Allergy Clash* (*Augmentin*).
  4. Point to the green **Same-Salt Savings** tag (*Norvasc Rs. 445 → Amlod Rs. 145 · Save Rs. 300*) grounded in DRAP Pakistani pricing.
  5. Tap **Agent Trace** to briefly reveal the exact verified tool calls (`get_profile_context`, `check_prescription_safety`, `find_same_salt_alternatives`, `draft_medication_schedule`).
* **Voiceover:**
  > *"When we scan Ammi's parchi, Hecwa's Vertex AI agent calls deterministic clinical tools—catching a duplicate Metformin dose, flagging her Penicillin allergy, showing verified Rs. 300 same-salt savings, reading the explanation aloud in Urdu, and showing every tool step in the Agent Trace."*

---

## Act 3 — Human-in-the-Loop Schedule & Exact Android Alarms (0:40 – 0:58)
* **Screen:** Tap **Review & Confirm Schedule** → uncheck the flagged duplicate medicine, adjust *Subah / Raat* time → tap **Confirm & Set Reminders**.
* **Switch briefly to Android:** Show the schedule syncing live to Android Tracker + tap the **Test Dose Reminder** bell → show the native notification with **Taken / Snooze 15m / Skip** buttons + adherence ring & stock countdown.
* **Voiceover:**
  > *"Nothing saves until a human confirms. Tapping Confirm syncs the schedule to Android in real time and arms exact Subah, Dopahar, and Raat alarms with one-tap Taken, Snooze, and Skip actions."*

---

## Act 4 — Stateful Sehat Assistant, Vital Trends, 1122 & Health Guard (0:58 – 1:18)
* **Screen:** Open **Sehat Assistant**:
  1. Tap `"My fasting sugar jumped from 142 to 195 today"` → show **Vital Logged + Delta Alert** → jump to **Sehat File** showing the live `fl_chart` trend curve crossing the dashed alert threshold.
  2. Tap `"Back pain for 3 days — which specialist & nearby open clinic?"` → show **Care Navigation Card** (specialist without diagnosing, discussion labs, open nearby clinics on Google Maps, and 1-tap **Copy Doctor Handover Note**).
  3. Briefly show off-topic refusal (`"Who won yesterday's cricket match?"`) and the instant red **1122 Emergency Banner**.
* **Voiceover:**
  > *"In Sehat Assistant, conversational sugar updates immediately update our interactive `fl_chart` trends. Symptom questions prepare a Care Navigation Card with open clinics and an English Doctor Handover Note—while strictly declining off-topic prompts and escalating emergencies straight to 1122."*

---

## Act 5 — Airplane Mode Offline SQLite & On-Demand Gemma 3 Edge AI (1:18 – 1:35)
* **Screen (Android):** Toggle **Airplane Mode ON** → purple **Offline Gemma** indicator appears → ask *"When is Ammi's next dose?"* → instant accurate answer from local SQLite + on-device **Gemma 3 270M** (downloaded on demand in Profile Settings, never bundled in APK) + open **Profile** to show cached **Daily Diet Guide** & **Offline Edge AI** manager.
* **Voiceover:**
  > *"Even in Airplane Mode with zero internet, Hecwa checks Ammi's schedule, allergies, same-salt PKR prices, and cached diet guide locally using Android SQLite and on-demand Gemma 3—syncing automatically the moment connectivity returns. Hecwa: safe, multilingual AI healthcare for every Pakistani family."*
