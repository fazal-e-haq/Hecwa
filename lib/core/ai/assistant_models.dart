import 'package:flutter/foundation.dart';
import 'scan_analysis_models.dart';

/// Deterministic multilingual Emergency Red-Flag Gate (< 1 ms, works 100% offline).
/// Immediately escalates life-threatening symptoms to Pakistan Rescue 1122 + nearest ER.
class EmergencyRedFlagGate {
  EmergencyRedFlagGate._();

  static final List<RegExp> _patterns = [
    RegExp(r'chest\s*pain|chest\s*tightness', caseSensitive: false),
    RegExp(r'heart\s*attack', caseSensitive: false),
    RegExp(
      r"can'?t\s*breathe|cannot\s*breathe|shortness\s*of\s*breath|severe\s*breathing|breathing\s*difficulty|gasping",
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
    RegExp(r'सीने\s*में\s*दर्द|सांस\s*नहीं|बेहोश|दिल\s*का\s*दौरा', unicode: true),
  ];

  static bool isEmergency(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;
    return _patterns.any((rx) => rx.hasMatch(trimmed));
  }

  static String localizedEmergencyReply(String languageCode) {
    switch (languageCode) {
      case 'ur':
        return 'یہ علامات سنگین ایمرجنسی ہو سکتی ہیں۔ براہ کرم فوراً ریسکیو 1122 پر کال کریں یا قریبی ایمرجنسی ہسپتال جائیں۔ انتظار نہ کریں۔';
      case 'ps':
        return 'دا نښې ممکن جدي بیړنۍ حالت وي. مهرباني وکړئ سمدستي ریسکیو 1122 ته زنګ ووهئ یا نږدې بیړني روغتون ته لاړ شئ.';
      case 'hi':
        return 'ये लक्षण गंभीर आपातकाल हो सकते हैं। कृपया तुरंत इमरजेंसी 1122 पर कॉल करें या नजदीकी अस्पताल के इमरजेंसी वार्ड में जाएं।';
      case 'ur-Latn':
        return 'Yeh alamat emergency ho sakti hain. Barah-e-karam foran Rescue 1122 par call karein ya qareebi Emergency Hospital jayein. Intezaar na karein.';
      default:
        return 'These symptoms may indicate a life-threatening emergency. Please call Rescue 1122 immediately or go to the nearest Emergency Room right now.';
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

  static final RegExp _healthKeywords = RegExp(
    r'\b(pain|fever|sugar|bp|blood|pressure|medicine|tablet|dose|salt|allergy|doctor|clinic|hospital|lab|cbc|hba1c|cholesterol|diet|food|symptom|cough|cold|stomach|headache|heart|diabetes|insulin|parchi|dawai|sehat|bimari|dard|bukhar)\b|دوائی|شوگر|بلڈ|درد|بخار|ڈاکٹر|درمل|روغتون|درد',
    caseSensitive: false,
    unicode: true,
  );

  static bool isClearlyOffTopic(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;
    if (_healthKeywords.hasMatch(trimmed)) return false;
    return _offTopicPatterns.any((rx) => rx.hasMatch(trimmed));
  }

  static String localizedDeclineReply(String languageCode) {
    switch (languageCode) {
      case 'ur':
        return 'میں ہیکوا ہوں — آپ کے خاندان کا صحت اسسٹنٹ۔ میں صرف دوائیوں، خوراک، لیب رپورٹس، علامات اور قریبی کلینکس کے بارے میں رہنمائی دے سکتا ہوں۔ براہ کرم صحت سے متعلق سوال پوچھیں۔';
      case 'ps':
        return 'زه هیکوا یم — ستاسو د کورنۍ روغتیا مرستیال. زه یوازې د درملو، خوراک، معایناتو، نښو او نږدې کلینیکونو په اړه مرسته کولی شم.';
      case 'hi':
        return 'मैं हेक्वा हूँ — आपके परिवार का स्वास्थ्य सहायक। मैं केवल दवाइयों, लक्षणों, लैब रिपोर्ट, आहार और नज़दीकी क्लिनिक के बारे में मदद कर सकता हूँ।';
      case 'ur-Latn':
        return 'Main Hecwa hoon — aapki family ka sehat assistant. Main sirf dawaiyon, doses, vitals, symptoms, diet aur qareebi clinics ke baare mein madad kar sakta hoon.';
      default:
        return 'I am Hecwa, your dedicated family health assistant. I can only help with medicines, doses, lab reports, vitals, symptoms, diet, and finding nearby clinics.';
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
    return CareNavigationData(
      specialistType: (map['specialistType'] ?? 'General Physician').toString(),
      discussionLabs: labs is List ? labs.map((e) => e.toString()).toList() : const [],
      nearbyQuery: (map['nearbyQuery'] ?? '').toString(),
      doctorHandoverEn: (map['doctorHandoverEn'] ?? '').toString(),
    );
  }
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
}

@immutable
class AssistantMessage {
  const AssistantMessage({
    required this.id,
    required this.role, // 'user' | 'model'
    required this.text,
    required this.timestamp,
    this.isEmergency = false,
    this.callNumber = '1122',
    this.offTopicDeclined = false,
    this.engineMode = 'cloud_gemini', // 'cloud_gemini' | 'offline_gemma' | 'offline_sqlite'
    this.vitalLogged,
    this.careNavigation,
    this.emergencyPlaces = const [],
    this.trace = const [],
    this.disclaimer =
        'This information is for guidance only — always consult a qualified doctor or pharmacist.',
  });

  final String id;
  final String role;
  final String text;
  final int timestamp;
  final bool isEmergency;
  final String callNumber;
  final bool offTopicDeclined;
  final String engineMode;
  final VitalLoggedSummary? vitalLogged;
  final CareNavigationData? careNavigation;
  final List<NearbyPlaceItem> emergencyPlaces;
  final List<AgentTraceEntry> trace;
  final String disclaimer;

  bool get isUser => role == 'user';
}
