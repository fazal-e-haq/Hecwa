import 'package:flutter/foundation.dart';

/// Four nutritional categories shown in Hecwa's Recommended Food section.
enum FoodCategory {
  cooked('cookedFood'),
  fruits('fruits'),
  vegetables('vegetables'),
  limit('limitAvoid');

  const FoodCategory(this.mapKey);
  final String mapKey;

  bool get isLimitAvoid => this == FoodCategory.limit;
}

/// Structured, actionable daily food/fruit recommendation with portion size,
/// preparation/serving instructions, timing, clinical rationale, and drug-food notes.
@immutable
class FoodRecommendationItem {
  const FoodRecommendationItem({
    required this.id,
    required this.category,
    required this.name,
    required this.tagline,
    required this.portion,
    required this.howToServe,
    required this.bestTime,
    required this.whyRecommended,
    required this.medicineNote,
    this.cautions = const [],
    this.imageUrl,
    this.imageQuery,
    this.cardColorHex,
  });

  final String id;
  final FoodCategory category;
  final String name;
  final String tagline;
  final String portion;
  final String howToServe;
  final String bestTime;
  final String whyRecommended;
  final String medicineNote;
  final List<String> cautions;
  final String? imageUrl;
  final String? imageQuery;
  final String? cardColorHex;

  bool get isLimitAvoid => category.isLimitAvoid;

  /// First crisp sentence from [text], capped cleanly for quick scanning.
  static String _firstSentence(String text, {int maxChars = 115}) {
    final cleaned = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return '';
    final sentenceEnd = RegExp(r'^.+?[.!?](?:\s|$)').firstMatch(cleaned);
    var result = sentenceEnd?.group(0)?.trim() ?? cleaned;
    if (result.length > maxChars) {
      final cut = result.lastIndexOf(' ', maxChars - 1);
      result = '${result.substring(0, cut > 40 ? cut : maxChars - 1).trim()}…';
    }
    return result;
  }

  /// Short, scannable 1-line AI takeaway shown directly on the food card.
  String get shortAiSummary {
    if (tagline.trim().isNotEmpty) {
      return _firstSentence(tagline, maxChars: 90);
    }
    return _firstSentence(whyRecommended, maxChars: 90);
  }

  /// Concise portion badge label (e.g. "1 medium fresh guava" or "Avoid daily").
  String get shortPortion {
    final raw = portion.trim();
    if (raw.isEmpty) return '';
    final primary = raw
        .split(RegExp(r'[;,]'))
        .first
        .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
        .trim();
    return primary.isNotEmpty ? primary : raw;
  }

  /// Concise timing label for compact visual cards.
  String get shortBestTime {
    final raw = bestTime.trim();
    if (raw.isEmpty) return '';
    return _firstSentence(raw, maxChars: 56);
  }

  /// Short (~10-second) high-signal spoken AI summary for busy users.
  /// Speaks only the essentials: name, why it matters, and exact portion/limit.
  String toShortSpokenSummary() {
    final reason = _firstSentence(
      whyRecommended.isNotEmpty ? whyRecommended : tagline,
      maxChars: 110,
    );
    final keyPortion = shortPortion;
    final parts = <String>[
      isLimitAvoid ? 'Limit $name.' : '$name.',
      if (reason.isNotEmpty)
        reason.endsWith('.') ? reason : '$reason.',
      if (isLimitAvoid && keyPortion.isNotEmpty)
        'Safe limit: $keyPortion.'
      else if (keyPortion.isNotEmpty)
        'Portion: $keyPortion.',
      if (isLimitAvoid && medicineNote.isNotEmpty)
        _firstSentence(medicineNote, maxChars: 95),
    ];
    return parts.join(' ').trim();
  }

  /// Concise voice TTS summary (keeps listening under ~12 seconds for busy users).
  String toSpokenGuide() => toShortSpokenSummary();

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'tagline': tagline,
    'portion': portion,
    'howToServe': howToServe,
    'bestTime': bestTime,
    'whyRecommended': whyRecommended,
    'medicineNote': medicineNote,
    'cautions': cautions,
    if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
    if (imageQuery != null && imageQuery!.isNotEmpty) 'imageQuery': imageQuery,
    if (cardColorHex != null && cardColorHex!.isNotEmpty)
      'cardColor': cardColorHex,
  };

  /// Backward-compatible parser supporting both rich v2 Maps and legacy v1 Strings.
  factory FoodRecommendationItem.fromDynamic(
    dynamic raw, {
    required FoodCategory category,
    required int index,
  }) {
    if (raw is Map) {
      final map = raw.map((k, v) => MapEntry(k.toString(), v));
      final name = (map['name'] ?? map['title'] ?? '').toString().trim();
      final tagline = (map['tagline'] ?? map['summary'] ?? '').toString().trim();
      final portion = (map['portion'] ?? map['howMuch'] ?? '').toString().trim();
      final howToServe =
          (map['howToServe'] ?? map['preparation'] ?? map['swap'] ?? '')
              .toString()
              .trim();
      final bestTime = (map['bestTime'] ?? map['timing'] ?? '').toString().trim();
      final why = (map['whyRecommended'] ?? map['reason'] ?? '').toString().trim();
      final medNote = (map['medicineNote'] ?? '').toString().trim();
      final imageUrl = (map['imageUrl'] ?? '').toString().trim();
      final imageQuery = (map['imageQuery'] ?? map['photoQuery'] ?? '')
          .toString()
          .trim();
      final cardColorHex = (map['cardColor'] ?? map['cardColorHex'] ?? '')
          .toString()
          .trim();
      final rawCautions = map['cautions'];
      final cautions = rawCautions is List
          ? rawCautions
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList()
          : const <String>[];

      if (name.isNotEmpty) {
        return FoodRecommendationItem(
          id: (map['id'] ?? '${category.mapKey}_$index').toString(),
          category: category,
          name: name,
          tagline: tagline.isNotEmpty ? tagline : _defaultTagline(category),
          portion: portion.isNotEmpty ? portion : _defaultPortion(category),
          howToServe:
              howToServe.isNotEmpty ? howToServe : _defaultHowToServe(category),
          bestTime: bestTime.isNotEmpty ? bestTime : _defaultBestTime(category),
          whyRecommended: why.isNotEmpty ? why : _defaultWhy(category),
          medicineNote: medNote.isNotEmpty
              ? medNote
              : 'Supportive nutrition alongside prescribed medicines — follow your doctor\'s timing.',
          cautions: cautions,
          imageUrl: imageUrl.isNotEmpty ? imageUrl : null,
          imageQuery: imageQuery.isNotEmpty ? imageQuery : null,
          cardColorHex: cardColorHex.isNotEmpty ? cardColorHex : null,
        );
      }
    }

    // Legacy v1 string fallback (e.g. "Guava (Amrood) — low glycemic & high fiber")
    final text = raw.toString().trim();
    final split = text.split(RegExp(r'\s+[—–-]\s+'));
    final name = split.first.trim();
    final extractedNote = split.length > 1 ? split.sublist(1).join(' — ').trim() : '';

    return FoodRecommendationItem(
      id: '${category.mapKey}_$index',
      category: category,
      name: name,
      tagline: extractedNote.isNotEmpty ? extractedNote : _defaultTagline(category),
      portion: _defaultPortion(category),
      howToServe: _defaultHowToServe(category),
      bestTime: _defaultBestTime(category),
      whyRecommended:
          extractedNote.isNotEmpty ? extractedNote : _defaultWhy(category),
      medicineNote:
          'Take alongside your regular prescribed medicines — confirm major diet changes with your doctor.',
      cautions: _defaultCautions(category),
    );
  }

  static String _defaultTagline(FoodCategory category) => switch (category) {
    FoodCategory.cooked => 'Light, home-cooked Pakistani meal option',
    FoodCategory.fruits => 'Fresh whole fruit rich in natural fiber',
    FoodCategory.vegetables => 'Nutrient-dense everyday sabzi or salad',
    FoodCategory.limit => 'Keep portions rare to protect daily health goals',
  };

  static String _defaultPortion(FoodCategory category) => switch (category) {
    FoodCategory.cooked => '1 medium bowl (150–200g) with 1 small whole-wheat roti',
    FoodCategory.fruits => '1 small to medium whole fruit (100–120g) per serving',
    FoodCategory.vegetables => '1 cup cooked sabzi or 1 bowl fresh kachumber salad',
    FoodCategory.limit => 'Avoid daily intake; keep occasional portions minimal',
  };

  static String _defaultHowToServe(FoodCategory category) => switch (category) {
    FoodCategory.cooked =>
      'Cook fresh at home using 1 tsp heart-friendly oil, light spices, and minimal salt. Serve warm.',
    FoodCategory.fruits =>
      'Wash thoroughly under clean water, eat whole with edible peel instead of juicing, and avoid extra salt or sugar.',
    FoodCategory.vegetables =>
      'Lightly sauté, steam, or serve fresh with lemon juice rather than deep frying or heavy ghee.',
    FoodCategory.limit =>
      'Swap with roasted chana, unsweetened green tea, fresh cucumber salad, or low-salt home-cooked meals.',
  };

  static String _defaultBestTime(FoodCategory category) => switch (category) {
    FoodCategory.cooked => 'Lunch (Dopahar) or light Dinner (Raat) at least 2 hours before sleep',
    FoodCategory.fruits => 'Mid-morning (11:00 AM) or afternoon snack between meals',
    FoodCategory.vegetables => 'With Lunch (Dopahar) and Dinner (Raat) before the main meal',
    FoodCategory.limit => 'Best avoided, especially late at night or on an empty stomach',
  };

  static String _defaultWhy(FoodCategory category) => switch (category) {
    FoodCategory.cooked => 'Provides balanced energy and protein without heavy oil or sodium spikes.',
    FoodCategory.fruits => 'Delivers vitamins, hydration, and natural fiber to support steady energy.',
    FoodCategory.vegetables => 'Supports digestion, blood pressure balance, and glycemic control.',
    FoodCategory.limit => 'Excess salt, refined sugar, or saturated oil can worsen blood pressure, sugar, or cholesterol.',
  };

  static List<String> _defaultCautions(FoodCategory category) => switch (category) {
    FoodCategory.cooked => const ['Keep oil to 1–2 teaspoons per dish', 'Avoid heavy ghee or extra table salt'],
    FoodCategory.fruits => const ['Eat whole fruit rather than fruit juice', 'Skip chaat masala if watching BP'],
    FoodCategory.vegetables => const ['Avoid over-frying or creamy gravies', 'Wash raw salad vegetables thoroughly'],
    FoodCategory.limit => const ['Check nutrition labels for hidden sodium & sugar', 'Ask your doctor if unsure about specific foods'],
  };
}

/// Complete personalized diet guide stored on `FamilyProfile.dietGuide` (SQLite + Firestore).
/// Uses <= 10 top-level keys to stay well within Firestore security rules (`maxKeys: 30`).
@immutable
class DietGuide {
  const DietGuide({
    this.version = 2,
    required this.language,
    required this.updatedAt,
    this.sourceScanId,
    this.basedOnSummary = '',
    required this.cookedFood,
    required this.fruits,
    required this.vegetables,
    required this.limitAvoid,
    required this.disclaimer,
  });

  final int version;
  final String language;
  final int updatedAt;
  final String? sourceScanId;
  final String basedOnSummary;
  final List<FoodRecommendationItem> cookedFood;
  final List<FoodRecommendationItem> fruits;
  final List<FoodRecommendationItem> vegetables;
  final List<FoodRecommendationItem> limitAvoid;
  final String disclaimer;

  bool get isEmpty =>
      cookedFood.isEmpty &&
      fruits.isEmpty &&
      vegetables.isEmpty &&
      limitAvoid.isEmpty;

  List<FoodRecommendationItem> get allItems => [
    ...cookedFood,
    ...fruits,
    ...vegetables,
    ...limitAvoid,
  ];

  List<FoodRecommendationItem> itemsFor(FoodCategory category) =>
      switch (category) {
        FoodCategory.cooked => cookedFood,
        FoodCategory.fruits => fruits,
        FoodCategory.vegetables => vegetables,
        FoodCategory.limit => limitAvoid,
      };

  Map<String, dynamic> toMap() => {
    'version': version,
    'language': language,
    'updatedAt': updatedAt,
    if (sourceScanId != null && sourceScanId!.isNotEmpty)
      'sourceScanId': sourceScanId,
    if (basedOnSummary.isNotEmpty) 'basedOnSummary': basedOnSummary,
    'cookedFood': cookedFood.map((e) => e.toMap()).toList(),
    'fruits': fruits.map((e) => e.toMap()).toList(),
    'vegetables': vegetables.map((e) => e.toMap()).toList(),
    'limitAvoid': limitAvoid.map((e) => e.toMap()).toList(),
    'disclaimer': disclaimer,
  };

  factory DietGuide.fromMap(Map<String, dynamic>? raw) {
    if (raw == null || raw.isEmpty) {
      return const DietGuide(
        version: 2,
        language: 'en',
        updatedAt: 0,
        cookedFood: [],
        fruits: [],
        vegetables: [],
        limitAvoid: [],
        disclaimer:
            'Daily nutritional support alongside doctor-prescribed treatment — never a replacement for medicine.',
      );
    }

    List<FoodRecommendationItem> parseCategory(FoodCategory category) {
      final list = raw[category.mapKey];
      if (list is! List) return const [];
      final out = <FoodRecommendationItem>[];
      for (var i = 0; i < list.length; i++) {
        final entry = list[i];
        if (entry == null) continue;
        if (entry is String && entry.trim().isEmpty) continue;
        out.add(
          FoodRecommendationItem.fromDynamic(
            entry,
            category: category,
            index: i,
          ),
        );
      }
      return out;
    }

    return DietGuide(
      version: raw['version'] is num ? (raw['version'] as num).toInt() : 1,
      language: (raw['language'] ?? 'en').toString(),
      updatedAt: raw['updatedAt'] is num ? (raw['updatedAt'] as num).toInt() : 0,
      sourceScanId: raw['sourceScanId']?.toString(),
      basedOnSummary: (raw['basedOnSummary'] ?? '').toString(),
      cookedFood: parseCategory(FoodCategory.cooked),
      fruits: parseCategory(FoodCategory.fruits),
      vegetables: parseCategory(FoodCategory.vegetables),
      limitAvoid: parseCategory(FoodCategory.limit),
      disclaimer: (raw['disclaimer'] ??
              'Daily nutritional support alongside doctor-prescribed treatment — never a replacement for medicine.')
          .toString(),
    );
  }
}
