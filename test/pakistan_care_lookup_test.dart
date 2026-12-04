import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/services/places_service.dart';

void main() {
  test('extracts a public facility name and city, not the chat phrase', () {
    final lookup = PakistanCareLookup.tryParse(
      'What is the rating of Shifa International Hospital in Islamabad?',
    )!;
    expect(lookup.facilityType, 'hospital');
    expect(lookup.publicKeyword, 'Shifa International Hospital');
    expect(lookup.city, 'Islamabad');
    expect(lookup.query, 'Shifa International Hospital Islamabad Pakistan');
    expect(
      PakistanCareLookup.tryParse('Where is PIMS?')?.query,
      'PIMS Pakistan',
    );
    expect(
      PakistanCareLookup.tryParse('Best emergency hospitals in Lahore')?.query,
      'emergency hospital Lahore Pakistan',
    );
    expect(PakistanCareLookup.tryParse('کراچی میں کلینک')?.city, 'Karachi');
    final nearby = PakistanCareLookup.tryParse('Show me clinics near me')!;
    expect(nearby.nearMe, isTrue);
    expect(nearby.city, isEmpty);
    expect(
      PakistanCareLookup.tryParse('Show me any hospitals in Pakistan')?.query,
      'hospital Pakistan',
    );
    expect(
      PakistanCareLookup.tryParse('Best clinics in Rawalpindi')?.query,
      'clinic Rawalpindi Pakistan',
    );
    expect(
      PakistanCareLookup.tryParse('What are the ratings of PIMS?')?.query,
      'PIMS Pakistan',
    );
  });

  test(
    'does not route patient histories or non-directory medical questions',
    () {
      for (final text in [
        'My mother is in a hospital in Karachi',
        'Find a hospital because I have a fever',
        'Find a hospital in my home',
        'How does a hospital treat dengue?',
        'Can I take this to the hospital?',
        'I need the address in my prescription',
        'Search for 0300 1234567 clinic',
      ]) {
        expect(PakistanCareLookup.tryParse(text), isNull, reason: text);
      }
    },
  );

  test(
    'returns a real rating only for Pakistan results with a Maps link',
    () async {
      Map<String, Object?>? sent;
      final service = PlacesService(
        directoryRequest: (payload) async {
          sent = payload;
          return {
            'source': 'google_places_v1',
            'places': [
              {
                'countryCode': 'IN',
                'name': 'India result',
                'address': 'Somewhere, India',
                'mapsUrl': 'https://maps.google.com/?cid=1',
              },
              {
                'countryCode': 'PK',
                'name': 'Spoof URL',
                'address': 'Rawalpindi',
                'mapsUrl': 'https://maps.google.com.evil.test/?cid=1',
              },
              {
                'countryCode': 'PK',
                'name': 'Test Hospital',
                'address': 'Rawalpindi',
                'mapsUrl': 'https://maps.google.com/?cid=42',
                'rating': 4.6,
                'ratingCount': 90,
                'openNow': false,
              },
            ],
          };
        },
      );
      final lookup = PakistanCareLookup.tryParse(
        'Find Test Hospital in Rawalpindi',
      )!;
      final result = await service.lookupPakistanCare(lookup, isOnline: true);
      expect(result.source, 'google_places_v1');
      expect(result.places.single.name, 'Test Hospital');
      expect(result.places.single.rating, 4.6);
      expect(result.places.single.userRatingCount, 90);
      expect(result.places.single.openNow, isFalse);
      expect(sent!['publicKeyword'], 'Test Hospital');
      expect(sent!['publicCity'], 'Rawalpindi');
      expect(sent!.keys, isNot(contains('history')));
      expect(sent!.keys, isNot(contains('profileId')));
      expect(sent!.keys, isNot(contains('lat')));
    },
  );

  test('directory failures produce an honest live Maps search link', () async {
    final service = PlacesService(
      directoryRequest: (_) async => throw StateError('mock unavailable'),
    );
    final lookup = PakistanCareLookup.tryParse('Find clinics in Lahore')!;
    final result = await service.lookupPakistanCare(lookup, isOnline: true);
    expect(result.source, 'maps_deep_link_fallback');
    final item = result.places.single;
    expect(item.rating, isNull);
    expect(item.openNow, isNull);
    expect(
      Uri.parse(item.mapsUrl).queryParameters['query'],
      'clinic Lahore Pakistan',
    );
  });
}
