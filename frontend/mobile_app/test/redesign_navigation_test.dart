import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safecircle/models/user.dart';
import 'package:safecircle/screens/activity_screen.dart';
import 'package:safecircle/screens/emergency_details_screen.dart';
import 'package:safecircle/screens/home_screen.dart';
import 'package:safecircle/screens/profile_screen.dart';
import 'package:safecircle/services/auth_service.dart';
import 'package:safecircle/services/contacts_service.dart';
import 'package:safecircle/services/emergency_service.dart';
import 'package:safecircle/services/journey_service.dart';
import 'package:safecircle/services/location_service.dart';
import 'package:safecircle/services/token_storage.dart';

class _TestTokenStorage extends TokenStorage {
  const _TestTokenStorage();

  @override
  Future<String?> getToken() async => 'test-jwt';
}

void main() {
  final testUser = User(
    id: 'user-1',
    email: 'amina@safecircle.app',
    fullName: 'Amina Tariq',
    phoneNumber: '+12025550177',
    isActive: true,
    createdAt: DateTime(2026, 11, 25),
    updatedAt: DateTime(2026, 11, 25),
  );

  group('Multi-Screen Navigation & Redesign Tests', () {
    testWidgets('navigates across all 4 bottom tabs and opens ProfileScreen',
        (tester) async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/active')) {
          return http.Response('Not found', 404);
        }
        return http.Response('[]', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            user: testUser,
            authService: AuthService(),
            tokenStorage: const _TestTokenStorage(),
            contactsService: ContactsService(
              baseUrl: 'http://test-server/api/v1',
              client: client,
            ),
            emergencyService: EmergencyService(
              baseUrl: 'http://test-server/api/v1',
              client: client,
            ),
            journeyService: JourneyService(
              baseUrl: 'http://test-server/api/v1',
              client: client,
            ),
            locationService: const LocationService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Home tab
      expect(find.textContaining('Amina'), findsOneWidget);
      expect(find.text('Quick Actions'), findsOneWidget);

      // Journey tab
      await tester.tap(find.text('Journey'));
      await tester.pumpAndSettle();
      expect(find.text('Start a Safe Journey'), findsOneWidget);

      // Contacts tab
      await tester.tap(find.text('Contacts'));
      await tester.pumpAndSettle();
      expect(find.text('Trusted Circle'), findsOneWidget);

      // Activity tab
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Safety Activity'), findsOneWidget);
      expect(find.text('No Activity Recorded Yet'), findsOneWidget);

      // Return to Home tab and open ProfileScreen
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Profile'));
      await tester.pumpAndSettle();

      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.text('Amina Tariq'), findsNWidgets(2));
      expect(find.text('amina@safecircle.app'), findsNWidgets(2));
      expect(find.text('+12025550177'), findsOneWidget);
      expect(find.text('Log Out'), findsOneWidget);
    });

    testWidgets(
        'ActivityScreen loads emergencies and journeys, filters, and opens EmergencyDetailsScreen',
        (tester) async {
      final emergencyJson = {
        'id': 'em-hist-1',
        'user_id': 'user-1',
        'latitude': 31.5204,
        'longitude': 74.3587,
        'location_accuracy': 10.0,
        'status': 'CANCELLED',
        'emergency_message': 'False alarm',
        'created_at': '2026-12-01T12:00:00Z',
        'updated_at': '2026-12-01T12:05:00Z',
        'sender_name': 'Amina Tariq',
      };
      final journeyJson = {
        'id': 'jrn-hist-1',
        'user_id': 'user-1',
        'destination': 'Liberty Market',
        'expected_arrival_time': '2026-12-01T14:00:00Z',
        'started_at': '2026-12-01T13:30:00Z',
        'completed_at': '2026-12-01T13:55:00Z',
        'status': 'COMPLETED',
        'created_at': '2026-12-01T13:30:00Z',
        'updated_at': '2026-12-01T13:55:00Z',
      };

      final client = MockClient((request) async {
        if (request.url.path.endsWith('/emergencies/em-hist-1')) {
          return http.Response(jsonEncode(emergencyJson), 200);
        }
        if (request.url.path.contains('/emergencies')) {
          return http.Response(jsonEncode([emergencyJson]), 200);
        }
        if (request.url.path.contains('/journeys')) {
          return http.Response(jsonEncode([journeyJson]), 200);
        }
        return http.Response('Not found', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ActivityScreen(
            emergencyService: EmergencyService(
              baseUrl: 'http://test-server/api/v1',
              client: client,
            ),
            journeyService: JourneyService(
              baseUrl: 'http://test-server/api/v1',
              client: client,
            ),
            tokenStorage: const _TestTokenStorage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Both emergency and journey items render
      expect(find.text('SOS Emergency Alert'), findsOneWidget);
      expect(find.text('Liberty Market'), findsOneWidget);

      // Filter to Emergencies only
      await tester.tap(find.text('Emergencies'));
      await tester.pumpAndSettle();
      expect(find.text('SOS Emergency Alert'), findsOneWidget);
      expect(find.text('Liberty Market'), findsNothing);

      // Tap emergency item -> EmergencyDetailsScreen opens
      await tester.tap(find.text('SOS Emergency Alert'));
      await tester.pumpAndSettle();
      expect(find.byType(EmergencyDetailsScreen), findsOneWidget);
      expect(find.text('EMERGENCY CANCELLED'), findsOneWidget);
    });
  });
}
