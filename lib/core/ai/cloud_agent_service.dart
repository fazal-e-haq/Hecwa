import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/local_db_repository.dart';
import '../models/diet_guide_models.dart';
import '../models/hecwa_models.dart';
import '../state/app_providers.dart';
import '../utils/hecwa_id.dart';
import 'clinical_safety_engine.dart';
import 'offline_diet_engine.dart';
import 'scan_analysis_models.dart';

/// Orchestrates Hecwa's Cloud Functions v2 (Vertex AI Gemini 3.8 Flash) agent
/// calls and local + Cloud Firestore persistence.
class CloudAgentService {
  CloudAgentService({
    required LocalDbRepository localDb,
    FirebaseFunctions? functions,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : this._(localDb, functions, firestore, auth);

  CloudAgentService._(
    this._localDb,
    this._functionsOverride,
    this._firestoreOverride,
    this._authOverride,
  );

  final LocalDbRepository _localDb;
  final FirebaseFunctions? _functionsOverride;
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;

  FirebaseFunctions get _functions =>
      _functionsOverride ??
      FirebaseFunctions.instanceFor(region: 'us-central1');
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  String? get _safeUid {
    try {
      return _auth.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  /// Calls `analyzeDocumentAgent` (Vertex AI Gemini 3.8 Flash + multi-turn tool calling)
  /// and persists the scan record locally & in Cloud Firestore.
  Future<DocumentAnalysisResult> analyzeDocument({
    required Uint8List bytes,
    required String mimeType,
    required FamilyProfile profile,
    required String languageCode,
    String documentHint = 'auto',
    String? imageAssetPath,
    bool saveRelatedRecords = true,
  }) async {
    final scanId = HecwaId.prefixed('scan', 10);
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

    // Keep scan images local / in-memory to avoid redundant Firebase Storage SDK overhead.
    final imageUrl = imageAssetPath ?? '';
    final uid = _auth.currentUser?.uid;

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
        'summaryLanguage': result.language,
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

    // Extract & store numeric vitals from lab report scans into Sehat File.
    if (saveRelatedRecords && result.labTests.isNotEmpty) {
      await _persistVitalsFromLabScan(
        result: result,
        profileId: profile.id,
        now: now,
        uid: uid,
      );
    }

    // Automatically refresh & store personalized food/fruit guide using the
    // freshly stored scan, vitals, active medications, and profile history.
    if (saveRelatedRecords) {
      try {
        await refreshDietGuide(
          profile: profile,
          languageCode: languageCode,
          latestScan: result,
          isOnline: true,
        );
      } catch (_) {
        debugPrint('Post-scan diet guide refresh skipped.');
      }
    }

    return result;
  }

  Future<void> _persistVitalsFromLabScan({
    required DocumentAnalysisResult result,
    required String profileId,
    required int now,
    String? uid,
  }) async {
    final seenTypes = <String>{};
    for (final test in result.labTests) {
      final name = test.testName.toLowerCase();
      final numVal =
          test.numericValue ??
          double.tryParse(
            RegExp(r'\d+(?:\.\d+)?').firstMatch(test.patientValue)?.group(0) ??
                '',
          );
      if (numVal == null || numVal <= 0 || numVal > 2000) continue;

      String? vitalType;
      String unit = test.unit;
      if (name.contains('hba1c') || name.contains('a1c')) {
        vitalType = 'hba1c';
        unit = unit.isNotEmpty ? unit : '%';
      } else if (name.contains('chol')) {
        vitalType = 'cholesterol';
        unit = unit.isNotEmpty ? unit : 'mg/dL';
      } else if (name.contains('sugar') || name.contains('gluc')) {
        vitalType = 'sugar';
        unit = unit.isNotEmpty ? unit : 'mg/dL';
      }

      if (vitalType == null || !seenTypes.add(vitalType)) continue;

      final vital = VitalRecord(
        id: 'vital_${result.scanId}_$vitalType',
        profileId: profileId,
        type: vitalType,
        value: numVal,
        unit: unit,
        source: 'lab',
        note: '${test.testName} (${test.status}) — ${result.clinicOrLabName}',
        takenAt: now,
        updatedAt: now,
        isSynced: false,
      );
      await _localDb.upsertVital(vital);

      if (uid != null) {
        try {
          await _firestore
              .collection('users')
              .doc(uid)
              .collection('profiles')
              .doc(profileId)
              .collection('vitals')
              .doc(vital.id)
              .set(vital.toFirestore(), SetOptions(merge: true));
          await _localDb.markRecordSynced('vitals', vital.id);
        } catch (e) {
          debugPrint('Lab vital queued for offline Firestore sync: $e');
        }
      }
    }
  }

  /// Refreshes & caches the active profile's personalized Pakistani Food & Fruit
  /// Guide (with exact portions, serving steps, timing, clinical rationale, and
  /// food-drug notes). Calls Cloud Vertex AI `generateDietGuide` when online and
  /// seamlessly falls back to [OfflineDietEngine] when offline or cloud fails.
  Future<DietGuide> refreshDietGuide({
    required FamilyProfile profile,
    required String languageCode,
    DocumentAnalysisResult? latestScan,
    bool isOnline = true,
  }) async {
    final activeMeds = (await _localDb.getMedications(profile.id))
        .where((m) => m.active)
        .toList();
    final recentVitals = await _localDb.getVitals(profile.id);

    DietGuide? generated;
    var syncedFromCloud = false;

    if (isOnline) {
      try {
        final callable = _functions.httpsCallable(
          'generateDietGuide',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 90)),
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
          'recentVitals': recentVitals
              .take(6)
              .map(
                (v) => {
                  'type': v.type,
                  'value': v.value,
                  if (v.secondaryValue != null)
                    'secondaryValue': v.secondaryValue,
                  'unit': v.unit,
                },
              )
              .toList(),
          if (latestScan != null)
            'latestScanContext': {
              'scanId': latestScan.scanId,
              'documentType': latestScan.documentType,
              'clinicOrLabName': latestScan.clinicOrLabName,
              'summaryEn': latestScan.summaryEn,
              'medicines': latestScan.medicines
                  .map(
                    (m) => {
                      'brand': m.brand,
                      'salt': m.salt,
                      'strength': m.strength,
                      'foodTiming': m.foodTiming,
                    },
                  )
                  .toList(),
              'labTests': latestScan.labTests
                  .map(
                    (t) => {
                      'testName': t.testName,
                      'patientValue': t.patientValue,
                      'referenceRange': t.referenceRange,
                      'status': t.status,
                    },
                  )
                  .toList(),
            },
        });
        final parsed = DietGuide.fromMap(_deepConvertMap(res.data));
        if (!parsed.isEmpty) {
          generated = parsed;
          syncedFromCloud = true;
        }
      } catch (e) {
        debugPrint(
          'Cloud generateDietGuide unavailable — using offline nutrition engine: $e',
        );
      }
    }

    final finalGuide =
        generated ??
        OfflineDietEngine.buildPersonalizedGuide(
          profile: profile,
          activeMedications: activeMeds,
          recentVitals: recentVitals,
          latestScan: latestScan,
          languageCode: languageCode,
        );

    final updatedProfile = profile.copyWith(
      dietGuide: finalGuide.toMap(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      isSynced: syncedFromCloud,
    );
    await _localDb.upsertProfile(updatedProfile);

    // If generated offline while signed in & online, push to Firestore immediately;
    // otherwise leave isSynced = false so HecwaSyncService syncs on reconnect.
    final uid = _safeUid;
    if (!syncedFromCloud && isOnline && uid != null) {
      try {
        await _firestore
            .collection('users')
            .doc(uid)
            .collection('profiles')
            .doc(profile.id)
            .set(updatedProfile.toFirestore(), SetOptions(merge: true));
        await _localDb.markRecordSynced('profiles', profile.id);
      } catch (e) {
        debugPrint('DietGuide queued for offline Firestore sync: $e');
      }
    }

    return finalGuide;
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
      scanId: HecwaId.prefixed('meter'),
      profileId: profile.id,
      map: map,
    );

    final combined = [
      result.summaryEn,
      result.summaryLocalized,
      ...result.labTests.map(
        (t) => '${t.testName}: ${t.patientValue} ${t.unit}',
      ),
    ].join(' ');

    // 1. Check BP pattern e.g. 144/90
    final bpMatch = RegExp(
      r'\b(8\d|9\d|1\d{2}|2[0-4]\d)\s*/\s*(4\d|5\d|6\d|7\d|8\d|9\d|1[0-4]\d)\b',
    ).firstMatch(combined);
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
    final scanId = HecwaId.prefixed('scan_off');
    final isLab = assetPath.contains('lab_report');
    final activeMeds = await _localDb.getMedications(profile.id);
    final engine = ClinicalSafetyEngine(_localDb);

    if (isLab) {
      final labResult = DocumentAnalysisResult(
        scanId: scanId,
        profileId: profile.id,
        documentType: 'lab',
        clinicOrLabName: 'Chughtai Diagnostic Lab (Offline Sample)',
        patientNameOnDoc: profile.name,
        language: languageCode,
        modelUsed: 'offline_deterministic_audit',
        summaryLocalized: 'Offline sample review: Fasting Blood Sugar (168 mg/dL) and HbA1c (7.4%) are above normal target range; Hemoglobin and Total Cholesterol are borderline/normal. Discuss these values with your doctor.',
        summaryEn: 'Fasting Glucose 168 mg/dL (High-Risk), HbA1c 7.4% (High-Risk), Hemoglobin 12.6 g/dL (Normal), Total Cholesterol 212 mg/dL (Borderline).',
        medicines: const [],
        labTests: const [
          ExtractedLabTestItem(
            testName: 'Fasting Blood Sugar',
            patientValue: '168 mg/dL',
            numericValue: 168,
            unit: 'mg/dL',
            referenceRange: '70 - 100 mg/dL',
            status: 'High-Risk',
            explanationLocalized: 'Above typical fasting range — share with your doctor before any dose changes.',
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
            explanationLocalized: 'Borderline high — low-oil home cooking and regular walking help alongside medical care.',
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
          summary: '2 lab values are above target range. Please confirm with your doctor or pharmacist.',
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
        disclaimer: '',
        imageAssetPath: assetPath,
        imageUrl: assetPath,
      );
      await _persistOfflineScanAndDiet(
        result: labResult,
        profile: profile,
        languageCode: languageCode,
      );
      return labResult;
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
    for (final m in sampleMedsInput) {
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
          purposeLocalized: '',
          sideEffectsLocalized:
              'Confirm side effects with your doctor or pharmacist.',
          dietTipLocalized: m.foodTiming == 'after_food'
              ? 'Take after a light meal with water.'
              : 'Take consistently at the same time daily.',
          learnMoreLinks: const [
            LearnMoreLink(
              label: 'DRAP Pakistan',
              url: 'https://www.dra.gov.pk/',
            ),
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
        ),
      );
    }

    final elapsed = DateTime.now().millisecondsSinceEpoch - tStart;
    final rxResult = DocumentAnalysisResult(
      scanId: scanId,
      profileId: profile.id,
      documentType: 'prescription',
      clinicOrLabName: 'Al-Shifa Medical Clinic (Offline Local Audit)',
      patientNameOnDoc: profile.name,
      language: languageCode,
      modelUsed: 'offline_deterministic_audit',
      summaryLocalized:
          'Offline Safety Audit completed for ${profile.name.split(' ').first}: found ${safetyAudit.issues.length} safety flag(s).',
      summaryEn:
          'Offline sample report: ${safetyAudit.issues.length} safety flags (${safetyAudit.overallLevel.toUpperCase()}).',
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
      totalPotentialSavingsPkr: 0,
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
      ],
      disclaimer: '',
      imageAssetPath: assetPath,
      imageUrl: assetPath,
    );
    await _persistOfflineScanAndDiet(
      result: rxResult,
      profile: profile,
      languageCode: languageCode,
    );
    return rxResult;
  }

  Future<void> _persistOfflineScanAndDiet({
    required DocumentAnalysisResult result,
    required FamilyProfile profile,
    required String languageCode,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final scanRecord = ScanRecord(
      id: result.scanId,
      profileId: profile.id,
      type: result.documentType,
      imageUrl: result.imageUrl,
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

    if (result.labTests.isNotEmpty) {
      await _persistVitalsFromLabScan(
        result: result,
        profileId: profile.id,
        now: now,
      );
    }

    await refreshDietGuide(
      profile: profile,
      languageCode: languageCode,
      latestScan: result,
      isOnline: false,
    );
  }
}

Map<String, dynamic> _deepConvertMap(dynamic raw) {
  if (raw is Map) {
    return raw.map(
      (key, value) => MapEntry(key.toString(), _deepConvert(value)),
    );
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
final activeProfileScansProvider = FutureProvider<List<ScanRecord>>((
  ref,
) async {
  final profile = ref.watch(activeProfileProvider);
  if (profile == null) return const [];
  return ref.watch(localDbProvider).getScans(profile.id);
});
