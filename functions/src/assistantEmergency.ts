// Keep these rules aligned with EmergencyRedFlagGate in assistant_models.dart.
// Only a whole definition question is exempt, never a report of symptoms.
const definition = /^(?:what(?: is|['’]s) (?:a )?(?:stroke|heart attack)|(?:falij|dil ka daura) kya (?:hota )?hai|(?:فالج|دل کا دورہ) کیا (?:ہوتا )?ہے|فلج څه دی|دل کا دورہ کی اے|فالج ڇا آهي|दिल का दौरा क्या है)\s*[?؟.]?$/iu;

const emergencyPatterns = [
  /chest\s*pain|chest\s*tightness/iu,
  /heart\s*attack/iu,
  /can['’]?t\s*breathe|cannot\s*breathe|shortness\s*of\s*breath|severe\s*breathing|breathing\s*difficulty|gasping/iu,
  /faint(ing|ed)?|unconscious|passed\s*out/iu,
  /stroke|face\s*droop|slurred\s*speech|paralysis|sudden\s*weakness/iu,
  /heavy\s*bleeding|uncontrolled\s*bleeding|vomiting\s*blood|coughing\s*blood/iu,
  /suicid|self[\s-]*harm|kill\s*myself|overdose|poisoning/iu,
  /سینے\s*میں\s*درد|دل\s*کا\s*دورہ|سانس\s*بند|سانس\s*نہیں|بے\s*ہوش|فالج|بہت\s*خون|خودکشی/iu,
  /seene\s*mein\s*dard|dil\s*ka\s*daura|saans\s*nahi|saans\s*band|behosh|falij|bohat\s*khoon/iu,
  /د\s*سینې\s*درد|ساه\s*بنده|ساه\s*نه|بې\s*هوشه|فلج|ډېره\s*وینه/iu,
  /सीने\s*में\s*दर्द|सांस\s*नहीं|बेहोश|दिल\s*का\s*दौरा/iu,
];

export function isEmergency(message: string): boolean {
  const text = message.trim();
  return !definition.test(text) && emergencyPatterns.some((rx) => rx.test(text));
}
