import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/local_db_repository.dart';
import '../models/diet_guide_models.dart';
import '../models/hecwa_models.dart';
import '../services/hecwa_sync_service.dart';
import '../services/tracker_and_vital_analytics.dart';
import '../state/app_providers.dart';
import '../utils/hecwa_id.dart';
import 'assistant_models.dart';
import 'clinical_safety_engine.dart';
import 'health_memory_engine.dart';
import 'hecwa_health_rag.dart';
import 'offline_diet_engine.dart';
import 'scan_analysis_models.dart';

/// Structured outcome of executing any Hecwa Agent tool (online or offline).
@immutable
class AgentToolExecutionResult {
  const AgentToolExecutionResult({
    required this.toolName,
    required this.ok,
    required this.responseMap,
    required this.humanSummary,
    this.actionBadge,
    this.vitalLogged,
    this.mutatedProfiles = false,
    this.mutatedMedications = false,
    this.mutatedDoses = false,
    this.mutatedVitals = false,
    this.mutatedMemories = false,
  });

  final String toolName;
  final bool ok;
  final Map<String, Object?> responseMap;
  final String humanSummary;
  final String? actionBadge;
  final VitalLoggedSummary? vitalLogged;
  final bool mutatedProfiles;
  final bool mutatedMedications;
  final bool mutatedDoses;
  final bool mutatedVitals;
  final bool mutatedMemories;

  bool get mutatedAnything =>
      mutatedProfiles ||
      mutatedMedications ||
      mutatedDoses ||
      mutatedVitals ||
      mutatedMemories;
}

/// Unified, MCP-compatible 10-tool Agent Toolkit shared across ALL 4 Hecwa AI
/// surfaces: Online Chat, Online Live Voice/Camera, Offline Chat, and Offline
/// Live Voice.
///
/// Every tool executes real, validated mutations or clinical safety/RAG lookups
/// against local SQLite + Firestore sync (`HecwaSyncService`) with zero mock state.
class HecwaAgentToolkit {
  HecwaAgentToolkit({
    required LocalDbRepository localDb,
    required this.syncService,
    HecwaHealthRagEngine? ragEngine,
  }) : _localDb = localDb,
       _ragEngine = ragEngine ?? HecwaHealthRagEngine(localDb: localDb),
       _safetyEngine = ClinicalSafetyEngine(localDb);

  final LocalDbRepository _localDb;
  final HecwaSyncService syncService;
  final HecwaHealthRagEngine _ragEngine;
  final ClinicalSafetyEngine _safetyEngine;

  HecwaSyncService get _syncService => syncService;

  HecwaHealthRagEngine get ragEngine => _ragEngine;

  /// OpenAPI / MCP-compatible Function Calling declarations for Gemini Chat &
  /// Gemini Live Voice/Camera (`firebase_ai ^5.2.0`).
  static List<Tool> get geminiTools => [
    Tool.functionDeclarations([
      FunctionDeclaration(
        'suggest_foods_for_profile',
        'Generate personalized recommended fruits, cooked meals, vegetables, and foods to limit based on the user\'s health profile, active medicines, vitals, and lab scans, and optionally save them to the Home Recommended Food cards.',
        parameters: {
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
          'saveToHome': Schema.boolean(
            description: 'Set true to save the generated recommendations to the user\'s Home Recommended Food section.',
          ),
          'goalOrFocus': Schema.string(
            description: 'Optional nutrition focus such as blood sugar, blood pressure, cholesterol, weight, immunity, or headache.',
          ),
        },
        optionalParameters: const ['memberName', 'saveToHome', 'goalOrFocus'],
      ),
      FunctionDeclaration(
        'add_recommended_food',
        'Add a specific food, fruit, vegetable, meal, or limit-avoid item directly into the user\'s Home Recommended Food list (persisted to SQLite & Firestore immediately).',
        parameters: {
          'foodName': Schema.string(
            description: 'Name of the food or fruit to add, e.g. "Guava", "Oats Daliya", "Banana", "Grilled Salmon".',
          ),
          'category': Schema.enumString(
            enumValues: const ['fruits', 'cookedFood', 'vegetables', 'limitAvoid'],
            description: 'Which Recommended Food category this belongs to.',
          ),
          'bestTime': Schema.string(
            description: 'Concise best time to eat this food, e.g. "Mid-morning (11:00 AM)" or "Breakfast".',
          ),
          'whyRecommended': Schema.string(
            description: 'Short personalized reason why this food suits the user\'s health profile.',
          ),
          'medicineNote': Schema.string(
            description: 'Short medicine or safety note relevant to their active medicines or conditions.',
          ),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const [
          'category',
          'bestTime',
          'whyRecommended',
          'medicineNote',
          'memberName',
        ],
      ),
      FunctionDeclaration(
        'remove_recommended_food',
        'Remove a food item by name from the user\'s Home Recommended Food list.',
        parameters: {
          'foodName': Schema.string(
            description: 'Name of the food to remove from Recommended Food.',
          ),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const ['memberName'],
      ),
      FunctionDeclaration(
        'check_and_suggest_otc',
        'Screen a symptom or candidate OTC medicine against the user\'s profile, allergies, conditions, active medicines, drug interactions, and age to provide practical home-care steps and profile-checked OTC options.',
        parameters: {
          'symptomOrQuery': Schema.string(
            description: 'Symptom or question, e.g. "headache", "fever", "acidity", "cough", or medicine name like "Panadol" / "Brufen".',
          ),
          'candidateMedicine': Schema.string(
            description: 'Optional specific medicine brand or salt to safety-check against active meds and allergies.',
          ),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const ['candidateMedicine', 'memberName'],
      ),
      FunctionDeclaration(
        'add_medication_reminder',
        'Add a medicine and daily schedule reminder (Subah/Dopahar/Raat) into the user\'s Medicine Tracker and schedule Android alerts, after running a safety check.',
        parameters: {
          'brand': Schema.string(description: 'Medicine brand or name, e.g. "Panadol", "Glucophage", "Norvasc".'),
          'salt': Schema.string(description: 'Active salt/generic name, e.g. "Paracetamol", "Metformin", "Amlodipine".'),
          'strength': Schema.string(description: 'Strength such as "500mg", "5mg", "20mg".'),
          'doseCode': Schema.string(description: 'Pakistani dosage shorthand: "OD", "BD", "TDS", "1+0+1", "1+1+1", "0+0+1", or "SOS".'),
          'withFood': Schema.enumString(
            enumValues: const ['after_food', 'before_food', 'anytime'],
            description: 'Meal timing instruction.',
          ),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const ['salt', 'strength', 'doseCode', 'withFood', 'memberName'],
      ),
      FunctionDeclaration(
        'mark_dose_status',
        'Mark a scheduled medicine dose for today as taken or skipped in Medicine Tracker.',
        parameters: {
          'status': Schema.enumString(
            enumValues: const ['taken', 'skipped'],
            description: 'Dose status to record.',
          ),
          'medicineName': Schema.string(
            description: 'Optional medicine brand/salt name; if omitted, updates the next pending dose.',
          ),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const ['medicineName', 'memberName'],
      ),
      FunctionDeclaration(
        'log_vital_reading',
        'Log a vital reading (blood pressure, blood sugar, HbA1c, cholesterol, temperature, or weight) to the user\'s Sehat File and evaluate its trend.',
        parameters: {
          'type': Schema.enumString(
            enumValues: const ['bp', 'sugar', 'hba1c', 'cholesterol', 'temperature', 'weight'],
            description: 'Vital reading type.',
          ),
          'value': Schema.number(
            description: 'Primary numeric value (systolic for BP, mg/dL for sugar/cholesterol, % for HbA1c, °F for temperature, kg for weight).',
          ),
          'secondaryValue': Schema.number(
            description: 'Diastolic value (required when type is "bp").',
          ),
          'note': Schema.string(
            description: 'Optional short context note such as "fasting", "after meal", or "evening".',
          ),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const ['secondaryValue', 'note', 'memberName'],
      ),
      FunctionDeclaration(
        'update_profile_health_info',
        'Update a family member\'s profile age, add or remove a condition, or add/remove an allergy in SQLite & Firestore.',
        parameters: {
          'age': Schema.integer(description: 'New age in years (1 to 120).'),
          'addCondition': Schema.string(description: 'Health condition to add, e.g. "Hypertension", "Diabetes", "Migraine".'),
          'removeCondition': Schema.string(description: 'Health condition to remove.'),
          'addAllergy': Schema.string(description: 'Allergy to record, e.g. "Penicillin", "NSAID", "Peanuts".'),
          'removeAllergy': Schema.string(description: 'Allergy to remove.'),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const [
          'age',
          'addCondition',
          'removeCondition',
          'addAllergy',
          'removeAllergy',
          'memberName',
        ],
      ),
      FunctionDeclaration(
        'save_or_recall_health_memory',
        'Save a symptom/health note to long-term health memory OR search past saved memories and scanned lab reports for a topic.',
        parameters: {
          'action': Schema.enumString(
            enumValues: const ['save', 'recall'],
            description: 'Whether to save a new health memory or search/recall existing records.',
          ),
          'topic': Schema.string(
            description: 'Short health topic or search query, e.g. "headache", "HbA1c", "blood pressure", "CBC".',
          ),
          'summary': Schema.string(
            description: 'Required when action is "save": concise summary of what happened.',
          ),
          'status': Schema.enumString(
            enumValues: const ['active', 'improved', 'resolved', 'updated'],
            description: 'Optional status when saving a memory.',
          ),
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const ['summary', 'status', 'memberName'],
      ),
      FunctionDeclaration(
        'get_complete_health_overview',
        'Retrieve a full live snapshot of the family member\'s profile, active medications, today\'s schedule, recent vitals, scanned lab highlights, saved Recommended Foods, and memories.',
        parameters: {
          'memberName': Schema.string(
            description: 'Optional family member name/relation; omit for active profile.',
          ),
        },
        optionalParameters: const ['memberName'],
      ),
    ]),
  ];

  /// Dispatches any tool call by [name] with [args] against real SQLite + sync.
  Future<AgentToolExecutionResult> executeTool({
    required String name,
    required Map<String, Object?> args,
    required FamilyProfile activeProfile,
    String languageCode = 'en',
  }) async {
    try {
      final target = await _resolveTargetProfile(
        args['memberName']?.toString(),
        activeProfile,
      );
      switch (name) {
        case 'suggest_foods_for_profile':
          return await _suggestFoodsForProfile(
            target: target,
            saveToHome: args['saveToHome'] == true,
            goalOrFocus: args['goalOrFocus']?.toString().trim() ?? '',
            languageCode: languageCode,
          );
        case 'add_recommended_food':
          return await _addRecommendedFood(
            target: target,
            foodName: (args['foodName'] ?? '').toString().trim(),
            categoryRaw: args['category']?.toString().trim(),
            bestTime: args['bestTime']?.toString().trim(),
            whyRecommended: args['whyRecommended']?.toString().trim(),
            medicineNote: args['medicineNote']?.toString().trim(),
            languageCode: languageCode,
          );
        case 'remove_recommended_food':
          return await _removeRecommendedFood(
            target: target,
            foodName: (args['foodName'] ?? '').toString().trim(),
          );
        case 'check_and_suggest_otc':
          return await _checkAndSuggestOtc(
            target: target,
            symptomOrQuery: (args['symptomOrQuery'] ?? '').toString().trim(),
            candidateMedicine: args['candidateMedicine']?.toString().trim(),
            languageCode: languageCode,
          );
        case 'add_medication_reminder':
          return await _addMedicationReminder(
            target: target,
            brand: (args['brand'] ?? '').toString().trim(),
            salt: (args['salt'] ?? '').toString().trim(),
            strength: (args['strength'] ?? '').toString().trim(),
            doseCode: (args['doseCode'] ?? 'OD').toString().trim(),
            withFood: (args['withFood'] ?? 'after_food').toString().trim(),
          );
        case 'mark_dose_status':
          return await _markDoseStatus(
            target: target,
            status: (args['status'] ?? 'taken').toString().trim(),
            medicineName: args['medicineName']?.toString().trim(),
          );
        case 'log_vital_reading':
          return await _logVitalReading(
            target: target,
            type: (args['type'] ?? 'bp').toString().trim().toLowerCase(),
            value: _toDouble(args['value']),
            secondaryValue: _toDouble(args['secondaryValue']),
            note: (args['note'] ?? '').toString().trim(),
          );
        case 'update_profile_health_info':
          return await _updateProfileHealthInfo(
            target: target,
            age: _toInt(args['age']),
            addCondition: args['addCondition']?.toString().trim(),
            removeCondition: args['removeCondition']?.toString().trim(),
            addAllergy: args['addAllergy']?.toString().trim(),
            removeAllergy: args['removeAllergy']?.toString().trim(),
          );
        case 'save_or_recall_health_memory':
          return await _saveOrRecallMemory(
            target: target,
            action: (args['action'] ?? 'recall').toString().trim().toLowerCase(),
            topic: (args['topic'] ?? '').toString().trim(),
            summary: (args['summary'] ?? '').toString().trim(),
            status: (args['status'] ?? 'active').toString().trim().toLowerCase(),
            languageCode: languageCode,
          );
        case 'get_complete_health_overview':
          return await _getCompleteHealthOverview(target: target);
        default:
          return AgentToolExecutionResult(
            toolName: name,
            ok: false,
            responseMap: {'ok': false, 'error': 'Unknown tool: $name'},
            humanSummary: 'Requested action "$name" is not supported.',
          );
      }
    } catch (e) {
      debugPrint('HecwaAgentToolkit.$name error: $e');
      return AgentToolExecutionResult(
        toolName: name,
        ok: false,
        responseMap: {'ok': false, 'error': e.toString()},
        humanSummary: 'Could not complete that action right now.',
      );
    }
  }

  Future<FamilyProfile> _resolveTargetProfile(
    String? memberName,
    FamilyProfile fallback,
  ) async {
    final profiles = await _localDb.getProfiles();
    final freshFallback =
        profiles.where((p) => p.id == fallback.id).firstOrNull ?? fallback;
    final query = (memberName ?? '').trim().toLowerCase();
    if (query.isEmpty) return freshFallback;

    for (final p in profiles) {
      if (p.name.toLowerCase().contains(query) ||
          p.relation.toLowerCase().contains(query)) {
        return p;
      }
    }
    const aliases = <String, List<String>>{
      'mother': ['ammi', 'ami', 'mama', 'mom', 'walida'],
      'father': ['abu', 'abbu', 'abba', 'papa', 'dad', 'walid'],
      'brother': ['bhai'],
      'sister': ['baji', 'api'],
    };
    for (final p in profiles) {
      final rel = p.relation.toLowerCase();
      for (final entry in aliases.entries) {
        if (rel.contains(entry.key) && entry.value.any(query.contains)) {
          return p;
        }
      }
    }
    return freshFallback;
  }

  // ── Tool 1: suggest_foods_for_profile ──────────────────────────────────────
  Future<AgentToolExecutionResult> _suggestFoodsForProfile({
    required FamilyProfile target,
    required bool saveToHome,
    required String goalOrFocus,
    required String languageCode,
  }) async {
    final results = await Future.wait([
      _localDb.getMedications(target.id),
      _localDb.getVitals(target.id),
      _localDb.getScans(target.id),
    ]);
    final meds = (results[0] as List<MedicationRecord>)
        .where((m) => m.active)
        .toList();
    final vitals = results[1] as List<VitalRecord>;
    final scans = results[2] as List<ScanRecord>;

    DocumentAnalysisResult? latestScan;
    if (scans.isNotEmpty) {
      try {
        latestScan = DocumentAnalysisResult.fromScanRecord(
          scans.first,
          language: languageCode,
        );
      } catch (_) {}
    }

    final generated = OfflineDietEngine.buildPersonalizedGuide(
      profile: target,
      activeMedications: meds,
      recentVitals: vitals,
      latestScan: latestScan,
      languageCode: languageCode,
    );

    final existing = DietGuide.fromMap(target.dietGuide);
    var saved = false;
    if (saveToHome || existing.isEmpty) {
      // Preserve any custom user-added foods when refreshing recommendations.
      final merged = _mergeDietGuides(existing: existing, fresh: generated);
      await _syncService.saveProfile(
        target.copyWith(dietGuide: merged.toMap()),
      );
      saved = true;
    }

    final firstName = target.name.split(' ').first;
    final fruits = generated.fruits.map((f) => f.name).join(', ');
    final cooked = generated.cookedFood.map((f) => f.name).join(', ');
    final veg = generated.vegetables.map((f) => f.name).join(', ');
    final limits = generated.limitAvoid.map((f) => f.name).join(', ');

    final summary =
        'Based on $firstName\'s profile (${generated.basedOnSummary}):\n'
        '• Fruits: $fruits\n'
        '• Home meals: $cooked\n'
        '• Vegetables: $veg\n'
        '• Limit / Avoid: $limits'
        '${saved ? '\n\nSaved to $firstName\'s Recommended Food section on Home. You can also ask me to add any specific food there.' : ''}';

    return AgentToolExecutionResult(
      toolName: 'suggest_foods_for_profile',
      ok: true,
      actionBadge: saved ? 'Updated Recommended Food on Home' : null,
      mutatedProfiles: saved,
      humanSummary: summary,
      responseMap: {
        'ok': true,
        'profile': target.name,
        'basedOn': generated.basedOnSummary,
        'goalOrFocus': goalOrFocus,
        'savedToHome': saved,
        'fruits': generated.fruits.map((f) => f.name).toList(),
        'cookedFood': generated.cookedFood.map((f) => f.name).toList(),
        'vegetables': generated.vegetables.map((f) => f.name).toList(),
        'limitAvoid': generated.limitAvoid.map((f) => f.name).toList(),
      },
    );
  }

  // ── Tool 2: add_recommended_food ───────────────────────────────────────────
  Future<AgentToolExecutionResult> _addRecommendedFood({
    required FamilyProfile target,
    required String foodName,
    String? categoryRaw,
    String? bestTime,
    String? whyRecommended,
    String? medicineNote,
    required String languageCode,
  }) async {
    final cleanedName = _titleCaseFood(foodName);
    if (cleanedName.isEmpty) {
      return const AgentToolExecutionResult(
        toolName: 'add_recommended_food',
        ok: false,
        responseMap: {'ok': false, 'error': 'foodName is required'},
        humanSummary: 'Please tell me which food or fruit you want to add to Recommended Food.',
      );
    }

    final category = _resolveFoodCategory(categoryRaw, cleanedName);
    final meds = (await _localDb.getMedications(target.id))
        .where((m) => m.active)
        .toList();
    final vitals = await _localDb.getVitals(target.id);

    // Ensure the user has a valid v2 guide base before inserting their item.
    var guide = DietGuide.fromMap(target.dietGuide);
    if (guide.isEmpty) {
      guide = OfflineDietEngine.buildPersonalizedGuide(
        profile: target,
        activeMedications: meds,
        recentVitals: vitals,
        languageCode: languageCode,
      );
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final medLabel = meds.isEmpty
        ? 'your routine care'
        : meds.take(2).map((m) => m.brand).join(', ');
    final firstName = target.name.split(' ').first;
    final smartSafety = _buildSmartFoodMedicineNote(
      cleanedName,
      target,
      meds,
      medLabel,
    );
    final smartTips = _buildSmartFoodCautions(cleanedName, target, category);

    final newItem = FoodRecommendationItem(
      id: 'custom_${cleanedName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}_$now',
      category: category,
      name: cleanedName,
      tagline: (whyRecommended != null && whyRecommended.isNotEmpty)
          ? whyRecommended
          : _defaultFoodTagline(cleanedName, category, target),
      portion: category == FoodCategory.fruits
          ? '1 medium serving (100–120g)'
          : (category == FoodCategory.cooked
                ? '1 balanced home bowl (150–180g)'
                : '1 fresh cup (120–150g)'),
      howToServe: 'Prepare fresh at home with minimal salt, sugar, and oil.',
      bestTime: (bestTime != null && bestTime.isNotEmpty)
          ? bestTime
          : _defaultBestTimeFor(category),
      whyRecommended: (whyRecommended != null && whyRecommended.isNotEmpty)
          ? whyRecommended
          : 'Added to $firstName\'s daily plan to support balanced energy and nutrition.',
      medicineNote: (medicineNote != null && medicineNote.isNotEmpty)
          ? medicineNote
          : smartSafety,
      cautions: smartTips,
    );

    List<FoodRecommendationItem> prependUnique(
      List<FoodRecommendationItem> list,
      FoodRecommendationItem item,
    ) {
      final filtered = list
          .where((e) => e.name.toLowerCase() != item.name.toLowerCase())
          .toList();
      return [item, ...filtered];
    }

    final updatedGuide = DietGuide(
      version: 2,
      language: guide.language.isNotEmpty ? guide.language : languageCode,
      updatedAt: now,
      sourceScanId: guide.sourceScanId,
      basedOnSummary: guide.basedOnSummary.isNotEmpty
          ? guide.basedOnSummary
          : 'Personalized by Hecwa AI for $firstName',
      cookedFood: category == FoodCategory.cooked
          ? prependUnique(guide.cookedFood, newItem)
          : guide.cookedFood,
      fruits: category == FoodCategory.fruits
          ? prependUnique(guide.fruits, newItem)
          : guide.fruits,
      vegetables: category == FoodCategory.vegetables
          ? prependUnique(guide.vegetables, newItem)
          : guide.vegetables,
      limitAvoid: category == FoodCategory.limit
          ? prependUnique(guide.limitAvoid, newItem)
          : guide.limitAvoid,
      disclaimer: guide.disclaimer,
    );

    await _syncService.saveProfile(
      target.copyWith(dietGuide: updatedGuide.toMap()),
    );

    final categoryLabel = switch (category) {
      FoodCategory.fruits => 'Fruits',
      FoodCategory.cooked => 'Cooked Meals',
      FoodCategory.vegetables => 'Vegetables',
      FoodCategory.limit => 'Limit / Avoid',
    };

    return AgentToolExecutionResult(
      toolName: 'add_recommended_food',
      ok: true,
      actionBadge: 'Added $cleanedName to Recommended Food',
      mutatedProfiles: true,
      humanSummary:
          'Added $cleanedName to $firstName\'s Recommended Food ($categoryLabel) on the Home screen.\n'
          '• Best time: ${newItem.bestTime}\n'
          '• Safety note: ${newItem.medicineNote}',
      responseMap: {
        'ok': true,
        'added': cleanedName,
        'category': category.mapKey,
        'profile': target.name,
        'bestTime': newItem.bestTime,
        'medicineNote': newItem.medicineNote,
      },
    );
  }

  // ── Tool 3: remove_recommended_food ────────────────────────────────────────
  Future<AgentToolExecutionResult> _removeRecommendedFood({
    required FamilyProfile target,
    required String foodName,
  }) async {
    final query = foodName.trim().toLowerCase();
    if (query.isEmpty) {
      return const AgentToolExecutionResult(
        toolName: 'remove_recommended_food',
        ok: false,
        responseMap: {'ok': false, 'error': 'foodName is required'},
        humanSummary: 'Tell me which food item you would like removed.',
      );
    }

    final guide = DietGuide.fromMap(target.dietGuide);
    var removedCount = 0;
    List<FoodRecommendationItem> strip(List<FoodRecommendationItem> list) {
      final kept = <FoodRecommendationItem>[];
      for (final item in list) {
        if (item.name.toLowerCase().contains(query)) {
          removedCount++;
        } else {
          kept.add(item);
        }
      }
      return kept;
    }

    final updated = DietGuide(
      version: 2,
      language: guide.language,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      sourceScanId: guide.sourceScanId,
      basedOnSummary: guide.basedOnSummary,
      cookedFood: strip(guide.cookedFood),
      fruits: strip(guide.fruits),
      vegetables: strip(guide.vegetables),
      limitAvoid: strip(guide.limitAvoid),
      disclaimer: guide.disclaimer,
    );

    if (removedCount == 0) {
      return AgentToolExecutionResult(
        toolName: 'remove_recommended_food',
        ok: false,
        responseMap: {'ok': false, 'removedCount': 0},
        humanSummary: 'I did not find "$foodName" in ${target.name.split(' ').first}\'s Recommended Food list.',
      );
    }

    await _syncService.saveProfile(target.copyWith(dietGuide: updated.toMap()));
    return AgentToolExecutionResult(
      toolName: 'remove_recommended_food',
      ok: true,
      actionBadge: 'Removed $foodName from Recommended Food',
      mutatedProfiles: true,
      humanSummary:
          'Removed $foodName from ${target.name.split(' ').first}\'s Recommended Food list on Home.',
      responseMap: {
        'ok': true,
        'removed': foodName,
        'removedCount': removedCount,
      },
    );
  }

  // ── Tool 4: check_and_suggest_otc ──────────────────────────────────────────
  Future<AgentToolExecutionResult> _checkAndSuggestOtc({
    required FamilyProfile target,
    required String symptomOrQuery,
    String? candidateMedicine,
    required String languageCode,
  }) async {
    final meds = (await _localDb.getMedications(target.id))
        .where((m) => m.active)
        .toList();
    final vitals = await _localDb.getVitals(target.id);
    final entry = await _ragEngine.matchClinicalEntry(symptomOrQuery);

    // Run deterministic ClinicalSafetyEngine audit if a specific medicine was named.
    SafetyAuditSummary? specificAudit;
    if (candidateMedicine != null && candidateMedicine.isNotEmpty) {
      specificAudit = await _safetyEngine.auditPrescription(
        newMeds: [(brand: candidateMedicine, salt: '', strength: '')],
        profile: target,
        activeMedications: meds,
      );
    }

    final riskTokens = HecwaHealthRagEngine.buildProfileRiskTokens(
      target,
      meds,
      vitals,
    );
    final safeOptions = <Map<String, Object?>>[];
    final cautionOptions = <Map<String, Object?>>[];

    if (entry != null) {
      for (final otc in entry.otcCandidates) {
        final conflicts = HecwaHealthRagEngine.findOtcConflicts(otc, riskTokens);
        if (conflicts.isEmpty) {
          safeOptions.add({
            'generic': otc.generic,
            'brands': otc.brands,
            'typicalAdultUse': otc.typicalAdultUse,
          });
        } else {
          cautionOptions.add({
            'generic': otc.generic,
            'brands': otc.brands,
            'reasonsToAvoid': conflicts,
          });
        }
      }
    }

    String humanReply;
    if (specificAudit != null && specificAudit.issues.isNotEmpty) {
      final flags = specificAudit.issues
          .map((i) => '• ${i.title}: ${i.detail}')
          .join('\n');
      humanReply =
          'Safety check for $candidateMedicine on ${target.name.split(' ').first}\'s profile found ${specificAudit.issues.length} caution(s):\n$flags';
    } else if (entry != null) {
      humanReply =
          _ragEngine.buildDirectClinicalReply(
            entry: entry,
            profile: target,
            activeMeds: meds,
            vitals: vitals,
            languageCode: languageCode,
            askedForMedicine: true,
          ) ??
          'Rest, hydrate, and confirm an appropriate OTC option with your pharmacist or doctor.';
    } else if (specificAudit != null) {
      humanReply =
          'No duplicate salt, allergy clash, or major interaction was detected for $candidateMedicine against ${target.name.split(' ').first}\'s saved profile and active medicines. Confirm the exact dose with your doctor or pharmacist.';
    } else {
      humanReply =
          'Tell me the main symptom (e.g., headache, fever, acidity, cough, or stomach upset) so I can give tailored home-care steps and allergy-checked OTC options for ${target.name.split(' ').first}.';
    }

    return AgentToolExecutionResult(
      toolName: 'check_and_suggest_otc',
      ok: true,
      humanSummary: humanReply,
      responseMap: {
        'ok': true,
        'profile': target.name,
        'age': target.age,
        'allergies': target.allergies,
        'conditions': target.conditions,
        'matchedTopic': entry?.title,
        'homeSteps': entry?.homeSteps ?? const <String>[],
        'safeOtcOptions': safeOptions,
        'avoidOrCautionOptions': cautionOptions,
        'redFlags': entry?.redFlags ?? '',
        if (specificAudit != null)
          'candidateMedicineAudit': {
            'overallLevel': specificAudit.overallLevel,
            'summary': specificAudit.summary,
            'issues': specificAudit.issues
                .map((i) => {'title': i.title, 'detail': i.detail})
                .toList(),
          },
      },
    );
  }

  // ── Tool 5: add_medication_reminder ────────────────────────────────────────
  Future<AgentToolExecutionResult> _addMedicationReminder({
    required FamilyProfile target,
    required String brand,
    required String salt,
    required String strength,
    required String doseCode,
    required String withFood,
  }) async {
    if (brand.isEmpty) {
      return const AgentToolExecutionResult(
        toolName: 'add_medication_reminder',
        ok: false,
        responseMap: {'ok': false, 'error': 'brand is required'},
        humanSummary: 'Please specify the medicine name to add to your Tracker.',
      );
    }

    final existingMeds = await _localDb.getMedications(target.id);
    final audit = await _safetyEngine.auditPrescription(
      newMeds: [(brand: brand, salt: salt, strength: strength)],
      profile: target,
      activeMedications: existingMeds,
    );

    final parsed = ClinicalSafetyEngine.parseDoseCode(
      doseCode.isEmpty ? 'OD' : doseCode,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final med = MedicationRecord(
      id: HecwaId.prefixed('med_ai'),
      profileId: target.id,
      brand: brand,
      salt: salt.isNotEmpty ? salt : brand,
      strength: strength,
      form: 'tablet',
      doseCode: doseCode.isEmpty ? 'OD' : doseCode.toUpperCase(),
      times: parsed.times,
      withFood: const {'after_food', 'before_food', 'anytime'}.contains(withFood)
          ? withFood
          : 'after_food',
      startDate: now,
      stock: 30,
      updatedAt: now,
    );

    await _syncService.saveMedication(med, profileName: target.name);
    final firstName = target.name.split(' ').first;
    final safetyNote = audit.issues.isNotEmpty
        ? '\nSafety flag to check with your doctor: ${audit.issues.first.title} — ${audit.issues.first.detail}'
        : '';

    return AgentToolExecutionResult(
      toolName: 'add_medication_reminder',
      ok: true,
      actionBadge: 'Added ${med.brand} to Medicine Tracker',
      mutatedMedications: true,
      humanSummary:
          'Added ${med.brand}${med.strength.isNotEmpty ? ' ${med.strength}' : ''} (${med.doseCode} · ${med.times.join(', ')}) to $firstName\'s Medicine Tracker and scheduled reminders.$safetyNote',
      responseMap: {
        'ok': true,
        'brand': med.brand,
        'salt': med.salt,
        'strength': med.strength,
        'times': med.times,
        'safetyOverall': audit.overallLevel,
        'safetyFlags': audit.issues.map((i) => i.title).toList(),
      },
    );
  }

  // ── Tool 6: mark_dose_status ───────────────────────────────────────────────
  Future<AgentToolExecutionResult> _markDoseStatus({
    required FamilyProfile target,
    required String status,
    String? medicineName,
  }) async {
    final normalizedStatus = status == 'skipped' ? 'skipped' : 'taken';
    final meds = await _localDb.getMedications(target.id);
    final logs = await _localDb.getDoseLogs(target.id);
    final today = DateTime.now();
    final slots = TrackerAnalytics.buildSlotsForDate(
      medications: meds,
      logs: logs,
      date: today,
    );
    final pending = slots.where((s) => !s.isTaken && !s.isSkipped).toList();
    if (pending.isEmpty) {
      return AgentToolExecutionResult(
        toolName: 'mark_dose_status',
        ok: true,
        responseMap: {'ok': true, 'pending': 0},
        humanSummary: slots.isEmpty
            ? 'No active medicines are scheduled for ${target.name.split(' ').first} today.'
            : 'All ${slots.length} scheduled doses for ${target.name.split(' ').first} are already completed today.',
      );
    }

    ScheduledDoseSlot targetSlot = pending.first;
    if (medicineName != null && medicineName.isNotEmpty) {
      final q = medicineName.toLowerCase();
      targetSlot = pending.firstWhere(
        (s) =>
            s.medication.brand.toLowerCase().contains(q) ||
            s.medication.salt.toLowerCase().contains(q),
        orElse: () => pending.first,
      );
    }

    await _syncService.logDoseAction(
      medication: targetSlot.medication,
      date: today,
      slotTime: targetSlot.time,
      nextStatus: normalizedStatus,
    );

    final firstName = target.name.split(' ').first;
    return AgentToolExecutionResult(
      toolName: 'mark_dose_status',
      ok: true,
      actionBadge:
          'Marked ${targetSlot.medication.brand} ${normalizedStatus == 'taken' ? 'Taken' : 'Skipped'}',
      mutatedDoses: true,
      humanSummary:
          'Marked $firstName\'s ${targetSlot.time} (${targetSlot.periodLabel}) dose of ${targetSlot.medication.brand} ${targetSlot.medication.strength} as $normalizedStatus.',
      responseMap: {
        'ok': true,
        'medicine': targetSlot.medication.brand,
        'slotTime': targetSlot.time,
        'status': normalizedStatus,
      },
    );
  }

  // ── Tool 7: log_vital_reading ──────────────────────────────────────────────
  Future<AgentToolExecutionResult> _logVitalReading({
    required FamilyProfile target,
    required String type,
    required double? value,
    required double? secondaryValue,
    required String note,
  }) async {
    if (value == null || value <= 0) {
      return const AgentToolExecutionResult(
        toolName: 'log_vital_reading',
        ok: false,
        responseMap: {'ok': false, 'error': 'A positive numeric value is required'},
        humanSummary: 'Please share the numeric reading you want me to log.',
      );
    }
    final unit = switch (type) {
      'bp' => 'mmHg',
      'sugar' || 'cholesterol' => 'mg/dL',
      'hba1c' => '%',
      'temperature' => '°F',
      'weight' => 'kg',
      _ => '',
    };
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await _localDb.getVitals(target.id, type: type);
    final record = VitalRecord(
      id: HecwaId.prefixed('vital_ai'),
      profileId: target.id,
      type: type,
      value: value,
      secondaryValue: type == 'bp' ? secondaryValue : null,
      unit: unit,
      source: 'chat',
      note: note.isNotEmpty ? note : 'Logged via Hecwa Agent',
      takenAt: now,
      updatedAt: now,
    );
    await _syncService.saveVital(record);
    final insight = VitalTrendEvaluator.evaluate([...existing, record]);
    final summary = VitalLoggedSummary(
      type: type,
      value: value,
      secondaryValue: type == 'bp' ? secondaryValue : null,
      unit: unit,
      deltaNote: insight?.guidanceNote ?? 'Saved to Sehat File.',
      isConcerning:
          insight?.isElevated ??
          (type == 'bp' && (value >= 140 || (secondaryValue ?? 0) >= 90)) ||
          (type == 'sugar' && value >= 160),
    );
    final firstName = target.name.split(' ').first;
    return AgentToolExecutionResult(
      toolName: 'log_vital_reading',
      ok: true,
      actionBadge: 'Logged ${type.toUpperCase()} ${summary.formattedReading}',
      vitalLogged: summary,
      mutatedVitals: true,
      humanSummary:
          'Logged $firstName\'s ${type.toUpperCase()} reading (${summary.formattedReading}) to Sehat File. ${summary.deltaNote}',
      responseMap: {
        'ok': true,
        'type': type,
        'reading': summary.formattedReading,
        'deltaNote': summary.deltaNote,
        'isConcerning': summary.isConcerning,
      },
    );
  }

  // ── Tool 8: update_profile_health_info ─────────────────────────────────────
  Future<AgentToolExecutionResult> _updateProfileHealthInfo({
    required FamilyProfile target,
    int? age,
    String? addCondition,
    String? removeCondition,
    String? addAllergy,
    String? removeAllergy,
  }) async {
    var updated = target;
    final changes = <String>[];

    if (age != null && age >= 1 && age <= 120) {
      updated = updated.copyWith(age: age);
      changes.add('age set to $age');
    }
    if (addCondition != null && addCondition.isNotEmpty) {
      final list = List<String>.from(updated.conditions);
      if (!list.any((c) => c.toLowerCase() == addCondition.toLowerCase())) {
        list.add(addCondition);
        updated = updated.copyWith(conditions: list);
        changes.add('added condition "$addCondition"');
      }
    }
    if (removeCondition != null && removeCondition.isNotEmpty) {
      final list = updated.conditions
          .where((c) => c.toLowerCase() != removeCondition.toLowerCase())
          .toList();
      if (list.length != updated.conditions.length) {
        updated = updated.copyWith(conditions: list);
        changes.add('removed condition "$removeCondition"');
      }
    }
    if (addAllergy != null && addAllergy.isNotEmpty) {
      final list = List<String>.from(updated.allergies);
      if (!list.any((a) => a.toLowerCase() == addAllergy.toLowerCase())) {
        list.add(addAllergy);
        updated = updated.copyWith(allergies: list);
        changes.add('recorded allergy "$addAllergy"');
      }
    }
    if (removeAllergy != null && removeAllergy.isNotEmpty) {
      final list = updated.allergies
          .where((a) => a.toLowerCase() != removeAllergy.toLowerCase())
          .toList();
      if (list.length != updated.allergies.length) {
        updated = updated.copyWith(allergies: list);
        changes.add('removed allergy "$removeAllergy"');
      }
    }

    if (changes.isEmpty) {
      return AgentToolExecutionResult(
        toolName: 'update_profile_health_info',
        ok: true,
        responseMap: {'ok': true, 'changes': const <String>[]},
        humanSummary: '${target.name.split(' ').first}\'s profile already reflects that information.',
      );
    }

    await _syncService.saveProfile(updated);
    final firstName = target.name.split(' ').first;
    return AgentToolExecutionResult(
      toolName: 'update_profile_health_info',
      ok: true,
      actionBadge: 'Updated $firstName\'s Profile',
      mutatedProfiles: true,
      humanSummary:
          'Updated $firstName\'s health profile: ${changes.join(', ')}.',
      responseMap: {
        'ok': true,
        'profile': updated.name,
        'changes': changes,
        'age': updated.age,
        'conditions': updated.conditions,
        'allergies': updated.allergies,
      },
    );
  }

  // ── Tool 9: save_or_recall_health_memory ───────────────────────────────────
  Future<AgentToolExecutionResult> _saveOrRecallMemory({
    required FamilyProfile target,
    required String action,
    required String topic,
    required String summary,
    required String status,
    required String languageCode,
  }) async {
    final now = DateTime.now();
    if (action == 'save' && summary.isNotEmpty) {
      final cleanTopic = topic.isNotEmpty ? topic : 'health note';
      final rec = HealthMemoryRecord(
        id: HecwaId.prefixed('mem_ai'),
        profileId: target.id,
        category: 'symptom',
        topic: cleanTopic,
        summary: summary,
        status: status.isNotEmpty ? status : 'active',
        recordedDate: HealthMemoryEngine.formatIsoDate(now),
        isSensitive: false,
        userConfirmed: true,
        createdAt: now.millisecondsSinceEpoch,
        updatedAt: now.millisecondsSinceEpoch,
      );
      await _syncService.saveHealthMemory(rec);
      return AgentToolExecutionResult(
        toolName: 'save_or_recall_health_memory',
        ok: true,
        actionBadge: 'Saved Memory: $cleanTopic',
        mutatedMemories: true,
        humanSummary:
            'Saved to ${target.name.split(' ').first}\'s health memory: $summary (${rec.recordedDate}).',
        responseMap: {
          'ok': true,
          'action': 'saved',
          'topic': cleanTopic,
          'summary': summary,
          'date': rec.recordedDate,
        },
      );
    }

    // Recall via Hybrid RAG across memories & scans
    final allMemories = await _localDb.getHealthMemories(target.id);
    final matches = HealthMemoryEngine.retrieveRelevant(
      topic.isNotEmpty ? topic : 'health',
      allMemories,
      limit: 5,
    );
    final rag = await _ragEngine.retrieve(
      query: topic.isNotEmpty ? topic : 'health history',
      profile: target,
      preloadedMemories: allMemories,
    );
    final reply = HealthMemoryEngine.buildRecallReply(
      query: topic,
      profile: target,
      matches: matches,
      languageCode: languageCode,
    );
    return AgentToolExecutionResult(
      toolName: 'save_or_recall_health_memory',
      ok: true,
      humanSummary: reply,
      responseMap: {
        'ok': true,
        'action': 'recall',
        'memories': matches
            .map(
              (m) => {
                'date': m.recordedDate,
                'topic': m.topic,
                'status': m.status,
                'summary': m.summary,
              },
            )
            .toList(),
        'scanHighlights': rag.matchedScans
            .map((s) => '${s.type}: ${s.summaryEn}')
            .toList(),
      },
    );
  }

  // ── Tool 10: get_complete_health_overview ──────────────────────────────────
  Future<AgentToolExecutionResult> _getCompleteHealthOverview({
    required FamilyProfile target,
  }) async {
    final profiles = await _localDb.getProfiles();
    final rag = await _ragEngine.retrieve(
      query: 'complete health overview medications vitals labs foods memories',
      profile: target,
      maxChars: 2200,
    );
    return AgentToolExecutionResult(
      toolName: 'get_complete_health_overview',
      ok: true,
      humanSummary: rag.promptContext,
      responseMap: {
        'ok': true,
        'familyMembers': profiles
            .map((p) => '${p.name} (${p.relation}, Age ${p.age})')
            .toList(),
        'activeProfileSummary': rag.promptContext,
      },
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  static double? _toDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  static int? _toInt(Object? raw) {
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  static String _titleCaseFood(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'^[\s"“”' "'" r',.;:!?-]+|[\s"“”' "'" r',.;:!?-]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return '';
    return cleaned
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  static FoodCategory _resolveFoodCategory(String? raw, String foodName) {
    switch (raw?.toLowerCase()) {
      case 'fruits' || 'fruit':
        return FoodCategory.fruits;
      case 'cookedfood' || 'cooked' || 'meal' || 'meals':
        return FoodCategory.cooked;
      case 'vegetables' || 'vegetable' || 'veg' || 'salad':
        return FoodCategory.vegetables;
      case 'limitavoid' || 'limit' || 'avoid':
        return FoodCategory.limit;
    }
    final lower = foodName.toLowerCase();
    if (RegExp(
      r'\b(apple|banana|guava|amrood|orange|mango|pomegranate|anaar|papaya|berry|berries|strawberry|blueberry|pear|peach|watermelon|melon|dates?|khajoor|grapes?|kiwi|fruit|plum|apricot|fig|anjeer|jamun)\b',
    ).hasMatch(lower)) {
      return FoodCategory.fruits;
    }
    if (RegExp(
      r'\b(spinach|palak|okra|bhindi|karela|cucumber|tomato|carrot|broccoli|salad|kachumber|lauki|tinda|saag|cabbage|cauliflower|peas|vegetable|sabzi|greens)\b',
    ).hasMatch(lower)) {
      return FoodCategory.vegetables;
    }
    if (RegExp(
      r'\b(soda|cola|mithai|fried|samosa|pakora|paratha|achaar|chips|fast\s+food|junk|sugar|grapefruit)\b',
    ).hasMatch(lower)) {
      return FoodCategory.limit;
    }
    return FoodCategory.cooked;
  }

  static String _defaultBestTimeFor(FoodCategory category) => switch (category) {
    FoodCategory.fruits => 'Mid-morning (11:00 AM) or afternoon snack',
    FoodCategory.cooked => 'Breakfast (Subah) or Lunch (Dopahar)',
    FoodCategory.vegetables => 'With Lunch (Dopahar) and Dinner (Raat)',
    FoodCategory.limit => 'Best kept rare or avoided',
  };

  static String _defaultFoodTagline(
    String name,
    FoodCategory category,
    FamilyProfile profile,
  ) => switch (category) {
    FoodCategory.fruits => 'Fresh whole fruit added to ${profile.name.split(' ').first}\'s plan',
    FoodCategory.cooked => 'Wholesome meal added to ${profile.name.split(' ').first}\'s plan',
    FoodCategory.vegetables => 'Fiber-rich vegetable added to ${profile.name.split(' ').first}\'s plan',
    FoodCategory.limit => 'Flagged to limit for ${profile.name.split(' ').first}\'s health goals',
  };

  static String _buildSmartFoodMedicineNote(
    String foodName,
    FamilyProfile profile,
    List<MedicationRecord> meds,
    String medLabel,
  ) {
    final lower = foodName.toLowerCase();
    final medsHay = meds.map((m) => '${m.brand} ${m.salt}'.toLowerCase()).join(' ');
    if (lower.contains('grapefruit') &&
        (medsHay.contains('atorvastatin') ||
            medsHay.contains('lipitor') ||
            medsHay.contains('amlodipine'))) {
      return 'Caution: Grapefruit can clash with cholesterol or BP medicines ($medLabel). Confirm with your doctor.';
    }
    if ((lower.contains('milk') || lower.contains('yogurt') || lower.contains('dahi')) &&
        (medsHay.contains('ciprofloxacin') ||
            medsHay.contains('doxycycline') ||
            medsHay.contains('antibiotic'))) {
      return 'Space dairy 2 hours apart from antibiotics ($medLabel) for full absorption.';
    }
    if ((lower.contains('banana') || lower.contains('mango') || lower.contains('dates')) &&
        (profile.conditions.any((c) => c.toLowerCase().contains('diabet')) ||
            medsHay.contains('metformin') ||
            medsHay.contains('insulin'))) {
      return 'Keep portion small (half serving) and pair with nuts/protein to prevent blood sugar spikes alongside $medLabel.';
    }
    return 'Fits smoothly alongside $medLabel — keep portions balanced and follow regular dose timing.';
  }

  static List<String> _buildSmartFoodCautions(
    String foodName,
    FamilyProfile profile,
    FoodCategory category,
  ) {
    final conds = profile.conditions.join(' ').toLowerCase();
    return [
      if (category == FoodCategory.fruits) 'Eat whole rather than juiced to keep natural fiber',
      if (conds.contains('hypertension') || conds.contains('blood pressure'))
        'Skip added salt or chaat masala to keep blood pressure steady',
      if (conds.contains('diabet'))
        'Watch portion size to keep post-meal blood sugar stable',
      if (category == FoodCategory.cooked) 'Use 1–2 tsp healthy oil instead of deep-frying',
    ];
  }

  static DietGuide _mergeDietGuides({
    required DietGuide existing,
    required DietGuide fresh,
  }) {
    List<FoodRecommendationItem> mergeCat(
      List<FoodRecommendationItem> oldItems,
      List<FoodRecommendationItem> newItems,
    ) {
      final customOld = oldItems.where((i) => i.id.startsWith('custom_')).toList();
      final out = <FoodRecommendationItem>[...customOld];
      for (final item in newItems) {
        if (!out.any((e) => e.name.toLowerCase() == item.name.toLowerCase())) {
          out.add(item);
        }
      }
      return out;
    }

    return DietGuide(
      version: 2,
      language: fresh.language,
      updatedAt: fresh.updatedAt,
      sourceScanId: fresh.sourceScanId ?? existing.sourceScanId,
      basedOnSummary: fresh.basedOnSummary,
      cookedFood: mergeCat(existing.cookedFood, fresh.cookedFood),
      fruits: mergeCat(existing.fruits, fresh.fruits),
      vegetables: mergeCat(existing.vegetables, fresh.vegetables),
      limitAvoid: mergeCat(existing.limitAvoid, fresh.limitAvoid),
      disclaimer: fresh.disclaimer,
    );
  }
}

final hecwaHealthRagProvider = Provider<HecwaHealthRagEngine>((ref) {
  return HecwaHealthRagEngine(localDb: ref.watch(localDbProvider));
});

final hecwaAgentToolkitProvider = Provider<HecwaAgentToolkit>((ref) {
  return HecwaAgentToolkit(
    localDb: ref.watch(localDbProvider),
    syncService: ref.watch(syncServiceProvider),
    ragEngine: ref.watch(hecwaHealthRagProvider),
  );
});
