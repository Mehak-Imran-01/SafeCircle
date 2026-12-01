import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'models/user.dart';
import 'screens/emergency_details_screen.dart';
import 'screens/home_screen.dart';
import 'screens/journey_details_screen.dart';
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
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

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
    _setupNotificationHandlers();
    _checkInitialAuth();
  }

  @override
  void dispose() {
    _notificationService.dispose();
    super.dispose();
  }

  /// Configures push notification listeners for background taps, app launches, and foreground alerts.
  void _setupNotificationHandlers() {
    _notificationService.setupMessageHandlers(
      onEmergencyNotification: _handleEmergencyNotification,
      onJourneyNotification: _handleJourneyNotification,
      onForegroundMessage: _handleForegroundNotification,
    );
  }

  /// Navigates to [JourneyDetailsScreen] when a Safe Journey notification is tapped.
  void _handleJourneyNotification(Map<String, dynamic> data) {
    final journeyId = data['journey_id']?.toString();
    if (journeyId == null || journeyId.isEmpty) {
      debugPrint('[FCM] Received journey notification without journey_id');
      return;
    }

    final senderName = data['sender_name']?.toString();
    final destination = data['destination']?.toString();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => JourneyDetailsScreen(
            journeyId: journeyId,
            initialSenderName: senderName,
            initialDestination: destination,
            tokenStorage: _tokenStorage,
          ),
        ),
      );
    });
  }

  /// Navigates to [EmergencyDetailsScreen] when an SOS alert notification is tapped.
  void _handleEmergencyNotification(Map<String, dynamic> data) {
    final emergencyId = data['emergency_id']?.toString();
    if (emergencyId == null || emergencyId.isEmpty) {
      debugPrint('[FCM] Received notification data without emergency_id');
      return;
    }

    final senderName = data['sender_name']?.toString();
    final latStr = data['latitude']?.toString();
    final lonStr = data['longitude']?.toString();
    final lat = latStr != null ? double.tryParse(latStr) : null;
    final lon = lonStr != null ? double.tryParse(lonStr) : null;

    debugPrint('[FCM] Navigating to EmergencyDetailsScreen for id=$emergencyId');

    // Use addPostFrameCallback to ensure Navigator state is ready
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => EmergencyDetailsScreen(
            emergencyId: emergencyId,
            initialSenderName: senderName,
            initialLatitude: lat,
            initialLongitude: lon,
            tokenStorage: _tokenStorage,
          ),
        ),
      );
    });
  }

  /// Displays an in-app notification banner when an alert or cancellation arrives in the foreground.
  void _handleForegroundNotification(dynamic message) {
    final context = _navigatorKey.currentContext;
    if (context == null) return;

    final notification = message.notification;
    final title = notification?.title ?? 'SafeCircle Alert';
    final body = notification?.body ?? 'An emergency status update was received.';
    final data = message.data as Map<String, dynamic>? ?? {};
    final eventType = data['event_type']?.toString();
    final isJourneyEvent =
        (data['journey_id']?.toString().isNotEmpty ?? false) ||
            (eventType != null && eventType.startsWith('journey_'));
    final isCancelled = eventType == 'emergency_cancelled';
    final isJourneyOverdue = eventType == 'journey_overdue';
    final isJourneyCompleted = eventType == 'journey_completed';
    final isJourneyCancelled = eventType == 'journey_cancelled';

    Color bannerColor = Colors.red.shade900;
    IconData bannerIcon = Icons.warning_amber_rounded;
    if (isJourneyEvent) {
      if (isJourneyOverdue) {
        bannerColor = Colors.red.shade900;
        bannerIcon = Icons.warning_amber_rounded;
      } else if (isJourneyCompleted) {
        bannerColor = Colors.teal.shade800;
        bannerIcon = Icons.check_circle_outline;
      } else if (isJourneyCancelled) {
        bannerColor = Colors.blueGrey.shade700;
        bannerIcon = Icons.cancel_outlined;
      } else {
        bannerColor = Colors.deepPurple.shade700;
        bannerIcon = Icons.directions_walk;
      }
    } else if (isCancelled) {
      bannerColor = Colors.teal.shade800;
      bannerIcon = Icons.check_circle_outline;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: bannerColor,
        duration: const Duration(seconds: 8),
        behavior: SnackBarBehavior.floating,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  bannerIcon,
                  color: Colors.white,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              body,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
        action: SnackBarAction(
          label: isJourneyEvent || isCancelled ? 'VIEW' : 'VIEW ALERT',
          textColor:
              isJourneyEvent || isCancelled ? Colors.white : Colors.amberAccent,
          onPressed: () {
            if (isJourneyEvent) {
              _handleJourneyNotification(data);
            } else {
              _handleEmergencyNotification(data);
            }
          },
        ),
      ),
    );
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
      navigatorKey: _navigatorKey,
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
