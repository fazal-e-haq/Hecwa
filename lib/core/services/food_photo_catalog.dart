import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/diet_guide_models.dart';

/// Rich food-matched visual palette for full-card previews and expanding full-screen detail views.
@immutable
class FoodCardVisualTheme {
  const FoodCardVisualTheme({
    required this.baseColor,
    required this.gradientEnd,
    required this.badgeTint,
    this.onColor = Colors.white,
  });

  final Color baseColor;
  final Color gradientEnd;
  final Color badgeTint;
  final Color onColor;

  LinearGradient get gradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [baseColor, gradientEnd],
  );
}

/// Option B Photo Catalog + On-Demand Cloud Resolver + Local Cache.
///
/// 1. Uses `item.imageUrl` returned directly by `generateDietGuide` (which caches
///    Pexels / Unsplash / Wikimedia Commons URLs in Firestore `food_photo_cache`).
/// 2. Falls back immediately to curated Wikimedia Commons URLs for common Pakistani
///    & everyday fruits, vegetables, cooked dishes, and limit foods so offline-seeded
///    profiles show real photos with zero delay.
/// 3. For any unseen food name, calls Firebase `resolveFoodPhoto` once and caches
///    the resolved URL locally in memory + `SharedPreferences`.
class FoodPhotoCatalog {
  FoodPhotoCatalog._();

  static const _prefsKey = 'hecwa_food_photo_cache_v1';
  static final Map<String, String> _memoryCache = {};
  static final Map<String, Future<String?>> _inflight = {};
  static bool _prefsLoaded = false;

  /// Test override hook to avoid calling Cloud Functions during unit/widget tests.
  @visibleForTesting
  static bool disableCloudLookup = false;

  /// Rich, full-card food-matched color themes inspired by modern editorial fruit/food cards.
  /// Always ensures strong contrast for white foreground typography.
  static FoodCardVisualTheme themeFor(FoodRecommendationItem item) {
    final parsed = _parseHexColor(item.cardColorHex);
    if (parsed != null) {
      final hsl = HSLColor.fromColor(parsed);
      // Keep lightness within readable contrast band for white text.
      final safeBase = hsl
          .withLightness(hsl.lightness.clamp(0.26, 0.44))
          .withSaturation(hsl.saturation.clamp(0.38, 0.78))
          .toColor();
      final end = HSLColor.fromColor(safeBase)
          .withLightness((hsl.lightness.clamp(0.26, 0.44) + 0.09).clamp(0.32, 0.52))
          .toColor();
      return FoodCardVisualTheme(
        baseColor: safeBase,
        gradientEnd: end,
        badgeTint: Colors.white.withValues(alpha: 0.22),
      );
    }

    final n = '${item.name} ${item.imageQuery ?? ''}'.toLowerCase();

    // Limit / Avoid always gets a clear clinical burgundy-rose cue
    if (item.isLimitAvoid) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFF8E2434),
        gradientEnd: Color(0xFFB83A4B),
        badgeTint: Color(0x38FFFFFF),
      );
    }

    // Fruits
    if (_hasAny(n, ['guava', 'amrood', 'امرود', 'kiwi', 'pear', 'avocado'])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFF2B7A4B),
        gradientEnd: Color(0xFF4CA855),
        badgeTint: Color(0x33FFFFFF),
      );
    }
    if (_hasAny(n, [
      'apple',
      'saib',
      'سیب',
      'pomegranate',
      'anaar',
      'انار',
      'strawberr',
      'watermel',
      'cherry',
      'tomato',
    ])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFFB3282E),
        gradientEnd: Color(0xFFD94A4A),
        badgeTint: Color(0x33FFFFFF),
      );
    }
    if (_hasAny(n, [
      'orange',
      'kinnow',
      'citrus',
      'mango',
      'aam',
      'papaya',
      'papita',
      'peach',
      'apricot',
      'carrot',
      'gajar',
    ])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFFC26415),
        gradientEnd: Color(0xFFE08826),
        badgeTint: Color(0x33FFFFFF),
      );
    }
    if (_hasAny(n, ['banana', 'kela', 'pineapple', 'dates', 'khajoor'])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFFA87314),
        gradientEnd: Color(0xFFCE9624),
        badgeTint: Color(0x33FFFFFF),
      );
    }
    if (_hasAny(n, ['berr', 'jamun', 'falsa', 'plum', 'grape', 'fig'])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFF5B357A),
        gradientEnd: Color(0xFF7D4EA1),
        badgeTint: Color(0x33FFFFFF),
      );
    }

    // Cooked meals
    if (_hasAny(n, ['daal', 'dal', 'lentil', 'khichdi', 'oats', 'daliya', 'barley', 'roti', 'chana'])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFFAD7116),
        gradientEnd: Color(0xFFD09128),
        badgeTint: Color(0x33FFFFFF),
      );
    }
    if (_hasAny(n, ['fish', 'salmon', 'chicken', 'egg', 'meat', 'yakhni'])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFF994729),
        gradientEnd: Color(0xFFC0613A),
        badgeTint: Color(0x33FFFFFF),
      );
    }
    if (_hasAny(n, ['dahi', 'yogurt', 'curd', 'milk', 'raita', 'lassi'])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFF1F6A78),
        gradientEnd: Color(0xFF2F8B9C),
        badgeTint: Color(0x33FFFFFF),
      );
    }

    // Vegetables & defaults
    if (_hasAny(n, ['palak', 'spinach', 'saag', 'salad', 'kachumber', 'cucumber', 'karela', 'bhindi', 'lauki', 'tinda', 'broccoli'])) {
      return const FoodCardVisualTheme(
        baseColor: Color(0xFF137F6E),
        gradientEnd: Color(0xFF1FA692),
        badgeTint: Color(0x33FFFFFF),
      );
    }

    return switch (item.category) {
      FoodCategory.cooked => const FoodCardVisualTheme(
        baseColor: Color(0xFFAD7116),
        gradientEnd: Color(0xFFD09128),
        badgeTint: Color(0x33FFFFFF),
      ),
      FoodCategory.fruits => const FoodCardVisualTheme(
        baseColor: Color(0xFF2B7A4B),
        gradientEnd: Color(0xFF4CA855),
        badgeTint: Color(0x33FFFFFF),
      ),
      FoodCategory.vegetables => const FoodCardVisualTheme(
        baseColor: Color(0xFF137F6E),
        gradientEnd: Color(0xFF1FA692),
        badgeTint: Color(0x33FFFFFF),
      ),
      FoodCategory.limit => const FoodCardVisualTheme(
        baseColor: Color(0xFF8E2434),
        gradientEnd: Color(0xFFB83A4B),
        badgeTint: Color(0x38FFFFFF),
      ),
    };
  }

  /// Synchronously resolves the best known photo URL for [item] from:
  /// 1. `item.imageUrl` (from Cloud `generateDietGuide` / Firestore)
  /// 2. In-memory cache from previous `resolveFoodPhoto` calls
  /// 3. Built-in curated Wikimedia Commons real food photo index
  static String? instantUrlFor(FoodRecommendationItem item) {
    final direct = item.imageUrl?.trim();
    if (direct != null && direct.startsWith('https://')) {
      return direct;
    }

    final cacheKey = _cacheKey(item);
    final cached = _memoryCache[cacheKey];
    if (cached != null && cached.startsWith('https://')) {
      return cached;
    }

    final haystack = '${item.imageQuery ?? ''} ${item.name}'.toLowerCase();
    for (final entry in _curatedPhotos) {
      if (_hasAny(haystack, entry.keywords)) {
        return entry.url;
      }
    }
    return null;
  }

  /// Resolves a photo URL asynchronously if [instantUrlFor] returned null:
  /// checks SharedPreferences cache, then calls Firebase `resolveFoodPhoto`
  /// (which caches in Firestore `food_photo_cache` for all users).
  static Future<String?> resolvePhotoUrl(FoodRecommendationItem item) async {
    final instant = instantUrlFor(item);
    if (instant != null) return instant;

    await _ensurePrefsLoaded();
    final key = _cacheKey(item);
    if (_memoryCache.containsKey(key)) return _memoryCache[key];
    if (disableCloudLookup) return null;

    return _inflight.putIfAbsent(key, () async {
      try {
        final query = (item.imageQuery?.trim().isNotEmpty == true)
            ? item.imageQuery!.trim()
            : item.name.trim();
        if (query.isEmpty) return null;
        final callable = FirebaseFunctions.instanceFor(
          region: 'us-central1',
        ).httpsCallable('resolveFoodPhoto');
        final res = await callable
            .call<Map<String, dynamic>>({'query': query})
            .timeout(const Duration(seconds: 6));
        final url = (res.data['imageUrl'] ?? '').toString().trim();
        if (url.startsWith('https://')) {
          _memoryCache[key] = url;
          unawaited(_savePrefsCache());
          return url;
        }
      } catch (_) {
        // Offline or unauthenticated — fall back quietly to clean food emblem.
      } finally {
        _inflight.remove(key);
      }
      return null;
    });
  }

  static Future<void> _ensurePrefsLoaded() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final k = entry.key.toString();
            final v = entry.value.toString();
            if (v.startsWith('https://')) _memoryCache[k] = v;
          }
        }
      }
    } catch (_) {}
  }

  static Future<void> _savePrefsCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final entries = _memoryCache.entries.take(160);
      await prefs.setString(
        _prefsKey,
        jsonEncode({for (final e in entries) e.key: e.value}),
      );
    } catch (_) {}
  }

  static String _cacheKey(FoodRecommendationItem item) {
    final raw = (item.imageQuery?.trim().isNotEmpty == true)
        ? item.imageQuery!
        : item.name;
    return raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  }

  static bool _hasAny(String text, List<String> keywords) =>
      keywords.any((k) => text.contains(k));

  static Color? _parseHexColor(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(clean)) return null;
    final value = int.tryParse('FF$clean', radix: 16);
    return value != null ? Color(value) : null;
  }

  /// Curated real Wikimedia Commons photography for common Pakistani & everyday
  /// fruits, vegetables, cooked dishes, and limit items (instant preview on first load).
  static const List<_CuratedFoodPhoto> _curatedPhotos = [
    // Fruits
    _CuratedFoodPhoto(
      ['guava', 'amrood', 'امرود'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/0/02/Guava_ID.jpg/640px-Guava_ID.jpg',
    ),
    _CuratedFoodPhoto(
      ['apple', 'saib', 'سیب'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/1/15/Red_Apple.jpg/640px-Red_Apple.jpg',
    ),
    _CuratedFoodPhoto(
      ['pomegranate', 'anaar', 'انار'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/6/6a/Pomegranate_Juice_%282019%29.jpg/640px-Pomegranate_Juice_%282019%29.jpg',
    ),
    _CuratedFoodPhoto(
      ['grapefruit', 'chakotra'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/d/d0/Citrus_paradisi_%28Grapefruit%2C_pink%29_white_bg.jpg/640px-Citrus_paradisi_%28Grapefruit%2C_pink%29_white_bg.jpg',
    ),
    _CuratedFoodPhoto(
      ['banana', 'kela', 'کیلا'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/8/8a/Banana-Single.jpg/640px-Banana-Single.jpg',
    ),
    _CuratedFoodPhoto(
      ['orange', 'kinnow', 'citrus', 'مالٹا'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/c/c4/Orange-Fruit-Pieces.jpg/640px-Orange-Fruit-Pieces.jpg',
    ),
    _CuratedFoodPhoto(
      ['papaya', 'papita'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/6/6b/Papaya_cross_section_BNC.jpg/640px-Papaya_cross_section_BNC.jpg',
    ),
    _CuratedFoodPhoto(
      ['berr', 'strawberr', 'blueberr'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/2/29/PerfectStrawberry.jpg/640px-PerfectStrawberry.jpg',
    ),
    _CuratedFoodPhoto(
      ['mango', 'aam', 'آم'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/9/90/Hapus_Mango.jpg/640px-Hapus_Mango.jpg',
    ),
    _CuratedFoodPhoto(
      ['pear', 'nashpati'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/c/cf/Pears.jpg/640px-Pears.jpg',
    ),
    _CuratedFoodPhoto(
      ['kiwi'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/d/d3/Kiwi_aka.jpg/640px-Kiwi_aka.jpg',
    ),
    _CuratedFoodPhoto(
      ['pineapple', 'ananas'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/c/cb/Pineapple_and_cross_section.jpg/640px-Pineapple_and_cross_section.jpg',
    ),
    _CuratedFoodPhoto(
      ['avocado'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/c/c9/Avocado_Hass_-_single_and_halved.jpg/640px-Avocado_Hass_-_single_and_halved.jpg',
    ),
    _CuratedFoodPhoto(
      ['peach', 'aaru'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/9/9e/Autumn_Red_peaches.jpg/640px-Autumn_Red_peaches.jpg',
    ),
    _CuratedFoodPhoto(
      ['watermelon', 'tarbooz'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/4/47/Taiwan_2009_Tainan_City_Organic_Farm_Watermelon_FRD_7962.jpg/640px-Taiwan_2009_Tainan_City_Organic_Farm_Watermelon_FRD_7962.jpg',
    ),
    _CuratedFoodPhoto(
      ['date', 'khajoor'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/4/4c/Dates005.jpg/640px-Dates005.jpg',
    ),
    // Cooked dishes
    _CuratedFoodPhoto(
      ['moong', 'daal', 'dal', 'lentil', 'دال'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/8/88/Dal_tadka.jpg/640px-Dal_tadka.jpg',
    ),
    _CuratedFoodPhoto(
      ['oats', 'daliya', 'barley', 'porridge', 'دلیہ'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/b/be/Oatmeal_with_blueberries.jpg/640px-Oatmeal_with_blueberries.jpg',
    ),
    _CuratedFoodPhoto(
      ['khichdi'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/5/59/Khichdi_served.jpg/640px-Khichdi_served.jpg',
    ),
    _CuratedFoodPhoto(
      ['dahi', 'yogurt', 'curd', 'دہی'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/e/ea/Turkish_strained_yogurt.jpg/640px-Turkish_strained_yogurt.jpg',
    ),
    _CuratedFoodPhoto(
      ['fish', 'salmon', 'مچھلی'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/4/49/Grilled_salmon.jpg/640px-Grilled_salmon.jpg',
    ),
    _CuratedFoodPhoto(
      ['chicken', 'yakhni', 'salan', 'مرغی'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/3/3c/Chicken_makhani.jpg/640px-Chicken_makhani.jpg',
    ),
    _CuratedFoodPhoto(
      ['roti', 'chapati'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/f/fe/Chapati_roll.jpg/640px-Chapati_roll.jpg',
    ),
    // Vegetables
    _CuratedFoodPhoto(
      ['palak', 'spinach', 'saag', 'پالک'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/f/fe/Spinach_leaves.jpg/640px-Spinach_leaves.jpg',
    ),
    _CuratedFoodPhoto(
      ['salad', 'kachumber', 'cucumber', 'سلاد'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/9/94/Salad_platter.jpg/640px-Salad_platter.jpg',
    ),
    _CuratedFoodPhoto(
      ['karela', 'bitter'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/5/58/Bitter_melon.jpg/640px-Bitter_melon.jpg',
    ),
    _CuratedFoodPhoto(
      ['bhindi', 'okra'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/9/95/Hong_Kong_Okra_Aug_25_2012.JPG/640px-Hong_Kong_Okra_Aug_25_2012.JPG',
    ),
    _CuratedFoodPhoto(
      ['lauki', 'gourd', 'tinda'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/e/e7/Lagenaria_siceraria_fruits.jpg/640px-Lagenaria_siceraria_fruits.jpg',
    ),
    _CuratedFoodPhoto(
      ['carrot', 'gajar'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/a/a2/Vegetable-Carrot-Bundle-wStalks.jpg/640px-Vegetable-Carrot-Bundle-wStalks.jpg',
    ),
    _CuratedFoodPhoto(
      ['broccoli'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/0/03/Broccoli_and_cross_section_edit.jpg/640px-Broccoli_and_cross_section_edit.jpg',
    ),
    // Limit / Avoid items
    _CuratedFoodPhoto(
      ['chai', 'tea', 'چائے'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/0/04/Masala_Chai.JPG/640px-Masala_Chai.JPG',
    ),
    _CuratedFoodPhoto(
      ['mithai', 'sweet', 'sugar', 'bakery', 'مٹھائی'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/8/88/Gulab_jamun_%28Gibraltar%2C_November_2020%29.jpg/640px-Gulab_jamun_%28Gibraltar%2C_November_2020%29.jpg',
    ),
    _CuratedFoodPhoto(
      ['paratha', 'puri', 'پراٹھا'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/5/54/Aloo_Paratha_also_known_as_Batatay_Jo_Phulko.jpg/640px-Aloo_Paratha_also_known_as_Batatay_Jo_Phulko.jpg',
    ),
    _CuratedFoodPhoto(
      ['samosa', 'pakora', 'fried'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/c/cb/Samosachutney.jpg/640px-Samosachutney.jpg',
    ),
    _CuratedFoodPhoto(
      ['achaar', 'pickle', 'salt', 'sodium', 'اچار'],
      'https://upload.wikimedia.org/wikipedia/commons/thumb/3/3c/Mango_pickle.jpg/640px-Mango_pickle.jpg',
    ),
  ];
}

class _CuratedFoodPhoto {
  const _CuratedFoodPhoto(this.keywords, this.url);

  final List<String> keywords;
  final String url;
}
