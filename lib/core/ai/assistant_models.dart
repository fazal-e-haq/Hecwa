import 'package:flutter/foundation.dart';

import '../models/hecwa_models.dart';
import 'scan_analysis_models.dart';

/// Deterministic multilingual Emergency Red-Flag Gate (< 1 ms, works 100% offline).
/// Immediately guides life-threatening symptoms to the nearest Emergency Hospital.
class EmergencyRedFlagGate {
  EmergencyRedFlagGate._();

  // Match whole definition questions only. Keep this in sync with
  // functions/src/assistantEmergency.ts. Any extra clause cancels the exception.
  static final _definition = RegExp(
    r"^(?:what(?: is|['’]s) (?:a )?(?:stroke|heart attack)|(?:falij|dil ka daura) kya (?:hota )?hai|(?:فالج|دل کا دورہ) کیا (?:ہوتا )?ہے|فلج څه دی|دل کا دورہ کی اے|فالج ڇا آهي|दिल का दौरा क्या है)\s*[?؟.]?$",
    caseSensitive: false,
    unicode: true,
  );

  static final List<RegExp> _patterns = [
    RegExp(r'chest\s*pain|chest\s*tightness', caseSensitive: false),
    RegExp(r'heart\s*attack', caseSensitive: false),
    RegExp(
      r"can['’]?t\s*breathe|cannot\s*breathe|shortness\s*of\s*breath|severe\s*breathing|breathing\s*difficulty|gasping",
      caseSensitive: false,
    ),
    RegExp(r'faint(ing|ed)?|unconscious|passed\s*out', caseSensitive: false),
    RegExp(
      r'stroke|face\s*droop|slurred\s*speech|paralysis|sudden\s*weakness',
      caseSensitive: false,
    ),
    RegExp(
      r'heavy\s*bleeding|uncontrolled\s*bleeding|vomiting\s*blood|coughing\s*blood',
      caseSensitive: false,
    ),
    RegExp(
      r'suicid|self[\s-]*harm|kill\s*myself|overdose|poisoning',
      caseSensitive: false,
    ),
    // Urdu script
    RegExp(
      r'سینے\s*میں\s*درد|دل\s*کا\s*دورہ|سانس\s*بند|سانس\s*نہیں|بے\s*ہوش|فالج|بہت\s*خون|خودکشی',
      unicode: true,
    ),
    // Roman Urdu
    RegExp(
      r'seene\s*mein\s*dard|dil\s*ka\s*daura|saans\s*nahi|saans\s*band|behosh|falij|bohat\s*khoon',
      caseSensitive: false,
    ),
    // Pashto script
    RegExp(
      r'د\s*سینې\s*درد|ساه\s*بنده|ساه\s*نه|بې\s*هوشه|فلج|ډېره\s*وینه',
      unicode: true,
    ),
    // Hindi script
    RegExp(
      r'सीने\s*में\s*दर्द|सांस\s*नहीं|बेहोश|दिल\s*का\s*दौरा',
      unicode: true,
    ),
  ];

  static bool isEmergency(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty || _definition.hasMatch(trimmed)) return false;
    return _patterns.any((rx) => rx.hasMatch(trimmed));
  }

  static String localizedEmergencyReply(String languageCode) {
    switch (languageCode) {
      case 'ur':
        return 'یہ علامات سنگین ایمرجنسی ہو سکتی ہیں۔ براہ کرم فوراً قریبی ایمرجنسی ہسپتال جائیں۔ انتظار نہ کریں۔';
      case 'ps':
        return 'دا نښې ممکن جدي بیړنۍ حالت وي. مهرباني وکړئ سمدستي نږدې بیړني روغتون ته لاړ شئ.';
      case 'pa':
        return 'ایہ نشانیاں ایمرجنسی ہو سکدیاں نیں۔ فوراً ایمرجنسی طبی مدد لو۔';
      case 'sd':
        return 'اهي علامتون هنگامي ٿي سگهن ٿيون. فوراً هنگامي طبي مدد وٺو.';
      case 'hi':
        return 'ये लक्षण गंभीर आपातकाल हो सकते हैं। कृपया तुरंत नजदीकी अस्पताल के इमरजेंसी वार्ड में जाएं।';
      case 'ur-Latn':
        return 'Yeh alamat emergency ho sakti hain. Barah-e-karam foran qareebi Emergency Hospital jayein. Intezaar na karein.';
      default:
        return 'These symptoms may indicate a life-threatening emergency. Please go to the nearest Emergency Room right now.';
    }
  }
}

/// Fast deterministic offline Health-Only Topic Guard.
/// Politely declines clearly non-health queries (cricket, politics, coding, movies)
/// when operating offline (online Cloud Gemini enforces this via system instructions too).
class HealthTopicGuard {
  HealthTopicGuard._();

  static final List<RegExp> _offTopicPatterns = [
    RegExp(
      r'کرکٹ|موسم کی پیشگوئی|فلم کی کہانی|کرپٹو|کرکټ|राजनीति|क्रिकेट|फिल्म की कहानी',
      unicode: true,
    ),
    RegExp(
      r'\b(cricket|ipl|psl|fifa|football|match\s*score|world\s*cup|babar\s*azam)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(python|javascript|flutter\s*code|write\s*code|algorithm|html|sql\s*query|program)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(movie|netflix|song|lyrics|actor|celebrity|drama\s*episode)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(election|prime\s*minister|politics|crypto|bitcoin|stock\s*price|dollar\s*rate)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(capital\s*of|who\s*won|tell\s*me\s*a\s*joke|write\s*a\s*poem)\b',
      caseSensitive: false,
    ),
  ];

  static final _unrelatedRequests = RegExp(
    r'\b(?:write|tell|compose|generate|debug)\s+(?:me\s+)?(?:(?:a|an|some|the)\s+)?(?:joke|poem|lyrics|rap|python|javascript|sql|code)\b',
    caseSensitive: false,
  );

  static final RegExp _healthKeywords = RegExp(
    r'\b(pain|fever|sugar|bp|blood|pressure|medicines?|medican|medications?|capsules?|tablets?|doses?|dosage|drugs?|prescriptions?|serum|saline|infusion|report|vaccine|ointment|pharmacy|pharmacist|rash|injury|salt|allergy|allergies|allergic|doctor|clinic|hospital|lab|cbc|hba1c|cholesterol|paracetamol|acetaminophen|panadol|calpol|ibuprofen|brufen|metformin|glucophage|amoxicillin|omeprazole|risek|gaviscon|cetirizine|rigix|ors|nimkol|mg|mcg|vaccination|discharge|injured|swollen|swelling|bleeding|nausea|vomiting|pregnancy|pregnant|period|periods|anxiety|stress|depression|asthma|thyroid|diet|food|foods|fruit|fruits|vegetable|vegetables|meal|meals|breakfast|lunch|dinner|eat|eating|water|drink|calories|protein|fiber|iron|calcium|recommend|recommended|symptoms?|appointments?|schedule|khurak|vitamins?|vitals?|temperature|diarrhea|loose\s*motion|constipation|acidity|acid|heartburn|gas|gastric|reflux|gerd|indigestion|vomit|dizzy|dizziness|vertigo|hydration|dehydration|nutrition|fatigue|tired|weakness|aches?|hurts?|hurting|sore|throat|itching|itch|fracture|infection|exercise|walk|walking|fitness|meds|therapy|weight|sleep|insomnia|eye|eyes|skin|hair|kidney|liver|nurse|muscle|joint|back|neck|knee|breathe|breathing|cough|cold|flu|sneezing|stomach|head|headache|headec|migraine|heart|diabetes|insulin|anemia|age|years\s*old|turned|reading|readings|remember|memory|memories|profile|condition|conditions|better|worse|feeling|health|healthy|wellness|parchi|dawai|sehat|bimari|dard|bukhar|bukhaar|umar|khana|phal|sar\s*dard|sir\s*dard|tezabiyat|qabz|kabz|zukam|nazla|khansi|neend|chakkar|kamzori|kharish)\b|دوائی|دوا|شوگر|بلڈ|درد|بخار|ڈاکٹر|درمل|روغتون|نسخہ|صحت|روغتیا|راپور|درملنه|رپورٹ|عمر|سر\s*درد|چکر|تیزابیت|قبض|زکام|کھانسی|نیند|خوراک|پھل|کھانا|کلینک|रिपोर्ट|दवा|स्वास्थ्य|दर्द|बुखार|डॉक्टर|गोली|सिर\s*दर्द|एसिडिटी|खांसी|जुकाम|नींद|आहार|फल|खुराक|सेहत|शुगर',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _biologyKeywords = RegExp(
    r'\b(biology|biological|anatomy|physiology|cell|cells|mitochondri(?:a|on)|dna|rna|gene|genes|genetics|genome|protein|proteins|enzyme|enzymes|bacteria|virus|viruses|microbiology|pathology|pharmacology|clinical|medical|medicine|medic|nursing|surgeon|surgery|therapeutic|treatment|diagnosis|disease|diseases|immune|immunity|organ|organs|tissue|tissues|neuron|neurons|hormone|hormones|metabolism|epidemiology|public health|mbbs)\b',
    caseSensitive: false,
  );

  static bool mentionsHealth(String text) =>
      _healthKeywords.hasMatch(text) || _biologyKeywords.hasMatch(text);

  static final _followUp = RegExp(
    r'\b(this|that|these|it|those|why|how often|what about|explain|translate|yeh|iska|iski)\b|یہ|اس کا|اس کی|इस|यह|دا',
    caseSensitive: false,
  );

  static bool isHealthFollowUp(String text) => _followUp.hasMatch(text);

  static final RegExp _greetingPattern = RegExp(
    r'^(?:hi+|hello+|hey+|salam|salaam|assalam[\s-]*o[\s-]*alaikum|as[\s-]*salamu[\s-]*alaikum|aoa|namaste|good\s*(?:morning|afternoon|evening)|سلام|السلام\s*علیکم|ہیلو|नमस्ते)[\s!.,?]*$',
    caseSensitive: false,
    unicode: true,
  );

  static bool isGreeting(String text) => _greetingPattern.hasMatch(text.trim());

  static String localizedGreetingReply(String languageCode, String firstName) {
    final name = firstName.trim();
    final forName = name.isEmpty ? 'your family' : name;
    switch (languageCode) {
      case 'ur':
        return 'السلام علیکم! میں ہیکوا AI ہوں۔ آج $forName کی دوائیوں، رپورٹ یا صحت کے بارے میں کیسے مدد کروں؟';
      case 'ps':
        return 'سلام! زه هیکوا AI یم. نن د $forName د درملو، راپور یا روغتیا په اړه څنګه مرسته کولی شم؟';
      case 'hi':
        return 'नमस्ते! मैं हेक्वा AI हूँ। आज $forName की दवाइयों, रिपोर्ट या सेहत में कैसे मदद करूँ?';
      case 'ur-Latn':
        return 'Assalam-o-Alaikum! Main Hecwa AI hoon. Aaj $forName ki dawaiyon, report ya sehat ke baare mein kaise madad karoon?';
      case 'pa':
        return 'سلام! میں ہیکوا AI واں۔ صحت بارے کی پچھنا چاہندے او؟';
      case 'sd':
        return 'سلام! مان هيڪوا AI آهيان. صحت بابت ڇا پڇڻ چاهيو ٿا؟';
      default:
        return 'Hello! I am Hecwa AI. How can I help with $forName\'s medicines, reports, or health today?';
    }
  }

  static bool isClearlyOffTopic(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;
    if (_greetingPattern.hasMatch(trimmed)) return false;
    if (_unrelatedRequests.hasMatch(trimmed)) return true;
    if (mentionsHealth(trimmed)) return false;
    return _offTopicPatterns.any((rx) => rx.hasMatch(trimmed));
  }

  static String localizedDeclineReply(String languageCode) {
    switch (languageCode) {
      case 'ur':
        return 'میں حیاتیات، طب، صحت اور علاج سے متعلق سوالات میں مدد کر سکتا ہوں۔ آپ کیا جاننا چاہتے ہیں؟';
      case 'ps':
        return 'زه د بیولوژۍ، طب او روغتیا په اړه مرسته کولی شم. څه پوښتنه لرئ؟';
      case 'hi':
        return 'मैं जीवविज्ञान, चिकित्सा और स्वास्थ्य से जुड़े सवालों में मदद कर सकता हूँ। आप क्या जानना चाहते हैं?';
      case 'ur-Latn':
        return 'Main biology, medical aur sehat ke sawalon mein madad kar sakta hoon. Aap kya janna chahte hain?';
      case 'pa':
        return 'میں حیاتیات، طب تے صحت بارے مدد کر سکدا واں۔ تسی کی جاننا چاہندے او؟';
      case 'sd':
        return 'مان حياتيات، طب ۽ صحت بابت مدد ڪري سگهان ٿو. توهان ڇا ڄاڻڻ چاهيو ٿا؟';
      default:
        return 'I can help with biology, medicine, health, reports, and care questions. What would you like to know?';
    }
  }
}

@immutable
class NearbyPlaceItem {
  const NearbyPlaceItem({
    required this.name,
    required this.address,
    this.rating,
    this.userRatingCount = 0,
    this.openNow,
    this.phone = '',
    required this.mapsUrl,
  });

  final String name;
  final String address;
  final double? rating;
  final int userRatingCount;
  final bool? openNow;
  final String phone;
  final String mapsUrl;

  factory NearbyPlaceItem.fromMap(Map<String, dynamic> map) {
    return NearbyPlaceItem(
      name: (map['name'] ?? 'Medical Facility').toString(),
      address: (map['address'] ?? '').toString(),
      rating: map['rating'] is num ? (map['rating'] as num).toDouble() : null,
      userRatingCount: map['userRatingCount'] is num
          ? (map['userRatingCount'] as num).toInt()
          : 0,
      openNow: map['openNow'] is bool ? map['openNow'] as bool : null,
      phone: (map['phone'] ?? '').toString(),
      mapsUrl: (map['mapsUrl'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'address': address,
    if (rating != null) 'rating': rating,
    'userRatingCount': userRatingCount,
    if (openNow != null) 'openNow': openNow,
    'phone': phone,
    'mapsUrl': mapsUrl,
  };
}

@immutable
class CareNavigationData {
  const CareNavigationData({
    required this.specialistType,
    this.discussionLabs = const [],
    this.nearbyQuery = '',
    this.doctorHandoverEn = '',
    this.nearbyPlaces = const [],
    this.placesSource = '',
  });

  final String specialistType;
  final List<String> discussionLabs;
  final String nearbyQuery;
  final String doctorHandoverEn;
  final List<NearbyPlaceItem> nearbyPlaces;
  final String placesSource;

  CareNavigationData copyWith({
    List<NearbyPlaceItem>? nearbyPlaces,
    String? placesSource,
  }) {
    return CareNavigationData(
      specialistType: specialistType,
      discussionLabs: discussionLabs,
      nearbyQuery: nearbyQuery,
      doctorHandoverEn: doctorHandoverEn,
      nearbyPlaces: nearbyPlaces ?? this.nearbyPlaces,
      placesSource: placesSource ?? this.placesSource,
    );
  }

  factory CareNavigationData.fromMap(Map<String, dynamic> map) {
    final labs = map['discussionLabs'];
    final places = map['nearbyPlaces'];
    return CareNavigationData(
      specialistType: (map['specialistType'] ?? 'General Physician').toString(),
      discussionLabs: labs is List
          ? labs.map((e) => e.toString()).toList()
          : const [],
      nearbyQuery: (map['nearbyQuery'] ?? '').toString(),
      doctorHandoverEn: (map['doctorHandoverEn'] ?? '').toString(),
      nearbyPlaces: places is List
          ? places
                .whereType<Map>()
                .map(
                  (e) => NearbyPlaceItem.fromMap(
                    e.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                )
                .toList()
          : const [],
      placesSource: (map['placesSource'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'specialistType': specialistType,
    'discussionLabs': discussionLabs,
    'nearbyQuery': nearbyQuery,
    'doctorHandoverEn': doctorHandoverEn,
    'nearbyPlaces': nearbyPlaces.take(5).map((p) => p.toMap()).toList(),
    'placesSource': placesSource,
  };
}

@immutable
class VitalLoggedSummary {
  const VitalLoggedSummary({
    required this.type,
    required this.value,
    this.secondaryValue,
    required this.unit,
    required this.deltaNote,
    required this.isConcerning,
  });

  final String type;
  final double value;
  final double? secondaryValue;
  final String unit;
  final String deltaNote;
  final bool isConcerning;

  String get formattedReading => type == 'bp' && secondaryValue != null
      ? '${value.toInt()}/${secondaryValue!.toInt()} $unit'
      : '${value.toStringAsFixed(value % 1 == 0 ? 0 : 1)} $unit';

  factory VitalLoggedSummary.fromMap(Map<String, dynamic> map) {
    return VitalLoggedSummary(
      type: (map['type'] ?? 'sugar').toString(),
      value: map['value'] is num ? (map['value'] as num).toDouble() : 0,
      secondaryValue: map['secondaryValue'] is num
          ? (map['secondaryValue'] as num).toDouble()
          : null,
      unit: (map['unit'] ?? 'mg/dL').toString(),
      deltaNote: (map['deltaNote'] ?? '').toString(),
      isConcerning: map['isConcerning'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
    'type': type,
    'value': value,
    if (secondaryValue != null) 'secondaryValue': secondaryValue,
    'unit': unit,
    'deltaNote': deltaNote,
    'isConcerning': isConcerning,
  };
}

/// Cross-language command detection for routing only. The backend decides if
/// the supplied topic is safe to send to public Search.
bool isExplicitAssistantLookup(String text) => RegExp(
  r'^(?:please\s+)?(?:search|look\s+up|google|(?:آن لائن\s+)?(?:تلاش کرو|تلاش کریں|سرچ کرو)|ويې لټوه|ڳوليو)(?=$|[\s:：,])',
  caseSensitive: false,
  unicode: true,
).hasMatch(text.trim());

enum AssistantSearchStatus {
  grounded('grounded'),
  unverified('unverified'),
  needsTopic('needs_topic');

  const AssistantSearchStatus(this.wire);
  final String wire;

  static AssistantSearchStatus? fromWire(Object? value) => switch (value) {
    'grounded' => grounded,
    'unverified' => unverified,
    'needs_topic' => needsTopic,
    _ => null,
  };
}

@immutable
class AssistantSource {
  const AssistantSource._(this.title, this.url);
  final String title;
  final Uri url;

  static List<AssistantSource> parseList(Object? value) {
    if (value is! List) return const [];
    const allowed = [
      'dra.gov.pk',
      'nih.org.pk',
      'nhsrc.gov.pk',
      'who.int',
      'nhs.uk',
      'fda.gov',
      'medlineplus.gov',
      'nih.gov',
      'cdc.gov',
      'ema.europa.eu',
      'vertexaisearch.cloud.google.com',
      'grounding-api-redirect.cloud.google.com',
    ];
    final sources = <AssistantSource>[];
    final seen = <Uri>{};
    for (final item in value.take(10)) {
      if (item is! Map || item['url'] is! String || item['title'] is! String) {
        continue;
      }
      final title = (item['title'] as String).trim();
      final rawUrl = item['url'] as String;
      if (title.isEmpty || title.length > 90 || rawUrl.length > 4096) continue;
      final uri = Uri.tryParse(rawUrl);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.userInfo.isNotEmpty ||
          uri.hasPort ||
          !allowed.any(
            (host) => uri.host == host || uri.host.endsWith('.$host'),
          ) ||
          !seen.add(uri)) {
        continue;
      }
      sources.add(AssistantSource._(title, uri));
      if (sources.length == 3) break;
    }
    return List.unmodifiable(sources);
  }

  Map<String, String> toMap() => {'title': title, 'url': url.toString()};
}

String assistantUnverifiedLookup(String language) => switch (language) {
  'ur' => 'میں اس تلاش کا نتیجہ قابلِ اعتماد ذرائع سے تصدیق نہیں کر سکا۔',
  'ur-Latn' =>
    'Main is search ka nateeja bharosemand sources se verify nahi kar saka.',
  'ps' => 'ما د دې لټون پایله له باوري سرچینو نه شوه تاییدولای.',
  'pa' => 'میں ایس تلاش دا نتیجہ بھروسے جوگ ذرائع توں پکا نہیں کر سکیا۔',
  'sd' => 'مان هن ڳولا جي نتيجي جي ڀروسي وارن ذريعن مان تصديق نه ڪري سگهيس.',
  'hi' => 'मैं भरोसेमंद स्रोतों से इस खोज की पुष्टि नहीं कर सका।',
  _ => 'I couldn’t verify this search with reliable sources.',
};

String assistantUnavailable(String language) => switch (language) {
  'ur' => 'Hecwa AI ابھی جواب نہیں دے سکا۔ براہ کرم دوبارہ کوشش کریں۔',
  'ur-Latn' => 'Hecwa AI abhi jawab nahi de saka. Dobara koshish karein.',
  'ps' => 'Hecwa AI اوس ځواب نه شي ورکولای. بیا هڅه وکړئ.',
  'pa' => 'Hecwa AI ہن جواب نہیں دے سکیا۔ فیر کوشش کرو۔',
  'sd' => 'Hecwa AI هينئر جواب نه ڏئي سگهيو. ٻيهر ڪوشش ڪريو.',
  'hi' => 'Hecwa AI अभी जवाब नहीं दे सका। कृपया फिर कोशिश करें।',
  _ => 'Hecwa AI couldn’t answer right now. Please try again.',
};

@immutable
class AssistantMessage {
  const AssistantMessage({
    required this.id,
    required this.role, // 'user' | 'model'
    required this.text,
    required this.timestamp,
    this.isEmergency = false,
    this.offTopicDeclined = false,
    this.engineMode =
        'cloud_gemini', // 'cloud_gemini' | 'offline_gemma' | 'offline_sqlite'
    this.vitalLogged,
    this.searchSources = const [],
    this.searchStatus,
    this.careNavigation,
    this.emergencyPlaces = const [],
    this.trace = const [],
    this.disclaimer = defaultDisclaimer,
    this.memorySavedNotice,
    this.pendingMemoryConsent,
    this.mutatedProfiles = false,
    this.mutatedMedications = false,
    this.mutatedDoses = false,
  });

  // BUG-05 fix: expose default disclaimer as a named constant so the
  // persistence serialiser can round-trip it without hardcoding the string.
  static const defaultDisclaimer = '';

  final String id;
  final String role;
  final String text;
  final int timestamp;
  final bool isEmergency;
  final bool offTopicDeclined;
  final String engineMode;
  final VitalLoggedSummary? vitalLogged;
  final List<AssistantSource> searchSources;
  final AssistantSearchStatus? searchStatus;
  final CareNavigationData? careNavigation;
  final List<NearbyPlaceItem> emergencyPlaces;
  final List<AgentTraceEntry> trace;
  final String disclaimer;
  final String? memorySavedNotice;
  final HealthMemoryRecord? pendingMemoryConsent;
  final bool mutatedProfiles;
  final bool mutatedMedications;
  final bool mutatedDoses;

  bool get isUser => role == 'user';

  AssistantMessage copyWith({
    String? memorySavedNotice,
    HealthMemoryRecord? pendingMemoryConsent,
    bool clearPendingMemoryConsent = false,
  }) => AssistantMessage(
    id: id,
    role: role,
    text: text,
    timestamp: timestamp,
    isEmergency: isEmergency,
    offTopicDeclined: offTopicDeclined,
    engineMode: engineMode,
    vitalLogged: vitalLogged,
    searchSources: searchSources,
    searchStatus: searchStatus,
    careNavigation: careNavigation,
    emergencyPlaces: emergencyPlaces,
    trace: trace,
    disclaimer: disclaimer,
    memorySavedNotice: memorySavedNotice ?? this.memorySavedNotice,
    pendingMemoryConsent: clearPendingMemoryConsent
        ? null
        : (pendingMemoryConsent ?? this.pendingMemoryConsent),
    mutatedProfiles: mutatedProfiles,
    mutatedMedications: mutatedMedications,
    mutatedDoses: mutatedDoses,
  );

  Map<String, dynamic> toStorageMap() => {
    'id': id,
    'role': role == 'user' ? 'user' : 'model',
    'text': text.length > 11800 ? text.substring(0, 11800) : text,
    'timestamp': timestamp > 0
        ? timestamp
        : DateTime.now().millisecondsSinceEpoch,
    'engineMode': switch (engineMode) {
      'cloud_gemini' ||
      'offline_gemma' ||
      'offline_sqlite' ||
      'local_instant' => engineMode,
      _ => 'cloud_gemini',
    },
    'isEmergency': isEmergency,
    'offTopicDeclined': offTopicDeclined,
    if (vitalLogged != null) 'vitalLogged': vitalLogged!.toMap(),
    if (searchStatus != null) 'searchStatus': searchStatus!.wire,
    if (searchSources.isNotEmpty)
      'searchSources': searchSources.take(3).map((s) => s.toMap()).toList(),
    if (careNavigation != null) 'careNavigation': careNavigation!.toMap(),
    if (emergencyPlaces.isNotEmpty)
      'emergencyPlaces': emergencyPlaces.take(5).map((p) => p.toMap()).toList(),
    if (trace.isNotEmpty)
      'trace': trace.take(15).map((t) => t.toMap()).toList(),
  };

  factory AssistantMessage.fromStorageMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    Map<String, dynamic> asMap(dynamic raw) =>
        raw is Map ? raw.map((k, v) => MapEntry(k.toString(), v)) : const {};
    final rawTs = map['timestamp'];
    final ts = rawTs is int
        ? rawTs
        : (rawTs is num
              ? rawTs.toInt()
              : DateTime.now().millisecondsSinceEpoch);
    final rawPlaces = map['emergencyPlaces'];
    final rawTrace = map['trace'];
    return AssistantMessage(
      id: (map['id'] ?? docId ?? '').toString(),
      role: (map['role'] == 'user') ? 'user' : 'model',
      text: (map['text'] ?? '').toString(),
      timestamp: ts,
      isEmergency: map['isEmergency'] == true,
      offTopicDeclined: map['offTopicDeclined'] == true,
      engineMode: (map['engineMode'] ?? 'cloud_gemini').toString(),
      vitalLogged: map['vitalLogged'] is Map
          ? VitalLoggedSummary.fromMap(asMap(map['vitalLogged']))
          : null,
      searchStatus: AssistantSearchStatus.fromWire(map['searchStatus']),
      searchSources:
          AssistantSearchStatus.fromWire(map['searchStatus']) ==
              AssistantSearchStatus.grounded
          ? AssistantSource.parseList(map['searchSources'])
          : const [],
      careNavigation: map['careNavigation'] is Map
          ? CareNavigationData.fromMap(asMap(map['careNavigation']))
          : null,
      emergencyPlaces: rawPlaces is List
          ? rawPlaces
                .whereType<Map>()
                .map((e) => NearbyPlaceItem.fromMap(asMap(e)))
                .toList()
          : const [],
      trace: rawTrace is List
          ? rawTrace
                .whereType<Map>()
                .map((e) => AgentTraceEntry.fromMap(asMap(e)))
                .toList()
          : const [],
    );
  }
}
