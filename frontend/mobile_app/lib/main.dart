import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'models/user.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/notification_service.dart';
import 'services/token_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final notificationService = NotificationService();
  bool firebaseReady = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseReady = true;
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'firebase_core',
        context: ErrorDescription('during Firebase.initializeApp'),
      ),
    );
    debugPrint('Firebase Core initialization error: $error');
  }

  if (firebaseReady) {
    // Asynchronously initialize FCM and retrieve device registration token
    notificationService.initialize();
  }

  runApp(SafeCircleApp(notificationService: notificationService));
}

/// Root widget of the SafeCircle mobile application.
class SafeCircleApp extends StatefulWidget {
  final AuthService? authService;
  final TokenStorage? tokenStorage;
  final NotificationService? notificationService;

  const SafeCircleApp({
    super.key,
    this.authService,
    this.tokenStorage,
    this.notificationService,
  });

  @override
  State<SafeCircleApp> createState() => _SafeCircleAppState();
}

class _SafeCircleAppState extends State<SafeCircleApp> {
  late final AuthService _authService;
  late final TokenStorage _tokenStorage;
  late final NotificationService _notificationService;

  User? _initialUser;
  bool _isCheckingAuth = true;

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _tokenStorage = widget.tokenStorage ?? const TokenStorage();
    _notificationService = widget.notificationService ?? NotificationService();
    _setupTokenRefresh();
    _checkInitialAuth();
  }

  @override
  void dispose() {
    _notificationService.dispose();
    super.dispose();
  }

  /// Sets up a listener for FCM token refreshes.
  /// When a new token is generated, register it with the backend if the user is authenticated.
  void _setupTokenRefresh() {
    _notificationService.setupTokenRefreshListener((newToken) async {
      try {
        final jwt = await _tokenStorage.getToken();
        if (jwt != null && jwt.isNotEmpty) {
          debugPrint('[FCM] Token refreshed, registering new token with backend...');
          await _authService.registerDeviceToken(
            fcmToken: newToken,
            jwtToken: jwt,
          );
          debugPrint('[FCM] Successfully registered refreshed token with backend.');
        }
      } catch (error) {
        debugPrint('[FCM] Failed to register refreshed token with backend: $error');
      }
    });
  }

  Future<void> _checkInitialAuth() async {
    try {
      final token = await _tokenStorage.getToken();
      if (token != null && token.isNotEmpty) {
        final user = await _authService.getCurrentUser(token);
        if (mounted) {
          setState(() {
            _initialUser = user;
            _isCheckingAuth = false;
          });
          // Asynchronously register the device token on startup
          _registerStartupDeviceToken(token);
          return;
        }
      }
    } catch (_) {
      // Token is invalid, expired, or server unreachable
      await _tokenStorage.deleteToken();
    }

    if (mounted) {
      setState(() {
        _initialUser = null;
        _isCheckingAuth = false;
      });
    }
  }

  void _registerStartupDeviceToken(String jwt) async {
    try {
      final fcmToken = await _notificationService.getToken();
      if (fcmToken != null && fcmToken.isNotEmpty) {
        await _authService.registerDeviceToken(
          fcmToken: fcmToken,
          jwtToken: jwt,
        );
        debugPrint('[FCM] Startup device token registered with backend.');
      }
    } catch (error) {
      debugPrint('[FCM] Note: Startup device token registration deferred: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SafeCircle',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7B2D8B),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: _isCheckingAuth
          ? const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            )
          : _initialUser != null
              ? HomeScreen(
                  user: _initialUser!,
                  authService: _authService,
                  tokenStorage: _tokenStorage,
                  notificationService: _notificationService,
                )
              : LoginScreen(
                  authService: _authService,
                  tokenStorage: _tokenStorage,
                  notificationService: _notificationService,
                ),
    );
  }
}
