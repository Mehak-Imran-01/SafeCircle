import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safecircle/models/journey.dart';
import 'package:safecircle/screens/journey_details_screen.dart';
import 'package:safecircle/screens/safe_journey_screen.dart';
import 'package:safecircle/services/journey_service.dart';
import 'package:safecircle/services/location_service.dart';
import 'package:safecircle/services/notification_service.dart';
import 'package:safecircle/services/token_storage.dart';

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
