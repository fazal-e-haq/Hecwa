import '../models/diet_guide_models.dart';
import '../models/hecwa_models.dart';
import 'scan_analysis_models.dart';

/// Deterministic, offline-ready Pakistani household nutrition engine.
/// Produces a rich, tailored [DietGuide] (with exact portion sizes, serving
/// steps, timing, clinical rationale, and medicine-food notes) whenever the
/// device is offline or Cloud Vertex AI is temporarily unreachable after a scan.
class OfflineDietEngine {
  OfflineDietEngine._();

  static DietGuide buildPersonalizedGuide({
    required FamilyProfile profile,
    required List<MedicationRecord> activeMedications,
    required List<VitalRecord> recentVitals,
    DocumentAnalysisResult? latestScan,
    String? languageCode,
  }) {
    final lang = languageCode ?? profile.preferredLanguage;
    final now = DateTime.now().millisecondsSinceEpoch;

    // Collect normalized health signals across profile, meds, vitals, and latest scan.
    final signalParts = <String>[
      ...profile.conditions,
      ...activeMedications.map((m) => '${m.brand} ${m.salt}'),
      if (latestScan != null) ...[
        latestScan.summaryEn,
        ...latestScan.medicines.map((m) => '${m.brand} ${m.salt}'),
        ...latestScan.labTests.map((t) => '${t.testName} ${t.patientValue} ${t.status}'),
      ],
    ];
    final haystack = signalParts.join(' ').toLowerCase();

    final latestSugar = _latestVital(recentVitals, 'sugar');
    final latestHba1c = _latestVital(recentVitals, 'hba1c');
    final latestBp = _latestVital(recentVitals, 'bp');
    final latestChol = _latestVital(recentVitals, 'cholesterol');

    final scanSugar = _findLabNumeric(latestScan, ['sugar', 'glucose']);
    final scanHba1c = _findLabNumeric(latestScan, ['hba1c', 'a1c']);
    final scanChol = _findLabNumeric(latestScan, ['cholesterol', 'ldl']);
    final scanHb = _findLabNumeric(latestScan, ['hemoglobin', 'hb']);

    final hasDiabetes =
        haystack.contains('diabet') ||
        haystack.contains('metformin') ||
        haystack.contains('glucophage') ||
        haystack.contains('neodipar') ||
        haystack.contains('insulin') ||
        haystack.contains('glimepiride') ||
        (scanSugar != null && scanSugar >= 126) ||
        (scanHba1c != null && scanHba1c >= 6.5) ||
        (latestSugar != null && latestSugar.value >= 126) ||
        (latestHba1c != null && latestHba1c.value >= 6.5);

    final hasHypertension =
        haystack.contains('hypertension') ||
        haystack.contains('blood pressure') ||
        haystack.contains('amlodipine') ||
        haystack.contains('norvasc') ||
        haystack.contains('losartan') ||
        haystack.contains('valsartan') ||
        haystack.contains('lisinopril') ||
        (latestBp != null &&
            (latestBp.value >= 135 || (latestBp.secondaryValue ?? 0) >= 85));

    final hasHighCholesterol =
        haystack.contains('cholesterol') ||
        haystack.contains('atorvastatin') ||
        haystack.contains('lipitor') ||
        haystack.contains('rosuvastatin') ||
        haystack.contains('statin') ||
        (scanChol != null && scanChol >= 200) ||
        (latestChol != null && latestChol.value >= 200);

    final hasStatinOrAmlodipine =
        haystack.contains('atorvastatin') ||
        haystack.contains('lipitor') ||
        haystack.contains('rosuvastatin') ||
        haystack.contains('amlodipine') ||
        haystack.contains('norvasc');

    final hasGastricOrAntibiotic =
        haystack.contains('omeprazole') ||
        haystack.contains('risek') ||
        haystack.contains('gastric') ||
        haystack.contains('acid') ||
        haystack.contains('amoxicillin') ||
        haystack.contains('augmentin') ||
        haystack.contains('antibiotic');

    final hasLowHb =
        haystack.contains('anemia') || (scanHb != null && scanHb < 12.0);

    final effectiveSugar = scanSugar ?? latestSugar?.value;
    final effectiveHba1c = scanHba1c ?? latestHba1c?.value;
    final effectiveChol = scanChol ?? latestChol?.value;

    final basisTags = <String>[];
    if (latestScan != null) {
      basisTags.add(
        latestScan.clinicOrLabName.isNotEmpty
            ? latestScan.clinicOrLabName
            : 'Latest ${latestScan.documentType} scan',
      );
    }
    if (hasDiabetes) {
      basisTags.add(
        effectiveSugar != null
            ? 'Blood Sugar (${effectiveSugar.round()} mg/dL)'
            : 'Blood Sugar Control',
      );
    }
    if (hasHypertension) {
      basisTags.add(
        latestBp != null && latestBp.secondaryValue != null
            ? 'BP (${latestBp.value.toInt()}/${latestBp.secondaryValue!.toInt()})'
            : 'Blood Pressure',
      );
    }
    if (hasHighCholesterol) {
      basisTags.add(
        effectiveChol != null
            ? 'Cholesterol (${effectiveChol.round()} mg/dL)'
            : 'Heart & Lipids',
      );
    }
    if (activeMedications.isNotEmpty) {
      basisTags.add('${activeMedications.length} active meds');
    }

    final basedOnSummary = basisTags.isEmpty
        ? 'Tailored daily nutrition for ${profile.name.split(' ').first}'
        : 'Tailored from ${basisTags.take(3).join(' · ')}';

    final medNames = activeMedications.isEmpty
        ? 'prescribed medicines'
        : activeMedications.take(3).map((m) => m.brand).join(', ');

    // ── 1. Cooked Food ──────────────────────────────────────────────────────
    final cooked = <FoodRecommendationItem>[
      FoodRecommendationItem(
        id: 'cooked_moong_daal',
        category: FoodCategory.cooked,
        name: 'Moong Daal & Whole-Wheat Roti',
        tagline: 'Gentle plant protein with steady energy & minimal salt',
        portion: '1 medium katori (150g) cooked daal + 1 small chakki atta roti (6-inch)',
        howToServe:
            'Soak yellow moong daal for 20 minutes, boil with turmeric and cumin, and finish with a light 1-tsp olive/canola oil tarka of garlic and ginger. Serve warm with freshly made plain chapati (no ghee on top).',
        bestTime: 'Lunch (Dopahar 1:00–2:00 PM) or early Dinner (Raat 7:30 PM)',
        whyRecommended: hasDiabetes
            ? 'Slow-release complex carbs and soluble fiber help prevent sharp post-meal sugar rises${effectiveSugar != null ? ' (recent sugar: ${effectiveSugar.round()} mg/dL)' : ''}.'
            : 'Easy to digest, low in saturated fat, and supports balanced energy throughout the day.',
        medicineNote:
            'Ideal meal base before taking after-food tablets ($medNames) to protect the stomach lining.',
        cautions: [
          if (hasHypertension) 'Keep salt under ¼ tsp per pot — flavor with lemon & zeera instead',
          'Skip butter, desi ghee, or fried onion garnish',
        ],
      ),
      FoodRecommendationItem(
        id: 'cooked_daliya_oats',
        category: FoodCategory.cooked,
        name: 'Barley / Oats Daliya (Jau ka Daliya)',
        tagline: 'High-fiber breakfast that steadies sugar & cholesterol',
        portion: '1 cooked bowl (180–200g, from 4 tbsp dry oats/barley)',
        howToServe:
            'Simmer oats or cracked barley in water or low-fat milk (1:3 ratio) with a pinch of cinnamon or cardamom. Top with 5–6 soaked, peeled almonds. Do NOT add white sugar or jaggery.',
        bestTime: 'Breakfast (Subah 7:30–8:30 AM)',
        whyRecommended: hasHighCholesterol
            ? 'Beta-glucan fiber naturally binds LDL cholesterol${effectiveChol != null ? ' (recent cholesterol: ${effectiveChol.round()} mg/dL)' : ''} while keeping you full for hours.'
            : 'Provides gentle morning fiber that supports digestion and steady blood glucose.',
        medicineNote:
            'Pairs well with morning after-food doses${hasDiabetes ? ' like Metformin to reduce stomach upset' : ''}.',
        cautions: const [
          'Avoid sweetened instant oats packets',
          'Use skim or low-fat milk rather than malai/full-cream milk',
        ],
      ),
      if (hasGastricOrAntibiotic)
        FoodRecommendationItem(
          id: 'cooked_dahi_khichdi',
          category: FoodCategory.cooked,
          name: 'Plain Homemade Dahi & Soft Khichdi',
          tagline: 'Probiotic gut-soothing meal for stomach comfort',
          portion: '½ cup plain unsweetened dahi + 1 small bowl soft moong-rice khichdi',
          howToServe:
              'Serve fresh room-temperature homemade yogurt (no sugar, no heavy chaat masala) alongside lightly spiced moong-daal khichdi cooked soft with turmeric and ginger.',
          bestTime: 'Lunch (Dopahar) — at least 2 hours apart from antibiotics if prescribed',
          whyRecommended:
              'Natural probiotics replenish healthy gut bacteria and calm acidity while recovering on stomach or antibiotic medications.',
          medicineNote:
              'If taking an antibiotic, space dairy/yogurt 2 hours from the dose; confirm with your pharmacist.',
          cautions: const [
            'Avoid sour, overnight-fermented dahi if you have reflux',
            'Keep chilies and garam masala minimal',
          ],
        )
      else
        FoodRecommendationItem(
          id: 'cooked_grilled_chicken_fish',
          category: FoodCategory.cooked,
          name: hasHighCholesterol
              ? 'Steamed or Tawa-Grilled Fish'
              : 'Low-Oil Home Chicken & Vegetable Salan',
          tagline: hasHighCholesterol
              ? 'Omega-3 rich lean protein for heart & cholesterol support'
              : 'Lean home-cooked protein for strength and muscle maintenance',
          portion: '1 palm-sized piece (90–110g cooked, boneless/skinless), 2–3x per week',
          howToServe:
              'Marinate fish or skinless chicken in lemon, garlic, turmeric, and black pepper; grill on a non-stick tawa or bake/steam with 1 tsp olive/canola oil. Serve with fresh salad.',
          bestTime: 'Lunch (Dopahar) or early Dinner (Raat)',
          whyRecommended: hasHighCholesterol
              ? 'Rich in heart-protective omega-3 fats with far less saturated fat than red meat or nihari.'
              : 'Maintains muscle strength in adults and elderly family members without spiking blood sugar.',
          medicineNote:
              'Safe alongside $medNames; keeps evening meals light before night doses.',
          cautions: [
            'Remove poultry skin before cooking',
            if (hasHypertension) 'Avoid store-bought fish masala mixes (very high sodium)',
          ],
        ),
    ];

    // ── 2. Fruits ───────────────────────────────────────────────────────────
    final fruits = <FoodRecommendationItem>[
      FoodRecommendationItem(
        id: 'fruit_guava',
        category: FoodCategory.fruits,
        name: 'Guava (Amrood)',
        tagline: 'Low-glycemic, vitamin-C & fiber powerhouse fruit',
        portion: '1 medium fresh guava (100–120g), once daily',
        howToServe:
            'Wash thoroughly under running water and slice into wedges with the peel on (skip hard seeds if digestion is sensitive). Eat plain or with a tiny pinch of black pepper — no chaat masala.',
        bestTime: 'Mid-morning (11:00 AM) or 2 hours after lunch (4:30 PM)',
        whyRecommended: hasDiabetes
            ? 'Very low glycemic index with high soluble fiber — helps keep blood sugar steady${effectiveHba1c != null ? ' (HbA1c: ${effectiveHba1c.toStringAsFixed(1)}%)' : ''}.'
            : 'Boosts immunity, aids smooth digestion, and provides potassium for healthy blood pressure.',
        medicineNote:
            'No known clash with $medNames; ideal whole-fruit snack between mealtime doses.',
        cautions: [
          if (hasHypertension) 'Do NOT sprinkle chaat masala or kala namak (hidden sodium)',
          'Choose firm-ripe guava rather than overly soft/sweet fruit',
        ],
      ),
      FoodRecommendationItem(
        id: 'fruit_apple',
        category: FoodCategory.fruits,
        name: 'Apple with Peel (Saib)',
        tagline: 'Pectin fiber supports heart, cholesterol & gut health',
        portion: '1 small apple (100–130g), 1x daily',
        howToServe:
            'Scrub and rinse the skin well, slice thin wedges, and chew slowly with the peel intact (most pectin fiber is in the peel). Pair with 4–5 unsalted almonds to slow sugar absorption.',
        bestTime: 'Mid-morning snack (10:30–11:30 AM)',
        whyRecommended:
            'Soluble pectin fiber supports healthy cholesterol levels and gentle digestion without heavy calories.',
        medicineNote:
            'Safe with $medNames; avoid bottled apple juice which strips fiber and spikes glucose.',
        cautions: const [
          'Never replace whole apple with packaged or fresh-pressed juice',
          'For elderly parents with chewing difficulty, slice paper-thin or lightly steam',
        ],
      ),
      FoodRecommendationItem(
        id: 'fruit_pomegranate_berry',
        category: FoodCategory.fruits,
        name: hasLowHb ? 'Pomegranate (Anaar) & Dates (1 max)' : 'Pomegranate (Anaar)',
        tagline: 'Antioxidant-rich ruby seeds for heart & circulation',
        portion: '½ cup fresh anaar seeds (70–80g), 3–4 times per week',
        howToServe:
            'Eat whole fresh pomegranate arils with a spoon instead of juicing them. Can also be tossed over cucumber-tomato salad for natural freshness.',
        bestTime: 'Mid-morning or afternoon snack (not right before bedtime)',
        whyRecommended: hasLowHb
            ? 'Vitamin C & natural antioxidants help improve iron absorption alongside iron-rich greens.'
            : 'Supports blood vessel flexibility and reduces inflammation alongside regular medical care.',
        medicineNote: hasStatinOrAmlodipine
            ? 'Keep to ½ cup whole seeds and avoid concentrated pomegranate/grapefruit juices with blood-pressure or cholesterol medicines.'
            : 'Safe in modest whole-seed portions with $medNames.',
        cautions: const [
          'Avoid sweetened bazaar anaar juice',
          'Keep serving to ½ cup if monitoring blood sugar',
        ],
      ),
    ];

    // ── 3. Vegetables ───────────────────────────────────────────────────────
    final vegetables = <FoodRecommendationItem>[
      FoodRecommendationItem(
        id: 'veg_karela_bhindi',
        category: FoodCategory.vegetables,
        name: hasDiabetes ? 'Karela (Bitter Gourd) & Bhindi' : 'Bhindi (Okra) & Lauki (Gourd)',
        tagline: 'Traditional Pakistani sabzi rich in soluble fiber',
        portion: '1 cooked cup (120–150g) per meal, 3–4x per week',
        howToServe:
            'Lightly stir-fry or steam bhindi/karela with onion, tomato, turmeric, and just 1 tsp canola/olive oil. Avoid deep-frying karela slices in excess oil before stuffing.',
        bestTime: 'Lunch (Dopahar) or early Dinner (Raat)',
        whyRecommended: hasDiabetes
            ? 'Rich in viscous fiber that slows carbohydrate digestion and supports post-meal glucose balance.'
            : 'Hydrating, low-calorie, and gentle on the stomach while supporting regular bowel health.',
        medicineNote: hasDiabetes
            ? 'Complements diabetes tablets as healthy food — never skip prescribed doses when eating karela.'
            : 'Safe alongside $medNames.',
        cautions: const [
          'Do not deep-fry sabzi; use a covered pan to steam-cook tender',
          'Avoid excessive salt when soaking karela — rinse well before cooking',
        ],
      ),
      FoodRecommendationItem(
        id: 'veg_palak_greens',
        category: FoodCategory.vegetables,
        name: 'Palak (Spinach) & Fresh Leafy Greens',
        tagline: 'Potassium, folate & iron support for heart and blood',
        portion: '1 cup lightly cooked palak or mixed saag (no makhan/ghee)',
        howToServe:
            'Wash leaves 3 times, blanch briefly, and simmer with garlic, ginger, and tomato. Squeeze fresh lemon juice on top before serving to boost natural iron absorption.',
        bestTime: 'Lunch (Dopahar)',
        whyRecommended: hasLowHb
            ? 'Plant iron paired with vitamin C from lemon helps support healthy hemoglobin levels.'
            : 'Natural potassium and magnesium help support healthy blood pressure balance.',
        medicineNote:
            'If taking blood-thinning medicine like Warfarin, keep leafy greens consistent and ask your doctor.',
        cautions: const [
          'Skip butter/makhan/cream tarka on saag or palak',
          'If you have kidney disease or high potassium, confirm leafy greens portion with your doctor',
        ],
      ),
      FoodRecommendationItem(
        id: 'veg_salad',
        category: FoodCategory.vegetables,
        name: 'Fresh Kachumber Salad (Cucumber, Tomato, Carrot)',
        tagline: 'Pre-meal crunch that controls appetite & sugar spikes',
        portion: '1 full bowl (150g) right before lunch and dinner',
        howToServe:
            'Dice fresh cucumber, tomato, radish/carrot, and coriander leaves. Dress only with fresh lemon juice and a pinch of roasted cumin — zero salt or mayonnaise.',
        bestTime: '5–10 minutes BEFORE eating roti or rice at Lunch & Dinner',
        whyRecommended:
            'Eating raw fiber first slows stomach emptying, reduces post-meal glucose spikes, and keeps total calorie intake balanced.',
        medicineNote: 'Completely safe with all routine medicines ($medNames).',
        cautions: const [
          'Wash all raw vegetables thoroughly in clean drinking water',
          'Avoid packaged creamy dressings or salty chaat masala',
        ],
      ),
    ];

    // ── 4. Limit / Avoid ────────────────────────────────────────────────────
    final limitAvoid = <FoodRecommendationItem>[
      if (hasHypertension)
        FoodRecommendationItem(
          id: 'limit_high_sodium',
          category: FoodCategory.limit,
          name: 'Achaar, Papad & Packaged Salty Snacks',
          tagline: 'Hidden sodium spikes blood pressure & counteracts BP pills',
          portion: 'Avoid daily; aim for < 1,500–2,000 mg total sodium per day',
          howToServe:
              'Healthier swap: Use fresh lemon juice, mint-coriander chutney (no salt), ginger, and roasted cumin to add bold Pakistani flavor without salt.',
          bestTime: 'Avoid at all meals — especially dinner when fluid retention worsens',
          whyRecommended:
              'High sodium pulls water into blood vessels, raising blood pressure${latestBp != null ? ' (recent BP: ${latestBp.value.toInt()}/${latestBp.secondaryValue?.toInt() ?? 0} mmHg)' : ''} and making BP medicines work harder.',
          medicineNote:
              'High salt can blunt the blood-pressure-lowering effect of Amlodipine and other antihypertensives.',
          cautions: const [
            'Watch out for hidden salt in bakery biscuits, instant noodles, and soy sauce',
            'Keep the salt shaker off the dining table',
          ],
        ),
      if (hasDiabetes)
        FoodRecommendationItem(
          id: 'limit_sugary_chai_mithai',
          category: FoodCategory.limit,
          name: 'Sugary Chai, Mithai & White Bakery Bread',
          tagline: 'Causes rapid blood sugar spikes within 30 minutes',
          portion: 'Avoid sugary drinks & sweets; keep chai 100% sugar-free',
          howToServe:
              'Healthier swap: Brew cardamom/cinnamon chai with low-fat milk and zero sugar, and swap rusks/bakery biscuits for a small handful of roasted chana or 5–6 almonds.',
          bestTime: 'Especially avoid on an empty stomach or late at night',
          whyRecommended:
              'Refined sugar and white flour (maida) spike glucose rapidly${effectiveSugar != null ? ' (recent sugar: ${effectiveSugar.round()} mg/dL)' : ''}, raising HbA1c over time.',
          medicineNote:
              'Large sugar surges work directly against Metformin and diabetes control plans.',
          cautions: const [
            'Avoid "sugar-free" bakery mithai loaded with ghee and white flour',
            'Honey and gur (jaggery) still raise blood sugar like white sugar',
          ],
        ),
      if (hasStatinOrAmlodipine)
        FoodRecommendationItem(
          id: 'limit_grapefruit',
          category: FoodCategory.limit,
          name: 'Grapefruit (Chakotra) & Grapefruit Juice',
          tagline: 'Direct food-drug clash with cholesterol & BP tablets',
          portion: 'Avoid completely while on current prescription',
          howToServe:
              'Healthier swap: Enjoy fresh guava (amrood), apple with peel, or seasonal berries instead.',
          bestTime: 'Avoid at all times while taking interacting medicines',
          whyRecommended:
              'Grapefruit blocks liver enzymes (CYP3A4) that break down certain statins and calcium-channel blockers, causing drug levels to build up.',
          medicineNote:
              'Important safety caution for Atorvastatin (Lipitor) and Amlodipine (Norvasc). Confirm with your doctor or pharmacist.',
          cautions: const [
            'Even 1 glass of grapefruit juice can affect medicine levels for 24+ hours',
            'Check mixed citrus juices for grapefruit ingredients',
          ],
        ),
      FoodRecommendationItem(
        id: 'limit_fried_paratha',
        category: FoodCategory.limit,
        name: 'Deep-Fried Parathas, Samosas & Heavy Ghee',
        tagline: 'Saturated & trans fats raise cholesterol and strain digestion',
        portion: 'Limit to rare occasions (at most 1–2x per month, small portion)',
        howToServe:
            'Healthier swap: Switch morning paratha to dry-roasted whole-wheat chapati (phulka) brushed with ½ tsp olive oil, or air-fried/baked vegetable cutlets.',
        bestTime: 'Avoid at breakfast and especially late at night',
        whyRecommended: hasHighCholesterol
            ? 'Reheated cooking oils and vanaspati ghee raise LDL cholesterol${effectiveChol != null ? ' (recent: ${effectiveChol.round()} mg/dL)' : ''} and arterial inflammation.'
            : 'Heavy fried meals slow digestion, trigger acidity, and add empty calories.',
        medicineNote:
            'Heavy greasy meals can worsen gastric reflux and stomach discomfort with routine medicines.',
        cautions: const [
          'Avoid vanaspati ghee and repeatedly reheated street-frying oil',
          'Drain excess oil and balance with a large fresh salad if eaten occasionally',
        ],
      ),
    ];

    return DietGuide(
      version: 2,
      language: lang,
      updatedAt: now,
      sourceScanId: latestScan?.scanId,
      basedOnSummary: basedOnSummary,
      cookedFood: cooked,
      fruits: fruits,
      vegetables: vegetables,
      limitAvoid: limitAvoid.take(4).toList(),
      disclaimer:
          'Daily nutritional support alongside doctor-prescribed treatment — never a replacement for medicine.',
    );
  }

  static VitalRecord? _latestVital(List<VitalRecord> vitals, String type) {
    final matching = vitals.where((v) => v.type == type).toList();
    if (matching.isEmpty) return null;
    matching.sort((a, b) => b.takenAt.compareTo(a.takenAt));
    return matching.first;
  }

  static double? _findLabNumeric(
    DocumentAnalysisResult? scan,
    List<String> keywords,
  ) {
    if (scan == null) return null;
    for (final test in scan.labTests) {
      final name = test.testName.toLowerCase();
      if (keywords.any(name.contains)) {
        if (test.numericValue != null && test.numericValue! > 0) {
          return test.numericValue;
        }
        final match = RegExp(r'\d+(?:\.\d+)?').firstMatch(test.patientValue);
        if (match != null) {
          return double.tryParse(match.group(0)!);
        }
      }
    }
    return null;
  }
}
