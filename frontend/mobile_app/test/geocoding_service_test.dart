import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:safecircle/services/geocoding_service.dart';

void main() {
  group('NominatimGeocodingService', () {
    test('searchPlaces parses places, sends User-Agent, and caches results',
        () async {
      int callCount = 0;
      final client = MockClient((request) async {
        callCount++;
        expect(
          request.headers['User-Agent'],
          NominatimGeocodingService.userAgent,
        );
        expect(request.url.path, '/search');
        expect(request.url.queryParameters['q'], 'Central Station');
        return http.Response(
          jsonEncode([
            {
              'name': 'Central Station',
              'display_name': 'Central Station, Market St, San Francisco, CA',
              'lat': '37.7897',
              'lon': '-122.4014',
            },
            {
              'name': '',
              'display_name': 'Market Square, Downtown, Seattle',
              'lat': '47.6062',
              'lon': '-122.3321',
            },
          ]),
          200,
        );
      });

      final service = NominatimGeocodingService(client: client);
      final first = await service.searchPlaces('Central Station');
      final second = await service.searchPlaces('central station');

      expect(callCount, 1);
      expect(first.length, 2);
      expect(first[0].shortName, 'Central Station');
      expect(first[0].latitude, closeTo(37.7897, 0.0001));
      expect(first[1].shortName, 'Market Square, Downtown');
      expect(second.length, 2);
    });

    test('searchPlaces ignores single-character queries and surfaces HTTP 429',
        () async {
      final client = MockClient((_) async => http.Response('rate limited', 429));
      final service = NominatimGeocodingService(client: client);

      final tooShort = await service.searchPlaces('a');
      expect(tooShort, isEmpty);

      await expectLater(
        () => service.searchPlaces('City Hall'),
        throwsA(isA<GeocodingException>()),
      );
    });

    test(
        'reverseGeocode skips empty name, builds concise address, and caches',
        () async {
      int callCount = 0;
      final client = MockClient((request) async {
        callCount++;
        expect(request.url.path, '/reverse');
        return http.Response(
          jsonEncode({
            'name': '',
            'display_name': '742 Evergreen Terrace, Springfield, OR, USA',
            'address': {
              'road': 'Evergreen Terrace',
              'suburb': 'Downtown',
              'city': 'Springfield',
            },
          }),
          200,
        );
      });

      final service = NominatimGeocodingService(client: client);
      final invalid = await service.reverseGeocode(200.0, 10.0);
      expect(invalid, isNull);
      expect(callCount, 0);

      final address1 = await service.reverseGeocode(44.0462, -123.0220);
      final address2 = await service.reverseGeocode(44.046201, -123.022001);

      expect(address1, 'Evergreen Terrace, Downtown, Springfield');
      expect(address2, address1);
      expect(callCount, 1);
    });
  });
}
