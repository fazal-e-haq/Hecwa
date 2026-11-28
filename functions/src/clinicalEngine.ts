import medicinesData from "./data/medicines_pk.json";
import interactionsData from "./data/interactions.json";

export interface MedicineCatalogEntry {
  id: string;
  brand: string;
  salt: string;
  strength: string;
  form: string;
  manufacturer: string;
  drapRegNo: string;
  officialPricePkr: number;
  packSize: string;
  category: string;
  allergyGroup: string;
  foodTiming: string;
  purposeEn: string;
}

export interface InteractionEntry {
  id: string;
  saltA: string;
  saltB: string;
  severity: "high" | "moderate";
  note: string;
}

export interface MedInput {
  brand: string;
  salt?: string;
  strength?: string;
  form?: string;
  doseCode?: string;
  foodTiming?: string;
  durationDays?: number;
}

export interface SameSaltAlternative {
  id: string;
  brand: string;
  salt: string;
  strength: string;
  form: string;
  manufacturer: string;
  drapRegNo: string;
  officialPricePkr: number;
  packSize: string;
  savingsPkr: number;
}

export interface SafetyIssue {
  category: "duplicate_salt" | "allergy_clash" | "drug_interaction" | "age_dose_caution";
  severity: "danger" | "caution";
  title: string;
  detail: string;
  involvedMedicines: string[];
}

export interface SafetyAuditResult {
  overallLevel: "safe" | "caution" | "danger";
  summary: string;
  issues: SafetyIssue[];
}

export interface DraftScheduleItem {
  brand: string;
  salt: string;
  strength: string;
  form: string;
  doseCode: string;
  times: string[];
  periodLabels: string[];
  withFood: string;
  durationDays: number;
  estimatedPkrSavings: number;
}

export const MEDICINES_CATALOG: MedicineCatalogEntry[] =
  medicinesData as MedicineCatalogEntry[];

export const INTERACTIONS_CATALOG: InteractionEntry[] =
  interactionsData as InteractionEntry[];

const CONFIRM_SUFFIX = "Please confirm with your doctor or pharmacist.";

function normalize(value?: string): string {
  return (value ?? "").trim().toLowerCase().replace(/\s+/g, " ");
}

/** Splits combination salts like "Sitagliptin + Metformin" into atomic salts. */
export function extractAtomicSalts(rawSalt: string): string[] {
  return rawSalt
    .split(/[+/&,]/)
    .map((part) => normalize(part))
    .filter((part) => part.length > 0);
}

/** Resolves a brand or salt input against our verified 85-brand Pakistani dataset. */
export function resolveCatalogEntry(
  brand?: string,
  salt?: string,
  strength?: string
): MedicineCatalogEntry | undefined {
  const normBrand = normalize(brand);
  const normSalt = normalize(salt);
  const normStrength = normalize(strength);

  if (normBrand) {
    const exactBrandStrength = MEDICINES_CATALOG.find(
      (m) =>
        normalize(m.brand) === normBrand &&
        (!normStrength || normalize(m.strength) === normStrength)
    );
    if (exactBrandStrength) return exactBrandStrength;

    const brandMatch = MEDICINES_CATALOG.find(
      (m) =>
        normalize(m.brand) === normBrand ||
        normalize(m.brand).startsWith(normBrand) ||
        normBrand.startsWith(normalize(m.brand))
    );
    if (brandMatch) return brandMatch;
  }

  if (normSalt) {
    const saltMatch = MEDICINES_CATALOG.find(
      (m) =>
        normalize(m.salt) === normSalt &&
        (!normStrength || normalize(m.strength) === normStrength)
    );
    if (saltMatch) return saltMatch;

    return MEDICINES_CATALOG.find((m) => normalize(m.salt) === normSalt);
  }

  return undefined;
}

/**
 * Tool 2: `find_same_salt_alternatives`
 * Strictly queries the grounded Pakistani medicines dataset sorted ascending by PKR.
 * Never invents brands or prices.
 */
export function findSameSaltAlternatives(params: {
  salt: string;
  strength?: string;
  form?: string;
  prescribedBrand?: string;
}): {
  prescribedPricePkr: number | null;
  alternatives: SameSaltAlternative[];
  maxSavingsPkr: number;
} {
  const normSalt = normalize(params.salt);
  const normStrength = normalize(params.strength);
  const normForm = normalize(params.form);
  const normBrand = normalize(params.prescribedBrand);

  const prescribedEntry = resolveCatalogEntry(
    params.prescribedBrand,
    params.salt,
    params.strength
  );
  const resolvedSalt = normSalt || normalize(prescribedEntry?.salt);
  if (!resolvedSalt) {
    return { prescribedPricePkr: null, alternatives: [], maxSavingsPkr: 0 };
  }

  let matches = MEDICINES_CATALOG.filter((m) => {
    if (normalize(m.salt) !== resolvedSalt) return false;
    if (normStrength && normalize(m.strength) !== normStrength) return false;
    if (normForm && !normalize(m.form).includes(normForm)) return false;
    return true;
  });

  if (matches.length === 0 && (normStrength || normForm)) {
    matches = MEDICINES_CATALOG.filter(
      (m) => normalize(m.salt) === resolvedSalt
    );
  }

  matches.sort((a, b) => a.officialPricePkr - b.officialPricePkr);

  const prescribedPrice = prescribedEntry?.officialPricePkr ??
    (matches.length > 0 ? matches[matches.length - 1].officialPricePkr : null);

  const alternatives: SameSaltAlternative[] = matches.map((m) => ({
    id: m.id,
    brand: m.brand,
    salt: m.salt,
    strength: m.strength,
    form: m.form,
    manufacturer: m.manufacturer,
    drapRegNo: m.drapRegNo,
    officialPricePkr: m.officialPricePkr,
    packSize: m.packSize,
    savingsPkr:
      prescribedPrice !== null && prescribedPrice > m.officialPricePkr
        ? prescribedPrice - m.officialPricePkr
        : 0,
  }));

  const cheaperOnly = normBrand
    ? alternatives.filter((a) => normalize(a.brand) !== normBrand)
    : alternatives;
  const maxSavingsPkr =
    cheaperOnly.length > 0
      ? Math.max(...cheaperOnly.map((a) => a.savingsPkr), 0)
      : 0;

  return {
    prescribedPricePkr: prescribedPrice,
    alternatives,
    maxSavingsPkr,
  };
}

const ALLERGY_SYNONYM_GROUPS: Record<string, string[]> = {
  penicillin: [
    "penicillin",
    "amoxicillin",
    "ampicillin",
    "augmentin",
    "calamox",
    "amclav",
    "amoxil",
    "wymox",
    "beta-lactam",
    "clavulanic",
  ],
  nsaid: [
    "nsaid",
    "ibuprofen",
    "diclofenac",
    "naproxen",
    "mefenamic",
    "brufen",
    "voltaren",
    "voren",
    "ponstan",
    "synflex",
  ],
  aspirin: ["aspirin", "salicylate", "loprin", "ascard", "disprin"],
  sulfa: ["sulfa", "sulfonamide", "sulfonylurea", "glimepiride", "gliclazide"],
  cephalosporin: ["cephalosporin", "cefixime", "cefspan", "caricef"],
};

/**
 * Tool 3: `check_prescription_safety`
 * Deterministic code-level audit:
 * 1. Exact & atomic active-salt duplicate check (new vs active AND new vs new)
 * 2. Allergy group & salt clash check against patient profile
 * 3. Curated drug-salt interaction pairs lookup
 * 4. Pediatric & elderly age caution rules
 */
export function checkPrescriptionSafety(params: {
  newMeds: MedInput[];
  activeMeds: MedInput[];
  allergies: string[];
  age?: number;
}): SafetyAuditResult {
  const issues: SafetyIssue[] = [];
  const seenKeys = new Set<string>();

  const addUnique = (key: string, issue: SafetyIssue) => {
    if (seenKeys.has(key)) return;
    seenKeys.add(key);
    const detail = issue.detail.endsWith(CONFIRM_SUFFIX)
      ? issue.detail
      : `${issue.detail.trim()} ${CONFIRM_SUFFIX}`;
    issues.push({ ...issue, detail });
  };

  const enrichMed = (m: MedInput) => {
    const catalog = resolveCatalogEntry(m.brand, m.salt, m.strength);
    const salt = m.salt && m.salt.trim().length > 0 ? m.salt : catalog?.salt ?? "";
    const atomicSalts = extractAtomicSalts(salt);
    return {
      brand: m.brand || catalog?.brand || "Medicine",
      salt,
      atomicSalts,
      allergyGroup: normalize(catalog?.allergyGroup),
      strength: m.strength || catalog?.strength || "",
    };
  };

  const enrichedNew = params.newMeds.map(enrichMed);
  const enrichedActive = params.activeMeds.map(enrichMed);
  const normAllergies = params.allergies
    .map((a) => normalize(a))
    .filter((a) => a.length > 0);

  // 1. Duplicate Active Salt: new meds vs active profile medications
  for (const newMed of enrichedNew) {
    for (const activeMed of enrichedActive) {
      const overlapping = newMed.atomicSalts.filter((s) =>
        activeMed.atomicSalts.includes(s)
      );
      if (overlapping.length > 0) {
        const saltName = overlapping[0];
        const key = `dup_active:${saltName}:${normalize(newMed.brand)}:${normalize(activeMed.brand)}`;
        addUnique(key, {
          category: "duplicate_salt",
          severity: "danger",
          title: `Duplicate Active Salt: ${capitalize(saltName)}`,
          detail: `${newMed.brand} contains ${capitalize(saltName)}, which matches the active medication ${activeMed.brand} (${activeMed.strength || activeMed.salt}) already on this profile. Taking both together can cause an accidental double dose.`,
          involvedMedicines: [newMed.brand, activeMed.brand],
        });
      }
    }
  }

  // 1b. Duplicate Active Salt within the same new prescription
  for (let i = 0; i < enrichedNew.length; i++) {
    for (let j = i + 1; j < enrichedNew.length; j++) {
      const a = enrichedNew[i];
      const b = enrichedNew[j];
      const overlapping = a.atomicSalts.filter((s) => b.atomicSalts.includes(s));
      if (overlapping.length > 0) {
        const saltName = overlapping[0];
        const key = `dup_new:${saltName}:${[normalize(a.brand), normalize(b.brand)].sort().join("|")}`;
        addUnique(key, {
          category: "duplicate_salt",
          severity: "danger",
          title: `Duplicate Salt on Same Prescription: ${capitalize(saltName)}`,
          detail: `Both ${a.brand} and ${b.brand} contain ${capitalize(saltName)}.`,
          involvedMedicines: [a.brand, b.brand],
        });
      }
    }
  }

  // 2. Allergy Clash Check (exact salt + brand + pharmacologic allergy group)
  for (const newMed of enrichedNew) {
    for (const allergy of normAllergies) {
      const synonyms = ALLERGY_SYNONYM_GROUPS[allergy] ?? [allergy];
      const haystack = [
        normalize(newMed.brand),
        normalize(newMed.salt),
        newMed.allergyGroup,
        ...newMed.atomicSalts,
      ].join(" ");

      const matched =
        newMed.allergyGroup === allergy ||
        synonyms.some((token) => haystack.includes(token));

      if (matched) {
        const key = `allergy:${allergy}:${normalize(newMed.brand)}`;
        addUnique(key, {
          category: "allergy_clash",
          severity: "danger",
          title: `Allergy Alert: ${capitalize(allergy)} Clash with ${newMed.brand}`,
          detail: `This profile has a recorded ${capitalize(allergy)} allergy. ${newMed.brand} (${newMed.salt || newMed.allergyGroup}) belongs to a conflicting medicine group and could trigger an allergic reaction.`,
          involvedMedicines: [newMed.brand],
        });
      }
    }
  }

  // 3. Curated Drug-Salt Interaction Lookup (new x active AND new x new)
  const checkPair = (
    medA: ReturnType<typeof enrichMed>,
    medB: ReturnType<typeof enrichMed>
  ) => {
    for (const pair of INTERACTIONS_CATALOG) {
      const aSalt = normalize(pair.saltA);
      const bSalt = normalize(pair.saltB);
      const medAHasA =
        normalize(medA.salt) === aSalt || medA.atomicSalts.includes(aSalt);
      const medBHasB =
        normalize(medB.salt) === bSalt || medB.atomicSalts.includes(bSalt);
      const medAHasB =
        normalize(medA.salt) === bSalt || medA.atomicSalts.includes(bSalt);
      const medBHasA =
        normalize(medB.salt) === aSalt || medB.atomicSalts.includes(aSalt);

      if ((medAHasA && medBHasB) || (medAHasB && medBHasA)) {
        const key = `interaction:${pair.id}:${[normalize(medA.brand), normalize(medB.brand)].sort().join("|")}`;
        addUnique(key, {
          category: "drug_interaction",
          severity: pair.severity === "high" ? "danger" : "caution",
          title: `Drug Interaction: ${medA.brand} + ${medB.brand}`,
          detail: pair.note,
          involvedMedicines: [medA.brand, medB.brand],
        });
      }
    }
  };

  for (const newMed of enrichedNew) {
    for (const activeMed of enrichedActive) {
      checkPair(newMed, activeMed);
    }
  }
  for (let i = 0; i < enrichedNew.length; i++) {
    for (let j = i + 1; j < enrichedNew.length; j++) {
      checkPair(enrichedNew[i], enrichedNew[j]);
    }
  }

  // 4. Age-Specific Clinical Cautions (Elderly >= 65 / Pediatric < 12)
  if (typeof params.age === "number") {
    if (params.age >= 65) {
      for (const newMed of enrichedNew) {
        if (newMed.allergyGroup === "nsaid") {
          addUnique(`age_elderly_nsaid:${normalize(newMed.brand)}`, {
            category: "age_dose_caution",
            severity: "caution",
            title: `Elderly Caution (Age ${params.age}): ${newMed.brand}`,
            detail: `Anti-inflammatory pain relievers like ${newMed.brand} (${newMed.salt}) require stomach and kidney monitoring in adults aged 65+.`,
            involvedMedicines: [newMed.brand],
          });
        }
      }
    } else if (params.age > 0 && params.age < 12) {
      for (const newMed of enrichedNew) {
        if (
          newMed.allergyGroup === "fluoroquinolone" ||
          newMed.allergyGroup === "aspirin"
        ) {
          addUnique(`age_pediatric:${normalize(newMed.brand)}`, {
            category: "age_dose_caution",
            severity: "danger",
            title: `Pediatric Caution (Age ${params.age}): ${newMed.brand}`,
            detail: `${newMed.brand} (${newMed.salt}) is generally avoided or strictly restricted in children under 12.`,
            involvedMedicines: [newMed.brand],
          });
        }
      }
    }
  }

  const hasDanger = issues.some((i) => i.severity === "danger");
  const hasCaution = issues.some((i) => i.severity === "caution");
  const overallLevel = hasDanger ? "danger" : hasCaution ? "caution" : "safe";

  const summary =
    overallLevel === "safe"
      ? "No duplicate salts, allergy clashes, or known major drug interactions were detected against this profile."
      : `${issues.length} safety ${issues.length === 1 ? "flag" : "flags"} detected against this profile's active history and allergies. ${CONFIRM_SUFFIX}`;

  return { overallLevel, summary, issues };
}

/**
 * Tool 4: `draft_medication_schedule`
 * Converts Pakistani prescription shorthand (OD/BD/TDS/QID/HS/1+0+1/1+1+1)
 * into editable Subah / Dopahar / Raat timestamps. Never writes to DB until user confirms.
 */
export function draftMedicationSchedule(meds: MedInput[]): DraftScheduleItem[] {
  return meds.map((med) => {
    const catalog = resolveCatalogEntry(med.brand, med.salt, med.strength);
    const code = (med.doseCode ?? "OD").trim().toUpperCase();
    const { times, periodLabels } = parseDoseCodeToTimes(code);
    const withFood = med.foodTiming || catalog?.foodTiming || "after_food";
    const salt = med.salt || catalog?.salt || "";
    const strength = med.strength || catalog?.strength || "";
    const savings = findSameSaltAlternatives({
      salt,
      strength,
      prescribedBrand: med.brand,
    }).maxSavingsPkr;

    return {
      brand: med.brand || catalog?.brand || "Medicine",
      salt,
      strength,
      form: med.form || catalog?.form || "Tablet",
      doseCode: code,
      times,
      periodLabels,
      withFood,
      durationDays:
        typeof med.durationDays === "number" && med.durationDays > 0
          ? med.durationDays
          : 7,
      estimatedPkrSavings: savings,
    };
  });
}

export function parseDoseCodeToTimes(codeRaw: string): {
  times: string[];
  periodLabels: string[];
} {
  const code = codeRaw.trim().toUpperCase().replace(/\s+/g, "");

  // Numeric Pakistani shorthand like 1+0+1, 1+1+1, 0+0+1, 1+0+0, 0+1+0
  const numericMatch = code.match(/^(\d+(?:\.\d+)?)\+(\d+(?:\.\d+)?)\+(\d+(?:\.\d+)?)$/);
  if (numericMatch) {
    const morning = parseFloat(numericMatch[1]);
    const afternoon = parseFloat(numericMatch[2]);
    const night = parseFloat(numericMatch[3]);
    const times: string[] = [];
    const periodLabels: string[] = [];
    if (morning > 0) {
      times.push("08:00");
      periodLabels.push("Subah");
    }
    if (afternoon > 0) {
      times.push("14:00");
      periodLabels.push("Dopahar");
    }
    if (night > 0) {
      times.push("20:00");
      periodLabels.push("Raat");
    }
    if (times.length > 0) return { times, periodLabels };
  }

  if (code.includes("TDS") || code.includes("TID") || code.includes("3X")) {
    return {
      times: ["08:00", "14:00", "21:00"],
      periodLabels: ["Subah", "Dopahar", "Raat"],
    };
  }
  if (code.includes("QID") || code.includes("4X")) {
    return {
      times: ["08:00", "13:00", "18:00", "22:00"],
      periodLabels: ["Subah", "Dopahar", "Shaam", "Raat"],
    };
  }
  if (code.includes("BD") || code.includes("BID") || code.includes("2X")) {
    return {
      times: ["08:00", "20:00"],
      periodLabels: ["Subah", "Raat"],
    };
  }
  if (code.includes("HS") || code.includes("NIGHT") || code.includes("RAAT")) {
    return {
      times: ["21:30"],
      periodLabels: ["Raat"],
    };
  }
  if (code.includes("SOS") || code.includes("PRN")) {
    return {
      times: ["09:00"],
      periodLabels: ["As Needed (SOS)"],
    };
  }

  // Default OD (Once Daily Morning)
  return {
    times: ["08:00"],
    periodLabels: ["Subah"],
  };
}

function capitalize(str: string): string {
  if (!str) return "";
  return str.charAt(0).toUpperCase() + str.slice(1);
}
