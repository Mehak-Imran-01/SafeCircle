import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Callback invoked when a user taps an SOS emergency notification.
typedef EmergencyNotificationHandler = void Function(Map<String, dynamic> data);

/// Callback invoked when a notification arrives while the app is in the foreground.
typedef ForegroundMessageHandler = void Function(RemoteMessage message);

/// Service responsible for managing Firebase Cloud Messaging (FCM)
/// notification permissions, device registration tokens, and token refresh.
class NotificationService {
  final FirebaseMessaging? messaging;
  String? _cachedToken;
  StreamSubscription<String>? _refreshSubscription;
  StreamSubscription<RemoteMessage>? _onMessageSubscription;
  StreamSubscription<RemoteMessage>? _onMessageOpenedAppSubscription;
  final Set<String> _processedMessageIds = {};

  NotificationService({
    this.messaging,
    String? initialToken,
  }) : _cachedToken = initialToken;

  /// Safe accessor for [FirebaseMessaging.instance] to avoid uncaught exceptions
  /// in test environments where Firebase Core has not been initialized.
  FirebaseMessaging? get _safeMessaging {
    if (messaging != null) return messaging;
    try {
      return FirebaseMessaging.instance;
    } catch (e) {
      debugPrint('[FCM] FirebaseMessaging instance is unavailable: $e');
      return null;
    }
  }

  /// Cached FCM registration token, if already retrieved in this session.
  String? get cachedToken => _cachedToken;

  /// Requests notification permission (if not already determined)
  /// and retrieves the FCM device registration token.
  ///
  /// Logs the token via [debugPrint] for development and testing.
  /// Handles permission denial, unavailable tokens, and Firebase errors gracefully.
  Future<String?> initialize() async {
    final messaging = _safeMessaging;
    if (messaging == null) return null;

    try {
      // 1. Check current authorization status to avoid repeated prompts
      var settings = await messaging.getNotificationSettings();

      // Only prompt if permission has not yet been requested or determined
      if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        settings = await messaging.requestPermission(
          alert: true,
          announcement: false,
          badge: true,
          carPlay: false,
          criticalAlert: false,
          provisional: false,
          sound: true,
        );
      }

      // 2. If authorized or provisional, retrieve the device registration token
      if (settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional) {
        // ignore: deprecated_member_use
        final token = await messaging.getToken();

        if (token != null && token.isNotEmpty) {
          _cachedToken = token;
          debugPrint('====================================================');
          debugPrint('[FCM] Device Registration Token:');
          debugPrint(token);
          debugPrint('====================================================');
          return token;
        } else {
          debugPrint('[FCM] Device registration token is currently unavailable.');
        }
      } else if (settings.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint(
          '[FCM] Notification permission was denied by the user. Notifications will be disabled.',
        );
      } else {
        debugPrint(
          '[FCM] Notification permission status: ${settings.authorizationStatus}.',
        );
      }
    } catch (error, stackTrace) {
      debugPrint('[FCM] Failed to initialize Firebase Messaging: $error');
      debugPrint('$stackTrace');
    }

    return null;
  }

  /// Retrieves the FCM registration token.
  ///
  /// Returns the cached token if available; otherwise attempts to fetch
  /// a new token from Firebase Messaging.
  Future<String?> getToken() async {
    if (_cachedToken != null && _cachedToken!.isNotEmpty) {
      return _cachedToken;
    }

    final messaging = _safeMessaging;
    if (messaging == null) return null;

    try {
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _cachedToken = token;
      }
      return token;
    } catch (error) {
      debugPrint('[FCM] Error retrieving token: $error');
      return null;
    }
  }

  /// Subscribes to token refresh events from Firebase Messaging.
  ///
  /// Cancels any previous subscription to avoid duplicate listeners and memory leaks.
  /// Calls [onRefresh] whenever a new token is generated.
  void setupTokenRefreshListener(Future<void> Function(String newToken) onRefresh) {
    final messaging = _safeMessaging;
    if (messaging == null) return;

    try {
      _refreshSubscription?.cancel();
      // ignore: deprecated_member_use
      _refreshSubscription = messaging.onTokenRefresh.listen(
        (token) async {
          _cachedToken = token;
          debugPrint('[FCM] Token refreshed: $token');
          await onRefresh(token);
        },
        onError: (error) {
          debugPrint('[FCM] Token refresh stream error: $error');
        },
      );
    } catch (error) {
      debugPrint('[FCM] Failed to subscribe to onTokenRefresh: $error');
    }
  }

  /// Configures Firebase Messaging listeners for foreground notifications,
  /// background notification taps, and app-launch from terminated state.
  ///
  /// Extracts the payload and invokes [onEmergencyNotification] for SOS alerts
  /// or [onJourneyNotification] for Safe Journey alerts when tapped.
  Future<void> setupMessageHandlers({
    required EmergencyNotificationHandler onEmergencyNotification,
    EmergencyNotificationHandler? onJourneyNotification,
    ForegroundMessageHandler? onForegroundMessage,
  }) async {
    final messaging = _safeMessaging;
    if (messaging == null) return;

    try {
      // 1. Terminated state: handle app opened directly from a notification tap
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        debugPrint('[FCM] App launched from terminated state via notification.');
        _handleMessageAction(
          initialMessage,
          onEmergencyNotification,
          onJourneyNotification: onJourneyNotification,
        );
      }

      // 2. Background state: listen for notification tap events
      _onMessageOpenedAppSubscription?.cancel();
      _onMessageOpenedAppSubscription =
          FirebaseMessaging.onMessageOpenedApp.listen(
        (RemoteMessage message) {
          debugPrint('[FCM] Notification tapped while app in background.');
          _handleMessageAction(
            message,
            onEmergencyNotification,
            onJourneyNotification: onJourneyNotification,
          );
        },
        onError: (error) {
          debugPrint('[FCM] onMessageOpenedApp stream error: $error');
        },
      );

      // 3. Foreground state: listen for incoming push notifications while app is active
      _onMessageSubscription?.cancel();
      _onMessageSubscription = FirebaseMessaging.onMessage.listen(
        (RemoteMessage message) {
          debugPrint('[FCM] Received notification in foreground: ${message.notification?.title}');
          if (onForegroundMessage != null) {
            onForegroundMessage(message);
          }
        },
        onError: (error) {
          debugPrint('[FCM] onMessage stream error: $error');
        },
      );
    } catch (error) {
      debugPrint('[FCM] Failed to setup message handlers: $error');
    }
  }

  /// Test hook to exercise notification tap payload handling and deduplication.
  @visibleForTesting
  void handleMessageForTesting(
    RemoteMessage message,
    EmergencyNotificationHandler onEmergencyNotification, {
    EmergencyNotificationHandler? onJourneyNotification,
  }) {
    _handleMessageAction(
      message,
      onEmergencyNotification,
      onJourneyNotification: onJourneyNotification,
    );
  }

  /// Processes notification payload and invokes the appropriate handler if
  /// the message contains an SOS emergency or Safe Journey event.
  /// Deduplicates duplicate taps by [RemoteMessage.messageId].
  void _handleMessageAction(
    RemoteMessage message,
    EmergencyNotificationHandler onEmergencyNotification, {
    EmergencyNotificationHandler? onJourneyNotification,
  }) {
    final messageId = message.messageId;
    if (messageId != null && _processedMessageIds.contains(messageId)) {
      debugPrint('[FCM] Skipping already processed message ID: $messageId');
      return;
    }
    if (messageId != null) {
      _processedMessageIds.add(messageId);
    }

    final data = message.data;
    debugPrint('[FCM] Processing notification payload data: $data');

    final emergencyId = data['emergency_id']?.toString();
    final journeyId = data['journey_id']?.toString();
    final eventType = data['event_type']?.toString();

    if (emergencyId != null && emergencyId.isNotEmpty) {
      debugPrint('[FCM] SOS emergency notification tap detected: id=$emergencyId');
      onEmergencyNotification(data);
    } else if (eventType == 'sos_emergency') {
      debugPrint('[FCM] SOS emergency event detected in notification data');
      onEmergencyNotification(data);
    } else if ((journeyId != null && journeyId.isNotEmpty) ||
        (eventType != null && eventType.startsWith('journey_'))) {
      debugPrint('[FCM] Safe Journey notification tap detected: id=$journeyId');
      onJourneyNotification?.call(data);
    }
  }

  /// Disposes of active resources, such as token refresh stream subscriptions.
  void dispose() {
    _refreshSubscription?.cancel();
    _refreshSubscription = null;
    _onMessageSubscription?.cancel();
    _onMessageSubscription = null;
    _onMessageOpenedAppSubscription?.cancel();
    _onMessageOpenedAppSubscription = null;
  }
}
