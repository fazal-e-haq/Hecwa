import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../database/local_db_repository.dart';
import '../models/hecwa_models.dart';

/// Offline-first coordinator syncing local SQLite/Web cache with Cloud Firestore
/// under `users/{uid}/profiles/{profileId}/...`.
class HecwaSyncService {
  HecwaSyncService({
    required LocalDbRepository localDb,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : this._(
         localDb,
         firestore ?? FirebaseFirestore.instance,
         auth ?? FirebaseAuth.instance,
       );

  HecwaSyncService._(this._localDb, this._firestore, this._auth);

  final LocalDbRepository _localDb;
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String? get _uid => _auth.currentUser?.uid;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _firestore.collection('users').doc(uid);

  CollectionReference<Map<String, dynamic>> _profilesCol(String uid) =>
      _userDoc(uid).collection('profiles');

  /// Ensures user root doc exists & pulls any existing cloud profiles into local cache.
  Future<List<FamilyProfile>> pullAndMergeProfiles() async {
    final uid = _uid;
    final local = await _localDb.getProfiles();
    if (uid == null) return local;

    try {
      await _userDoc(uid).set({
        'uid': uid,
        'email': _auth.currentUser?.email ?? '',
        'displayName': _auth.currentUser?.displayName ?? 'Hecwa Family',
        'isDemo': _auth.currentUser?.isAnonymous ?? true,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      }, SetOptions(merge: true));

      final snap = await _profilesCol(uid).get();
      for (final doc in snap.docs) {
        final remote = FamilyProfile.fromFirestore(doc.id, doc.data());
        await _localDb.upsertProfile(remote);

        // Pull active medications & recent dose logs for this profile.
        final medsSnap = await doc.reference.collection('medications').get();
        for (final mDoc in medsSnap.docs) {
          await _localDb.upsertMedication(
            MedicationRecord.fromFirestore(mDoc.id, doc.id, mDoc.data()),
          );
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
      }
    } catch (e) {
      debugPrint('HecwaSyncService pull skipped (offline or rules pending): $e');
    }

    return _localDb.getProfiles();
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
    await _localDb.deleteProfile(profileId);
    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(uid).doc(profileId).delete();
    } catch (e) {
      debugPrint('Remote profile delete deferred: $e');
    }
  }

  Future<void> saveMedication(MedicationRecord med) async {
    final stamped = med.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      isSynced: false,
    );
    await _localDb.upsertMedication(stamped);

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

  Future<void> saveDoseLog(DoseLogRecord log) async {
    final stamped = log.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      isSynced: false,
    );
    await _localDb.upsertDoseLog(stamped);

    final uid = _uid;
    if (uid == null) return;
    try {
      await _profilesCol(uid)
          .doc(stamped.profileId)
          .collection('doseLogs')
          .doc(stamped.id)
          .set(stamped.toFirestore(), SetOptions(merge: true));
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

    // Seed Ammi's active medications (calibrated for duplicate-salt & PKR savings demo!)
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
      await saveMedication(med);
    }

    // Seed baseline vitals for Ammi so trends & delta checks are ready immediately.
    final ammiVitals = [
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
