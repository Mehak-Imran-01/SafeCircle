import 'package:flutter/material.dart';

import '../models/emergency.dart';
import '../models/journey.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/contacts_service.dart';
import '../services/emergency_service.dart';
import '../services/journey_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/token_storage.dart';
import '../widgets/journey_status_banner.dart';
import '../widgets/location_card.dart';
import '../widgets/sos_button.dart';
import '../widgets/trusted_contacts_card.dart';
import 'login_screen.dart';
import 'safe_journey_screen.dart';

/// Main screen displaying user profile, active SOS controls,
/// trusted contacts management, and real-time GPS location.
class HomeScreen extends StatefulWidget {
  final User user;
  final AuthService authService;
  final TokenStorage tokenStorage;
  final NotificationService? notificationService;
  final LocationService? locationService;
  final ContactsService? contactsService;
  final EmergencyService? emergencyService;
  final JourneyService? journeyService;

  const HomeScreen({
    super.key,
    required this.user,
    required this.authService,
    required this.tokenStorage,
    this.notificationService,
    this.locationService,
    this.contactsService,
    this.emergencyService,
    this.journeyService,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final LocationService _locationService;
  late final ContactsService _contactsService;
  late final EmergencyService _emergencyService;
  late final JourneyService _journeyService;

  Emergency? _activeEmergency;
  Journey? _activeJourney;
  bool _isCheckingEmergency = false;

  @override
  void initState() {
    super.initState();
    _locationService = widget.locationService ?? const LocationService();
    _contactsService = widget.contactsService ??
        ContactsService(baseUrl: widget.authService.baseUrl);
    _emergencyService = widget.emergencyService ??
        EmergencyService(baseUrl: widget.authService.baseUrl);
    _journeyService = widget.journeyService ??
        JourneyService(baseUrl: widget.authService.baseUrl);

    _checkActiveEmergency();
    _checkActiveJourney();
  }

  /// Checks if the user currently has an active or overdue Safe Journey.
  Future<void> _checkActiveJourney() async {
    try {
      final token = await widget.tokenStorage.getToken();
      if (token != null && token.isNotEmpty) {
        final active = await _journeyService.getActiveJourney(token);
        if (mounted) {
          setState(() {
            _activeJourney = active;
          });
        }
      }
    } catch (e) {
      debugPrint('[Journey] Note: Active journey check returned: $e');
    }
  }

  /// Checks if the user already has an active emergency upon opening the home screen.
  Future<void> _checkActiveEmergency() async {
    setState(() => _isCheckingEmergency = true);
    try {
      final token = await widget.tokenStorage.getToken();
      if (token != null && token.isNotEmpty) {
        final active = await _emergencyService.getActiveEmergency(token);
        if (mounted) {
          setState(() {
            _activeEmergency = active;
          });
        }
      }
    } catch (e) {
      debugPrint('[Emergency] Note: Active emergency check returned: $e');
    } finally {
      if (mounted) {
        setState(() => _isCheckingEmergency = false);
      }
    }
  }

  Future<void> _handleLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log Out'),
        content: const Text('Are you sure you want to log out of SafeCircle?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      // Attempt to unregister device token before clearing JWT
      try {
        final jwt = await widget.tokenStorage.getToken();
        final fcmToken = await widget.notificationService?.getToken();
        if (jwt != null && fcmToken != null && fcmToken.isNotEmpty) {
          debugPrint('[FCM] Unregistering device token on logout...');
          await widget.authService
              .unregisterDeviceToken(fcmToken: fcmToken, jwtToken: jwt)
              .timeout(const Duration(seconds: 4));
          debugPrint('[FCM] Device token unregistered successfully on logout.');
        }
      } catch (e) {
        debugPrint('[FCM] Note: Device token unregistration skipped or failed: $e');
      } finally {
        await widget.tokenStorage.deleteToken();
      }

      if (!context.mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => LoginScreen(
            authService: widget.authService,
            tokenStorage: widget.tokenStorage,
            notificationService: widget.notificationService,
          ),
        ),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        title: const Text('SafeCircle'),
        centerTitle: true,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Log Out',
            onPressed: () => _handleLogout(context),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await _checkActiveEmergency();
            await _checkActiveJourney();
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Authenticated User Welcome Card
                Card(
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                        color: colorScheme.outlineVariant.withAlpha(80)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: colorScheme.primaryContainer,
                          child: Text(
                            widget.user.fullName.isNotEmpty
                                ? widget.user.fullName[0].toUpperCase()
                                : 'U',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Welcome, ${widget.user.fullName}!',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.user.email,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                widget.user.phoneNumber,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Status badge (Safe / Emergency Active)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: _activeEmergency != null
                                ? Colors.red.shade100
                                : Colors.green.shade100,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _activeEmergency != null
                                    ? Icons.warning_amber
                                    : Icons.shield,
                                size: 14,
                                color: _activeEmergency != null
                                    ? Colors.red.shade800
                                    : Colors.green.shade800,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _activeEmergency != null ? 'ALERT' : 'PROTECTED',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _activeEmergency != null
                                      ? Colors.red.shade800
                                      : Colors.green.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // SOS Button / Active Emergency Banner
                if (_isCheckingEmergency)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: CircularProgressIndicator(),
                  )
                else
                  SosButton(
                    activeEmergency: _activeEmergency,
                    emergencyService: _emergencyService,
                    locationService: _locationService,
                    tokenStorage: widget.tokenStorage,
                    onEmergencyChanged: (emergency) {
                      setState(() {
                        _activeEmergency = emergency;
                      });
                    },
                  ),
                const SizedBox(height: 24),

                // Trusted Contacts Section
                TrustedContactsCard(
                  contactsService: _contactsService,
                  tokenStorage: widget.tokenStorage,
                ),
                const SizedBox(height: 20),

                // Safe Journey Card
                _buildSafeJourneyCard(context, theme, colorScheme),
                const SizedBox(height: 20),

                // GPS Live Location Card
                LocationCard(
                  locationService: _locationService,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSafeJourneyCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final active = _activeJourney;
    final hasOngoing = active != null && active.isOngoing;
    final isOverdue = active?.isOverdue == true;

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isOverdue
              ? Colors.red.shade300
              : colorScheme.outlineVariant.withAlpha(80),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SafeJourneyScreen(
                journeyService: _journeyService,
                locationService: _locationService,
                tokenStorage: widget.tokenStorage,
                initialActiveJourney: active,
              ),
            ),
          );
          await _checkActiveJourney();
        },
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: isOverdue
                    ? Colors.red.shade100
                    : colorScheme.primaryContainer,
                child: Icon(
                  isOverdue ? Icons.warning_amber_rounded : Icons.directions_walk,
                  color: isOverdue
                      ? Colors.red.shade900
                      : colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Safe Journey',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasOngoing
                          ? '${active.destination} • ETA ${formatJourneyDateTime(active.expectedArrivalTime)}'
                          : 'Share your destination & ETA with trusted contacts',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isOverdue
                            ? Colors.red.shade800
                            : colorScheme.onSurfaceVariant,
                        fontWeight:
                            isOverdue ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasOngoing) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isOverdue
                        ? Colors.red.shade100
                        : Colors.deepPurple.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    active.status.toBackendString(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isOverdue
                          ? Colors.red.shade900
                          : Colors.deepPurple,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
