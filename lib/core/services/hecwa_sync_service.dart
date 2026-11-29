import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import '../database/local_db_repository.dart';
import '../models/hecwa_models.dart';
import 'notification_service.dart';
import 'tracker_and_vital_analytics.dart';

/// Offline-first coordinator syncing local SQLite/Web cache with Cloud Firestore
/// under `users/{uid}/profiles/{profileId}/...`, draining `is_synced = 0` queues
/// upon reconnect, and streaming Web↔Android medication updates in real time.
class HecwaSyncService {
  HecwaSyncService({
    required LocalDbRepository localDb,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    FirebaseStorage? storage,
    HecwaNotificationService? notifications,
  }) : this._(
         localDb,
         firestore,
         auth,
         storage,
         notifications ?? HecwaNotificationService.instance,
       );

  HecwaSyncService._(
    this._localDb,
    this._firestoreOverride,
    this._authOverride,
    this._storageOverride,
    this._notifications,
  );

  final LocalDbRepository _localDb;
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;
  final FirebaseStorage? _storageOverride;
  final HecwaNotificationService _notifications;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  String? get _uid {
    try {
      return _auth.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _firestore.collection('users').doc(uid);

  CollectionReference<Map<String, dynamic>> _profilesCol(String uid) =>
      _userDoc(uid).collection('profiles');

  /// Ensures user root doc exists & pulls any existing cloud profiles, meds,
  /// dose logs, vitals, and scans into local cache.
  Future<List<FamilyProfile>> pullAndMergeProfiles() async {
    final uid = _uid;
    final local = await _localDb.getProfiles();
    if (uid == null) return local;

    try {
      // Push any offline queued mutations first so cloud stays freshest.
      await syncPendingRecords();

      await _userDoc(uid).set({
        'uid': uid,
        'email': _auth.currentUser?.email ?? '',
        'displayName': _auth.currentUser?.displayName ?? 'Hecwa Family',
        'isDemo': _auth.currentUser?.isAnonymous ?? true,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      }, SetOptions(merge: true));

      final snap = await _profilesCol(uid).get();
      final profileNames = <String, String>{};
      final allPulledMeds = <MedicationRecord>[];

      for (final doc in snap.docs) {
        final remote = FamilyProfile.fromFirestore(doc.id, doc.data());
        profileNames[remote.id] = remote.name;
        await _localDb.upsertProfile(remote);

        final medsSnap = await doc.reference.collection('medications').get();
        for (final mDoc in medsSnap.docs) {
          final med = MedicationRecord.fromFirestore(
            mDoc.id,
            doc.id,
            mDoc.data(),
          );
          allPulledMeds.add(med);
          await _localDb.upsertMedication(med);
        }
        final logsSnap = await doc.reference.collection('doseLogs').get();
        for (final lDoc in logsSnap.docs) {
          await _localDb.upsertDoseLog(
            DoseLogRecord.fromFirestore(lDoc.id, doc.id, lDoc.data()),
          );
        }
        final vitalsSnap = await doc.reference.collection('vitals').get();
        for (final vDoc in vitalsSnap.docs) {
          await _localDb.upsertVital(
            VitalRecord.fromFirestore(vDoc.id, doc.id, vDoc.data()),
          );
        }
        final scansSnap = await doc.reference.collection('scans').get();
        for (final sDoc in scansSnap.docs) {
          await _localDb.upsertScan(
            ScanRecord.fromFirestore(sDoc.id, doc.id, sDoc.data()),
          );
        }
      }

      if (allPulledMeds.isNotEmpty) {
        await _notifications.syncAllMedicationReminders(
          allPulledMeds,
          profileNames: profileNames,
        );
      }
    } catch (e) {
      debugPrint('HecwaSyncService pull skipped (offline or rules pending): $e');
    }

    return _localDb.getProfiles();
  }

  /// Drains EVERY `is_synced = 0` row across profiles, medications, dose logs,
  /// vitals, and scans up to Cloud Firestore (called automatically on reconnect).
  Future<int> syncPendingRecords({
    Future<void> Function(String collectionPath, String docId, Map<String, dynamic> data)?
    customUploader,
  }) async {
    final uid = customUploader != null ? 'custom_test_uid' : _uid;
    if (uid == null) return 0;

    Future<void> upload(
      String path,
      String docId,
      Map<String, dynamic> data,
    ) async {
      if (customUploader != null) {
        await customUploader(path, docId, data);
      } else {
        await _firestore
            .collection(path)
            .doc(docId)
            .set(data, SetOptions(merge: true));
      }
    }

    var syncedCount = 0;

    // 1. Profiles
    for (final p in await _localDb.getUnsyncedProfiles()) {
      try {
        await upload('users/$uid/profiles', p.id, p.toFirestore());
        await _localDb.markRecordSynced('profiles', p.id);
        syncedCount++;
      } catch (e) {
        debugPrint('Sync deferred for profile ${p.id}: $e');
      }
    }

    // 2. Medications
    for (final m in await _localDb.getUnsyncedMedications()) {
      try {
        await upload(
          'users/$uid/profiles/${m.profileId}/medications',
          m.id,
          m.toFirestore(),
        );
        await _localDb.markRecordSynced('medications', m.id);
        syncedCount++;
      } catch (e) {
        debugPrint('Sync deferred for med ${m.id}: $e');
      }
    }

    // 3. Dose Logs (Firestore rules strictly allow taken|missed|skipped; pending deletes remote doc)
    for (final l in await _localDb.getUnsyncedDoseLogs()) {
      try {
        if (l.status == 'pending') {
          if (customUploader != null) {
            await customUploader(
              'users/$uid/profiles/${l.profileId}/doseLogs',
              l.id,
              {'_deleted': true},
            );
          } else {
            await _profilesCol(
              uid,
            ).doc(l.profileId).collection('doseLogs').doc(l.id).delete();
          }
        } else {
          await upload(
            'users/$uid/profiles/${l.profileId}/doseLogs',
            l.id,
            l.toFirestore(),
          );
        }
        await _localDb.markRecordSynced('dose_logs', l.id);
        syncedCount++;
      } catch (e) {
        debugPrint('Sync deferred for doseLog ${l.id}: $e');
      }
    }

    // 4. Vitals
    for (final v in await _localDb.getUnsyncedVitals()) {
      try {
        await upload(
          'users/$uid/profiles/${v.profileId}/vitals',
          v.id,
          v.toFirestore(),
        );
        await _localDb.markRecordSynced('vitals', v.id);
        syncedCount++;
      } catch (e) {
        debugPrint('Sync deferred for vital ${v.id}: $e');
      }
    }

    // 5. Scans
    for (final s in await _localDb.getUnsyncedScans()) {
      try {
        await upload(
          'users/$uid/profiles/${s.profileId}/scans',
          s.id,
          s.toFirestore(),
        );
        await _localDb.markRecordSynced('scans', s.id);
        syncedCount++;
      } catch (e) {
        debugPrint('Sync deferred for scan ${s.id}: $e');
      }
    }

    return syncedCount;
  }

  /// Live Firestore listener merging Web-confirmed medications into Android SQLite
  /// and automatically scheduling Android exact reminders in real time!
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  subscribeProfileMedications({
    required String profileId,
    required String profileName,
    required VoidCallback onUpdated,
  }) {
    final uid = _uid;
    if (uid == null) return null;

    return _profilesCol(uid)
        .doc(profileId)
        .collection('medications')
        .snapshots()
        .listen(
          (snapshot) async {
            if (snapshot.metadata.hasPendingWrites) return;
            final localMeds = await _localDb.getMedications(profileId);
            final localById = {for (final m in localMeds) m.id: m};
            var changed = false;

            for (final doc in snapshot.docs) {
              final remote = MedicationRecord.fromFirestore(
                doc.id,
                profileId,
                doc.data(),
              );
              final existing = localById[remote.id];
              // Never clobber newer unsynced local edits.
              if (existing != null &&
                  !existing.isSynced &&
                  existing.updatedAt > remote.updatedAt) {
                continue;
              }
              await _localDb.upsertMedication(remote);
              await _notifications.scheduleMedicationReminders(
                remote,
                profileName: profileName,
              );
              changed = true;
            }

            if (changed) onUpdated();
          },
          onError: (Object err) {
            debugPrint('Realtime med stream paused: $err');
          },
        );
  }

  Future<void> saveProfile(FamilyProfile profile) async {
    final stamped = profile.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      isSynced: false,
    );
    await _localDb.upsertProfile(stamped);

    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(
        uid,
      ).doc(stamped.id).set(stamped.toFirestore(), SetOptions(merge: true));
      await _localDb.markRecordSynced('profiles', stamped.id);
    } catch (e) {
      debugPrint('Profile queued for offline sync: $e');
    }
  }

  Future<void> deleteProfile(String profileId) async {
    final meds = await _localDb.getMedications(profileId);
    for (final m in meds) {
      await _notifications.cancelMedicationReminders(m.id);
    }
    await _localDb.deleteProfile(profileId);
    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(uid).doc(profileId).delete();
    } catch (e) {
      debugPrint('Remote profile delete deferred: $e');
    }
  }

  /// Human-in-the-loop confirmed medication persistence + Android alarm scheduling.
  Future<void> saveMedication(
    MedicationRecord med, {
    String? profileName,
    bool scheduleReminders = true,
  }) async {
    final stamped = med.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      isSynced: false,
    );
    await _localDb.upsertMedication(stamped);

    if (scheduleReminders) {
      await _notifications.scheduleMedicationReminders(
        stamped,
        profileName: profileName,
      );
    }

    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(uid)
          .doc(stamped.profileId)
          .collection('medications')
          .doc(stamped.id)
          .set(stamped.toFirestore(), SetOptions(merge: true));
      await _localDb.markRecordSynced('medications', stamped.id);
    } catch (e) {
      debugPrint('Medication queued for offline sync: $e');
    }
  }

  Future<void> deleteMedication(String profileId, String medId) async {
    await _notifications.cancelMedicationReminders(medId);
    await _localDb.deleteMedication(medId);
    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(
        uid,
      ).doc(profileId).collection('medications').doc(medId).delete();
    } catch (e) {
      debugPrint('Remote medication delete deferred: $e');
    }
  }

  /// Logs a `taken` / `skipped` / `pending` dose action, persists locally + to
  /// Firestore, and automatically decrements/restores medication stock count.
  Future<void> logDoseAction({
    required MedicationRecord medication,
    required DateTime date,
    required String slotTime,
    required String nextStatus,
    String? previousStatus,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final logId = TrackerAnalytics.doseLogId(
      medId: medication.id,
      date: date,
      slotTime: slotTime,
    );

    final log = DoseLogRecord(
      id: logId,
      profileId: medication.profileId,
      medId: medication.id,
      scheduledAt: date.millisecondsSinceEpoch,
      status: nextStatus,
      takenAt: nextStatus == 'taken' ? now : null,
      updatedAt: now,
      isSynced: false,
    );
    await saveDoseLog(log);

    // Adjust stock cleanly: decrement by 1 when transitioning into 'taken',
    // restore +1 if un-marking from 'taken' to 'skipped'/'pending'.
    int? updatedStock;
    if (nextStatus == 'taken' && previousStatus != 'taken') {
      updatedStock = (medication.stock - 1).clamp(0, 9999);
    } else if (nextStatus != 'taken' && previousStatus == 'taken') {
      updatedStock = (medication.stock + 1).clamp(0, 9999);
    }

    if (updatedStock != null && updatedStock != medication.stock) {
      await saveMedication(
        medication.copyWith(stock: updatedStock),
        scheduleReminders: false,
      );
    }
  }

  Future<void> saveDoseLog(DoseLogRecord log) async {
    final stamped = log.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      isSynced: false,
    );
    await _localDb.upsertDoseLog(stamped);

    final uid = _uid;
    if (uid == null) return;
    try {
      final docRef = _profilesCol(
        uid,
      ).doc(stamped.profileId).collection('doseLogs').doc(stamped.id);
      if (stamped.status == 'pending') {
        await docRef.delete();
      } else {
        await docRef.set(stamped.toFirestore(), SetOptions(merge: true));
      }
      await _localDb.markRecordSynced('dose_logs', stamped.id);
    } catch (e) {
      debugPrint('DoseLog queued for offline sync: $e');
    }
  }

  Future<void> saveVital(VitalRecord vital) async {
    final stamped = vital.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      isSynced: false,
    );
    await _localDb.upsertVital(stamped);

    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(uid)
          .doc(stamped.profileId)
          .collection('vitals')
          .doc(stamped.id)
          .set(stamped.toFirestore(), SetOptions(merge: true));
      await _localDb.markRecordSynced('vitals', stamped.id);
    } catch (e) {
      debugPrint('Vital queued for offline sync: $e');
    }
  }

  /// One-tap scan deletion across SQLite, Cloud Firestore, and Firebase Storage.
  Future<void> deleteScan({
    required String profileId,
    required String scanId,
    String imageUrl = '',
  }) async {
    await _localDb.deleteScan(scanId);
    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(
        uid,
      ).doc(profileId).collection('scans').doc(scanId).delete();
    } catch (e) {
      debugPrint('Remote scan delete deferred: $e');
    }
    if (imageUrl.startsWith('http')) {
      try {
        await _storage.refFromURL(imageUrl).delete();
      } catch (e) {
        debugPrint('Storage object cleanup skipped: $e');
      }
    }
  }

  /// Auto-seeds a realistic Pakistani family (Ammi, Abbu, Self) for instant
  /// Guest onboarding and the zero-login Flutter Web Judge Try Demo flow.
  Future<List<FamilyProfile>> seedAmmiDemoFamily({
    String preferredLanguage = 'en',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final dayMs = const Duration(days: 1).inMilliseconds;

    final ammi = FamilyProfile(
      id: 'profile_ammi',
      name: 'Ammi (Fatima)',
      relation: 'Mother',
      age: 62,
      gender: 'Female',
      preferredLanguage: preferredLanguage,
      allergies: const ['Penicillin'],
      conditions: const ['Type 2 Diabetes', 'Hypertension'],
      dietGuide: {
        'language': preferredLanguage,
        'updatedAt': now,
        'disclaimer':
            'Daily nutritional support alongside doctor-prescribed treatment — never a replacement for medicine.',
        'cookedFood': [
          'Moong daal with minimal oil and low salt',
          'Oats or wheat daliya for breakfast',
          'Grilled chicken or low-salt home salan with whole-wheat roti',
        ],
        'fruits': [
          'Guava (Amrood) — low glycemic & high fiber',
          'Apple with peel (1 small portion)',
          'Pomegranate (Anaar) in moderation',
        ],
        'vegetables': [
          'Karela (bitter gourd) lightly cooked',
          'Bhindi (okra) and Palak (spinach)',
          'Cucumber & tomato salad before meals',
        ],
        'limitAvoid': [
          'Achaar, papad, and high-sodium packaged snacks (raises BP)',
          'Mithai, sugary chai, and white bakery bread (spikes blood sugar)',
          'Deep-fried parathas and samosas',
        ],
      },
      updatedAt: now,
    );

    final abbu = FamilyProfile(
      id: 'profile_abbu',
      name: 'Abbu (Tariq)',
      relation: 'Father',
      age: 66,
      gender: 'Male',
      preferredLanguage: 'ps',
      allergies: const ['Aspirin'],
      conditions: const ['High Cholesterol', 'Mild Joint Pain'],
      dietGuide: {
        'language': 'ps',
        'updatedAt': now,
        'disclaimer':
            'Daily nutritional support alongside doctor-prescribed treatment — never a replacement for medicine.',
        'cookedFood': [
          'Steamed or grilled fish (rich in omega-3)',
          'Masoor daal with whole-wheat chapati',
          'Barley porridge (Jau ka daliya)',
        ],
        'fruits': [
          'Apple and pear for heart-friendly fiber',
          'Berries or pomegranate',
        ],
        'vegetables': [
          'Spinach, garlic, and steamed broccoli',
          'Lauki (bottle gourd) and tinda',
        ],
        'limitAvoid': [
          'Red meat fat, nihari, and ghee-heavy curries',
          'Full-cream dairy and fried snacks',
        ],
      },
      updatedAt: now + 1,
    );

    final self = FamilyProfile(
      id: 'profile_self',
      name: 'Self (Caregiver)',
      relation: 'Self',
      age: 29,
      gender: 'Male',
      preferredLanguage: 'en',
      allergies: const [],
      conditions: const [],
      updatedAt: now + 2,
    );

    await saveProfile(ammi);
    await saveProfile(abbu);
    await saveProfile(self);

    final ammiMeds = [
      MedicationRecord(
        id: 'med_ammi_glucophage',
        profileId: ammi.id,
        brand: 'Glucophage',
        salt: 'Metformin',
        strength: '500mg',
        form: 'Tablet',
        doseCode: '1+0+1',
        times: const ['08:00', '20:00'],
        withFood: 'after_food',
        startDate: now - (dayMs * 14),
        stock: 24,
        active: true,
        estimatedPkrSavings: 54,
        updatedAt: now,
      ),
      MedicationRecord(
        id: 'med_ammi_norvasc',
        profileId: ammi.id,
        brand: 'Norvasc',
        salt: 'Amlodipine',
        strength: '5mg',
        form: 'Tablet',
        doseCode: '1+0+0',
        times: const ['08:30'],
        withFood: 'anytime',
        startDate: now - (dayMs * 20),
        stock: 18,
        active: true,
        estimatedPkrSavings: 300,
        updatedAt: now,
      ),
      MedicationRecord(
        id: 'med_ammi_panadol',
        profileId: ammi.id,
        brand: 'Panadol',
        salt: 'Paracetamol',
        strength: '500mg',
        form: 'Tablet',
        doseCode: '1+1+1',
        times: const ['08:00', '14:00', '21:00'],
        withFood: 'after_food',
        startDate: now - (dayMs * 3),
        stock: 6,
        active: true,
        estimatedPkrSavings: 14,
        updatedAt: now,
      ),
    ];

    final abbuMeds = [
      MedicationRecord(
        id: 'med_abbu_lipitor',
        profileId: abbu.id,
        brand: 'Lipitor',
        salt: 'Atorvastatin',
        strength: '20mg',
        form: 'Tablet',
        doseCode: '0+0+1',
        times: const ['21:30'],
        withFood: 'anytime',
        startDate: now - (dayMs * 30),
        stock: 12,
        active: true,
        estimatedPkrSavings: 565,
        updatedAt: now,
      ),
      MedicationRecord(
        id: 'med_abbu_risek',
        profileId: abbu.id,
        brand: 'Risek',
        salt: 'Omeprazole',
        strength: '20mg',
        form: 'Capsule',
        doseCode: '1+0+0',
        times: const ['07:30'],
        withFood: 'before_food',
        startDate: now - (dayMs * 10),
        stock: 9,
        active: true,
        estimatedPkrSavings: 170,
        updatedAt: now,
      ),
    ];

    for (final med in [...ammiMeds, ...abbuMeds]) {
      await saveMedication(
        med,
        profileName: med.profileId == ammi.id ? ammi.name : abbu.name,
        scheduleReminders: false,
      );
    }

    // Seed multi-point baseline vitals for Ammi so `fl_chart` trend lines & delta alerts shine immediately.
    final ammiVitals = [
      VitalRecord(
        id: 'vital_ammi_sugar_0',
        profileId: ammi.id,
        type: 'sugar',
        value: 136,
        unit: 'mg/dL',
        source: 'lab',
        note: 'Fasting lab baseline',
        takenAt: now - (dayMs * 18),
        updatedAt: now,
      ),
      VitalRecord(
        id: 'vital_ammi_sugar_1',
        profileId: ammi.id,
        type: 'sugar',
        value: 142,
        unit: 'mg/dL',
        source: 'lab',
        note: 'Fasting morning sugar',
        takenAt: now - (dayMs * 10),
        updatedAt: now,
      ),
      VitalRecord(
        id: 'vital_ammi_sugar_2',
        profileId: ammi.id,
        type: 'sugar',
        value: 168,
        unit: 'mg/dL',
        source: 'photo',
        note: 'Glucometer reading before breakfast',
        takenAt: now - (dayMs * 2),
        updatedAt: now,
      ),
      VitalRecord(
        id: 'vital_ammi_bp_0',
        profileId: ammi.id,
        type: 'bp',
        value: 132,
        secondaryValue: 84,
        unit: 'mmHg',
        source: 'manual',
        note: 'Clinic follow-up BP',
        takenAt: now - (dayMs * 12),
        updatedAt: now,
      ),
      VitalRecord(
        id: 'vital_ammi_bp_1',
        profileId: ammi.id,
        type: 'bp',
        value: 138,
        secondaryValue: 86,
        unit: 'mmHg',
        source: 'manual',
        note: 'Evening home BP check',
        takenAt: now - (dayMs * 5),
        updatedAt: now,
      ),
      VitalRecord(
        id: 'vital_ammi_bp_2',
        profileId: ammi.id,
        type: 'bp',
        value: 144,
        secondaryValue: 90,
        unit: 'mmHg',
        source: 'photo',
        note: 'Morning BP monitor reading',
        takenAt: now - dayMs,
        updatedAt: now,
      ),
    ];

    for (final vital in ammiVitals) {
      await saveVital(vital);
    }

    return _localDb.getProfiles();
  }
}
