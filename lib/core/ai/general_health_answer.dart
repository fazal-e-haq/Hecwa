import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart';

const generalHealthFallbackModel = 'gemini-3.8-flash';

/// Ordinary questions can use the app's existing online AI Logic connection
/// when the callable is unavailable. No patient profile, past turns, tools or
/// web access are supplied to this route.
Future<String?> requestGeneralHealthAnswer(
  String message,
  String language,
) async {
  if (Firebase.apps.isEmpty) return null;
  final locale = switch (language) {
    'ur' => 'Pakistani Urdu in Urdu script',
    'ur-Latn' => 'Roman Urdu in Latin script',
    'ps' => 'Pakistani Pashto',
    'pa' => 'Pakistani Punjabi in Shahmukhi script',
    'sd' => 'Pakistani Sindhi',
    'hi' => 'Hindi',
    _ => 'plain English',
  };
  final model = FirebaseAI.googleAI().generativeModel(
    model: generalHealthFallbackModel,
    systemInstruction: Content.system('''
You are Hecwa, a friendly family health assistant for Pakistan. Reply in $locale.
Respond naturally and briefly to a greeting. For health questions, answer the
specific question with clear general information, then ask at most one useful
follow-up if context is missing. For potentially urgent symptoms, advise prompt
professional help. Decline clearly unrelated requests politely.
Do not diagnose, prescribe, suggest an individualized dose, change treatment,
or guess an unclear product, measurement or unit.
This limited mode has no access to saved health records, tools, or live search.
Never claim you read or changed an app record, verified a local facility,
checked current availability, found a rating, or looked up a source.
Do not invent hospital or clinic information; refer the user to the in-app
facility lookup for listings. Keep medication names and measurements intact.
'''),
    generationConfig: GenerationConfig(temperature: 0.2, maxOutputTokens: 520),
  );
  return (await model.generateContent([Content.text(message)])).text;
}

/// Sensitive lookups, changes, and current facts must not silently degrade
/// into unsourced general-model answers.
bool isGeneralHealthFallbackAllowed(String message) {
  if (message.length > 2000) return false;
  return !RegExp(
    r'\b(?:latest|last recorded|my last|previous reading|history|saved|save|delete|record this|tracker|reminder|log this|search|look up|google|rating|reviews?|verified|in stock|availability|open now|hospital|clinic)\b|تلاش|سرچ|تازہ|آخری|ریکارڈ|ٹریکر|درجہ بندی|ہسپتال|کلینک|ويې لټوه|ڳوليو',
    caseSensitive: false,
    unicode: true,
  ).hasMatch(message);
}
