import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../models/emergency.dart';
import '../services/auth_service.dart';
import '../services/emergency_service.dart';
import '../services/geocoding_service.dart';
import '../services/token_storage.dart';
import '../widgets/safe_circle_map_view.dart';
import 'emergency_map_screen.dart';

/// Screen displayed when a trusted contact or sender views an SOS alert,
/// including when tapping a push notification.
class EmergencyDetailsScreen extends StatefulWidget {
  final String emergencyId;
  final String? initialSenderName;
  final double? initialLatitude;
  final double? initialLongitude;
  final String? currentUserId;
  final EmergencyService? emergencyService;
  final TokenStorage? tokenStorage;
  final GeocodingService? geocodingService;
  final TileProvider? mapTileProvider;

  const EmergencyDetailsScreen({
    super.key,
    required this.emergencyId,
    this.initialSenderName,
    this.initialLatitude,
    this.initialLongitude,
    this.currentUserId,
    this.emergencyService,
    this.tokenStorage,
    this.geocodingService,
    this.mapTileProvider,
  });

  @override
  State<EmergencyDetailsScreen> createState() => _EmergencyDetailsScreenState();
}

class _EmergencyDetailsScreenState extends State<EmergencyDetailsScreen> {
  late final EmergencyService _emergencyService;
  late final TokenStorage _tokenStorage;
  late final GeocodingService _geocodingService;

  Emergency? _emergency;
  String? _currentUserId;
  bool _isLoading = true;
  bool _isCancelling = false;
  String? _errorMessage;
  String? _resolvedLocationName;
  bool _isResolvingLocation = false;
  double? _lastResolvedLat;
  double? _lastResolvedLon;

  @override
  void initState() {
    super.initState();
    _emergencyService = widget.emergencyService ?? EmergencyService();
    _tokenStorage = widget.tokenStorage ?? const TokenStorage();
    _geocodingService =
        widget.geocodingService ?? NominatimGeocodingService();
    _currentUserId = widget.currentUserId;
    if (isValidMapCoordinate(widget.initialLatitude, widget.initialLongitude)) {
      _resolveLocationIfNeeded(widget.initialLatitude, widget.initialLongitude);
    }
    _loadEmergencyDetails();
  }

  /// Extracts the authenticated user's ID (`sub` claim) from a JWT access token.
  String? _extractUserIdFromToken(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payloadJson = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final payload = jsonDecode(payloadJson);
      if (payload is Map<String, dynamic>) {
        final sub = payload['sub']?.toString();
        if (sub != null && sub.isNotEmpty) return sub;
      }
    } catch (_) {
      // Ignore malformed/non-JWT tokens
    }
    return null;
  }

  Future<void> _loadEmergencyDetails() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        setState(() {
          _errorMessage =
              'Authentication required. Please ensure you are logged into SafeCircle.';
          _isLoading = false;
        });
        return;
      }

      final resolvedUserId =
          widget.currentUserId ?? _extractUserIdFromToken(token);

      final details = await _emergencyService.getEmergencyDetails(
        token: token,
        emergencyId: widget.emergencyId,
      );

      if (mounted) {
        setState(() {
          _currentUserId = resolvedUserId;
          _emergency = details;
          _isLoading = false;
        });
        _resolveLocationIfNeeded(
          details.latitude,
          details.longitude,
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.message;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Failed to load emergency details. Please try again.';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleCancelEmergency() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Emergency?'),
        content: const Text(
          'Are you safe? Cancelling will deactivate this SOS alert and notify your trusted contacts that the emergency has ended.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Active'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.teal),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text("Yes, I'm Safe"),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isCancelling = true);

    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Authentication required. Please log in.');
      }

      final updated = await _emergencyService.cancelEmergency(
        token: token,
        emergencyId: widget.emergencyId,
      );

      if (!mounted) return;
      setState(() {
        _emergency = updated;
        _isCancelling = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Emergency cancelled. You are marked as safe.'),
          backgroundColor: Colors.teal,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isCancelling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: Colors.red.shade800,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCancelling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to cancel emergency: $e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    }
  }

  Future<void> _resolveLocationIfNeeded(double? latitude, double? longitude) async {
    if (!isValidMapCoordinate(latitude, longitude)) return;
    if (_lastResolvedLat == latitude && _lastResolvedLon == longitude) return;

    _lastResolvedLat = latitude;
    _lastResolvedLon = longitude;

    if (mounted) {
      setState(() {
        _isResolvingLocation = true;
      });
    }

    try {
      final address = await _geocodingService.reverseGeocode(
        latitude!,
        longitude!,
      );
      if (!mounted) return;
      setState(() {
        _resolvedLocationName = address;
        _isResolvingLocation = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isResolvingLocation = false;
      });
    }
  }

  void _openInAppMap(double? latitude, double? longitude) {
    final senderName = _emergency?.senderName ??
        widget.initialSenderName ??
        'SafeCircle Contact';
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EmergencyMapScreen(
          latitude: latitude,
          longitude: longitude,
          locationAccuracy: _emergency?.locationAccuracy,
          senderName: senderName,
          status: _emergency?.status,
          timestamp: _emergency?.createdAt,
          geocodingService: _geocodingService,
          tileProvider: widget.mapTileProvider,
        ),
      ),
    );
  }

  String _formatDateTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    final year = local.year;
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    final second = local.second.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute:$second';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final senderName =
        _emergency?.senderName ?? widget.initialSenderName ?? 'SafeCircle Contact';
    final hasInitialCoords =
        widget.initialLatitude != null && widget.initialLongitude != null;
    final latitude = _emergency?.latitude ?? widget.initialLatitude;
    final longitude = _emergency?.longitude ?? widget.initialLongitude;
    final hasValidCoords = isValidMapCoordinate(latitude, longitude);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Emergency Details'),
        backgroundColor: _emergency?.status == EmergencyStatus.cancelled
            ? null
            : colorScheme.errorContainer,
        foregroundColor: _emergency?.status == EmergencyStatus.cancelled
            ? null
            : colorScheme.onErrorContainer,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh details',
            onPressed: _isLoading ? null : _loadEmergencyDetails,
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading && _emergency == null && !hasInitialCoords
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Fetching emergency alert details...'),
                  ],
                ),
              )
            : _errorMessage != null && _emergency == null && !hasInitialCoords
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 64,
                            color: colorScheme.error,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Unable to Load Alert',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colorScheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: _loadEmergencyDetails,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Try Again'),
                          ),
                        ],
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Status Banner
                        _buildStatusBanner(context, _emergency?.status),

                        if (_errorMessage != null && hasInitialCoords)
                          Padding(
                            padding: const EdgeInsets.only(top: 12.0),
                            child: MaterialBanner(
                              padding: const EdgeInsets.all(12),
                              content: Text(
                                'Showing alert notification data. Refresh failed: $_errorMessage',
                                style: const TextStyle(fontSize: 13),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: _loadEmergencyDetails,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),

                        const SizedBox(height: 16),

                        // Sender Info Card
                        Card(
                          elevation: 1,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 24,
                                      backgroundColor: colorScheme.primaryContainer,
                                      child: Icon(
                                        Icons.person,
                                        size: 28,
                                        color: colorScheme.onPrimaryContainer,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            senderName,
                                            style: theme.textTheme.titleLarge
                                                ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _emergency?.status ==
                                                    EmergencyStatus.cancelled
                                                ? 'SOS emergency alert was cancelled'
                                                : _emergency?.status ==
                                                        EmergencyStatus.resolved
                                                    ? 'SOS emergency alert was resolved'
                                                    : 'Triggered an SOS emergency alert',
                                            style: TextStyle(
                                              color: _emergency?.status ==
                                                      EmergencyStatus.cancelled
                                                  ? Colors.grey.shade700
                                                  : _emergency?.status ==
                                                          EmergencyStatus
                                                              .resolved
                                                      ? Colors.green.shade800
                                                      : Colors.red,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (_emergency?.emergencyMessage != null &&
                                    _emergency!.emergencyMessage!.isNotEmpty) ...[
                                  const Divider(height: 24),
                                  Text(
                                    'Distress Message:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _emergency!.emergencyMessage!,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),

                        // Emergency Details Card (Timestamp & ID)
                        Card(
                          elevation: 1,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Emergency Details',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                _buildDetailRow(
                                  icon: Icons.tag,
                                  label: 'Emergency ID',
                                  value: widget.emergencyId,
                                  isMonospace: true,
                                  canCopy: true,
                                ),
                                const SizedBox(height: 10),
                                _buildDetailRow(
                                  icon: Icons.access_time,
                                  label: 'Timestamp',
                                  value: _emergency != null
                                      ? _formatDateTime(_emergency!.createdAt)
                                      : 'Just now (from alert)',
                                ),
                                if (_emergency?.updatedAt != null &&
                                    _emergency!.updatedAt !=
                                        _emergency!.createdAt) ...[
                                  const SizedBox(height: 10),
                                  _buildDetailRow(
                                    icon: Icons.update,
                                    label: 'Last Updated',
                                    value: _formatDateTime(_emergency!.updatedAt),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),

                        // Location Details Card
                        Card(
                          elevation: 1,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.location_on,
                                      color: colorScheme.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Emergency Location',
                                      style:
                                          theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (hasValidCoords) ...[
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        Icons.place_outlined,
                                        size: 18,
                                        color: colorScheme.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _isResolvingLocation
                                              ? 'Resolving emergency address...'
                                              : (_resolvedLocationName ??
                                                  'Recorded SOS location available on map'),
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_emergency?.locationAccuracy != null &&
                                      _emergency!.locationAccuracy! > 0) ...[
                                    const SizedBox(height: 10),
                                    _buildDetailRow(
                                      icon: Icons.gps_fixed,
                                      label: 'GPS Accuracy',
                                      value:
                                          '±${_emergency!.locationAccuracy!.toStringAsFixed(1)} meters',
                                    ),
                                  ],
                                  const SizedBox(height: 18),
                                  FilledButton.icon(
                                    onPressed: () =>
                                        _openInAppMap(latitude, longitude),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: colorScheme.primary,
                                      foregroundColor: colorScheme.onPrimary,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      minimumSize:
                                          const Size(double.infinity, 48),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(Icons.map_outlined),
                                    label: const Text(
                                      'View Emergency Location',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  const Row(
                                    children: [
                                      Icon(Icons.location_off,
                                          color: Colors.grey),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Location was unavailable for this alert.',
                                          style: TextStyle(color: Colors.grey),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                        // Cancel Button (only shown to the sender when emergency is ACTIVE)
                        if (_emergency?.status == EmergencyStatus.active &&
                            _currentUserId != null &&
                            _emergency?.userId == _currentUserId) ...[
                          const SizedBox(height: 18),
                          OutlinedButton.icon(
                            onPressed:
                                _isCancelling ? null : _handleCancelEmergency,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.teal.shade800,
                              side: BorderSide(
                                  color: Colors.teal.shade700, width: 1.5),
                              padding:
                                  const EdgeInsets.symmetric(vertical: 14),
                              minimumSize: const Size(double.infinity, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: _isCancelling
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.check_circle_outline),
                            label: Text(
                              _isCancelling
                                  ? 'Cancelling Alert...'
                                  : 'I Am Safe — Cancel Emergency',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
      ),
    );
  }

  Widget _buildStatusBanner(BuildContext context, EmergencyStatus? status) {
    final isCancelled = status == EmergencyStatus.cancelled;
    final isResolved = status == EmergencyStatus.resolved;

    Color bgColor;
    Color textColor;
    IconData iconData;
    String statusTitle;
    String statusSub;

    if (isCancelled) {
      bgColor = Colors.grey.shade200;
      textColor = Colors.grey.shade800;
      iconData = Icons.cancel_outlined;
      statusTitle = 'EMERGENCY CANCELLED';
      statusSub = 'The sender has cancelled this emergency.';
    } else if (isResolved) {
      bgColor = Colors.green.shade100;
      textColor = Colors.green.shade900;
      iconData = Icons.check_circle_outline;
      statusTitle = 'EMERGENCY RESOLVED';
      statusSub = 'This emergency has been safely resolved.';
    } else {
      bgColor = Colors.red.shade100;
      textColor = Colors.red.shade900;
      iconData = Icons.warning_amber_rounded;
      statusTitle = 'ACTIVE EMERGENCY';
      statusSub = 'Immediate attention or assistance requested!';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCancelled || isResolved ? Colors.transparent : Colors.red,
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Icon(iconData, color: textColor, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusTitle,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  statusSub,
                  style: TextStyle(
                    color: textColor.withAlpha(230),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    bool isMonospace = false,
    bool canCopy = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey.shade600),
        const SizedBox(width: 8),
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: Colors.grey.shade700,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontFamily: isMonospace ? 'monospace' : null,
            ),
          ),
        ),
        if (canCopy)
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Copied ID to clipboard'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.0),
              child: Icon(Icons.copy, size: 16, color: Colors.grey),
            ),
          ),
      ],
    );
  }
}
