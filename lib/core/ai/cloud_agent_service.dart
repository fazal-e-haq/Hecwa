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
  }) : this._(localDb, functions, firestore, storage, auth);

  CloudAgentService._(
    this._localDb,
    this._functionsOverride,
    this._firestoreOverride,
    this._storageOverride,
    this._authOverride,
  );

  final LocalDbRepository _localDb;
  final FirebaseFunctions? _functionsOverride;
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseStorage? _storageOverride;
  final FirebaseAuth? _authOverride;

  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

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

  /// Transparent local offline deterministic audit for the 2 bundled Pakistani
  /// demo samples (`sample_parchi_1.jpg` & `sample_lab_report_1.jpg`).
  /// Runs our REAL Dart [ClinicalSafetyEngine] against live SQLite/Web
  /// `medicines_pk.json` (85 brands) and `interactions.json` (20 pairs) when
  /// the device is offline or Cloud Vertex AI is temporarily unavailable.
  Future<DocumentAnalysisResult> runOfflineDemoSampleAudit({
    required String assetPath,
    required FamilyProfile profile,
    required String languageCode,
  }) async {
    final scanId = 'scan_off_${const Uuid().v4().substring(0, 8)}';
    final isLab = assetPath.contains('lab_report');
    final activeMeds = await _localDb.getMedications(profile.id);
    final engine = ClinicalSafetyEngine(_localDb);

    if (isLab) {
      return DocumentAnalysisResult(
        scanId: scanId,
        profileId: profile.id,
        documentType: 'lab',
        clinicOrLabName: 'Chughtai Diagnostic Lab (Offline Sample)',
        patientNameOnDoc: profile.name,
        language: languageCode,
        modelUsed: 'offline_deterministic_audit',
        summaryLocalized:
            'Offline sample review: Fasting Blood Sugar (168 mg/dL) and HbA1c (7.4%) are above normal target range; Hemoglobin and Total Cholesterol are borderline/normal. Discuss these values with your doctor.',
        summaryEn:
            'Fasting Glucose 168 mg/dL (High-Risk), HbA1c 7.4% (High-Risk), Hemoglobin 12.6 g/dL (Normal), Total Cholesterol 212 mg/dL (Borderline).',
        medicines: const [],
        labTests: const [
          ExtractedLabTestItem(
            testName: 'Fasting Blood Sugar',
            patientValue: '168 mg/dL',
            numericValue: 168,
            unit: 'mg/dL',
            referenceRange: '70 - 100 mg/dL',
            status: 'High-Risk',
            explanationLocalized:
                'Above typical fasting range — share with your doctor before any dose changes.',
          ),
          ExtractedLabTestItem(
            testName: 'HbA1c',
            patientValue: '7.4 %',
            numericValue: 7.4,
            unit: '%',
            referenceRange: '< 6.5 %',
            status: 'High-Risk',
            explanationLocalized:
                'Shows average 3-month blood sugar is slightly elevated.',
          ),
          ExtractedLabTestItem(
            testName: 'Total Cholesterol',
            patientValue: '212 mg/dL',
            numericValue: 212,
            unit: 'mg/dL',
            referenceRange: '< 200 mg/dL',
            status: 'Borderline',
            explanationLocalized:
                'Borderline high — low-oil home cooking and regular walking help alongside medical care.',
          ),
          ExtractedLabTestItem(
            testName: 'Hemoglobin (CBC)',
            patientValue: '12.6 g/dL',
            numericValue: 12.6,
            unit: 'g/dL',
            referenceRange: '12.0 - 15.5 g/dL',
            status: 'Normal',
            explanationLocalized: 'Within the healthy normal range.',
          ),
        ],
        unclearItems: const [],
        safety: const SafetyAuditSummary(
          overallLevel: 'caution',
          summary:
              '2 lab values are above target range. Please confirm with your doctor or pharmacist.',
        ),
        draftSchedule: const [],
        totalPotentialSavingsPkr: 0,
        trace: const [
          AgentTraceEntry(
            toolName: 'offline_deterministic_audit',
            title: 'Offline Local Sample Review (Cloud AI unavailable)',
            inputSummary: 'sample_lab_report_1.jpg',
            outputSummary: '4 lab rows structured locally for offline preview',
            durationMs: 3,
            status: 'ok',
          ),
        ],
        disclaimer:
            'This information is for guidance only — always consult a qualified doctor or pharmacist.',
        imageAssetPath: assetPath,
        imageUrl: assetPath,
      );
    }

    // Prescription sample: run REAL ClinicalSafetyEngine + live medicines_pk.json PKR lookup!
    final tStart = DateTime.now().millisecondsSinceEpoch;
    final sampleMedsInput = const [
      (
        brand: 'Neodipar',
        salt: 'Metformin',
        strength: '500mg',
        form: 'Tablet',
        doseCode: '1+0+1',
        foodTiming: 'after_food',
        durationDays: 14,
        confidence: 0.72,
      ),
      (
        brand: 'Augmentin',
        salt: 'Amoxicillin + Clavulanic Acid',
        strength: '625mg',
        form: 'Tablet',
        doseCode: 'BD',
        foodTiming: 'after_food',
        durationDays: 7,
        confidence: 0.94,
      ),
      (
        brand: 'Norvasc',
        salt: 'Amlodipine',
        strength: '5mg',
        form: 'Tablet',
        doseCode: 'OD',
        foodTiming: 'anytime',
        durationDays: 30,
        confidence: 0.96,
      ),
    ];

    final safetyAudit = await engine.auditPrescription(
      newMeds: sampleMedsInput
          .map((m) => (brand: m.brand, salt: m.salt, strength: m.strength))
          .toList(),
      profile: profile,
      activeMedications: activeMeds,
    );

    final extractedItems = <ExtractedMedicineItem>[];
    final drafts = <DraftScheduleEntry>[];
    var totalSavings = 0;

    for (final m in sampleMedsInput) {
      final altsRaw = await _localDb.findSameSaltAlternatives(
        salt: m.salt,
        strength: m.strength,
        form: m.form,
      );
      final prescribedCatalog = altsRaw
          .where((a) => a.brand.toLowerCase() == m.brand.toLowerCase())
          .firstOrNull;
      final prescribedPrice = prescribedCatalog?.officialPricePkr;
      final alts = altsRaw
          .map(
            (a) => SameSaltAlternativeItem(
              id: a.id,
              brand: a.brand,
              salt: a.salt,
              strength: a.strength,
              form: a.form,
              manufacturer: a.manufacturer,
              drapRegNo: a.drapRegNo,
              officialPricePkr: a.officialPricePkr,
              packSize: a.packSize,
              savingsPkr: prescribedPrice != null
                  ? (prescribedPrice - a.officialPricePkr).clamp(0, 99999)
                  : 0,
            ),
          )
          .toList();
      final maxSave = alts.isEmpty
          ? 0
          : alts.map((a) => a.savingsPkr).reduce((a, b) => a > b ? a : b);
      totalSavings += maxSave;

      final parsedDose = ClinicalSafetyEngine.parseDoseCode(m.doseCode);
      extractedItems.add(
        ExtractedMedicineItem(
          brand: m.brand,
          salt: m.salt,
          strength: m.strength,
          form: m.form,
          doseCode: m.doseCode,
          doseExplanationLocalized:
              '${parsedDose.periodLabels.join(' · ')} (${parsedDose.times.join(', ')})',
          foodTiming: m.foodTiming,
          durationDays: m.durationDays,
          confidence: m.confidence,
          purposeLocalized: prescribedCatalog?.purposeEn ?? '',
          sideEffectsLocalized: 'Confirm side effects with your doctor or pharmacist.',
          dietTipLocalized: m.foodTiming == 'after_food'
              ? 'Take after a light meal with water.'
              : 'Take consistently at the same time daily.',
          prescribedPricePkr: prescribedPrice,
          maxSavingsPkr: maxSave,
          sameSaltAlternatives: alts,
          learnMoreLinks: const [
            LearnMoreLink(label: 'DRAP Pakistan', url: 'https://www.dra.gov.pk/'),
          ],
        ),
      );
      drafts.add(
        DraftScheduleEntry(
          brand: m.brand,
          salt: m.salt,
          strength: m.strength,
          form: m.form,
          doseCode: m.doseCode,
          times: parsedDose.times,
          periodLabels: parsedDose.periodLabels,
          withFood: m.foodTiming,
          durationDays: m.durationDays,
          estimatedPkrSavings: maxSave,
        ),
      );
    }

    final elapsed = DateTime.now().millisecondsSinceEpoch - tStart;
    return DocumentAnalysisResult(
      scanId: scanId,
      profileId: profile.id,
      documentType: 'prescription',
      clinicOrLabName: 'Al-Shifa Medical Clinic (Offline Local Audit)',
      patientNameOnDoc: profile.name,
      language: languageCode,
      modelUsed: 'offline_deterministic_audit',
      summaryLocalized:
          'Offline Safety Audit completed for ${profile.name.split(' ').first}: found ${safetyAudit.issues.length} critical safety flag(s) and up to Rs. $totalSavings verified Pakistani same-salt savings.',
      summaryEn:
          'Offline deterministic audit on sample_parchi_1: ${safetyAudit.issues.length} safety flags (${safetyAudit.overallLevel.toUpperCase()}), Rs. $totalSavings PKR same-salt savings.',
      medicines: extractedItems,
      labTests: const [],
      unclearItems: const [
        UnclearHandwritingItem(
          rawText: 'Tab. Neod.. 500mg',
          possibleMatch: 'Neodipar 500mg',
          confidence: 0.72,
          reason: 'Handwriting confidence below 78% — please verify spelling.',
        ),
      ],
      safety: safetyAudit,
      draftSchedule: drafts,
      totalPotentialSavingsPkr: totalSavings,
      trace: [
        AgentTraceEntry(
          toolName: 'get_profile_context',
          title: 'Loaded Local Family Profile Context',
          inputSummary: 'profileId=${profile.id}',
          outputSummary:
              '${profile.name} (${profile.age}y) · ${activeMeds.length} active meds · Allergies: ${profile.allergies.join(', ')}',
          durationMs: 1,
          status: 'ok',
        ),
        AgentTraceEntry(
          toolName: 'check_prescription_safety',
          title: 'Offline Deterministic Safety Engine',
          inputSummary: '3 sample meds vs ${activeMeds.length} active meds',
          outputSummary:
              '${safetyAudit.issues.length} safety flags (${safetyAudit.overallLevel.toUpperCase()})',
          durationMs: elapsed,
          status: safetyAudit.overallLevel == 'safe' ? 'ok' : 'warning',
        ),
        AgentTraceEntry(
          toolName: 'find_same_salt_alternatives',
          title: 'Local Pakistani DRAP Same-Salt Lookup',
          inputSummary: '85 local brands in medicines_pk.json',
          outputSummary: 'Found Rs. $totalSavings total verified PKR savings',
          durationMs: 2,
          status: 'ok',
        ),
      ],
      disclaimer:
          'This information is for guidance only — always consult a qualified doctor or pharmacist.',
      imageAssetPath: assetPath,
      imageUrl: assetPath,
    );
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
