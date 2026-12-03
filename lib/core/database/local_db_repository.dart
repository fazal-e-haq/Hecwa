import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/hecwa_models.dart';

/// Platform-agnostic local database contract.
/// Implemented via SQLite (`sqflite`) on Android/IO and SharedPreferences +
/// in-memory JSON adapter on Flutter Web via conditional exports.
abstract class LocalDbRepository {
  Future<void> init();

  // Profiles
  Future<List<FamilyProfile>> getProfiles();
  Future<void> upsertProfile(FamilyProfile profile);
  Future<void> deleteProfile(String profileId);

  // Medications
  Future<List<MedicationRecord>> getMedications(String profileId);
  Future<List<MedicationRecord>> getAllMedications();
  Future<void> upsertMedication(MedicationRecord medication);
  Future<void> deleteMedication(String medId);

  // Dose Logs
  Future<List<DoseLogRecord>> getDoseLogs(String profileId);
  Future<void> upsertDoseLog(DoseLogRecord log);

  // Vitals
  Future<List<VitalRecord>> getVitals(String profileId, {String? type});
  Future<void> upsertVital(VitalRecord vital);

  // Scans
  Future<List<ScanRecord>> getScans(String profileId);
  Future<void> upsertScan(ScanRecord scan);
  Future<void> deleteScan(String scanId);

  // Intelligent Health Memories (offline-first + synced when online)
  Future<List<HealthMemoryRecord>> getHealthMemories(String profileId);
  Future<void> upsertHealthMemory(HealthMemoryRecord memory);
  Future<void> deleteHealthMemory(String memoryId);

  // Local Chat Thread Titles (SQLite drawer index; messages sync online)
  Future<List<LocalChatThreadRecord>> getChatThreads(String profileId);
  Future<void> upsertChatThread(LocalChatThreadRecord thread);
  Future<void> deleteChatThread(String threadId);

  // Seeded Pakistani clinical datasets (works 100% offline)
  Future<List<MedicineCatalogItem>> searchMedicines(String query);
  Future<List<DrugInteractionPair>> getAllInteractions();
  Future<int> getMedicineCount();
  Future<int> getInteractionCount();

  // Offline Sync Queue
  Future<int> getUnsyncedCount();
  Future<List<FamilyProfile>> getUnsyncedProfiles();
  Future<List<MedicationRecord>> getUnsyncedMedications();
  Future<List<DoseLogRecord>> getUnsyncedDoseLogs();
  Future<List<VitalRecord>> getUnsyncedVitals();
  Future<List<ScanRecord>> getUnsyncedScans();
  Future<List<HealthMemoryRecord>> getUnsyncedHealthMemories();
  Future<void> markRecordSynced(String table, String id);

  // Sign-out cleanup (preserves seeded medicines & interactions)
  Future<void> clearUserData();
}

/// Overridden in `main.dart` after bootstrapping the platform database.
final localDbProvider = Provider<LocalDbRepository>((ref) {
  throw UnimplementedError('localDbProvider must be overridden in main.dart');
});
