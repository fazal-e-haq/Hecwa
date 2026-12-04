import 'dart:typed_data';

import '../models/hecwa_models.dart';

class AgentTraceEntry {
  const AgentTraceEntry({
    required this.toolName,
    required this.title,
    required this.inputSummary,
    required this.outputSummary,
    required this.durationMs,
    this.status = 'ok',
  });

  final String toolName;
  final String title;
  final String inputSummary;
  final String outputSummary;
  final int durationMs;
  final String status;

  factory AgentTraceEntry.fromMap(Map<String, dynamic> map) {
    return AgentTraceEntry(
      toolName: (map['toolName'] ?? '').toString(),
      title: (map['title'] ?? map['toolName'] ?? '').toString(),
      inputSummary: (map['inputSummary'] ?? '').toString(),
      outputSummary: (map['outputSummary'] ?? '').toString(),
      durationMs: (map['durationMs'] is num)
          ? (map['durationMs'] as num).toInt()
          : 0,
      status: (map['status'] ?? 'ok').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'toolName': toolName,
    'title': title,
    'inputSummary': inputSummary,
    'outputSummary': outputSummary,
    'durationMs': durationMs,
    'status': status,
  };
}

class SameSaltAlternativeItem {
  const SameSaltAlternativeItem({
    required this.id,
    required this.brand,
    required this.salt,
    required this.strength,
    required this.form,
    required this.manufacturer,
    required this.drapRegNo,
    required this.officialPricePkr,
    required this.packSize,
    required this.savingsPkr,
  });

  final String id;
  final String brand;
  final String salt;
  final String strength;
  final String form;
  final String manufacturer;
  final String drapRegNo;
  final int officialPricePkr;
  final String packSize;
  final int savingsPkr;

  factory SameSaltAlternativeItem.fromMap(Map<String, dynamic> map) {
    return SameSaltAlternativeItem(
      id: (map['id'] ?? '').toString(),
      brand: (map['brand'] ?? '').toString(),
      salt: (map['salt'] ?? '').toString(),
      strength: (map['strength'] ?? '').toString(),
      form: (map['form'] ?? 'Tablet').toString(),
      manufacturer: (map['manufacturer'] ?? '').toString(),
      drapRegNo: (map['drapRegNo'] ?? '').toString(),
      officialPricePkr: (map['officialPricePkr'] is num)
          ? (map['officialPricePkr'] as num).toInt()
          : 0,
      packSize: (map['packSize'] ?? '').toString(),
      savingsPkr: (map['savingsPkr'] is num)
          ? (map['savingsPkr'] as num).toInt()
          : 0,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'brand': brand,
    'salt': salt,
    'strength': strength,
    'form': form,
    'manufacturer': manufacturer,
    'drapRegNo': drapRegNo,
    'officialPricePkr': officialPricePkr,
    'packSize': packSize,
    'savingsPkr': savingsPkr,
  };
}

class LearnMoreLink {
  const LearnMoreLink({required this.label, required this.url});

  final String label;
  final String url;

  factory LearnMoreLink.fromMap(Map<String, dynamic> map) {
    return LearnMoreLink(
      label: (map['label'] ?? 'Learn more').toString(),
      url: (map['url'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {'label': label, 'url': url};
}

class ExtractedMedicineItem {
  const ExtractedMedicineItem({
    required this.brand,
    required this.salt,
    required this.strength,
    required this.form,
    required this.doseCode,
    required this.doseExplanationLocalized,
    required this.foodTiming,
    required this.durationDays,
    required this.confidence,
    required this.purposeLocalized,
    required this.sideEffectsLocalized,
    required this.dietTipLocalized,
    this.prescribedPricePkr,
    this.maxSavingsPkr = 0,
    this.sameSaltAlternatives = const [],
    this.learnMoreLinks = const [],
  });

  final String brand;
  final String salt;
  final String strength;
  final String form;
  final String doseCode;
  final String doseExplanationLocalized;
  final String foodTiming;
  final int durationDays;
  final double confidence;
  final String purposeLocalized;
  final String sideEffectsLocalized;
  final String dietTipLocalized;
  final int? prescribedPricePkr;
  final int maxSavingsPkr;
  final List<SameSaltAlternativeItem> sameSaltAlternatives;
  final List<LearnMoreLink> learnMoreLinks;

  factory ExtractedMedicineItem.fromMap(Map<String, dynamic> map) {
    return ExtractedMedicineItem(
      brand: (map['brand'] ?? '').toString(),
      salt: (map['salt'] ?? '').toString(),
      strength: (map['strength'] ?? '').toString(),
      form: (map['form'] ?? 'Tablet').toString(),
      doseCode: (map['doseCode'] ?? 'OD').toString(),
      doseExplanationLocalized: (map['doseExplanationLocalized'] ?? '')
          .toString(),
      foodTiming: (map['foodTiming'] ?? 'after_food').toString(),
      durationDays: (map['durationDays'] is num)
          ? (map['durationDays'] as num).toInt()
          : 7,
      confidence: (map['confidence'] is num)
          ? (map['confidence'] as num).toDouble()
          : 0.9,
      purposeLocalized: (map['purposeLocalized'] ?? '').toString(),
      sideEffectsLocalized: (map['sideEffectsLocalized'] ?? '').toString(),
      dietTipLocalized: (map['dietTipLocalized'] ?? '').toString(),
      prescribedPricePkr: (map['prescribedPricePkr'] is num)
          ? (map['prescribedPricePkr'] as num).toInt()
          : null,
      maxSavingsPkr: (map['maxSavingsPkr'] is num)
          ? (map['maxSavingsPkr'] as num).toInt()
          : 0,
      sameSaltAlternatives: _mapList(map['sameSaltAlternatives'])
          .map(SameSaltAlternativeItem.fromMap)
          .toList(),
      learnMoreLinks: _mapList(map['learnMoreLinks'])
          .map(LearnMoreLink.fromMap)
          .toList(),
    );
  }

  Map<String, dynamic> toMap() => {
    'brand': brand,
    'salt': salt,
    'strength': strength,
    'form': form,
    'doseCode': doseCode,
    'doseExplanationLocalized': doseExplanationLocalized,
    'foodTiming': foodTiming,
    'durationDays': durationDays,
    'confidence': confidence,
    'purposeLocalized': purposeLocalized,
    'sideEffectsLocalized': sideEffectsLocalized,
    'dietTipLocalized': dietTipLocalized,
    if (prescribedPricePkr != null) 'prescribedPricePkr': prescribedPricePkr,
    'maxSavingsPkr': maxSavingsPkr,
    'sameSaltAlternatives': sameSaltAlternatives.map((e) => e.toMap()).toList(),
    'learnMoreLinks': learnMoreLinks.map((e) => e.toMap()).toList(),
  };
}

class ExtractedLabTestItem {
  const ExtractedLabTestItem({
    required this.testName,
    required this.patientValue,
    this.numericValue,
    this.unit = '',
    required this.referenceRange,
    required this.status,
    required this.explanationLocalized,
  });

  final String testName;
  final String patientValue;
  final double? numericValue;
  final String unit;
  final String referenceRange;
  final String status; // Normal | Borderline | High-Risk
  final String explanationLocalized;

  factory ExtractedLabTestItem.fromMap(Map<String, dynamic> map) {
    return ExtractedLabTestItem(
      testName: (map['testName'] ?? '').toString(),
      patientValue: (map['patientValue'] ?? '').toString(),
      numericValue: (map['numericValue'] is num)
          ? (map['numericValue'] as num).toDouble()
          : null,
      unit: (map['unit'] ?? '').toString(),
      referenceRange: (map['referenceRange'] ?? '').toString(),
      status: (map['status'] ?? 'Unverified').toString(),
      explanationLocalized: (map['explanationLocalized'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'testName': testName,
    'patientValue': patientValue,
    if (numericValue != null) 'numericValue': numericValue,
    'unit': unit,
    'referenceRange': referenceRange,
    'status': status,
    'explanationLocalized': explanationLocalized,
  };
}

class UnclearHandwritingItem {
  const UnclearHandwritingItem({
    required this.rawText,
    required this.possibleMatch,
    required this.confidence,
    required this.reason,
    this.confirmedText,
  });

  final String rawText;
  final String possibleMatch;
  final double confidence;
  final String reason;
  final String? confirmedText;

  UnclearHandwritingItem copyWith({String? confirmedText}) {
    return UnclearHandwritingItem(
      rawText: rawText,
      possibleMatch: possibleMatch,
      confidence: confidence,
      reason: reason,
      confirmedText: confirmedText ?? this.confirmedText,
    );
  }

  factory UnclearHandwritingItem.fromMap(Map<String, dynamic> map) {
    return UnclearHandwritingItem(
      rawText: (map['rawText'] ?? '').toString(),
      possibleMatch: (map['possibleMatch'] ?? '').toString(),
      confidence: (map['confidence'] is num)
          ? (map['confidence'] as num).toDouble()
          : 0.5,
      reason: (map['reason'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'rawText': rawText,
    'possibleMatch': possibleMatch,
    'confidence': confidence,
    'reason': reason,
    if (confirmedText != null) 'confirmedText': confirmedText,
  };
}

class SafetyFlagItem {
  const SafetyFlagItem({
    required this.category,
    required this.severity,
    required this.title,
    required this.detail,
    this.involvedMedicines = const [],
  });

  final String category; // duplicate_salt | allergy_clash | drug_interaction | age_dose_caution
  final String severity; // danger | caution
  final String title;
  final String detail;
  final List<String> involvedMedicines;

  factory SafetyFlagItem.fromMap(Map<String, dynamic> map) {
    final rawInvolved = map['involvedMedicines'];
    return SafetyFlagItem(
      category: (map['category'] ?? '').toString(),
      severity: (map['severity'] ?? 'caution').toString(),
      title: (map['title'] ?? '').toString(),
      detail: (map['detail'] ?? '').toString(),
      involvedMedicines: rawInvolved is List
          ? rawInvolved.map((e) => e.toString()).toList()
          : const [],
    );
  }

  Map<String, dynamic> toMap() => {
    'category': category,
    'severity': severity,
    'title': title,
    'detail': detail,
    'involvedMedicines': involvedMedicines,
  };
}

class SafetyAuditSummary {
  const SafetyAuditSummary({
    required this.overallLevel,
    required this.summary,
    this.issues = const [],
  });

  final String overallLevel; // safe | caution | danger
  final String summary;
  final List<SafetyFlagItem> issues;

  factory SafetyAuditSummary.fromMap(Map<String, dynamic> map) {
    return SafetyAuditSummary(
      overallLevel: (map['overallLevel'] ?? 'safe').toString(),
      summary: (map['summary'] ?? '').toString(),
      issues: _mapList(map['issues']).map(SafetyFlagItem.fromMap).toList(),
    );
  }

  Map<String, dynamic> toMap() => {
    'overallLevel': overallLevel,
    'summary': summary,
    'issues': issues.map((e) => e.toMap()).toList(),
  };
}

class DraftScheduleEntry {
  const DraftScheduleEntry({
    required this.brand,
    required this.salt,
    required this.strength,
    required this.form,
    required this.doseCode,
    required this.times,
    required this.periodLabels,
    required this.withFood,
    required this.durationDays,
    this.estimatedPkrSavings = 0,
  });

  final String brand;
  final String salt;
  final String strength;
  final String form;
  final String doseCode;
  final List<String> times;
  final List<String> periodLabels;
  final String withFood;
  final int durationDays;
  final int estimatedPkrSavings;

  factory DraftScheduleEntry.fromMap(Map<String, dynamic> map) {
    return DraftScheduleEntry(
      brand: (map['brand'] ?? '').toString(),
      salt: (map['salt'] ?? '').toString(),
      strength: (map['strength'] ?? '').toString(),
      form: (map['form'] ?? 'Tablet').toString(),
      doseCode: (map['doseCode'] ?? 'OD').toString(),
      times: (map['times'] is List)
          ? (map['times'] as List).map((e) => e.toString()).toList()
          : const ['08:00'],
      periodLabels: (map['periodLabels'] is List)
          ? (map['periodLabels'] as List).map((e) => e.toString()).toList()
          : const ['Subah'],
      withFood: (map['withFood'] ?? 'after_food').toString(),
      durationDays: (map['durationDays'] is num)
          ? (map['durationDays'] as num).toInt()
          : 7,
      estimatedPkrSavings: (map['estimatedPkrSavings'] is num)
          ? (map['estimatedPkrSavings'] as num).toInt()
          : 0,
    );
  }

  Map<String, dynamic> toMap() => {
    'brand': brand,
    'salt': salt,
    'strength': strength,
    'form': form,
    'doseCode': doseCode,
    'times': times,
    'periodLabels': periodLabels,
    'withFood': withFood,
    'durationDays': durationDays,
    'estimatedPkrSavings': estimatedPkrSavings,
  };
}

class DocumentAnalysisResult {
  const DocumentAnalysisResult({
    required this.scanId,
    required this.profileId,
    required this.documentType,
    required this.clinicOrLabName,
    required this.patientNameOnDoc,
    required this.language,
    required this.modelUsed,
    required this.summaryLocalized,
    required this.summaryEn,
    required this.medicines,
    required this.labTests,
    required this.unclearItems,
    required this.safety,
    required this.draftSchedule,
    required this.totalPotentialSavingsPkr,
    required this.trace,
    required this.disclaimer,
    this.imageBytes,
    this.imageAssetPath,
    this.imageUrl = '',
  });

  final String scanId;
  final String profileId;
  final String documentType;
  final String clinicOrLabName;
  final String patientNameOnDoc;
  final String language;
  final String modelUsed;
  final String summaryLocalized;
  final String summaryEn;
  final List<ExtractedMedicineItem> medicines;
  final List<ExtractedLabTestItem> labTests;
  final List<UnclearHandwritingItem> unclearItems;
  final SafetyAuditSummary safety;
  final List<DraftScheduleEntry> draftSchedule;
  final int totalPotentialSavingsPkr;
  final List<AgentTraceEntry> trace;
  final String disclaimer;
  final Uint8List? imageBytes;
  final String? imageAssetPath;
  final String imageUrl;

  factory DocumentAnalysisResult.fromFunctionResponse({
    required String scanId,
    required String profileId,
    required Map<String, dynamic> map,
    Uint8List? imageBytes,
    String? imageAssetPath,
    String imageUrl = '',
  }) {
    return DocumentAnalysisResult(
      scanId: scanId,
      profileId: profileId,
      documentType: (map['documentType'] ?? 'prescription').toString(),
      clinicOrLabName: (map['clinicOrLabName'] ?? '').toString(),
      patientNameOnDoc: (map['patientNameOnDoc'] ?? '').toString(),
      language: (map['language'] ?? 'en').toString(),
      modelUsed: (map['modelUsed'] ?? 'gemini-3.8-flash').toString(),
      summaryLocalized: (map['summaryLocalized'] ?? '').toString(),
      summaryEn: (map['summaryEn'] ?? '').toString(),
      medicines: _mapList(map['medicines'])
          .map(ExtractedMedicineItem.fromMap)
          .toList(),
      labTests: _mapList(map['labTests'])
          .map(ExtractedLabTestItem.fromMap)
          .toList(),
      unclearItems: _mapList(map['unclearItems'])
          .map(UnclearHandwritingItem.fromMap)
          .toList(),
      safety: SafetyAuditSummary.fromMap(_asMap(map['safety'])),
      draftSchedule: _mapList(map['draftSchedule'])
          .map(DraftScheduleEntry.fromMap)
          .toList(),
      totalPotentialSavingsPkr: (map['totalPotentialSavingsPkr'] is num)
          ? (map['totalPotentialSavingsPkr'] as num).toInt()
          : 0,
      trace: _mapList(map['trace']).map(AgentTraceEntry.fromMap).toList(),
      disclaimer: (map['disclaimer'] ?? '').toString(),
      imageBytes: imageBytes,
      imageAssetPath: imageAssetPath,
      imageUrl: imageUrl,
    );
  }

  /// Hydrates a full [DocumentAnalysisResult] from a persisted [ScanRecord]
  /// so users can re-open historical scans in Sehat File with full details & Agent Trace.
  factory DocumentAnalysisResult.fromScanRecord(
    ScanRecord record, {
    String language = 'en',
  }) {
    final extracted = record.extracted;
    final isAsset = record.imageUrl.startsWith('assets/');
    return DocumentAnalysisResult(
      scanId: record.id,
      profileId: record.profileId,
      documentType: record.type,
      clinicOrLabName: (extracted['clinicOrLabName'] ?? '').toString(),
      patientNameOnDoc: (extracted['patientNameOnDoc'] ?? '').toString(),
      language:
          extracted['summaryLanguage'] is String &&
              (extracted['summaryLanguage'] as String).trim().isNotEmpty
          ? (extracted['summaryLanguage'] as String).trim()
          : record.summaryLocalized.trim() == record.summaryEn.trim() &&
                record.summaryEn.trim().isNotEmpty
          ? 'en'
          : 'und',
      modelUsed: 'gemini-3.8-flash',
      summaryLocalized: record.summaryLocalized,
      summaryEn: record.summaryEn,
      medicines: _mapList(extracted['medicines'])
          .map(ExtractedMedicineItem.fromMap)
          .toList(),
      labTests: _mapList(extracted['labTests'])
          .map(ExtractedLabTestItem.fromMap)
          .toList(),
      unclearItems: _mapList(extracted['unclearItems'])
          .map(UnclearHandwritingItem.fromMap)
          .toList(),
      safety: SafetyAuditSummary.fromMap(record.safety),
      draftSchedule: const [],
      totalPotentialSavingsPkr: (extracted['totalPotentialSavingsPkr'] is num)
          ? (extracted['totalPotentialSavingsPkr'] as num).toInt()
          : 0,
      trace: record.trace
          .whereType<Map<String, dynamic>>()
          .map(AgentTraceEntry.fromMap)
          .toList(),
      disclaimer: '',
      imageAssetPath: isAsset ? record.imageUrl : null,
      imageUrl: isAsset ? '' : record.imageUrl,
    );
  }
}

/// Structured reading parsed from a glucometer or BP monitor screen photo.
class MeterReadingExtraction {
  const MeterReadingExtraction({
    required this.type, // 'sugar' | 'bp' | 'hba1c' | 'cholesterol'
    required this.value,
    this.secondaryValue,
    required this.unit,
    required this.note,
  });

  final String type;
  final double value;
  final double? secondaryValue;
  final String unit;
  final String note;
}

Map<String, dynamic> _asMap(dynamic raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}

List<Map<String, dynamic>> _mapList(dynamic raw) {
  if (raw is List) {
    return raw.whereType<Map>().map(_asMap).toList();
  }
  return const [];
}
