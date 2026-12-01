import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safecircle/models/emergency.dart';
import 'package:safecircle/models/trusted_contact.dart';
import 'package:safecircle/models/user.dart';
import 'package:safecircle/models/user_location.dart';
import 'package:safecircle/screens/home_screen.dart';
import 'package:safecircle/services/auth_service.dart';
import 'package:safecircle/services/contacts_service.dart';
import 'package:safecircle/services/emergency_service.dart';
import 'package:safecircle/services/location_service.dart';
import 'package:safecircle/services/token_storage.dart';
import 'package:safecircle/widgets/sos_button.dart';
import 'package:safecircle/widgets/trusted_contacts_card.dart';

class MockTokenStorage extends TokenStorage {
  String? token;
  MockTokenStorage([this.token = 'valid-jwt-token']);

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> saveToken(String t) async => token = t;

  @override
  Future<void> deleteToken() async => token = null;

  @override
  Future<bool> hasToken() async => token != null && token!.isNotEmpty;
}

class MockLocationService extends LocationService {
  final UserLocation? mockLocation;
  const MockLocationService({
    this.mockLocation,
  });

  @override
  Future<UserLocation> getCurrentLocation({Duration? timeLimit}) async {
    return mockLocation ??
        UserLocation(
          latitude: 37.774929,
          longitude: -122.419416,
          accuracy: 5.0,
          timestamp: DateTime.now(),
        );
  }
}

class MockContactsService extends ContactsService {
  List<TrustedContact> contacts;

  MockContactsService({List<TrustedContact>? initialContacts})
      : contacts = initialContacts ?? [];

  @override
  Future<List<TrustedContact>> listContacts(String token) async {
    return List.from(contacts);
  }

  @override
  Future<TrustedContact> createContact({
    required String token,
    required String name,
    required String phoneNumber,
    String? relationship,
  }) async {
    final newContact = TrustedContact(
      id: 'contact-${contacts.length + 1}',
      userId: 'user-1',
      name: name,
      phoneNumber: phoneNumber,
      relationship: relationship,
      createdAt: DateTime.now(),
    );
    contacts.insert(0, newContact);
    return newContact;
  }

  @override
  Future<TrustedContact> updateContact({
    required String token,
    required String contactId,
    String? name,
    String? phoneNumber,
    String? relationship,
  }) async {
    final index = contacts.indexWhere((c) => c.id == contactId);
    if (index == -1) throw const ApiException('Contact not found', statusCode: 404);
    final updated = contacts[index].copyWith(
      name: name,
      phoneNumber: phoneNumber,
      relationship: relationship,
    );
    contacts[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteContact({
    required String token,
    required String contactId,
  }) async {
    contacts.removeWhere((c) => c.id == contactId);
  }
}

class MockEmergencyService extends EmergencyService {
  Emergency? activeEmergency;
  bool triggerSOSCalled = false;
  bool cancelEmergencyCalled = false;

  MockEmergencyService({this.activeEmergency});

  @override
  Future<Emergency?> getActiveEmergency(String token) async {
    return activeEmergency;
  }

  @override
  Future<Emergency> triggerSOS({
    required String token,
    required double latitude,
    required double longitude,
    double? locationAccuracy,
    String? emergencyMessage,
  }) async {
    triggerSOSCalled = true;
    final created = Emergency(
      id: 'em-1234',
      userId: 'user-1',
      latitude: latitude,
      longitude: longitude,
      locationAccuracy: locationAccuracy,
      status: EmergencyStatus.active,
      emergencyMessage: emergencyMessage,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    activeEmergency = created;
    return created;
  }

  @override
  Future<Emergency> cancelEmergency({
    required String token,
    required String emergencyId,
  }) async {
    cancelEmergencyCalled = true;
    final cancelled = Emergency(
      id: emergencyId,
      userId: 'user-1',
      latitude: activeEmergency?.latitude ?? 0.0,
      longitude: activeEmergency?.longitude ?? 0.0,
      status: EmergencyStatus.cancelled,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    activeEmergency = null;
    return cancelled;
  }
}

void main() {
  final testUser = User(
    id: 'user-uuid-1',
    email: 'sarah@safecircle.app',
    fullName: 'Sarah Connor',
    phoneNumber: '+12025550111',
    isActive: true,
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  testWidgets('HomeScreen renders SOS button, quick actions, and Contacts tab',
      (WidgetTester tester) async {
    final tokenStorage = MockTokenStorage();
    final contactsService = MockContactsService();
    final emergencyService = MockEmergencyService();
    final locationService = const MockLocationService();

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          user: testUser,
          authService: AuthService(),
          tokenStorage: tokenStorage,
          contactsService: contactsService,
          emergencyService: emergencyService,
          locationService: locationService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify uncluttered Home tab elements
    expect(find.textContaining('Sarah'), findsOneWidget);
    expect(find.text('PROTECTED'), findsOneWidget);
    expect(find.byType(SosButton), findsOneWidget);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Safe Journey'), findsOneWidget);
    expect(find.text('Trusted Contacts'), findsOneWidget);
    expect(find.text('My Location'), findsOneWidget);
    expect(find.text('Emergency History'), findsOneWidget);

    // Switch to Contacts tab via bottom navigation bar
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    expect(find.byType(TrustedContactsCard), findsOneWidget);
    expect(find.text('Trusted Circle'), findsOneWidget);
  });

  testWidgets('TrustedContactsCard displays empty state and adds a contact',
      (WidgetTester tester) async {
    final tokenStorage = MockTokenStorage();
    final contactsService = MockContactsService();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TrustedContactsCard(
              contactsService: contactsService,
              tokenStorage: tokenStorage,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify empty state
    expect(find.text('No trusted contacts added yet'), findsOneWidget);

    // Tap "Add First Contact"
    await tester.tap(find.text('Add First Contact'));
    await tester.pumpAndSettle();

    // Verify dialog opened
    expect(find.text('Add Trusted Contact'), findsOneWidget);

    // Enter contact information
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Full Name *'), 'Mom');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone Number *'), '+12025550199');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Relationship (Optional)'), 'Mother');

    // Tap Add Contact button in dialog
    await tester.tap(find.widgetWithText(FilledButton, 'Add Contact'));
    await tester.pumpAndSettle();

    // Verify contact is now displayed in the list
    expect(find.text('Mom'), findsOneWidget);
    expect(find.text('+12025550199'), findsOneWidget);
    expect(find.text('Mother'), findsOneWidget);
    expect(contactsService.contacts.length, 1);
  });

  testWidgets('TrustedContactsCard allows editing and deleting contacts',
      (WidgetTester tester) async {
    final initialContact = TrustedContact(
      id: 'c-1',
      userId: 'user-1',
      name: 'Sister Kate',
      phoneNumber: '+12025550122',
      relationship: 'Sister',
      createdAt: DateTime.now(),
    );
    final tokenStorage = MockTokenStorage();
    final contactsService =
        MockContactsService(initialContacts: [initialContact]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TrustedContactsCard(
              contactsService: contactsService,
              tokenStorage: tokenStorage,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify initial contact renders
    expect(find.text('Sister Kate'), findsOneWidget);

    // Tap Edit
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Edit Trusted Contact'), findsOneWidget);

    // Change name
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Full Name *'), 'Katie');
    await tester.tap(find.widgetWithText(FilledButton, 'Save Changes'));
    await tester.pumpAndSettle();

    expect(find.text('Katie'), findsOneWidget);

    // Tap Delete
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    expect(find.text('Delete Contact'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    // Verify contact removed and empty state shown
    expect(find.text('Katie'), findsNothing);
    expect(find.text('No trusted contacts added yet'), findsOneWidget);
  });

  testWidgets('Active emergency displays alert card and allows cancellation',
      (WidgetTester tester) async {
    final activeEmergency = Emergency(
      id: 'emergency-active-99',
      userId: 'user-uuid-1',
      latitude: 37.7749,
      longitude: -122.4194,
      status: EmergencyStatus.active,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final tokenStorage = MockTokenStorage();
    final emergencyService =
        MockEmergencyService(activeEmergency: activeEmergency);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          user: testUser,
          authService: AuthService(),
          tokenStorage: tokenStorage,
          contactsService: MockContactsService(),
          emergencyService: emergencyService,
          locationService: const MockLocationService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify active emergency UI is visible
    expect(find.text('EMERGENCY ACTIVE'), findsOneWidget);
    expect(find.text('ALERT ACTIVE'), findsOneWidget);
    expect(find.text("I AM SAFE — CANCEL SOS"), findsOneWidget);

    // Tap Cancel SOS button
    await tester.ensureVisible(find.text("I AM SAFE — CANCEL SOS"));
    await tester.tap(find.text("I AM SAFE — CANCEL SOS"));
    await tester.pumpAndSettle();

    // Confirm dialog
    expect(find.text('Cancel Emergency?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, "Yes, I'm Safe"));
    await tester.pumpAndSettle();

    // Verify emergency cancelled and UI returned to Idle SOS state
    expect(emergencyService.cancelEmergencyCalled, isTrue);
    expect(find.text('EMERGENCY ACTIVE'), findsNothing);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('PROTECTED'), findsOneWidget);
  });
}
