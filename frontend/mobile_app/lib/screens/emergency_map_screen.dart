import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/emergency.dart';
import '../services/geocoding_service.dart';
import '../theme/app_theme.dart';
import '../widgets/journey_status_banner.dart';
import '../widgets/safe_circle_map_view.dart';

/// In-app interactive map screen displaying the exact stored location of an SOS
/// emergency for trusted contacts or the sender.
class EmergencyMapScreen extends StatefulWidget {
  final double? latitude;
  final double? longitude;
  final double? locationAccuracy;
  final String senderName;
  final EmergencyStatus? status;
  final DateTime? timestamp;
  final GeocodingService? geocodingService;
  final TileProvider? tileProvider;

  const EmergencyMapScreen({
    super.key,
    required this.latitude,
    required this.longitude,
    this.locationAccuracy,
    required this.senderName,
    this.status,
    this.timestamp,
    this.geocodingService,
    this.tileProvider,
  });

  @override
  State<EmergencyMapScreen> createState() => _EmergencyMapScreenState();
}

class _EmergencyMapScreenState extends State<EmergencyMapScreen> {
  final MapController _mapController = MapController();
  late final GeocodingService _geocodingService;

  String? _resolvedAddress;
  bool _isResolvingAddress = false;

  bool get _hasValidLocation =>
      isValidMapCoordinate(widget.latitude, widget.longitude);

  @override
  void initState() {
    super.initState();
    _geocodingService = widget.geocodingService ?? NominatimGeocodingService();
    if (_hasValidLocation) {
      _resolveAddress();
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _resolveAddress() async {
    setState(() => _isResolvingAddress = true);
    final address = await _geocodingService.reverseGeocode(
      widget.latitude!,
      widget.longitude!,
    );
    if (!mounted) return;
    setState(() {
      _resolvedAddress = address;
      _isResolvingAddress = false;
    });
  }

  void _recenterMap() {
    if (!_hasValidLocation) return;
    _mapController.move(LatLng(widget.latitude!, widget.longitude!), 15.5);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCancelled = widget.status == EmergencyStatus.cancelled;
    final isResolved = widget.status == EmergencyStatus.resolved;
    final markerColor = isCancelled
        ? SafeCircleTheme.mutedGrey
        : isResolved
            ? SafeCircleTheme.safeTeal
            : SafeCircleTheme.sosCrimson;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Emergency Location'),
      ),
      body: !_hasValidLocation
          ? _buildUnavailableState(theme)
          : Stack(
              children: [
                SafeCircleMapView(
                  mapController: _mapController,
                  center: LatLng(widget.latitude!, widget.longitude!),
                  initialZoom: 15.5,
                  tileProvider: widget.tileProvider,
                  onRecenter: _recenterMap,
                  recenterIcon: Icons.center_focus_strong,
                  recenterTooltip: 'Center on emergency marker',
                  controlsPadding: const EdgeInsets.only(right: 14, bottom: 168),
                  circles: [
                    if (widget.locationAccuracy != null &&
                        widget.locationAccuracy! > 0)
                      CircleMarker(
                        point: LatLng(widget.latitude!, widget.longitude!),
                        radius: widget.locationAccuracy!.clamp(10.0, 250.0),
                        useRadiusInMeter: true,
                        color: markerColor.withAlpha(35),
                        borderColor: markerColor.withAlpha(130),
                        borderStrokeWidth: 1.5,
                      ),
                  ],
                  markers: [
                    Marker(
                      point: LatLng(widget.latitude!, widget.longitude!),
                      width: 64,
                      height: 64,
                      alignment: Alignment.topCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: markerColor,
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: Colors.white, width: 2.5),
                              boxShadow: [
                                BoxShadow(
                                  color: markerColor.withAlpha(120),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.sos_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                          Icon(
                            Icons.arrow_drop_down,
                            color: markerColor,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 18,
                  child: SafeArea(
                    top: false,
                    child: _buildLocationInfoCard(theme, markerColor),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildLocationInfoCard(ThemeData theme, Color statusColor) {
    final statusLabel = widget.status == EmergencyStatus.cancelled
        ? 'CANCELLED'
        : widget.status == EmergencyStatus.resolved
            ? 'RESOLVED'
            : 'ACTIVE SOS';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SafeCircleTheme.cardBorder),
        boxShadow: [
          BoxShadow(
            color: SafeCircleTheme.deepPlum.withAlpha(24),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: statusColor.withAlpha(28),
                child: Icon(Icons.location_on, color: statusColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.senderName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: SafeCircleTheme.darkText,
                      ),
                    ),
                    if (widget.timestamp != null)
                      Text(
                        'Triggered ${formatJourneyDateTime(widget.timestamp!)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: SafeCircleTheme.mutedGrey,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withAlpha(26),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.place_outlined,
                size: 18,
                color: SafeCircleTheme.deepPlum,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _isResolvingAddress
                    ? const Row(
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Resolving location address...',
                            style: TextStyle(
                              color: SafeCircleTheme.mutedGrey,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      )
                    : Text(
                        _resolvedAddress ??
                            'Recorded emergency location (${widget.latitude!.toStringAsFixed(4)}, ${widget.longitude!.toStringAsFixed(4)})',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: SafeCircleTheme.darkText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ],
          ),
          if (widget.locationAccuracy != null &&
              widget.locationAccuracy! > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Estimated GPS accuracy: ±${widget.locationAccuracy!.toStringAsFixed(0)} m',
              style: theme.textTheme.bodySmall?.copyWith(
                color: SafeCircleTheme.mutedGrey,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUnavailableState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: SafeCircleTheme.cardBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: SafeCircleTheme.softBlush,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.location_off_outlined,
                  size: 36,
                  color: SafeCircleTheme.deepPlum,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Emergency Location Unavailable',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: SafeCircleTheme.darkText,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'No valid location coordinates were recorded for this emergency alert.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: SafeCircleTheme.mutedGrey,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Back to Details'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
