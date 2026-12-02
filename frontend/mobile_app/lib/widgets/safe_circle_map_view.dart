import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../theme/app_theme.dart';

/// Replaceable map tile provider configuration.
class SafeCircleMapConfig {
  SafeCircleMapConfig._();

  static const String osmTileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String userAgentPackageName = 'com.safecircle.app';
  static const String attributionLabel = 'OpenStreetMap contributors';
}

/// Validates whether [latitude] and [longitude] represent a usable map point.
bool isValidMapCoordinate(double? latitude, double? longitude) {
  if (latitude == null || longitude == null) return false;
  if (!latitude.isFinite || !longitude.isFinite) return false;
  if (latitude < -90.0 || latitude > 90.0) return false;
  if (longitude < -180.0 || longitude > 180.0) return false;
  if (latitude == 0.0 && longitude == 0.0) return false;
  return true;
}

/// Reusable interactive OpenStreetMap widget built on [FlutterMap] with
/// zoom/recenter controls and required OSM attribution.
class SafeCircleMapView extends StatefulWidget {
  final LatLng center;
  final double initialZoom;
  final MapController? mapController;
  final List<Marker> markers;
  final List<CircleMarker> circles;
  final void Function(TapPosition tapPosition, LatLng point)? onTap;
  final TileProvider? tileProvider;
  final VoidCallback? onRecenter;
  final IconData recenterIcon;
  final String recenterTooltip;
  final EdgeInsets controlsPadding;

  const SafeCircleMapView({
    super.key,
    required this.center,
    this.initialZoom = 15.5,
    this.mapController,
    this.markers = const [],
    this.circles = const [],
    this.onTap,
    this.tileProvider,
    this.onRecenter,
    this.recenterIcon = Icons.my_location,
    this.recenterTooltip = 'Center map',
    this.controlsPadding = const EdgeInsets.only(right: 14, bottom: 16),
  });

  @override
  State<SafeCircleMapView> createState() => _SafeCircleMapViewState();
}

class _SafeCircleMapViewState extends State<SafeCircleMapView> {
  late final MapController _internalController;
  bool _tileLoadError = false;

  MapController get _controller => widget.mapController ?? _internalController;

  @override
  void initState() {
    super.initState();
    _internalController = MapController();
  }

  @override
  void dispose() {
    if (widget.mapController == null) {
      _internalController.dispose();
    }
    super.dispose();
  }

  void _zoomBy(double delta) {
    final camera = _controller.camera;
    final nextZoom = (camera.zoom + delta).clamp(3.0, 18.5);
    _controller.move(camera.center, nextZoom);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: widget.center,
            initialZoom: widget.initialZoom,
            minZoom: 3.0,
            maxZoom: 18.5,
            onTap: widget.onTap,
          ),
          children: [
            TileLayer(
              urlTemplate: SafeCircleMapConfig.osmTileUrlTemplate,
              userAgentPackageName: SafeCircleMapConfig.userAgentPackageName,
              tileProvider: widget.tileProvider,
              errorTileCallback: (tile, error, stackTrace) {
                if (mounted && !_tileLoadError) {
                  setState(() => _tileLoadError = true);
                }
              },
            ),
            if (widget.circles.isNotEmpty) CircleLayer(circles: widget.circles),
            if (widget.markers.isNotEmpty) MarkerLayer(markers: widget.markers),
          ],
        ),
        Positioned(
          left: 10,
          bottom: 8,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '© ${SafeCircleMapConfig.attributionLabel}',
                style: TextStyle(
                  fontSize: 10,
                  color: SafeCircleTheme.darkText.withValues(alpha: 0.8),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
        if (_tileLoadError)
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: Material(
              color: Colors.amber.shade100,
              borderRadius: BorderRadius.circular(12),
              elevation: 2,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.wifi_off,
                        size: 18, color: Colors.amber.shade900),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Map tiles could not load. Marker position remains accurate.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.amber.shade900,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Positioned(
          right: widget.controlsPadding.right,
          bottom: widget.controlsPadding.bottom,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _mapControlButton(
                icon: Icons.add,
                tooltip: 'Zoom in',
                onPressed: () => _zoomBy(1.0),
              ),
              const SizedBox(height: 8),
              _mapControlButton(
                icon: Icons.remove,
                tooltip: 'Zoom out',
                onPressed: () => _zoomBy(-1.0),
              ),
              if (widget.onRecenter != null) ...[
                const SizedBox(height: 8),
                _mapControlButton(
                  icon: widget.recenterIcon,
                  tooltip: widget.recenterTooltip,
                  onPressed: widget.onRecenter!,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _mapControlButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shadowColor: SafeCircleTheme.deepPlum.withAlpha(35),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, color: SafeCircleTheme.deepPlum, size: 22),
          ),
        ),
      ),
    );
  }
}
