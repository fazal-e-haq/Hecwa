import 'package:cloud_functions/cloud_functions.dart';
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
import 'hecwa_agent_toolkit.dart' show hecwaHealthRagProvider;
import 'hecwa_health_rag.dart';
import 'local_intent_router.dart' show allowsAssistantAction, needsSelfProfile;
import 'scan_analysis_models.dart';

/// Online Hecwa AI Assistant Router.
/// - Layer 0 (<1ms): Deterministic Emergency Red-Flag Gate & Health Topic Guard.
/// Ordinary online health answers and verified public lookups go through Firebase.
class AiAgentRouter {
  // General questions are allowed before a family member is added. This
  // sentinel is never used as a database key or sent with profile data.
  static const generalChat = FamilyProfile(
    id: 'hecwa_general_chat',
    name: '',
    relation: '',
    age: 0,
    gender: '',
    preferredLanguage: 'en',
    updatedAt: 0,
  );

  AiAgentRouter({
    required LocalDbRepository localDb,
    required HecwaSyncService syncService,
    required PlacesService placesService,
    FirebaseFunctions? functions,
    Future<dynamic> Function(Map<String, dynamic>)? chatRequest,
    HecwaHealthRagEngine? localRag,
  }) : this._(
         localDb,
         syncService,
         placesService,
         functions,
         chatRequest,
         localRag,
       );

  AiAgentRouter._(
    this._localDb,
    this._syncService,
    this._placesService,
    this._functionsOverride,
    this._chatRequest,
    this._localRag,
  );

  final LocalDbRepository _localDb;
  final HecwaSyncService _syncService;
  final PlacesService _placesService;
  final FirebaseFunctions? _functionsOverride;
  final Future<dynamic> Function(Map<String, dynamic>)? _chatRequest;
  final HecwaHealthRagEngine? _localRag;

  static final _personalRecordRequest = RegExp(
    r'\b(my|mine|me|our|us|family|saved|recorded|previous|last|latest|today|report|scan|prescription|medication|allergies|conditions|vitals|tracker|history)\b|میرا|میری|ہمارا|میرے|میری\s+رپورٹ|मेरा|मेरी|हमारा',
    caseSensitive: false,
    unicode: true,
  );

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
    final isPublicLookup = isExplicitAssistantLookup(message);

    // 0. Deterministic Emergency Red-Flag Gate (< 1 ms)
    if (EmergencyRedFlagGate.isEmergency(message)) {
      // Never delay the urgent reply for a GPS prompt or network call.
      final erCare = PlacesService.buildMapsFallback(
        facilityType: 'Emergency Room',
        city: '',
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
              'pa' => 'جی! میں تہاڈی کی مدد کر سکدا واں؟',
              'sd' => 'جي! مان توهان جي ڪهڙي مدد ڪري سگهان ٿو؟',
              _ => 'Hi! What can I help you with?',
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
    if (!isPublicLookup && HealthTopicGuard.isClearlyOffTopic(message)) {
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
    final hasProfile = profileId != generalChat.id;
    final mayUpdate =
        hasProfile &&
        allowsAssistantAction(message) &&
        !needsSelfProfile(message, profile);

    // Public lookup sends no family context or history in its payload and never
    // runs memory extraction. Offline records and reminders are separate.
    final localContext = hasProfile && isOnline && !isPublicLookup
        ? await Future.wait([
            _localDb.getMedications(profileId),
            _localDb.getVitals(profileId),
          ])
        : null;
    final activeMeds = (localContext?[0] as List<MedicationRecord>? ?? const [])
        .where(
          (m) =>
              m.active &&
              m.startDate <= now &&
              (m.endDate == null || m.endDate! >= now),
        )
        .take(20);
    final vitals = localContext?[1] as List<VitalRecord>? ?? const [];
    String? localHealthSummary;
    if (hasProfile &&
        isOnline &&
        !isPublicLookup &&
        _localRag != null &&
        _personalRecordRequest.hasMatch(message)) {
      try {
        localHealthSummary = (await _localRag.retrieve(
          query: message,
          profile: profile,
          preloadedMeds: localContext?[0] as List<MedicationRecord>?,
          preloadedVitals: vitals,
          maxChars: 2200,
        )).promptContext;
      } catch (_) {
        // A local read failure should not prevent a general health answer.
      }
    }
    final extraction =
        mayUpdate &&
            profile.relation.trim().toLowerCase() == 'self' &&
            !_refersToSomeoneElse.hasMatch(message)
        ? HealthMemoryEngine.extract(message, profile: profile)
        : null;
    var effectiveProfile = profile;
    String? memorySavedNotice;
    HealthMemoryRecord? pendingMemoryConsent;

    if (extraction?.ageUpdate != null) {
      final prevAge = extraction!.ageUpdate!.previousAge ?? profile.age;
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
      memorySavedNotice = 'Updated profile age to $newAge';
    }

    if (extraction != null && extraction.autoSaveMemories.isNotEmpty) {
      for (final mem in extraction.autoSaveMemories) {
        await _syncService.saveHealthMemory(mem);
      }
      final topics = extraction.autoSaveMemories
          .map((m) => '${m.topic} (${m.status})')
          .join(', ');
      memorySavedNotice = memorySavedNotice == null
          ? 'Saved to health memory: $topics'
          : '$memorySavedNotice · Saved: $topics';
    }

    if (extraction != null && extraction.consentRequiredMemories.isNotEmpty) {
      pendingMemoryConsent = extraction.consentRequiredMemories.first;
    }

    if (isOnline) {
      try {
        final tStart = DateTime.now().millisecondsSinceEpoch;
        final payload = <String, dynamic>{
          'message': message,
          if (!isPublicLookup) 'profileId': profileId,
          'language': languageCode,
          // Keep the last three exchanges, including urgent guidance so a
          // short follow-up still has the context of the previous answer.
          if (!isPublicLookup)
            'history': history.reversed
                .take(6)
                .toList()
                .reversed
                .map((m) => {'role': m.role, 'text': m.text})
                .toList(),
          if (hasProfile && !isPublicLookup)
            'fallbackProfileContext': {
              'profileId': profileId,
              'name': effectiveProfile.name,
              'relation': profile.relation,
              'age': effectiveProfile.age,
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
              if (localHealthSummary != null && localHealthSummary.isNotEmpty)
                'localHealthSummary': localHealthSummary,
            },
        };
        final data = _asStringMap(
          _chatRequest != null
              ? await _chatRequest(payload)
              : (await _functions
                        .httpsCallable(
                          'sehatAssistantChat',
                          options: HttpsCallableOptions(
                            timeout: const Duration(seconds: 20),
                          ),
                        )
                        .call<dynamic>(payload))
                    .data,
        );
        final reply = data['reply'];
        if (reply is! String || reply.trim().isEmpty) {
          throw const FormatException('Empty assistant reply');
        }
        final searchStatus = AssistantSearchStatus.fromWire(
          data['searchStatus'],
        );
        final sources = searchStatus == AssistantSearchStatus.grounded
            ? AssistantSource.parseList(data['sources'])
            : const <AssistantSource>[];
        final resultStatus =
            isPublicLookup &&
                sources.isEmpty &&
                searchStatus != AssistantSearchStatus.needsTopic
            ? AssistantSearchStatus.unverified
            : searchStatus;
        final trace = <AgentTraceEntry>[
          if (data['trace'] is List)
            ...(data['trace'] as List).whereType<Map>().map(
              (m) => AgentTraceEntry.fromMap(_asStringMap(m)),
            ),
        ];

        // Mirror any conversational vital update locally + compute baseline delta.
        VitalLoggedSummary? vitalSummary;
        if (mayUpdate && data['vitalLogged'] is Map) {
          final parsedVital = VitalLoggedSummary.fromMap(
            _asStringMap(data['vitalLogged']),
          );
          if (parsedVital.value.isFinite &&
              parsedVital.value > 0 &&
              const {
                'sugar',
                'cholesterol',
                'hba1c',
              }.contains(parsedVital.type)) {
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
              ...vitals.where(
                (v) => v.type == record.type && v.unit == record.unit,
              ),
              record,
            ];
            final insight = record.unit == 'mmol/L'
                ? null
                : VitalTrendEvaluator.evaluate(sameType);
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
        if (!isPublicLookup && data['careNavigation'] is Map) {
          final parsedCare = CareNavigationData.fromMap(
            _asStringMap(data['careNavigation']),
          );
          final tPlaces = DateTime.now().millisecondsSinceEpoch;
          final nearby = await _placesService
              .findNearbyCare(
                facilityType: 'clinic hospital',
                specialistKeyword: parsedCare.specialistType,
                city: cityFallback,
                openNow: true,
                isOnline: true,
              )
              .timeout(
                const Duration(seconds: 3),
                onTimeout: () => PlacesService.buildMapsFallback(
                  facilityType: 'clinic',
                  specialistKeyword: parsedCare.specialistType,
                  city: '',
                ),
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
              title: 'Hecwa online assistant',
              inputSummary: 'Language: $languageCode',
              outputSummary: 'Localized clinical guidance generated',
              durationMs: DateTime.now().millisecondsSinceEpoch - tStart,
              status: 'ok',
            ),
          );
        }

        return AssistantMessage(
          id: msgId,
          role: 'model',
          text: resultStatus == AssistantSearchStatus.unverified
              ? assistantUnverifiedLookup(languageCode)
              : reply,
          searchSources: sources,
          searchStatus: resultStatus,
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
      } catch (error) {
        debugPrint('Cloud Sehat Assistant failed: ${error.runtimeType}');
        return AssistantMessage(
          id: msgId,
          role: 'model',
          text: isPublicLookup
              ? assistantUnverifiedLookup(languageCode)
              : assistantUnavailable(languageCode),
          timestamp: now,
          searchStatus: isPublicLookup
              ? AssistantSearchStatus.unverified
              : null,
          memorySavedNotice: memorySavedNotice,
          pendingMemoryConsent: pendingMemoryConsent,
        );
      }
    }

    // 2. Clean Internet-Required Response (no offline AI model)
    final offlineNotice = switch (languageCode) {
      'ur' => 'Hecwa AI کو انٹرنیٹ کنکشن کی ضرورت ہے۔ براہ کرم Wi-Fi یا موبائل ڈیٹا آن کر کے دوبارہ کوشش کریں۔',
      'ur-Latn' => 'Hecwa AI ke liye internet connection zaroori hai. Please Wi-Fi ya mobile data connect kar ke dobara try karein.',
      'ps' => 'Hecwa AI انټرنېټ اتصال ته اړتیا لري. مهرباني وکړئ Wi-Fi یا موبایل ډېټا فعاله کړئ او بیا هڅه وکړئ.',
      'pa' => 'Hecwa AI لئی انٹرنیٹ چاہیدا اے۔ کنکشن چالو کرکے فیر کوشش کرو۔',
      'sd' => 'Hecwa AI لاءِ انٽرنيٽ ضروري آهي. ڪنيڪشن کولي ٻيهر ڪوشش ڪريو.',
      'hi' => 'Hecwa AI के लिए इंटरनेट कनेक्शन आवश्यक है। कृपया Wi-Fi या मोबाइल डेटा कनेक्ट करके फिर से प्रयास करें।',
      _ => 'Hecwa AI requires an internet connection. Please connect to Wi-Fi or mobile data and try again.',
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
}

// Automatic memories belong only to clear statements about the speaker.
// Family updates go through commands that identify the member explicitly.
final _refersToSomeoneElse = RegExp(
  r'\b(?:he|she|they|his|her|their|mother|father|ammi|abbu|mum|mom|dad|son|daughter|baby|child|sister|brother|wife|husband|friend|patient)\b|امی|والد|والدہ|بیٹا|بیٹی',
  caseSensitive: false,
);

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
    localRag: ref.watch(hecwaHealthRagProvider),
  );
});
