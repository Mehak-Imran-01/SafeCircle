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
import '../theme/app_theme.dart';
import '../widgets/journey_status_banner.dart';
import '../widgets/quick_action_card.dart';
import '../widgets/sos_button.dart';
import 'activity_screen.dart';
import 'location_screen.dart';
import 'profile_screen.dart';
import 'safe_journey_screen.dart';
import 'trusted_contacts_screen.dart';

/// Authenticated root navigation shell featuring a persistent 4-tab bottom
/// navigation bar (Home, Journey, Contacts, Activity) and top-right Profile access.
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

  int _currentTabIndex = 0;
  Emergency? _activeEmergency;
  Journey? _activeJourney;
  int? _contactsCount;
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

    _refreshSafetySummary();
  }

  Future<void> _refreshSafetySummary() async {
    await Future.wait([
      _checkActiveEmergency(),
      _checkActiveJourney(),
    ]);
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

  void _selectTab(int index) {
    if (_currentTabIndex == index) return;
    setState(() => _currentTabIndex = index);
  }

  void _openLocationScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LocationScreen(locationService: _locationService),
      ),
    );
  }

  void _openProfileScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          user: widget.user,
          authService: widget.authService,
          tokenStorage: widget.tokenStorage,
          notificationService: widget.notificationService,
          locationService: _locationService,
          onOpenLocation: _openLocationScreen,
        ),
      ),
    );
  }

  String _timeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentTabIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentTabIndex != 0) {
          setState(() => _currentTabIndex = 0);
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: _currentTabIndex,
          children: [
            _buildHomeTab(context),
            SafeJourneyScreen(
              journeyService: _journeyService,
              locationService: _locationService,
              tokenStorage: widget.tokenStorage,
              initialActiveJourney: _activeJourney,
              embedded: true,
              onActiveJourneyChanged: (journey) {
                if (mounted) setState(() => _activeJourney = journey);
              },
            ),
            TrustedContactsScreen(
              contactsService: _contactsService,
              tokenStorage: widget.tokenStorage,
              embedded: true,
              onContactsCountChanged: (count) {
                if (mounted) setState(() => _contactsCount = count);
              },
            ),
            ActivityScreen(
              emergencyService: _emergencyService,
              journeyService: _journeyService,
              tokenStorage: widget.tokenStorage,
              embedded: true,
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentTabIndex,
          onDestinationSelected: _selectTab,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.directions_walk_outlined),
              selectedIcon: Icon(Icons.directions_walk_rounded),
              label: 'Journey',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people_rounded),
              label: 'Contacts',
            ),
            NavigationDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history_rounded),
              label: 'Activity',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeTab(BuildContext context) {
    final theme = Theme.of(context);
    final firstName = widget.user.fullName.trim().split(RegExp(r'\s+')).first;
    final initial = widget.user.fullName.isNotEmpty
        ? widget.user.fullName[0].toUpperCase()
        : 'U';

    final hasEmergency = _activeEmergency != null;
    final hasJourney = _activeJourney != null && _activeJourney!.isOngoing;
    final journeyOverdue = _activeJourney?.isOverdue == true;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: SafeCircleTheme.softBlush,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.shield_rounded,
                color: SafeCircleTheme.deepPlum,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Text('SafeCircle'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: IconButton(
              onPressed: _openProfileScreen,
              tooltip: 'Profile',
              padding: EdgeInsets.zero,
              icon: CircleAvatar(
                radius: 19,
                backgroundColor: SafeCircleTheme.softBlush,
                child: Text(
                  initial,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: SafeCircleTheme.deepPlum,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _refreshSafetySummary,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Greeting & Status Header
                Text(
                  '${_timeGreeting()}, ${firstName.isNotEmpty ? firstName : 'Friend'}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: SafeCircleTheme.darkText,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hasEmergency
                      ? 'Emergency alert active — help is being notified.'
                      : 'You are connected to your trusted safety circle.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: hasEmergency
                        ? SafeCircleTheme.sosCrimson
                        : SafeCircleTheme.mutedGrey,
                    fontWeight:
                        hasEmergency ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
                const SizedBox(height: 14),

                // Safety & Location Status Bar
                _buildSafetyStatusBar(
                  hasEmergency: hasEmergency,
                  hasJourney: hasJourney,
                  journeyOverdue: journeyOverdue,
                ),
                const SizedBox(height: 22),

                // Prominent SOS Control Card
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 22,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: hasEmergency
                          ? SafeCircleTheme.sosCrimson.withAlpha(110)
                          : SafeCircleTheme.cardBorder,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: SafeCircleTheme.deepPlum.withAlpha(14),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Center(
                    child: _isCheckingEmergency
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: CircularProgressIndicator(),
                          )
                        : SosButton(
                            activeEmergency: _activeEmergency,
                            emergencyService: _emergencyService,
                            locationService: _locationService,
                            tokenStorage: widget.tokenStorage,
                            onEmergencyChanged: (emergency) {
                              setState(() => _activeEmergency = emergency);
                            },
                          ),
                  ),
                ),

                // Active / Overdue Journey Contextual Strip
                if (hasJourney) ...[
                  const SizedBox(height: 16),
                  _buildActiveJourneyBanner(
                    _activeJourney!,
                    journeyOverdue: journeyOverdue,
                    theme: theme,
                  ),
                ],
                const SizedBox(height: 24),

                // Quick Actions Section
                Text(
                  'Quick Actions',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: SafeCircleTheme.darkText,
                  ),
                ),
                const SizedBox(height: 12),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.18,
                  children: [
                    QuickActionCard(
                      icon: Icons.directions_walk_rounded,
                      title: 'Safe Journey',
                      subtitle: hasJourney
                          ? _activeJourney!.destination
                          : 'Share destination & ETA',
                      accentColor: journeyOverdue
                          ? SafeCircleTheme.sosCrimson
                          : SafeCircleTheme.deepPlum,
                      badgeText: hasJourney
                          ? _activeJourney!.status.toBackendString()
                          : null,
                      onTap: () => _selectTab(1),
                    ),
                    QuickActionCard(
                      icon: Icons.people_alt_rounded,
                      title: 'Trusted Contacts',
                      subtitle: 'Manage your emergency circle',
                      accentColor: SafeCircleTheme.rosePink,
                      badgeText:
                          _contactsCount != null ? '$_contactsCount' : null,
                      onTap: () => _selectTab(2),
                    ),
                    QuickActionCard(
                      icon: Icons.my_location_rounded,
                      title: 'My Location',
                      subtitle: 'Check live GPS & accuracy',
                      accentColor: SafeCircleTheme.safeTeal,
                      onTap: _openLocationScreen,
                    ),
                    QuickActionCard(
                      icon: Icons.history_rounded,
                      title: 'Emergency History',
                      subtitle: 'Alerts & journey log',
                      accentColor: SafeCircleTheme.deepPlum,
                      onTap: () => _selectTab(3),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSafetyStatusBar({
    required bool hasEmergency,
    required bool hasJourney,
    required bool journeyOverdue,
  }) {
    final Color statusColor;
    final IconData statusIcon;
    final String statusLabel;

    if (hasEmergency) {
      statusColor = SafeCircleTheme.sosCrimson;
      statusIcon = Icons.warning_amber_rounded;
      statusLabel = 'ALERT ACTIVE';
    } else if (journeyOverdue) {
      statusColor = SafeCircleTheme.sosCrimson;
      statusIcon = Icons.schedule_rounded;
      statusLabel = 'JOURNEY OVERDUE';
    } else if (hasJourney) {
      statusColor = SafeCircleTheme.deepPlum;
      statusIcon = Icons.directions_walk_rounded;
      statusLabel = 'JOURNEY MONITORED';
    } else {
      statusColor = SafeCircleTheme.safeTeal;
      statusIcon = Icons.verified_user_outlined;
      statusLabel = 'PROTECTED';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SafeCircleTheme.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: statusColor.withAlpha(24),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, size: 15, color: statusColor),
                const SizedBox(width: 5),
                Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          InkWell(
            onTap: _openLocationScreen,
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.gps_fixed,
                    size: 15,
                    color: SafeCircleTheme.deepPlum,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'GPS Ready',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: SafeCircleTheme.deepPlum,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveJourneyBanner(
    Journey journey, {
    required bool journeyOverdue,
    required ThemeData theme,
  }) {
    final accent = journeyOverdue
        ? SafeCircleTheme.sosCrimson
        : SafeCircleTheme.deepPlum;

    return Material(
      color: journeyOverdue ? Colors.red.shade50 : SafeCircleTheme.softBlush,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _selectTab(1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(
                journeyOverdue
                    ? Icons.warning_amber_rounded
                    : Icons.directions_walk_rounded,
                color: accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      journeyOverdue
                          ? 'Journey Overdue: ${journey.destination}'
                          : 'Active Journey: ${journey.destination}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ETA ${formatJourneyDateTime(journey.expectedArrivalTime)} • Tap to confirm safe arrival',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: SafeCircleTheme.darkText,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}
