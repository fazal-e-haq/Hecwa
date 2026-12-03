import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/hecwa_models.dart';
import 'local_db_repository.dart';

/// Creates the Flutter Web-safe [LocalDbRepository] (zero `sqflite` imports).
LocalDbRepository createPlatformLocalDb({
  String? customDbPath,
  Future<String> Function(String assetPath)? assetLoader,
}) {
  return LocalDbWeb(assetLoader: assetLoader);
}

/// Flutter Web local repository backed by SharedPreferences + in-memory JSON
/// cache paired with Firestore offline persistence.
class LocalDbWeb implements LocalDbRepository {
  LocalDbWeb({this.assetLoader});

  final Future<String> Function(String assetPath)? assetLoader;

  bool _initialized = false;
  SharedPreferences? _prefs;

  final Map<String, FamilyProfile> _profiles = {};
  final Map<String, MedicationRecord> _medications = {};
  final Map<String, DoseLogRecord> _doseLogs = {};
  final Map<String, VitalRecord> _vitals = {};
  final Map<String, ScanRecord> _scans = {};
  final Map<String, HealthMemoryRecord> _memories = {};
  final Map<String, LocalChatThreadRecord> _chatThreads = {};
  final List<MedicineCatalogItem> _medicines = [];
  final List<DrugInteractionPair> _interactions = [];

  static const _profilesKey = 'hecwa_web_profiles';
  static const _medsKey = 'hecwa_web_medications';
  static const _doseLogsKey = 'hecwa_web_dose_logs';
  static const _vitalsKey = 'hecwa_web_vitals';
  static const _scansKey = 'hecwa_web_scans';
  static const _memoriesKey = 'hecwa_web_memories';
  static const _chatThreadsKey = 'hecwa_web_chat_threads';

  Future<String> _loadAsset(String path) {
    final loader = assetLoader;
    if (loader != null) return loader(path);
    return rootBundle.loadString(path);
  }

  @override
  Future<void> init() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();

    final medsRaw = await _loadAsset('assets/data/medicines_pk.json');
    final intsRaw = await _loadAsset('assets/data/interactions.json');
    _medicines
      ..clear()
      ..addAll(
        (jsonDecode(medsRaw) as List)
            .cast<Map<String, dynamic>>()
            .map(MedicineCatalogItem.fromJson),
      );
    _interactions
      ..clear()
      ..addAll(
        (jsonDecode(intsRaw) as List)
            .cast<Map<String, dynamic>>()
            .map(DrugInteractionPair.fromJson),
      );

    _restoreCache();
    _initialized = true;
  }

  void _restoreCache() {
    final pRaw = _prefs?.getString(_profilesKey);
    if (pRaw != null) {
      for (final row in (jsonDecode(pRaw) as List).cast<Map<String, dynamic>>()) {
        final item = FamilyProfile.fromSqliteMap(row);
        _profiles[item.id] = item;
      }
    }

    final mRaw = _prefs?.getString(_medsKey);
    if (mRaw != null) {
      for (final row in (jsonDecode(mRaw) as List).cast<Map<String, dynamic>>()) {
        final item = MedicationRecord.fromSqliteMap(row);
        _medications[item.id] = item;
      }
    }

    final dRaw = _prefs?.getString(_doseLogsKey);
    if (dRaw != null) {
      for (final row in (jsonDecode(dRaw) as List).cast<Map<String, dynamic>>()) {
        final item = DoseLogRecord.fromSqliteMap(row);
        _doseLogs[item.id] = item;
      }
    }

    final vRaw = _prefs?.getString(_vitalsKey);
    if (vRaw != null) {
      for (final row in (jsonDecode(vRaw) as List).cast<Map<String, dynamic>>()) {
        final item = VitalRecord.fromSqliteMap(row);
        _vitals[item.id] = item;
      }
    }

    final sRaw = _prefs?.getString(_scansKey);
    if (sRaw != null) {
      for (final row in (jsonDecode(sRaw) as List).cast<Map<String, dynamic>>()) {
        final item = ScanRecord.fromSqliteMap(row);
        _scans[item.id] = item;
      }
    }

    final memRaw = _prefs?.getString(_memoriesKey);
    if (memRaw != null) {
      for (final row in (jsonDecode(memRaw) as List).cast<Map<String, dynamic>>()) {
        final item = HealthMemoryRecord.fromSqliteMap(row);
        _memories[item.id] = item;
      }
    }

    final ctRaw = _prefs?.getString(_chatThreadsKey);
    if (ctRaw != null) {
      for (final row in (jsonDecode(ctRaw) as List).cast<Map<String, dynamic>>()) {
        final item = LocalChatThreadRecord.fromSqliteMap(row);
        _chatThreads[item.id] = item;
      }
    }
  }

  Future<void> _persistProfiles() async {
    await _prefs?.setString(
      _profilesKey,
      jsonEncode(_profiles.values.map((e) => e.toSqliteMap()).toList()),
    );
  }

  Future<void> _persistMeds() async {
    await _prefs?.setString(
      _medsKey,
      jsonEncode(_medications.values.map((e) => e.toSqliteMap()).toList()),
    );
  }

  Future<void> _persistDoseLogs() async {
    await _prefs?.setString(
      _doseLogsKey,
      jsonEncode(_doseLogs.values.map((e) => e.toSqliteMap()).toList()),
    );
  }

  Future<void> _persistVitals() async {
    await _prefs?.setString(
      _vitalsKey,
      jsonEncode(_vitals.values.map((e) => e.toSqliteMap()).toList()),
    );
  }

  Future<void> _persistScans() async {
    await _prefs?.setString(
      _scansKey,
      jsonEncode(_scans.values.map((e) => e.toSqliteMap()).toList()),
    );
  }

  @override
  Future<List<FamilyProfile>> getProfiles() async {
    await init();
    final list = _profiles.values.toList()
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    return list;
  }

  @override
  Future<void> upsertProfile(FamilyProfile profile) async {
    await init();
    _profiles[profile.id] = profile;
    await _persistProfiles();
  }

  @override
  Future<void> deleteProfile(String profileId) async {
    await init();
    _profiles.remove(profileId);
    _medications.removeWhere((_, v) => v.profileId == profileId);
    _doseLogs.removeWhere((_, v) => v.profileId == profileId);
    _vitals.removeWhere((_, v) => v.profileId == profileId);
    _scans.removeWhere((_, v) => v.profileId == profileId);
    await Future.wait([
      _persistProfiles(),
      _persistMeds(),
      _persistDoseLogs(),
      _persistVitals(),
      _persistScans(),
    ]);
  }

  @override
  Future<List<MedicationRecord>> getMedications(String profileId) async {
    await init();
    final list = _medications.values
        .where((m) => m.profileId == profileId)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<List<MedicationRecord>> getAllMedications() async {
    await init();
    return _medications.values.toList();
  }

  @override
  Future<void> upsertMedication(MedicationRecord medication) async {
    await init();
    _medications[medication.id] = medication;
    await _persistMeds();
  }

  @override
  Future<void> deleteMedication(String medId) async {
    await init();
    _medications.remove(medId);
    await _persistMeds();
  }

  @override
  Future<List<DoseLogRecord>> getDoseLogs(String profileId) async {
    await init();
    final list = _doseLogs.values.where((d) => d.profileId == profileId).toList()
      ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
    return list;
  }

  @override
  Future<void> upsertDoseLog(DoseLogRecord log) async {
    await init();
    _doseLogs[log.id] = log;
    await _persistDoseLogs();
  }

  @override
  Future<List<VitalRecord>> getVitals(String profileId, {String? type}) async {
    await init();
    final list = _vitals.values
        .where((v) => v.profileId == profileId && (type == null || v.type == type))
        .toList()
      ..sort((a, b) => b.takenAt.compareTo(a.takenAt));
    return list;
  }

  @override
  Future<void> upsertVital(VitalRecord vital) async {
    await init();
    _vitals[vital.id] = vital;
    await _persistVitals();
  }

  @override
  Future<List<ScanRecord>> getScans(String profileId) async {
    await init();
    final list = _scans.values.where((s) => s.profileId == profileId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> upsertScan(ScanRecord scan) async {
    await init();
    _scans[scan.id] = scan;
    await _persistScans();
  }

  @override
  Future<void> deleteScan(String scanId) async {
    await init();
    _scans.remove(scanId);
    await _persistScans();
  }

  @override
  Future<List<MedicineCatalogItem>> searchMedicines(String query) async {
    await init();
    final q = query.trim().toLowerCase();
    final matches = _medicines
        .where(
          (m) =>
              m.brand.toLowerCase().contains(q) ||
              m.salt.toLowerCase().contains(q) ||
              m.category.toLowerCase().contains(q),
        )
        .toList()
      ..sort((a, b) => a.officialPricePkr.compareTo(b.officialPricePkr));
    return matches.take(25).toList();
  }

  @override
  Future<List<DrugInteractionPair>> getAllInteractions() async {
    await init();
    return List.unmodifiable(_interactions);
  }

  @override
  Future<int> getMedicineCount() async {
    await init();
    return _medicines.length;
  }

  @override
  Future<int> getInteractionCount() async {
    await init();
    return _interactions.length;
  }

  @override
  Future<int> getUnsyncedCount() async {
    await init();
    return _profiles.values.where((e) => !e.isSynced).length +
        _medications.values.where((e) => !e.isSynced).length +
        _doseLogs.values.where((e) => !e.isSynced).length +
        _vitals.values.where((e) => !e.isSynced).length +
        _scans.values.where((e) => !e.isSynced).length +
        _memories.values.where((e) => !e.isSynced && e.userConfirmed).length;
  }

  Future<void> _persistMemories() async {
    await _prefs?.setString(
      _memoriesKey,
      jsonEncode(_memories.values.map((e) => e.toSqliteMap()).toList()),
    );
  }

  Future<void> _persistChatThreads() async {
    await _prefs?.setString(
      _chatThreadsKey,
      jsonEncode(_chatThreads.values.map((e) => e.toSqliteMap()).toList()),
    );
  }

  @override
  Future<List<HealthMemoryRecord>> getHealthMemories(String profileId) async {
    await init();
    final list = _memories.values.where((m) => m.profileId == profileId).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<void> upsertHealthMemory(HealthMemoryRecord memory) async {
    await init();
    _memories[memory.id] = memory;
    await _persistMemories();
  }

  @override
  Future<void> deleteHealthMemory(String memoryId) async {
    await init();
    _memories.remove(memoryId);
    await _persistMemories();
  }

  @override
  Future<List<LocalChatThreadRecord>> getChatThreads(String profileId) async {
    await init();
    final list = _chatThreads.values.where((t) => t.profileId == profileId).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list.take(40).toList();
  }

  @override
  Future<void> upsertChatThread(LocalChatThreadRecord thread) async {
    await init();
    _chatThreads[thread.id] = thread;
    await _persistChatThreads();
  }

  @override
  Future<void> deleteChatThread(String threadId) async {
    await init();
    _chatThreads.remove(threadId);
    await _persistChatThreads();
  }

  @override
  Future<List<HealthMemoryRecord>> getUnsyncedHealthMemories() async {
    await init();
    return _memories.values
        .where((e) => !e.isSynced && e.userConfirmed)
        .toList();
  }

  @override
  Future<List<FamilyProfile>> getUnsyncedProfiles() async {
    await init();
    return _profiles.values.where((e) => !e.isSynced).toList();
  }

  @override
  Future<List<MedicationRecord>> getUnsyncedMedications() async {
    await init();
    return _medications.values.where((e) => !e.isSynced).toList();
  }

  @override
  Future<List<DoseLogRecord>> getUnsyncedDoseLogs() async {
    await init();
    return _doseLogs.values.where((e) => !e.isSynced).toList();
  }

  @override
  Future<List<VitalRecord>> getUnsyncedVitals() async {
    await init();
    return _vitals.values.where((e) => !e.isSynced).toList();
  }

  @override
  Future<List<ScanRecord>> getUnsyncedScans() async {
    await init();
    return _scans.values.where((e) => !e.isSynced).toList();
  }

  @override
  Future<void> markRecordSynced(String table, String id) async {
    await init();
    switch (table) {
      case 'profiles':
        final p = _profiles[id];
        if (p != null) {
          _profiles[id] = p.copyWith(isSynced: true);
          await _persistProfiles();
        }
      case 'medications':
        final m = _medications[id];
        if (m != null) {
          _medications[id] = m.copyWith(isSynced: true);
          await _persistMeds();
        }
      case 'dose_logs':
        final d = _doseLogs[id];
        if (d != null) {
          _doseLogs[id] = d.copyWith(isSynced: true);
          await _persistDoseLogs();
        }
      case 'vitals':
        final v = _vitals[id];
        if (v != null) {
          _vitals[id] = v.copyWith(isSynced: true);
          await _persistVitals();
        }
      case 'scans':
        final s = _scans[id];
        if (s != null) {
          _scans[id] = s.copyWith(isSynced: true);
          await _persistScans();
        }
      case 'health_memories':
        final mem = _memories[id];
        if (mem != null) {
          _memories[id] = mem.copyWith(isSynced: true);
          await _persistMemories();
        }
    }
  }

  @override
  Future<void> clearUserData() async {
    _profiles.clear();
    _medications.clear();
    _doseLogs.clear();
    _vitals.clear();
    _scans.clear();
    _memories.clear();
    _chatThreads.clear();
    await _prefs?.remove(_profilesKey);
    await _prefs?.remove(_medsKey);
    await _prefs?.remove(_doseLogsKey);
    await _prefs?.remove(_vitalsKey);
    await _prefs?.remove(_scansKey);
    await _prefs?.remove(_memoriesKey);
    await _prefs?.remove(_chatThreadsKey);
  }
}
