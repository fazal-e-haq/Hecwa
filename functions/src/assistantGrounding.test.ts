import test from "node:test";
import assert from "node:assert/strict";
import { validateAssistantAppAction, isAssistantGreeting, canDraftScanReminder, catalogHints, getPublicSearchRequest, latestValidVitals, linkedSearchSources, onlineAssistantModel, validateVitalDraft, wantsLatestVitals } from "./assistantGrounding";

test("only explicit bounded public searches are eligible", () => {
  assert.deepEqual(getPublicSearchRequest("Please search for Panadol syrup in Pakistan"), { kind: "public", topic: "Panadol syrup in Pakistan" });
  assert.deepEqual(getPublicSearchRequest("تلاش کریں: پیراسیٹامول شربت"), { kind: "public", topic: "پیراسیٹامول شربت" });
  assert.deepEqual(getPublicSearchRequest("Search karo ORS in Pakistan"), { kind: "public", topic: "ORS in Pakistan" });
  for (const query of ["search this medicine", "search my prescription", "search https://example.com", "search 1234567891234", "search"]) {
    assert.deepEqual(getPublicSearchRequest(query), { kind: "clarify" });
  }
  assert.deepEqual(getPublicSearchRequest("searchable health resources"), { kind: "none" });
  assert.deepEqual(getPublicSearchRequest("What is a fever?"), { kind: "none" });
});

test("only citations linked to an answer are returned; invalid URLs and duplicates are dropped", () => {
  const example = "https://www.dra.gov.pk/therapeutic-goods/drugs/pharmaceuticals/";
  assert.deepEqual(linkedSearchSources(undefined), []);
  assert.deepEqual(linkedSearchSources({
    groundingChunks: [
      { web: { uri: "https://example.com/unlinked" } },
      { web: { uri: example, title: "DRAP" } },
      { web: { uri: "javascript:alert(1)" } },
      { web: { uri: example, title: "Duplicate" } },
    ],
    groundingSupports: [{ groundingChunkIndices: [1, 2, 3, 7] }],
  }), [{ title: "DRAP", url: example }]);
});

test("catalog returns exact product variants rather than silently choosing a strength", () => {
  const rows = [
    { brand: "Panadol", salt: "Paracetamol", strength: "500mg", form: "Tablet" },
    { brand: "Panadol Extra", salt: "Paracetamol + Caffeine", strength: "500mg/65mg", form: "Tablet" },
    { brand: "Panadol Extra", salt: "Paracetamol + Caffeine", strength: "other", form: "Example" },
  ];
  assert.deepEqual(catalogHints("Explain PANADOL Extra, please", rows), rows.slice(1));
  assert.deepEqual(catalogHints("Is NotPanadol a brand?", rows), []);
});

test("a later complete reading wins; incomplete and corrupt values never override it", () => {
  const bp = { type: "bp", value: 118, secondaryValue: 74, unit: "mmHg", takenAt: "2026-12-01T12:00:00Z" };
  const updated = { ...bp, value: 120, takenAt: "2026-12-02T12:00:00Z" };
  assert.deepEqual(latestValidVitals([updated, bp,
    { ...bp, value: 54, secondaryValue: null, takenAt: "2026-12-03T12:00:00Z" },
    { ...bp, value: Infinity, takenAt: "2026-12-03T12:00:00Z" },
  ]), [updated]);
});

test("vital drafts match only explicit, complete readings in the current turn", () => {
  const bp = { type: "bp", value: 118, secondaryValue: 74 };
  assert.equal(validateVitalDraft(bp, "My BP is 118/74")?.unit, "mmHg");
  assert.equal(validateVitalDraft(bp, "بی پی: ۱۱۸/۷۴")?.secondaryValue, 74);
  for (const query of ["My BP is 54", "My BP was 118/74 yesterday", "Is 118/74 normal?", "118/74", "Log BP: 120/80", "What is my latest BP?"]) {
    assert.equal(validateVitalDraft(bp, query), null);
  }
  assert.equal(validateVitalDraft({ type: "sugar", value: 110 }, "My sugar is 110"), null);
  assert.equal(validateVitalDraft({ type: "sugar", value: 110 }, "My sugar is 110 mg/dL")?.unit, "mg/dL");
  assert.equal(validateVitalDraft({ type: "other", value: 110 }, "My sugar is 110 mg/dL"), null);
});

test("Hydrogen is opt-in at the server and unsupported model names fall back to Flash", () => {
  assert.equal(onlineAssistantModel(undefined), "gemini-3.8-flash");
  assert.equal(onlineAssistantModel("gemini-4-hydrogen"), "gemini-4-hydrogen");
  assert.equal(onlineAssistantModel("unknown"), "gemini-3.8-flash");
  assert.equal(wantsLatestVitals("What was my last blood pressure?"), true);
  assert.equal(wantsLatestVitals("My BP is 118/74"), false);
});

test("sources outside the health authority allowlist cannot make an answer grounded", () => {
  assert.deepEqual(linkedSearchSources({
    groundingChunks: [
      { web: { uri: "https://dra.gov.pk.example.com/data", domain: "dra.gov.pk" } },
      { web: { uri: "https://example.com/store" } },
      { web: { uri: "https://vertexaisearch.cloud.google.com/grounding-api-redirect/example" } },
    ],
    groundingSupports: [{ groundingChunkIndices: [0, 1, 2] }],
  }), []);
});

test("a scan cannot invent a strength, an as-needed alarm or a default frequency", () => {
  const complete = { brand: "Sample A", salt: "Sample A", strength: "200 mg", form: "tablet",
    doseCode: "OD", foodTiming: "after_food", durationDays: 7, confidence: 0.85 };
  assert.equal(canDraftScanReminder(complete), true);
  for (const change of [
    { concentration: "", strength: "" }, { doseCode: "" }, { doseCode: "PRN" },
    { doseCode: "not OD" }, { doseCode: "0+0+0" }, { doseCode: "2+0+1" },
    { durationDays: 0 }, { foodTiming: "" }, { confidence: 0.55 }, { confidence: 2 },
  ]) assert.equal(canDraftScanReminder({ ...complete, ...change }), false, JSON.stringify(change));
});

test("only entire greeting turns are routed away from patient context", () => {
  for (const text of [" Hi! ", "aoa", "السلام علیکم؟", "Good morning", "Ｈｉ"]) {
    assert.equal(isAssistantGreeting(text), true, text);
  }
  for (const text of ["Hi, my BP is 120/80", "Hey, look up Panadol", "سلام، سینے میں درد", "good morning reminder"]) {
    assert.equal(isAssistantGreeting(text), false, text);
  }
});

test("assistant action suggestions cannot create arbitrary routes or carry clinical parameters", () => {
  assert.equal(validateAssistantAppAction({ kind: "deleteMember", memberId: "some-id" }), null);
  assert.equal(validateAssistantAppAction({ kind: "https://example.invalid" }), null);
  assert.deepEqual(validateAssistantAppAction({ kind: "addTrackerItem",
    itemName: "Serum", dose: "Unknown", at: "09:30", profileId: "wrong-family" }),
    {kind: "addTrackerItem", itemName: "Serum"});
  assert.deepEqual(validateAssistantAppAction({ kind: "reports", itemName: "other" }), {kind: "reports"});
});
