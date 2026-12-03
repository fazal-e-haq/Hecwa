import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { setGlobalOptions } from "firebase-functions/v2";
import { GoogleGenAI, Type, type Content, type FunctionDeclaration } from "@google/genai";
import {
  checkPrescriptionSafety,
  draftMedicationSchedule,
  findSameSaltAlternatives,
  resolveCatalogEntry,
  type MedInput,
} from "./clinicalEngine";
import { pcmToWavBuffer } from "./wavHelper";
import { resolveFoodPhotoUrl } from "./foodPhotoResolver";

initializeApp();
const db = getFirestore();

// Guardrail: scale-to-zero (minInstances: 0) so idle cost is $0, cap at 3 instances.
setGlobalOptions({
  region: "us-central1",
  minInstances: 0,
  maxInstances: 3,
});

const PROJECT_ID =
  process.env.GCLOUD_PROJECT ||
  process.env.GOOGLE_CLOUD_PROJECT ||
  "hecwa-ai";

// Current stable Vertex AI models (verified Nov 2026 official Firebase AI Logic model table).
const GEMINI_AGENT_MODEL = "gemini-3.8-flash";
const GEMINI_AGENT_FALLBACK = "gemini-3.5-flash";
const GEMINI_TTS_MODEL = "gemini-3.8-flash-tts";
const GEMINI_TTS_FALLBACK = "gemini-3.8-flash-lite-tts";

const MAX_TTS_CHARS = 1200;
const MAX_CHAT_CHARS = 2000;
const MAX_HISTORY_ITEMS = 6;
const MAX_HISTORY_ITEM_CHARS = 1000;
const SUPPORTED_LANGUAGE_CODES = new Set(["en", "ur", "ps", "hi", "ur-Latn"]);

function supportedLanguage(value: unknown, fallback = "en"): string {
  return typeof value === "string" && SUPPORTED_LANGUAGE_CODES.has(value)
    ? value
    : fallback;
}

function getVertexClient(): GoogleGenAI {
  return new GoogleGenAI({
    vertexai: true,
    project: PROJECT_ID,
    location: "global",
  });
}

interface AgentTraceStep {
  toolName: string;
  title: string;
  inputSummary: string;
  outputSummary: string;
  durationMs: number;
  status: "ok" | "warning" | "error";
}

interface ProfileContextPayload {
  profileId: string;
  name: string;
  relation: string;
  age: number;
  gender: string;
  preferredLanguage: string;
  allergies: string[];
  conditions: string[];
  activeMedications: Array<{
    id: string;
    brand: string;
    salt: string;
    strength: string;
    form: string;
    doseCode: string;
    times: string[];
    withFood: string;
    stock: number;
  }>;
}

function languageName(code: string): string {
  switch (code) {
    case "ur":
      return "Urdu (اردو script, natural Pakistani household phrasing)";
    case "ps":
      return "Pashto (پښتو script, clear everyday Pakistani/KPK phrasing)";
    case "hi":
      return "Hindi (हिन्दी Devanagari script, simple respectful phrasing)";
    case "ur-Latn":
      return "Roman Urdu (easy Pakistani conversational Roman Urdu)";
    default:
      return "English (clear, warm, plain-language clinical explanation)";
  }
}

function ttsLocale(code: string): string {
  switch (code) {
    case "ur":
    case "ur-Latn":
      return "ur-PK";
    case "ps":
      return "ps-AF";
    case "hi":
      return "hi-IN";
    default:
      return "en-IN";
  }
}

async function loadProfileContext(
  uid: string,
  profileId: string,
  fallback?: Partial<ProfileContextPayload>
): Promise<ProfileContextPayload> {
  try {
    const profileRef = db
      .collection("users")
      .doc(uid)
      .collection("profiles")
      .doc(profileId);
    const [profileSnap, medsSnap] = await Promise.all([
      profileRef.get(),
      profileRef.collection("medications").where("active", "==", true).get(),
    ]);

    if (profileSnap.exists) {
      const data = profileSnap.data() ?? {};
      const activeMeds = medsSnap.docs.map((doc) => {
        const m = doc.data();
        return {
          id: doc.id,
          brand: String(m.brand ?? ""),
          salt: String(m.salt ?? ""),
          strength: String(m.strength ?? ""),
          form: String(m.form ?? "Tablet"),
          doseCode: String(m.doseCode ?? "OD"),
          times: Array.isArray(m.times) ? m.times.map(String) : [],
          withFood: m.withFood === false ? "before_food" : "after_food",
          stock: typeof m.stock === "number" ? m.stock : 30,
        };
      });

      return {
        profileId,
        name: String(data.name ?? fallback?.name ?? "Family Member"),
        relation: String(data.relation ?? fallback?.relation ?? "Self"),
        age: typeof data.age === "number" ? data.age : fallback?.age ?? 35,
        gender: String(data.gender ?? fallback?.gender ?? "Unspecified"),
        preferredLanguage: String(
          data.preferredLanguage ?? fallback?.preferredLanguage ?? "en"
        ),
        allergies: Array.isArray(data.allergies)
          ? data.allergies.map(String)
          : fallback?.allergies ?? [],
        conditions: Array.isArray(data.conditions)
          ? data.conditions.map(String)
          : fallback?.conditions ?? [],
        activeMedications:
          activeMeds.length > 0
            ? activeMeds
            : fallback?.activeMedications ?? [],
      };
    }
  } catch (err) {
    console.warn("Firestore profile load fallback used:", err);
  }

  return {
    profileId,
    name: fallback?.name ?? "Family Member",
    relation: fallback?.relation ?? "Self",
    age: fallback?.age ?? 35,
    gender: fallback?.gender ?? "Unspecified",
    preferredLanguage: fallback?.preferredLanguage ?? "en",
    allergies: fallback?.allergies ?? [],
    conditions: fallback?.conditions ?? [],
    activeMedications: fallback?.activeMedications ?? [],
  };
}

function stripJsonFences(raw: string): string {
  const trimmed = raw.trim();
  const fenced = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
  if (fenced && fenced[1]) return fenced[1].trim();
  const firstBrace = trimmed.indexOf("{");
  const lastBrace = trimmed.lastIndexOf("}");
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    return trimmed.slice(firstBrace, lastBrace + 1);
  }
  return trimmed;
}

const SCAN_TOOL_DECLARATIONS: FunctionDeclaration[] = [
  {
    name: "get_profile_context",
    description:
      "Retrieves the active family member's age, gender, allergies, chronic conditions, and all active medications for clinical safety auditing.",
    parameters: {
      type: Type.OBJECT,
      properties: {
        profileId: {
          type: Type.STRING,
          description: "The active family profile ID.",
        },
      },
      required: ["profileId"],
    },
  },
  {
    name: "find_same_salt_alternatives",
    description:
      "Queries the grounded Pakistani DRAP medicines database for verified same-salt alternatives sorted ascending by official PKR price. Never invent brands.",
    parameters: {
      type: Type.OBJECT,
      properties: {
        salt: { type: Type.STRING, description: "Active generic salt name." },
        strength: {
          type: Type.STRING,
          description: "Dosage strength, e.g. 500mg or 5mg.",
        },
        form: {
          type: Type.STRING,
          description: "Dosage form, e.g. Tablet or Capsule.",
        },
        prescribedBrand: {
          type: Type.STRING,
          description: "The prescribed brand name to compute PKR savings against.",
        },
      },
      required: ["salt"],
    },
  },
  {
    name: "check_prescription_safety",
    description:
      "Runs deterministic code-level duplicate-salt detection, allergy clash checks, curated drug-salt interaction lookups, and age cautions against stored family history.",
    parameters: {
      type: Type.OBJECT,
      properties: {
        profileId: { type: Type.STRING },
        newMeds: {
          type: Type.ARRAY,
          items: {
            type: Type.OBJECT,
            properties: {
              brand: { type: Type.STRING },
              salt: { type: Type.STRING },
              strength: { type: Type.STRING },
            },
            required: ["brand"],
          },
        },
      },
      required: ["profileId", "newMeds"],
    },
  },
  {
    name: "draft_medication_schedule",
    description:
      "Maps Pakistani prescription codes (OD/BD/TDS/1+0+1/1+1+1/0+0+1) into an editable Subah/Dopahar/Raat draft schedule for human confirmation.",
    parameters: {
      type: Type.OBJECT,
      properties: {
        meds: {
          type: Type.ARRAY,
          items: {
            type: Type.OBJECT,
            properties: {
              brand: { type: Type.STRING },
              salt: { type: Type.STRING },
              strength: { type: Type.STRING },
              form: { type: Type.STRING },
              doseCode: { type: Type.STRING },
              foodTiming: { type: Type.STRING },
              durationDays: { type: Type.NUMBER },
            },
            required: ["brand"],
          },
        },
      },
      required: ["meds"],
    },
  },
];

/**
 * Function 1: `analyzeDocumentAgent`
 * Multimodal Vertex AI Gemini 3.8 Flash agent with genuine multi-turn tool calling,
 * deterministic safety audit, verified Pakistani same-salt PKR alternatives,
 * low-confidence `unclearItems` flagging, and expandable Agent Trace.
 */
export const analyzeDocumentAgent = onCall(
  {
    timeoutSeconds: 120,
    memory: "1GiB",
    cors: true,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in (Google or Try Demo) to scan medical documents."
      );
    }

    const uid = request.auth.uid;
    const body = request.data as {
      imageBase64?: string;
      mimeType?: string;
      profileId?: string;
      language?: string;
      documentHint?: string;
      fallbackProfileContext?: Partial<ProfileContextPayload>;
    };

    if (!body?.imageBase64 || typeof body.imageBase64 !== "string") {
      throw new HttpsError(
        "invalid-argument",
        "imageBase64 is required for document analysis."
      );
    }

    const mimeType = body.mimeType || "image/jpeg";
    const profileId = body.profileId || "profile_ammi";
    const language = body.language || "en";
    const trace: AgentTraceStep[] = [];

    const tProfileStart = Date.now();
    const profileCtx = await loadProfileContext(
      uid,
      profileId,
      body.fallbackProfileContext
    );

    const ai = getVertexClient();
    const systemInstruction = `You are Hecwa (Health care with AI), a careful, compassionate Pakistani family health AI agent.
STRICT CLINICAL SAFETY BOUNDARIES:
- NEVER diagnose diseases, NEVER prescribe new medicines, NEVER alter prescribed doses, NEVER declare a doctor wrong.
- ALWAYS call get_profile_context first.
- If the image is a prescription or medicine box: extract EVERY medicine with brand, active salt, strength, form, dose code (OD/BD/TDS/QID/HS/1+0+1/etc.), food timing, durationDays, and a realistic confidence score from 0.0 to 1.0. Any handwritten line that is smudged, ambiguous, or confidence < 0.78 MUST also be listed in unclearItems for human confirmation rather than guessing.
- For prescriptions, you MUST call check_prescription_safety with ALL extracted medicines, call find_same_salt_alternatives for each medicine's salt, and call draft_medication_schedule.
- If the image is a lab report (CBC, Fasting Sugar, HbA1c, Lipid/Cholesterol, LFT, RFT): extract EVERY test row with testName, patientValue, referenceRange, status ("Normal" | "Borderline" | "High-Risk"), and plain-language localizedExplanation.
- Write summaryLocalized and each medicine/lab explanation in ${languageName(language)}.
- Write summaryEn in concise clinical English suitable for a doctor.
- End safety warnings with "Please confirm with your doctor or pharmacist."

After calling all necessary tools, respond ONLY with a single valid JSON object (no markdown commentary outside JSON) with this exact shape:
{
  "documentType": "prescription" | "lab" | "medicine_box",
  "clinicOrLabName": "string",
  "patientNameOnDoc": "string",
  "summaryLocalized": "warm, clear overview in target language for family & elderly parents",
  "summaryEn": "concise English clinical summary",
  "medicines": [
    {
      "brand": "string",
      "salt": "string",
      "strength": "string",
      "form": "string",
      "doseCode": "string",
      "doseExplanationLocalized": "e.g., Subah aur Raat khane ke baad",
      "foodTiming": "before_food" | "after_food" | "anytime",
      "durationDays": 7,
      "confidence": 0.95,
      "purposeLocalized": "string",
      "sideEffectsLocalized": "string",
      "dietTipLocalized": "string"
    }
  ],
  "labTests": [
    {
      "testName": "string",
      "patientValue": "string",
      "numericValue": 168,
      "unit": "mg/dL",
      "referenceRange": "string",
      "status": "Normal" | "Borderline" | "High-Risk",
      "explanationLocalized": "string"
    }
  ],
  "unclearItems": [
    {
      "rawText": "string",
      "possibleMatch": "string",
      "confidence": 0.55,
      "reason": "string"
    }
  ],
  "geminiClinicalNotes": ["optional pediatric/elderly dose or lifestyle note"]
}`;

    const contents: Content[] = [
      {
        role: "user",
        parts: [
          {
            inlineData: {
              mimeType,
              data: body.imageBase64,
            },
          },
          {
            text: `Analyze this uploaded medical document (${body.documentHint || "auto-detect prescription or lab report"}) for profileId "${profileId}". Target output language: ${languageName(language)}. Follow all tool-calling steps and return the strict JSON summary.`,
          },
        ],
      },
    ];

    let activeModel = GEMINI_AGENT_MODEL;
    let finalText = "";
    let safetyFromTool = null as ReturnType<typeof checkPrescriptionSafety> | null;
    let draftFromTool = null as ReturnType<typeof draftMedicationSchedule> | null;

    // Real multi-turn Vertex AI Gemini function-calling execution loop
    for (let turn = 0; turn < 6; turn++) {
      const turnStart = Date.now();
      let response;
      try {
        response = await ai.models.generateContent({
          model: activeModel,
          contents,
          config: {
            systemInstruction,
            temperature: 0.15,
            tools: [{ functionDeclarations: SCAN_TOOL_DECLARATIONS }],
          },
        });
      } catch (err) {
        if (activeModel === GEMINI_AGENT_MODEL) {
          activeModel = GEMINI_AGENT_FALLBACK;
          response = await ai.models.generateContent({
            model: activeModel,
            contents,
            config: {
              systemInstruction,
              temperature: 0.15,
              tools: [{ functionDeclarations: SCAN_TOOL_DECLARATIONS }],
            },
          });
        } else {
          throw err;
        }
      }

      const calls = response.functionCalls;
      const modelContent = response.candidates?.[0]?.content;
      if (modelContent) {
        contents.push(modelContent);
      }

      if (!calls || calls.length === 0) {
        finalText = response.text ?? "";
        trace.push({
          toolName: "gemini_synthesis",
          title: `Vertex AI (${activeModel})`,
          inputSummary: `Multimodal OCR & localized explanation (${language.toUpperCase()})`,
          outputSummary: "Structured clinical JSON generated",
          durationMs: Date.now() - turnStart,
          status: "ok",
        });
        break;
      }

      // Execute every requested tool deterministically and feed results back
      const functionResponseParts = [];
      for (const call of calls) {
        const toolStart = Date.now();
        const name = call.name ?? "";
        const args = (call.args ?? {}) as Record<string, unknown>;
        let toolOutput: Record<string, unknown> = {};
        let title = name;
        let inputSummary = JSON.stringify(args).slice(0, 120);
        let outputSummary = "Completed";
        let status: "ok" | "warning" | "error" = "ok";

        if (name === "get_profile_context") {
          title = "Loaded Family Profile Context";
          inputSummary = `profileId=${profileCtx.profileId}`;
          toolOutput = {
            name: profileCtx.name,
            relation: profileCtx.relation,
            age: profileCtx.age,
            gender: profileCtx.gender,
            allergies: profileCtx.allergies,
            conditions: profileCtx.conditions,
            activeMedications: profileCtx.activeMedications,
          };
          outputSummary = `${profileCtx.name} (${profileCtx.age}y) · ${profileCtx.activeMedications.length} active meds · Allergies: ${profileCtx.allergies.join(", ") || "None"}`;
        } else if (name === "find_same_salt_alternatives") {
          title = "Checked Grounded PK Same-Salt Prices";
          const salt = String(args.salt ?? "");
          const strength = args.strength ? String(args.strength) : undefined;
          const form = args.form ? String(args.form) : undefined;
          const prescribedBrand = args.prescribedBrand
            ? String(args.prescribedBrand)
            : undefined;
          inputSummary = `${prescribedBrand || salt} (${strength || "any"})`;
          const altResult = findSameSaltAlternatives({
            salt,
            strength,
            form,
            prescribedBrand,
          });
          toolOutput = altResult;
          outputSummary =
            altResult.alternatives.length > 0
              ? `${altResult.alternatives.length} verified PK brands · Max savings Rs. ${altResult.maxSavingsPkr}`
              : "No cheaper match in local DRAP dataset";
        } else if (name === "check_prescription_safety") {
          title = "Deterministic Prescription Safety Audit";
          const rawMeds = Array.isArray(args.newMeds)
            ? (args.newMeds as MedInput[])
            : [];
          inputSummary = `${rawMeds.length} extracted meds vs ${profileCtx.activeMedications.length} active meds`;
          safetyFromTool = checkPrescriptionSafety({
            newMeds: rawMeds,
            activeMeds: profileCtx.activeMedications,
            allergies: profileCtx.allergies,
            age: profileCtx.age,
          });
          toolOutput = {
            overallLevel: safetyFromTool.overallLevel,
            summary: safetyFromTool.summary,
            issues: safetyFromTool.issues,
          };
          outputSummary =
            safetyFromTool.issues.length === 0
              ? "No duplicate salts, allergies, or interactions found"
              : `${safetyFromTool.issues.length} safety flags (${safetyFromTool.overallLevel.toUpperCase()})`;
          status =
            safetyFromTool.overallLevel === "safe" ? "ok" : "warning";
        } else if (name === "draft_medication_schedule") {
          title = "Drafted Subah / Dopahar / Raat Schedule";
          const rawMeds = Array.isArray(args.meds)
            ? (args.meds as MedInput[])
            : [];
          inputSummary = `${rawMeds.length} medications`;
          draftFromTool = draftMedicationSchedule(rawMeds);
          toolOutput = { draftSchedule: draftFromTool };
          outputSummary = `${draftFromTool.length} editable reminder drafts prepared (awaiting confirmation)`;
        }

        trace.push({
          toolName: name,
          title,
          inputSummary,
          outputSummary,
          durationMs: Math.max(1, Date.now() - toolStart),
          status,
        });

        functionResponseParts.push({
          functionResponse: {
            name,
            response: toolOutput,
          },
        });
      }

      contents.push({
        role: "user",
        parts: functionResponseParts,
      });
    }

    // Parse and deterministically ground the final JSON output
    let parsed: Record<string, unknown> = {};
    try {
      parsed = JSON.parse(stripJsonFences(finalText)) as Record<string, unknown>;
    } catch (err) {
      console.error("JSON parse fallback triggered:", err, finalText);
      parsed = {
        documentType: body.documentHint || "prescription",
        summaryLocalized: finalText || "Document analyzed. Please review details.",
        summaryEn: finalText || "Document analyzed. Please review details.",
        medicines: [],
        labTests: [],
        unclearItems: [],
      };
    }

    const docType = String(parsed.documentType || "prescription");
    const rawMedsList = Array.isArray(parsed.medicines)
      ? (parsed.medicines as Array<Record<string, unknown>>)
      : [];
    const rawLabList = Array.isArray(parsed.labTests)
      ? (parsed.labTests as Array<Record<string, unknown>>)
      : [];
    const rawUnclear = Array.isArray(parsed.unclearItems)
      ? (parsed.unclearItems as Array<Record<string, unknown>>)
      : [];

    // Ground EVERY extracted medicine strictly against our verified Pakistani DRAP dataset
    const enrichedMedicines = rawMedsList.map((m) => {
      const brand = String(m.brand ?? "").trim();
      const rawSalt = String(m.salt ?? "").trim();
      const strength = String(m.strength ?? "").trim();
      const form = String(m.form ?? "Tablet").trim();
      const catalog = resolveCatalogEntry(brand, rawSalt, strength);
      const salt = rawSalt || catalog?.salt || "";
      const confidence =
        typeof m.confidence === "number" ? m.confidence : 0.9;
      const altData = findSameSaltAlternatives({
        salt,
        strength: strength || catalog?.strength,
        form,
        prescribedBrand: brand,
      });

      return {
        brand: brand || catalog?.brand || "Medicine",
        salt,
        strength: strength || catalog?.strength || "",
        form,
        doseCode: String(m.doseCode ?? "OD"),
        doseExplanationLocalized: String(
          m.doseExplanationLocalized ?? m.doseCode ?? "Once daily"
        ),
        foodTiming: String(m.foodTiming ?? catalog?.foodTiming ?? "after_food"),
        durationDays:
          typeof m.durationDays === "number" && m.durationDays > 0
            ? m.durationDays
            : 7,
        confidence,
        purposeLocalized: String(
          m.purposeLocalized ?? catalog?.purposeEn ?? ""
        ),
        sideEffectsLocalized: String(m.sideEffectsLocalized ?? ""),
        dietTipLocalized: String(m.dietTipLocalized ?? ""),
        prescribedPricePkr: altData.prescribedPricePkr,
        maxSavingsPkr: altData.maxSavingsPkr,
        sameSaltAlternatives: altData.alternatives,
        learnMoreLinks: [
          {
            label: "DRAP Pakistan",
            url: "https://www.dra.gov.pk/",
          },
          {
            label: `MedlinePlus: ${salt || brand}`,
            url: `https://medlineplus.gov/druginformation.html`,
          },
        ],
      };
    });

    // Guarantee any confidence < 0.78 medicine is surfaced in unclearItems for human confirmation
    const unclearItems = [...rawUnclear];
    for (const med of enrichedMedicines) {
      if (med.confidence < 0.78) {
        const exists = unclearItems.some(
          (u) =>
            String(u.possibleMatch ?? "").toLowerCase() ===
            med.brand.toLowerCase()
        );
        if (!exists) {
          unclearItems.push({
            rawText: med.brand,
            possibleMatch: `${med.brand} ${med.strength}`,
            confidence: med.confidence,
            reason: "Handwriting confidence below 78% — please verify spelling and strength.",
          });
        }
      }
    }

    // Guarantee deterministic code-level safety audit ALWAYS runs on extracted meds
    const finalSafety =
      enrichedMedicines.length > 0
        ? checkPrescriptionSafety({
            newMeds: enrichedMedicines.map((m) => ({
              brand: m.brand,
              salt: m.salt,
              strength: m.strength,
            })),
            activeMeds: profileCtx.activeMedications,
            allergies: profileCtx.allergies,
            age: profileCtx.age,
          })
        : safetyFromTool ?? {
            overallLevel: "safe",
            summary:
              docType === "lab"
                ? "Lab report extracted. Review highlighted Borderline or High-Risk values with your doctor."
                : "No safety issues detected.",
            issues: [],
          };

    if (
      enrichedMedicines.length > 0 &&
      !trace.some((t) => t.toolName === "check_prescription_safety")
    ) {
      trace.push({
        toolName: "check_prescription_safety",
        title: "Deterministic Prescription Safety Audit",
        inputSummary: `${enrichedMedicines.length} extracted meds vs ${profileCtx.activeMedications.length} active meds`,
        outputSummary:
          finalSafety.issues.length === 0
            ? "No duplicate salts, allergies, or interactions found"
            : `${finalSafety.issues.length} safety flags (${finalSafety.overallLevel.toUpperCase()})`,
        durationMs: 2,
        status: finalSafety.overallLevel === "safe" ? "ok" : "warning",
      });
    }

    // Guarantee draft schedule is prepared for prescriptions (human-in-the-loop gate)
    const finalDraftSchedule =
      enrichedMedicines.length > 0
        ? draftMedicationSchedule(
            enrichedMedicines.map((m) => ({
              brand: m.brand,
              salt: m.salt,
              strength: m.strength,
              form: m.form,
              doseCode: m.doseCode,
              foodTiming: m.foodTiming,
              durationDays: m.durationDays,
            }))
          )
        : draftFromTool ?? [];

    const totalPotentialSavingsPkr = enrichedMedicines.reduce(
      (sum, m) => sum + (m.maxSavingsPkr || 0),
      0
    );

    if (!trace.some((t) => t.toolName === "get_profile_context")) {
      trace.unshift({
        toolName: "get_profile_context",
        title: "Loaded Family Profile Context",
        inputSummary: `profileId=${profileCtx.profileId}`,
        outputSummary: `${profileCtx.name} (${profileCtx.age}y) · ${profileCtx.activeMedications.length} active meds`,
        durationMs: Math.max(1, Date.now() - tProfileStart),
        status: "ok",
      });
    }

    return {
      documentType: docType,
      clinicOrLabName: String(parsed.clinicOrLabName ?? ""),
      patientNameOnDoc: String(parsed.patientNameOnDoc ?? profileCtx.name),
      language,
      modelUsed: activeModel,
      summaryLocalized: String(parsed.summaryLocalized ?? ""),
      summaryEn: String(parsed.summaryEn ?? ""),
      medicines: enrichedMedicines,
      labTests: rawLabList,
      unclearItems,
      safety: finalSafety,
      draftSchedule: finalDraftSchedule,
      totalPotentialSavingsPkr,
      trace,
      disclaimer: "",
    };
  }
);

/**
 * Function 2: `synthesizeSpeech`
 * Uses Vertex AI Gemini 3.8 Flash TTS (`gemini-3.8-flash-tts`) with native
 * Pakistani Urdu (`ur-PK`), Pashto (`ps-AF`), Hindi (`hi-IN`), and English (`en-IN`)
 * locales, wrapping raw 24kHz PCM into universal WAV for Android & Web parity.
 */
export const synthesizeSpeech = onCall(
  {
    timeoutSeconds: 60,
    memory: "512MiB",
    cors: true,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication required for voice playback.");
    }

    const body = request.data as {
      text?: string;
      language?: string;
      voiceName?: string;
    };

    const rawText = (body?.text ?? "").trim();
    if (!rawText) {
      throw new HttpsError("invalid-argument", "text is required for speech synthesis.");
    }

    if (rawText.length > MAX_TTS_CHARS) {
      throw new HttpsError(
        "invalid-argument",
        `text must be at most ${MAX_TTS_CHARS} characters.`
      );
    }
    const safeText = rawText;
    const langCode = supportedLanguage(body.language);
    const locale = ttsLocale(langCode);
    const voiceName = body.voiceName || "Kore";
    const prompt = `Read the following medical guidance calmly, slowly, and warmly for a family member in ${languageName(langCode)}: ${safeText}`;

    const ai = getVertexClient();
    let modelUsed = GEMINI_TTS_MODEL;
    let response;
    try {
      response = await ai.models.generateContent({
        model: modelUsed,
        contents: prompt,
        config: {
          responseModalities: ["AUDIO"],
          speechConfig: {
            languageCode: locale,
            voiceConfig: {
              prebuiltVoiceConfig: { voiceName },
            },
          },
        },
      });
    } catch (err) {
      console.warn("Primary TTS model fallback:", err);
      modelUsed = GEMINI_TTS_FALLBACK;
      response = await ai.models.generateContent({
        model: modelUsed,
        contents: prompt,
        config: {
          responseModalities: ["AUDIO"],
          speechConfig: {
            languageCode: locale,
            voiceConfig: {
              prebuiltVoiceConfig: { voiceName },
            },
          },
        },
      });
    }

    const parts = response.candidates?.[0]?.content?.parts ?? [];
    const audioPart = parts.find((p) => p.inlineData?.data);
    const base64Data = audioPart?.inlineData?.data;
    const inlineMime = audioPart?.inlineData?.mimeType ?? "audio/L16";

    if (!base64Data) {
      throw new HttpsError(
        "internal",
        "Voice model returned no audio data."
      );
    }

    const rawBytes = Buffer.from(base64Data, "base64");
    const isAlreadyWavOrMp3 =
      inlineMime.includes("wav") ||
      inlineMime.includes("mpeg") ||
      inlineMime.includes("mp3");

    const finalBuffer = isAlreadyWavOrMp3 ? rawBytes : pcmToWavBuffer(rawBytes, 24000, 1, 16);

    return {
      audioBase64: finalBuffer.toString("base64"),
      mimeType: isAlreadyWavOrMp3 ? inlineMime : "audio/wav",
      locale,
      voiceName,
      modelUsed,
    };
  }
);

/**
 * Function 3: `findNearbyCare`
 * Server-side Google Places API (New) proxy returning nearest open hospitals,
 * specialist clinics, diagnostic labs, or pharmacies with ratings & Maps links.
 */
export const findNearbyCare = onCall(
  {
    timeoutSeconds: 30,
    memory: "256MiB",
    cors: true,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication required.");
    }

    const body = request.data as {
      lat?: number;
      lng?: number;
      city?: string;
      facilityType?: string;
      specialistKeyword?: string;
      openNow?: boolean;
    };

    const facilityType = body.facilityType || "hospital";
    const keyword = body.specialistKeyword?.trim() || "";
    const city = body.city?.trim() || "Islamabad Pakistan";
    const textQuery = keyword
      ? `${keyword} ${facilityType} ${body.lat ? "" : `in ${city}`}`.trim()
      : `${facilityType} ${body.lat ? "" : `in ${city}`}`.trim();

    const apiKey = process.env.GOOGLE_PLACES_API_KEY;
    if (!apiKey) {
      // Safe fallback deep links when Places key is not yet configured in environment
      const encoded = encodeURIComponent(textQuery);
      return {
        source: "maps_deep_link_fallback",
        query: textQuery,
        places: [
          {
            name: `Search Open ${keyword || facilityType} on Google Maps`,
            address: body.lat
              ? `Near (${body.lat.toFixed(4)}, ${body.lng?.toFixed(4)})`
              : city,
            rating: null,
            userRatingCount: 0,
            openNow: true,
            phone: "",
            mapsUrl: body.lat && body.lng
              ? `https://www.google.com/maps/search/?api=1&query=${encoded}&center=${body.lat},${body.lng}`
              : `https://www.google.com/maps/search/?api=1&query=${encoded}`,
          },
        ],
      };
    }

    const runPlacesQuery = async (requireOpenNow: boolean) => {
      const payload: Record<string, unknown> = {
        textQuery,
        maxResultCount: 5,
        openNow: requireOpenNow,
      };
      if (typeof body.lat === "number" && typeof body.lng === "number") {
        payload.locationBias = {
          circle: {
            center: { latitude: body.lat, longitude: body.lng },
            radius: 10000.0,
          },
        };
      }

      const res = await fetch(
        "https://places.googleapis.com/v1/places:searchText",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "X-Goog-Api-Key": apiKey,
            "X-Goog-FieldMask":
              "places.displayName,places.formattedAddress,places.rating,places.userRatingCount,places.currentOpeningHours.openNow,places.googleMapsUri,places.nationalPhoneNumber",
          },
          body: JSON.stringify(payload),
        }
      );

      if (!res.ok) {
        const errText = await res.text();
        throw new Error(`Places API error ${res.status}: ${errText}`);
      }
      return (await res.json()) as { places?: Array<Record<string, unknown>> };
    };

    let data = await runPlacesQuery(body.openNow !== false);
    if (!data.places || data.places.length === 0) {
      data = await runPlacesQuery(false);
    }

    const places = (data.places ?? []).slice(0, 3).map((p) => {
      const displayName = p.displayName as { text?: string } | undefined;
      const hours = p.currentOpeningHours as { openNow?: boolean } | undefined;
      return {
        name: displayName?.text ?? "Medical Facility",
        address: String(p.formattedAddress ?? ""),
        rating: typeof p.rating === "number" ? p.rating : null,
        userRatingCount:
          typeof p.userRatingCount === "number" ? p.userRatingCount : 0,
        openNow: hours?.openNow ?? null,
        phone: String(p.nationalPhoneNumber ?? ""),
        mapsUrl: String(
          p.googleMapsUri ??
            `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(
              displayName?.text ?? textQuery
            )}`
        ),
      };
    });

    return {
      source: "google_places_v1",
      query: textQuery,
      places,
    };
  }
);

interface DietFoodItemPayload {
  id: string;
  name: string;
  tagline: string;
  portion: string;
  howToServe: string;
  bestTime: string;
  whyRecommended: string;
  medicineNote: string;
  cautions: string[];
  imageQuery?: string;
  imageUrl?: string;
  cardColor?: string;
}

interface LatestScanContextPayload {
  scanId?: string;
  documentType?: string;
  clinicOrLabName?: string;
  summaryEn?: string;
  medicines?: Array<{ brand?: string; salt?: string; strength?: string; foodTiming?: string }>;
  labTests?: Array<{ testName?: string; patientValue?: string; referenceRange?: string; status?: string }>;
}

interface VitalContextPayload {
  type: string;
  value: number;
  secondaryValue?: number | null;
  unit?: string;
}

function sanitizeDietItems(
  rawList: unknown,
  categoryKey: string,
  isLimit: boolean
): DietFoodItemPayload[] {
  if (!Array.isArray(rawList)) return [];
  const items: DietFoodItemPayload[] = [];
  for (let i = 0; i < Math.min(rawList.length, 6); i++) {
    const entry = rawList[i];
    if (!entry) continue;
    if (typeof entry === "string") {
      const clean = entry.trim();
      if (!clean) continue;
      items.push({
        id: `${categoryKey}_${i}`,
        name: clean,
        tagline: isLimit
          ? "Limit intake to support your health targets"
          : "Practical everyday Pakistani home option",
        portion: isLimit
          ? "Keep minimal or avoid daily intake"
          : "1 standard home serving",
        howToServe: isLimit
          ? "Swap with a low-salt, low-sugar home-cooked alternative."
          : "Prepare fresh at home with minimal oil and salt.",
        bestTime: isLimit
          ? "Best avoided, especially late at night"
          : "With balanced daytime meals",
        whyRecommended: clean,
        medicineNote: "Confirm major diet adjustments with your doctor or pharmacist.",
        cautions: [],
      });
      continue;
    }
    if (typeof entry === "object") {
      const obj = entry as Record<string, unknown>;
      const name = String(obj.name ?? obj.title ?? "").trim();
      if (!name) continue;
      const cautions = Array.isArray(obj.cautions)
        ? obj.cautions
            .map((c) => String(c ?? "").trim())
            .filter((c) => c.length > 0)
            .slice(0, 4)
        : [];
      const imageQuery = String(obj.imageQuery ?? obj.photoQuery ?? "").trim();
      const imageUrl = String(obj.imageUrl ?? "").trim();
      const rawCardColor = String(obj.cardColor ?? obj.cardColorHex ?? "").trim();
      const cardColor = /^#[0-9A-Fa-f]{6}$/.test(rawCardColor)
        ? rawCardColor.toUpperCase()
        : "";
      items.push({
        id: String(obj.id ?? `${categoryKey}_${i}`).trim() || `${categoryKey}_${i}`,
        name,
        tagline: String(obj.tagline ?? obj.summary ?? "").trim(),
        portion: String(obj.portion ?? obj.howMuch ?? "").trim(),
        howToServe: String(obj.howToServe ?? obj.preparation ?? obj.swap ?? "").trim(),
        bestTime: String(obj.bestTime ?? obj.timing ?? "").trim(),
        whyRecommended: String(obj.whyRecommended ?? obj.reason ?? "").trim(),
        medicineNote: String(obj.medicineNote ?? "").trim(),
        cautions,
        ...(imageQuery ? { imageQuery } : {}),
        ...(imageUrl.startsWith("https://") ? { imageUrl } : {}),
        ...(cardColor ? { cardColor } : {}),
      });
    }
  }
  return items;
}

async function enrichDietItemsWithPhotos(
  items: DietFoodItemPayload[]
): Promise<DietFoodItemPayload[]> {
  return Promise.all(
    items.map(async (item) => {
      if (item.imageUrl && item.imageUrl.startsWith("https://")) {
        return item;
      }
      const query = (item.imageQuery || item.name).trim();
      if (!query) return item;
      try {
        const resolved = await resolveFoodPhotoUrl(db, query);
        if (resolved?.imageUrl) {
          return { ...item, imageUrl: resolved.imageUrl };
        }
      } catch (err) {
        console.warn(`Food photo resolve failed for "${query}":`, err);
      }
      return item;
    })
  );
}

/**
 * Function 4: `generateDietGuide`
 * Generates & caches a richly structured 4-category Pakistani household daily
 * food & fruit guide (Cooked Food, Fruits, Vegetables, Limit / Avoid) incorporating
 * the patient's profile, active medicines, recent vitals, and latest scanned
 * prescriptions/lab reports. Every item includes exact portion ("how much"),
 * preparation/serving instructions ("how to serve"), timing, clinical rationale,
 * and food-drug safety notes.
 */
export const generateDietGuide = onCall(
  {
    timeoutSeconds: 90,
    memory: "512MiB",
    cors: true,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication required.");
    }

    const uid = request.auth.uid;
    const body = request.data as {
      profileId?: string;
      language?: string;
      fallbackProfileContext?: Partial<ProfileContextPayload>;
      latestScanContext?: LatestScanContextPayload;
      recentVitals?: VitalContextPayload[];
    };

    const profileId = body.profileId || "profile_ammi";
    const profileCtx = await loadProfileContext(
      uid,
      profileId,
      body.fallbackProfileContext
    );
    const language = supportedLanguage(
      body.language,
      supportedLanguage(profileCtx.preferredLanguage)
    );

    // Pull recent scans & recent vitals from Firestore (merged with any client-passed latest scan)
    let recentScansSummary: string[] = [];
    let recentVitalsList: VitalContextPayload[] = Array.isArray(body.recentVitals)
      ? body.recentVitals.slice(0, 8)
      : [];

    try {
      const profileRef = db
        .collection("users")
        .doc(uid)
        .collection("profiles")
        .doc(profileId);
      const [scansSnap, vitalsSnap] = await Promise.all([
        profileRef.collection("scans").orderBy("createdAt", "desc").limit(3).get(),
        profileRef.collection("vitals").orderBy("takenAt", "desc").limit(6).get(),
      ]);

      recentScansSummary = scansSnap.docs.map((doc) => {
        const s = doc.data();
        const extracted = (s.extracted ?? {}) as Record<string, unknown>;
        const labTests = Array.isArray(extracted.labTests)
          ? (extracted.labTests as Array<Record<string, unknown>>)
              .map((t) => `${t.testName}: ${t.patientValue} (${t.status})`)
              .join(", ")
          : "";
        const meds = Array.isArray(extracted.medicines)
          ? (extracted.medicines as Array<Record<string, unknown>>)
              .map((m) => `${m.brand} (${m.salt})`)
              .join(", ")
          : "";
        return `[${s.type || "scan"}] ${s.summaryEn || ""}${labTests ? ` | Labs: ${labTests}` : ""}${meds ? ` | Meds: ${meds}` : ""}`.trim();
      });

      if (vitalsSnap.docs.length > 0) {
        recentVitalsList = vitalsSnap.docs.map((doc) => {
          const v = doc.data();
          return {
            type: String(v.type ?? "sugar"),
            value: typeof v.value === "number" ? v.value : 0,
            secondaryValue:
              typeof v.secondaryValue === "number" ? v.secondaryValue : null,
            unit: String(v.unit ?? ""),
          };
        });
      }
    } catch (err) {
      console.warn("Firestore scans/vitals context fallback used:", err);
    }

    const latestScan = body.latestScanContext;
    if (latestScan) {
      const labStr = Array.isArray(latestScan.labTests)
        ? latestScan.labTests
            .map((t) => `${t.testName}: ${t.patientValue} [${t.status}]`)
            .join(", ")
        : "";
      const medStr = Array.isArray(latestScan.medicines)
        ? latestScan.medicines
            .map((m) => `${m.brand} (${m.salt ?? ""} ${m.strength ?? ""})`.trim())
            .join(", ")
        : "";
      const freshLine = `[LATEST SCAN: ${latestScan.documentType || "report"}${latestScan.clinicOrLabName ? ` · ${latestScan.clinicOrLabName}` : ""}] ${latestScan.summaryEn || ""}${labStr ? ` | Labs: ${labStr}` : ""}${medStr ? ` | Meds: ${medStr}` : ""}`.trim();
      recentScansSummary = [freshLine, ...recentScansSummary].slice(0, 4);
    }

    const vitalsText =
      recentVitalsList.length > 0
        ? recentVitalsList
            .map((v) =>
              v.type === "bp" && v.secondaryValue
                ? `BP ${v.value}/${v.secondaryValue} ${v.unit || "mmHg"}`
                : `${v.type} ${v.value} ${v.unit || ""}`.trim()
            )
            .join(", ")
        : "None recorded";

    const prompt = `You are Hecwa's Clinical Nutrition Support AI for Pakistani families.
Generate a deeply practical, personalized daily Food & Fruit Guide for this patient using ALL stored profile, medicine, vital, and scanned report information below:

PATIENT PROFILE:
- Name: ${profileCtx.name} (${profileCtx.relation}), Age: ${profileCtx.age}, Gender: ${profileCtx.gender}
- Chronic Conditions: ${profileCtx.conditions.join(", ") || "General wellness"}
- Allergies (NEVER recommend anything conflicting!): ${profileCtx.allergies.join(", ") || "None"}
- Active Medications: ${profileCtx.activeMedications.map((m) => `${m.brand} (${m.salt} ${m.strength}, ${m.withFood})`).join("; ") || "None"}
- Recent Vitals: ${vitalsText}
- Scanned Prescriptions & Lab Reports:
${recentScansSummary.length > 0 ? recentScansSummary.map((s) => `  • ${s}`).join("\n") : "  • None yet"}

TARGET OUTPUT LANGUAGE: ${languageName(language)}

STRICT CLINICAL & UX RULES:
1. Frame strictly as supportive daily nutrition ALONGSIDE doctor-prescribed treatment — NEVER as a replacement for medicine, and NEVER diagnose or change doses.
2. Use realistic, affordable, everyday Pakistani household foods, fruits, and vegetables (e.g., moong daal, jau ka daliya, guava/amrood, apple with peel, anaar, karela, bhindi, palak, kachumber salad, plain dahi, grilled fish/chicken, achaar, sugary chai, paratha).
3. Check for real food-drug and food-condition clashes (e.g., grapefruit with statins/amlodipine, excess salt/achaar with hypertension, sugary chai/mithai/white bread with elevated sugar/HbA1c, dairy timing with antibiotics, heavy oily food with gastric reflux or high cholesterol).
4. Keep EVERY field SHORT, CRISP, and SCANNABLE for busy users (no long paragraphs — 1 concise sentence per field):
   - "name": short recognizable food/fruit name
   - "tagline": 1 punchy takeaway (max 8 words) shown directly on the card
   - "portion": SHORT exact quantity ("How much", max 8 words, e.g., "1 medium guava, once daily")
   - "howToServe": 1 concise prep step (max 18 words; for limitAvoid, name the healthier Pakistani swap)
   - "bestTime": short timing (max 8 words, e.g., "Mid-morning (11 AM)")
   - "whyRecommended": 1 crisp personalized AI sentence (max 20 words) linking directly to their labs, vitals, or conditions
   - "medicineNote": 1 brief sentence (max 16 words) on compatibility/timing with their active medicines
   - "cautions": 2 very short practical tips (max 10 words each)
   - "imageQuery": 1-3 simple ENGLISH words for looking up a real photograph of this exact food/fruit/vegetable (e.g., "guava fruit", "red apple", "lentil dal", "spinach", "bitter melon", "masala chai", "paratha") — ALWAYS in English even when target language is Urdu/Pashto/Hindi
   - "cardColor": rich, saturated food-matched hex color for the full card backdrop with high contrast for white text (e.g., "#2C7E52" for guava/greens, "#B82D34" for apple/pomegranate, "#B57618" for daal/oats/banana, "#137F6E" for salad/spinach, "#8E2434" for limit/avoid foods)
5. Keep all text in ${languageName(language)}, warm, scannable, and easy for elderly parents and busy caregivers to read or listen to in ~10 seconds. Never mention emergency phone numbers.

Return ONLY a single valid JSON object (no markdown outside JSON):
{
  "basedOnSummary": "1 concise line explaining what patient info/scan tailored this guide",
  "cookedFood": [ /* 3 rich objects */ ],
  "fruits": [ /* 3 rich objects */ ],
  "vegetables": [ /* 3 rich objects */ ],
  "limitAvoid": [ /* 3-4 rich objects */ ],
  "disclaimer": "short supportive nutrition disclaimer in target language"
}`;

    const ai = getVertexClient();
    let response;
    try {
      response = await ai.models.generateContent({
        model: GEMINI_AGENT_MODEL,
        contents: prompt,
        config: { temperature: 0.2 },
      });
    } catch (err) {
      console.warn("Primary diet model fallback:", err);
      response = await ai.models.generateContent({
        model: GEMINI_AGENT_FALLBACK,
        contents: prompt,
        config: { temperature: 0.2 },
      });
    }

    let parsed: Record<string, unknown> = {};
    try {
      parsed = JSON.parse(stripJsonFences(response.text ?? "{}")) as Record<
        string,
        unknown
      >;
    } catch (err) {
      console.warn("Diet JSON parse fallback:", err);
      parsed = {};
    }

    const [cookedFood, fruits, vegetables, limitAvoid] = await Promise.all([
      enrichDietItemsWithPhotos(sanitizeDietItems(parsed.cookedFood, "cooked", false)),
      enrichDietItemsWithPhotos(sanitizeDietItems(parsed.fruits, "fruit", false)),
      enrichDietItemsWithPhotos(sanitizeDietItems(parsed.vegetables, "veg", false)),
      enrichDietItemsWithPhotos(sanitizeDietItems(parsed.limitAvoid, "limit", true)),
    ]);

    const dietGuide = {
      version: 2,
      language,
      updatedAt: Date.now(),
      ...(latestScan?.scanId ? { sourceScanId: String(latestScan.scanId) } : {}),
      basedOnSummary: String(
        parsed.basedOnSummary ??
          `Tailored for ${profileCtx.name.split(" ")[0]} from profile, medications & scans`
      ),
      cookedFood,
      fruits,
      vegetables,
      limitAvoid,
      disclaimer: String(
        parsed.disclaimer ??
          "Daily nutritional support alongside doctor-prescribed treatment — never a replacement for medicine."
      ),
    };

    try {
      await db
        .collection("users")
        .doc(uid)
        .collection("profiles")
        .doc(profileId)
        .set(
          {
            dietGuide,
            updatedAt: new Date().toISOString(),
          },
          { merge: true }
        );
    } catch (err) {
      console.warn("Could not cache dietGuide to Firestore:", err);
    }

    return dietGuide;
  }
);

/**
 * Function 4b: `resolveFoodPhoto`
 * Resolves and caches a real food/fruit/vegetable photograph in Firestore
 * (`food_photo_cache`) using Pexels/Unsplash (when configured) or Wikimedia
 * Commons / Wikipedia REST (zero API key required).
 */
export const resolveFoodPhoto = onCall(
  {
    timeoutSeconds: 20,
    memory: "256MiB",
    cors: true,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication required.");
    }
    const body = request.data as { query?: string };
    const query = String(body?.query ?? "").trim().slice(0, 80);
    if (!query) {
      throw new HttpsError("invalid-argument", "query is required.");
    }
    const resolved = await resolveFoodPhotoUrl(db, query);
    return {
      imageUrl: resolved?.imageUrl ?? null,
      source: resolved?.source ?? null,
      query,
    };
  }
);

const EMERGENCY_PATTERNS = [
  /chest\s*pain/i,
  /heart\s*attack/i,
  /can'?t\s*breathe|shortness\s*of\s*breath|severe\s*breathing|breathing\s*difficulty/i,
  /faint(ing|ed)|unconscious|passed\s*out/i,
  /stroke|face\s*droop|slurred\s*speech|paralysis/i,
  /heavy\s*bleeding|vomiting\s*blood|coughing\s*blood/i,
  /suicid|self[\s-]*harm|kill\s*myself|overdose/i,
  /سینے\s*میں\s*درد|سانس\s*بند|بے\s*ہوش|فالج|بہت\s*خون/u,
  /seene\s*mein\s*dard|saans\s*nahi|behosh|falij/i,
  /د\s*سینې\s*درد|ساه\s*بنده|بې\s*هوشه/u,
];

/**
 * Function 5: `sehatAssistantChat`
 * Stateful Vertex AI Gemini 3.8 Flash assistant with deterministic Emergency
 * Red-Flag Gate, strict Health-Only Topic Guard, vital delta logging, and Care Navigation.
 */
export const sehatAssistantChat = onCall(
  {
    timeoutSeconds: 90,
    memory: "1GiB",
    cors: true,
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication required.");
    }

    const uid = request.auth.uid;
    const body = request.data as {
      message?: string;
      profileId?: string;
      language?: string;
      history?: Array<{ role: "user" | "model"; text: string }>;
      fallbackProfileContext?: Partial<ProfileContextPayload>;
    };

    const userMsg = (body.message ?? "").trim();
    if (!userMsg) {
      throw new HttpsError("invalid-argument", "message is required.");
    }
    if (userMsg.length > MAX_CHAT_CHARS) {
      throw new HttpsError(
        "invalid-argument",
        `message must be at most ${MAX_CHAT_CHARS} characters.`
      );
    }

    const profileId = body.profileId || "profile_ammi";
    const profileCtx = await loadProfileContext(
      uid,
      profileId,
      body.fallbackProfileContext
    );
    const language = supportedLanguage(
      body.language,
      supportedLanguage(profileCtx.preferredLanguage)
    );

    // Deterministic Emergency Red-Flag Gate — bypasses normal chat immediately!
    if (EMERGENCY_PATTERNS.some((rx) => rx.test(userMsg))) {
      return {
        isEmergency: true,
        reply:
          language === "ur"
            ? "یہ علامات ہنگامی ہو سکتی ہیں۔ براہ کرم فوراً قریبی ایمرجنسی ہسپتال جائیں۔"
            : language === "ps"
            ? "دا نښې ممکن بیړنۍ وي. مهرباني وکړئ سمدستي نږدې بیړني روغتون ته لاړ شئ."
            : "These symptoms may indicate a medical emergency. Please go to the nearest Emergency Room right now.",
        nearbyEmergencyQuery: "Emergency Hospital near me",
        trace: [
          {
            toolName: "emergency_red_flag_gate",
            title: "Emergency Red-Flag Gate Triggered",
            inputSummary: "Critical symptom pattern detected",
            outputSummary: "Immediate nearest ER routing",
            durationMs: 1,
            status: "warning",
          },
        ],
        disclaimer: "",
      };
    }

    const ai = getVertexClient();
    const systemInstruction = `You are Hecwa Assistant for ${profileCtx.name} (${profileCtx.relation}, Age ${profileCtx.age}, Allergies: ${profileCtx.allergies.join(", ") || "None"}, Conditions: ${profileCtx.conditions.join(", ") || "None"}).
Active Medications: ${profileCtx.activeMedications.map((m) => `${m.brand} (${m.salt} ${m.strength}, ${m.doseCode}, times: ${m.times.join("/")})`).join("; ") || "None"}.

STRICT RULES:
1. HEALTH-ONLY TOPIC GUARD: Answer ONLY questions about health, symptoms, medicines, lab tests, vitals, diet, fitness, and finding doctors. If the user asks off-topic questions (politics, coding, movies, cricket, math, etc.), politely decline in ${languageName(language)} and remind them you are a dedicated family health assistant.
2. NEVER diagnose diseases, prescribe new medicines, or alter doses.
3. Reply warmly in ${languageName(language)}.
4. When reporting body pain or symptoms, suggest the right specialist type (without diagnosing), possible lab tests to discuss with the doctor, and include a concise English Doctor Handover Note summarizing age, symptoms, active meds, and allergies.
5. Return ONLY JSON:
{
  "reply": "response in target language",
  "offTopicDeclined": false,
  "vitalLogged": null | { "type": "bp"|"sugar"|"hba1c"|"cholesterol", "value": number, "secondaryValue": number|null, "unit": "string", "deltaNote": "string", "isConcerning": boolean },
  "careNavigation": null | { "specialistType": "string", "discussionLabs": ["string"], "nearbyQuery": "string", "doctorHandoverEn": "string" }
}`;

    const safeHistory = (Array.isArray(body.history) ? body.history : [])
      .filter(
        (item): item is { role: "user" | "model"; text: string } =>
          (item.role === "user" || item.role === "model") &&
          typeof item.text === "string"
      )
      .slice(-MAX_HISTORY_ITEMS)
      .map((item) => ({
        role: item.role,
        text: item.text.trim().slice(0, MAX_HISTORY_ITEM_CHARS),
      }))
      .filter((item) => item.text.length > 0);
    const chatContents: Content[] = [
      ...safeHistory.map((item) => ({
        role: item.role,
        parts: [{ text: item.text }],
      })),
      { role: "user", parts: [{ text: userMsg }] },
    ];

    const tStart = Date.now();
    const response = await ai.models.generateContent({
      model: GEMINI_AGENT_MODEL,
      contents: chatContents,
      config: { systemInstruction, temperature: 0.2 },
    });

    let parsed: Record<string, unknown> = {};
    try {
      parsed = JSON.parse(stripJsonFences(response.text ?? "{}")) as Record<
        string,
        unknown
      >;
    } catch {
      parsed = { reply: response.text ?? "", offTopicDeclined: false };
    }

    // Persist any conversational vital update straight into Firestore
    const vitalLogged = parsed.vitalLogged as Record<string, unknown> | null;
    if (vitalLogged && typeof vitalLogged.value === "number" && vitalLogged.value > 0) {
      const vitalId = `vital_chat_${Date.now()}`;
      const nowIso = new Date().toISOString();
      try {
        await db
          .collection("users")
          .doc(uid)
          .collection("profiles")
          .doc(profileId)
          .collection("vitals")
          .doc(vitalId)
          .set({
            id: vitalId,
            profileId,
            type: String(vitalLogged.type ?? "sugar"),
            value: vitalLogged.value,
            ...(typeof vitalLogged.secondaryValue === "number"
              ? { secondaryValue: vitalLogged.secondaryValue }
              : {}),
            unit: String(vitalLogged.unit ?? "mg/dL"),
            source: "chat",
            note: String(vitalLogged.deltaNote ?? userMsg.slice(0, 120)),
            takenAt: nowIso,
            updatedAt: nowIso,
          });
      } catch (err) {
        console.warn("Could not persist chat vital to Firestore:", err);
      }
    }

    return {
      isEmergency: false,
      reply: String(parsed.reply ?? ""),
      offTopicDeclined: Boolean(parsed.offTopicDeclined),
      vitalLogged: vitalLogged ?? null,
      careNavigation: parsed.careNavigation ?? null,
      trace: [
        {
          toolName: "sehat_assistant_gemini",
          title: `Vertex AI (${GEMINI_AGENT_MODEL})`,
          inputSummary: `Profile: ${profileCtx.name} · Lang: ${language}`,
          outputSummary: vitalLogged
            ? `Logged ${vitalLogged.type} = ${vitalLogged.value}`
            : parsed.careNavigation
            ? "Generated Care Navigation Card + Doctor Handover"
            : "Localized health guidance generated",
          durationMs: Date.now() - tStart,
          status: "ok",
        },
      ],
      disclaimer: "",
    };
  }
);
