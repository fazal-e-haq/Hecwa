import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../ai/assistant_models.dart';
import 'pakistan_care_lookup.dart';

export 'pakistan_care_lookup.dart';

/// Result returned by [PlacesService.findNearbyCare].
@immutable
class NearbyCareResult {
  const NearbyCareResult({
    required this.source,
    required this.query,
    required this.places,
  });

  final String source; // 'google_places_v1' | 'maps_deep_link_fallback'
  final String query;
  final List<NearbyPlaceItem> places;
}

/// Resolves user coordinates via `geolocator` (with safe Web/denied fallback to
/// Pakistani city name) and calls our deployed `findNearbyCare` Cloud Function v2
/// proxy (Tool 9) so the Google Places API key never ships in client builds.
class PlacesService {
  PlacesService({
    FirebaseFunctions? functions,
    Future<Object?> Function(Map<String, Object?>)? directoryRequest,
  }) : this._(functions, directoryRequest);

  PlacesService._(this._functionsOverride, this._directoryRequest);

  final FirebaseFunctions? _functionsOverride;
  final Future<Object?> Function(Map<String, Object?>)? _directoryRequest;

  FirebaseFunctions get _functions =>
      _functionsOverride ??
      FirebaseFunctions.instanceFor(region: 'us-central1');

  /// Best-effort GPS lookup that NEVER throws or hangs on denied permissions or Web.
  Future<({double lat, double lng})?> tryGetCurrentCoordinates() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 6),
        ),
      );
      return (lat: pos.latitude, lng: pos.longitude);
    } catch (e) {
      debugPrint('GPS unavailable — falling back to city query: $e');
      return null;
    }
  }

  /// Builds a guaranteed Google Maps deep-link fallback usable even offline or
  /// if Google Places API key isn't configured on Cloud Functions yet.
  static NearbyCareResult buildMapsFallback({
    required String facilityType,
    String specialistKeyword = '',
    String city = 'Islamabad Pakistan',
    double? lat,
    double? lng,
  }) {
    final kw = specialistKeyword.trim();
    final query = kw.isNotEmpty
        ? '$kw $facilityType ${lat != null ? '' : 'in $city'}'.trim()
        : '$facilityType ${lat != null ? '' : 'in $city'}'.trim();
    final encoded = Uri.encodeComponent(query);
    final url = (lat != null && lng != null)
        ? 'https://www.google.com/maps/search/?api=1&query=$encoded&center=$lat,$lng'
        : 'https://www.google.com/maps/search/?api=1&query=$encoded';

    return NearbyCareResult(
      source: 'maps_deep_link_fallback',
      query: query,
      places: [
        NearbyPlaceItem(
          name: 'Open ${kw.isNotEmpty ? kw : facilityType} Near You on Maps',
          address: lat != null && lng != null
              ? 'Current GPS location (${lat.toStringAsFixed(3)}, ${lng.toStringAsFixed(3)})'
              : city,
          mapsUrl: url,
        ),
      ],
    );
  }

  /// Names and cities are isolated from chat before calling this method. GPS is
  /// requested only when the user asks for nearby results; city lookups need none.
  Future<NearbyCareResult> lookupPakistanCare(
    PakistanCareLookup request, {
    required bool isOnline,
  }) async {
    final coords = isOnline && request.nearMe
        ? await tryGetCurrentCoordinates()
        : null;
    final compactQuery = request.query.replaceAll(RegExp(r'\s+'), ' ').trim();
    final mapsQuery = request.nearMe ? '$compactQuery near me' : compactQuery;
    final url = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': mapsQuery,
    });
    final fallback = NearbyCareResult(
      source: 'maps_deep_link_fallback',
      query: mapsQuery,
      places: [
        NearbyPlaceItem(
          name: 'Search this on Google Maps',
          address: mapsQuery,
          mapsUrl: url.toString(),
        ),
      ],
    );
    if (!isOnline || (request.nearMe && coords == null)) return fallback;

    try {
      final keyword = request.publicKeyword.replaceFirst(
        RegExp(r'\s+(?:hospital|clinic)$', caseSensitive: false),
        '',
      );
      final payload = <String, Object?>{
        // Older deployed callable uses facilityType and specialistKeyword.
        'facilityType': request.facilityType,
        'specialistKeyword': keyword,
        'city': request.city.isEmpty ? 'Pakistan' : '${request.city} Pakistan',
        'openNow': false,
        // Redesigned callable reads only these bounded public lookup fields.
        'lookupMode': 'pakistan_directory',
        'publicKeyword': request.publicKeyword,
        'publicCity': request.city,
        if (coords != null) 'lat': coords.lat,
        if (coords != null) 'lng': coords.lng,
      };
      final raw = _directoryRequest != null
          ? await _directoryRequest(payload)
          : (await _functions
                    .httpsCallable(
                      'findNearbyCare',
                      options: HttpsCallableOptions(
                        timeout: const Duration(seconds: 12),
                      ),
                    )
                    .call<dynamic>(payload))
                .data;
      if (raw is! Map || raw['source'] != 'google_places_v1') return fallback;
      final browserListings = raw['places'];
      if (browserListings is! List) return fallback;

      // Older deployed versions lack country metadata. Accept their real Maps
      // listings only when the address itself verifies the country.
      final places = <NearbyPlaceItem>[];
      for (final item in browserListings.whereType<Map>().take(5)) {
        final country = item['countryCode'];
        final address = item['address'];
        if (country != 'PK' &&
            !(country == null &&
                address is String &&
                RegExp(
                  r'(^|[, ])Pakistan\s*$',
                  caseSensitive: false,
                ).hasMatch(address))) {
          continue;
        }
        final name = item['name'];
        final maps = item['mapsUrl'];
        if (name is! String ||
            name.trim().isEmpty ||
            name == 'Medical Facility' ||
            maps is! String ||
            !_isGoogleMapsLink(maps)) {
          continue;
        }
        final rating = item['rating'];
        final count = item['ratingCount'] ?? item['userRatingCount'];
        places.add(
          NearbyPlaceItem(
            name: name,
            address: address is String ? address : '',
            mapsUrl: maps,
            openNow: item['openNow'] is bool ? item['openNow'] as bool : null,
            rating: rating is num && rating >= 1 && rating <= 5
                ? rating.toDouble()
                : null,
            userRatingCount: count is num && count.isFinite && count > 0
                ? count.toInt()
                : 0,
            phone: item['phone'] is String ? item['phone'] as String : '',
          ),
        );
        if (places.length == 3) break;
      }
      if (places.isNotEmpty) {
        return NearbyCareResult(
          source: 'google_places_v1',
          query: mapsQuery,
          places: places,
        );
      }
    } catch (_) {
      debugPrint('Pakistan care listings unavailable; offering Google Maps.');
    }
    return fallback;
  }

  static bool _isGoogleMapsLink(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort) {
      return false;
    }
    if (uri.host == 'maps.google.com' || uri.host == 'maps.app.goo.gl') {
      return true;
    }
    return uri.host == 'www.google.com' &&
        (uri.path == '/maps' || uri.path.startsWith('/maps/'));
  }

  /// Tool 9: `find_nearby_care` — fetches up to 3 closest open facilities via
  /// Cloud Function v2 Google Places API (New), with automatic Maps fallback.
  Future<NearbyCareResult> findNearbyCare({
    required String facilityType,
    String specialistKeyword = '',
    String city = 'Islamabad Pakistan',
    bool openNow = true,
    bool isOnline = true,
  }) async {
    final coords = isOnline ? await tryGetCurrentCoordinates() : null;

    if (!isOnline) {
      return buildMapsFallback(
        facilityType: facilityType,
        specialistKeyword: specialistKeyword,
        city: city,
        lat: coords?.lat,
        lng: coords?.lng,
      );
    }

    try {
      final callable = _functions.httpsCallable(
        'findNearbyCare',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 25)),
      );
      final res = await callable.call<dynamic>({
        if (coords != null) 'lat': coords.lat,
        if (coords != null) 'lng': coords.lng,
        'city': city,
        'facilityType': facilityType,
        'specialistKeyword': specialistKeyword,
        'openNow': openNow,
      });

      final raw = res.data;
      if (raw is Map) {
        final rawPlaces = raw['places'];
        final places = rawPlaces is List
            ? rawPlaces
                  .whereType<Map>()
                  .map(
                    (m) => NearbyPlaceItem.fromMap(
                      m.map((k, v) => MapEntry(k.toString(), v)),
                    ),
                  )
                  .toList()
            : <NearbyPlaceItem>[];
        if (places.isNotEmpty) {
          return NearbyCareResult(
            source: (raw['source'] ?? 'google_places_v1').toString(),
            query: (raw['query'] ?? '').toString(),
            places: places,
          );
        }
      }
    } catch (e) {
      debugPrint('findNearbyCare cloud call fell back to Maps link: $e');
    }

    return buildMapsFallback(
      facilityType: facilityType,
      specialistKeyword: specialistKeyword,
      city: city,
      lat: coords?.lat,
      lng: coords?.lng,
    );
  }
}

final placesServiceProvider = Provider<PlacesService>((ref) => PlacesService());
