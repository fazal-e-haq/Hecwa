import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db_repository.dart';
import '../models/hecwa_models.dart';
import '../state/app_providers.dart';
import 'clinical_safety_engine.dart';
import 'scan_analysis_models.dart';

/// Orchestrates Hecwa's Cloud Functions v2 (Vertex AI Gemini 3.8 Flash) agent
/// calls, Firebase Storage scan uploads, and local + Firestore persistence.
class CloudAgentService {
  CloudAgentService({
    required LocalDbRepository localDb,
    FirebaseFunctions? functions,
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
    FirebaseAuth? auth,
  }) : this._(
         localDb,
         functions ?? FirebaseFunctions.instanceFor(region: 'us-central1'),
         firestore ?? FirebaseFirestore.instance,
         storage ?? FirebaseStorage.instance,
         auth ?? FirebaseAuth.instance,
       );

  CloudAgentService._(
    this._localDb,
    this._functions,
    this._firestore,
    this._storage,
    this._auth,
  );

  final LocalDbRepository _localDb;
  final FirebaseFunctions _functions;
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  /// Calls `analyzeDocumentAgent` (Vertex AI Gemini 3.8 Flash + multi-turn tool calling),
  /// persists the scan record locally & in Firestore, and uploads image to Firebase Storage.
  Future<DocumentAnalysisResult> analyzeDocument({
    required Uint8List bytes,
    required String mimeType,
    required FamilyProfile profile,
    required String languageCode,
    String documentHint = 'auto',
    String? imageAssetPath,
  }) async {
    final scanId = 'scan_${const Uuid().v4().substring(0, 10)}';
    final activeMeds = await _localDb.getMedications(profile.id);

    final callable = _functions.httpsCallable(
      'analyzeDocumentAgent',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
    );

    final response = await callable.call<dynamic>({
      'imageBase64': base64Encode(bytes),
      'mimeType': mimeType,
      'profileId': profile.id,
      'language': languageCode,
      'documentHint': documentHint,
      'fallbackProfileContext': {
        'profileId': profile.id,
        'name': profile.name,
        'relation': profile.relation,
        'age': profile.age,
        'gender': profile.gender,
        'preferredLanguage': profile.preferredLanguage,
        'allergies': profile.allergies,
        'conditions': profile.conditions,
        'activeMedications': activeMeds
            .where((m) => m.active)
            .map(
              (m) => {
                'id': m.id,
                'brand': m.brand,
                'salt': m.salt,
                'strength': m.strength,
                'form': m.form,
                'doseCode': m.doseCode,
                'times': m.times,
                'withFood': m.withFood,
                'stock': m.stock,
              },
            )
            .toList(),
      },
    });

    final map = _deepConvertMap(response.data);

    // Upload scan image to Firebase Storage (best-effort so scan never blocks if storage bucket not initialized yet).
    String imageUrl = imageAssetPath ?? '';
    final uid = _auth.currentUser?.uid;
    if (uid != null && imageAssetPath == null) {
      try {
        final ext = mimeType.contains('pdf') ? 'pdf' : 'jpg';
        final ref = _storage.ref('users/$uid/scans/$scanId.$ext');
        await ref.putData(bytes, SettableMetadata(contentType: mimeType));
        imageUrl = await ref.getDownloadURL();
      } catch (e) {
        debugPrint('Storage upload skipped (non-blocking): $e');
      }
    }

    final result = DocumentAnalysisResult.fromFunctionResponse(
      scanId: scanId,
      profileId: profile.id,
      map: map,
      imageBytes: mimeType.startsWith('image/') ? bytes : null,
      imageAssetPath: imageAssetPath,
      imageUrl: imageUrl,
    );

    // Save scan record locally + to Firestore (Tool 6: `save_scan_record`).
    final now = DateTime.now().millisecondsSinceEpoch;
    final scanRecord = ScanRecord(
      id: scanId,
      profileId: profile.id,
      type: result.documentType,
      imageUrl: imageUrl,
      extracted: {
        'clinicOrLabName': result.clinicOrLabName,
        'patientNameOnDoc': result.patientNameOnDoc,
        'medicines': result.medicines.map((e) => e.toMap()).toList(),
        'labTests': result.labTests.map((e) => e.toMap()).toList(),
        'unclearItems': result.unclearItems.map((e) => e.toMap()).toList(),
        'totalPotentialSavingsPkr': result.totalPotentialSavingsPkr,
      },
      summaryLocalized: result.summaryLocalized,
      summaryEn: result.summaryEn,
      safety: result.safety.toMap(),
      trace: result.trace.map((e) => e.toMap()).toList(),
      createdAt: now,
      updatedAt: now,
      isSynced: false,
    );

    await _localDb.upsertScan(scanRecord);

    if (uid != null) {
      try {
        await _firestore
            .collection('users')
            .doc(uid)
            .collection('profiles')
            .doc(profile.id)
            .collection('scans')
            .doc(scanId)
            .set(scanRecord.toFirestore(), SetOptions(merge: true));
        await _localDb.markRecordSynced('scans', scanId);
      } catch (e) {
        debugPrint('Scan record queued for offline Firestore sync: $e');
      }
    }

    return result;
  }

  /// Refreshes & caches the active profile's personalized Pakistani Health Diet Guide.
  Future<Map<String, dynamic>> refreshDietGuide({
    required FamilyProfile profile,
    required String languageCode,
  }) async {
    final activeMeds = await _localDb.getMedications(profile.id);
    final callable = _functions.httpsCallable(
      'generateDietGuide',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
    );
    final res = await callable.call<dynamic>({
      'profileId': profile.id,
      'language': languageCode,
      'fallbackProfileContext': {
        'profileId': profile.id,
        'name': profile.name,
        'relation': profile.relation,
        'age': profile.age,
        'gender': profile.gender,
        'preferredLanguage': languageCode,
        'allergies': profile.allergies,
        'conditions': profile.conditions,
        'activeMedications': activeMeds
            .where((m) => m.active)
            .map((m) => {'brand': m.brand, 'salt': m.salt})
            .toList(),
      },
    });
    final dietGuide = _deepConvertMap(res.data);
    await _localDb.upsertProfile(
      profile.copyWith(
        dietGuide: dietGuide,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    return dietGuide;
  }

  /// Extracts a numeric reading from a glucometer or digital BP monitor screen photo
  /// using `analyzeDocumentAgent` (`documentHint: 'vital_device'`).
  Future<MeterReadingExtraction?> extractVitalFromMeterPhoto({
    required Uint8List bytes,
    required FamilyProfile profile,
    required String languageCode,
  }) async {
    final callable = _functions.httpsCallable(
      'analyzeDocumentAgent',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
    );

    final response = await callable.call<dynamic>({
      'imageBase64': base64Encode(bytes),
      'mimeType': 'image/jpeg',
      'profileId': profile.id,
      'language': languageCode,
      'documentHint': 'lab',
      'fallbackProfileContext': {
        'profileId': profile.id,
        'name': profile.name,
        'relation': profile.relation,
        'age': profile.age,
        'gender': profile.gender,
        'preferredLanguage': profile.preferredLanguage,
        'allergies': profile.allergies,
        'conditions': profile.conditions,
        'activeMedications': const [],
      },
    });

    final map = _deepConvertMap(response.data);
    final result = DocumentAnalysisResult.fromFunctionResponse(
      scanId: 'meter_${const Uuid().v4().substring(0, 8)}',
      profileId: profile.id,
      map: map,
    );

    final combined = [
      result.summaryEn,
      result.summaryLocalized,
      ...result.labTests.map((t) => '${t.testName}: ${t.patientValue} ${t.unit}'),
    ].join(' ');

    // 1. Check BP pattern e.g. 144/90
    final bpMatch = RegExp(r'\b(8\d|9\d|1\d{2}|2[0-4]\d)\s*/\s*(4\d|5\d|6\d|7\d|8\d|9\d|1[0-4]\d)\b')
        .firstMatch(combined);
    if (bpMatch != null) {
      final sys = double.tryParse(bpMatch.group(1)!);
      final dia = double.tryParse(bpMatch.group(2)!);
      if (sys != null && dia != null) {
        return MeterReadingExtraction(
          type: 'bp',
          value: sys,
          secondaryValue: dia,
          unit: 'mmHg',
          note: 'Scanned from BP monitor photo',
        );
      }
    }

    // 2. Check structured labTest numericValue for sugar / HbA1c / cholesterol
    for (final test in result.labTests) {
      final name = test.testName.toLowerCase();
      final numVal =
          test.numericValue ??
          double.tryParse(
            RegExp(r'\d+(?:\.\d+)?').firstMatch(test.patientValue)?.group(0) ??
                '',
          );
      if (numVal == null || numVal <= 0) continue;
      if (name.contains('hba1c') || name.contains('a1c')) {
        return MeterReadingExtraction(
          type: 'hba1c',
          value: numVal,
          unit: '%',
          note: 'Scanned from report/device photo',
        );
      }
      if (name.contains('chol')) {
        return MeterReadingExtraction(
          type: 'cholesterol',
          value: numVal,
          unit: 'mg/dL',
          note: 'Scanned from report/device photo',
        );
      }
      if (name.contains('sugar') || name.contains('gluc')) {
        return MeterReadingExtraction(
          type: 'sugar',
          value: numVal,
          unit: 'mg/dL',
          note: 'Scanned from glucometer photo',
        );
      }
    }

    // 3. Fallback single glucometer number (40..550 mg/dL)
    final sugarMatch = RegExp(r'\b([4-9]\d|[1-4]\d{2}|5[0-4]\d)\b')
        .firstMatch(combined);
    if (sugarMatch != null) {
      final val = double.tryParse(sugarMatch.group(1)!);
      if (val != null) {
        return MeterReadingExtraction(
          type: 'sugar',
          value: val,
          unit: 'mg/dL',
          note: 'Scanned from glucometer photo',
        );
      }
    }

    return null;
  }
}

Map<String, dynamic> _deepConvertMap(dynamic raw) {
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), _deepConvert(value)));
  }
  return const {};
}

dynamic _deepConvert(dynamic value) {
  if (value is Map) return _deepConvertMap(value);
  if (value is List) return value.map(_deepConvert).toList();
  return value;
}

final clinicalSafetyEngineProvider = Provider<ClinicalSafetyEngine>((ref) {
  return ClinicalSafetyEngine(ref.watch(localDbProvider));
});

final cloudAgentServiceProvider = Provider<CloudAgentService>((ref) {
  return CloudAgentService(localDb: ref.watch(localDbProvider));
});

/// Holds the latest scan analysis result for seamless navigation to Result & Audit Screen.
final latestScanResultProvider = StateProvider<DocumentAnalysisResult?>(
  (ref) => null,
);

/// Scans stored locally for the active family member.
final activeProfileScansProvider = FutureProvider<List<ScanRecord>>((ref) async {
  final profile = ref.watch(activeProfileProvider);
  if (profile == null) return const [];
  return ref.watch(localDbProvider).getScans(profile.id);
});
