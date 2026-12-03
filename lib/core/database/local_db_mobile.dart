import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/hecwa_models.dart';
import 'local_db_repository.dart';

/// Creates the platform-appropriate [LocalDbRepository] (Android / IO SQLite).
LocalDbRepository createPlatformLocalDb({
  String? customDbPath,
  Future<String> Function(String assetPath)? assetLoader,
}) {
  return LocalDbMobile(customDbPath: customDbPath, assetLoader: assetLoader);
}

/// Android / Native SQLite implementation with batched JSON dataset seeding
/// and `is_synced` offline queue columns on every user-owned table.
class LocalDbMobile implements LocalDbRepository {
  LocalDbMobile({this.customDbPath, this.assetLoader});

  final String? customDbPath;
  final Future<String> Function(String assetPath)? assetLoader;

  Database? _db;

  Future<Database> get _database async {
    if (_db == null) {
      await init();
    }
    return _db!;
  }

  Future<String> _loadAsset(String path) {
    final loader = assetLoader;
    if (loader != null) return loader(path);
    return rootBundle.loadString(path);
  }

  @override
  Future<void> init() async {
    if (_db != null) return;
    final dbPath = customDbPath ?? p.join(await getDatabasesPath(), 'hecwa_local.db');
    _db = await openDatabase(
      dbPath,
      version: 3,
      onCreate: (db, version) async {
        await _createTables(db);
        await _createMemoryAndChatTables(db);
        await _createPerformanceIndexes(db);
        await _seedDatasets(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createPerformanceIndexes(db);
        }
        if (oldVersion < 3) {
          await _createMemoryAndChatTables(db);
        }
      },
    );
    // Ensure seeded even if an empty DB was opened during tests.
    final medCount = Sqflite.firstIntValue(
      await _db!.rawQuery('SELECT COUNT(*) FROM medicines'),
    );
    if ((medCount ?? 0) == 0) {
      await _seedDatasets(_db!);
    }
  }

  Future<void> _createTables(Database db) async {
    await db.execute('''
      CREATE TABLE profiles (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        relation TEXT,
        age INTEGER,
        gender TEXT,
        preferred_language TEXT DEFAULT 'ur',
        allergies_json TEXT,
        conditions_json TEXT,
        diet_guide_json TEXT,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE medications (
        id TEXT PRIMARY KEY,
        profile_id TEXT NOT NULL,
        brand TEXT NOT NULL,
        salt TEXT NOT NULL,
        strength TEXT,
        form TEXT,
        dose_code TEXT,
        times_json TEXT,
        with_food TEXT,
        start_date INTEGER,
        end_date INTEGER,
        stock INTEGER DEFAULT 30,
        active INTEGER DEFAULT 1,
        estimated_pkr_savings INTEGER DEFAULT 0,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE dose_logs (
        id TEXT PRIMARY KEY,
        profile_id TEXT NOT NULL,
        med_id TEXT NOT NULL,
        scheduled_at INTEGER NOT NULL,
        status TEXT NOT NULL,
        taken_at INTEGER,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE vitals (
        id TEXT PRIMARY KEY,
        profile_id TEXT NOT NULL,
        type TEXT NOT NULL,
        value REAL NOT NULL,
        secondary_value REAL,
        unit TEXT,
        source TEXT,
        note TEXT,
        taken_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE scans (
        id TEXT PRIMARY KEY,
        profile_id TEXT NOT NULL,
        type TEXT NOT NULL,
        image_url TEXT,
        extracted_json TEXT,
        summary_localized TEXT,
        summary_en TEXT,
        safety_json TEXT,
        trace_json TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE medicines (
        id TEXT PRIMARY KEY,
        brand TEXT NOT NULL,
        salt TEXT NOT NULL,
        strength TEXT,
        form TEXT,
        manufacturer TEXT,
        drap_reg_no TEXT,
        official_price_pkr INTEGER NOT NULL,
        pack_size TEXT,
        category TEXT,
        allergy_group TEXT,
        food_timing TEXT,
        purpose_en TEXT
      );
    ''');

    await db.execute('''
      CREATE TABLE interactions (
        id TEXT PRIMARY KEY,
        salt_a TEXT NOT NULL,
        salt_b TEXT NOT NULL,
        severity TEXT NOT NULL,
        note TEXT NOT NULL
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_medicines_salt ON medicines(LOWER(salt));',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_medications_profile ON medications(profile_id);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_vitals_profile ON vitals(profile_id, taken_at);',
    );
  }

  Future<void> _createPerformanceIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_dose_logs_profile_sched ON dose_logs(profile_id, scheduled_at);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_scans_profile_created ON scans(profile_id, created_at);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_medications_unsynced ON medications(is_synced);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_dose_logs_unsynced ON dose_logs(is_synced);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_vitals_unsynced ON vitals(is_synced);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_scans_unsynced ON scans(is_synced);',
    );
  }

  Future<void> _createMemoryAndChatTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS health_memories (
        id TEXT PRIMARY KEY,
        profile_id TEXT NOT NULL,
        category TEXT NOT NULL,
        topic TEXT NOT NULL,
        summary TEXT NOT NULL,
        status TEXT DEFAULT 'active',
        recorded_date TEXT NOT NULL,
        is_sensitive INTEGER DEFAULT 0,
        user_confirmed INTEGER DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_synced INTEGER DEFAULT 0
      );
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chat_threads (
        id TEXT PRIMARY KEY,
        profile_id TEXT NOT NULL,
        title TEXT NOT NULL,
        preview TEXT,
        message_count INTEGER DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_health_memories_profile ON health_memories(profile_id, updated_at);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_health_memories_unsynced ON health_memories(is_synced);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_chat_threads_profile ON chat_threads(profile_id, updated_at);',
    );
  }

  Future<void> _seedDatasets(Database db) async {
    final medsRaw = await _loadAsset('assets/data/medicines_pk.json');
    final intsRaw = await _loadAsset('assets/data/interactions.json');
    final medsList = (jsonDecode(medsRaw) as List).cast<Map<String, dynamic>>();
    final intsList = (jsonDecode(intsRaw) as List).cast<Map<String, dynamic>>();

    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final item in medsList) {
        final med = MedicineCatalogItem.fromJson(item);
        batch.insert(
          'medicines',
          med.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final item in intsList) {
        final pair = DrugInteractionPair.fromJson(item);
        batch.insert(
          'interactions',
          pair.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<List<FamilyProfile>> getProfiles() async {
    final db = await _database;
    final rows = await db.query('profiles', orderBy: 'updated_at ASC');
    return rows.map(FamilyProfile.fromSqliteMap).toList();
  }

  @override
  Future<void> upsertProfile(FamilyProfile profile) async {
    final db = await _database;
    await db.insert(
      'profiles',
      profile.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteProfile(String profileId) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete('profiles', where: 'id = ?', whereArgs: [profileId]);
      await txn.delete('medications', where: 'profile_id = ?', whereArgs: [profileId]);
      await txn.delete('dose_logs', where: 'profile_id = ?', whereArgs: [profileId]);
      await txn.delete('vitals', where: 'profile_id = ?', whereArgs: [profileId]);
      await txn.delete('scans', where: 'profile_id = ?', whereArgs: [profileId]);
      await txn.delete('health_memories', where: 'profile_id = ?', whereArgs: [profileId]);
      await txn.delete('chat_threads', where: 'profile_id = ?', whereArgs: [profileId]);
    });
  }

  @override
  Future<List<MedicationRecord>> getMedications(String profileId) async {
    final db = await _database;
    final rows = await db.query(
      'medications',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'active DESC, updated_at DESC',
    );
    return rows.map(MedicationRecord.fromSqliteMap).toList();
  }

  @override
  Future<List<MedicationRecord>> getAllMedications() async {
    final db = await _database;
    final rows = await db.query('medications', orderBy: 'updated_at DESC');
    return rows.map(MedicationRecord.fromSqliteMap).toList();
  }

  @override
  Future<void> upsertMedication(MedicationRecord medication) async {
    final db = await _database;
    await db.insert(
      'medications',
      medication.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteMedication(String medId) async {
    final db = await _database;
    await db.delete('medications', where: 'id = ?', whereArgs: [medId]);
  }

  @override
  Future<List<DoseLogRecord>> getDoseLogs(String profileId) async {
    final db = await _database;
    final rows = await db.query(
      'dose_logs',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'scheduled_at DESC',
    );
    return rows.map(DoseLogRecord.fromSqliteMap).toList();
  }

  @override
  Future<void> upsertDoseLog(DoseLogRecord log) async {
    final db = await _database;
    await db.insert(
      'dose_logs',
      log.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<VitalRecord>> getVitals(String profileId, {String? type}) async {
    final db = await _database;
    final where = type == null ? 'profile_id = ?' : 'profile_id = ? AND type = ?';
    final args = type == null ? [profileId] : [profileId, type];
    final rows = await db.query(
      'vitals',
      where: where,
      whereArgs: args,
      orderBy: 'taken_at DESC',
    );
    return rows.map(VitalRecord.fromSqliteMap).toList();
  }

  @override
  Future<void> upsertVital(VitalRecord vital) async {
    final db = await _database;
    await db.insert(
      'vitals',
      vital.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<ScanRecord>> getScans(String profileId) async {
    final db = await _database;
    final rows = await db.query(
      'scans',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
    );
    return rows.map(ScanRecord.fromSqliteMap).toList();
  }

  @override
  Future<void> upsertScan(ScanRecord scan) async {
    final db = await _database;
    await db.insert(
      'scans',
      scan.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteScan(String scanId) async {
    final db = await _database;
    await db.delete('scans', where: 'id = ?', whereArgs: [scanId]);
  }

  @override
  Future<List<HealthMemoryRecord>> getHealthMemories(String profileId) async {
    final db = await _database;
    final rows = await db.query(
      'health_memories',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'updated_at DESC',
    );
    return rows.map(HealthMemoryRecord.fromSqliteMap).toList();
  }

  @override
  Future<void> upsertHealthMemory(HealthMemoryRecord memory) async {
    final db = await _database;
    await db.insert(
      'health_memories',
      memory.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteHealthMemory(String memoryId) async {
    final db = await _database;
    await db.delete('health_memories', where: 'id = ?', whereArgs: [memoryId]);
  }

  @override
  Future<List<LocalChatThreadRecord>> getChatThreads(String profileId) async {
    final db = await _database;
    final rows = await db.query(
      'chat_threads',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'updated_at DESC',
      limit: 40,
    );
    return rows.map(LocalChatThreadRecord.fromSqliteMap).toList();
  }

  @override
  Future<void> upsertChatThread(LocalChatThreadRecord thread) async {
    final db = await _database;
    await db.insert(
      'chat_threads',
      thread.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteChatThread(String threadId) async {
    final db = await _database;
    await db.delete('chat_threads', where: 'id = ?', whereArgs: [threadId]);
  }

  @override
  Future<List<MedicineCatalogItem>> searchMedicines(String query) async {
    final db = await _database;
    final q = '%${query.trim().toLowerCase()}%';
    final rows = await db.query(
      'medicines',
      where: 'LOWER(brand) LIKE ? OR LOWER(salt) LIKE ? OR LOWER(category) LIKE ?',
      whereArgs: [q, q, q],
      orderBy: 'official_price_pkr ASC',
      limit: 25,
    );
    return rows.map(MedicineCatalogItem.fromSqliteMap).toList();
  }

  @override
  Future<List<DrugInteractionPair>> getAllInteractions() async {
    final db = await _database;
    final rows = await db.query('interactions');
    return rows.map(DrugInteractionPair.fromSqliteMap).toList();
  }

  @override
  Future<int> getMedicineCount() async {
    final db = await _database;
    return Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM medicines'),
        ) ??
        0;
  }

  @override
  Future<int> getInteractionCount() async {
    final db = await _database;
    return Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM interactions'),
        ) ??
        0;
  }

  @override
  Future<int> getUnsyncedCount() async {
    final db = await _database;
    return Sqflite.firstIntValue(
          await db.rawQuery('''
            SELECT
              (SELECT COUNT(*) FROM profiles WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM medications WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM dose_logs WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM vitals WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM scans WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM health_memories WHERE is_synced = 0 AND user_confirmed = 1)
          '''),
        ) ??
        0;
  }

  @override
  Future<List<FamilyProfile>> getUnsyncedProfiles() async {
    final db = await _database;
    final rows = await db.query('profiles', where: 'is_synced = 0');
    return rows.map(FamilyProfile.fromSqliteMap).toList();
  }

  @override
  Future<List<MedicationRecord>> getUnsyncedMedications() async {
    final db = await _database;
    final rows = await db.query('medications', where: 'is_synced = 0');
    return rows.map(MedicationRecord.fromSqliteMap).toList();
  }

  @override
  Future<List<DoseLogRecord>> getUnsyncedDoseLogs() async {
    final db = await _database;
    final rows = await db.query('dose_logs', where: 'is_synced = 0');
    return rows.map(DoseLogRecord.fromSqliteMap).toList();
  }

  @override
  Future<List<VitalRecord>> getUnsyncedVitals() async {
    final db = await _database;
    final rows = await db.query('vitals', where: 'is_synced = 0');
    return rows.map(VitalRecord.fromSqliteMap).toList();
  }

  @override
  Future<List<ScanRecord>> getUnsyncedScans() async {
    final db = await _database;
    final rows = await db.query('scans', where: 'is_synced = 0');
    return rows.map(ScanRecord.fromSqliteMap).toList();
  }

  @override
  Future<List<HealthMemoryRecord>> getUnsyncedHealthMemories() async {
    final db = await _database;
    final rows = await db.query(
      'health_memories',
      where: 'is_synced = 0 AND user_confirmed = 1',
    );
    return rows.map(HealthMemoryRecord.fromSqliteMap).toList();
  }

  @override
  Future<void> markRecordSynced(String table, String id) async {
    final db = await _database;
    await db.update(
      table,
      {'is_synced': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> clearUserData() async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete('profiles');
      await txn.delete('medications');
      await txn.delete('dose_logs');
      await txn.delete('vitals');
      await txn.delete('scans');
      await txn.delete('health_memories');
      await txn.delete('chat_threads');
    });
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
