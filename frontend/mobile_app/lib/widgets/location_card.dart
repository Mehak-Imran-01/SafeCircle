import 'package:flutter/material.dart';
import '../models/user_location.dart';
import '../services/location_service.dart';

/// Interactive UI card for viewing and fetching current device GPS location.
class LocationCard extends StatefulWidget {
  final LocationService locationService;

  const LocationCard({
    super.key,
    this.locationService = const LocationService(),
  });

  @override
  State<LocationCard> createState() => _LocationCardState();
}

class _LocationCardState extends State<LocationCard> {
  UserLocation? _location;
  bool _isLoading = false;
  String? _errorMessage;
  LocationErrorType? _errorType;

  Future<void> _fetchLocation() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _errorType = null;
    });

    try {
      final location = await widget.locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _location = location;
        _isLoading = false;
      });
    } on LocationServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _errorType = e.type;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'An unexpected error occurred while fetching location: $e';
        _errorType = LocationErrorType.unknown;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colorScheme.outlineVariant.withAlpha(80)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header with Icon
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.my_location,
                    color: colorScheme.onPrimaryContainer,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SafeCircle Location',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'GPS location for emergency assistance',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 28),

            // Content Area: Loading, Error, Data, or Idle Prompt
            if (_isLoading)
              _buildLoadingState(colorScheme, theme)
            else if (_errorMessage != null)
              _buildErrorState(colorScheme, theme)
            else if (_location != null)
              _buildLocationDisplay(_location!, colorScheme, theme)
            else
              _buildIdleState(colorScheme, theme),

            const SizedBox(height: 20),

            // Action Button
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isLoading ? null : _fetchLocation,
                icon: _isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        _location == null ? Icons.gps_fixed : Icons.refresh,
                        size: 20,
                      ),
                label: Text(
                  _isLoading
                      ? 'Acquiring GPS...'
                      : (_location == null ? 'Get Current Location' : 'Refresh Location'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState(ColorScheme colorScheme, ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0),
        child: Column(
          children: [
            CircularProgressIndicator(color: colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              'Connecting to GPS satellites...',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIdleState(ColorScheme colorScheme, ThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withAlpha(120),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: colorScheme.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Tap below to fetch your current GPS coordinates. Location is never accessed in the background.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(ColorScheme colorScheme, ThemeData theme) {
    final isPermissionDenied =
        _errorType == LocationErrorType.permissionPermanentlyDenied;
    final isGpsDisabled = _errorType == LocationErrorType.serviceDisabled;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withAlpha(150),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.error.withAlpha(80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: colorScheme.error, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _errorMessage ?? 'Unable to acquire location.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          if (isPermissionDenied) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => widget.locationService.openAppSettings(),
                icon: const Icon(Icons.settings, size: 16),
                label: const Text('Open App Settings'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  side: BorderSide(color: colorScheme.error),
                ),
              ),
            ),
          ] else if (isGpsDisabled) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => widget.locationService.openLocationSettings(),
                icon: const Icon(Icons.location_on, size: 16),
                label: const Text('Open Location Settings'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  side: BorderSide(color: colorScheme.error),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLocationDisplay(
    UserLocation location,
    ColorScheme colorScheme,
    ThemeData theme,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withAlpha(80),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.primary.withAlpha(60)),
      ),
      child: Column(
        children: [
          _buildCoordinateRow(
            label: 'Latitude',
            value: '${location.latitude.toStringAsFixed(6)}°',
            icon: Icons.north,
            theme: theme,
            colorScheme: colorScheme,
          ),
          const Divider(height: 16),
          _buildCoordinateRow(
            label: 'Longitude',
            value: '${location.longitude.toStringAsFixed(6)}°',
            icon: Icons.east,
            theme: theme,
            colorScheme: colorScheme,
          ),
          const Divider(height: 16),
          _buildCoordinateRow(
            label: 'Accuracy',
            value: '± ${location.accuracy.toStringAsFixed(1)} m',
            icon: Icons.track_changes,
            theme: theme,
            colorScheme: colorScheme,
          ),
        ],
      ),
    );
  }

  Widget _buildCoordinateRow({
    required String label,
    required String value,
    required IconData icon,
    required ThemeData theme,
    required ColorScheme colorScheme,
  }) {
    return Row(
      children: [
        Icon(icon, size: 18, color: colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
            color: colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
