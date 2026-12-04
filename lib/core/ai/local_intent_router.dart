import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../database/local_db_repository.dart';
import '../localization/hecwa_l10n.dart';
import '../models/diet_guide_models.dart';
import '../models/hecwa_models.dart';
import '../services/hecwa_sync_service.dart';
import '../services/notification_service.dart';
import '../services/tracker_and_vital_analytics.dart';
import '../state/app_providers.dart';
import '../utils/hecwa_id.dart';
import 'assistant_models.dart';
import 'health_memory_engine.dart';
import 'hecwa_agent_toolkit.dart';
import 'scan_analysis_models.dart';

typedef AssistantChangeConfirmation = Future<bool> Function(
  String title,
  String details,
);

/// Result returned when Tier 1 (On-Device Local Intent & Vault Router) handles
/// a user prompt locally in <15ms without touching Online Cloud APIs.
class LocalIntentOutcome {
  const LocalIntentOutcome({
    required this.title,
    required this.reply,
    required this.toolName,
    required this.traceSummary,
    required this.durationMs,
    this.vitalLogged,
    this.mutatedVitals = false,
    this.mutatedDoses = false,
    this.mutatedProfiles = false,
  });

  final String title;
  final String reply;
  final String toolName;
  final String traceSummary;
  final int durationMs;
  final VitalLoggedSummary? vitalLogged;
  final bool mutatedVitals;
  final bool mutatedDoses;
  final bool mutatedProfiles;

  AssistantMessage toAssistantMessage() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return AssistantMessage(
      id: HecwaId.prefixed('loc'),
      role: 'model',
      text: reply,
      timestamp: now,
      engineMode: 'local_instant',
      vitalLogged: vitalLogged,
      trace: [
        AgentTraceEntry(
          toolName: toolName,
          title: 'On-Device Local Router · $title',
          inputSummary: 'Tier 1 Instant Edge Execution (0 cloud calls)',
          outputSummary: traceSummary,
          durationMs: durationMs < 1 ? 1 : durationMs,
          status: (vitalLogged?.isConcerning ?? false) ? 'warning' : 'ok',
        ),
      ],
    );
  }
}

/// Tier 1 On-Device Intent & Health-Vault Router.
///
/// Runs BEFORE Online Gemini and Offline Gemma so small app controls and exact
/// SQLite family lookups (theme, schedules, family counts, Ammi's food updates,
/// dose logging, vital logging, profile switching) execute in <15ms, 100%
/// offline, with zero hallucinations and zero cloud quota usage.
///
/// Returns `null` for open-ended medical reasoning so Tier 3 (Online Gemini) or
/// Tier 2 (Offline Gemma 3) handles deeper clinical conversations.
class LocalIntentRouter {
  LocalIntentRouter({
    required this.localDb,
    required this.syncService,
    Future<List<({String title, String body})>> Function(String profileId)?
    pendingRemindersLoader,
    HecwaAgentToolkit? agentToolkit,
  }) : _pendingRemindersLoader =
           pendingRemindersLoader ??
           HecwaNotificationService.instance.pendingReminders,
       _toolkit =
           agentToolkit ??
           HecwaAgentToolkit(localDb: localDb, syncService: syncService);

  final LocalDbRepository localDb;
  final HecwaSyncService syncService;
  final Future<List<({String title, String body})>> Function(String profileId)
  _pendingRemindersLoader;
  final HecwaAgentToolkit _toolkit;

  Future<LocalIntentOutcome?> tryExecute({
    required String rawMessage,
    required FamilyProfile? activeProfile,
    required bool currentlyDark,
    String languageCode = 'en',
    Future<void> Function(ThemeMode mode)? onSetTheme,
    Future<void> Function()? onToggleTheme,
    void Function(HecwaLanguage language)? onSetAssistantLanguage,
    void Function(String profileId)? onSelectProfile,
    AssistantChangeConfirmation? confirmChange,
  }) async {
    final text = rawMessage.trim();
    if (text.isEmpty) return null;

    // Never intercept life-threatening emergency phrases — Layer 0 Red-Flag Gate owns them.
    if (EmergencyRedFlagGate.isEmergency(text)) return null;

    final sw = Stopwatch()..start();
    final lower = text.toLowerCase();
    final lang = _resolveEffectiveLang(text, languageCode);

    // Negated or conditional requests are not permission to change records.
    // Keep such turns in general chat instead of extracting a write from them.
    final authorize =
        RegExp(
          r"\b(?:do not|don't|never|what if|could i|should i|can i)\b|نہ کرو|مت کرو|مه کوه",
          caseSensitive: false,
          unicode: true,
        ).hasMatch(text)
        ? null
        : confirmChange;

    // 1. Theme Controls (Dark / Light / Toggle)
    if (onSetTheme != null || onToggleTheme != null) {
      if (RegExp(
        r'\b(dark\s*mode|night\s*mode|dark\s*theme|switch\s+to\s+dark|enable\s+dark|turn\s+on\s+dark|(?:change|set|switch|make)\s+(?:my\s+|the\s+)?(?:app\s+)?theme\s+to\s+dark|theme\s+to\s+dark)\b|ڈارک\s*موڈ|تاریک\s*تھیم',
        unicode: true,
      ).hasMatch(lower)) {
        await onSetTheme?.call(ThemeMode.dark);
        return LocalIntentOutcome(
          title: 'Dark Mode Enabled',
          reply: _tr(
            lang,
            en: 'Switched to Hecwa\'s deep emerald dark theme.',
            ur: 'ہیکوا کا ڈارک موڈ آن کر دیا گیا ہے۔',
            urLatn: 'Hecwa ka Dark Mode on kar diya gaya hai.',
            ps: 'د هیکوا ډارک موډ فعال شو.',
            hi: 'हेक्वा का डार्क मोड चालू कर दिया गया है।',
          ),
          toolName: 'local_theme_control',
          traceSummary: 'ThemeMode.dark applied on-device',
          durationMs: sw.elapsedMilliseconds,
        );
      }
      if (RegExp(
        r'\b(light\s*mode|day\s*mode|light\s*theme|switch\s+to\s+light|enable\s+light|turn\s+on\s+light|(?:change|set|switch|make)\s+(?:my\s+|the\s+)?(?:app\s+)?theme\s+to\s+light|theme\s+to\s+light)\b|لائٹ\s*موڈ|روشن\s*تھیم',
        unicode: true,
      ).hasMatch(lower)) {
        await onSetTheme?.call(ThemeMode.light);
        return LocalIntentOutcome(
          title: 'Light Mode Enabled',
          reply: _tr(
            lang,
            en: 'Switched to Hecwa\'s clinical light theme.',
            ur: 'ہیکوا کا لائٹ موڈ آن کر دیا گیا ہے۔',
            urLatn: 'Hecwa ka Light Mode on kar diya gaya hai.',
            ps: 'د هیکوا لایټ موډ فعال شو.',
            hi: 'हेक्वा का लाइट मोड चालू कर दिया गया है।',
          ),
          toolName: 'local_theme_control',
          traceSummary: 'ThemeMode.light applied on-device',
          durationMs: sw.elapsedMilliseconds,
        );
      }
      if (RegExp(
        r'\b(change\s*(?:the\s*)?theme|switch\s*(?:the\s*)?theme|toggle\s*(?:the\s*)?theme|flip\s*theme)\b|تھیم\s*بدل',
        unicode: true,
      ).hasMatch(lower)) {
        if (onToggleTheme != null) {
          await onToggleTheme();
        } else {
          await onSetTheme?.call(
            currentlyDark ? ThemeMode.light : ThemeMode.dark,
          );
        }
        final nextTitle = currentlyDark
            ? 'Light Mode Enabled'
            : 'Dark Mode Enabled';
        return LocalIntentOutcome(
          title: nextTitle,
          reply: currentlyDark
              ? _tr(
                  lang,
                  en: 'Switched to Light Mode.',
                  ur: 'لائٹ موڈ آن کر دیا گیا ہے۔',
                  urLatn: 'Light Mode on kar diya gaya hai.',
                  ps: 'لایټ موډ فعال شو.',
                  hi: 'लाइट मोड चालू कर दिया गया है।',
                )
              : _tr(
                  lang,
                  en: 'Switched to Dark Mode.',
                  ur: 'ڈارک موڈ آن کر دیا گیا ہے۔',
                  urLatn: 'Dark Mode on kar diya gaya hai.',
                  ps: 'ډارک موډ فعال شو.',
                  hi: 'डार्क मोड चालू कर दिया गया है।',
                ),
          toolName: 'local_theme_control',
          traceSummary: nextTitle,
          durationMs: sw.elapsedMilliseconds,
        );
      }
    }

    // 2. AI Assistant Language Switch (strictly AI replies/voice; app chrome stays English)
    if (onSetAssistantLanguage != null &&
        text.split(RegExp(r'\s+')).length <= 7) {
      final targetLang = _matchAssistantLanguageCommand(lower);
      if (targetLang != null) {
        onSetAssistantLanguage(targetLang);
        return LocalIntentOutcome(
          title: 'AI Language: ${targetLang.englishName}',
          reply: _tr(
            targetLang.code,
            en: 'Switched Hecwa AI replies and voice to English. App menus stay in English.',
            ur: 'ہیکوا AI کے جوابات اور آواز اب اردو میں سیٹ کر دی گئی ہے۔ ایپ کا مینو انگلش میں رہے گا۔',
            urLatn: 'Hecwa AI ke jawab aur awaaz ab Roman Urdu mein set ho gayi hai. App menus English mein rahenge.',
            ps: 'د هیکوا AI ځوابونه او غږ اوس پښتو ته بدل شول. د اپلیکیشن مینو به په انګلیسي وي.',
            hi: 'हेक्वा AI के जवाब और आवाज़ अब हिन्दी में सेट कर दिए गए हैं। ऐप मेन्यू इंग्लिश में रहेंगे।',
          ),
          toolName: 'local_language_control',
          traceSummary: 'AI language → ${targetLang.code}',
          durationMs: sw.elapsedMilliseconds,
        );
      }
    }

    // 3. Family Member Count & List Lookup (exact SQLite rows, zero hallucination)
    if (_isFamilyCountOrListQuery(lower)) {
      final profiles = await _loadAllProfiles(activeProfile);
      if (profiles.isEmpty) {
        return LocalIntentOutcome(
          title: 'No Family Profiles Yet',
          reply: _tr(
            lang,
            en: 'You haven\'t added any family profiles yet. Add one from the Profile tab.',
            ur: 'ابھی کوئی فیملی پروفائل شامل نہیں کی گئی۔ پروفائل ٹیب سے نیا فرد شامل کریں۔',
            urLatn: 'Abhi koi family profile add nahi hui. Profile tab se naya member add karein.',
            ps: 'تر اوسه هیڅ کورنۍ پروفایل نه دی اضافه شوی. د پروفایل ټب څخه یې اضافه کړئ.',
            hi: 'अभी कोई फैमिली प्रोफ़ाइल नहीं जोड़ी गई है। प्रोफ़ाइल टैब से जोड़ें।',
          ),
          toolName: 'local_family_lookup',
          traceSummary: '0 profiles in SQLite',
          durationMs: sw.elapsedMilliseconds,
        );
      }
      final countWord = profiles.length == 1 ? 'person' : 'people';
      final lines = profiles
          .map((p) {
            final isActive = activeProfile != null && p.id == activeProfile.id;
            final tag = isActive ? ' · Active' : '';
            return '• ${p.name} (${p.relation}, ${p.age}y)$tag';
          })
          .join('\n');
      return LocalIntentOutcome(
        title: 'Family Profiles (${profiles.length})',
        reply: _tr(
          lang,
          en: 'There are ${profiles.length} $countWord saved in Hecwa:\n$lines',
          ur: 'ہیکوا میں کل ${profiles.length} افراد محفوظ ہیں:\n$lines',
          urLatn: 'Hecwa mein kul ${profiles.length} log saved hain:\n$lines',
          ps: 'په هیکوا کې ټول ${profiles.length} کسان خوندي دي:\n$lines',
          hi: 'हेक्वा में कुल ${profiles.length} लोग सेव हैं:\n$lines',
        ),
        toolName: 'local_family_lookup',
        traceSummary: '${profiles.length} profile(s) read from local vault',
        durationMs: sw.elapsedMilliseconds,
      );
    }

    // 3b. Active Profile Identity Lookup (e.g. "hello what's my name", "who am I", "what is my age")
    if (activeProfile != null && _isSelfIdentityQuery(lower)) {
      final hasAge = activeProfile.age > 0;
      final asksAgeOnly =
          RegExp(
            r'\b(age|old|umar)\b|عمر|उम्र',
            unicode: true,
          ).hasMatch(lower) &&
          !RegExp(
            r'\b(name|who\s+am\s+i|naam)\b|نام|نوم|नाम',
            unicode: true,
          ).hasMatch(lower);
      final name = activeProfile.name.trim();
      final rel = activeProfile.relation.trim();
      final detailsEn = hasAge
          ? '$name ($rel, Age ${activeProfile.age})'
          : '$name ($rel)';
      final reply = asksAgeOnly && hasAge
          ? _tr(
              lang,
              en: 'Your saved profile age for $name is ${activeProfile.age} years.',
              ur: '$name کی محفوظ شدہ عمر ${activeProfile.age} سال ہے۔',
              urLatn: '$name ki saved umar ${activeProfile.age} saal hai.',
              ps: 'د $name خوندي شوی عمر ${activeProfile.age} کاله دی.',
              hi: '$name की सेव की गई उम्र ${activeProfile.age} वर्ष है।',
            )
          : _tr(
              lang,
              en: 'Your active profile is $detailsEn. How can I help with your medicines, reports, or health today?',
              ur: 'آپ کی فعال پروفائل $name ہے${hasAge ? ' (عمر ${activeProfile.age} سال)' : ''}۔ آج دوائیوں، رپورٹ یا صحت کے بارے میں کیسے مدد کروں؟',
              urLatn:
                  'Aapki active profile $name hai${hasAge ? ' (Umar ${activeProfile.age} saal)' : ''}. Aaj dawaiyon, report ya sehat ke baare mein kaise madad karoon?',
              ps: 'ستاسو فعال پروفایل $name دی${hasAge ? ' (${activeProfile.age} کلن)' : ''}. نن د درملو، راپور یا روغتیا په اړه څنګه مرسته کولی شم؟',
              hi: 'आपकी सक्रिय प्रोफ़ाइल $name है${hasAge ? ' (उम्र ${activeProfile.age} वर्ष)' : ''}। आज दवाइयों, रिपोर्ट या सेहत में कैसे मदद करूँ?',
            );
      return LocalIntentOutcome(
        title: 'Active Profile: $name',
        reply: reply,
        toolName: 'local_profile_identity',
        traceSummary:
            'Active profile ${activeProfile.id} read from local vault',
        durationMs: sw.elapsedMilliseconds,
      );
    }

    // 4. Switch Active Family Profile by Name/Relation
    if (onSelectProfile != null &&
        RegExp(
          r'\b(switch\s+(?:profile\s+)?to|select\s+(?:profile\s+)?|change\s+profile\s+to|open\s+profile)\b',
        ).hasMatch(lower)) {
      final profiles = await _loadAllProfiles(activeProfile);
      final matched = _findMentionedProfile(lower, profiles);
      if (matched != null) {
        onSelectProfile(matched.id);
        return LocalIntentOutcome(
          title: 'Switched to ${matched.name}',
          reply: _tr(
            lang,
            en: 'Active profile is now ${matched.name} (${matched.relation}, ${matched.age}y).',
            ur: 'اب فعال پروفائل ${matched.name} (${matched.relation}، ${matched.age} سال) ہے۔',
            urLatn:
                'Ab active profile ${matched.name} (${matched.relation}, ${matched.age}y) hai.',
            ps: 'اوس فعال پروفایل ${matched.name} (${matched.relation}، ${matched.age} کلن) دی.',
            hi: 'अब सक्रिय प्रोफ़ाइल ${matched.name} (${matched.relation}, ${matched.age} वर्ष) है।',
          ),
          toolName: 'local_profile_switch',
          traceSummary: 'activeProfileId → ${matched.id}',
          durationMs: sw.elapsedMilliseconds,
          mutatedProfiles: true,
        );
      }
    }

    // 4b. Validated Profile Age Update (e.g. "My age was 55, but now I am 56.")
    if (activeProfile != null) {
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      final ageUpdate = HealthMemoryEngine.extractAgeUpdate(text, target);
      if (ageUpdate != null) {
        if (!await _approved(
          authorize,
          'Update profile age?',
          '${target.name} · ${ageUpdate.newAge}',
        )) {
          return _notChanged(lang, sw);
        }
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final updatedProfile = target.copyWith(
          age: ageUpdate.newAge,
          updatedAt: nowMs,
          isSynced: false,
        );
        await syncService.saveProfile(updatedProfile);
        final firstName = target.name.split(' ').first;
        final prevAge = ageUpdate.previousAge ?? target.age;
        await syncService.saveHealthMemory(
          HealthMemoryRecord(
            id: HecwaId.prefixed('mem'),
            profileId: target.id,
            category: 'profile_update',
            topic: 'age',
            summary:
                'Updated $firstName\'s age from $prevAge to ${ageUpdate.newAge}.',
            status: 'updated',
            recordedDate: HealthMemoryEngine.formatIsoDate(DateTime.now()),
            isSensitive: false,
            userConfirmed: true,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
        return LocalIntentOutcome(
          title: 'Updated Profile Age',
          reply: _tr(
            lang,
            en: 'Updated $firstName\'s age from $prevAge to ${ageUpdate.newAge} in your profile and saved it to health memory.',
            ur: '$firstName کی عمر $prevAge سے تبدیل کر کے ${ageUpdate.newAge} سال محفوظ کر دی گئی ہے۔',
            urLatn:
                '$firstName ki umar $prevAge se update kar ke ${ageUpdate.newAge} saal save kar di gayi hai.',
            ps: 'د $firstName عمر له $prevAge څخه ${ageUpdate.newAge} ته تازه او خوندي شو.',
            hi: '$firstName की उम्र $prevAge से अपडेट करके ${ageUpdate.newAge} वर्ष सेव कर दी गई है।',
          ),
          toolName: 'local_profile_age_update',
          traceSummary:
              'age $prevAge → ${ageUpdate.newAge} saved locally & queued for sync',
          durationMs: sw.elapsedMilliseconds,
          mutatedProfiles: true,
        );
      }
    }

    // 4c. Smart Memory Recall (e.g. "What did I tell you about my headache last week?")
    if (activeProfile != null && HealthMemoryEngine.isMemoryRecallQuery(text)) {
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      final allMemories = await localDb.getHealthMemories(target.id);
      final matches = HealthMemoryEngine.retrieveRelevant(text, allMemories);
      final reply = HealthMemoryEngine.buildRecallReply(
        query: text,
        profile: target,
        matches: matches,
        languageCode: lang,
      );
      return LocalIntentOutcome(
        title: 'Health Memory Recall',
        reply: reply,
        toolName: 'local_memory_recall',
        traceSummary:
            '${matches.length} matching memory item(s) retrieved from SQLite',
        durationMs: sw.elapsedMilliseconds,
      );
    }

    // 4d. Validated Previous Vital Readings History Lookup
    //     (e.g. "Show me my previous blood pressure readings." / "Show sugar history")
    final vitalHistoryOutcome = await _tryVitalHistoryLookup(
      lower: lower,
      activeProfile: activeProfile,
      lang: lang,
      sw: sw,
    );
    if (vitalHistoryOutcome != null) return vitalHistoryOutcome;

    // 5. Direct Vital Logging (BP or explicit sugar log command)
    final bpResult = await _tryLogBp(
      text: text,
      lower: lower,
      activeProfile: activeProfile,
      lang: lang,
      sw: sw,
      confirmChange: authorize,
    );
    if (bpResult != null) return bpResult;

    final sugarResult = await _tryLogSugar(
      text: text,
      lower: lower,
      activeProfile: activeProfile,
      lang: lang,
      sw: sw,
      confirmChange: authorize,
    );
    if (sugarResult != null) return sugarResult;

    // 6. Mark Next Dose Taken / Skipped (supports named profile e.g. "mark Ammi dose taken")
    final doseAction = await _tryDoseAction(
      lower: lower,
      activeProfile: activeProfile,
      lang: lang,
      sw: sw,
      confirmChange: authorize,
    );
    if (doseAction != null) return doseAction;

    // 7. Live Medicine Notification / Reminder Status Check (e.g. "did you notify Ammi for medicine?")
    if (_isNotificationStatusQuery(lower)) {
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      if (target != null) {
        return _buildNotificationStatusOutcome(target, lang, sw);
      }
    }

    // 8a. Add / Remove Recommended Food directly on Home (works 100% offline & online!)
    if (activeProfile != null) {
      final addFoodOut = await _tryAddOrRemoveRecommendedFood(
        text: text,
        lower: lower,
        activeProfile: activeProfile,
        lang: lang,
        sw: sw,
        confirmChange: authorize,
      );
      if (addFoodOut != null) return addFoodOut;

      final profileHealthOut = await _tryUpdateAllergyOrConditionCommand(
        text: text,
        lower: lower,
        activeProfile: activeProfile,
        lang: lang,
        sw: sw,
        confirmChange: authorize,
      );
      if (profileHealthOut != null) return profileHealthOut;
    }

    // 8b. Personalized Food / Fruit Suggestions & Saved Guide Lookup
    //     (e.g. "suggest me food based on my information" or "what food did you recommend to Ammi?")
    if (_isFoodUpdateQuery(lower)) {
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      if (target != null) {
        return _buildFoodUpdateOutcome(target, lower, lang, sw, authorize);
      }
    }

    // 9. Today's Schedule / Next Dose / Low Stock Lookup (e.g. "tell me Ammi schedules")
    if (_isScheduleOrDoseLookupQuery(lower)) {
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      if (target != null) {
        return _buildScheduleOutcome(target, lang, sw);
      }
    }

    return null;
  }

  Future<bool> _approved(
    AssistantChangeConfirmation? confirm,
    String title,
    String details,
  ) async => confirm != null && await confirm(title, details);

  LocalIntentOutcome _notChanged(String lang, Stopwatch sw) =>
      LocalIntentOutcome(
        title: 'No changes made',
        reply: switch (lang) {
          'ur' => 'کوئی تبدیلی محفوظ نہیں کی گئی۔',
          'ur-Latn' => 'Koi tabdeeli save nahi hui.',
          'ps' => 'هېڅ بدلون نه دی ثبت شوی.',
          'pa' => 'کوئی تبدیلی محفوظ نہیں ہوئی۔',
          'sd' => 'ڪا به تبديلي محفوظ نه ٿي.',
          'hi' => 'कोई बदलाव सेव नहीं हुआ।',
          _ => 'No changes were saved.',
        },
        toolName: 'local_action_not_confirmed',
        traceSummary: 'No write',
        durationMs: sw.elapsedMilliseconds,
      );

  /// Auto-detects script when user types in Urdu/Pashto/Hindi directly, otherwise
  /// honors the user's selected AI Assistant language.
  String _resolveEffectiveLang(String text, String preferredCode) {
    if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) return 'hi';
    if (RegExp(r'[ټډړږښګڼځڅېۍ]').hasMatch(text)) return 'ps';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) {
      return const {'ps', 'pa', 'sd', 'ur'}.contains(preferredCode)
          ? preferredCode
          : 'ur';
    }
    return preferredCode;
  }

  String _tr(
    String lang, {
    required String en,
    required String ur,
    required String urLatn,
    required String ps,
    required String hi,
  }) => switch (lang) {
    'ur' => ur,
    'ur-Latn' => urLatn,
    'ps' => ps,
    'hi' => hi,
    _ => en,
  };

  Future<List<FamilyProfile>> _loadAllProfiles(
    FamilyProfile? activeProfile,
  ) async {
    try {
      final rows = await localDb.getProfiles();
      if (rows.isNotEmpty) return rows;
    } catch (_) {}
    return activeProfile != null ? [activeProfile] : const [];
  }

  FamilyProfile? _findMentionedProfile(
    String lower,
    List<FamilyProfile> profiles,
  ) {
    if (profiles.isEmpty) return null;

    // Direct name or first-name token match first (most accurate)
    for (final p in profiles) {
      final full = p.name.toLowerCase().trim();
      if (full.length >= 2 && lower.contains(full)) return p;
      final tokens = full
          .replaceAll(RegExp(r'[()]+'), ' ')
          .split(RegExp(r'\s+'))
          .where((t) => t.length >= 3);
      for (final token in tokens) {
        if (RegExp('\\b${RegExp.escape(token)}\\b').hasMatch(lower)) {
          return p;
        }
      }
    }

    // Common Pakistani family relation aliases
    const relationAliases = <String, List<String>>{
      'mother': ['ammi', 'ami', 'mama', 'mom', 'mother', 'walida', 'امی'],
      'father': [
        'abu',
        'abbu',
        'abba',
        'papa',
        'dad',
        'father',
        'walid',
        'ابو',
      ],
      'brother': ['bhai', 'brother'],
      'sister': ['baji', 'api', 'sister'],
      'wife': ['wife', 'begum'],
      'husband': ['husband'],
      'self': ['myself', 'my own'],
    };

    for (final p in profiles) {
      final rel = p.relation.toLowerCase().trim();
      if (rel.length >= 3 &&
          RegExp('\\b${RegExp.escape(rel)}\\b').hasMatch(lower)) {
        return p;
      }
      for (final entry in relationAliases.entries) {
        if (rel.contains(entry.key) &&
            entry.value.any(
              (alias) =>
                  RegExp('\\b${RegExp.escape(alias)}\\b').hasMatch(lower) ||
                  lower.contains(alias),
            )) {
          return p;
        }
      }
    }
    return null;
  }

  HecwaLanguage? _matchAssistantLanguageCommand(String lower) {
    final hasIntentVerb = RegExp(
      r'\b(language|speak|talk|reply|switch|change|use|set)\b',
    ).hasMatch(lower);
    if (!hasIntentVerb) return null;
    if (lower.contains('roman urdu') || lower.contains('roman')) {
      return HecwaLanguage.romanUrdu;
    }
    if (lower.contains('urdu') || lower.contains('اردو')) {
      return HecwaLanguage.urdu;
    }
    if (lower.contains('pashto') ||
        lower.contains('pushto') ||
        lower.contains('پښتو')) {
      return HecwaLanguage.pashto;
    }
    if (lower.contains('punjabi') || lower.contains('پنجابی')) {
      return HecwaLanguage.punjabi;
    }
    if (lower.contains('sindhi') || lower.contains('سنڌي')) {
      return HecwaLanguage.sindhi;
    }
    if (lower.contains('hindi') || lower.contains('हिन्दी')) {
      return HecwaLanguage.hindi;
    }
    if (lower.contains('english')) {
      return HecwaLanguage.english;
    }
    return null;
  }

  bool _isFamilyCountOrListQuery(String lower) {
    return RegExp(
      r'(how\s+many\s+(?:people|person|persons|members?|profiles?|family)|total\s+(?:people|person|members?|profiles?|family)|list\s+(?:all\s+)?(?:family|profiles?|members?)|who\s+(?:is|are)\s+(?:in\s+)?(?:my\s+)?(?:family|profiles?|app|there)|all\s+family\s+members|kitne\s+log|کتنے\s+لوگ)',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
  }

  bool _isSelfIdentityQuery(String lower) {
    // Do not intercept statements that carry a new age number (Step 4b owns age updates).
    if (RegExp(r'\b\d{1,3}\b').hasMatch(lower)) return false;
    return RegExp(
      r"(?:what(?:'s|\s+is)\s+my\s+(?:name|age|profile)|who\s+am\s+i|tell\s+me\s+my\s+(?:name|age)|do\s+you\s+know\s+my\s+(?:name|age)|how\s+old\s+am\s+i|mera\s+naam\s+(?:kya|kia)|meri\s+umar\s+(?:kya|kia)|میرا\s*نام|میری\s*عمر|زما\s*نوم|मेरा\s*नाम|मेरी\s*उम्र)",
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
  }

  bool _isNotificationStatusQuery(String lower) {
    return RegExp(
      r'(?:did\s+you\s+(?:notify|remind|alert)|have\s+you\s+(?:notified|reminded)|was\s+\w+\s+(?:notified|reminded)|notif\w*\s+(?:for|about)\s+\w+|remind\w*\s+(?:for|set|active|scheduled)|medic\w*\s+remind\w*|alarm\w*\s+for\s+\w+|notify\s+\w+|کو\s*یاد\s*دہانی|نوٹیفائی)',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
  }

  bool _isFoodUpdateQuery(String lower) {
    // Must mention food/fruit/diet/meal/khana/phal AND ask for recommendations,
    // suggestions based on user info, or the saved update/guide.
    final mentionsFoodWord = RegExp(
      r'\b(food|foods|fruit|fruits|diet|meal|meals|khana|phal)\b|پھل|کھانا',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
    if (!mentionsFoodWord) return false;
    return RegExp(
      r'(?:update|updates|guide|plan|list|today|recommend\w*|suggest\w*|status|saved|based\s+on\s+my|for\s+my\s+(?:profile|info|information|health)|should\s+i\s+eat|safe\s+fruits?\s*(?:&|and)?\s*foods?)',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
  }

  Future<LocalIntentOutcome?> _tryAddOrRemoveRecommendedFood({
    required String text,
    required String lower,
    required FamilyProfile activeProfile,
    required String lang,
    required Stopwatch sw,
    required AssistantChangeConfirmation? confirmChange,
  }) async {
    final addMatch = RegExp(
      r'(?:add|save|put|include)\s+(.+?)\s+(?:to|in|into)\s+(?:my\s+|the\s+)?(?:recommend\w*\s+foods?|food\s+guide|foods?\s+list|diet\s+guide|diet)',
      caseSensitive: false,
    ).firstMatch(text);
    if (addMatch != null) {
      var foodName = addMatch.group(1)!.trim();
      foodName = foodName
          .replaceAll(
            RegExp(
              r'^(?:this\s+food\s*:?\s*|food\s+|fruit\s+|some\s+|a\s+|an\s+)',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      if (foodName.isEmpty ||
          RegExp(
            r'^(?:this|that|it|this\s+food|these\s+foods?)$',
            caseSensitive: false,
          ).hasMatch(foodName)) {
        // Let Online Gemini resolve pronouns like "add this food" from prior turn history!
        return null;
      }
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      if (!await _approved(
        confirmChange,
        'Add to Recommended Food?',
        '${target.name} · $foodName',
      )) {
        return _notChanged(lang, sw);
      }
      final out = await _toolkit.executeTool(
        name: 'add_recommended_food',
        args: {'foodName': foodName},
        activeProfile: target,
        languageCode: lang,
      );
      return LocalIntentOutcome(
        title: out.actionBadge ?? 'Added $foodName',
        reply: out.humanSummary,
        toolName: 'add_recommended_food',
        traceSummary: out.actionBadge ?? 'Saved to Recommended Food',
        durationMs: sw.elapsedMilliseconds,
        mutatedProfiles: out.mutatedProfiles,
      );
    }

    final removeMatch = RegExp(
      r'(?:remove|delete)\s+(.+?)\s+from\s+(?:my\s+|the\s+)?(?:recommend\w*\s+foods?|food\s+guide|foods?\s+list|diet)',
      caseSensitive: false,
    ).firstMatch(text);
    if (removeMatch != null) {
      final foodName = removeMatch.group(1)!.trim();
      if (foodName.isNotEmpty) {
        final profiles = await _loadAllProfiles(activeProfile);
        final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
        if (!await _approved(
          confirmChange,
          'Remove from Recommended Food?',
          '${target.name} · $foodName',
        )) {
          return _notChanged(lang, sw);
        }
        final out = await _toolkit.executeTool(
          name: 'remove_recommended_food',
          args: {'foodName': foodName},
          activeProfile: target,
          languageCode: lang,
        );
        return LocalIntentOutcome(
          title: out.actionBadge ?? 'Removed $foodName',
          reply: out.humanSummary,
          toolName: 'remove_recommended_food',
          traceSummary: out.actionBadge ?? 'Updated Recommended Food',
          durationMs: sw.elapsedMilliseconds,
          mutatedProfiles: out.mutatedProfiles,
        );
      }
    }
    return null;
  }

  Future<LocalIntentOutcome?> _tryUpdateAllergyOrConditionCommand({
    required String text,
    required String lower,
    required FamilyProfile activeProfile,
    required String lang,
    required Stopwatch sw,
    required AssistantChangeConfirmation? confirmChange,
  }) async {
    final allergyMatch = RegExp(
      r'(?:add|save|record)\s+(?:allergy\s+|my\s+allergy\s+to\s+)(.+?)(?:\s+to\s+(?:my\s+)?profile)?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (allergyMatch != null) {
      final item = allergyMatch.group(1)!.trim();
      if (item.length >= 2 && item.length <= 40) {
        if (!await _approved(
          confirmChange,
          'Add this allergy?',
          '${activeProfile.name} · $item',
        )) {
          return _notChanged(lang, sw);
        }
        final out = await _toolkit.executeTool(
          name: 'update_profile_health_info',
          args: {'addAllergy': item},
          activeProfile: activeProfile,
          languageCode: lang,
        );
        return LocalIntentOutcome(
          title: out.actionBadge ?? 'Updated Allergies',
          reply: out.humanSummary,
          toolName: 'update_profile_health_info',
          traceSummary: 'Added allergy $item',
          durationMs: sw.elapsedMilliseconds,
          mutatedProfiles: out.mutatedProfiles,
        );
      }
    }

    final condMatch = RegExp(
      r'(?:add|save|record)\s+(?:condition\s+|my\s+condition\s+)(.+?)(?:\s+to\s+(?:my\s+)?profile)?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (condMatch != null) {
      final item = condMatch.group(1)!.trim();
      if (item.length >= 2 && item.length <= 40) {
        if (!await _approved(
          confirmChange,
          'Add this condition?',
          '${activeProfile.name} · $item',
        )) {
          return _notChanged(lang, sw);
        }
        final out = await _toolkit.executeTool(
          name: 'update_profile_health_info',
          args: {'addCondition': item},
          activeProfile: activeProfile,
          languageCode: lang,
        );
        return LocalIntentOutcome(
          title: out.actionBadge ?? 'Updated Conditions',
          reply: out.humanSummary,
          toolName: 'update_profile_health_info',
          traceSummary: 'Added condition $item',
          durationMs: sw.elapsedMilliseconds,
          mutatedProfiles: out.mutatedProfiles,
        );
      }
    }
    return null;
  }

  Future<LocalIntentOutcome> _buildNotificationStatusOutcome(
    FamilyProfile target,
    String lang,
    Stopwatch sw,
  ) async {
    final firstName = target.name.split(' ').first;
    final results = await Future.wait([
      localDb.getMedications(target.id),
      localDb.getDoseLogs(target.id),
      _pendingRemindersLoader(target.id)
          .catchError((_) => const <({String title, String body})>[]),
    ]);
    final activeMeds = (results[0] as List<MedicationRecord>)
        .where((m) => m.active)
        .toList();
    final logs = results[1] as List<DoseLogRecord>;
    final pendingAlarms = results[2] as List<({String title, String body})>;

    final today = DateTime.now();
    final slots = TrackerAnalytics.buildSlotsForDate(
      medications: activeMeds,
      logs: logs,
      date: today,
    );
    final takenCount = slots.where((s) => s.isTaken).length;
    final pendingSlots = slots
        .where((s) => !s.isTaken && !s.isSkipped)
        .toList();

    if (activeMeds.isEmpty && pendingAlarms.isEmpty) {
      return LocalIntentOutcome(
        title: '$firstName\'s Reminders',
        reply: _tr(
          lang,
          en: 'No medicine reminders are set for $firstName yet. Scan a prescription or add a medicine in Tracker to turn on alerts.',
          ur: '$firstName کے لیے ابھی کوئی دوائی یاد دہانی سیٹ نہیں ہے۔ نسخہ اسکین کریں یا ٹریکر میں دوائی شامل کریں۔',
          urLatn:
              '$firstName ke liye abhi koi dawai reminder set nahi hai. Parchi scan karein ya Tracker mein add karein.',
          ps: 'د $firstName لپاره تر اوسه د درملو یادونه نه ده تنظیم شوې. نسخه سکین کړئ یا په ټریکر کې درمل اضافه کړئ.',
          hi: '$firstName के लिए अभी कोई दवा रिमाइंडर सेट नहीं है। पर्चा स्कैन करें या ट्रैकर में दवा जोड़ें।',
        ),
        toolName: 'local_notification_status',
        traceSummary: '0 active meds · 0 pending alarms for ${target.name}',
        durationMs: sw.elapsedMilliseconds,
      );
    }

    final nextText = pendingSlots.isNotEmpty
        ? '${pendingSlots.first.medication.brand} ${pendingSlots.first.medication.strength} (${pendingSlots.first.time})'
        : '';

    final String reply;
    if (pendingAlarms.isNotEmpty) {
      final list = pendingAlarms
          .take(3)
          .map((r) => '${r.title} (${r.body})')
          .join('; ');
      reply = _tr(
        lang,
        en: 'Yes — $firstName has ${pendingAlarms.length} active reminder${pendingAlarms.length == 1 ? '' : 's'} scheduled: $list.${nextText.isNotEmpty ? ' Next pending dose: $nextText.' : ' All doses for today are taken.'}',
        ur: 'جی ہاں — $firstName کی ${pendingAlarms.length} دوائی یاد دہانیاں فعال ہیں: $list۔${nextText.isNotEmpty ? ' اگلی باقی خوراک: $nextText۔' : ' آج کی تمام خوراکیں لی جا چکی ہیں۔'}',
        urLatn:
            'Ji haan — $firstName ki ${pendingAlarms.length} active reminders set hain: $list.${nextText.isNotEmpty ? ' Agli pending dose: $nextText.' : ' Aaj ki saari doses mukammal hain.'}',
        ps: 'هو — د $firstName لپاره ${pendingAlarms.length} فعال یادونې تنظیم دي: $list.${nextText.isNotEmpty ? ' راتلونکې پاتې خوراک: $nextText.' : ' د نن ټول خوراکونه اخیستل شوي دي.'}',
        hi: 'हाँ — $firstName के लिए ${pendingAlarms.length} दवा रिमाइंडर सक्रिय हैं: $list।${nextText.isNotEmpty ? ' अगली बाकी खुराक: $nextText।' : ' आज की सभी खुराक पूरी हो चुकी हैं।'}',
      );
    } else {
      reply = _tr(
        lang,
        en: 'Yes — $firstName has ${slots.length} scheduled medicine reminder${slots.length == 1 ? '' : 's'} today ($takenCount taken, ${pendingSlots.length} pending).${nextText.isNotEmpty ? ' Next pending dose: $nextText.' : ' All doses for today are marked taken.'}',
        ur: 'جی ہاں — $firstName کی آج ${slots.length} خوراکیں مقرر ہیں ($takenCount لی گئیں، ${pendingSlots.length} باقی)۔${nextText.isNotEmpty ? ' اگلی خوراک: $nextText۔' : ' آج کی تمام خوراکیں مکمل ہیں۔'}',
        urLatn:
            'Ji haan — $firstName ki aaj ${slots.length} doses scheduled hain ($takenCount taken, ${pendingSlots.length} pending).${nextText.isNotEmpty ? ' Agli dose: $nextText.' : ' Aaj ki saari doses mukammal hain.'}',
        ps: 'هو — د $firstName نن ${slots.length} خوراکونه تنظیم دي ($takenCount اخیستل شوي، ${pendingSlots.length} پاتې).${nextText.isNotEmpty ? ' راتلونکی خوراک: $nextText.' : ' ټول خوراکونه بشپړ شوي دي.'}',
        hi: 'हाँ — $firstName की आज ${slots.length} खुराक तय हैं ($takenCount ली जा चुकीं, ${pendingSlots.length} बाकी)।${nextText.isNotEmpty ? ' अगली खुराक: $nextText।' : ' आज की सभी खुराक पूरी हैं।'}',
      );
    }

    return LocalIntentOutcome(
      title: '$firstName\'s Reminders',
      reply: reply,
      toolName: 'local_notification_status',
      traceSummary:
          '${pendingAlarms.length} alarms · $takenCount/${slots.length} doses taken',
      durationMs: sw.elapsedMilliseconds,
    );
  }

  bool _isScheduleOrDoseLookupQuery(String lower) {
    // Handles common typos like "schduakes" / "scedule" as well as standard schedule/dose lookups.
    final asksSchedule = RegExp(
      r'\b(schedul\w*|schdu\w*|scedul\w*|next\s+dose|today.?s?\s+(?:doses?|medicines?|meds?|pills?)|pending\s+doses?|remaining\s+doses?|my\s+doses?|medicine\s+tim\w*|low\s+stock|stock\s+left)\b|dawai\s+ka\s+time|دوائی\s+کا\s+وقت|اگلی\s+خوراک',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
    if (!asksSchedule) return false;
    // Let open clinical questions ("why does my schedule say after food?" / "can I change schedule?") go to LLM
    if (RegExp(
      r'\b(why|side\s+effect|interact\w*|stop\s+taking|double\s+dose|missed\s+yesterday|change\s+my\s+dose)\b',
    ).hasMatch(lower)) {
      return false;
    }
    return true;
  }

  Future<LocalIntentOutcome> _buildScheduleOutcome(
    FamilyProfile target,
    String lang,
    Stopwatch sw,
  ) async {
    final results = await Future.wait([
      localDb.getMedications(target.id),
      localDb.getDoseLogs(target.id),
    ]);
    final activeMeds = (results[0] as List<MedicationRecord>)
        .where((m) => m.active)
        .toList();
    final logs = results[1] as List<DoseLogRecord>;
    final today = DateTime.now();
    final slots = TrackerAnalytics.buildSlotsForDate(
      medications: activeMeds,
      logs: logs,
      date: today,
    );
    final firstName = target.name.split(' ').first;

    if (slots.isEmpty) {
      return LocalIntentOutcome(
        title: '$firstName\'s Schedule',
        reply: _tr(
          lang,
          en: 'No active medicines are scheduled for $firstName today. Scan a prescription to add reminders.',
          ur: '$firstName کے لیے آج کوئی فعال دوائی مقرر نہیں ہے۔ یاد دہانی کے لیے نسخہ اسکین کریں۔',
          urLatn:
              '$firstName ke liye aaj koi active dawai scheduled nahi hai. Reminders ke liye parchi scan karein.',
          ps: 'د $firstName لپاره نن هیڅ فعال درمل نه دي تنظیم شوي. نسخه سکین کړئ.',
          hi: '$firstName के लिए आज कोई सक्रिय दवा तय नहीं है। रिमाइंडर के लिए पर्चा स्कैन करें।',
        ),
        toolName: 'local_schedule_lookup',
        traceSummary: '0 active schedules for ${target.name}',
        durationMs: sw.elapsedMilliseconds,
      );
    }

    final takenCount = slots.where((s) => s.isTaken).length;
    final pending = slots.where((s) => !s.isTaken && !s.isSkipped).toList();
    final lowStock = activeMeds
        .where((m) => m.stock > 0 && m.stock <= 5)
        .toList();

    final buf = StringBuffer();
    if (pending.isEmpty) {
      buf.writeln(
        _tr(
          lang,
          en: 'All ${slots.length} doses for $firstName are complete today ($takenCount/${slots.length} taken).',
          ur: '$firstName کی آج کی تمام ${slots.length} خوراکیں مکمل ہو چکی ہیں ($takenCount/${slots.length})۔',
          urLatn:
              '$firstName ki aaj ki saari ${slots.length} doses mukammal ho gayi hain ($takenCount/${slots.length}).',
          ps: 'د $firstName د نن ټول ${slots.length} خوراکونه بشپړ شوي دي ($takenCount/${slots.length}).',
          hi: '$firstName की आज की सभी ${slots.length} खुराक पूरी हो चुकी हैं ($takenCount/${slots.length})।',
        ),
      );
    } else {
      final next = pending.first;
      final foodLabel = next.medication.withFood.replaceAll('_', ' ');
      buf.writeln(
        _tr(
          lang,
          en: '$firstName has ${pending.length} pending dose${pending.length == 1 ? '' : 's'} today ($takenCount/${slots.length} taken). Next: ${next.medication.brand} ${next.medication.strength} at ${next.time} ($foodLabel).',
          ur: '$firstName کی آج ${pending.length} خوراکیں باقی ہیں ($takenCount/${slots.length} لی گئیں)۔ اگلی خوراک: ${next.medication.brand} ${next.medication.strength} بوقت ${next.time} ($foodLabel)۔',
          urLatn:
              '$firstName ki aaj ${pending.length} doses pending hain ($takenCount/${slots.length} taken). Agli dose: ${next.medication.brand} ${next.medication.strength} at ${next.time} ($foodLabel).',
          ps: 'د $firstName نن ${pending.length} خوراکونه پاتې دي ($takenCount/${slots.length} اخیستل شوي). راتلونکی: ${next.medication.brand} ${next.medication.strength} په ${next.time} ($foodLabel).',
          hi: '$firstName की आज ${pending.length} खुराक बाकी हैं ($takenCount/${slots.length} ली गईं)। अगली खुराक: ${next.medication.brand} ${next.medication.strength} ${next.time} पर ($foodLabel)।',
        ),
      );
    }

    buf.writeln();
    for (final s in slots.take(6)) {
      final statusTag = s.isTaken
          ? 'Taken'
          : (s.isSkipped ? 'Skipped' : 'Pending');
      final food = s.medication.withFood.replaceAll('_', ' ');
      buf.writeln(
        '• ${s.time} (${s.periodLabel}) — ${s.medication.brand} ${s.medication.strength} · $food [$statusTag]',
      );
    }

    if (lowStock.isNotEmpty) {
      final names = lowStock
          .map((m) => '${m.brand} (${m.stock} left)')
          .join(', ');
      buf.writeln(
        _tr(
          lang,
          en: '\nLow stock: $names.',
          ur: '\nاسٹاک کم ہے: $names۔',
          urLatn: '\nLow stock: $names.',
          ps: '\nکم ذخیره: $names.',
          hi: '\nकम स्टॉक: $names।',
        ),
      );
    }

    return LocalIntentOutcome(
      title: '$firstName\'s Schedule',
      reply: buf.toString().trim(),
      toolName: 'local_schedule_lookup',
      traceSummary:
          '${pending.length} pending / ${slots.length} total doses for ${target.name}',
      durationMs: sw.elapsedMilliseconds,
    );
  }

  Future<LocalIntentOutcome> _buildFoodUpdateOutcome(
    FamilyProfile target,
    String lower,
    String lang,
    Stopwatch sw,
    AssistantChangeConfirmation? confirmChange,
  ) async {
    final firstName = target.name.split(' ').first;
    final guide = DietGuide.fromMap(target.dietGuide);
    final wantsFreshSuggestion = RegExp(
      r'\b(suggest|based\s+on\s+my|should\s+i\s+eat|for\s+my\s+(?:profile|info|information|health)|recommend\s+(?:me|some|good|best))\b',
    ).hasMatch(lower);
    if (guide.isEmpty || wantsFreshSuggestion) {
      final wantsSave = RegExp(
        r'\b(?:save|add|update|regenerate|refresh)\b|محفوظ',
        unicode: true,
      ).hasMatch(lower);
      final save =
          wantsSave &&
          await _approved(
            confirmChange,
            'Update Recommended Food?',
            target.name,
          );
      final toolOut = await _toolkit.executeTool(
        name: 'suggest_foods_for_profile',
        args: {'saveToHome': save},
        activeProfile: target,
        languageCode: lang,
      );
      return LocalIntentOutcome(
        title: '$firstName\'s Food Recommendations',
        reply: toolOut.humanSummary,
        toolName: 'suggest_foods_for_profile',
        traceSummary:
            toolOut.actionBadge ??
            'Personalized food guide generated for ${target.name}',
        durationMs: sw.elapsedMilliseconds,
        mutatedProfiles: toolOut.mutatedProfiles,
      );
    }

    String formatItems(List<FoodRecommendationItem> items) => items
        .take(3)
        .map(
          (f) => f.shortPortion.isNotEmpty
              ? '${f.name} (${f.shortPortion})'
              : f.name,
        )
        .join(', ');

    final buf = StringBuffer();
    final basis = guide.basedOnSummary.trim();
    buf.writeln(
      _tr(
        lang,
        en: basis.isNotEmpty
            ? '$firstName\'s food update ($basis):'
            : 'Here is $firstName\'s latest saved food & fruit guide:',
        ur: '$firstName کی تازہ خوراک اور پھلوں کی گائیڈ:',
        urLatn: '$firstName ki taza food aur fruits guide:',
        ps: 'د $firstName د خوړو او مېوو تازه لارښود:',
        hi: '$firstName की ताज़ा भोजन और फल गाइड:',
      ),
    );
    buf.writeln();
    if (guide.fruits.isNotEmpty) {
      buf.writeln(
        '• ${_tr(lang, en: 'Recommended fruits', ur: 'مفید پھل', urLatn: 'Recommended fruits', ps: 'مناسبې مېوې', hi: 'उपयुक्त फल')}: ${formatItems(guide.fruits)}',
      );
    }
    if (guide.cookedFood.isNotEmpty) {
      buf.writeln(
        '• ${_tr(lang, en: 'Home meals', ur: 'گھر کے کھانے', urLatn: 'Ghar ka khana', ps: 'د کور خواړه', hi: 'घर का भोजन')}: ${formatItems(guide.cookedFood)}',
      );
    }
    if (guide.vegetables.isNotEmpty) {
      buf.writeln(
        '• ${_tr(lang, en: 'Vegetables', ur: 'سبزیاں', urLatn: 'Sabziyan', ps: 'سابه', hi: 'सब्ज़ियाँ')}: ${formatItems(guide.vegetables)}',
      );
    }
    if (guide.limitAvoid.isNotEmpty) {
      buf.writeln(
        '• ${_tr(lang, en: 'Limit / Avoid', ur: 'پرہیز کریں', urLatn: 'Parhez / Limit', ps: 'پرهیز وکړئ', hi: 'परहेज़ करें')}: ${formatItems(guide.limitAvoid)}',
      );
    }
    buf.write(
      _tr(
        lang,
        en: '\nTap any food card on Home for exact serving steps.',
        ur: '\nمکمل مقدار اور طریقے کے لیے ہوم پر کسی بھی فوڈ کارڈ پر ٹیپ کریں۔',
        urLatn: '\nMukammal miqdar aur serving guide ke liye Home par kisi bhi food card par tap karein.',
        ps: '\nد دقیق اندازې او طریقې لپاره په هوم کې د خوړو کارت کېکاږئ.',
        hi: '\nसही मात्रा और परोसने के तरीके के लिए होम पर किसी भी फूड कार्ड पर टैप करें।',
      ),
    );

    return LocalIntentOutcome(
      title: '$firstName\'s Food Update',
      reply: buf.toString().trim(),
      toolName: 'local_food_lookup',
      traceSummary:
          '${guide.fruits.length} fruits · ${guide.cookedFood.length} meals · ${guide.limitAvoid.length} limits',
      durationMs: sw.elapsedMilliseconds,
    );
  }

  Future<LocalIntentOutcome?> _tryVitalHistoryLookup({
    required String lower,
    required FamilyProfile? activeProfile,
    required String lang,
    required Stopwatch sw,
  }) async {
    if (activeProfile == null) return null;
    final asksHistory = RegExp(
      r'\b(previous|past|recent|latest|last|history|readings?|records?|logs|trend|show\s+me\s+(?:my\s+)?)\b|پچھل|پرانی|ریکارڈ|ریڈنگ',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
    if (!asksHistory) return null;

    String? vitalType;
    String label;
    if (RegExp(
      r'\b(bp|blood\s*pressure)\b|بلڈ\s*پریشر|فشار',
      unicode: true,
    ).hasMatch(lower)) {
      vitalType = 'bp';
      label = 'blood pressure';
    } else if (RegExp(
      r'\b(sugar|glucose)\b|شوگر',
      unicode: true,
    ).hasMatch(lower)) {
      vitalType = 'sugar';
      label = 'blood sugar';
    } else if (lower.contains('hba1c')) {
      vitalType = 'hba1c';
      label = 'HbA1c';
    } else if (lower.contains('cholesterol')) {
      vitalType = 'cholesterol';
      label = 'cholesterol';
    } else {
      return null;
    }

    // Do not intercept if the user is providing a new BP reading (e.g., "bp 140/90")
    if (RegExp(r'^(?:log|record|save)\b').hasMatch(lower) &&
        RegExp(r'\d').hasMatch(lower)) {
      return null;
    }
    if (vitalType == 'bp' && RegExp(r'\d{2,3}\s*/\s*\d{2,3}').hasMatch(lower)) {
      return null;
    }

    final profiles = await _loadAllProfiles(activeProfile);
    final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
    final rows = await localDb.getVitals(target.id, type: vitalType);
    final firstName = target.name.split(' ').first;

    if (rows.isEmpty) {
      return LocalIntentOutcome(
        title: '$firstName\'s $label history',
        reply: _tr(
          lang,
          en: 'No $label readings are saved for $firstName yet. You can log one anytime by saying e.g. "BP 125/80" or "sugar 115".',
          ur: '$firstName کی ابھی کوئی $label ریڈنگ محفوظ نہیں ہے۔ آپ "BP 125/80" یا "sugar 115" لکھ کر محفوظ کر سکتے ہیں۔',
          urLatn:
              '$firstName ki abhi koi $label reading saved nahi hai. Aap "BP 125/80" ya "sugar 115" keh kar log kar sakte hain.',
          ps: 'د $firstName لپاره تر اوسه کومه ریډنګ نه ده خوندي شوې.',
          hi: '$firstName की अभी कोई $label रीडिंग सेव नहीं है।',
        ),
        toolName: 'local_vital_history',
        traceSummary: '0 $vitalType readings in SQLite',
        durationMs: sw.elapsedMilliseconds,
      );
    }

    final sorted = List<VitalRecord>.from(rows)
      ..sort((a, b) => b.takenAt.compareTo(a.takenAt));
    final lines = sorted
        .take(6)
        .map((v) {
          final dateStr = HealthMemoryEngine.formatIsoDate(
            DateTime.fromMillisecondsSinceEpoch(v.takenAt),
          );
          final reading = v.type == 'bp' && v.secondaryValue != null
              ? '${v.value.toInt()}/${v.secondaryValue!.toInt()} ${v.unit}'
              : '${v.value.toStringAsFixed(v.value % 1 == 0 ? 0 : 1)} ${v.unit}';
          final notePart = v.note.trim().isNotEmpty
              ? ' · ${v.note.trim()}'
              : '';
          return '• $dateStr — $reading$notePart';
        })
        .join('\n');

    final insight = VitalTrendEvaluator.evaluate(rows);
    final trendLine = insight != null ? '\n\n${insight.guidanceNote}' : '';

    return LocalIntentOutcome(
      title: '$firstName\'s $label readings (${sorted.length})',
      reply: _tr(
        lang,
        en: 'Here are $firstName\'s recent $label readings:\n\n$lines$trendLine',
        ur: '$firstName کی تازہ $label ریڈنگز:\n\n$lines$trendLine',
        urLatn: '$firstName ki recent $label readings:\n\n$lines$trendLine',
        ps: 'د $firstName وروستۍ ریډنګونه:\n\n$lines$trendLine',
        hi: '$firstName की हाल की $label रीडिंग:\n\n$lines$trendLine',
      ),
      toolName: 'local_vital_history',
      traceSummary: '${sorted.length} $vitalType reading(s) loaded from SQLite',
      durationMs: sw.elapsedMilliseconds,
    );
  }

  Future<LocalIntentOutcome?> _tryLogBp({
    required String text,
    required String lower,
    required FamilyProfile? activeProfile,
    required String lang,
    required Stopwatch sw,
    required AssistantChangeConfirmation? confirmChange,
  }) async {
    final bpMatch = RegExp(
      r'(?:bp|blood\s*pressure|فشار|بلڈ\s*پریشر)[^\d]{0,16}(8\d|9\d|1\d{2}|2[0-4]\d)\s*/\s*(4\d|5\d|6\d|7\d|8\d|9\d|1[0-4]\d)(?![\d.,/])',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    if (bpMatch == null) return null;

    // Only intercept short direct logging phrases; let clinical symptom questions go to LLM
    if (text.split(RegExp(r'\s+')).length > 10 ||
        lower.contains('?') ||
        lower.contains('؟') ||
        RegExp(r'\b(?:yesterday|ago|last week|correct)\b|گزشتہ|پچھلے')
            .hasMatch(lower) ||
        lower.contains('why') ||
        lower.contains('what should')) {
      return null;
    }

    final profiles = await _loadAllProfiles(activeProfile);
    final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
    if (target == null) return null;

    final sys = double.tryParse(bpMatch.group(1)!);
    final dia = double.tryParse(bpMatch.group(2)!);
    if (sys == null || dia == null || sys <= dia) return null;

    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await localDb.getVitals(target.id, type: 'bp');
    final record = VitalRecord(
      id: HecwaId.prefixed('vital_loc'),
      profileId: target.id,
      type: 'bp',
      value: sys,
      secondaryValue: dia,
      unit: 'mmHg',
      source: 'chat',
      note: 'Logged via On-Device Hecwa',
      takenAt: now,
      updatedAt: now,
    );
    if (!await _approved(
      confirmChange,
      'Save this blood pressure?',
      '${target.name} · ${sys.toInt()}/${dia.toInt()} mmHg',
    )) {
      return _notChanged(lang, sw);
    }
    await syncService.saveVital(record);
    final insight = VitalTrendEvaluator.evaluate([...existing, record]);
    final firstName = target.name.split(' ').first;
    final summary = VitalLoggedSummary(
      type: 'bp',
      value: sys,
      secondaryValue: dia,
      unit: 'mmHg',
      deltaNote: insight?.guidanceNote ?? 'Saved to $firstName\'s Sehat File.',
      isConcerning: insight?.isElevated ?? (sys >= 140 || dia >= 90),
    );

    return LocalIntentOutcome(
      title: 'Logged BP ${sys.toInt()}/${dia.toInt()} mmHg',
      reply: _tr(
        lang,
        en: 'Saved $firstName\'s blood pressure (${sys.toInt()}/${dia.toInt()} mmHg) to Sehat File. ${summary.deltaNote}',
        ur: '$firstName کا بلڈ پریشر (${sys.toInt()}/${dia.toInt()} mmHg) صحت فائل میں محفوظ کر لیا گیا ہے۔ ${summary.deltaNote}',
        urLatn:
            '$firstName ka blood pressure (${sys.toInt()}/${dia.toInt()} mmHg) Sehat File mein save ho gaya hai. ${summary.deltaNote}',
        ps: 'د $firstName د وینې فشار (${sys.toInt()}/${dia.toInt()} mmHg) په روغتیا فایل کې خوندي شو. ${summary.deltaNote}',
        hi: '$firstName का ब्लड प्रेशर (${sys.toInt()}/${dia.toInt()} mmHg) सेहत फ़ाइल में सेव कर दिया गया है। ${summary.deltaNote}',
      ),
      toolName: 'local_vital_log',
      traceSummary: 'BP ${sys.toInt()}/${dia.toInt()} saved & queued for sync',
      durationMs: sw.elapsedMilliseconds,
      vitalLogged: summary,
      mutatedVitals: true,
    );
  }

  Future<LocalIntentOutcome?> _tryLogSugar({
    required String text,
    required String lower,
    required FamilyProfile? activeProfile,
    required String lang,
    required Stopwatch sw,
    required AssistantChangeConfirmation? confirmChange,
  }) async {
    final wantsLog =
        (lower.contains('log') ||
            lower.contains('record') ||
            lower.contains('save') ||
            lower.startsWith('sugar') ||
            lower.startsWith('glucose')) &&
        (lower.contains('sugar') ||
            lower.contains('glucose') ||
            lower.contains('شوگر'));
    if (!wantsLog ||
        text.split(RegExp(r'\s+')).length > 10 ||
        lower.contains('?')) {
      return null;
    }

    // Never guess a unit, truncate decimals, or mistake a previous value for a new reading.
    if (RegExp(r'\b(?:yesterday|ago|last week|correct|was)\b|گزشتہ|پچھلے|؟')
        .hasMatch(lower)) {
      return null;
    }
    final numMatch = RegExp(
      r'\b(\d{1,3}(?:\.\d+)?)\s*(mg\s*/\s*dl|mmol\s*/\s*l)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (numMatch == null) return null;
    final unit = numMatch.group(2)!.toLowerCase().startsWith('mmol')
        ? 'mmol/L'
        : 'mg/dL';

    final profiles = await _loadAllProfiles(activeProfile);
    final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
    if (target == null) return null;

    final val = double.tryParse(numMatch.group(1)!);
    if (val == null || val <= 0) return null;

    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = (await localDb.getVitals(
      target.id,
      type: 'sugar',
    )).where((r) => r.unit == unit);
    final record = VitalRecord(
      id: HecwaId.prefixed('vital_loc'),
      profileId: target.id,
      type: 'sugar',
      value: val,
      unit: unit,
      source: 'chat',
      note: 'Logged via On-Device Hecwa',
      takenAt: now,
      updatedAt: now,
    );
    if (!await _approved(
      confirmChange,
      'Save this blood sugar?',
      '${target.name} · $val $unit',
    )) {
      return _notChanged(lang, sw);
    }
    await syncService.saveVital(record);
    final insight = unit == 'mg/dL'
        ? VitalTrendEvaluator.evaluate([...existing, record])
        : null;
    final firstName = target.name.split(' ').first;
    final summary = VitalLoggedSummary(
      type: 'sugar',
      value: val,
      unit: unit,
      deltaNote: insight?.guidanceNote ?? 'Saved to $firstName\'s Sehat File.',
      isConcerning: insight?.isElevated ?? (unit == 'mg/dL' && val >= 160),
    );

    return LocalIntentOutcome(
      title: 'Logged Sugar $val $unit',
      reply: _tr(
        lang,
        en: 'Saved $firstName\'s blood sugar ($val $unit) to Sehat File. ${summary.deltaNote}',
        ur: '$firstName کی بلڈ شوگر ($val $unit) صحت فائل میں محفوظ کر لی گئی ہے۔ ${summary.deltaNote}',
        urLatn:
            '$firstName ki blood sugar ($val $unit) Sehat File mein save ho gayi hai. ${summary.deltaNote}',
        ps: 'د $firstName د وینې شکر ($val $unit) په روغتیا فایل کې خوندي شو. ${summary.deltaNote}',
        hi: '$firstName का ब्लड शुगर ($val $unit) सेहत फ़ाइल में सेव कर दिया गया है। ${summary.deltaNote}',
      ),
      toolName: 'local_vital_log',
      traceSummary: 'Sugar $val $unit saved & queued for sync',
      durationMs: sw.elapsedMilliseconds,
      vitalLogged: summary,
      mutatedVitals: true,
    );
  }

  Future<LocalIntentOutcome?> _tryDoseAction({
    required String lower,
    required FamilyProfile? activeProfile,
    required String lang,
    required Stopwatch sw,
    required AssistantChangeConfirmation? confirmChange,
  }) async {
    final wantsTake = RegExp(
      r'\b(mark\s+(?:\w+\s+)?dose\s+taken|mark\s+taken|take\s+next\s+dose|took\s+(?:my\s+)?(?:medicine|dose)|dawai\s+le\s+li)\b|دوائی\s+لے\s+لی',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
    final wantsSkip = RegExp(
      r'\b(skip\s+(?:next\s+)?dose|mark\s+(?:\w+\s+)?dose\s+skipped)\b',
      caseSensitive: false,
    ).hasMatch(lower);
    if (!wantsTake && !wantsSkip) return null;

    final profiles = await _loadAllProfiles(activeProfile);
    final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
    if (target == null) return null;

    final meds = await localDb.getMedications(target.id);
    final logs = await localDb.getDoseLogs(target.id);
    final today = DateTime.now();
    final slots = TrackerAnalytics.buildSlotsForDate(
      medications: meds,
      logs: logs,
      date: today,
    );
    final firstName = target.name.split(' ').first;
    final pending = slots.where((s) => !s.isTaken && !s.isSkipped).toList();
    if (pending.isEmpty) {
      return LocalIntentOutcome(
        title: 'All Doses Complete',
        reply: slots.isEmpty
            ? 'No active medicines are scheduled for $firstName today.'
            : 'All ${slots.length} scheduled doses for $firstName are already logged today.',
        toolName: 'local_dose_action',
        traceSummary: 'No pending doses to update',
        durationMs: sw.elapsedMilliseconds,
      );
    }

    final explicitlyNext = RegExp(
      r'\bnext\b|اگلی|راتلونکی',
      unicode: true,
    ).hasMatch(lower);
    final named = pending.where((slot) {
      final name = slot.medication.brand.trim().toLowerCase();
      return name.length >= 2 &&
          RegExp(
            '(?<![\\p{L}\\p{Nd}])${RegExp.escape(name)}(?![\\p{L}\\p{Nd}])',
            unicode: true,
          ).hasMatch(lower);
    }).toList();
    if (!explicitlyNext && named.length != 1 && pending.length > 1) {
      return LocalIntentOutcome(
        title: 'Select a dose',
        reply: _tr(
          lang,
          en: 'More than one dose is pending. Say “next dose”, or select the medicine and time in Tracker.',
          ur: 'ایک سے زیادہ خوراک باقی ہیں۔ اگلی خوراک کہیں یا ٹریکر میں دوا اور وقت منتخب کریں۔',
          urLatn: 'Aik se zyada doses baqi hain. Agli dose kahein ya Tracker mein dawa aur waqt chunein.',
          ps: 'له یوې ډېرې خوراکونه پاتې دي. راتلونکی خوراک ووایئ یا یې په ټریکر کې وټاکئ.',
          hi: 'एक से अधिक खुराक बाकी हैं। अगली खुराक बोलें या ट्रैकर में दवा और समय चुनें।',
        ),
        toolName: 'local_dose_action',
        traceSummary: 'No write; multiple pending doses',
        durationMs: sw.elapsedMilliseconds,
      );
    }
    final slot = named.length == 1 ? named.single : pending.first;
    final status = wantsTake ? 'taken' : 'skipped';
    if (!await _approved(
      confirmChange,
      'Mark this dose $status?',
      '${target.name} · ${slot.medication.brand} ${slot.medication.strength} · ${slot.time}',
    )) {
      return _notChanged(lang, sw);
    }
    await syncService.logDoseAction(
      medication: slot.medication,
      date: today,
      slotTime: slot.time,
      nextStatus: status,
    );

    final verb = wantsTake ? 'Taken' : 'Skipped';
    return LocalIntentOutcome(
      title: 'Marked ${slot.medication.brand} $verb',
      reply: _tr(
        lang,
        en: 'Marked $firstName\'s ${slot.time} (${slot.periodLabel}) dose of ${slot.medication.brand} ${slot.medication.strength} as $status.',
        ur: '$firstName کی ${slot.time} (${slot.periodLabel}) کی ${slot.medication.brand} ${slot.medication.strength} خوراک کو ${wantsTake ? 'لی گئی' : 'چھوڑی گئی'} درج کر دیا گیا ہے۔',
        urLatn:
            '$firstName ki ${slot.time} (${slot.periodLabel}) ki ${slot.medication.brand} ${slot.medication.strength} dose $status mark kar di gayi hai.',
        ps: 'د $firstName د ${slot.time} (${slot.periodLabel}) د ${slot.medication.brand} ${slot.medication.strength} خوراک ${wantsTake ? 'اخیستل شوی' : 'پریښودل شوی'} ثبت شو.',
        hi: '$firstName की ${slot.time} (${slot.periodLabel}) की ${slot.medication.brand} ${slot.medication.strength} खुराक ${wantsTake ? 'ली गई' : 'छोड़ी गई'} के रूप में दर्ज कर दी गई है।',
      ),
      toolName: 'local_dose_action',
      traceSummary: '${slot.medication.brand} ${slot.time} → $status',
      durationMs: sw.elapsedMilliseconds,
      mutatedDoses: true,
    );
  }
}

final localIntentRouterProvider = Provider<LocalIntentRouter>((ref) {
  return LocalIntentRouter(
    localDb: ref.watch(localDbProvider),
    syncService: ref.watch(syncServiceProvider),
  );
});
