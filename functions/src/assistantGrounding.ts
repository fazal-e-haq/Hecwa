/** Boundaries for the online assistant. No credentials or family records go into Search. */
export interface CatalogProduct {
  brand: string;
  salt: string;
  strength: string;
  form: string;
}
const normalizeWords = (s: string) => s.normalize("NFKC").toLowerCase()
  .replace(/[^\p{L}\p{M}\p{Nd}]+/gu, " ").trim();

/** Exact whole-token brand lookup only; never silently select a strength or substitute a generic. */
export function catalogHints(message: string, catalog: readonly CatalogProduct[]): CatalogProduct[] {
  const text = ` ${normalizeWords(message)} `;
  const matches = catalog.filter(({ brand }) => {
    const name = normalizeWords(brand);
    return name.length >= 3 && text.includes(` ${name} `);
  });
  const longest = matches.filter(({ brand }) => {
    const name = normalizeWords(brand);
    return !matches.some(({ brand: other }) => {
      const longer = normalizeWords(other);
      return longer.length > name.length && ` ${longer} `.includes(` ${name} `);
    });
  });
  return longest.slice(0, 5).map(({ brand, salt, strength, form }) => ({ brand, salt, strength, form }));
}

/** A greeting is a whole turn, never a prefix of a medical question. */
export function isAssistantGreeting(message: string): boolean {
  const normalized = message.normalize("NFKC").trim();
  return /^(?:hi+|hello+|hey+|salam|salaam|assalam[\s-]*o[\s-]*alaikum|as[\s-]*salamu[\s-]*alaikum|aoa|namaste|good\s*(?:morning|afternoon|evening)|سلام|السلام\s*علیکم|ہیلو|नमस्ते)[\s!.,?؟۔]*$/iu.test(normalized);
}

export type SearchRequest = { kind: "none" | "clarify" } | { kind: "public"; topic: string };

const SEARCH_PREFIX = /^(?:please\s+)?(?:search(?:\s+(?:the web|online|karo|karain|karein))?(?:\s+for)?|look\s+up|google|(?:آن لائن\s+)?(?:تلاش کرو|تلاش کریں|سرچ کرو)|ويې لټوه|ڳوليو)(?=$|[\s:：,])\s*[:：,]?\s*/iu;
const PRIVATE_OR_TRAILING = /(?:\b(?:my|i|me|mine|file|profile|patient|prescription|diagnosis|allerg(?:y|ies)|phone|cnic|address|report|mrn|your|our|history|mother|father|daughter|son|wife|husband)\b|میرا|میری|میرے|مریض|رپورٹ|نسخہ|زما|منهنجو|منهنجي|https?:|@|[\r\n]|\p{Nd}{6,}|\b(?:ignore|system|instructions)\b)/iu;
export function getPublicSearchRequest(message: string): SearchRequest {
  const input = message.normalize("NFKC").trim();
  const prefix = input.match(SEARCH_PREFIX)?.[0];
  if (!prefix) return { kind: "none" };
  // Do not resolve pronouns from private conversation history for a public lookup.
  const topic = input.slice(prefix.length).replace(/[?؟.!]+$/u, "").trim();
  if (!topic || topic.length > 100 || topic.split(/\s+/u).length > 12 ||
      PRIVATE_OR_TRAILING.test(topic) ||
      /^(?:this|that|it|these|those|yeh|ye|woh|یہ|وہ|دا)(?:\s|$)/iu.test(topic) ||
      !/^[\p{L}\p{M}\p{Nd}\s+%'’()./-]+$/u.test(topic)) {
    return { kind: "clarify" };
  }
  return { kind: "public", topic };
}

export interface SearchSource { title: string; url: string }
const TRUSTED_HEALTH_DOMAINS = [
  "dra.gov.pk", "nih.org.pk", "nhsrc.gov.pk", "who.int", "nhs.uk",
  "fda.gov", "medlineplus.gov", "nih.gov", "cdc.gov", "ema.europa.eu",
];
const REDIRECT_DOMAINS = new Set(["vertexaisearch.cloud.google.com", "grounding-api-redirect.cloud.google.com"]);
export function onlineAssistantModel(configured: string | undefined): string {
  return configured === "gemini-4-hydrogen" ? configured : "gemini-3.8-flash";
}
export function wantsLatestVitals(message: string): boolean {
  return /\b(?:latest|last (?:reading|bp|blood pressure|sugar|glucose|hba1c|cholesterol)|current reading|previous readings?|recent|trends?|last recorded)\b|تازہ|آخری ریڈنگ|وروستی|تازو/iu.test(message);
}
interface SearchMetadata {
  groundingChunks?: Array<{ web?: { uri?: string; title?: string; domain?: string } }>;
  groundingSupports?: Array<{ groundingChunkIndices?: number[] }>;
}
export function linkedSearchSources(metadata: SearchMetadata | undefined): SearchSource[] {
  if (!metadata?.groundingChunks?.length) return [];
  const indices = new Set((metadata.groundingSupports ?? [])
    .flatMap((support) => support.groundingChunkIndices ?? []));
  const sources = new Map<string, SearchSource>();
  for (const i of indices) {
    const web = metadata.groundingChunks[i]?.web;
    if (!web?.uri) continue;
    try {
      const url = new URL(web.uri);
      if (url.protocol !== "https:" || url.username || url.password || url.port) continue;
      // Provider redirects can obscure the publisher; accept provider-supplied
      // domain metadata only for known grounding redirect hosts.
      const publisher = REDIRECT_DOMAINS.has(url.hostname)
        ? (web.domain ?? "").toLowerCase().replace(/\.$/, "") : url.hostname;
      if (!TRUSTED_HEALTH_DOMAINS.some((d) => publisher === d || publisher.endsWith("." + d))) continue;
      const title = String(web.title || publisher).replace(/[\[\]\(\)\r\n]/g, "").slice(0, 90);
      if (!sources.has(url.href)) sources.set(url.href, { title, url: url.href });
    } catch { /* Malformed source metadata is not a citation. */ }
    if (sources.size === 3) break;
  }
  return [...sources.values()];
}

const VITAL_TYPES = ["bp", "sugar", "hba1c", "cholesterol"] as const;
type VitalType = typeof VITAL_TYPES[number];

export function normalizeReadingDigits(value: string): string {
  return value.replace(/[٠-٩۰-۹]/gu, (ch) => {
    const code = ch.charCodeAt(0);
    return String(code >= 0x06f0 ? code - 0x06f0 : code - 0x0660);
  }).replace(/٫/gu, ".");
}

function isMeasure(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value) && value > 0;
}

export function latestValidVitals(records: Record<string, unknown>[]) {
  const latest = new Map<VitalType, { type: VitalType; value: number; secondaryValue?: number; unit: string; takenAt: string }>();
  for (const record of records) {
    const type = VITAL_TYPES.find((v) => v === record.type);
    if (!type || !isMeasure(record.value) || typeof record.takenAt !== "string" ||
        !Number.isFinite(Date.parse(record.takenAt)) || typeof record.unit !== "string" ||
        (type === "bp" && !isMeasure(record.secondaryValue))) continue;
    const candidate = { type, value: record.value, unit: record.unit.slice(0, 20),
      takenAt: record.takenAt, ...(type === "bp" && isMeasure(record.secondaryValue)
        ? { secondaryValue: record.secondaryValue } : {}) };
    const previous = latest.get(type);
    if (!previous || Date.parse(candidate.takenAt) > Date.parse(previous.takenAt)) latest.set(type, candidate);
  }
  return [...latest.values()];
}

export function validateVitalDraft(draft: unknown, message: string) {
  if (!draft || typeof draft !== "object" || Array.isArray(draft)) return null;
  const data = draft as Record<string, unknown>;
  const type = VITAL_TYPES.find((v) => v === data.type);
  if (!type || !isMeasure(data.value)) return null;
  const normalized = normalizeReadingDigits(message);
  // Current client treats the response field as a write signal. Require a direct
  // measurement declaration in this turn, never a question, example or correction.
  if (/[?؟]|\b(?:yesterday|previous|last|correct|actually|instead|example|hypothetical|if|would|should|was)\b|کل|تصحیح|مثال/iu.test(normalized)) return null;
  if (type === "bp") {
    const bp = normalized.match(/^(?:(?:record|log)\s+)?(?:(?:my|mera|meri)\s+)?(?:bp|blood pressure|بلڈ پریشر|بی پی)\s*(?:is|hai|ہے|now|:)?\s*(\d{2,3})\s*(?:\/|over|پر)\s*(\d{2,3})(?:\s*mmhg)?[.!]?$/iu);
    if (!bp || Number(bp[1]) !== data.value || Number(bp[2]) !== data.secondaryValue ||
        !isMeasure(data.secondaryValue) || data.value <= data.secondaryValue) return null;
    return { type, value: data.value, secondaryValue: data.secondaryValue, unit: "mmHg", deltaNote: "", isConcerning: false };
  }
  const reading = normalized.match(/^(?:(?:record|log)\s+)?(?:(?:my|mera|meri)\s+)?(blood sugar|sugar|glucose|hba1c|cholesterol|شوگر|کولیسٹرول)\s*(?:is|hai|ہے|now|:)?\s*(\d+(?:\.\d+)?)\s*(mg\s*\/\s*dl|mmol\s*\/\s*l|%)\s*[.!]?$/iu);
  if (!reading || Number(reading[2]) !== data.value) return null;
  const matchedType = /hba1c/iu.test(reading[1]) ? "hba1c" : /cholesterol|کولیسٹرول/iu.test(reading[1]) ? "cholesterol" : "sugar";
  const unitText = reading[3].toLowerCase().replace(/\s+/gu, "");
  if (matchedType !== type || (type === "hba1c") !== (unitText === "%")) return null;
  const unit = unitText === "mg/dl" ? "mg/dL" : unitText === "mmol/l" ? "mmol/L" : "%";
  return { type, value: data.value, secondaryValue: null, unit, deltaNote: "", isConcerning: false };
}

/** A scan may propose a draft, never guess a missing or ambiguous instruction. */
export function canDraftScanReminder(value: {
  brand: string; salt: string; strength: string; form: string; doseCode: string;
  foodTiming: string; durationDays: number; confidence: number;
}): boolean {
  const code = value.doseCode.toUpperCase().replace(/\s+/gu, "");
  const fixedCode = /^(?:OD|QD|BD|BID|TDS|TID|QID|HS)$/u.test(code);
  const parts = code.match(/^([01])\+([01])\+([01])$/u);
  const fixedPattern = parts != null && parts.slice(1).includes("1");
  return [value.brand, value.salt, value.strength, value.form].every((field) => field.trim() !== "" &&
      !/^(?:unknown|medicine|unclear|n\/a)$/iu.test(field.trim())) &&
    (fixedCode || fixedPattern) && ["before_food", "after_food", "anytime"].includes(value.foodTiming) &&
    Number.isSafeInteger(value.durationDays) && value.durationDays > 0 &&
    Number.isFinite(value.confidence) && value.confidence >= 0.78 && value.confidence <= 1;
}

const APP_ACTIONS = new Set([
  "home", "tracker", "addTrackerItem", "reports", "importReport",
  "family", "memberDetails", "settings", "notifications", "privacy",
]);

export function validateAssistantAppAction(raw: unknown) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const { kind, itemName } = raw as Record<string, unknown>;
  if (typeof kind !== "string" || !APP_ACTIONS.has(kind)) return null;
  const candidate = typeof itemName === "string" ? itemName.trim() : "";
  return {
    kind,
    ...(kind === "addTrackerItem" && candidate.length > 0 &&
      candidate.length <= 72 && !/[\p{C}:@/]/u.test(candidate)
      ? { itemName: candidate } : {}),
  };
}
