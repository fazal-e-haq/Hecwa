import 'assistant_models.dart';

/// Defensive client check: a cloud draft is never authority to fill missing
/// numbers or infer units. Reject corrections and hypothetical readings.
bool matchesExplicitAssistantReading(String message, VitalLoggedSummary draft) {
  final normalized = message
      .trim()
      .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
        final code = match[0]!.codeUnitAt(0);
        return (code >= 0x06f0 ? code - 0x06f0 : code - 0x0660).toString();
      })
      .replaceAll('٫', '.');
  if (RegExp(
    r"[?؟]|\b(?:yesterday|prior|previous|correct|actually|example|hypothetical|if|was|don't|do not)\b|گزشتہ|پچھلے|مثال",
    caseSensitive: false,
  ).hasMatch(normalized)) {
    return false;
  }
  if (draft.type == 'bp') {
    final m = RegExp(
      r'(?<!\d)(\d{2,3})\s*(?:/|over|پر)\s*(\d{2,3})(?![\d.,/])',
      caseSensitive: false,
    ).allMatches(normalized).toList();
    final diastolic = draft.secondaryValue;
    return RegExp(
          r'\bbp\b|blood\s*pressure|بلڈ\s*پریشر|بی پی|فشار',
          caseSensitive: false,
        ).hasMatch(normalized) &&
        draft.unit == 'mmHg' &&
        diastolic != null &&
        diastolic > 0 &&
        draft.value > diastolic &&
        m.length == 1 &&
        double.tryParse(m.single[1]!) == draft.value &&
        double.tryParse(m.single[2]!) == diastolic;
  }
  final typeHint = switch (draft.type) {
    'sugar' => r'\b(?:glucose|sugar)\b|شوگر',
    'hba1c' => r'\bhba1c\b',
    'cholesterol' => r'\bcholesterol\b|کولیسٹرول',
    _ => null,
  };
  if (typeHint == null ||
      !RegExp(typeHint, caseSensitive: false).hasMatch(normalized)) {
    return false;
  }
  final m = RegExp(
    r'(?<![\d.])(\d+(?:\.\d+)?)\s*(mg\s*/\s*dl|mmol\s*/\s*l|%)\s*[.!]?$',
    caseSensitive: false,
  ).firstMatch(normalized);
  if (m == null || draft.value <= 0 || double.tryParse(m[1]!) != draft.value) {
    return false;
  }
  final unit = m[2]!.replaceAll(RegExp(r'\s'), '').toLowerCase();
  return unit == draft.unit.toLowerCase() &&
      (draft.type == 'hba1c') == (unit == '%');
}

String assistantReadingResult(
  String language,
  bool saved,
) => switch (language) {
  'ur' =>
    saved ? 'ریڈنگ صحت فائل میں محفوظ ہو گئی۔' : 'ریڈنگ محفوظ نہیں کی گئی۔',
  'ur-Latn' =>
    saved ? 'Reading Sehat File mein save ho gayi.' : 'Reading save nahi hui.',
  'ps' => saved ? 'اندازه د روغتیا په فایل کې ثبت شوه.' : 'اندازه ثبت نه شوه.',
  'pa' =>
    saved ? 'ریڈنگ صحت فائل وچ محفوظ ہو گئی اے۔' : 'ریڈنگ محفوظ نہیں ہوئی۔',
  'sd' => saved ? 'ريڊنگ صحت واري فائل ۾ محفوظ ٿي وئي.' : 'ريڊنگ محفوظ نه ٿي.',
  'hi' => saved ? 'रीडिंग सेहत फ़ाइल में सेव हो गई।' : 'रीडिंग सेव नहीं हुई।',
  _ => saved ? 'Reading saved to Sehat File.' : 'The reading wasn’t saved.',
};

String assistantReviewOffer(String language) => switch (language) {
  'ur' => 'ایپ میں نیچے دیا گیا آپشن کھولیں۔',
  'ur-Latn' => 'App mein neeche wala option kholain.',
  'ps' => 'لاندې انتخاب په اپ کې پرانیزئ.',
  'pa' => 'ایپ وچ تھلے دتا آپشن کھولو۔',
  'sd' => 'هيٺ ڏنل آپشن ايپ ۾ کوليو.',
  'hi' => 'ऐप में नीचे दिया गया विकल्प खोलें।',
  _ => 'Use the option below to continue in Hecwa.',
};
