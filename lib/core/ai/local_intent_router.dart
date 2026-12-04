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

// A statement still needs to match a specific command before changing data.
// Keep questions usable for record lookups and ordinary health guidance.
final _nonAction = RegExp(
  r"[?؟？]|\b(?:no|not|never|none|without|avoid|cancel|stop|cannot|\w+n['’]t|dont|cant|wont|didnt|havent|"
  r"if|unless|example|sample|demo|imagine|pretend|suppose|hypothetic\w*|"
  r"maybe|perhaps|possibly|probably|unsure|uncertain|guess|think|wonder|"
  r"might|may|would|should|could|why|how|what|when|where|whether|is this|is that|is it|can i|"
  r"kya|kia|kaise|nahi[n]?|nhi|na karo|mat|agar|shayad)\b|"
  r"^(?:(?:hey|hi|please|hecwa)[ ,]+)*(?:is|are|am|was|were|can|will|do|does|did|have|has|who|which|explain|tell me)\b|"
  r"نہیں|نہ |مت |کیا|کیسے|شاید|اگر|नहीं|मत |क्या|शायद|अगर|نه |نشي|آیا|شايد",
  caseSensitive: false,
  unicode: true,
);

bool allowsAssistantAction(String text) =>
    text.trim().isNotEmpty &&
    !EmergencyRedFlagGate.isEmergency(text) &&
    !isExplicitAssistantLookup(text) &&
    !_nonAction.hasMatch(text.trim());

final _firstPerson = RegExp(
  r'\b(i|my|me|myself|mine|mera|meri|mere|mujhe|maine)\b|میرا|میری|مجھے|زما|मेरा|मेरी|मुझे',
  caseSensitive: false,
  unicode: true,
);

bool needsSelfProfile(String text, FamilyProfile profile) =>
    profile.relation.trim().toLowerCase() != 'self' &&
    _firstPerson.hasMatch(text);

typedef _CommandScope = ({FamilyProfile profile, String words, bool named});

List<MedicationRecord> _scheduledOn(
  List<MedicationRecord> meds,
  DateTime date,
) {
  final start = DateTime(
    date.year,
    date.month,
    date.day,
  ).millisecondsSinceEpoch;
  final end = DateTime(
    date.year,
    date.month,
    date.day + 1,
  ).millisecondsSinceEpoch;
  return meds
      .where(
        (m) =>
            m.active &&
            m.startDate < end &&
            (m.endDate == null || m.endDate! >= start),
      )
      .toList();
}

/// The result of a supported app command or local record lookup.
class LocalIntentOutcome {
  const LocalIntentOutcome({
    required this.title,
    required this.reply,
    required this.toolName,
    required this.traceSummary,
    required this.durationMs,
    this.navigateToRoute,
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
  final String? navigateToRoute;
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

/// Handles explicit app commands and record lookups before online chat.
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
    bool allowNavigation = true,
  }) async {
    final text = rawMessage
        .trim()
        .replaceFirst(RegExp(r'^please\s+', caseSensitive: false), '')
        .replaceFirst(RegExp(r'[.!۔]+$'), '')
        .trim();
    if (text.isEmpty) return null;

    // Never intercept life-threatening emergency phrases — Layer 0 Red-Flag Gate owns them.
    if (EmergencyRedFlagGate.isEmergency(text) ||
        isExplicitAssistantLookup(text)) {
      return null;
    }

    final canAct = allowsAssistantAction(rawMessage);
    // Questions about treatment need guidance, not an unrelated slot list.
    if (RegExp(
      r'\b(?:should|safe to|side effects?|what if|what happens|can i|could i|why|possible interaction)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return null;
    }

    final sw = Stopwatch()..start();
    final lower = text.toLowerCase();
    final lang = _resolveEffectiveLang(text, languageCode);

    // 1. Theme Controls (Dark / Light / Toggle)
    if (canAct && (onSetTheme != null || onToggleTheme != null)) {
      if (RegExp(
        r'^(?:(?:(?:enable|turn on|switch to|toggle|use|set|change to)\s+)?(?:dark|night)\s+(?:theme|mode)|(?:switch to|enable|turn on|(?:(?:change|set|switch|make) (?:my |the )?(?:app )?)?theme to) dark|ڈارک\s*موڈ|تاریک\s*تھیم)$',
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
        r'^(?:(?:(?:enable|turn on|switch to|toggle|use|set|change to)\s+)?(?:light|day)\s+(?:theme|mode)|(?:switch to|enable|turn on|(?:(?:change|set|switch|make) (?:my |the )?(?:app )?)?theme to) light|لائٹ\s*موڈ|روشن\s*تھیم)$',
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
        r'^(?:(?:change|switch|toggle|flip) (?:the |my )?(?:app )?theme|تھیم بدل)$',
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
    if (canAct &&
        onSetAssistantLanguage != null &&
        text.split(RegExp(r'\s+')).length <= 7) {
      final targetLang = _matchAssistantLanguageCommand(lower);
      if (targetLang != null) {
        onSetAssistantLanguage(targetLang);
        return LocalIntentOutcome(
          title: 'AI Language: ${targetLang.englishName}',
          reply: switch (targetLang) {
            HecwaLanguage.punjabi => 'ہیکوا ہُن پنجابی وچ جواب دے گا۔',
            HecwaLanguage.sindhi => 'هيڪوا هاڻي سنڌي ۾ جواب ڏيندو.',
            _ => _tr(
              targetLang.code,
              en: 'Switched Hecwa AI replies and voice to English. App menus stay in English.',
              ur: 'ہیکوا AI کے جوابات اور آواز اب اردو میں سیٹ کر دی گئی ہے۔ ایپ کا مینو انگلش میں رہے گا۔',
              urLatn: 'Hecwa AI ke jawab aur awaaz ab Roman Urdu mein set ho gayi hai. App menus English mein rahenge.',
              ps: 'د هیکوا AI ځوابونه او غږ اوس پښتو ته بدل شول. د اپلیکیشن مینو به په انګلیسي وي.',
              hi: 'हेक्वा AI के जवाब और आवाज़ अब हिन्दी में सेट कर दिए गए हैं। ऐप मेन्यू इंग्लिश में रहेंगे।',
            ),
          },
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
    final switchTo = RegExp(
      r'^(?:switch (?:profile )?to|select(?: profile)?|change profile to|open profile) (.+)$',
    ).firstMatch(lower);
    if (canAct && onSelectProfile != null && switchTo != null) {
      final profiles = await _loadAllProfiles(activeProfile);
      final matched = profiles
          .where((p) => _profileNames(p).contains(switchTo.group(1)))
          .singleOrNull;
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

    // A first-person statement cannot silently update another family member.
    if (canAct &&
        activeProfile != null &&
        RegExp(r'\b(age|turned|old|umar|i was)\b|عمر').hasMatch(lower)) {
      final scope = await _scopeCommand(lower, activeProfile);
      final target = scope?.profile ?? activeProfile;
      final words = scope?.named == true
          ? scope!.words.replaceFirst(
              RegExp(r'^(?:(?:set|change|update) )?age (?:to|is) '),
              'my age is ',
            )
          : text;
      final ageUpdate = HealthMemoryEngine.extractAgeUpdate(words, target);
      if (ageUpdate != null) {
        if (scope == null ||
            (scope.named && !RegExp(r'^my age is \d{1,3}$').hasMatch(words)) ||
            (!scope.named && needsSelfProfile(lower, target))) {
          return _clarifyProfile(lang, sw);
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
    if (canAct &&
        RegExp(r'^(?:log|save|record|add)\b').hasMatch(lower) &&
        RegExp(r'\b(?:bp|blood pressure|mmhg)\b|بلڈ پریشر').hasMatch(lower)) {
      return LocalIntentOutcome(
        title: 'Blood pressure',
        reply: 'I can explain a blood pressure reading, but I can’t save it.',
        toolName: 'local_bp_read_only',
        traceSummary: 'No changes made',
        durationMs: sw.elapsedMilliseconds,
      );
    }
    final vitalHistoryOutcome = await _tryVitalHistoryLookup(
      lower: lower,
      activeProfile: activeProfile,
      lang: lang,
      sw: sw,
    );
    if (vitalHistoryOutcome != null) return vitalHistoryOutcome;

    // 5. Direct sugar logging
    if (canAct) {
      final sugarResult = await _tryLogSugar(
        lower: lower,
        activeProfile: activeProfile,
        lang: lang,
        sw: sw,
      );
      if (sugarResult != null) return sugarResult;

      // 6. Mark Next Dose Taken / Skipped (supports named profile e.g. "mark Ammi dose taken")
      final doseAction = await _tryDoseAction(
        lower: lower,
        activeProfile: activeProfile,
        lang: lang,
        sw: sw,
      );
      if (doseAction != null) return doseAction;
    }

    // Explicit In-App Screen Navigation Commands
    if (canAct && allowNavigation && text.split(RegExp(r'\s+')).length <= 5) {
      final nav = _matchNavigation(lower, sw);
      if (nav != null) return nav;
    }

    // 7. Live Medicine Notification / Reminder Status Check (e.g. "did you notify Ammi for medicine?")
    if (_isNotificationStatusQuery(lower)) {
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      if (target != null) {
        return _buildNotificationStatusOutcome(target, lang, sw);
      }
    }

    // 8a. Add / Remove Recommended Food directly on Home (works 100% offline & online!)
    if (canAct && activeProfile != null) {
      final addFoodOut = await _tryAddOrRemoveRecommendedFood(
        text: text,
        lower: lower,
        activeProfile: activeProfile,
        lang: lang,
        sw: sw,
      );
      if (addFoodOut != null) return addFoodOut;

      final profileHealthOut = await _tryUpdateAllergyOrConditionCommand(
        text: text,
        lower: lower,
        activeProfile: activeProfile,
        lang: lang,
        sw: sw,
      );
      if (profileHealthOut != null) return profileHealthOut;
    }

    // 8b. Personalized Food / Fruit Suggestions & Saved Guide Lookup
    //     (e.g. "suggest me food based on my information" or "what food did you recommend to Ammi?")
    if (_isFoodUpdateQuery(lower)) {
      final profiles = await _loadAllProfiles(activeProfile);
      final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
      if (target != null) {
        return _buildFoodUpdateOutcome(target, lower, lang, sw);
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

  /// Auto-detects script when user types in Urdu/Pashto/Hindi directly, otherwise
  /// honors the user's selected AI Assistant language.
  String _resolveEffectiveLang(String text, String preferredCode) {
    if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) return 'hi';
    if (RegExp(r'[ټډړږښګڼځڅېۍ]').hasMatch(text)) return 'ps';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) {
      return preferredCode == 'ps' ? 'ps' : 'ur';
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
    return profiles
        .where(
          (p) =>
              _profileNames(p)
                  .any((name) => _namePattern(name).hasMatch(lower)),
        )
        .singleOrNull;
  }

  RegExp _namePattern(String name) => RegExp(
    r"(^|\s)(?:for\s+)?" + RegExp.escape(name) + r"(?:['’]s)?(?=$|[\s?.!,])",
  );

  Set<String> _profileNames(FamilyProfile profile) {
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

    final full = profile.name.toLowerCase().trim();
    final relation = profile.relation.toLowerCase().trim();
    return {
      full,
      relation,
      ...full.replaceAll(RegExp(r'[()]+'), ' ').split(RegExp(r'\s+')),
      ...?relationAliases[relation],
    }..removeWhere((name) => name.length < 2);
  }

  // Strip only an identified member from a command. Unknown names remain
  // unmatched by the command grammar; shared aliases never select a member.
  Future<_CommandScope?> _scopeCommand(
    String words,
    FamilyProfile? active,
  ) async {
    final profiles = await _loadAllProfiles(active);
    final matches = <String, _CommandScope>{};
    for (final profile in profiles) {
      for (final name in _profileNames(profile)) {
        final pattern = _namePattern(name);
        if (!pattern.hasMatch(words)) continue;
        matches[profile.id] = (
          named: true,
          profile: profile,
          words: words
              .replaceFirst(pattern, ' ')
              .trim()
              .replaceAll(RegExp(r'\s+'), ' '),
        );
        break;
      }
    }
    if (matches.isNotEmpty) return matches.values.singleOrNull;
    return active == null
        ? null
        : (profile: active, words: words, named: false);
  }

  LocalIntentOutcome _clarifyProfile(String lang, Stopwatch sw) =>
      LocalIntentOutcome(
        title: 'Which family member?',
        reply: _tr(
          lang,
          en: 'Whose record should I update? Select your own profile or include the family member’s name. Nothing was changed.',
          ur: 'کس کا ریکارڈ بدلنا ہے؟ اپنا پروفائل منتخب کریں یا گھر والے کا نام بتائیں۔ کوئی تبدیلی نہیں ہوئی۔',
          urLatn: 'Kis ka record update karna hai? Apni profile chunein ya ghar walay ka naam batayein. Koi tabdeeli nahi hui.',
          ps: 'د چا ریکارډ بدل کړم؟ خپل پروفایل وټاکئ یا د کورنۍ د غړي نوم ووایاست. بدلون نه دی شوی.',
          hi: 'किसका रिकॉर्ड बदलना है? अपनी प्रोफ़ाइल चुनें या परिवार के सदस्य का नाम बताएं। कोई बदलाव नहीं हुआ।',
        ),
        toolName: 'local_profile_clarification',
        traceSummary: 'Family member needs confirmation',
        durationMs: sw.elapsedMilliseconds,
      );

  LocalIntentOutcome _clarifyVital(Stopwatch sw) => LocalIntentOutcome(
    title: 'Check the reading',
    reply: 'Please check the numbers and units on your device. No reading was saved.',
    toolName: 'local_vital_clarification',
    traceSummary: 'Reading or unit needs confirmation',
    durationMs: sw.elapsedMilliseconds,
  );

  HecwaLanguage? _matchAssistantLanguageCommand(String lower) {
    final command = RegExp(
      r'^(?:language|speak|talk|reply|switch|change|use|set)(?: (?:the |my )?(?:ai |assistant )?language)?(?: in| to)? (.+)$',
    ).firstMatch(lower);
    return switch (command?.group(1)) {
      'roman urdu' || 'roman' => HecwaLanguage.romanUrdu,
      'urdu' || 'اردو' => HecwaLanguage.urdu,
      'pashto' || 'pushto' || 'پښتو' => HecwaLanguage.pashto,
      'hindi' || 'हिन्दी' => HecwaLanguage.hindi,
      'punjabi' || 'پنجابی' => HecwaLanguage.punjabi,
      'sindhi' || 'سنڌي' => HecwaLanguage.sindhi,
      'english' => HecwaLanguage.english,
      _ => null,
    };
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
    if (RegExp(r'^(?:refresh|regenerate)\b|update\s+with\s+ai')
        .hasMatch(lower)) {
      return false;
    }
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
  }) async {
    final addMatch = RegExp(
      r'^(?:add|save|put|include)\s+(.+?)\s+(?:to|in|into)\s+(?:my\s+|the\s+)?(?:recommend\w*\s+foods?|food\s+guide|foods?\s+list|diet\s+guide|diet)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (addMatch != null) {
      if (needsSelfProfile(lower, activeProfile)) {
        return _clarifyProfile(lang, sw);
      }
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
      r'^(?:remove|delete)\s+(.+?)\s+from\s+(?:my\s+|the\s+)?(?:recommend\w*\s+foods?|food\s+guide|foods?\s+list|diet)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (removeMatch != null) {
      if (needsSelfProfile(lower, activeProfile)) {
        return _clarifyProfile(lang, sw);
      }
      final foodName = removeMatch.group(1)!.trim();
      if (foodName.isNotEmpty) {
        final profiles = await _loadAllProfiles(activeProfile);
        final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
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
  }) async {
    final allergyMatch = RegExp(
      r'^(?:add|save|record)\s+(?:allergy\s+|my\s+allergy\s+to\s+)(.+?)(?:\s+to\s+(?:my\s+)?profile)?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (allergyMatch != null) {
      if (needsSelfProfile(lower, activeProfile)) {
        return _clarifyProfile(lang, sw);
      }
      final item = allergyMatch.group(1)!.trim();
      if (item.length >= 2 && item.length <= 40) {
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
      r'^(?:add|save|record)\s+(?:condition\s+|my\s+condition\s+)(.+?)(?:\s+to\s+(?:my\s+)?profile)?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (condMatch != null) {
      if (needsSelfProfile(lower, activeProfile)) {
        return _clarifyProfile(lang, sw);
      }
      final item = condMatch.group(1)!.trim();
      if (item.length >= 2 && item.length <= 40) {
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
    final activeMeds = _scheduledOn(
      results[0] as List<MedicationRecord>,
      DateTime.now(),
    );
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
    final activeMeds = _scheduledOn(
      results[0] as List<MedicationRecord>,
      DateTime.now(),
    );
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

  Future<LocalIntentOutcome?> _buildFoodUpdateOutcome(
    FamilyProfile target,
    String lower,
    String lang,
    Stopwatch sw,
  ) async {
    final firstName = target.name.split(' ').first;
    final guide = DietGuide.fromMap(target.dietGuide);
    final wantsFreshSuggestion =
        allowsAssistantAction(lower) &&
        RegExp(r'^(?:suggest|recommend)\b').hasMatch(lower);
    if (guide.isEmpty && !wantsFreshSuggestion) return null;
    if (wantsFreshSuggestion) {
      if (needsSelfProfile(lower, target) &&
          _findMentionedProfile(lower, [target]) == null) {
        return _clarifyProfile(lang, sw);
      }
      final toolOut = await _toolkit.executeTool(
        name: 'suggest_foods_for_profile',
        args: {'saveToHome': true},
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
      r'\b(previous|past|recent|last|latest|history|readings?|records?|log|logs|trend|show\s+me\s+(?:my\s+)?)\b|پچھل|پرانی|ریکارڈ|ریڈنگ',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
    if (!asksHistory || RegExp(r'\d').hasMatch(lower.replaceAll('hba1c', ''))) {
      return null;
    }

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

    final profiles = await _loadAllProfiles(activeProfile);
    final target = _findMentionedProfile(lower, profiles) ?? activeProfile;
    final rows = await localDb.getVitals(target.id, type: vitalType);
    final firstName = target.name.split(' ').first;

    if (rows.isEmpty) {
      return LocalIntentOutcome(
        title: '$firstName\'s $label history',
        reply: _tr(
          lang,
          en: 'No $label readings are saved for $firstName yet.',
          ur: '$firstName کی ابھی کوئی $label ریڈنگ محفوظ نہیں ہے۔',
          urLatn: '$firstName ki abhi koi $label reading saved nahi hai.',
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
        .take(lower.contains('latest') ? 1 : 6)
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

  Future<LocalIntentOutcome?> _tryLogSugar({
    required String lower,
    required FamilyProfile? activeProfile,
    required String lang,
    required Stopwatch sw,
  }) async {
    if (!RegExp(r'sugar|glucose|شوگر').hasMatch(lower)) return null;
    final scope = await _scopeCommand(lower, activeProfile);
    if (scope == null) return null;
    final target = scope.profile;
    final reading = RegExp(
      r'^(?:(?:log|record|save) )?(?:my )?(?:blood )?(?:sugar|glucose|شوگر)'
      r'\s*(?:is |was |: ?|= ?)?([5-9]\d|[1-4]\d{2}|5[0-4]\d)(?:\s*mg/dl)?$',
    ).firstMatch(scope.words);
    if (reading == null) {
      final attemptedLog = RegExp(
        r'^(?:(?:log|record|save) )?(?:my |mera )?(?:(?:blood )?(?:sugar|glucose)|شوگر)\s*(?:is |was |: ?|= ?)?\d',
      ).hasMatch(scope.words);
      if (attemptedLog &&
          RegExp(r'\b(mmol|kpa|mmhg|mg|dl)\b|^(log|record|save) ')
              .hasMatch(scope.words)) {
        return _clarifyVital(sw);
      }
      return null;
    }
    final val = double.tryParse(reading.group(1)!);
    if (val == null) return null;
    if (!scope.named && needsSelfProfile(lower, target)) {
      return _clarifyProfile(lang, sw);
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await localDb.getVitals(target.id, type: 'sugar');
    final record = VitalRecord(
      id: HecwaId.prefixed('vital_loc'),
      profileId: target.id,
      type: 'sugar',
      value: val,
      unit: 'mg/dL',
      source: 'chat',
      note: 'Logged via On-Device Hecwa',
      takenAt: now,
      updatedAt: now,
    );
    await syncService.saveVital(record);
    final insight = VitalTrendEvaluator.evaluate([...existing, record]);
    final firstName = target.name.split(' ').first;
    final summary = VitalLoggedSummary(
      type: 'sugar',
      value: val,
      unit: 'mg/dL',
      deltaNote: insight?.guidanceNote ?? 'Saved to $firstName\'s Sehat File.',
      isConcerning: insight?.isElevated ?? (val >= 160),
    );

    return LocalIntentOutcome(
      title: 'Logged Sugar ${val.toInt()} mg/dL',
      reply: _tr(
        lang,
        en: 'Saved $firstName\'s blood sugar (${val.toInt()} mg/dL) to Sehat File. ${summary.deltaNote}',
        ur: '$firstName کی بلڈ شوگر (${val.toInt()} mg/dL) صحت فائل میں محفوظ کر لی گئی ہے۔ ${summary.deltaNote}',
        urLatn:
            '$firstName ki blood sugar (${val.toInt()} mg/dL) Sehat File mein save ho gayi hai. ${summary.deltaNote}',
        ps: 'د $firstName د وینې شکر (${val.toInt()} mg/dL) په روغتیا فایل کې خوندي شو. ${summary.deltaNote}',
        hi: '$firstName का ब्लड शुगर (${val.toInt()} mg/dL) सेहत फ़ाइल में सेव कर दिया गया है। ${summary.deltaNote}',
      ),
      toolName: 'local_vital_log',
      traceSummary: 'Sugar ${val.toInt()} mg/dL saved & queued for sync',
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
  }) async {
    final mark = RegExp(r'^mark (.*?)\b(taken|skipped)(.*)$').firstMatch(lower);
    final take = RegExp(r'^(?:i (?:just )?took|took|take (?=next ))\s*(.+)$')
        .firstMatch(lower);
    final skip = RegExp(r'^(?:skip|(?:i )?skipped) (.+)$').firstMatch(lower);
    final localPhrase = RegExp(r'^(?:dawai le li|دوائی لے لی)$')
        .hasMatch(lower);
    if (mark == null && take == null && skip == null && !localPhrase) {
      return null;
    }
    final wantsTake = skip == null && mark?.group(2) != 'skipped';
    final subject = mark == null
        ? take?.group(1) ?? skip?.group(1) ?? ''
        : [mark.group(1), mark.group(3)].join(' ').trim();

    LocalIntentOutcome clarify() => LocalIntentOutcome(
      title: 'Which dose?',
      reply: _tr(
        lang,
        en: 'Which medicine and scheduled time today do you mean? Please include both. No dose was changed.',
        ur: 'آج کس دوا کی کون سی خوراک؟ دوا کا نام اور مقررہ وقت بتائیں۔ کوئی تبدیلی نہیں ہوئی۔',
        urLatn: 'Aaj kis dawa ki kaunsi dose? Naam aur waqt batayein. Koi tabdeeli nahi hui.',
        ps: 'نن کوم درمل او کوم وخت؟ نوم او وخت ووایاست. بدلون نه دی شوی.',
        hi: 'आज किस दवा की कौन सी खुराक? नाम और तय समय बताएं। कोई बदलाव नहीं हुआ।',
      ),
      toolName: 'local_dose_clarification',
      traceSummary: 'No unique pending dose selected',
      durationMs: sw.elapsedMilliseconds,
    );
    final scope = await _scopeCommand(subject, activeProfile);
    if (scope == null) return clarify();
    final target = scope.profile;
    final meds = await localDb.getMedications(target.id);
    final logs = await localDb.getDoseLogs(target.id);
    final today = DateTime.now();
    final slots = TrackerAnalytics.buildSlotsForDate(
      medications: _scheduledOn(meds, today),
      logs: logs,
      date: today,
    );
    final words = scope.words.replaceAll(RegExp(r'\s+'), ' ');
    // Do not intercept a health statement such as "I took X and feel sick".
    final matches = slots.where((slot) => _matchesDose(words, slot)).toList();
    if (matches.isEmpty && take != null && !words.contains('dose')) return null;
    if (!scope.named && needsSelfProfile(lower, target)) {
      return _clarifyProfile(lang, sw);
    }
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

    final candidates = matches
        .where((s) => !s.isTaken && !s.isSkipped)
        .toList();
    if (candidates.isEmpty) return clarify();
    // "Next" can choose the earliest pending time, never break a tie
    // between two medicines. Otherwise require one unique scheduled slot.
    if (RegExp(r'\bnext\b').hasMatch(words)) {
      final earliest = candidates.first.time;
      candidates.removeWhere((slot) => slot.time != earliest);
    } else if (matches.length != 1) {
      return clarify();
    }
    if (candidates.length != 1) return clarify();
    final slot = candidates.single;
    final status = wantsTake ? 'taken' : 'skipped';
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

  bool _matchesDose(String words, ScheduledDoseSlot slot) {
    var rest = words;
    final med = slot.medication;
    for (final label in [med.brand, med.salt]) {
      if (label.trim().isEmpty) continue;
      final pattern = _namePattern(label.toLowerCase().trim());
      if (!pattern.hasMatch(rest)) continue;
      rest = rest.replaceFirst(pattern, ' ');
      if (med.strength.trim().isNotEmpty) {
        rest = rest.replaceFirst(
          _namePattern(med.strength.toLowerCase().trim()),
          ' ',
        );
      }
      break;
    }

    final time = RegExp(r'\b(\d{1,2})(?::([0-5]\d))?\s*(am|pm)?\b')
        .firstMatch(rest);
    if (time != null) {
      var hour = int.parse(time.group(1)!);
      final suffix = time.group(3);
      if (suffix != null) {
        if (hour == 0 || hour > 12) return false;
        hour = hour % 12 + (suffix == 'pm' ? 12 : 0);
      } else if (time.group(2) == null) {
        return false; // A bare number might be a dose quantity.
      }
      final hhmm =
          '${hour.toString().padLeft(2, '0')}:${time.group(2) ?? '00'}';
      if (slot.time != hhmm) return false;
      rest = rest.replaceRange(time.start, time.end, ' ');
    }
    final period = RegExp(
      r'\b(morning|afternoon|evening|night|subah|dopahar|raat)\b',
    ).firstMatch(rest);
    if (period != null) {
      final expected = switch (period.group(1)) {
        'morning' || 'subah' => 'Subah',
        'afternoon' || 'dopahar' => 'Dopahar',
        _ => 'Raat',
      };
      if (slot.periodLabel != expected) return false;
      rest = rest.replaceRange(period.start, period.end, ' ');
    }
    // An unknown name, date, second time or conflicting qualifier must
    // remain unmatched. In particular, never drop back to the first dose.
    return rest
        .replaceAll(
          RegExp(
            r'\b(?:as|at|for|of|the|my|dose|medicine|medication|next|today)\b',
          ),
          '',
        )
        .trim()
        .isEmpty;
  }

  LocalIntentOutcome? _matchNavigation(String lower, Stopwatch sw) {
    final name = RegExp(r'^(?:open|go to|show|navigate to) (?:my |the )?(.+)$')
        .firstMatch(lower)
        ?.group(1);
    final screen = switch (name) {
      'scan' ||
      'scan report' ||
      'prescription' ||
      'parchi' => ('/scan', 'Scan'),
      'tracker' ||
      'medicine tracker' ||
      'schedule' => ('/tracker', 'Medicine Tracker'),
      'sehat file' ||
      'vault' ||
      'records' ||
      'vitals' => ('/records', 'Sehat File'),
      'settings' => ('/settings', 'Settings'),
      'home' || 'dashboard' => ('/home', 'Home'),
      'profile' || 'family' => ('/profile', 'Profile'),
      'notifications' || 'reminders' => ('/notifications', 'Notifications'),
      'assistant' || 'chat' || 'full chat' => ('/assistant', 'Assistant'),
      _ => null,
    };
    if (screen == null) return null;
    return LocalIntentOutcome(
      title: 'Opening ${screen.$2}',
      reply: 'Opening ${screen.$2}.',
      toolName: 'local_navigation',
      traceSummary: 'Route → ${screen.$1}',
      durationMs: sw.elapsedMilliseconds,
      navigateToRoute: screen.$1,
    );
  }
}

final localIntentRouterProvider = Provider<LocalIntentRouter>((ref) {
  return LocalIntentRouter(
    localDb: ref.watch(localDbProvider),
    syncService: ref.watch(syncServiceProvider),
  );
});
