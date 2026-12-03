import '../models/hecwa_models.dart';
import '../utils/hecwa_id.dart';

/// Validated profile age update extracted from natural conversation
/// (e.g. "My age was 55, but now I am 56.").
class ProfileAgeUpdate {
  const ProfileAgeUpdate({
    required this.newAge,
    this.previousAge,
  });

  final int newAge;
  final int? previousAge;
}

/// Output of [HealthMemoryEngine.extract] for one user turn.
class MemoryExtractionResult {
  const MemoryExtractionResult({
    this.ageUpdate,
    this.autoSaveMemories = const [],
    this.consentRequiredMemories = const [],
  });

  static const empty = MemoryExtractionResult();

  final ProfileAgeUpdate? ageUpdate;

  /// Non-sensitive memories (e.g. routine symptom timelines, condition changes)
  /// eligible for immediate local SQLite storage & online sync.
  final List<HealthMemoryRecord> autoSaveMemories;

  /// Sensitive memories (diagnoses, allergies, mental/reproductive health) that
  /// MUST obtain explicit user consent before persisting.
  final List<HealthMemoryRecord> consentRequiredMemories;

  bool get hasAnything =>
      ageUpdate != null ||
      autoSaveMemories.isNotEmpty ||
      consentRequiredMemories.isNotEmpty;
}

/// Deterministic, 100% offline-capable Health Memory Extraction & Retrieval Engine.
///
/// Design goals:
/// - Runs in <2ms on-device with zero network dependency so Offline AI and Online
///   AI share identical intelligent memory behavior.
/// - Distinguishes concrete personal health facts from questions, hypothetical
///   examples, uncertain guesses, and casual small talk.
/// - Gates sensitive memories (allergies, chronic diagnoses, pregnancy, mental
///   health) behind explicit user consent (`userConfirmed: false` until approved).
/// - Retrieves relevant dated memories accurately for recall queries such as
///   "What did I tell you about my headache last week?" and injects compact memory
///   context into both Offline Gemma and Online Gemini prompts.
class HealthMemoryEngine {
  HealthMemoryEngine._();

  static final RegExp _questionStart = RegExp(
    r'^(?:what|when|where|why|how|who|which|can|could|should|would|will|do|does|did|is|are|am|was|were|tell\s+me|show\s+me|explain|list|give\s+me|remind\s+me)\b',
    caseSensitive: false,
  );

  static final RegExp _hypotheticalOrExample = RegExp(
    r'\b(for\s+example|e\.g\.|suppose|imagine|hypothetically|what\s+if|if\s+someone|if\s+a\s+person|let.?s\s+say|just\s+an\s+example|in\s+case\s+someone)\b',
    caseSensitive: false,
  );

  static final RegExp _uncertainMarker = RegExp(
    r'\b(maybe|might\s+have|might\s+be|not\s+sure|perhaps|possibly|guessing|wonder\s+if|probably\s+not|could\s+be\s+nothing)\b',
    caseSensitive: false,
  );

  static final RegExp _recallPattern = RegExp(
    r'(what\s+did\s+i\s+(?:tell|say|mention|report)|do\s+you\s+remember|did\s+i\s+(?:tell|mention|say)|remind\s+me\s+what\s+i\s+(?:told|said|mentioned)|what\s+do\s+you\s+remember\s+about|my\s+saved\s+memor|what\s+have\s+i\s+told\s+you|maine\s+kya\s+bataya|میں\s+نے\s+کیا\s+بتایا)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _firstPerson = RegExp(
    r'\b(i|my|me|myself|mine|ammi|abbu|abu|mother|father|mama|papa)\b|مجھے|میرا|میری|میں|امی|ابو',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _resolvedPattern = RegExp(
    r'\b(gone|resolved|recovered|completely\s+better|no\s+longer|stopped|cleared\s+up|disappeared|theek\s+ho\s+gay|bilkul\s+theek)\b|ٹھیک\s*ہو\s*گی|ختم\s*ہو\s*گی',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _improvedPattern = RegExp(
    r'\b(feel\s+better|feeling\s+better|much\s+better|better\s+today|better\s+now|improving|improved|less\s+pain|eased|subsiding|behtar|kafi\s+behtar)\b|بہتر\s*(?:ہوں|ہے|محسوس)',
    caseSensitive: false,
    unicode: true,
  );

  /// Known everyday symptom topics mapped to canonical topic keys.
  static const Map<String, List<String>> _symptomTopics = {
    'headache': ['headache', 'migraine', 'sar dard', 'sir dard', 'سر درد', 'سر میں درد'],
    'fever': ['fever', 'temperature', 'bukhar', 'بخار', 'बुखार'],
    'cough': ['cough', 'khansi', 'کھانسی', 'खांसी'],
    'cold': ['cold', 'flu', 'runny nose', 'zukam', 'nazla', 'زکام', 'نزلہ'],
    'stomach pain': ['stomach pain', 'stomach ache', 'acidity', 'gastric', 'pet dard', 'pet mein dard', 'معدے میں درد', 'پیٹ درد'],
    'back pain': ['back pain', 'lower back', 'kamar dard', 'کمر درد'],
    'joint pain': ['joint pain', 'knee pain', 'ghutne', 'جوڑوں کا درد'],
    'dizziness': ['dizzy', 'dizziness', 'vertigo', 'chakkar', 'چکر'],
    'nausea': ['nausea', 'vomiting', 'ulti', 'matli', 'متلی', 'الٹی'],
    'fatigue': ['fatigue', 'tiredness', 'weakness', 'kamzori', 'thakan', 'کمزوری'],
    'sore throat': ['sore throat', 'throat pain', 'gala kharab', 'گلا خراب'],
    'insomnia': ['insomnia', 'cannot sleep', "can't sleep", 'trouble sleeping', 'neend nahi', 'نیند نہیں'],
    'rash': ['rash', 'skin allergy', 'itching', 'kharish', 'خارش'],
    'body ache': ['body ache', 'body pain', 'jism mein dard', 'جسم میں درد'],
  };

  /// Sensitive diagnoses/conditions requiring explicit user consent before saving.
  static const Map<String, List<String>> _sensitiveConditions = {
    'diabetes': ['diabetes', 'diabetic', 'type 2 diabetes', 'type 1 diabetes', 'شوگر کی بیماری'],
    'hypertension': ['hypertension', 'high blood pressure', 'chronic bp'],
    'asthma': ['asthma', 'دما'],
    'thyroid disorder': ['thyroid', 'hypothyroid', 'hyperthyroid'],
    'kidney disease': ['kidney disease', 'renal disease', 'ckd'],
    'heart disease': ['heart disease', 'coronary', 'arrhythmia'],
    'hepatitis': ['hepatitis', 'hep b', 'hep c'],
    'pregnancy': ['pregnant', 'pregnancy', 'حاملہ'],
    'depression': ['depression', 'depressed'],
    'anxiety disorder': ['anxiety disorder', 'panic attacks', 'chronic anxiety'],
    'epilepsy': ['epilepsy', 'seizures'],
    'cancer': ['cancer', 'tumor', 'chemotherapy'],
  };

  static const Set<String> _stopWords = {
    'what', 'did', 'tell', 'you', 'about', 'my', 'the', 'and', 'for', 'with',
    'that', 'this', 'have', 'had', 'has', 'was', 'were', 'are', 'but', 'now',
    'say', 'said', 'remember', 'mention', 'mentioned', 'last', 'week', 'today',
    'yesterday', 'days', 'ago', 'please', 'can', 'could', 'from', 'been',
    'feeling', 'feel', 'some', 'very', 'just', 'still', 'also', 'when', 'how',
    'does', 'your', 'our', 'her', 'his', 'she', 'him', 'they', 'their',
  };

  static bool isMemoryRecallQuery(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;
    return _recallPattern.hasMatch(trimmed);
  }

  /// Extracts validated profile age updates, non-sensitive symptom/condition
  /// memories, and consent-gated sensitive health memories from [message].
  static MemoryExtractionResult extract(
    String message, {
    required FamilyProfile profile,
    DateTime? now,
  }) {
    final trimmed = message.trim();
    if (trimmed.length < 6) return MemoryExtractionResult.empty;

    // 1. Filter out questions, recall queries, hypothetical examples, and uncertain remarks.
    if (trimmed.endsWith('?') ||
        _questionStart.hasMatch(trimmed) ||
        isMemoryRecallQuery(trimmed) ||
        _hypotheticalOrExample.hasMatch(trimmed) ||
        _uncertainMarker.hasMatch(trimmed)) {
      return MemoryExtractionResult.empty;
    }

    final clock = now ?? DateTime.now();
    final nowMs = clock.millisecondsSinceEpoch;
    final lower = trimmed.toLowerCase();

    // 2. Profile Age Update (e.g., "My age was 55, but now I am 56." / "I turned 56")
    final ageUpdate = _extractAgeUpdate(trimmed, profile);

    // Must be personal/family context for health memory extraction.
    final isPersonal = _firstPerson.hasMatch(trimmed) || ageUpdate != null;
    if (!isPersonal) {
      return MemoryExtractionResult.empty;
    }

    final autoSave = <HealthMemoryRecord>[];
    final consentRequired = <HealthMemoryRecord>[];

    // 3. Sensitive Allergy extraction (requires consent)
    final allergyMatch = RegExp(
      r'(?:i\s+am\s+allergic\s+to|i\s+have\s+(?:an?\s+)?(?:severe\s+)?allergy\s+to|my\s+allergy\s+is|allergic\s+to)\s+([a-zA-Z0-9\s-]{2,40})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (allergyMatch != null) {
      final rawAllergen = allergyMatch
          .group(1)!
          .split(RegExp(r'[.,;!?]|\band\b|\bbut\b', caseSensitive: false))
          .first
          .trim();
      if (rawAllergen.length >= 2 &&
          !profile.allergies.any(
            (a) => a.toLowerCase() == rawAllergen.toLowerCase(),
          )) {
        final allergen = _titleCase(rawAllergen);
        consentRequired.add(
          HealthMemoryRecord(
            id: HecwaId.prefixed('mem'),
            profileId: profile.id,
            category: 'allergy',
            topic: allergen.toLowerCase(),
            summary: 'Reported allergy to $allergen.',
            status: 'active',
            recordedDate: formatIsoDate(clock),
            isSensitive: true,
            userConfirmed: false,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
      }
    }

    // 4. Sensitive Chronic Condition / Diagnosis extraction (requires consent)
    final statesCondition = RegExp(
      r'\b(diagnosed\s+with|i\s+have|i\s+am|i.?m|suffering\s+from|doctor\s+told\s+me\s+i\s+have|confirmed)\b|مجھے|حاملہ',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(lower);
    if (statesCondition &&
        !RegExp(r'\b(do\s+not\s+have|don.?t\s+have|no\s+history\s+of|not\s+pregnant|negative\s+for)\b')
            .hasMatch(lower)) {
      for (final entry in _sensitiveConditions.entries) {
        final matched = entry.value.any((kw) => _containsKeyword(lower, kw));
        if (!matched) continue;
        final alreadyOnProfile = profile.conditions.any(
          (c) =>
              c.toLowerCase().contains(entry.key) ||
              entry.key.contains(c.toLowerCase()),
        );
        if (alreadyOnProfile) continue;
        consentRequired.add(
          HealthMemoryRecord(
            id: HecwaId.prefixed('mem'),
            profileId: profile.id,
            category: 'condition',
            topic: entry.key,
            summary: 'Reported ${_titleCase(entry.key)}: "${_clip(trimmed, 180)}".',
            status: 'active',
            recordedDate: formatIsoDate(clock),
            isSensitive: true,
            userConfirmed: false,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
        break; // Keep at most one primary sensitive condition prompt per turn.
      }
    }

    // 5. Routine Symptom & Condition Change extraction (auto-saved locally & synced)
    final matchedSymptoms = <String>[];
    for (final entry in _symptomTopics.entries) {
      if (entry.value.any((kw) => _containsKeyword(lower, kw))) {
        matchedSymptoms.add(entry.key);
      }
    }

    if (matchedSymptoms.isNotEmpty) {
      final eventDate = _resolveEventDate(lower, clock);
      final status = _resolveSymptomStatus(lower);
      final eventDateStr = formatIsoDate(eventDate);
      final todayStr = formatIsoDate(clock);
      final mentionsTodayChange =
          (status == 'improved' || status == 'resolved') &&
          lower.contains('today');

      for (final topic in matchedSymptoms.take(2)) {
        final summary = _buildSymptomSummary(
          topic: topic,
          rawMessage: trimmed,
          status: status,
          eventDateStr: eventDateStr,
          todayStr: todayStr,
          mentionsTodayChange: mentionsTodayChange,
        );
        autoSave.add(
          HealthMemoryRecord(
            id: HecwaId.prefixed('mem'),
            profileId: profile.id,
            category: 'symptom',
            topic: topic,
            summary: summary,
            status: status,
            recordedDate: mentionsTodayChange ? todayStr : eventDateStr,
            isSensitive: false,
            userConfirmed: true,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
      }
    }

    return MemoryExtractionResult(
      ageUpdate: ageUpdate,
      autoSaveMemories: autoSave,
      consentRequiredMemories: consentRequired,
    );
  }

  /// Extracts a validated profile age update from natural statements like:
  /// - "My age was 55, but now I am 56."
  /// - "I turned 56 today"
  /// - "My age is 56" / "Update my age to 56"
  static ProfileAgeUpdate? extractAgeUpdate(
    String message,
    FamilyProfile profile,
  ) => _extractAgeUpdate(message.trim(), profile);

  static ProfileAgeUpdate? _extractAgeUpdate(
    String text,
    FamilyProfile profile,
  ) {
    if (text.endsWith('?') || _hypotheticalOrExample.hasMatch(text)) {
      return null;
    }

    // Pattern A: "My age was 55, but now I am 56" / "I was 55, now 56"
    final transition = RegExp(
      r'(?:my\s+age\s+was|i\s+was)\s+(\d{1,3})\b[^.\n]{0,40}?\b(?:now\s+(?:i\s+am|i.?m|it.?s|is)?\s*|turned\s+)(\d{1,3})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (transition != null) {
      final prev = int.tryParse(transition.group(1)!);
      final next = int.tryParse(transition.group(2)!);
      if (next != null && next >= 1 && next <= 120) {
        return ProfileAgeUpdate(newAge: next, previousAge: prev);
      }
    }

    // Pattern B: "I turned 56" / "I just turned 56"
    final turned = RegExp(
      r'\b(?:i\s+(?:just\s+)?turned|my\s+age\s+(?:is\s+now|is|updated\s+to)|(?:update|change|set)\s+my\s+age\s+to)\s+(\d{1,3})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (turned != null) {
      final next = int.tryParse(turned.group(1)!);
      if (next != null && next >= 1 && next <= 120) {
        return ProfileAgeUpdate(newAge: next, previousAge: profile.age);
      }
    }

    // Pattern C: "I am 56 years old" / "I'm 56 years old" / Roman Urdu / Urdu
    final yearsOld = RegExp(
      r'(?:\b(?:i\s+am|i.?m)\s+(\d{1,3})\s*(?:years?\s*old|yrs?\s*old)\b|(?:meri\s+umar|میری\s+عمر)\s*(?:ab\s+)?(\d{1,3}))',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    if (yearsOld != null) {
      final raw = yearsOld.group(1) ?? yearsOld.group(2);
      final next = raw != null ? int.tryParse(raw) : null;
      if (next != null && next >= 1 && next <= 120 && next != profile.age) {
        return ProfileAgeUpdate(newAge: next, previousAge: profile.age);
      }
    }

    return null;
  }

  /// Searches saved confirmed memories by topic, keyword overlap, date window,
  /// and recency — works identically offline and online.
  static List<HealthMemoryRecord> retrieveRelevant(
    String query,
    List<HealthMemoryRecord> memories, {
    DateTime? now,
    int limit = 5,
  }) {
    final confirmed = memories.where((m) => m.userConfirmed).toList();
    if (confirmed.isEmpty) return const [];

    final clock = now ?? DateTime.now();
    final lower = query.toLowerCase();
    final tokens = _tokenize(lower);
    final dateWindow = _extractDateWindow(lower, clock);

    final scored = <({HealthMemoryRecord record, double score})>[];
    for (final mem in confirmed) {
      double score = 0;
      final topicLower = mem.topic.toLowerCase();
      final summaryLower = mem.summary.toLowerCase();
      final catLower = mem.category.toLowerCase();

      // 1. Direct topic mention gets highest score.
      if (topicLower.length >= 3 && lower.contains(topicLower)) {
        score += 12;
      }

      // 2. Canonical symptom alias match (e.g. "migraine" matches "headache").
      final aliases = _symptomTopics[topicLower];
      if (aliases != null && aliases.any((a) => _containsKeyword(lower, a))) {
        score += 10;
      }

      // 3. Keyword overlap across topic, summary, category, and status.
      for (final token in tokens) {
        if (topicLower.contains(token)) score += 4;
        if (summaryLower.contains(token)) score += 2.5;
        if (catLower.contains(token) || mem.status.toLowerCase() == token) {
          score += 2;
        }
      }

      // 4. Relative timeframe matching ("yesterday", "last week", "this week", "today").
      final memDate = DateTime.tryParse(mem.recordedDate);
      if (dateWindow != null && memDate != null) {
        final inWindow =
            !memDate.isBefore(dateWindow.start) &&
            !memDate.isAfter(dateWindow.end);
        if (inWindow) {
          score += 5;
        } else if (score > 0) {
          // Slight penalty if topic matched but outside asked timeframe; still keep
          // it discoverable so user gets helpful context instead of blank silence.
          score -= 1.5;
        }
      }

      if (score > 0) {
        scored.add((record: mem, score: score));
      }
    }

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return b.record.updatedAt.compareTo(a.record.updatedAt);
    });

    if (scored.isNotEmpty) {
      return scored.take(limit).map((e) => e.record).toList();
    }

    // If user asked a general recall query ("what do you remember about me?"),
    // return the most recent confirmed memories.
    if (isMemoryRecallQuery(query)) {
      final recent = List<HealthMemoryRecord>.from(confirmed)
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return recent.take(limit).toList();
    }

    return const [];
  }

  /// Formats relevant health memories concisely for injection into Offline Gemma
  /// and Online Gemini system prompts.
  static String formatMemoriesForPrompt(
    List<HealthMemoryRecord> memories, {
    int maxItems = 6,
  }) {
    final confirmed = memories.where((m) => m.userConfirmed).take(maxItems);
    if (confirmed.isEmpty) return 'None recorded yet';
    return confirmed
        .map(
          (m) => '[${m.recordedDate} · ${m.category}/${m.status}] '
              '${m.topic}: ${m.summary}',
        )
        .join(' | ');
  }

  /// Builds an accurate, grounded recall answer directly from saved SQLite memories.
  static String buildRecallReply({
    required String query,
    required FamilyProfile profile,
    required List<HealthMemoryRecord> matches,
    required String languageCode,
  }) {
    final firstName = profile.name.split(' ').first;
    if (matches.isEmpty) {
      return switch (languageCode) {
        'ur' =>
          'مجھے $firstName کی محفوظ ہیلتھ میموری میں اس موضوع کا کوئی پرانا ریکارڈ نہیں ملا۔ اگر آپ چاہیں تو ابھی بتا دیں، میں اسے محفوظ کر لوں گا۔',
        'ur-Latn' =>
          'Mujhe $firstName ki saved health memory mein is topic ka koi purana record nahi mila. Aap abhi bata dein, main save kar loon ga.',
        'ps' =>
          'د $firstName په خوندي روغتیا حافظه کې د دې موضوع پخوانی ریکارډ ونه موندل شو.',
        'hi' =>
          'मुझे $firstName की सेव हेल्थ मेमोरी में इस विषय का कोई पुराना रिकॉर्ड नहीं मिला।',
        _ =>
          'I could not find a saved memory matching that for $firstName yet. Share any symptom, date, or profile update and I will remember it for you.',
      };
    }

    final bullets = matches
        .map(
          (m) => '• ${m.recordedDate} (${_prettyStatus(m.status)}): ${m.summary}',
        )
        .join('\n');

    return switch (languageCode) {
      'ur' => '$firstName کی محفوظ ہیلتھ میموری کے مطابق آپ نے یہ بتایا تھا:\n\n$bullets',
      'ur-Latn' =>
        '$firstName ki saved health memory ke mutabiq aapne yeh bataya tha:\n\n$bullets',
      'ps' => 'د $firstName د خوندي روغتیا حافظې له مخې تاسو دا ویلي وو:\n\n$bullets',
      'hi' => '$firstName की सेव हेल्थ मेमोरी के अनुसार आपने यह बताया था:\n\n$bullets',
      _ =>
        'Here is what I saved in $firstName\'s health memory:\n\n$bullets',
    };
  }

  static String formatIsoDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime _resolveEventDate(String lower, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final daysAgoMatch = RegExp(r'(\d{1,2})\s+days?\s+ago').firstMatch(lower);
    if (daysAgoMatch != null) {
      final days = int.tryParse(daysAgoMatch.group(1)!) ?? 0;
      if (days > 0 && days <= 90) {
        return today.subtract(Duration(days: days));
      }
    }
    if (lower.contains('yesterday') ||
        RegExp(r'\bkal\b').hasMatch(lower) ||
        lower.contains('کل')) {
      return today.subtract(const Duration(days: 1));
    }
    if (lower.contains('last week') || lower.contains('pichle hafte')) {
      return today.subtract(const Duration(days: 7));
    }
    if (lower.contains('last month')) {
      return today.subtract(const Duration(days: 30));
    }
    return today;
  }

  static ({DateTime start, DateTime end})? _extractDateWindow(
    String lower,
    DateTime now,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    if (lower.contains('yesterday')) {
      final y = today.subtract(const Duration(days: 1));
      return (start: y, end: today);
    }
    if (lower.contains('today')) {
      return (start: today, end: today);
    }
    if (lower.contains('last week') || lower.contains('past week')) {
      return (
        start: today.subtract(const Duration(days: 14)),
        end: today.subtract(const Duration(days: 1)),
      );
    }
    if (lower.contains('this week')) {
      return (start: today.subtract(const Duration(days: 7)), end: today);
    }
    if (lower.contains('last month')) {
      return (start: today.subtract(const Duration(days: 45)), end: today);
    }
    return null;
  }

  static String _resolveSymptomStatus(String lower) {
    if (_resolvedPattern.hasMatch(lower)) return 'resolved';
    if (_improvedPattern.hasMatch(lower)) return 'improved';
    return 'active';
  }

  static String _buildSymptomSummary({
    required String topic,
    required String rawMessage,
    required String status,
    required String eventDateStr,
    required String todayStr,
    required bool mentionsTodayChange,
  }) {
    final cleanTopic = _titleCase(topic);
    if (mentionsTodayChange && eventDateStr != todayStr) {
      final changeWord = status == 'resolved'
          ? 'resolved'
          : 'feeling better / improved';
      return '$cleanTopic reported on $eventDateStr; by $todayStr $changeWord ("${_clip(rawMessage, 140)}").';
    }
    final statusDesc = switch (status) {
      'resolved' => 'resolved',
      'improved' => 'improving / feeling better',
      _ => 'reported',
    };
    return '$cleanTopic ($statusDesc on $eventDateStr): "${_clip(rawMessage, 150)}".';
  }

  static bool _containsKeyword(String haystackLower, String keyword) {
    final kw = keyword.toLowerCase();
    // Non-ASCII scripts don't always align with ASCII \b word boundaries.
    if (RegExp(r'[^\x00-\x7F]').hasMatch(kw)) {
      return haystackLower.contains(kw);
    }
    return RegExp('\\b${RegExp.escape(kw)}\\b').hasMatch(haystackLower);
  }

  static Set<String> _tokenize(String lower) {
    return lower
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3 && !_stopWords.contains(w))
        .toSet();
  }

  static String _prettyStatus(String status) => switch (status) {
    'improved' => 'Improving',
    'resolved' => 'Resolved',
    'updated' => 'Updated',
    _ => 'Active',
  };

  static String _titleCase(String input) {
    if (input.isEmpty) return input;
    return input
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }

  static String _clip(String text, int maxLen) {
    final singleLine = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (singleLine.length <= maxLen) return singleLine;
    return '${singleLine.substring(0, maxLen - 1).trim()}…';
  }
}
