import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db_repository.dart';
import '../models/hecwa_models.dart';
import '../services/hecwa_sync_service.dart';
import '../services/places_service.dart';
import '../services/tracker_and_vital_analytics.dart';
import '../state/app_providers.dart';
import 'assistant_models.dart';
import 'local_gemma.dart';
import 'scan_analysis_models.dart';

/// Hybrid Online + Offline Sehat Assistant Router.
/// - Layer 0 (<1ms, always on): Deterministic 1122 Emergency Red-Flag Gate.
/// - Layer 1 (Online): Cloud Function v2 `sehatAssistantChat` (Vertex AI Gemini 3.8 Flash)
///   + live vital persistence/delta check + Google Places (`findNearbyCare`).
/// - Layer 2 (Offline Android / Fallback): On-device **Gemma 3 LiteRT-LM** (when downloaded)
///   augmented with SQLite profile/meds/doses/vitals + deterministic offline clinical guardrails.
class AiAgentRouter {
  AiAgentRouter({
    required LocalDbRepository localDb,
    required HecwaSyncService syncService,
    required PlacesService placesService,
    FirebaseFunctions? functions,
    Future<String?> Function({
      required String systemInstruction,
      required String userPrompt,
    })?
    localGemmaRunner,
  }) : this._(
         localDb,
         syncService,
         placesService,
         functions,
         localGemmaRunner,
       );

  AiAgentRouter._(
    this._localDb,
    this._syncService,
    this._placesService,
    this._functionsOverride,
    this._localGemmaRunner,
  );

  final LocalDbRepository _localDb;
  final HecwaSyncService _syncService;
  final PlacesService _placesService;
  final FirebaseFunctions? _functionsOverride;
  final Future<String?> Function({
    required String systemInstruction,
    required String userPrompt,
  })?
  _localGemmaRunner;

  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<AssistantMessage> sendMessage({
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<AssistantMessage> history,
    required bool isOnline,
    String cityFallback = 'Islamabad Pakistan',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgId = 'msg_${const Uuid().v4().substring(0, 8)}';

    // 0. Deterministic 1122 Emergency Red-Flag Gate (< 1 ms, works offline & online!)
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
        callNumber: '1122',
        engineMode: isOnline ? 'cloud_gemini' : 'offline_gemma',
        emergencyPlaces: erCare.places,
        trace: [
          const AgentTraceEntry(
            toolName: 'emergency_red_flag_gate',
            title: 'Emergency Red-Flag Gate Triggered',
            inputSummary: 'Critical symptom keyword detected',
            outputSummary: 'Immediate Rescue 1122 + nearest ER escalation',
            durationMs: 1,
            status: 'warning',
          ),
        ],
      );
    }

    // Load local family context from SQLite/Web cache for both cloud & offline paths.
    final activeMeds = (await _localDb.getMedications(profile.id))
        .where((m) => m.active)
        .toList();
    final doseLogs = await _localDb.getDoseLogs(profile.id);
    final vitals = await _localDb.getVitals(profile.id);

    // 1. Online Cloud Gemini 3.8 Flash path
    if (isOnline) {
      try {
        final tStart = DateTime.now().millisecondsSinceEpoch;
        final callable = _functions.httpsCallable(
          'sehatAssistantChat',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 90)),
        );

        final res = await callable.call<dynamic>({
          'message': message,
          'profileId': profile.id,
          'language': languageCode,
          'history': history
              .where((m) => !m.isEmergency)
              .take(6)
              .map((m) => {'role': m.role, 'text': m.text})
              .toList(),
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
        });

        final data = _asStringMap(res.data);
        final trace = <AgentTraceEntry>[
          if (data['trace'] is List)
            ...(data['trace'] as List)
                .whereType<Map>()
                .map((m) => AgentTraceEntry.fromMap(_asStringMap(m))),
        ];

        // Mirror any conversational vital update locally + compute baseline delta.
        VitalLoggedSummary? vitalSummary;
        if (data['vitalLogged'] is Map) {
          final parsedVital = VitalLoggedSummary.fromMap(
            _asStringMap(data['vitalLogged']),
          );
          if (parsedVital.value > 0) {
            final record = VitalRecord(
              id: 'vital_chat_${const Uuid().v4().substring(0, 8)}',
              profileId: profile.id,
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
                inputSummary: '${record.type} = ${vitalSummary.formattedReading}',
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
        );
      } catch (e) {
        debugPrint('Cloud Sehat Assistant failed — failing over to local engine: $e');
      }
    }

    // 2. Offline / Failover Path (Offline Gemma 3 LiteRT-LM + SQLite Clinical Engine)
    return _handleOfflineOrFallback(
      msgId: msgId,
      now: now,
      message: message,
      profile: profile,
      languageCode: languageCode,
      activeMeds: activeMeds,
      doseLogs: doseLogs,
      vitals: vitals,
      cityFallback: cityFallback,
      wasCloudFailover: isOnline,
    );
  }

  Future<AssistantMessage> _handleOfflineOrFallback({
    required String msgId,
    required int now,
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<MedicationRecord> activeMeds,
    required List<DoseLogRecord> doseLogs,
    required List<VitalRecord> vitals,
    required String cityFallback,
    required bool wasCloudFailover,
  }) async {
    final trace = <AgentTraceEntry>[];

    // 2a. Offline Health-Only Topic Guard
    if (HealthTopicGuard.isClearlyOffTopic(message)) {
      trace.add(
        const AgentTraceEntry(
          toolName: 'health_topic_guard',
          title: 'Health-Only Topic Guard',
          inputSummary: 'Non-health topic detected',
          outputSummary: 'Politely declined off-topic prompt',
          durationMs: 1,
          status: 'ok',
        ),
      );
      return AssistantMessage(
        id: msgId,
        role: 'model',
        text: HealthTopicGuard.localizedDeclineReply(languageCode),
        timestamp: now,
        offTopicDeclined: true,
        engineMode: 'offline_sqlite',
        trace: trace,
      );
    }

    // 2b. Check for offline conversational vital reading (e.g. "sugar jumped to 195" or "bp 150/95")
    final vitalFromText = await _tryLogOfflineVitalFromMessage(
      message: message,
      profile: profile,
      existingVitals: vitals,
      now: now,
    );
    if (vitalFromText != null) {
      trace.add(
        AgentTraceEntry(
          toolName: 'update_vital_reading',
          title: 'Offline SQLite Vital Log (Queued for Sync)',
          inputSummary:
              '${vitalFromText.type} = ${vitalFromText.formattedReading}',
          outputSummary: vitalFromText.deltaNote,
          durationMs: 3,
          status: vitalFromText.isConcerning ? 'warning' : 'ok',
        ),
      );
    }

    // 2c. Build concise SQLite clinical snapshot for Gemma 3 & deterministic responder
    final today = DateTime.now();
    final todaySlots = TrackerAnalytics.buildSlotsForDate(
      medications: activeMeds,
      logs: doseLogs,
      date: today,
    );
    final pendingSlots = todaySlots.where((s) => !s.isTaken && !s.isSkipped).toList();
    final firstName = profile.name.split(' ').first;

    // Build deterministic Care Navigation card if user mentions persistent pain/symptoms
    final CareNavigationData? offlineCareNav = _maybeBuildOfflineCareNav(
      message: message,
      profile: profile,
      activeMeds: activeMeds,
      cityFallback: cityFallback,
    );

    // 2d. Try On-Device Gemma 3 LiteRT-LM if downloaded & ready on Android!
    if (_localGemmaRunner != null) {
      final tGemma = DateTime.now().millisecondsSinceEpoch;
      final scheduleText = todaySlots.isEmpty
          ? 'No active medicines.'
          : todaySlots
                .map(
                  (s) =>
                      '${s.time} (${s.periodLabel}): ${s.medication.brand} ${s.medication.strength} [${s.status}]',
                )
                .join('; ');
      final latestVitalsText = vitals.take(4).map((v) {
        final reading = v.type == 'bp' && v.secondaryValue != null
            ? '${v.value.toInt()}/${v.secondaryValue!.toInt()} ${v.unit}'
            : '${v.value} ${v.unit}';
        return '${v.type}: $reading';
      }).join(', ');

      final sysPrompt = '''
You are Hecwa Offline Gemma, a compassionate Pakistani family health assistant running 100% locally on Android.
Profile: ${profile.name} (${profile.relation}, Age ${profile.age}), Allergies: ${profile.allergies.join(', ')}, Conditions: ${profile.conditions.join(', ')}.
Today's Schedule: $scheduleText
Recent Vitals: ${latestVitalsText.isEmpty ? 'None' : latestVitalsText}
STRICT RULES:
- NEVER diagnose diseases, prescribe new medicines, or alter doses.
- Answer concisely and warmly in language code "$languageCode".
- For emergencies advise calling Rescue 1122 immediately.
- Remind user to confirm clinical changes with a doctor or pharmacist.
''';

      final gemmaReply = await _localGemmaRunner(
        systemInstruction: sysPrompt,
        userPrompt: message,
      );

      if (gemmaReply != null && gemmaReply.isNotEmpty) {
        trace.insert(
          0,
          AgentTraceEntry(
            toolName: 'local_gemma_litertlm',
            title: 'On-Device Gemma 3 (LiteRT-LM Offline)',
            inputSummary:
                'Injected ${todaySlots.length} doses & ${vitals.length} vitals from SQLite',
            outputSummary: 'Generated locally with zero internet',
            durationMs: DateTime.now().millisecondsSinceEpoch - tGemma,
            status: 'ok',
          ),
        );
        return AssistantMessage(
          id: msgId,
          role: 'model',
          text: gemmaReply,
          timestamp: now,
          engineMode: 'offline_gemma',
          vitalLogged: vitalFromText,
          careNavigation: offlineCareNav,
          trace: trace,
        );
      }
    }

    // 2e. Deterministic Offline SQLite Clinical Responder (100% reliable even before Gemma download)
    final lower = message.toLowerCase();
    String reply;

    if (vitalFromText != null) {
      reply =
          'Saved $firstName\'s ${vitalFromText.type.toUpperCase()} reading (${vitalFromText.formattedReading}) locally to Sehat File. ${vitalFromText.deltaNote}';
    } else if (lower.contains('dose') ||
        lower.contains('next') ||
        lower.contains('medicine') ||
        lower.contains('dawai') ||
        lower.contains('khurak') ||
        lower.contains('دوائی') ||
        lower.contains('خوراک')) {
      if (pendingSlots.isNotEmpty) {
        final next = pendingSlots.first;
        final remainingList = pendingSlots
            .take(3)
            .map(
              (s) =>
                  '• ${s.time} (${s.periodLabel}): ${s.medication.brand} ${s.medication.strength} (${s.medication.withFood.replaceAll('_', ' ')})',
            )
            .join('\n');
        reply =
            '$firstName\'s next pending dose is ${next.medication.brand} ${next.medication.strength} at ${next.time} (${next.periodLabel}).\n\nRemaining today:\n$remainingList';
      } else if (todaySlots.isNotEmpty) {
        reply =
            'All ${todaySlots.length} scheduled doses for $firstName today are already marked complete! Great adherence.';
      } else {
        reply =
            'No active medications are scheduled for $firstName yet. Scan a parchi to draft and confirm Subah, Dopahar & Raat reminders.';
      }
      trace.add(
        AgentTraceEntry(
          toolName: 'get_today_doses',
          title: 'Local SQLite Dose Lookup',
          inputSummary: 'profileId=${profile.id}',
          outputSummary:
              '${pendingSlots.length} pending / ${todaySlots.length} total doses today',
          durationMs: 2,
          status: 'ok',
        ),
      );
    } else if (offlineCareNav != null) {
      reply =
          'For these symptoms, consider consulting a ${offlineCareNav.specialistType} (not a diagnosis). I prepared possible tests to discuss, a Google Maps search for open clinics, and an English handover note for the doctor below. Please confirm with your doctor or pharmacist.';
      trace.add(
        AgentTraceEntry(
          toolName: 'offline_care_navigation',
          title: 'Offline Symptom Care Navigation',
          inputSummary: 'Specialist: ${offlineCareNav.specialistType}',
          outputSummary: 'Prepared Doctor Handover Note & Maps link',
          durationMs: 2,
          status: 'ok',
        ),
      );
    } else {
      final medNames = activeMeds.map((m) => '${m.brand} (${m.salt})').join(', ');
      final allergyText =
          profile.allergies.isEmpty ? 'None recorded' : profile.allergies.join(', ');
      reply = wasCloudFailover
          ? 'Cloud Gemini is temporarily unavailable (check GCP Billing / Vertex AI API on hecwa-ai), so I checked $firstName\'s local Sehat File.\n\n• Active medicines: ${medNames.isEmpty ? 'None' : medNames}\n• Known allergies: $allergyText\n• Pending doses today: ${pendingSlots.length}\n\nYou can also ask about the next dose, log BP/sugar readings (e.g. "sugar 195"), or download Offline Gemma 3 in Profile Settings.'
          : 'Running offline from $firstName\'s local SQLite vault.\n\n• Active medicines: ${medNames.isEmpty ? 'None' : medNames}\n• Known allergies: $allergyText\n• Pending doses today: ${pendingSlots.length}\n\nFor full conversational AI offline, download Gemma 3 270M in Profile Settings.';
      trace.add(
        AgentTraceEntry(
          toolName: 'get_profile_context',
          title: 'Local SQLite Family Context',
          inputSummary: 'profileId=${profile.id}',
          outputSummary:
              '${activeMeds.length} active meds · ${pendingSlots.length} pending doses',
          durationMs: 2,
          status: 'ok',
        ),
      );
    }

    return AssistantMessage(
      id: msgId,
      role: 'model',
      text: reply,
      timestamp: now,
      engineMode: 'offline_sqlite',
      vitalLogged: vitalFromText,
      careNavigation: offlineCareNav,
      trace: trace,
    );
  }

  Future<VitalLoggedSummary?> _tryLogOfflineVitalFromMessage({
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
          id: 'vital_off_${const Uuid().v4().substring(0, 8)}',
          profileId: profile.id,
          type: 'bp',
          value: sys,
          secondaryValue: dia,
          unit: 'mmHg',
          source: 'chat',
          note: 'Logged via Sehat Assistant',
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
          id: 'vital_off_${const Uuid().v4().substring(0, 8)}',
          profileId: profile.id,
          type: 'sugar',
          value: latestVal,
          unit: 'mg/dL',
          source: 'chat',
          note: 'Logged via Sehat Assistant',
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

  CareNavigationData? _maybeBuildOfflineCareNav({
    required String message,
    required FamilyProfile profile,
    required List<MedicationRecord> activeMeds,
    required String cityFallback,
  }) {
    final lower = message.toLowerCase();
    String? specialist;
    List<String> labs = const [];

    if (lower.contains('back pain') ||
        lower.contains('joint') ||
        lower.contains('knee') ||
        lower.contains('kamar')) {
      specialist = 'Orthopedic Specialist / General Physician';
      labs = const ['Vitamin D', 'CBC', 'Serum Calcium / ESR (discuss with doctor)'];
    } else if (lower.contains('stomach') ||
        lower.contains('acid') ||
        lower.contains('gastric') ||
        lower.contains('pet mein dard')) {
      specialist = 'Gastroenterologist / General Physician';
      labs = const ['LFT', 'H. Pylori test', 'Abdominal Ultrasound (if advised)'];
    } else if (lower.contains('clinic') ||
        lower.contains('specialist') ||
        lower.contains('doctor') ||
        lower.contains('pain') ||
        lower.contains('fever') ||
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
        : activeMeds.map((m) => '${m.brand} (${m.salt} ${m.strength})').join(', ');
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
    localGemmaRunner: ({required systemInstruction, required userPrompt}) => ref
        .read(localGemmaProvider.notifier)
        .runOfflineInference(
          systemInstruction: systemInstruction,
          userPrompt: userPrompt,
        ),
  );
});
