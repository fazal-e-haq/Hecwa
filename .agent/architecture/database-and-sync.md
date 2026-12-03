# Database, Offline Storage & Cloud Sync

---

## 1. Local Database (`LocalDbRepository`)
- Contract: `lib/core/database/local_db_repository.dart`
- **Android / IO**: `lib/core/database/local_db_mobile.dart` backed by `sqflite` (`sqflite_common_ffi` in pure Dart tests).
- **Flutter Web**: `lib/core/database/local_db_web.dart` backed by `SharedPreferences` + in-memory JSON store via conditional exports.
- **Seeded Offline Clinical Datasets** (preserved across Sign Out via `clearUserData()`):
  - `assets/data/` → **85 Pakistani medicines** (brands, salts, strengths, official PKR prices, allergy groups)
  - `assets/data/` → **20 curated drug-salt interaction pairs**

### Local Tables (All Track `is_synced` for Offline Queue)
1. `profiles` — `FamilyProfile` (including `dietGuide` JSON map)
2. `medications` — `MedicationRecord` (brand, salt, doseCode, times, withFood, stock, active, estimatedPkrSavings)
3. `dose_logs` — `DoseLogRecord` (status: `'taken' | 'skipped' | 'pending'`)
4. `vitals` — `VitalRecord` (type: `'sugar' | 'bp' | 'hba1c' | 'cholesterol'`, value, secondaryValue, unit, source)
5. `scans` — `ScanRecord` (type, summaryLocalized, summaryEn, extracted JSON)

---

## 2. Cloud Firestore Hierarchy (`firestore.rules`)
```
users/{uid}/
  └── profiles/{profileId}/
        ├── (document fields: name, relation, age, gender, preferredLanguage, allergies, conditions, dietGuide[<=30 keys], updatedAt)
        ├── medications/{medId}   (withFood: bool, startDate: ISO-8601 String, updatedAt: ISO-8601 String)
        ├── doseLogs/{logId}      (ONLY 'taken' or 'skipped'; 'pending' deletes remote doc!)
        ├── vitals/{vitalId}
        └── scans/{scanId}
```

### Strict Firestore Schema Rules
- `MedicationRecord.toFirestore()` MUST serialize `withFood` as `bool`, `startDate` and `updatedAt` as ISO-8601 strings, and omit client-only `estimatedPkrSavings`.
- Marking a dose `'pending'` locally MUST delete the remote `doseLogs/{logId}` doc (never write `'pending'` to Firestore).
- `FamilyProfile.dietGuide` MUST remain `<= 12` top-level keys (well within the `30` key rules cap).

---

## 3. Offline Sync Lifecycle (`HecwaSyncService` + `syncCoordinatorProvider`)
1. Every write persists locally first (`is_synced = 0`), then attempts Firestore upload if signed in & online.
2. When `connectivityOnlineProvider` transitions offline → online, `syncCoordinatorProvider` calls `syncService.syncPendingRecords()` and invalidates all affected providers.
3. Active profile subscribes to live Firestore `medications` snapshots so schedules confirmed on Flutter Web sync immediately to Android and schedule exact alarms via `HecwaNotificationService`.
4. Android notification actions (`Taken` / `Skip`) flow back into `syncService.logDoseAction(...)` with automatic stock decrement/restore.
