import '../database/local_db_repository.dart';
import '../models/hecwa_models.dart';
import 'scan_analysis_models.dart';

/// Pure Dart deterministic clinical safety & Pakistani dosage shorthand engine.
/// Runs identically offline on Android SQLite and mirrors the Cloud Functions engine.
class ClinicalSafetyEngine {
  ClinicalSafetyEngine(this._localDb);

  final LocalDbRepository _localDb;

  static const String confirmDoctorSuffix =
      'Please confirm with your doctor or pharmacist.';

  static const Map<String, List<String>> _allergySynonyms = {
    'penicillin': [
      'penicillin',
      'amoxicillin',
      'ampicillin',
      'augmentin',
      'calamox',
      'amclav',
      'amoxil',
      'wymox',
      'beta-lactam',
      'clavulanic',
    ],
    'nsaid': [
      'nsaid',
      'ibuprofen',
      'diclofenac',
      'naproxen',
      'mefenamic',
      'brufen',
      'voltaren',
      'voren',
      'ponstan',
      'synflex',
    ],
    'aspirin': ['aspirin', 'salicylate', 'loprin', 'ascard', 'disprin'],
    'sulfa': ['sulfa', 'sulfonamide', 'sulfonylurea', 'glimepiride', 'gliclazide'],
    'cephalosporin': ['cephalosporin', 'cefixime', 'cefspan', 'caricef'],
  };

  static String _norm(String? value) =>
      (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static List<String> extractAtomicSalts(String rawSalt) {
    return rawSalt
        .split(RegExp(r'[+/&,]'))
        .map(_norm)
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String _cap(String value) {
    if (value.isEmpty) return value;
    return value[0].toUpperCase() + value.substring(1);
  }

  /// Offline-capable deterministic duplicate-salt, allergy, interaction & age audit.
  Future<SafetyAuditSummary> auditPrescription({
    required List<({String brand, String salt, String strength})> newMeds,
    required FamilyProfile profile,
    required List<MedicationRecord> activeMedications,
  }) async {
    final allCatalog = await _localDb.searchMedicines('');
    final interactions = await _localDb.getAllInteractions();

    MedicineCatalogItem? resolve(String brand, String salt, String strength) {
      final nb = _norm(brand);
      final ns = _norm(salt);
      final nst = _norm(strength);

      if (nb.isNotEmpty) {
        for (final item in allCatalog) {
          if (_norm(item.brand) == nb &&
              (nst.isEmpty || _norm(item.strength) == nst)) {
            return item;
          }
        }
        for (final item in allCatalog) {
          final ib = _norm(item.brand);
          if (ib == nb || ib.startsWith(nb) || nb.startsWith(ib)) {
            return item;
          }
        }
      }
      if (ns.isNotEmpty) {
        for (final item in allCatalog) {
          if (_norm(item.salt) == ns) return item;
        }
      }
      return null;
    }

    final enrichedNew = newMeds.map((m) {
      final cat = resolve(m.brand, m.salt, m.strength);
      final salt = m.salt.trim().isNotEmpty ? m.salt.trim() : (cat?.salt ?? '');
      return (
        brand: m.brand.trim().isNotEmpty ? m.brand.trim() : (cat?.brand ?? 'Medicine'),
        salt: salt,
        atomicSalts: extractAtomicSalts(salt),
        allergyGroup: _norm(cat?.allergyGroup),
        strength: m.strength.trim().isNotEmpty ? m.strength.trim() : (cat?.strength ?? ''),
      );
    }).toList();

    final enrichedActive = activeMedications
        .where((m) => m.active)
        .map((m) {
          final cat = resolve(m.brand, m.salt, m.strength);
          final salt = m.salt.trim().isNotEmpty ? m.salt.trim() : (cat?.salt ?? '');
          return (
            brand: m.brand,
            salt: salt,
            atomicSalts: extractAtomicSalts(salt),
            allergyGroup: _norm(cat?.allergyGroup),
            strength: m.strength,
          );
        })
        .toList();

    final issues = <SafetyFlagItem>[];
    final seen = <String>{};

    void addIssue(String key, SafetyFlagItem issue) {
      if (seen.contains(key)) return;
      seen.add(key);
      final detail = issue.detail.endsWith(confirmDoctorSuffix)
          ? issue.detail
          : '${issue.detail.trim()} $confirmDoctorSuffix';
      issues.add(
        SafetyFlagItem(
          category: issue.category,
          severity: issue.severity,
          title: issue.title,
          detail: detail,
          involvedMedicines: issue.involvedMedicines,
        ),
      );
    }

    // 1. Duplicate Active Salt: new meds vs active medications
    for (final nm in enrichedNew) {
      for (final am in enrichedActive) {
        final overlap = nm.atomicSalts
            .where((s) => am.atomicSalts.contains(s))
            .toList();
        if (overlap.isNotEmpty) {
          final salt = overlap.first;
          addIssue(
            'dup_active:$salt:${_norm(nm.brand)}:${_norm(am.brand)}',
            SafetyFlagItem(
              category: 'duplicate_salt',
              severity: 'danger',
              title: 'Duplicate Active Salt: ${_cap(salt)}',
              detail:
                  '${nm.brand} contains ${_cap(salt)}, which matches active ${am.brand} (${am.strength}) on ${profile.name}\'s profile. Taking both can cause a double dose.',
              involvedMedicines: [nm.brand, am.brand],
            ),
          );
        }
      }
    }

    // 1b. Duplicate Active Salt within same prescription
    for (var i = 0; i < enrichedNew.length; i++) {
      for (var j = i + 1; j < enrichedNew.length; j++) {
        final a = enrichedNew[i];
        final b = enrichedNew[j];
        final overlap = a.atomicSalts
            .where((s) => b.atomicSalts.contains(s))
            .toList();
        if (overlap.isNotEmpty) {
          final salt = overlap.first;
          addIssue(
            'dup_new:$salt:${_norm(a.brand)}:${_norm(b.brand)}',
            SafetyFlagItem(
              category: 'duplicate_salt',
              severity: 'danger',
              title: 'Duplicate Salt on Same Prescription: ${_cap(salt)}',
              detail: 'Both ${a.brand} and ${b.brand} contain ${_cap(salt)}.',
              involvedMedicines: [a.brand, b.brand],
            ),
          );
        }
      }
    }

    // 2. Allergy Clash Check
    final allergies = profile.allergies.map(_norm).where((a) => a.isNotEmpty);
    for (final nm in enrichedNew) {
      final haystack = [
        _norm(nm.brand),
        _norm(nm.salt),
        nm.allergyGroup,
        ...nm.atomicSalts,
      ].join(' ');
      for (final allergy in allergies) {
        final synonyms = _allergySynonyms[allergy] ?? [allergy];
        final matched =
            nm.allergyGroup == allergy ||
            synonyms.any((token) => haystack.contains(token));
        if (matched) {
          addIssue(
            'allergy:$allergy:${_norm(nm.brand)}',
            SafetyFlagItem(
              category: 'allergy_clash',
              severity: 'danger',
              title: 'Allergy Alert: ${_cap(allergy)} Clash with ${nm.brand}',
              detail:
                  '${profile.name} has a recorded ${_cap(allergy)} allergy. ${nm.brand} (${nm.salt}) belongs to a conflicting medicine group.',
              involvedMedicines: [nm.brand],
            ),
          );
        }
      }
    }

    // 3. Curated Drug-Salt Interaction Lookup
    void checkPair(
      ({
        String brand,
        String salt,
        List<String> atomicSalts,
        String allergyGroup,
        String strength,
      })
      a,
      ({
        String brand,
        String salt,
        List<String> atomicSalts,
        String allergyGroup,
        String strength,
      })
      b,
    ) {
      for (final pair in interactions) {
        final sa = _norm(pair.saltA);
        final sb = _norm(pair.saltB);
        final aHasA = _norm(a.salt) == sa || a.atomicSalts.contains(sa);
        final bHasB = _norm(b.salt) == sb || b.atomicSalts.contains(sb);
        final aHasB = _norm(a.salt) == sb || a.atomicSalts.contains(sb);
        final bHasA = _norm(b.salt) == sa || b.atomicSalts.contains(sa);

        if ((aHasA && bHasB) || (aHasB && bHasA)) {
          final pairKey = [_norm(a.brand), _norm(b.brand)]..sort();
          addIssue(
            'interaction:${pair.id}:${pairKey.join("|")}',
            SafetyFlagItem(
              category: 'drug_interaction',
              severity: pair.severity == 'high' ? 'danger' : 'caution',
              title: 'Drug Interaction: ${a.brand} + ${b.brand}',
              detail: pair.note,
              involvedMedicines: [a.brand, b.brand],
            ),
          );
        }
      }
    }

    for (final nm in enrichedNew) {
      for (final am in enrichedActive) {
        checkPair(nm, am);
      }
    }
    for (var i = 0; i < enrichedNew.length; i++) {
      for (var j = i + 1; j < enrichedNew.length; j++) {
        checkPair(enrichedNew[i], enrichedNew[j]);
      }
    }

    // 4. Age-Specific Clinical Cautions
    if (profile.age >= 65) {
      for (final nm in enrichedNew) {
        if (nm.allergyGroup == 'nsaid') {
          addIssue(
            'elderly_nsaid:${_norm(nm.brand)}',
            SafetyFlagItem(
              category: 'age_dose_caution',
              severity: 'caution',
              title: 'Elderly Caution (Age ${profile.age}): ${nm.brand}',
              detail:
                  'Anti-inflammatory pain relievers like ${nm.brand} require stomach and kidney monitoring in adults aged 65+.',
              involvedMedicines: [nm.brand],
            ),
          );
        }
      }
    } else if (profile.age > 0 && profile.age < 12) {
      for (final nm in enrichedNew) {
        if (nm.allergyGroup == 'fluoroquinolone' ||
            nm.allergyGroup == 'aspirin') {
          addIssue(
            'pediatric:${_norm(nm.brand)}',
            SafetyFlagItem(
              category: 'age_dose_caution',
              severity: 'danger',
              title: 'Pediatric Caution (Age ${profile.age}): ${nm.brand}',
              detail:
                  '${nm.brand} (${nm.salt}) is generally restricted in children under 12.',
              involvedMedicines: [nm.brand],
            ),
          );
        }
      }
    }

    final hasDanger = issues.any((i) => i.severity == 'danger');
    final hasCaution = issues.any((i) => i.severity == 'caution');
    final overall = hasDanger ? 'danger' : (hasCaution ? 'caution' : 'safe');

    final summary = overall == 'safe'
        ? 'No duplicate salts, allergy clashes, or major interactions found.'
        : '${issues.length} safety ${issues.length == 1 ? 'flag' : 'flags'} detected against ${profile.name}\'s history. $confirmDoctorSuffix';

    return SafetyAuditSummary(
      overallLevel: overall,
      summary: summary,
      issues: issues,
    );
  }

  /// Decodes Pakistani shorthand codes (OD/BD/TDS/QID/HS/1+0+1/1+1+1/0+0+1)
  /// into concrete Subah / Dopahar / Raat times.
  static ({List<String> times, List<String> periodLabels}) parseDoseCode(
    String rawCode,
  ) {
    final code = rawCode.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    final numeric = RegExp(
      r'^(\d+(?:\.\d+)?)\+(\d+(?:\.\d+)?)\+(\d+(?:\.\d+)?)$',
    ).firstMatch(code);

    if (numeric != null) {
      final m = double.tryParse(numeric.group(1)!) ?? 0;
      final a = double.tryParse(numeric.group(2)!) ?? 0;
      final n = double.tryParse(numeric.group(3)!) ?? 0;
      final times = <String>[];
      final labels = <String>[];
      if (m > 0) {
        times.add('08:00');
        labels.add('Subah');
      }
      if (a > 0) {
        times.add('14:00');
        labels.add('Dopahar');
      }
      if (n > 0) {
        times.add('20:00');
        labels.add('Raat');
      }
      if (times.isNotEmpty) return (times: times, periodLabels: labels);
    }

    if (code.contains('TDS') || code.contains('TID') || code.contains('3X')) {
      return (
        times: const ['08:00', '14:00', '21:00'],
        periodLabels: const ['Subah', 'Dopahar', 'Raat'],
      );
    }
    if (code.contains('QID') || code.contains('4X')) {
      return (
        times: const ['08:00', '13:00', '18:00', '22:00'],
        periodLabels: const ['Subah', 'Dopahar', 'Shaam', 'Raat'],
      );
    }
    if (code.contains('BD') || code.contains('BID') || code.contains('2X')) {
      return (
        times: const ['08:00', '20:00'],
        periodLabels: const ['Subah', 'Raat'],
      );
    }
    if (code.contains('HS') || code.contains('NIGHT') || code.contains('RAAT')) {
      return (times: const ['21:30'], periodLabels: const ['Raat']);
    }
    if (code.contains('SOS') || code.contains('PRN')) {
      return (times: const ['09:00'], periodLabels: const ['As Needed (SOS)']);
    }
    return (times: const ['08:00'], periodLabels: const ['Subah']);
  }
}
