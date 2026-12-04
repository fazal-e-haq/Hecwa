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

/// On-demand photo resolver with a local URL cache.
///
/// 1. Uses `item.imageUrl` returned directly by `generateDietGuide` (which caches
///    Pexels / Unsplash / Wikimedia Commons URLs in Firestore `food_photo_cache`).
/// 2. For a food without a direct URL, calls Firebase `resolveFoodPhoto` and caches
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
          .withLightness(
            (hsl.lightness.clamp(0.26, 0.44) + 0.09).clamp(0.32, 0.52),
          )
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
    if (_hasAny(n, [
      'daal',
      'dal',
      'lentil',
      'khichdi',
      'oats',
      'daliya',
      'barley',
      'roti',
      'chana',
    ])) {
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
    if (_hasAny(n, [
      'palak',
      'spinach',
      'saag',
      'salad',
      'kachumber',
      'cucumber',
      'karela',
      'bhindi',
      'lauki',
      'tinda',
      'broccoli',
    ])) {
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
  /// The server returns verified image URLs; old hardcoded thumbnails can fail.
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

    return null;
  }

  /// Resolves a photo URL asynchronously if [instantUrlFor] returned null:
  /// checks SharedPreferences cache, then calls Firebase `resolveFoodPhoto`
  /// (which caches in Firestore `food_photo_cache` for all users).
  static Future<String?> resolvePhotoUrl(
    FoodRecommendationItem item, {
    bool forceLookup = false,
  }) async {
    final instant = forceLookup ? null : instantUrlFor(item);
    if (instant != null) return instant;

    await _ensurePrefsLoaded();
    final key = _cacheKey(item);
    if (!forceLookup && _memoryCache.containsKey(key)) return _memoryCache[key];
    if (disableCloudLookup) return null;

    return _inflight.putIfAbsent(key, () async {
      try {
        final query = (item.imageQuery?.trim().isNotEmpty == true)
            ? item.imageQuery!.trim()
            : item.name.trim();
        if (query.isEmpty) return null;
        final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
            .httpsCallable('resolveFoodPhoto');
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
}
