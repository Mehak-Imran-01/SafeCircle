import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../services/geocoding_service.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/safe_circle_map_view.dart';

/// Result returned when the user confirms a destination on [SelectDestinationScreen].
class SelectDestinationResult {
  final String name;
  final double latitude;
  final double longitude;

  const SelectDestinationResult({
    required this.name,
    required this.latitude,
    required this.longitude,
  });
}

/// Interactive in-app OpenStreetMap destination picker for Safe Journey.
class SelectDestinationScreen extends StatefulWidget {
  final String? initialName;
  final double? initialLatitude;
  final double? initialLongitude;
  final GeocodingService? geocodingService;
  final LocationService? locationService;
  final TileProvider? tileProvider;
  final Duration searchDebounce;

  const SelectDestinationScreen({
    super.key,
    this.initialName,
    this.initialLatitude,
    this.initialLongitude,
    this.geocodingService,
    this.locationService,
    this.tileProvider,
    this.searchDebounce = const Duration(milliseconds: 600),
  });

  @override
  State<SelectDestinationScreen> createState() =>
      _SelectDestinationScreenState();
}

class _SelectDestinationScreenState extends State<SelectDestinationScreen> {
  static const LatLng _fallbackCenter = LatLng(37.7749, -122.4194);

  late final GeocodingService _geocodingService;
  late final LocationService _locationService;
  late final MapController _mapController;
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;

  Timer? _debounceTimer;
  int _reverseLookupSeq = 0;

  LatLng? _selectedPoint;
  String? _selectedName;
  String? _selectedSubtitle;

  List<GeocodedPlace> _searchResults = const [];
  bool _isSearching = false;
  bool _isResolvingAddress = false;
  bool _isLocatingUser = false;
  bool _showNoResults = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _geocodingService = widget.geocodingService ?? NominatimGeocodingService();
    _locationService = widget.locationService ?? LocationService();
    _mapController = MapController();
    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();

    if (isValidMapCoordinate(widget.initialLatitude, widget.initialLongitude)) {
      _selectedPoint =
          LatLng(widget.initialLatitude!, widget.initialLongitude!);
      final trimmed = widget.initialName?.trim();
      _selectedName =
          (trimmed != null && trimmed.isNotEmpty) ? trimmed : 'Selected Destination';
    } else {
      _tryInitialCenterOnUser();
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _mapController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _tryInitialCenterOnUser() async {
    try {
      final loc = await _locationService.getCurrentLocation(
        timeLimit: const Duration(seconds: 6),
      );
      if (!mounted || _selectedPoint != null) return;
      _mapController.move(LatLng(loc.latitude, loc.longitude), 14.5);
    } catch (_) {
      // Leave fallback map center if GPS permission or signal is unavailable.
    }
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    final trimmed = query.trim();

    if (trimmed.length < 2) {
      setState(() {
        _searchResults = const [];
        _isSearching = false;
        _showNoResults = false;
        _searchError = null;
      });
      return;
    }

    _debounceTimer = Timer(widget.searchDebounce, () {
      _performSearch(trimmed);
    });
  }

  Future<void> _performSearch(String query) async {
    if (!mounted) return;
    setState(() {
      _isSearching = true;
      _searchError = null;
      _showNoResults = false;
    });

    try {
      final results = await _geocodingService.searchPlaces(query);
      if (!mounted) return;
      setState(() {
        _searchResults = results;
        _isSearching = false;
        _showNoResults = results.isEmpty;
      });
    } on GeocodingException catch (e) {
      if (!mounted) return;
      setState(() {
        _searchResults = const [];
        _isSearching = false;
        _showNoResults = false;
        _searchError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searchResults = const [];
        _isSearching = false;
        _showNoResults = false;
        _searchError = 'Unable to search places right now. Please tap the map instead.';
      });
    }
  }

  void _selectSearchResult(GeocodedPlace place) {
    final point = LatLng(place.latitude, place.longitude);
    _searchFocusNode.unfocus();
    _reverseLookupSeq++;

    setState(() {
      _selectedPoint = point;
      _selectedName =
          place.shortName.isNotEmpty ? place.shortName : place.displayName;
      _selectedSubtitle = place.displayName != _selectedName
          ? place.displayName
          : null;
      _isResolvingAddress = false;
      _searchResults = const [];
      _showNoResults = false;
      _searchError = null;
      _searchController.text = _selectedName!;
    });

    _mapController.move(point, 16.0);
  }

  Future<void> _onMapTap(TapPosition tapPosition, LatLng point) async {
    _searchFocusNode.unfocus();
    final requestSeq = ++_reverseLookupSeq;

    setState(() {
      _selectedPoint = point;
      _selectedName = 'Pinned Location';
      _selectedSubtitle = 'Looking up street address...';
      _isResolvingAddress = true;
      _searchResults = const [];
      _showNoResults = false;
    });

    try {
      final address = await _geocodingService.reverseGeocode(
        point.latitude,
        point.longitude,
      );
      if (!mounted || requestSeq != _reverseLookupSeq) return;
      setState(() {
        _isResolvingAddress = false;
        if (address != null && address.trim().isNotEmpty) {
          _selectedName = _formatShortDestination(address);
          _selectedSubtitle = address != _selectedName ? address : null;
        } else {
          _selectedName = 'Selected Map Pin';
          _selectedSubtitle = 'Custom location selected on map';
        }
      });
    } catch (_) {
      if (!mounted || requestSeq != _reverseLookupSeq) return;
      setState(() {
        _isResolvingAddress = false;
        _selectedName = 'Selected Map Pin';
        _selectedSubtitle =
            'Address lookup unavailable — map coordinates will still be saved';
      });
    }
  }

  Future<void> _useCurrentLocation() async {
    _searchFocusNode.unfocus();
    setState(() {
      _isLocatingUser = true;
    });

    try {
      final loc = await _locationService.getCurrentLocation(
        timeLimit: const Duration(seconds: 10),
      );
      if (!mounted) return;
      final point = LatLng(loc.latitude, loc.longitude);
      _mapController.move(point, 16.0);
      setState(() {
        _isLocatingUser = false;
      });
      await _onMapTap(
        TapPosition(Offset.zero, Offset.zero),
        point,
      );
    } on LocationServiceException catch (e) {
      if (!mounted) return;
      setState(() => _isLocatingUser = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLocatingUser = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not retrieve current location.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _formatShortDestination(String fullAddress) {
    final parts = fullAddress
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'Selected Map Pin';
    final summary = parts.take(3).join(', ');
    return summary.length > 120 ? summary.substring(0, 120) : summary;
  }

  void _confirmSelection() {
    final point = _selectedPoint;
    if (point == null) return;
    final rawName = (_selectedName ?? '').trim();
    final safeName = rawName.isEmpty
        ? 'Selected Map Destination'
        : (rawName.length > 250 ? rawName.substring(0, 250) : rawName);

    Navigator.of(context).pop(
      SelectDestinationResult(
        name: safeName,
        latitude: point.latitude,
        longitude: point.longitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initialCenter = _selectedPoint ?? _fallbackCenter;

    final markers = <Marker>[
      if (_selectedPoint != null)
        Marker(
          point: _selectedPoint!,
          width: 48,
          height: 54,
          alignment: Alignment.topCenter,
          child: const Icon(
            Icons.location_on,
            size: 46,
            color: SafeCircleTheme.deepPlum,
          ),
        ),
    ];

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Select Destination'),
        centerTitle: true,
        actions: [
          TextButton.icon(
            onPressed: _isLocatingUser ? null : _useCurrentLocation,
            icon: _isLocatingUser
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location, size: 18),
            label: const Text('Current'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: SafeCircleMapView(
                    center: initialCenter,
                    initialZoom: _selectedPoint != null ? 15.5 : 13.0,
                    mapController: _mapController,
                    markers: markers,
                    onTap: _onMapTap,
                    tileProvider: widget.tileProvider,
                    recenterIcon: Icons.my_location,
                    recenterTooltip: 'Use current location',
                    onRecenter: _useCurrentLocation,
                  ),
                ),

                // Top search input & dropdown results
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(16),
                        color: Colors.white,
                        child: TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          textInputAction: TextInputAction.search,
                          onChanged: _onSearchChanged,
                          onSubmitted: (val) {
                            _debounceTimer?.cancel();
                            final trimmed = val.trim();
                            if (trimmed.length >= 2) {
                              _performSearch(trimmed);
                            }
                          },
                          decoration: InputDecoration(
                            hintText: 'Search address or place name...',
                            prefixIcon: const Icon(
                              Icons.search,
                              color: SafeCircleTheme.deepPlum,
                            ),
                            suffixIcon: _isSearching
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : _searchController.text.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Clear search',
                                        icon: const Icon(Icons.close),
                                        onPressed: () {
                                          _debounceTimer?.cancel();
                                          _searchController.clear();
                                          setState(() {
                                            _searchResults = const [];
                                            _showNoResults = false;
                                            _searchError = null;
                                          });
                                        },
                                      )
                                    : null,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                      if (_searchError != null) ...[
                        const SizedBox(height: 8),
                        Material(
                          elevation: 3,
                          borderRadius: BorderRadius.circular(12),
                          color: Colors.amber.shade50,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  color: Colors.amber.shade900,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _searchError!,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.amber.shade900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (_showNoResults) ...[
                        const SizedBox(height: 8),
                        Material(
                          elevation: 3,
                          borderRadius: BorderRadius.circular(12),
                          color: Colors.white,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.search_off,
                                  size: 18,
                                  color: SafeCircleTheme.mutedGrey,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'No matching places found. Tap on the map to drop a pin.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: SafeCircleTheme.mutedGrey,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (_searchResults.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Material(
                          elevation: 4,
                          borderRadius: BorderRadius.circular(14),
                          color: Colors.white,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              itemCount: _searchResults.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final place = _searchResults[index];
                                return ListTile(
                                  dense: true,
                                  leading: const Icon(
                                    Icons.place_outlined,
                                    color: SafeCircleTheme.rosePink,
                                  ),
                                  title: Text(
                                    place.shortName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: place.displayName != place.shortName
                                      ? Text(
                                          place.displayName,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12),
                                        )
                                      : null,
                                  onTap: () => _selectSearchResult(place),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Bottom destination confirmation panel
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: SafeCircleTheme.deepPlum.withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, -3),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: SafeCircleTheme.softBlush,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.pin_drop_outlined,
                          color: SafeCircleTheme.deepPlum,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedPoint == null
                                  ? 'Tap the map or search above'
                                  : (_selectedName ?? 'Selected Location'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: SafeCircleTheme.darkText,
                              ),
                            ),
                            if (_isResolvingAddress) ...[
                              const SizedBox(height: 2),
                              const Text(
                                'Looking up readable address...',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SafeCircleTheme.mutedGrey,
                                ),
                              ),
                            ] else if (_selectedSubtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                _selectedSubtitle!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: SafeCircleTheme.mutedGrey,
                                ),
                              ),
                            ] else if (_selectedPoint == null) ...[
                              const SizedBox(height: 2),
                              const Text(
                                'Drop a pin anywhere to choose your Safe Journey destination.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SafeCircleTheme.mutedGrey,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _selectedPoint != null ? _confirmSelection : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: SafeCircleTheme.deepPlum,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text(
                      'Confirm Destination',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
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
}
