import test from "node:test";
import assert from "node:assert/strict";
import {
  checkPrescriptionSafety,
  draftMedicationSchedule,
  findSameSaltAlternatives,
  parseDoseCodeToTimes,
} from "./clinicalEngine";

test("findSameSaltAlternatives returns verified PK brands sorted ascending by PKR", () => {
  const res = findSameSaltAlternatives({
    salt: "Amlodipine",
    strength: "5mg",
    prescribedBrand: "Norvasc",
  });
  assert.equal(res.prescribedPricePkr, 445);
  assert.equal(res.alternatives[0].brand, "Amlod");
  assert.equal(res.alternatives[0].officialPricePkr, 145);
  assert.equal(res.maxSavingsPkr, 300);
});

test("checkPrescriptionSafety detects duplicate Metformin salt, Penicillin allergy clash, and Augmentin savings scenario for Ammi", () => {
  const audit = checkPrescriptionSafety({
    newMeds: [
      { brand: "Neodipar", salt: "Metformin", strength: "500mg" },
      { brand: "Norvasc", salt: "Amlodipine", strength: "5mg" },
      { brand: "Augmentin", salt: "Amoxicillin + Clavulanic Acid", strength: "625mg" },
    ],
    activeMeds: [
      { brand: "Glucophage", salt: "Metformin", strength: "500mg" },
    ],
    allergies: ["Penicillin"],
    age: 62,
  });

  assert.equal(audit.overallLevel, "danger");
  assert.ok(
    audit.issues.some((i) => i.category === "duplicate_salt"),
    "Must flag duplicate Metformin (Neodipar vs Glucophage)"
  );
  assert.ok(
    audit.issues.some((i) => i.category === "allergy_clash"),
    "Must flag Penicillin allergy clash for Augmentin"
  );
  for (const issue of audit.issues) {
    assert.ok(
      issue.detail.endsWith("Please confirm with your doctor or pharmacist."),
      "Every clinical warning must end with doctor/pharmacist confirmation prompt"
    );
  }
});

test("checkPrescriptionSafety flags curated high-risk interaction (Clopidogrel + Omeprazole)", () => {
  const audit = checkPrescriptionSafety({
    newMeds: [{ brand: "Risek", salt: "Omeprazole", strength: "20mg" }],
    activeMeds: [{ brand: "Plavix", salt: "Clopidogrel", strength: "75mg" }],
    allergies: [],
    age: 66,
  });

  assert.equal(audit.overallLevel, "danger");
  assert.ok(audit.issues.some((i) => i.category === "drug_interaction"));
});

test("draftMedicationSchedule decodes Pakistani shorthand codes (1+0+1, OD, TDS, HS)", () => {
  assert.deepEqual(parseDoseCodeToTimes("1+0+1").times, ["08:00", "20:00"]);
  assert.deepEqual(parseDoseCodeToTimes("TDS").times, ["08:00", "14:00", "21:00"]);
  assert.deepEqual(parseDoseCodeToTimes("0+0+1").periodLabels, ["Raat"]);

  const draft = draftMedicationSchedule([
    { brand: "Norvasc", salt: "Amlodipine", strength: "5mg", doseCode: "OD", durationDays: 30 },
  ]);
  assert.equal(draft[0].times[0], "08:00");
  assert.equal(draft[0].estimatedPkrSavings, 300);
});
