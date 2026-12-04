import 'dart:async';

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
import 'assistant_app_action.dart';
import 'assistant_models.dart';
import 'assistant_reading_review.dart';
import 'general_health_answer.dart';
import 'health_memory_engine.dart';
import 'scan_analysis_models.dart';

/// Online Hecwa AI Assistant Router.
/// - Layer 0 (<1ms): Deterministic Emergency Red-Flag Gate & Health Topic Guard.
/// Ordinary online health answers and verified public lookups go through Firebase.
class AiAgentRouter {
  AiAgentRouter({
    required LocalDbRepository localDb,
    required HecwaSyncService syncService,
    required PlacesService placesService,
    FirebaseFunctions? functions,
    Future<dynamic> Function(Map<String, dynamic>)? chatRequest,
    Future<String?> Function(String, String)? generalAnswerRequest,
  }) : this._(
         localDb,
         syncService,
         placesService,
         functions,
         chatRequest,
         generalAnswerRequest ?? requestGeneralHealthAnswer,
       );

  AiAgentRouter._(
    this._localDb,
    this._syncService,
    this._placesService,
    this._functionsOverride,
    this._chatRequest,
    this._generalAnswerRequest,
  );

  final LocalDbRepository _localDb;
  final HecwaSyncService _syncService;
  final PlacesService _placesService;
  final FirebaseFunctions? _functionsOverride;
  final Future<dynamic> Function(Map<String, dynamic>)? _chatRequest;
  final Future<String?> Function(String, String) _generalAnswerRequest;

  FirebaseFunctions get _functions =>
      _functionsOverride ??
      FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<AssistantMessage> sendMessage({
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<AssistantMessage> history,
    required bool isOnline,
    Future<bool> Function(String title, String details)? confirmChange,
    String cityFallback = 'Islamabad Pakistan',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final msgId = HecwaId.prefixed('msg');
    final isPublicLookup = isExplicitAssistantLookup(message);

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

    final facilityLookup = PakistanCareLookup.tryParse(
      message,
      defaultCity: '',
    );
    if (facilityLookup != null) {
      final directory = await _placesService.lookupPakistanCare(
        facilityLookup,
        isOnline: isOnline,
      );
      final isListed = directory.source == 'google_places_v1';
      return AssistantMessage(
        id: msgId,
        role: 'model',
        text: _careDirectoryIntro(languageCode, isListed),
        timestamp: now,
        careNavigation: CareNavigationData(
          specialistType: facilityLookup.city.isEmpty
              ? 'Hospitals and clinics in Pakistan'
              : 'Hospitals and clinics in ${facilityLookup.city}',
          nearbyQuery: directory.query,
          nearbyPlaces: directory.places,
          placesSource: directory.source,
          directoryLookup: true,
        ),
      );
    }

    // A greeting uses the same online AI path, not a canned reply.
    final greeting = HealthTopicGuard.isGreeting(message);
    final needsProfile = !isPublicLookup && !greeting;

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

    // Public lookup sends no family context or history in its payload and never
    // runs memory extraction. Offline records and reminders are separate.
    final localContext = isOnline && needsProfile
        ? await Future.wait([
            _localDb.getMedications(profileId),
            _localDb.getVitals(profileId),
          ])
        : null;
    final activeMeds = (localContext?[0] as List<MedicationRecord>? ?? const [])
        .where((m) => m.active)
        .take(20);
    final vitals = localContext?[1] as List<VitalRecord>? ?? const [];
    final extraction = needsProfile
        ? HealthMemoryEngine.extract(message, profile: profile)
        : null;
    var effectiveProfile = profile;
    String? memorySavedNotice;
    HealthMemoryRecord? pendingMemoryConsent;

    if (extraction?.ageUpdate != null &&
        await (confirmChange?.call(
              'Update profile age?',
              '${profile.name} · ${extraction!.ageUpdate!.newAge}',
            ) ??
            Future.value(false))) {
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

    if (extraction != null &&
        extraction.autoSaveMemories.isNotEmpty &&
        await (confirmChange?.call(
              'Save to health memory?',
              '${profile.name} · ${extraction.autoSaveMemories.map((m) => m.topic).join(', ')}',
            ) ??
            Future.value(false))) {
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
      var receivedAnswer = false;
      try {
        final tStart = DateTime.now().millisecondsSinceEpoch;
        final payload = <String, dynamic>{
          'message': message,
          if (needsProfile) 'profileId': profileId,
          'language': languageCode,
          // Latest four turns keep the prompt small and relevant, lowering
          // response latency and token cost without losing conversation flow.
          if (needsProfile)
            'history': history
                .where((m) => !m.isEmergency)
                .toList()
                .reversed
                .take(4)
                .toList()
                .reversed
                .map((m) => {'role': m.role, 'text': m.text})
                .toList(),
          if (needsProfile)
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
            },
        };
        final data = _asStringMap(
          _chatRequest != null
              ? await _chatRequest(payload)
              : (await _functions
                        .httpsCallable(
                          'sehatAssistantChat',
                          options: HttpsCallableOptions(
                            timeout: const Duration(seconds: 14),
                          ),
                        )
                        .call<dynamic>(payload))
                    .data,
        );
        final reply = data['reply'];
        if (reply is! String ||
            reply.trim().isEmpty ||
            (greeting && data['offTopicDeclined'] == true)) {
          throw const FormatException('No applicable assistant reply');
        }
        receivedAnswer = true;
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
        if (needsProfile && data['vitalLogged'] is Map) {
          final parsedVital = VitalLoggedSummary.fromMap(
            _asStringMap(data['vitalLogged']),
          );
          if (matchesExplicitAssistantReading(message, parsedVital) &&
              await (confirmChange?.call(
                    'Save this reading?',
                    '${profile.name} · ${parsedVital.formattedReading}',
                  ) ??
                  Future.value(false))) {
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
            final insight = record.unit != 'mmol/L'
                ? VitalTrendEvaluator.evaluate(sameType)
                : null;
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
        if (needsProfile && data['careNavigation'] is Map) {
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
              title: 'Hecwa online assistant',
              inputSummary: 'Language: $languageCode',
              outputSummary: 'Localized clinical guidance generated',
              durationMs: DateTime.now().millisecondsSinceEpoch - tStart,
              status: 'ok',
            ),
          );
        }

        final appAction =
            needsProfile &&
                data['isEmergency'] != true &&
                data['offTopicDeclined'] != true &&
                data['vitalLogged'] == null
            ? AssistantAppAction.fromModel(
                data['appAction'],
                currentUserMessage: message,
              )
            : null;
        final safeReply = switch ((
          resultStatus,
          needsProfile && data['vitalLogged'] is Map,
          appAction,
        )) {
          (AssistantSearchStatus.unverified, _, _) => assistantUnverifiedLookup(
            languageCode,
          ),
          (_, true, _) => assistantReadingResult(
            languageCode,
            vitalSummary != null,
          ),
          (_, _, AssistantAppAction()) => assistantReviewOffer(languageCode),
          _ => reply,
        };
        return AssistantMessage(
          id: msgId,
          role: 'model',
          text: safeReply,
          searchSources: sources,
          searchStatus: resultStatus,
          timestamp: now,
          isEmergency: data['isEmergency'] == true,
          offTopicDeclined: data['offTopicDeclined'] == true,
          engineMode: 'cloud_gemini',
          vitalLogged: vitalSummary,
          appAction: appAction,
          careNavigation: careNav,
          trace: trace,
          memorySavedNotice: memorySavedNotice,
          pendingMemoryConsent: pendingMemoryConsent,
        );
      } catch (error) {
        final code = error is FirebaseFunctionsException
            ? error.code
            : error.runtimeType.toString();
        debugPrint('Cloud Sehat Assistant failed: $code');
        if (!receivedAnswer &&
            !isPublicLookup &&
            _canRetryWithGeneralAnswer(error) &&
            isGeneralHealthFallbackAllowed(message)) {
          try {
            final fallback = (await _generalAnswerRequest(
              message,
              languageCode,
            ).timeout(const Duration(seconds: 10)))?.trim();
            if (fallback != null && fallback.isNotEmpty) {
              return AssistantMessage(
                id: msgId,
                role: 'model',
                text: fallback,
                timestamp: now,
                memorySavedNotice: memorySavedNotice,
                pendingMemoryConsent: pendingMemoryConsent,
                trace: const [
                  AgentTraceEntry(
                    toolName: 'sehat_general_online_fallback',
                    title: 'General online answer',
                    inputSummary: 'Current turn only',
                    outputSummary: 'No web search or profile tools',
                    durationMs: 0,
                    status: 'warning',
                  ),
                ],
              );
            }
          } catch (fallbackError) {
            debugPrint(
              'General health AI unavailable: ${generalHealthFailureCode(fallbackError)}',
            );
          }
        }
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

String _careDirectoryIntro(
  String language,
  bool hasListings,
) => switch (language) {
  'ur' =>
    hasListings
        ? 'یہ Google Maps کی فہرست ہے۔ جانے سے پہلے اوقات اور دستیابی کی تصدیق کریں۔'
        : 'یہاں تصدیق شدہ تفصیلات دستیاب نہیں۔ تازہ معلومات کے لیے Google Maps کھولیں۔',
  'ur-Latn' =>
    hasListings
        ? 'Yeh Google Maps ki listings hain. Jane se pehle timings aur availability confirm kar lein.'
        : 'Yahan verified details nahi mil sakin. Taza maloomat ke liye Google Maps kholain.',
  'ps' =>
    hasListings
        ? 'دا د Google Maps پایلې دي. له تګ مخکې وختونه او موجودیت تایید کړئ.'
        : 'دلته کره معلومات ونه موندل شول. تازه معلومات په Google Maps کې وګورئ.',
  'pa' =>
    hasListings
        ? 'ایہ Google Maps دے نتیجے نیں۔ جان توں پہلاں اوقات پکے کر لو۔'
        : 'ایتھے پکی معلومات نہیں لبھیاں۔ تازہ معلومات لئی Google Maps کھولو۔',
  'sd' =>
    hasListings
        ? 'هي Google Maps جا نتيجا آهن. وڃڻ کان اڳ وقت ۽ دستيابي جي تصديق ڪريو.'
        : 'هتي تصديق ٿيل ڄاڻ نه ملي. تازي ڄاڻ لاءِ Google Maps کوليو.',
  'hi' =>
    hasListings
        ? 'ये Google Maps की लिस्टिंग हैं। जाने से पहले समय और उपलब्धता की पुष्टि करें।'
        : 'यहाँ सत्यापित जानकारी नहीं मिली। ताज़ा जानकारी के लिए Google Maps खोलें।',
  _ =>
    hasListings
        ? 'Check Google Maps for current listings, and confirm hours and services before you go.'
        : 'I couldn’t verify the details in Hecwa. Open Google Maps for current listings.',
};

bool _canRetryWithGeneralAnswer(Object error) =>
    error is TimeoutException ||
    error is FormatException ||
    (error is FirebaseFunctionsException &&
        const {
          'internal',
          'unknown',
          'unavailable',
          'deadline-exceeded',
          'not-found',
          'failed-precondition',
          'unauthenticated',
        }.contains(error.code));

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
