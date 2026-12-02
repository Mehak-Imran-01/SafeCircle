import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/journey.dart';
import '../theme/app_theme.dart';
import '../widgets/journey_status_banner.dart';
import '../widgets/safe_circle_map_view.dart';

/// In-app read-only map displaying a Safe Journey's selected destination.
class JourneyMapScreen extends StatefulWidget {
  final String destinationName;
  final double? latitude;
  final double? longitude;
  final JourneyStatus? status;
  final DateTime? expectedArrivalTime;
  final String? senderName;
  final TileProvider? tileProvider;

  const JourneyMapScreen({
    super.key,
    required this.destinationName,
    required this.latitude,
    required this.longitude,
    this.status,
    this.expectedArrivalTime,
    this.senderName,
    this.tileProvider,
  });

  @override
  State<JourneyMapScreen> createState() => _JourneyMapScreenState();
}

class _JourneyMapScreenState extends State<JourneyMapScreen> {
  final MapController _mapController = MapController();

  bool get _hasValidLocation =>
      isValidMapCoordinate(widget.latitude, widget.longitude);

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Journey Destination'),
      ),
      body: !_hasValidLocation
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.location_off_outlined,
                      size: 48,
                      color: SafeCircleTheme.mutedGrey,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Destination Coordinates Unavailable',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'This journey only includes a destination label: ${widget.destinationName}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: SafeCircleTheme.mutedGrey,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Stack(
              children: [
                SafeCircleMapView(
                  mapController: _mapController,
                  center: LatLng(widget.latitude!, widget.longitude!),
                  initialZoom: 15.0,
                  tileProvider: widget.tileProvider,
                  onRecenter: () => _mapController.move(
                    LatLng(widget.latitude!, widget.longitude!),
                    15.0,
                  ),
                  recenterIcon: Icons.center_focus_strong,
                  recenterTooltip: 'Center on destination',
                  controlsPadding: const EdgeInsets.only(right: 14, bottom: 148),
                  markers: [
                    Marker(
                      point: LatLng(widget.latitude!, widget.longitude!),
                      width: 56,
                      height: 56,
                      alignment: Alignment.topCenter,
                      child: const Icon(
                        Icons.location_on,
                        color: SafeCircleTheme.deepPlum,
                        size: 44,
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
                    child: Container(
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
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: const BoxDecoration(
                              color: SafeCircleTheme.softBlush,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.flag_rounded,
                              color: SafeCircleTheme.deepPlum,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.senderName != null)
                                  Text(
                                    widget.senderName!,
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: SafeCircleTheme.mutedGrey,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                Text(
                                  widget.destinationName,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: SafeCircleTheme.darkText,
                                  ),
                                ),
                                if (widget.expectedArrivalTime != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'ETA: ${formatJourneyDateTime(widget.expectedArrivalTime!)}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: SafeCircleTheme.mutedGrey,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
