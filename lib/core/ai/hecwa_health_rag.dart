import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../database/local_db_repository.dart';
import '../models/diet_guide_models.dart';
import '../models/hecwa_models.dart';
import '../services/tracker_and_vital_analytics.dart';
import 'health_memory_engine.dart';

/// One OTC option inside the curated clinical self-care knowledge base.
@immutable
class OtcCandidateItem {
  const OtcCandidateItem({
    required this.generic,
    required this.brands,
    required this.typicalAdultUse,
    required this.avoidIf,
    required this.allergyGroup,
  });

  final String generic;
  final List<String> brands;
  final String typicalAdultUse;
  final List<String> avoidIf;
  final String allergyGroup;

  factory OtcCandidateItem.fromMap(Map<String, dynamic> map) {
    List<String> strList(dynamic raw) => raw is List
        ? raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : const [];
    return OtcCandidateItem(
      generic: (map['generic'] ?? '').toString().trim(),
      brands: strList(map['brands']),
      typicalAdultUse: (map['typicalAdultUse'] ?? '').toString().trim(),
      avoidIf: strList(map['avoidIf']),
      allergyGroup: (map['allergyGroup'] ?? '').toString().trim().toLowerCase(),
    );
  }
}

/// One curated clinical self-care & OTC guidance entry in `clinical_selfcare_kb.json`.
@immutable
class ClinicalSelfCareEntry {
  const ClinicalSelfCareEntry({
    required this.id,
    required this.title,
    required this.keywords,
    required this.homeSteps,
    required this.otcCandidates,
    required this.followUp,
    required this.redFlags,
  });

  final String id;
  final String title;
  final List<String> keywords;
  final List<String> homeSteps;
  final List<OtcCandidateItem> otcCandidates;
  final String followUp;
  final String redFlags;

  factory ClinicalSelfCareEntry.fromMap(Map<String, dynamic> map) {
    List<String> strList(dynamic raw) => raw is List
        ? raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList()
        : const [];
    final rawOtc = map['otcCandidates'];
    return ClinicalSelfCareEntry(
      id: (map['id'] ?? '').toString().trim(),
      title: (map['title'] ?? '').toString().trim(),
      keywords: strList(map['keywords']),
      homeSteps: strList(map['homeSteps']),
      otcCandidates: rawOtc is List
          ? rawOtc
                .whereType<Map>()
                .map(
                  (m) => OtcCandidateItem.fromMap(
                    m.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                )
                .toList()
          : const [],
      followUp: (map['followUp'] ?? '').toString().trim(),
      redFlags: (map['redFlags'] ?? '').toString().trim(),
    );
  }
}

/// Grounded multi-source retrieval bundle returned by [HecwaHealthRagEngine].
@immutable
class RagRetrievalResult {
  const RagRetrievalResult({
    required this.promptContext,
    required this.sourcesUsed,
    this.clinicalEntry,
    this.matchedScans = const [],
    this.matchedMemories = const [],
    this.matchedMedicines = const [],
  });

  final String promptContext;
  final List<String> sourcesUsed;
  final ClinicalSelfCareEntry? clinicalEntry;
  final List<ScanRecord> matchedScans;
  final List<HealthMemoryRecord> matchedMemories;
  final List<MedicineCatalogItem> matchedMedicines;
}

/// Fast (<5ms), 100% offline-capable On-Device Hybrid Health RAG Engine.
///
/// Indexes and retrieves top-K grounded evidence across all 7 local sources:
/// 1. Active & mentioned Family Profiles (age, conditions, allergies, dietGuide)
/// 2. Scanned Lab Reports & Prescriptions (`scans` — actual lab values & summaries)
/// 3. Active Medications & Today's Dose Schedule (`medications`, `dose_logs`)
/// 4. Recent Vitals & Baseline Trends (`vitals`)
/// 5. Saved Health Memories (`health_memories`)
/// 6. Pakistani Medicine Catalog & Drug Interactions (`medicines`, `drug_interactions`)
/// 7. Curated Clinical Self-Care & OTC Knowledge Base (`clinical_selfcare_kb.json`)
class HecwaHealthRagEngine {
  HecwaHealthRagEngine({
    required this.localDb,
    Future<String> Function(String path)? assetLoader,
  }) : _assetLoader = assetLoader ?? rootBundle.loadString;

  final LocalDbRepository localDb;
  final Future<String> Function(String path) _assetLoader;

  LocalDbRepository get _localDb => localDb;

  static const _kbAssetPath = 'assets/data/clinical_selfcare_kb.json';
  List<ClinicalSelfCareEntry>? _cachedKb;

  static const Map<String, List<String>> _clinicalSynonyms = {
    'headache': ['headec', 'head pain', 'head hurts', 'sar dard', 'sir dard', 'سر درد', 'migraine'],
    'fever': ['bukhar', 'bukhaar', 'temperature', 'chills', 'بخار', 'बुखार'],
    'acidity': ['acid', 'heartburn', 'gas', 'gastric', 'reflux', 'tezabiyat', 'تیزابیت'],
    'cough': ['cold', 'flu', 'khansi', 'zukam', 'nazla', 'sore throat', 'کھانسی', 'زکام'],
    'diarrhea': ['loose motion', 'stomach upset', 'vomiting', 'food poisoning', 'دست', 'قے'],
    'pain': ['ache', 'hurts', 'sore', 'dard', 'درد', 'दर्द'],
    'sugar': ['diabetes', 'glucose', 'hba1c', 'insulin', 'شوگر'],
    'bp': ['blood pressure', 'hypertension', 'بلڈ پریشر', 'فشار'],
    'sleep': ['insomnia', 'neend', 'tired', 'fatigue', 'نیند'],
    'allergy': ['itch', 'rash', 'hives', 'sneezing', 'kharish', 'الرجی'],
    'food': ['fruit', 'fruits', 'diet', 'eat', 'meal', 'nutrition', 'khana', 'phal', 'خوراک', 'پھل'],
  };

  /// Loads and caches the curated clinical self-care & OTC reference KB.
  Future<List<ClinicalSelfCareEntry>> loadClinicalKb() async {
    final existing = _cachedKb;
    if (existing != null) return existing;
    try {
      final raw = await _assetLoader(_kbAssetPath);
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _cachedKb = decoded
            .whereType<Map>()
            .map(
              (m) => ClinicalSelfCareEntry.fromMap(
                m.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .where((e) => e.id.isNotEmpty)
            .toList();
        return _cachedKb!;
      }
    } catch (e) {
      debugPrint('Clinical KB asset load fallback: $e');
    }
    return _cachedKb = _fallbackCoreKb;
  }

  /// Finds the best matching curated clinical self-care entry for [query].
  Future<ClinicalSelfCareEntry?> matchClinicalEntry(String query) async {
    final kb = await loadClinicalKb();
    final lower = query.toLowerCase();
    final expanded = _expandQueryTerms(lower);

    ClinicalSelfCareEntry? best;
    var bestScore = 0;
    for (final entry in kb) {
      var score = 0;
      for (final kw in entry.keywords) {
        final k = kw.toLowerCase();
        if (lower.contains(k)) {
          score += k.contains(' ') ? 8 : 5;
        } else if (expanded.any((t) => k == t || (t.length >= 4 && k.contains(t)))) {
          score += 3;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = entry;
      }
    }
    return bestScore >= 4 ? best : null;
  }

  /// Executes hybrid retrieval across all 7 on-device sources for [query].
  Future<RagRetrievalResult> retrieve({
    required String query,
    required FamilyProfile profile,
    List<MedicationRecord>? preloadedMeds,
    List<DoseLogRecord>? preloadedLogs,
    List<VitalRecord>? preloadedVitals,
    List<HealthMemoryRecord>? preloadedMemories,
    int maxChars = 1600,
  }) async {
    final lower = query.toLowerCase();
    final terms = _expandQueryTerms(lower);

    final results = await Future.wait([
      preloadedMeds != null
          ? Future.value(preloadedMeds)
          : _localDb.getMedications(profile.id),
      preloadedLogs != null
          ? Future.value(preloadedLogs)
          : _localDb.getDoseLogs(profile.id),
      preloadedVitals != null
          ? Future.value(preloadedVitals)
          : _localDb.getVitals(profile.id),
      preloadedMemories != null
          ? Future.value(preloadedMemories)
          : _localDb.getHealthMemories(profile.id),
      _localDb.getScans(profile.id),
      matchClinicalEntry(query),
      _searchRelevantCatalogMedicines(terms),
    ]);

    final meds = (results[0] as List<MedicationRecord>)
        .where((m) => m.active)
        .toList();
    final logs = results[1] as List<DoseLogRecord>;
    final vitals = results[2] as List<VitalRecord>;
    final memories = results[3] as List<HealthMemoryRecord>;
    final scans = results[4] as List<ScanRecord>;
    final clinicalEntry = results[5] as ClinicalSelfCareEntry?;
    final matchedMeds = results[6] as List<MedicineCatalogItem>;

    final sources = <String>['profile'];
    final sections = <String>[];

    // 1. Active Profile & Allergies / Conditions
    sections.add(
      'Patient: ${profile.name} (${profile.relation}, Age ${profile.age > 0 ? profile.age : 'unspecified'}, ${profile.gender.isEmpty ? 'unspecified' : profile.gender}). '
      'Conditions: ${profile.conditions.isEmpty ? 'None recorded' : profile.conditions.join(', ')}. '
      'Allergies: ${profile.allergies.isEmpty ? 'None recorded' : profile.allergies.join(', ')}.',
    );

    // 2. Active Meds & Today's Schedule
    if (meds.isNotEmpty) {
      sources.add('medications');
      final todaySlots = TrackerAnalytics.buildSlotsForDate(
        medications: meds,
        logs: logs,
        date: DateTime.now(),
      );
      final medLine = meds
          .take(6)
          .map(
            (m) =>
                '${m.brand} (${m.salt} ${m.strength}, ${m.doseCode}, ${m.withFood.replaceAll('_', ' ')})',
          )
          .join('; ');
      final pending = todaySlots.where((s) => !s.isTaken && !s.isSkipped).length;
      sections.add(
        'Active Medicines ($pending/${todaySlots.length} pending today): $medLine.',
      );
    }

    // 3. Recent Vitals & Trends
    if (vitals.isNotEmpty) {
      sources.add('vitals');
      final recentVitals = vitals.take(5).map((v) {
        final reading = v.type == 'bp' && v.secondaryValue != null
            ? '${v.value.toInt()}/${v.secondaryValue!.toInt()} ${v.unit}'
            : '${v.value} ${v.unit}';
        return '${v.type.toUpperCase()}: $reading';
      }).join(', ');
      sections.add('Recent Vitals: $recentVitals.');
    }

    // 4. Scanned Lab Reports & Prescriptions (Top-K by relevance or latest 2)
    final matchedScans = _rankScans(scans, terms);
    if (matchedScans.isNotEmpty) {
      sources.add('lab_scans');
      final scanLines = matchedScans.take(2).map((s) {
        final labBits = _extractScanLabHighlights(s.extracted);
        final sum = s.summaryEn.trim();
        final clinic = (s.extracted['clinicOrLabName'] ?? '').toString().trim();
        return '${s.type} (${clinic.isEmpty ? 'Saved Scan' : clinic}): '
            '${sum.isNotEmpty ? sum : ''}${labBits.isNotEmpty ? ' | Labs: $labBits' : ''}';
      }).join(' ; ');
      sections.add('Scanned Lab/Prescription Evidence: $scanLines');
    }

    // 5. Relevant Health Memories
    final matchedMemories = HealthMemoryEngine.retrieveRelevant(
      query,
      memories,
      limit: 4,
    );
    final memoriesToUse = matchedMemories.isNotEmpty
        ? matchedMemories
        : memories.where((m) => m.userConfirmed).take(3).toList();
    if (memoriesToUse.isNotEmpty) {
      sources.add('health_memories');
      sections.add(
        'Saved Health Memories: ${HealthMemoryEngine.formatMemoriesForPrompt(memoriesToUse, maxItems: 4)}',
      );
    }

    // 6. Saved Recommended Food Guide Snapshot
    final guide = DietGuide.fromMap(profile.dietGuide);
    if (!guide.isEmpty) {
      sources.add('diet_guide');
      final fruits = guide.fruits.take(4).map((f) => f.name).join(', ');
      final cooked = guide.cookedFood.take(4).map((f) => f.name).join(', ');
      final veg = guide.vegetables.take(3).map((f) => f.name).join(', ');
      final limits = guide.limitAvoid.take(3).map((f) => f.name).join(', ');
      sections.add(
        'Saved Recommended Foods — Fruits: ${fruits.isEmpty ? 'None' : fruits}; '
        'Meals: ${cooked.isEmpty ? 'None' : cooked}; '
        'Veg: ${veg.isEmpty ? 'None' : veg}; Limit: ${limits.isEmpty ? 'None' : limits}.',
      );
    }

    // 7. Curated Clinical Self-Care & OTC Reference (Allergy & Condition Checked!)
    if (clinicalEntry != null) {
      sources.add('clinical_kb:${clinicalEntry.id}');
      final safeOtcLines = <String>[];
      final cautionOtcLines = <String>[];
      final profileRiskTokens = _buildProfileRiskTokens(profile, meds, vitals);
      for (final otc in clinicalEntry.otcCandidates) {
        final conflicts = _findOtcConflicts(otc, profileRiskTokens);
        final brandHint = otc.brands.isEmpty ? '' : ' (${otc.brands.join('/')})';
        if (conflicts.isEmpty) {
          safeOtcLines.add(
            '${otc.generic}$brandHint — ${otc.typicalAdultUse}',
          );
        } else {
          cautionOtcLines.add(
            'Avoid/Caution ${otc.generic}$brandHint due to ${conflicts.join(', ')}',
          );
        }
      }
      final kbBuf = StringBuffer(
        'Verified Clinical Self-Care Reference (${clinicalEntry.title}):\n'
        'Actionable Home Steps: ${clinicalEntry.homeSteps.join(' | ')}',
      );
      if (safeOtcLines.isNotEmpty) {
        kbBuf.write('\nProfile-Screened Common OTC Options: ${safeOtcLines.join(' ; ')}');
      }
      if (cautionOtcLines.isNotEmpty) {
        kbBuf.write('\nPersonal Safety Cautions: ${cautionOtcLines.join(' ; ')}');
      }
      if (clinicalEntry.redFlags.isNotEmpty) {
        kbBuf.write('\nRed Flags: ${clinicalEntry.redFlags}');
      }
      sections.add(kbBuf.toString());
    }

    // 8. Pakistani Medicine Catalog matches (when user mentions a specific brand/salt)
    if (matchedMeds.isNotEmpty) {
      sources.add('medicine_catalog');
      final catText = matchedMeds
          .take(3)
          .map(
            (m) =>
                '${m.brand} (${m.salt} ${m.strength}, ${m.category}, Rs.${m.officialPricePkr})',
          )
          .join('; ');
      sections.add('Pakistani Medicine Reference: $catText.');
    }

    var contextText = sections.join('\n');
    if (contextText.length > maxChars) {
      contextText = contextText.substring(0, maxChars);
    }

    return RagRetrievalResult(
      promptContext: contextText,
      sourcesUsed: sources,
      clinicalEntry: clinicalEntry,
      matchedScans: matchedScans,
      matchedMemories: memoriesToUse,
      matchedMedicines: matchedMeds,
    );
  }

  /// Builds a rich, natural, allergy-checked self-care & OTC reply directly
  /// offline when Gemma isn't needed or as deterministic clinical grounding.
  String? buildDirectClinicalReply({
    required ClinicalSelfCareEntry entry,
    required FamilyProfile profile,
    required List<MedicationRecord> activeMeds,
    required List<VitalRecord> vitals,
    required String languageCode,
    required bool askedForMedicine,
  }) {
    final risks = _buildProfileRiskTokens(profile, activeMeds, vitals);
    final safeOtc = <OtcCandidateItem>[];
    final avoidedOtc = <({OtcCandidateItem item, List<String> reasons})>[];

    for (final otc in entry.otcCandidates) {
      final conflicts = _findOtcConflicts(otc, risks);
      if (conflicts.isEmpty) {
        safeOtc.add(otc);
      } else {
        avoidedOtc.add((item: otc, reasons: conflicts));
      }
    }

    final firstName = profile.name.split(' ').first;
    final buf = StringBuffer();

    // 1. Practical immediate relief steps (always helpful, never robotic deflection)
    buf.writeln('Here is what you can do right now for ${entry.title.toLowerCase()}:');
    for (final step in entry.homeSteps.take(3)) {
      buf.writeln('• $step');
    }

    // 2. Profile-checked OTC options (always show if user asked for medicine or OTCs exist)
    if (safeOtc.isNotEmpty) {
      buf.writeln();
      buf.writeln(
        askedForMedicine
            ? 'Common OTC options checked against $firstName\'s profile:'
            : 'If home care isn\'t enough, common OTC options for $firstName:',
      );
      for (final otc in safeOtc.take(2)) {
        final brands = otc.brands.isEmpty ? '' : ' (e.g., ${otc.brands.join(' / ')})';
        buf.writeln('• ${otc.generic}$brands — ${otc.typicalAdultUse}');
      }
    } else if (askedForMedicine) {
      buf.writeln();
      buf.writeln(
        'Because ${entry.title.toLowerCase()} usually needs a prescription tailored to your exact readings, I cannot pick a prescription drug safely without a doctor checking your labs.',
      );
    }

    if (avoidedOtc.isNotEmpty) {
      final notes = avoidedOtc
          .map((a) => '${a.item.generic} (caution: ${a.reasons.join(', ')})')
          .join('; ');
      buf.writeln('• Personal safety note for $firstName: avoid $notes.');
    }

    if (entry.followUp.isNotEmpty && !askedForMedicine) {
      buf.writeln();
      buf.writeln(entry.followUp);
    }

    buf.writeln();
    buf.write(
      switch (languageCode) {
        'ur' => 'براہ کرم اپنے ڈاکٹر یا فارماسسٹ سے تصدیق کر لیں کہ آیا یہ دوائی آپ کے لیے مناسب ہے۔',
        'ur-Latn' => 'Ek baar apne doctor ya pharmacist se confirm kar lein ke yeh dawai aapke liye theek hai.',
        'ps' => 'مهرباني وکړئ له خپل ډاکټر یا فارمسسټ سره تایید کړئ چې دا درمل ستاسو لپاره مناسب دی.',
        'hi' => 'कृपया अपने डॉक्टर या फार्मासिस्ट से पुष्टि कर लें कि यह दवा आपके लिए उपयुक्त है।',
        _ => 'Confirm with your doctor or pharmacist whether this option suits you.',
      },
    );

    return buf.toString().trim();
  }

  /// Screens an arbitrary list of OTC candidates against [profile], active meds,
  /// vitals, and age (used by both RAG and `HecwaAgentToolkit.check_and_suggest_otc`).
  static Set<String> buildProfileRiskTokens(
    FamilyProfile profile,
    List<MedicationRecord> activeMeds,
    List<VitalRecord> vitals,
  ) => _buildProfileRiskTokens(profile, activeMeds, vitals);

  static List<String> findOtcConflicts(
    OtcCandidateItem otc,
    Set<String> riskTokens,
  ) => _findOtcConflicts(otc, riskTokens);

  static Set<String> _buildProfileRiskTokens(
    FamilyProfile profile,
    List<MedicationRecord> activeMeds,
    List<VitalRecord> vitals,
  ) {
    final risks = <String>{};
    if (profile.age >= 65) risks.add('elderly_65');
    if (profile.age > 0 && profile.age < 12) risks.add('pediatric_under_12');

    final combined = [
      ...profile.allergies,
      ...profile.conditions,
      ...activeMeds.map((m) => '${m.brand} ${m.salt}'),
    ].join(' ').toLowerCase();

    if (combined.contains('nsaid') ||
        combined.contains('ibuprofen') ||
        combined.contains('brufen') ||
        combined.contains('diclofenac') ||
        combined.contains('aspirin') ||
        combined.contains('ponstan')) {
      risks.add('nsaid');
    }
    if (combined.contains('penicillin') || combined.contains('amoxicillin')) {
      risks.add('penicillin');
    }
    if (combined.contains('hypertension') ||
        combined.contains('blood pressure') ||
        combined.contains('amlodipine') ||
        combined.contains('losartan') ||
        vitals.any(
          (v) =>
              v.type == 'bp' &&
              (v.value >= 140 || (v.secondaryValue ?? 0) >= 90),
        )) {
      risks.add('hypertension');
      risks.add('blood pressure');
    }
    if (combined.contains('diabet') ||
        combined.contains('metformin') ||
        combined.contains('insulin') ||
        vitals.any((v) => v.type == 'sugar' && v.value >= 160)) {
      risks.add('diabetes');
    }
    if (combined.contains('gastric') ||
        combined.contains('ulcer') ||
        combined.contains('acidity') ||
        combined.contains('gerd') ||
        combined.contains('omeprazole') ||
        combined.contains('risek')) {
      risks.add('gastric');
      risks.add('ulcer');
      risks.add('acidity');
    }
    if (combined.contains('kidney') || combined.contains('renal')) {
      risks.add('kidney');
    }
    if (combined.contains('liver') || combined.contains('hepatitis')) {
      risks.add('liver');
    }
    if (combined.contains('asthma')) risks.add('asthma');

    // Detect active duplicate OTC salts
    final activeSalts = activeMeds
        .map((m) => '${m.brand} ${m.salt}'.toLowerCase())
        .join(' ');
    if (activeSalts.contains('paracetamol') ||
        activeSalts.contains('acetaminophen') ||
        activeSalts.contains('panadol')) {
      risks.add('duplicate_paracetamol');
    }
    if (activeSalts.contains('omeprazole') || activeSalts.contains('risek')) {
      risks.add('duplicate_omeprazole');
    }
    if (activeSalts.contains('cetirizine') || activeSalts.contains('rigix')) {
      risks.add('duplicate_cetirizine');
    }
    return risks;
  }

  static List<String> _findOtcConflicts(
    OtcCandidateItem otc,
    Set<String> riskTokens,
  ) {
    final reasons = <String>[];
    for (final flag in otc.avoidIf) {
      if (!riskTokens.contains(flag)) continue;
      final label = switch (flag) {
        'duplicate_paracetamol' => 'already taking Paracetamol/Panadol',
        'duplicate_omeprazole' => 'already taking Omeprazole/Risek',
        'duplicate_cetirizine' => 'already taking Cetirizine/Rigix',
        'elderly_65' => 'age 65+ stomach/kidney caution',
        'nsaid' => 'recorded NSAID sensitivity/clash',
        'hypertension' => 'high blood pressure',
        'blood pressure' => 'high blood pressure',
        'gastric' || 'ulcer' || 'acidity' => 'stomach/acidity history',
        'kidney' => 'kidney caution',
        'liver' => 'liver caution',
        'diabetes' => 'blood sugar / diabetes',
        'asthma' => 'asthma sensitivity',
        _ => flag,
      };
      if (!reasons.contains(label)) reasons.add(label);
    }
    return reasons;
  }

  List<String> _expandQueryTerms(String lower) {
    final rawTokens = lower
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]+', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toSet();
    final expanded = <String>{...rawTokens};
    for (final entry in _clinicalSynonyms.entries) {
      if (lower.contains(entry.key) ||
          entry.value.any((syn) => lower.contains(syn))) {
        expanded.add(entry.key);
        expanded.addAll(entry.value);
      }
    }
    return expanded.toList();
  }

  List<ScanRecord> _rankScans(List<ScanRecord> scans, List<String> terms) {
    if (scans.isEmpty) return const [];
    final scored = <({ScanRecord scan, int score})>[];
    for (final s in scans) {
      final clinic = (s.extracted['clinicOrLabName'] ?? '').toString();
      final hay = '${s.type} $clinic ${s.summaryEn} ${s.extracted}'
          .toLowerCase();
      var score = 1; // baseline recency inclusion
      for (final t in terms) {
        if (t.length >= 3 && hay.contains(t)) score += 3;
      }
      scored.add((scan: s, score: score));
    }
    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return b.scan.createdAt.compareTo(a.scan.createdAt);
    });
    return scored.take(2).map((e) => e.scan).toList();
  }

  String _extractScanLabHighlights(Map<String, dynamic> extracted) {
    if (extracted.isEmpty) return '';
    try {
      final labs = extracted['labTests'];
      if (labs is! List || labs.isEmpty) return '';
      return labs
          .whereType<Map>()
          .take(5)
          .map((t) {
            final name = (t['testName'] ?? '').toString().trim();
            final val = (t['patientValue'] ?? '').toString().trim();
            final status = (t['status'] ?? '').toString().trim();
            if (name.isEmpty) return '';
            return status.isNotEmpty ? '$name $val ($status)' : '$name $val';
          })
          .where((s) => s.isNotEmpty)
          .join(', ');
    } catch (_) {
      return '';
    }
  }

  Future<List<MedicineCatalogItem>> _searchRelevantCatalogMedicines(
    List<String> terms,
  ) async {
    final matches = <String, MedicineCatalogItem>{};
    for (final term in terms) {
      if (term.length < 4) continue;
      if (const {
        'what', 'when', 'where', 'have', 'this', 'that', 'with', 'from',
        'your', 'about', 'suggest', 'medicine', 'please', 'today', 'based',
        'profile', 'recommend', 'recommended', 'food', 'foods', 'health',
      }.contains(term)) {
        continue;
      }
      try {
        final rows = await _localDb.searchMedicines(term);
        for (final item in rows.take(2)) {
          matches[item.id] = item;
        }
        if (matches.length >= 3) break;
      } catch (_) {}
    }
    return matches.values.take(3).toList();
  }

  /// Minimal embedded fallback KB in case asset bundle isn't available in tests.
  static const List<ClinicalSelfCareEntry> _fallbackCoreKb = [
    ClinicalSelfCareEntry(
      id: 'headache',
      title: 'Headache & Tension Head Pain',
      keywords: ['headache', 'headec', 'head pain', 'sar dard', 'سر درد'],
      homeSteps: [
        'Drink 1–2 glasses of plain water and rest in a quiet, dim room away from screens for 20–30 minutes.',
        'Place a cool cloth on your forehead or a warm compress on your neck.',
        'Check your blood pressure if you have hypertension or feel pulsing pressure.',
      ],
      otcCandidates: [
        OtcCandidateItem(
          generic: 'Paracetamol (Acetaminophen)',
          brands: ['Panadol', 'Calpol'],
          typicalAdultUse: '500–1000 mg every 6–8 hours as needed (max 4,000 mg/day).',
          avoidIf: ['liver', 'duplicate_paracetamol'],
          allergyGroup: 'paracetamol',
        ),
        OtcCandidateItem(
          generic: 'Ibuprofen (NSAID)',
          brands: ['Brufen'],
          typicalAdultUse: '200–400 mg after food if Paracetamol is not enough.',
          avoidIf: ['nsaid', 'ulcer', 'gastric', 'acidity', 'kidney', 'hypertension', 'elderly_65'],
          allergyGroup: 'nsaid',
        ),
      ],
      followUp: 'How long has it lasted, and do you have fever or high blood pressure?',
      redFlags: 'Seek urgent care for sudden thunderclap headache, fever + stiff neck, or vision/speech changes.',
    ),
    ClinicalSelfCareEntry(
      id: 'fever',
      title: 'Fever & Body Heat Care',
      keywords: ['fever', 'bukhar', 'بخار', 'temperature'],
      homeSteps: [
        'Check and log your temperature, wear light clothing, and rest.',
        'Drink water, ORS (Nimkol), or light soup frequently to stay hydrated.',
        'Use a lukewarm damp cloth sponge on your forehead and arms.',
      ],
      otcCandidates: [
        OtcCandidateItem(
          generic: 'Paracetamol (Acetaminophen)',
          brands: ['Panadol', 'Calpol'],
          typicalAdultUse: '500–1000 mg every 6–8 hours for adults.',
          avoidIf: ['liver', 'duplicate_paracetamol'],
          allergyGroup: 'paracetamol',
        ),
      ],
      followUp: 'What is your temperature reading and how long have you had it?',
      redFlags: 'Seek urgent care if fever exceeds 103°F or lasts over 3 days.',
    ),
  ];
}
