import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safecircle/screens/emergency_details_screen.dart';
import 'package:safecircle/screens/emergency_map_screen.dart';
import 'package:safecircle/services/emergency_service.dart';
import 'package:safecircle/services/geocoding_service.dart';
import 'package:safecircle/services/notification_service.dart';
import 'package:safecircle/services/token_storage.dart';

final Uint8List _kTransparentPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _MemoryTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_kTransparentPng);
  }
}

class _FakeGeocodingService implements GeocodingService {
  final String? reverseAddress;
  const _FakeGeocodingService({this.reverseAddress});

  @override
  Future<String?> reverseGeocode(double latitude, double longitude) async {
    return reverseAddress;
  }

  @override
  Future<List<GeocodedPlace>> searchPlaces(String query) async => const [];
}

String _makeTestJwt(String userId) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
  final payload = base64Url.encode(utf8.encode('{"sub":"$userId"}'));
  return '$header.$payload.test-sig';
}

class MockTokenStorage extends TokenStorage {
  final String? mockToken;
  const MockTokenStorage({this.mockToken = 'mock-jwt-token'});

  @override
  Future<String?> getToken() async => mockToken;
}

void main() {
  group('EmergencyDetailsScreen Widget Tests', () {
    testWidgets('renders full emergency alert details on successful API fetch',
        (tester) async {
      final mockEmergencyJson = {
        'id': '9408fd6e-db41-4acb-9a92-21cdab0588fe',
        'user_id': '01f89bcc-3296-4759-9b78-e19b9ebd278e',
        'latitude': 37.774929,
        'longitude': -122.419416,
        'location_accuracy': 5.2,
        'status': 'ACTIVE',
        'emergency_message': 'Need urgent assistance at my location!',
        'created_at': '2026-11-30T14:34:00.000Z',
        'updated_at': '2026-11-30T14:34:00.000Z',
        'sender_name': 'Mehak Imran',
      };

      final client = MockClient((request) async {
        if (request.url.path.contains('/emergencies/')) {
          return http.Response(jsonEncode(mockEmergencyJson), 200, headers: {
            'content-type': 'application/json',
          });
        }
        return http.Response('Not found', 404);
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: '9408fd6e-db41-4acb-9a92-21cdab0588fe',
            emergencyService: emergencyService,
            tokenStorage: const MockTokenStorage(),
            geocodingService: const _FakeGeocodingService(
              reverseAddress: 'Market St, SoMa, San Francisco',
            ),
            mapTileProvider: _MemoryTileProvider(),
          ),
        ),
      );

      // Settle async fetch and reverse geocode
      await tester.pumpAndSettle();

      // Verify header and status banner
      expect(find.text('Emergency Details'), findsNWidgets(2));
      expect(find.text('ACTIVE EMERGENCY'), findsOneWidget);

      // Verify sender name
      expect(find.text('Mehak Imran'), findsOneWidget);
      expect(find.text('Need urgent assistance at my location!'), findsOneWidget);

      // Verify emergency ID
      expect(find.text('9408fd6e-db41-4acb-9a92-21cdab0588fe'), findsOneWidget);

      // Verify readable address and accuracy (raw lat/lon not primary UI)
      expect(find.text('Market St, SoMa, San Francisco'), findsOneWidget);
      expect(find.text('37.774929'), findsNothing);
      expect(find.text('-122.419416'), findsNothing);
      expect(find.text('±5.2 meters'), findsOneWidget);

      // Verify View Emergency Location button opens in-app map
      final viewLocationBtn = find.text('View Emergency Location');
      expect(viewLocationBtn, findsOneWidget);

      await tester.ensureVisible(viewLocationBtn);
      await tester.tap(viewLocationBtn);
      await tester.pumpAndSettle();

      expect(find.byType(EmergencyMapScreen), findsOneWidget);
      expect(find.text('Emergency Location'), findsOneWidget);
      expect(find.text('Market St, SoMa, San Francisco'), findsOneWidget);
      expect(find.byType(FlutterMap), findsOneWidget);
      final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(mapWidget.options.initialCenter.latitude, closeTo(37.774929, 0.0001));
      expect(
        mapWidget.options.initialCenter.longitude,
        closeTo(-122.419416, 0.0001),
      );
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    });

    testWidgets('renders error state when unauthorized (403)', (tester) async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({'detail': 'Not authorized to view this emergency.'}),
          403,
          headers: {'content-type': 'application/json'},
        );
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: 'unauthorized-id',
            emergencyService: emergencyService,
            tokenStorage: const MockTokenStorage(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Unable to Load Alert'), findsOneWidget);
      expect(find.text('Not authorized to view this emergency.'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('displays fallback notification coordinates when API fails',
        (tester) async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({'detail': 'Server connection error'}),
          500,
          headers: {'content-type': 'application/json'},
        );
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: 'alert-123',
            initialSenderName: 'Ali Imran',
            initialLatitude: 31.520370,
            initialLongitude: 74.358749,
            emergencyService: emergencyService,
            tokenStorage: const MockTokenStorage(),
            geocodingService: const _FakeGeocodingService(
              reverseAddress: 'Gulberg III, Lahore',
            ),
            mapTileProvider: _MemoryTileProvider(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Should show initial sender name, readable fallback location, and in-app map CTA
      expect(find.text('Ali Imran'), findsOneWidget);
      expect(find.text('Gulberg III, Lahore'), findsOneWidget);
      expect(find.text('31.520370'), findsNothing);
      expect(find.text('View Emergency Location'), findsOneWidget);
    });

    testWidgets(
        'displays unavailable message when coordinates are missing or zero',
        (tester) async {
      final zeroCoordJson = {
        'id': 'zero-coord-id',
        'user_id': 'user-1',
        'latitude': 0.0,
        'longitude': 0.0,
        'status': 'ACTIVE',
        'created_at': '2026-11-30T10:00:00.000Z',
        'updated_at': '2026-11-30T10:00:00.000Z',
        'sender_name': 'Mehak Imran',
      };

      final client = MockClient((request) async {
        return http.Response(jsonEncode(zeroCoordJson), 200, headers: {
          'content-type': 'application/json',
        });
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: 'zero-coord-id',
            emergencyService: emergencyService,
            tokenStorage: const MockTokenStorage(),
            geocodingService: const _FakeGeocodingService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Location was unavailable for this alert.'),
        findsOneWidget,
      );
      expect(find.text('View Emergency Location'), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyMapScreen(
            latitude: null,
            longitude: null,
            senderName: 'Mehak Imran',
            tileProvider: _MemoryTileProvider(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Emergency Location Unavailable'), findsOneWidget);
    });

    testWidgets('displays CANCELLED banner for cancelled emergency',
        (tester) async {
      final mockEmergencyJson = {
        'id': 'cancelled-id',
        'user_id': 'user-1',
        'latitude': 37.7749,
        'longitude': -122.4194,
        'status': 'CANCELLED',
        'created_at': '2026-11-30T10:00:00.000Z',
        'updated_at': '2026-11-30T10:15:00.000Z',
        'sender_name': 'Mehak Imran',
      };

      final client = MockClient((request) async {
        return http.Response(jsonEncode(mockEmergencyJson), 200, headers: {
          'content-type': 'application/json',
        });
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: 'cancelled-id',
            emergencyService: emergencyService,
            tokenStorage: const MockTokenStorage(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('EMERGENCY CANCELLED'), findsOneWidget);
      expect(find.text('The sender has cancelled this emergency.'), findsOneWidget);
    });

    testWidgets('allows sender to cancel active emergency from details screen',
        (tester) async {
      final activeEmergencyJson = {
        'id': 'active-id',
        'user_id': 'user-1',
        'latitude': 37.7749,
        'longitude': -122.4194,
        'status': 'ACTIVE',
        'created_at': '2026-11-30T10:00:00.000Z',
        'updated_at': '2026-11-30T10:00:00.000Z',
        'sender_name': 'Mehak Imran',
      };

      final cancelledEmergencyJson = {
        ...activeEmergencyJson,
        'status': 'CANCELLED',
        'updated_at': '2026-11-30T10:05:00.000Z',
      };

      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.contains('/emergencies/active-id')) {
          return http.Response(jsonEncode(activeEmergencyJson), 200, headers: {
            'content-type': 'application/json',
          });
        }
        if (request.method == 'PATCH' && request.url.path.contains('/cancel')) {
          return http.Response(jsonEncode(cancelledEmergencyJson), 200,
              headers: {
                'content-type': 'application/json',
              });
        }
        return http.Response('Not found', 404);
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: 'active-id',
            emergencyService: emergencyService,
            tokenStorage: MockTokenStorage(mockToken: _makeTestJwt('user-1')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Check active state and cancel button presence
      expect(find.text('ACTIVE EMERGENCY'), findsOneWidget);
      final cancelButton = find.text('I Am Safe — Cancel Emergency');
      expect(cancelButton, findsOneWidget);

      // Scroll to make sure button is visible before tapping
      await tester.ensureVisible(cancelButton);
      await tester.pumpAndSettle();

      // Tap cancel button
      await tester.tap(cancelButton);
      await tester.pumpAndSettle();

      // Confirmation dialog appears
      expect(find.text('Cancel Emergency?'), findsOneWidget);
      await tester.tap(find.text("Yes, I'm Safe"));
      await tester.pumpAndSettle();

      // Banner should update to CANCELLED and cancel button disappears
      expect(find.text('EMERGENCY CANCELLED'), findsOneWidget);
      expect(find.text('SOS emergency alert was cancelled'), findsOneWidget);
      expect(find.text('I Am Safe — Cancel Emergency'), findsNothing);
      expect(find.text('Emergency cancelled. You are marked as safe.'),
          findsOneWidget);
    });

    testWidgets(
        'hides cancel button when viewer is a trusted contact (not sender)',
        (tester) async {
      final activeEmergencyJson = {
        'id': 'active-id',
        'user_id': 'sender-user-1',
        'latitude': 37.7749,
        'longitude': -122.4194,
        'status': 'ACTIVE',
        'created_at': '2026-11-30T10:00:00.000Z',
        'updated_at': '2026-11-30T10:00:00.000Z',
        'sender_name': 'Mehak Imran',
      };

      final client = MockClient((request) async {
        return http.Response(jsonEncode(activeEmergencyJson), 200, headers: {
          'content-type': 'application/json',
        });
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: 'active-id',
            emergencyService: emergencyService,
            tokenStorage:
                MockTokenStorage(mockToken: _makeTestJwt('trusted-contact-2')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('ACTIVE EMERGENCY'), findsOneWidget);
      expect(find.text('Mehak Imran'), findsOneWidget);
      expect(find.text('I Am Safe — Cancel Emergency'), findsNothing);
    });

    testWidgets(
        'handles network error gracefully when cancelling active emergency',
        (tester) async {
      final activeEmergencyJson = {
        'id': 'active-id',
        'user_id': 'user-1',
        'latitude': 37.7749,
        'longitude': -122.4194,
        'status': 'ACTIVE',
        'created_at': '2026-11-30T10:00:00.000Z',
        'updated_at': '2026-11-30T10:00:00.000Z',
        'sender_name': 'Mehak Imran',
      };

      final client = MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode(activeEmergencyJson), 200, headers: {
            'content-type': 'application/json',
          });
        }
        return http.Response(
          jsonEncode({'detail': 'Temporary server outage'}),
          500,
          headers: {'content-type': 'application/json'},
        );
      });

      final emergencyService = EmergencyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmergencyDetailsScreen(
            emergencyId: 'active-id',
            emergencyService: emergencyService,
            tokenStorage: MockTokenStorage(mockToken: _makeTestJwt('user-1')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final cancelButton = find.text('I Am Safe — Cancel Emergency');
      await tester.ensureVisible(cancelButton);
      await tester.pumpAndSettle();
      await tester.tap(cancelButton);
      await tester.pumpAndSettle();

      await tester.tap(find.text("Yes, I'm Safe"));
      await tester.pumpAndSettle();

      // Status stays ACTIVE and error message is surfaced
      expect(find.text('ACTIVE EMERGENCY'), findsOneWidget);
      expect(find.text('Temporary server outage'), findsOneWidget);
    });
  });

  group('NotificationService Cancellation Event Tests', () {
    test('handles emergency_cancelled payload and deduplicates duplicate taps',
        () {
      final service = NotificationService();
      final handledPayloads = <Map<String, dynamic>>[];

      const message = RemoteMessage(
        messageId: 'msg-cancel-001',
        data: {
          'emergency_id': 'em-cancel-42',
          'event_type': 'emergency_cancelled',
          'sender_name': 'Alice Sender',
        },
      );

      service.handleMessageForTesting(message, handledPayloads.add);
      // Duplicate tap with same messageId should be ignored
      service.handleMessageForTesting(message, handledPayloads.add);

      expect(handledPayloads.length, 1);
      expect(handledPayloads.first['emergency_id'], 'em-cancel-42');
      expect(handledPayloads.first['event_type'], 'emergency_cancelled');
      expect(handledPayloads.first['sender_name'], 'Alice Sender');
    });
  });
}
