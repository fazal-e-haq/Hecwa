import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/local_db_repository.dart';
import '../models/hecwa_models.dart';
import '../services/hecwa_sync_service.dart';
import '../services/places_service.dart';
import '../services/tracker_and_vital_analytics.dart';
import '../state/app_providers.dart';
import '../utils/hecwa_id.dart';
import 'assistant_models.dart';
import 'health_memory_engine.dart';
import 'hecwa_agent_toolkit.dart';
import 'hecwa_health_rag.dart';
import 'scan_analysis_models.dart';

/// Online Hecwa AI Assistant Router.
/// - Layer 0 (<1ms): Deterministic Emergency Red-Flag Gate & Health Topic Guard.
/// - Layer 1 (Primary Online): Direct Firebase AI Logic (`FirebaseAI.googleAI()`)
///   cascading across `gemini-3.5-flash-lite` → `gemini-3.8-flash` → `gemini-4-neon`,
///   powered by Health RAG + native 10-tool Function Calling (`HecwaAgentToolkit`),
///   instant vital logging + Firestore sync, and Google Places (`findNearbyCare`).
/// - Layer 2 (Secondary Online): Cloud Function v2 `sehatAssistantChat`.
class AiAgentRouter {
  AiAgentRouter({
    required LocalDbRepository localDb,
    required HecwaSyncService syncService,
    required PlacesService placesService,
    FirebaseFunctions? functions,
    HecwaAgentToolkit? agentToolkit,
    HecwaHealthRagEngine? ragEngine,
  }) : this._(
         localDb,
         syncService,
         placesService,
         functions,
         ragEngine ?? HecwaHealthRagEngine(localDb: localDb),
         agentToolkit ??
             HecwaAgentToolkit(
               localDb: localDb,
               syncService: syncService,
               ragEngine: ragEngine ?? HecwaHealthRagEngine(localDb: localDb),
             ),
       );

  AiAgentRouter._(
    this._localDb,
    this._syncService,
    this._placesService,
    this._functionsOverride,
    this._ragEngine,
    this._toolkit,
  );

  final LocalDbRepository _localDb;
  final HecwaSyncService _syncService;
  final PlacesService _placesService;
  final FirebaseFunctions? _functionsOverride;
  final HecwaHealthRagEngine _ragEngine;
  final HecwaAgentToolkit _toolkit;

  FirebaseFunctions get _functions =>
      _functionsOverride ??
      FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<AssistantMessage> sendMessage({
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<AssistantMessage> history,
    required bool isOnline,
    String cityFallback = 'Islamabad Pakistan',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgId = HecwaId.prefixed('msg');

    // 0. Deterministic Emergency Red-Flag Gate (< 1 ms)
    if (EmergencyRedFlagGate.isEmergency(message)) {
      final erCare = await _placesService.findNearbyCare(
        facilityType: 'Emergency Hospital',
        specialistKeyword: 'Emergency Room',
        city: cityFallback,
        openNow: true,
        isOnline: isOnline,
      );
      return AssistantMessage(
        id: msgId,
        role: 'model',
        text: EmergencyRedFlagGate.localizedEmergencyReply(languageCode),
        timestamp: now,
        isEmergency: true,
        engineMode: 'cloud_gemini',
        emergencyPlaces: erCare.places,
        trace: [
          const AgentTraceEntry(
            toolName: 'emergency_red_flag_gate',
            title: 'Emergency Red-Flag Gate Triggered',
            inputSummary: 'Critical symptom keyword detected',
            outputSummary: 'Nearest Emergency Room escalation',
            durationMs: 1,
            status: 'warning',
          ),
        ],
      );
    }

    // Handle brief greetings warmly & concisely — introduce Hecwa ONLY on the
    // first turn so follow-up "hi" never repeats a robotic self-introduction.
    if (HealthTopicGuard.isGreeting(message)) {
      final firstName = profile.name.split(' ').first;
      final greetingText = history.isEmpty
          ? HealthTopicGuard.localizedGreetingReply(languageCode, firstName)
          : switch (languageCode) {
              'ur' => 'جی $firstName! بتائیے کیسے مدد کروں؟',
              'ur-Latn' => 'Ji $firstName! Bataiye kaise madad karoon?',
              'ps' => 'هو $firstName! څنګه مرسته کولی شم؟',
              'hi' => 'जी $firstName! बताइए कैसे मदद करूँ?',
              _ => 'Hi $firstName! What can I help you with?',
            };
      return AssistantMessage(
        id: msgId,
        role: 'model',
        text: greetingText,
        timestamp: now,
        engineMode: 'cloud_gemini',
      );
    }

    // Decline unrelated requests before reading health records or calling a model.
    if (HealthTopicGuard.isClearlyOffTopic(message)) {
      const guardTrace = AgentTraceEntry(
        toolName: 'health_topic_guard',
        title: 'Health-Only Topic Guard',
        inputSummary: 'Non-health topic detected',
        outputSummary: 'Politely declined off-topic prompt',
        durationMs: 1,
        status: 'ok',
      );
      return AssistantMessage(
        id: msgId,
        role: 'model',
        text: HealthTopicGuard.localizedDeclineReply(languageCode),
        timestamp: now,
        offTopicDeclined: true,
        engineMode: 'cloud_gemini',
        trace: [guardTrace],
      );
    }

    // BUG-04 FIX: Vital logging without profile snapshot.
    // Capture profile.id NOW — before ANY await — so if the active profile
    // changes (e.g., user switches profile tab) during the async cloud call,
    // vitals are still stored under the profile that was active when the user
    // sent the message, not whatever profile happens to be active when the
    // response arrives.
    final profileId = profile.id;

    // Load local family context + saved health memories from SQLite/Web cache
    // in parallel so BOTH Online and Offline AI share identical memories.
    final localContext = await Future.wait([
      _localDb.getMedications(profileId),
      _localDb.getDoseLogs(profileId),
      _localDb.getVitals(profileId),
      _localDb.getHealthMemories(profileId),
    ]);
    final activeMeds = (localContext[0] as List<MedicationRecord>)
        .where((m) => m.active)
        .toList();
    final doseLogs = localContext[1] as List<DoseLogRecord>;
    final vitals = localContext[2] as List<VitalRecord>;
    final existingMemories = List<HealthMemoryRecord>.from(
      localContext[3] as List<HealthMemoryRecord>,
    );

    // Intelligent Memory Extraction (100% local, works offline & online).
    // - Auto-saves non-sensitive symptom/condition changes with deduplication.
    // - Updates profile age if mentioned directly in natural speech.
    // - Gates sensitive diagnoses/allergies behind explicit user consent.
    final extraction = HealthMemoryEngine.extract(message, profile: profile);
    var effectiveProfile = profile;
    String? memorySavedNotice;
    HealthMemoryRecord? pendingMemoryConsent;

    if (extraction.ageUpdate != null) {
      final prevAge = extraction.ageUpdate!.previousAge ?? profile.age;
      final newAge = extraction.ageUpdate!.newAge;
      effectiveProfile = profile.copyWith(
        age: newAge,
        updatedAt: now,
        isSynced: false,
      );
      await _syncService.saveProfile(effectiveProfile);
      final ageMem = HealthMemoryRecord(
        id: HecwaId.prefixed('mem'),
        profileId: profileId,
        category: 'profile_update',
        topic: 'age',
        summary: 'Updated age from $prevAge to $newAge.',
        status: 'updated',
        recordedDate: HealthMemoryEngine.formatIsoDate(DateTime.now()),
        isSensitive: false,
        userConfirmed: true,
        createdAt: now,
        updatedAt: now,
      );
      await _syncService.saveHealthMemory(ageMem);
      existingMemories.insert(0, ageMem);
      memorySavedNotice = 'Updated profile age to $newAge';
    }

    if (extraction.autoSaveMemories.isNotEmpty) {
      for (final mem in extraction.autoSaveMemories) {
        await _syncService.saveHealthMemory(mem);
        existingMemories.removeWhere(
          (m) =>
              m.category == mem.category &&
              m.topic.toLowerCase() == mem.topic.toLowerCase() &&
              m.recordedDate == mem.recordedDate,
        );
        existingMemories.insert(0, mem);
      }
      final topics = extraction.autoSaveMemories
          .map((m) => '${m.topic} (${m.status})')
          .join(', ');
      memorySavedNotice = memorySavedNotice == null
          ? 'Saved to health memory: $topics'
          : '$memorySavedNotice · Saved: $topics';
    }

    if (extraction.consentRequiredMemories.isNotEmpty) {
      pendingMemoryConsent = extraction.consentRequiredMemories.first;
    }

    // Retrieve top relevant saved memories for this turn (for both online & offline prompts).
    final relevantMemories = HealthMemoryEngine.retrieveRelevant(
      message,
      existingMemories,
      limit: 5,
    );
    final memoriesForPrompt = relevantMemories.isNotEmpty
        ? relevantMemories
        : existingMemories.where((m) => m.userConfirmed).take(4).toList();

    // 1. Online Path (Direct Firebase AI Logic first → Cloud Function secondary)
    if (isOnline) {
      // 1a. Direct Firebase AI Logic (works on FREE Gemini Developer API tier AND billed tier!)
      final directReply = await _tryDirectFirebaseAi(
        msgId: msgId,
        now: now,
        message: message,
        profile: effectiveProfile,
        languageCode: languageCode,
        history: history,
        activeMeds: activeMeds,
        doseLogs: doseLogs,
        vitals: vitals,
        memories: memoriesForPrompt,
        memorySavedNotice: memorySavedNotice,
        pendingMemoryConsent: pendingMemoryConsent,
        cityFallback: cityFallback,
      );
      if (directReply != null) return directReply;

      // 1b. Secondary Cloud Function `sehatAssistantChat` (when billing/Vertex AI is active)
      try {
        final tStart = DateTime.now().millisecondsSinceEpoch;
        final callable = _functions.httpsCallable(
          'sehatAssistantChat',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
        );

        final res = await callable.call<dynamic>({
          'message': message,
          'profileId': profileId,
          'language': languageCode,
          // Latest four turns keep the prompt small and relevant, lowering
          // response latency and token cost without losing conversation flow.
          'history': history
              .where((m) => !m.isEmergency)
              .toList()
              .reversed
              .take(4)
              .toList()
              .reversed
              .map((m) => {'role': m.role, 'text': m.text})
              .toList(),
          'fallbackProfileContext': {
            'profileId': profileId,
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
        });

        final data = _asStringMap(res.data);
        final trace = <AgentTraceEntry>[
          if (data['trace'] is List)
            ...(data['trace'] as List).whereType<Map>().map(
              (m) => AgentTraceEntry.fromMap(_asStringMap(m)),
            ),
        ];

        // Mirror any conversational vital update locally + compute baseline delta.
        VitalLoggedSummary? vitalSummary;
        if (data['vitalLogged'] is Map) {
          final parsedVital = VitalLoggedSummary.fromMap(
            _asStringMap(data['vitalLogged']),
          );
          if (parsedVital.value > 0) {
            final record = VitalRecord(
              id: HecwaId.prefixed('vital_chat'),
              profileId: profileId, // BUG-04: snapshot, not live provider read
              type: parsedVital.type,
              value: parsedVital.value,
              secondaryValue: parsedVital.secondaryValue,
              unit: parsedVital.unit,
              source: 'chat',
              note: parsedVital.deltaNote.isNotEmpty
                  ? parsedVital.deltaNote
                  : message.substring(0, message.length.clamp(0, 120)),
              takenAt: now,
              updatedAt: now,
            );
            await _syncService.saveVital(record);

            final sameType = [
              ...vitals.where((v) => v.type == record.type),
              record,
            ];
            final insight = VitalTrendEvaluator.evaluate(sameType);
            vitalSummary = VitalLoggedSummary(
              type: record.type,
              value: record.value,
              secondaryValue: record.secondaryValue,
              unit: record.unit,
              deltaNote: insight?.guidanceNote ?? parsedVital.deltaNote,
              isConcerning:
                  parsedVital.isConcerning || (insight?.isElevated ?? false),
            );
            trace.add(
              AgentTraceEntry(
                toolName: 'update_vital_reading',
                title: 'Logged Vital & Checked Trend Baseline',
                inputSummary:
                    '${record.type} = ${vitalSummary.formattedReading}',
                outputSummary: insight?.deltaLabel ?? 'Saved to Sehat File',
                durationMs: 4,
                status: vitalSummary.isConcerning ? 'warning' : 'ok',
              ),
            );
          }
        }

        // Attach real open nearby clinics via Tool 9 (`find_nearby_care`) when Care Navigation triggers.
        CareNavigationData? careNav;
        if (data['careNavigation'] is Map) {
          final parsedCare = CareNavigationData.fromMap(
            _asStringMap(data['careNavigation']),
          );
          final tPlaces = DateTime.now().millisecondsSinceEpoch;
          final nearby = await _placesService.findNearbyCare(
            facilityType: 'clinic hospital',
            specialistKeyword: parsedCare.specialistType,
            city: cityFallback,
            openNow: true,
            isOnline: true,
          );
          careNav = parsedCare.copyWith(
            nearbyPlaces: nearby.places,
            placesSource: nearby.source,
          );
          trace.add(
            AgentTraceEntry(
              toolName: 'find_nearby_care',
              title: 'Nearby Open Care Finder (Google Places)',
              inputSummary: '${parsedCare.specialistType} · $cityFallback',
              outputSummary:
                  '${nearby.places.length} open option(s) via ${nearby.source}',
              durationMs: DateTime.now().millisecondsSinceEpoch - tPlaces,
              status: 'ok',
            ),
          );
        }

        if (trace.isEmpty) {
          trace.add(
            AgentTraceEntry(
              toolName: 'sehat_assistant_gemini',
              title: 'Vertex AI Gemini 3.8 Flash',
              inputSummary: 'Profile: ${profile.name}',
              outputSummary: 'Localized clinical guidance generated',
              durationMs: DateTime.now().millisecondsSinceEpoch - tStart,
              status: 'ok',
            ),
          );
        }

        return AssistantMessage(
          id: msgId,
          role: 'model',
          text: (data['reply'] ?? '').toString(),
          timestamp: now,
          isEmergency: data['isEmergency'] == true,
          offTopicDeclined: data['offTopicDeclined'] == true,
          engineMode: 'cloud_gemini',
          vitalLogged: vitalSummary,
          careNavigation: careNav,
          trace: trace,
          memorySavedNotice: memorySavedNotice,
          pendingMemoryConsent: pendingMemoryConsent,
        );
      } catch (e) {
        debugPrint('Cloud Sehat Assistant failed: $e');
      }
    }

    // 2. Clean Internet-Required Response (no offline AI model)
    final offlineNotice = switch (languageCode) {
      'ur' =>
        'Hecwa AI کو انٹرنیٹ کنکشن کی ضرورت ہے۔ براہ کرم Wi-Fi یا موبائل ڈیٹا آن کر کے دوبارہ کوشش کریں۔',
      'ur-Latn' =>
        'Hecwa AI ke liye internet connection zaroori hai. Please Wi-Fi ya mobile data connect kar ke dobara try karein.',
      'ps' =>
        'Hecwa AI انټرنېټ اتصال ته اړتیا لري. مهرباني وکړئ Wi-Fi یا موبایل ډېټا فعاله کړئ او بیا هڅه وکړئ.',
      'hi' =>
        'Hecwa AI के लिए इंटरनेट कनेक्शन आवश्यक है। कृपया Wi-Fi या मोबाइल डेटा कनेक्ट करके फिर से प्रयास करें।',
      _ =>
        'Hecwa AI requires an internet connection. Please connect to Wi-Fi or mobile data and try again.',
    };
    return AssistantMessage(
      id: msgId,
      role: 'model',
      text: offlineNotice,
      timestamp: now,
      engineMode: 'cloud_gemini',
      memorySavedNotice: memorySavedNotice,
      pendingMemoryConsent: pendingMemoryConsent,
    );
  }

  /// Direct Firebase AI Logic (`FirebaseAI.googleAI()`) path.
  /// Works 24/7 on BOTH the free Gemini Developer API tier and paid credit
  /// windows, powered by On-Device Hybrid Health RAG + Native Multi-Step
  /// Function Calling (`HecwaAgentToolkit`).
  Future<AssistantMessage?> _tryDirectFirebaseAi({
    required String msgId,
    required int now,
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<AssistantMessage> history,
    required List<MedicationRecord> activeMeds,
    required List<DoseLogRecord> doseLogs,
    required List<VitalRecord> vitals,
    required List<HealthMemoryRecord> memories,
    String? memorySavedNotice,
    HealthMemoryRecord? pendingMemoryConsent,
    required String cityFallback,
  }) async {
    if (Firebase.apps.isEmpty) return null;
    final tStart = DateTime.now().millisecondsSinceEpoch;
    final today = DateTime.now();
    final todaySlots = TrackerAnalytics.buildSlotsForDate(
      medications: activeMeds,
      logs: doseLogs,
      date: today,
    );
    final scheduleText = todaySlots.isEmpty
        ? 'No active medicines scheduled.'
        : todaySlots
              .map(
                (s) =>
                    '${s.time} (${s.periodLabel}): ${s.medication.brand} (${s.medication.salt} ${s.medication.strength}, ${s.medication.withFood.replaceAll('_', ' ')}) [${s.status}]',
              )
              .join('; ');

    final rag = await _ragEngine.retrieve(
      query: message,
      profile: profile,
      preloadedMeds: activeMeds,
      preloadedLogs: doseLogs,
      preloadedVitals: vitals,
      preloadedMemories: memories,
      maxChars: 1900,
    );

    final languageName = switch (languageCode) {
      'ur' => 'Urdu (اردو script)',
      'ur-Latn' => 'Roman Urdu (everyday Pakistani style)',
      'ps' => 'Pashto (پښتو script)',
      'hi' => 'Hindi (हिन्दी script)',
      _ => 'English',
    };

    final systemInstruction = '''
You are Hecwa, an intelligent, caring, action-taking family health agent (Gemini/ChatGPT quality) for Pakistani households.
Reply strictly in $languageName unless the user clearly writes in another language.

Retrieved Health Knowledge & Family Context (On-Device RAG):
${rag.promptContext}
Today's Medicine Schedule: $scheduleText

Core Agent Behavior & Clinical Helpfulness Rules:
1. NEVER re-introduce yourself ("I am Hecwa...") when answering questions or during ongoing conversation. Jump straight into solving the user's request in the very first sentence.
2. Give REAL, practical, step-by-step help for every health question (headache, fever, acidity, cold/cough, body ache, sleep, stress, diet, nutrition, vitals, labs, fitness, family care). Do NOT brush off everyday symptoms like a mild headache with just "go see a doctor."
3. When the user asks to suggest a medicine or asks for relief:
   - FIRST call `check_and_suggest_otc` to check their allergies, active medicines, drug interactions, conditions, and age.
   - Give practical home-care steps AND share safe, commonly used OTC options (generic + common Pakistani brand names) tailored to their profile, explicitly flagging anything to avoid (e.g., NSAIDs if gastric/BP/kidney/NSAID allergy/age 65+).
   - For prescription-only drugs (antibiotics, steroids, BP/diabetes prescription changes), clearly explain why a doctor must prescribe them while still giving immediate safe relief steps.
   - End with ONE very short line: "Confirm with your doctor or pharmacist whether this suits you."
4. YOU ARE AN AGENT — ALWAYS USE YOUR TOOLS TO ACT ON THE APP:
   - User asks to suggest foods based on their info -> call `suggest_foods_for_profile` (set `saveToHome: true` if they want it saved or have none saved yet).
   - User asks to add/save a food into Recommended Food -> call `add_recommended_food` immediately and confirm it is live on their Home screen.
   - User asks to remove a food -> call `remove_recommended_food`.
   - User asks to add a medicine reminder, mark a dose taken/skipped, log BP/sugar/temp/weight, update age/conditions/allergies, or save/recall health memories -> call the matching tool immediately.
5. Keep replies crisp, warm, and easy to scan on a phone (concise sentences or "• " bullet points, NO `#` headings or `**` markdown clutter).
6. Politely decline clearly non-health topics (cricket, coding, politics, movies) in one short sentence.
7. Only escalate to Emergency Room immediately for true red-flag emergencies (chest pain, trouble breathing, stroke signs, fainting, heavy bleeding, sudden worst thunderclap headache).
''';

    // Log any vital reading mentioned in chat immediately to SQLite + Firestore sync.
    final vitalFromText = await _tryLogVitalFromMessage(
      message: message,
      profile: profile,
      existingVitals: vitals,
      now: now,
    );
    final promptMessage = vitalFromText != null
        ? '$message\n[System note: Vital ${vitalFromText.type} = ${vitalFromText.formattedReading} was already saved to Sehat File. Baseline note: ${vitalFromText.deltaNote}. Do NOT call log_vital_reading again for this reading.]'
        : message;

    final baseContents = <Content>[
      for (final turn in history
          .where((m) => !m.isEmergency && m.text.trim().isNotEmpty)
          .toList()
          .reversed
          .take(6)
          .toList()
          .reversed)
        turn.isUser
            ? Content.text(turn.text)
            : Content.model([TextPart(turn.text)]),
      Content.text(promptMessage),
    ];

    final candidates = <({String name, GenerationConfig config, Duration timeout, bool withTools})>[
      (
        name: 'gemini-3.5-flash-lite',
        config: GenerationConfig(temperature: 0.35, maxOutputTokens: 650),
        timeout: const Duration(seconds: 14),
        withTools: true,
      ),
      (
        name: 'gemini-3.8-flash',
        config: GenerationConfig(temperature: 0.35, maxOutputTokens: 650),
        timeout: const Duration(seconds: 14),
        withTools: true,
      ),
      (
        name: 'gemini-4-neon',
        config: GenerationConfig(temperature: 0.35, maxOutputTokens: 650),
        timeout: const Duration(seconds: 14),
        withTools: true,
      ),
      (
        name: 'gemini-3.5-flash-lite',
        config: GenerationConfig(temperature: 0.35, maxOutputTokens: 600),
        timeout: const Duration(seconds: 12),
        withTools: false,
      ),
    ];

    String? replyText;
    String? usedModel;
    final executedTools = <AgentToolExecutionResult>[];
    VitalLoggedSummary? effectiveVital = vitalFromText;

    for (final candidate in candidates) {
      try {
        final model = FirebaseAI.googleAI().generativeModel(
          model: candidate.name,
          systemInstruction: Content.system(systemInstruction),
          generationConfig: candidate.config,
          tools: candidate.withTools ? HecwaAgentToolkit.geminiTools : null,
        );
        final conversation = List<Content>.from(baseContents);
        var response = await model.generateContent(conversation).timeout(
          candidate.timeout,
        );

        // Multi-step agentic tool-calling loop (up to 3 hops per user turn).
        for (var hop = 0; hop < 3 && response.functionCalls.isNotEmpty; hop++) {
          final calls = response.functionCalls.toList();
          final modelContent = response.candidates.isNotEmpty
              ? response.candidates.first.content
              : Content.model(calls);
          conversation.add(modelContent);

          final fnResponses = <FunctionResponse>[];
          for (final call in calls) {
            final toolResult = await _toolkit.executeTool(
              name: call.name,
              args: call.args,
              activeProfile: profile,
              languageCode: languageCode,
            );
            executedTools.add(toolResult);
            if (toolResult.vitalLogged != null) {
              effectiveVital = toolResult.vitalLogged;
            }
            fnResponses.add(
              FunctionResponse(
                call.name,
                toolResult.responseMap,
                id: call.id,
              ),
            );
          }
          conversation.add(Content.functionResponses(fnResponses));
          response = await model.generateContent(conversation).timeout(
            candidate.timeout,
          );
        }

        final text = (response.text ?? '').trim();
        if (text.isNotEmpty) {
          replyText = text;
          usedModel = candidate.name;
          break;
        }
        if (executedTools.isNotEmpty) {
          replyText = executedTools.map((t) => t.humanSummary).join('\n\n');
          usedModel = candidate.name;
          break;
        }
      } catch (e) {
        debugPrint(
          'FirebaseAI.googleAI(${candidate.name}, tools=${candidate.withTools}) skipped: $e',
        );
      }
    }

    if (replyText == null || usedModel == null) return null;

    final trace = <AgentTraceEntry>[
      AgentTraceEntry(
        toolName: 'firebase_ai_google_ai',
        title: 'Hecwa Agent ($usedModel · On-Device RAG)',
        inputSummary:
            'RAG sources: ${rag.sourcesUsed.join(', ')} · ${executedTools.length} tool(s) called',
        outputSummary: 'Personalized agent response generated',
        durationMs: DateTime.now().millisecondsSinceEpoch - tStart,
        status: 'ok',
      ),
      for (final t in executedTools)
        AgentTraceEntry(
          toolName: t.toolName,
          title: 'Agent Action · ${t.actionBadge ?? t.toolName}',
          inputSummary: 'Executed on local SQLite + Firestore sync',
          outputSummary: t.humanSummary.length > 100
              ? '${t.humanSummary.substring(0, 100)}…'
              : t.humanSummary,
          durationMs: 6,
          status: t.ok ? 'ok' : 'warning',
        ),
    ];

    if (effectiveVital != null && executedTools.every((t) => t.vitalLogged == null)) {
      trace.add(
        AgentTraceEntry(
          toolName: 'update_vital_reading',
          title: 'Logged Vital & Synced to Sehat File',
          inputSummary:
              '${effectiveVital.type} = ${effectiveVital.formattedReading}',
          outputSummary: effectiveVital.deltaNote,
          durationMs: 4,
          status: effectiveVital.isConcerning ? 'warning' : 'ok',
        ),
      );
    }

    final actionBadges = [
      if (memorySavedNotice != null && memorySavedNotice.isNotEmpty)
        memorySavedNotice,
      for (final t in executedTools)
        if (t.actionBadge != null && t.actionBadge!.isNotEmpty) t.actionBadge!,
    ];
    final combinedNotice = actionBadges.isEmpty
        ? null
        : actionBadges.join(' · ');

    // Attach Care Navigation card ONLY when user asks for a clinic/specialist or reports persistent/severe care need.
    CareNavigationData? careNav = _maybeBuildCareNav(
      message: message,
      profile: profile,
      activeMeds: activeMeds,
      cityFallback: cityFallback,
    );
    if (careNav != null) {
      final tPlaces = DateTime.now().millisecondsSinceEpoch;
      final nearby = await _placesService.findNearbyCare(
        facilityType: 'clinic hospital',
        specialistKeyword: careNav.specialistType,
        city: cityFallback,
        openNow: true,
        isOnline: true,
      );
      careNav = careNav.copyWith(
        nearbyPlaces: nearby.places,
        placesSource: nearby.source,
      );
      trace.add(
        AgentTraceEntry(
          toolName: 'find_nearby_care',
          title: 'Nearby Open Care Finder',
          inputSummary: '${careNav.specialistType} · $cityFallback',
          outputSummary:
              '${nearby.places.length} option(s) via ${nearby.source}',
          durationMs: DateTime.now().millisecondsSinceEpoch - tPlaces,
          status: 'ok',
        ),
      );
    }

    return AssistantMessage(
      id: msgId,
      role: 'model',
      text: replyText,
      timestamp: now,
      engineMode: 'cloud_gemini',
      vitalLogged: effectiveVital,
      careNavigation: careNav,
      trace: trace,
      memorySavedNotice: combinedNotice,
      pendingMemoryConsent: pendingMemoryConsent,
      mutatedProfiles: executedTools.any((t) => t.mutatedProfiles),
      mutatedMedications: executedTools.any((t) => t.mutatedMedications),
      mutatedDoses: executedTools.any((t) => t.mutatedDoses),
    );
  }

  Future<VitalLoggedSummary?> _tryLogVitalFromMessage({
    required String message,
    required FamilyProfile profile,
    required List<VitalRecord> existingVitals,
    required int now,
  }) async {
    final lower = message.toLowerCase();

    // Match BP reading e.g. "bp 148/92" or "blood pressure 150/95"
    final bpMatch = RegExp(
      r'(?:bp|blood\s*pressure|فشار|بلڈ\s*پریشر)[^\d]{0,20}(8\d|9\d|1\d{2}|2[0-4]\d)\s*/\s*(4\d|5\d|6\d|7\d|8\d|9\d|1[0-4]\d)',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(message);
    if (bpMatch != null) {
      final sys = double.tryParse(bpMatch.group(1)!);
      final dia = double.tryParse(bpMatch.group(2)!);
      if (sys != null && dia != null) {
        final rec = VitalRecord(
          id: HecwaId.prefixed('vital_off'),
          profileId: profile.id,
          type: 'bp',
          value: sys,
          secondaryValue: dia,
          unit: 'mmHg',
          source: 'chat',
          note: 'Logged via Hecwa Assistant',
          takenAt: now,
          updatedAt: now,
        );
        await _syncService.saveVital(rec);
        final insight = VitalTrendEvaluator.evaluate([
          ...existingVitals.where((v) => v.type == 'bp'),
          rec,
        ]);
        return VitalLoggedSummary(
          type: 'bp',
          value: sys,
          secondaryValue: dia,
          unit: 'mmHg',
          deltaNote: insight?.guidanceNote ?? 'Saved to Sehat File.',
          isConcerning: insight?.isElevated ?? (sys >= 140 || dia >= 90),
        );
      }
    }

    // Match Sugar reading e.g. "sugar jumped from 142 to 195" -> picks LAST reading (195)
    if (lower.contains('sugar') ||
        lower.contains('glucose') ||
        lower.contains('شوگر')) {
      final nums = RegExp(r'\b([5-9]\d|[1-4]\d{2}|5[0-4]\d)\b')
          .allMatches(message)
          .map((m) => double.tryParse(m.group(0)!))
          .whereType<double>()
          .toList();
      if (nums.isNotEmpty) {
        final latestVal = nums.last;
        final rec = VitalRecord(
          id: HecwaId.prefixed('vital_off'),
          profileId: profile.id,
          type: 'sugar',
          value: latestVal,
          unit: 'mg/dL',
          source: 'chat',
          note: 'Logged via Hecwa Assistant',
          takenAt: now,
          updatedAt: now,
        );
        await _syncService.saveVital(rec);
        final insight = VitalTrendEvaluator.evaluate([
          ...existingVitals.where((v) => v.type == 'sugar'),
          rec,
        ]);
        return VitalLoggedSummary(
          type: 'sugar',
          value: latestVal,
          unit: 'mg/dL',
          deltaNote: insight?.guidanceNote ?? 'Saved to Sehat File.',
          isConcerning: insight?.isElevated ?? (latestVal >= 160),
        );
      }
    }
    return null;
  }

  CareNavigationData? _maybeBuildCareNav({
    required String message,
    required FamilyProfile profile,
    required List<MedicationRecord> activeMeds,
    required String cityFallback,
  }) {
    final lower = message.toLowerCase();
    // Only attach a clinic/specialist referral card when the user explicitly
    // asks for a doctor/clinic/specialist OR describes persistent/multi-day/severe
    // symptoms — NEVER hijack everyday mild headaches or OTC questions.
    final asksForDoctorOrClinic = RegExp(
      r'\b(clinic|hospital|specialist|doctor|near\s+me|nearby|appointment|which\s+doctor)\b',
    ).hasMatch(lower);
    final isPersistentOrSevere = RegExp(
      r'\b(\d+\s*days?|weeks?|persistent|severe|worsening|unbearable|chronic|not\s+going\s+away)\b',
    ).hasMatch(lower);
    if (!asksForDoctorOrClinic && !isPersistentOrSevere) return null;

    String? specialist;
    List<String> labs = const [];

    if (lower.contains('back pain') ||
        lower.contains('joint') ||
        lower.contains('knee') ||
        lower.contains('kamar')) {
      specialist = 'Orthopedic Specialist / General Physician';
      labs = const [
        'Vitamin D',
        'CBC',
        'Serum Calcium / ESR (discuss with doctor)',
      ];
    } else if (lower.contains('stomach') ||
        lower.contains('acid') ||
        lower.contains('gastric') ||
        lower.contains('pet mein dard')) {
      specialist = 'Gastroenterologist / General Physician';
      labs = const [
        'LFT',
        'H. Pylori test',
        'Abdominal Ultrasound (if advised)',
      ];
    } else if (asksForDoctorOrClinic ||
        lower.contains('pain') ||
        lower.contains('fever') ||
        lower.contains('headache') ||
        lower.contains('dard')) {
      specialist = 'General Physician (Internal Medicine)';
      labs = const ['CBC', 'Fasting Blood Sugar', 'Routine Checkup'];
    }

    if (specialist == null) return null;

    final fallbackPlaces = PlacesService.buildMapsFallback(
      facilityType: 'clinic hospital',
      specialistKeyword: specialist.split('/').first.trim(),
      city: cityFallback,
    );
    final medsStr = activeMeds.isEmpty
        ? 'None'
        : activeMeds
              .map((m) => '${m.brand} (${m.salt} ${m.strength})')
              .join(', ');
    final handover =
        'Patient: ${profile.name} (${profile.age}y, ${profile.gender})\n'
        'Conditions: ${profile.conditions.isEmpty ? 'None' : profile.conditions.join(', ')}\n'
        'Allergies: ${profile.allergies.isEmpty ? 'None' : profile.allergies.join(', ')}\n'
        'Active Meds: $medsStr\n'
        'Reported Concern: ${message.trim()}';

    return CareNavigationData(
      specialistType: specialist,
      discussionLabs: labs,
      nearbyQuery: fallbackPlaces.query,
      doctorHandoverEn: handover,
      nearbyPlaces: fallbackPlaces.places,
      placesSource: fallbackPlaces.source,
    );
  }
}

Map<String, dynamic> _asStringMap(dynamic raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}

final aiAgentRouterProvider = Provider<AiAgentRouter>((ref) {
  return AiAgentRouter(
    localDb: ref.watch(localDbProvider),
    syncService: ref.watch(syncServiceProvider),
    placesService: ref.watch(placesServiceProvider),
  );
});
