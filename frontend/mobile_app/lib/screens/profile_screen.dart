import 'package:flutter/material.dart';

import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/token_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/journey_status_banner.dart';
import 'login_screen.dart';

/// Dedicated user profile and settings screen opened from the Home avatar.
class ProfileScreen extends StatefulWidget {
  final User user;
  final AuthService authService;
  final TokenStorage tokenStorage;
  final NotificationService? notificationService;
  final LocationService locationService;
  final VoidCallback? onOpenLocation;

  const ProfileScreen({
    super.key,
    required this.user,
    required this.authService,
    required this.tokenStorage,
    this.notificationService,
    this.locationService = const LocationService(),
    this.onOpenLocation,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isLoggingOut = false;

  Future<void> _handleLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log Out'),
        content: const Text(
          'Are you sure you want to log out of SafeCircle? '
          'You will stop receiving emergency push alerts on this device until you sign back in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Stay Signed In'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SafeCircleTheme.sosCrimson,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isLoggingOut = true);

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

    if (!mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = widget.user;
    final initial =
        user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'U';
    final hasPushToken =
        (widget.notificationService?.cachedToken?.isNotEmpty ?? false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile & Settings'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Profile Header Card
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: SafeCircleTheme.cardBorder),
                  boxShadow: [
                    BoxShadow(
                      color: SafeCircleTheme.deepPlum.withAlpha(12),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 38,
                      backgroundColor: SafeCircleTheme.softBlush,
                      child: Text(
                        initial,
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: SafeCircleTheme.deepPlum,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      user.fullName,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: SafeCircleTheme.darkText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.email,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: SafeCircleTheme.mutedGrey,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: SafeCircleTheme.safeTeal.withAlpha(24),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            user.isActive
                                ? Icons.verified_user_outlined
                                : Icons.pause_circle_outline,
                            size: 15,
                            color: SafeCircleTheme.safeTeal,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            user.isActive ? 'Active Account' : 'Inactive Account',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: SafeCircleTheme.safeTeal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Account Details Card
              Text(
                'Personal Information',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: SafeCircleTheme.mutedGrey,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    _infoTile(
                      icon: Icons.person_outline,
                      label: 'Full Name',
                      value: user.fullName,
                    ),
                    const Divider(height: 1, indent: 56),
                    _infoTile(
                      icon: Icons.email_outlined,
                      label: 'Email Address',
                      value: user.email,
                    ),
                    const Divider(height: 1, indent: 56),
                    _infoTile(
                      icon: Icons.phone_outlined,
                      label: 'Phone Number',
                      value: user.phoneNumber,
                    ),
                    const Divider(height: 1, indent: 56),
                    _infoTile(
                      icon: Icons.calendar_today_outlined,
                      label: 'Member Since',
                      value: formatJourneyDateTime(user.createdAt).split(' ').first,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Settings & Permissions Section
              Text(
                'Safety & App Settings',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: SafeCircleTheme.mutedGrey,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.notifications_active_outlined,
                        color: SafeCircleTheme.deepPlum,
                      ),
                      title: const Text(
                        'Push Alert Notifications',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        hasPushToken
                            ? 'Firebase device token registered for SOS & Journey alerts'
                            : 'Check system notification settings for this device',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: Icon(
                        hasPushToken ? Icons.check_circle : Icons.settings_outlined,
                        color: hasPushToken
                            ? SafeCircleTheme.safeTeal
                            : SafeCircleTheme.mutedGrey,
                        size: 20,
                      ),
                      onTap: () => widget.locationService.openAppSettings(),
                    ),
                    const Divider(height: 1, indent: 56),
                    ListTile(
                      leading: const Icon(
                        Icons.location_on_outlined,
                        color: SafeCircleTheme.deepPlum,
                      ),
                      title: const Text(
                        'Location Permissions',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Manage GPS access for SOS & Safe Journey sharing',
                        style: TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => widget.locationService.openAppSettings(),
                    ),
                    if (widget.onOpenLocation != null) ...[
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(
                          Icons.my_location,
                          color: SafeCircleTheme.rosePink,
                        ),
                        title: const Text(
                          'Test Current GPS Location',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onOpenLocation!();
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 28),

              // Logout Button
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _isLoggingOut ? null : _handleLogout,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: SafeCircleTheme.sosCrimson,
                    side: BorderSide(
                      color: SafeCircleTheme.sosCrimson.withAlpha(110),
                      width: 1.5,
                    ),
                  ),
                  icon: _isLoggingOut
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.logout),
                  label: Text(
                    _isLoggingOut ? 'Signing Out...' : 'Log Out',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return ListTile(
      leading: Icon(icon, color: SafeCircleTheme.deepPlum),
      title: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          color: SafeCircleTheme.mutedGrey,
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        value,
        style: const TextStyle(
          fontSize: 15,
          color: SafeCircleTheme.darkText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
