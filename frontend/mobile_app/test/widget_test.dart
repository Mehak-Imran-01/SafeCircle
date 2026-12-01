import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:safecircle/main.dart';
import 'package:safecircle/models/auth_token.dart';
import 'package:safecircle/models/user.dart';
import 'package:safecircle/screens/home_screen.dart';
import 'package:safecircle/screens/location_screen.dart';
import 'package:safecircle/screens/login_screen.dart';
import 'package:safecircle/screens/profile_screen.dart';
import 'package:safecircle/services/auth_service.dart';
import 'package:safecircle/services/notification_service.dart';
import 'package:safecircle/services/token_storage.dart';
import 'package:safecircle/widgets/location_card.dart';

class InMemoryTokenStorage extends TokenStorage {
  String? _token;

  InMemoryTokenStorage([this._token]);

  @override
  Future<void> saveToken(String token) async => _token = token;

  @override
  Future<String?> getToken() async => _token;

  @override
  Future<void> deleteToken() async => _token = null;

  @override
  Future<bool> hasToken() async => _token != null && _token!.isNotEmpty;
}

class MockAuthService extends AuthService {
  User? mockUser;
  AuthToken? mockToken;
  bool shouldThrowOnUnregister;

  bool registerDeviceTokenCalled = false;
  String? registeredFcmToken;
  String? registeredJwtToken;

  bool unregisterDeviceTokenCalled = false;
  String? unregisteredFcmToken;
  String? unregisteredJwtToken;

  MockAuthService({
    this.mockUser,
    this.mockToken,
    this.shouldThrowOnUnregister = false,
  });

  @override
  Future<User> register({
    required String fullName,
    required String email,
    required String phoneNumber,
    required String password,
  }) async {
    return mockUser ??
        User(
          id: 'mock-uuid',
          email: email,
          fullName: fullName,
          phoneNumber: phoneNumber,
          isActive: true,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
  }

  @override
  Future<AuthToken> login({
    required String email,
    required String password,
  }) async {
    return mockToken ?? const AuthToken(accessToken: 'mock-token');
  }

  @override
  Future<User> getCurrentUser(String token) async {
    return mockUser ??
        User(
          id: 'mock-uuid',
          email: 'alice@safecircle.app',
          fullName: 'Alice Test',
          phoneNumber: '+12025550101',
          isActive: true,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
  }

  @override
  Future<Map<String, dynamic>> registerDeviceToken({
    required String fcmToken,
    required String jwtToken,
    String platform = 'android',
  }) async {
    registerDeviceTokenCalled = true;
    registeredFcmToken = fcmToken;
    registeredJwtToken = jwtToken;
    return {
      'id': 'mock-device-uuid',
      'platform': platform,
      'is_active': true,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  @override
  Future<Map<String, dynamic>> unregisterDeviceToken({
    required String fcmToken,
    required String jwtToken,
  }) async {
    unregisterDeviceTokenCalled = true;
    unregisteredFcmToken = fcmToken;
    unregisteredJwtToken = jwtToken;
    if (shouldThrowOnUnregister) {
      throw const ApiException('Network error during unregister');
    }
    return {
      'status': 'success',
      'message': 'Device token unregistered successfully.',
    };
  }
}

void main() {
  testWidgets('SafeCircle app renders LoginScreen when not authenticated',
      (WidgetTester tester) async {
    final tokenStorage = InMemoryTokenStorage();
    final authService = MockAuthService();

    await tester.pumpWidget(
      SafeCircleApp(
        authService: authService,
        tokenStorage: tokenStorage,
      ),
    );

    await tester.pumpAndSettle();

    // Verify app title and branding
    expect(find.text('SafeCircle'), findsWidgets);
    expect(find.text('Your personal safety companion'), findsOneWidget);

    // Verify Login Screen form elements
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Email Address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Sign Up'), findsOneWidget);
  });

  testWidgets(
      'HomeScreen displays authenticated user greeting and opens LocationScreen',
      (WidgetTester tester) async {
    final user = User(
      id: 'uuid-1234',
      email: 'jane@safecircle.app',
      fullName: 'Jane Doe',
      phoneNumber: '+12025550101',
      isActive: true,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final tokenStorage = InMemoryTokenStorage('active-token');
    final authService = MockAuthService(mockUser: user);

    await tester.pumpWidget(
      SafeCircleApp(
        authService: authService,
        tokenStorage: tokenStorage,
      ),
    );

    await tester.pumpAndSettle();

    // Verify redesigned HomeScreen greeting, status, and Quick Actions
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.textContaining('Jane'), findsOneWidget);
    expect(find.text('PROTECTED'), findsOneWidget);
    expect(find.text('My Location'), findsOneWidget);

    // Navigate to My Location screen via quick action
    await tester.ensureVisible(find.text('My Location'));
    await tester.tap(find.text('My Location'));
    await tester.pumpAndSettle();

    expect(find.byType(LocationScreen), findsOneWidget);
    expect(find.byType(LocationCard), findsOneWidget);
    expect(find.text('SafeCircle Location'), findsOneWidget);
  });

  testWidgets('Logging in registers device token with backend asynchronously',
      (WidgetTester tester) async {
    final tokenStorage = InMemoryTokenStorage();
    final authService = MockAuthService();
    final notificationService =
        NotificationService(initialToken: 'mock-fcm-token-123');

    await tester.pumpWidget(
      SafeCircleApp(
        authService: authService,
        tokenStorage: tokenStorage,
        notificationService: notificationService,
      ),
    );
    await tester.pumpAndSettle();

    // Enter credentials
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Email Address'), 'alice@example.com');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), 'password123');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    // Verify token was stored and device token registered
    expect(await tokenStorage.getToken(), 'mock-token');
    expect(authService.registerDeviceTokenCalled, isTrue);
    expect(authService.registeredFcmToken, 'mock-fcm-token-123');
    expect(authService.registeredJwtToken, 'mock-token');
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('Logout calls unregisterDeviceToken and safely clears JWT',
      (WidgetTester tester) async {
    final user = User(
      id: 'uuid-1234',
      email: 'jane@safecircle.app',
      fullName: 'Jane Doe',
      phoneNumber: '+12025550101',
      isActive: true,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final tokenStorage = InMemoryTokenStorage('active-jwt-token');
    final authService = MockAuthService(mockUser: user);
    final notificationService =
        NotificationService(initialToken: 'mock-fcm-token-456');

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          user: user,
          authService: authService,
          tokenStorage: tokenStorage,
          notificationService: notificationService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open ProfileScreen via top-right Profile button, then tap Log Out
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);

    final logoutBtn = find.text('Log Out');
    await tester.ensureVisible(logoutBtn);
    await tester.tap(logoutBtn);
    await tester.pumpAndSettle();

    // Confirm logout dialog
    await tester.tap(find.widgetWithText(FilledButton, 'Log Out'));
    await tester.pumpAndSettle();

    // Verify unregister called with token and JWT cleared
    expect(authService.unregisterDeviceTokenCalled, isTrue);
    expect(authService.unregisteredFcmToken, 'mock-fcm-token-456');
    expect(authService.unregisteredJwtToken, 'active-jwt-token');
    expect(await tokenStorage.getToken(), isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Logout safely completes even if unregisterDeviceToken fails',
      (WidgetTester tester) async {
    final user = User(
      id: 'uuid-1234',
      email: 'jane@safecircle.app',
      fullName: 'Jane Doe',
      phoneNumber: '+12025550101',
      isActive: true,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final tokenStorage = InMemoryTokenStorage('active-jwt-token');
    final authService =
        MockAuthService(mockUser: user, shouldThrowOnUnregister: true);
    final notificationService =
        NotificationService(initialToken: 'mock-fcm-token-fail');

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          user: user,
          authService: authService,
          tokenStorage: tokenStorage,
          notificationService: notificationService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open ProfileScreen via top-right Profile button, then tap Log Out
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);

    final logoutBtn = find.text('Log Out');
    await tester.ensureVisible(logoutBtn);
    await tester.tap(logoutBtn);
    await tester.pumpAndSettle();

    // Confirm logout dialog
    await tester.tap(find.widgetWithText(FilledButton, 'Log Out'));
    await tester.pumpAndSettle();

    // Verify unregister was attempted and JWT was STILL cleared
    expect(authService.unregisterDeviceTokenCalled, isTrue);
    expect(await tokenStorage.getToken(), isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
