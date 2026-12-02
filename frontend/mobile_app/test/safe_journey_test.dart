import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safecircle/models/journey.dart';
import 'package:safecircle/models/user_location.dart';
import 'package:safecircle/screens/journey_details_screen.dart';
import 'package:safecircle/screens/journey_map_screen.dart';
import 'package:safecircle/screens/safe_journey_screen.dart';
import 'package:safecircle/screens/select_destination_screen.dart';
import 'package:safecircle/services/geocoding_service.dart';
import 'package:safecircle/services/journey_service.dart';
import 'package:safecircle/services/location_service.dart';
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
  final List<GeocodedPlace> searchResults;
  final String? reverseAddress;

  const _FakeGeocodingService({
    this.searchResults = const [],
    this.reverseAddress,
  });

  @override
  Future<List<GeocodedPlace>> searchPlaces(String query) async {
    return searchResults
        .where((p) =>
            p.shortName.toLowerCase().contains(query.toLowerCase()) ||
            p.displayName.toLowerCase().contains(query.toLowerCase()))
        .toList();
  }

  @override
  Future<String?> reverseGeocode(double latitude, double longitude) async {
    return reverseAddress;
  }
}

class _FakeLocationService extends LocationService {
  final UserLocation? location;
  const _FakeLocationService({this.location});

  @override
  Future<UserLocation> getCurrentLocation({
    Duration timeLimit = const Duration(seconds: 15),
  }) async {
    if (location == null) {
      throw const LocationServiceException(
        LocationErrorType.serviceDisabled,
        'Location unavailable',
      );
    }
    return location!;
  }
}

class _TestTokenStorage extends TokenStorage {
  final String? token;
  const _TestTokenStorage({this.token});

  @override
  Future<String?> getToken() async => token;
}

String _makeTestJwt(String userId) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
  final payload = base64Url.encode(utf8.encode('{"sub":"$userId"}'));
  return '$header.$payload.test-sig';
}

void main() {
  group('Journey Model Tests', () {
    test('Journey.fromJson parses statuses and UTC timestamps accurately', () {
      final json = {
        'id': 'j-1',
        'user_id': 'u-1',
        'destination': 'Central Station',
        'destination_latitude': 37.7749,
        'destination_longitude': -122.4194,
        'expected_arrival_time': '2026-12-01T18:00:00Z',
        'started_at': '2026-12-01T17:30:00Z',
        'completed_at': null,
        'status': 'OVERDUE',
        'created_at': '2026-12-01T17:30:00Z',
        'updated_at': '2026-12-01T18:01:00Z',
        'sender_name': 'Alice Test',
      };

      final journey = Journey.fromJson(json);
      expect(journey.id, 'j-1');
      expect(journey.destination, 'Central Station');
      expect(journey.status, JourneyStatus.overdue);
      expect(journey.isOverdue, isTrue);
      expect(journey.isOngoing, isTrue);
      expect(journey.senderName, 'Alice Test');
    });
  });

  group('SafeJourneyScreen Widget Tests', () {
    testWidgets('starts a new journey and displays active monitoring card',
        (tester) async {
      final nowUtc = DateTime.now().toUtc();
      final activeJson = {
        'id': 'j-new-1',
        'user_id': 'user-1',
        'destination': 'Home Sweet Home',
        'destination_latitude': null,
        'destination_longitude': null,
        'expected_arrival_time':
            nowUtc.add(const Duration(minutes: 30)).toIso8601String(),
        'started_at': nowUtc.toIso8601String(),
        'completed_at': null,
        'status': 'ACTIVE',
        'created_at': nowUtc.toIso8601String(),
        'updated_at': nowUtc.toIso8601String(),
        'sender_name': 'Alice',
      };

      bool journeyCreated = false;
      final client = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/active')) {
          if (!journeyCreated) return http.Response('Not found', 404);
          return http.Response(jsonEncode(activeJson), 200);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/journeys')) {
          return http.Response(
            jsonEncode(journeyCreated ? [activeJson] : []),
            200,
          );
        }
        if (request.method == 'POST' && request.url.path.endsWith('/journeys')) {
          journeyCreated = true;
          return http.Response(jsonEncode(activeJson), 201);
        }
        return http.Response('Not found', 404);
      });

      final journeyService = JourneyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SafeJourneyScreen(
            journeyService: journeyService,
            locationService: const LocationService(),
            tokenStorage: _TestTokenStorage(token: _makeTestJwt('user-1')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start a Safe Journey'), findsOneWidget);

      await tester.tap(find.text('Type Destination Manually'));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Destination *'),
          'Home Sweet Home');
      final startBtn = find.text('Start Journey');
      await tester.ensureVisible(startBtn);
      await tester.tap(startBtn);
      await tester.pumpAndSettle();

      expect(journeyCreated, isTrue);
      expect(find.text('SAFE JOURNEY ACTIVE'), findsOneWidget);
      expect(find.text('Home Sweet Home'), findsWidgets);
      expect(find.text('I Am Safe'), findsOneWidget);
      expect(find.text('Cancel Journey'), findsOneWidget);
    });

    testWidgets(
        'picks destination via in-app map search, persists coordinates, and views active journey map',
        (tester) async {
      final nowUtc = DateTime.now().toUtc();
      Map<String, dynamic>? capturedRequestBody;
      Map<String, dynamic>? createdJson;

      final client = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/active')) {
          if (createdJson == null) return http.Response('Not found', 404);
          return http.Response(jsonEncode(createdJson), 200);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/journeys')) {
          return http.Response(
            jsonEncode(createdJson != null ? [createdJson] : []),
            200,
          );
        }
        if (request.method == 'POST' && request.url.path.endsWith('/journeys')) {
          capturedRequestBody =
              jsonDecode(request.body) as Map<String, dynamic>;
          createdJson = {
            'id': 'j-map-1',
            'user_id': 'user-1',
            'destination': capturedRequestBody!['destination'],
            'destination_latitude': capturedRequestBody!['destination_latitude'],
            'destination_longitude':
                capturedRequestBody!['destination_longitude'],
            'expected_arrival_time':
                nowUtc.add(const Duration(minutes: 30)).toIso8601String(),
            'started_at': nowUtc.toIso8601String(),
            'completed_at': null,
            'status': 'ACTIVE',
            'created_at': nowUtc.toIso8601String(),
            'updated_at': nowUtc.toIso8601String(),
            'sender_name': 'Alice',
          };
          return http.Response(jsonEncode(createdJson), 201);
        }
        return http.Response('Not found', 404);
      });

      final geocoding = const _FakeGeocodingService(
        searchResults: [
          GeocodedPlace(
            displayName: 'Central Station, Downtown, Metro City',
            shortName: 'Central Station',
            latitude: 37.7897,
            longitude: -122.4014,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SafeJourneyScreen(
            journeyService: JourneyService(
              baseUrl: 'http://test-server/api/v1',
              client: client,
            ),
            locationService: const _FakeLocationService(),
            geocodingService: geocoding,
            mapTileProvider: _MemoryTileProvider(),
            tokenStorage: _TestTokenStorage(token: _makeTestJwt('user-1')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextFormField, 'Destination *'));
      await tester.pumpAndSettle();

      expect(find.byType(SelectDestinationScreen), findsOneWidget);
      expect(find.text('Select Destination'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Search address or place name...'),
        'Central',
      );
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      expect(find.text('Central Station'), findsOneWidget);
      await tester.tap(find.text('Central Station'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm Destination'));
      await tester.pumpAndSettle();

      expect(find.byType(SelectDestinationScreen), findsNothing);
      expect(find.text('Destination pinned on map'), findsOneWidget);

      final startBtn = find.text('Start Journey');
      await tester.ensureVisible(startBtn);
      await tester.tap(startBtn);
      await tester.pumpAndSettle();

      expect(capturedRequestBody, isNotNull);
      expect(capturedRequestBody!['destination'], 'Central Station');
      expect(
        capturedRequestBody!['destination_latitude'],
        closeTo(37.7897, 0.0001),
      );
      expect(
        capturedRequestBody!['destination_longitude'],
        closeTo(-122.4014, 0.0001),
      );

      expect(find.text('View Destination on Map'), findsOneWidget);
      await tester.tap(find.text('View Destination on Map'));
      await tester.pumpAndSettle();

      expect(find.byType(JourneyMapScreen), findsOneWidget);
      expect(find.text('Journey Destination'), findsOneWidget);
      expect(find.text('Central Station'), findsOneWidget);
      final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(mapWidget.options.initialCenter.latitude, closeTo(37.7897, 0.0001));
    });

    testWidgets(
        'SelectDestinationScreen reverse-geocodes map taps and supports Use Current Location',
        (tester) async {
      SelectDestinationResult? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context)
                      .push<SelectDestinationResult>(
                    MaterialPageRoute(
                      builder: (_) => SelectDestinationScreen(
                        geocodingService: const _FakeGeocodingService(
                          reverseAddress: 'Pine Street, Downtown, Seattle',
                        ),
                        locationService: _FakeLocationService(
                          location: UserLocation(
                            latitude: 47.6101,
                            longitude: -122.3344,
                            accuracy: 10.0,
                            timestamp: DateTime.utc(2026, 12, 2),
                          ),
                        ),
                        tileProvider: _MemoryTileProvider(),
                        searchDebounce: const Duration(milliseconds: 100),
                      ),
                    ),
                  );
                },
                child: const Text('Pick Destination'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pick Destination'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FlutterMap));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Pine Street, Downtown, Seattle'), findsOneWidget);

      await tester.tap(find.text('Current'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm Destination'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.name, 'Pine Street, Downtown, Seattle');
      expect(result!.latitude, closeTo(47.6101, 0.0001));
      expect(result!.longitude, closeTo(-122.3344, 0.0001));
    });

    testWidgets(
        'restores active overdue journey on load and confirms safe arrival',
        (tester) async {
      final nowUtc = DateTime.now().toUtc();
      final overdueJson = {
        'id': 'j-over-1',
        'user_id': 'user-1',
        'destination': 'Downtown Office',
        'expected_arrival_time':
            nowUtc.subtract(const Duration(minutes: 5)).toIso8601String(),
        'started_at':
            nowUtc.subtract(const Duration(minutes: 35)).toIso8601String(),
        'completed_at': null,
        'status': 'OVERDUE',
        'created_at':
            nowUtc.subtract(const Duration(minutes: 35)).toIso8601String(),
        'updated_at': nowUtc.toIso8601String(),
        'sender_name': 'Alice',
      };
      final completedJson = {
        ...overdueJson,
        'status': 'COMPLETED',
        'completed_at': nowUtc.toIso8601String(),
      };

      bool completed = false;
      final client = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/active')) {
          if (completed) return http.Response('Not found', 404);
          return http.Response(jsonEncode(overdueJson), 200);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/journeys')) {
          return http.Response(
            jsonEncode([completed ? completedJson : overdueJson]),
            200,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.path.endsWith('/complete')) {
          completed = true;
          return http.Response(jsonEncode(completedJson), 200);
        }
        return http.Response('Not found', 404);
      });

      final journeyService = JourneyService(
        baseUrl: 'http://test-server/api/v1',
        client: client,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SafeJourneyScreen(
            journeyService: journeyService,
            locationService: const LocationService(),
            tokenStorage: _TestTokenStorage(token: _makeTestJwt('user-1')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('JOURNEY OVERDUE'), findsOneWidget);
      expect(find.text('I Am Safe'), findsOneWidget);

      await tester.ensureVisible(find.text('I Am Safe'));
      await tester.tap(find.text('I Am Safe'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(completed, isTrue);
      expect(find.text('Start a Safe Journey'), findsOneWidget);
      expect(find.text('COMPLETED'), findsOneWidget);
    });
  });

  group('JourneyDetailsScreen & Notification Routing Tests', () {
    testWidgets(
        'renders overdue journey for trusted contact without owner actions',
        (tester) async {
      final nowUtc = DateTime.now().toUtc();
      final overdueJson = {
        'id': 'j-shared-1',
        'user_id': 'sender-user-1',
        'destination': 'North Campus',
        'destination_latitude': 37.8719,
        'destination_longitude': -122.2585,
        'expected_arrival_time':
            nowUtc.subtract(const Duration(minutes: 4)).toIso8601String(),
        'started_at':
            nowUtc.subtract(const Duration(minutes: 40)).toIso8601String(),
        'completed_at': null,
        'status': 'OVERDUE',
        'created_at':
            nowUtc.subtract(const Duration(minutes: 40)).toIso8601String(),
        'updated_at': nowUtc.toIso8601String(),
        'sender_name': 'Alice Sender',
      };

      final client = MockClient((request) async {
        return http.Response(jsonEncode(overdueJson), 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: JourneyDetailsScreen(
            journeyId: 'j-shared-1',
            mapTileProvider: _MemoryTileProvider(),
            journeyService: JourneyService(
              baseUrl: 'http://test-server/api/v1',
              client: client,
            ),
            tokenStorage:
                _TestTokenStorage(token: _makeTestJwt('trusted-contact-2')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('JOURNEY OVERDUE'), findsOneWidget);
      expect(find.text('Alice Sender'), findsOneWidget);
      expect(find.text('North Campus'), findsOneWidget);
      expect(find.text('I Am Safe'), findsNothing);
      expect(find.text('Cancel Journey'), findsNothing);
      expect(find.text('View Destination on Map'), findsOneWidget);

      await tester.tap(find.text('View Destination on Map'));
      await tester.pumpAndSettle();

      expect(find.byType(JourneyMapScreen), findsOneWidget);
      expect(find.text('North Campus'), findsOneWidget);
    });

    test('NotificationService routes journey_overdue and deduplicates taps',
        () {
      final service = NotificationService();
      final emergencyEvents = <Map<String, dynamic>>[];
      final journeyEvents = <Map<String, dynamic>>[];

      const message = RemoteMessage(
        messageId: 'jrn-msg-1',
        data: {
          'journey_id': 'j-overdue-99',
          'event_type': 'journey_overdue',
          'sender_name': 'Alice Sender',
          'destination': 'Home',
        },
      );

      service.handleMessageForTesting(
        message,
        emergencyEvents.add,
        onJourneyNotification: journeyEvents.add,
      );
      service.handleMessageForTesting(
        message,
        emergencyEvents.add,
        onJourneyNotification: journeyEvents.add,
      );

      expect(emergencyEvents, isEmpty);
      expect(journeyEvents.length, 1);
      expect(journeyEvents.first['journey_id'], 'j-overdue-99');
      expect(journeyEvents.first['event_type'], 'journey_overdue');
    });
  });
}
