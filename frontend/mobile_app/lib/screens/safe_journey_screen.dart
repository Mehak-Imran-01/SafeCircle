import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../models/journey.dart';
import '../services/auth_service.dart';
import '../services/geocoding_service.dart';
import '../services/journey_service.dart';
import '../services/location_service.dart';
import '../services/token_storage.dart';
import '../widgets/journey_status_banner.dart';
import '../widgets/safe_circle_map_view.dart';
import 'journey_map_screen.dart';
import 'select_destination_screen.dart';

/// Main Safe Journey monitoring screen for entering destination & ETA,
/// monitoring an active/overdue journey, confirming safe arrival,
/// cancelling, and viewing journey history.
class SafeJourneyScreen extends StatefulWidget {
  final JourneyService? journeyService;
  final LocationService? locationService;
  final TokenStorage? tokenStorage;
  final GeocodingService? geocodingService;
  final TileProvider? mapTileProvider;
  final Journey? initialActiveJourney;
  final ValueChanged<Journey?>? onActiveJourneyChanged;
  final bool embedded;

  const SafeJourneyScreen({
    super.key,
    this.journeyService,
    this.locationService,
    this.tokenStorage,
    this.geocodingService,
    this.mapTileProvider,
    this.initialActiveJourney,
    this.onActiveJourneyChanged,
    this.embedded = false,
  });

  @override
  State<SafeJourneyScreen> createState() => _SafeJourneyScreenState();
}

class _SafeJourneyScreenState extends State<SafeJourneyScreen> {
  late final JourneyService _journeyService;
  late final LocationService _locationService;
  late final TokenStorage _tokenStorage;

  final _formKey = GlobalKey<FormState>();
  final _destinationController = TextEditingController();

  DateTime _selectedEta = DateTime.now().add(const Duration(minutes: 30));
  double? _capturedLat;
  double? _capturedLon;
  bool _manualDestinationMode = false;

  Journey? _activeJourney;
  List<Journey> _history = [];
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  Timer? _countdownTimer;
  Timer? _serverSyncTimer;

  @override
  void initState() {
    super.initState();
    _journeyService = widget.journeyService ?? JourneyService();
    _locationService = widget.locationService ?? const LocationService();
    _tokenStorage = widget.tokenStorage ?? const TokenStorage();
    _activeJourney = widget.initialActiveJourney;
    _loadData();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _serverSyncTimer?.cancel();
    _destinationController.dispose();
    super.dispose();
  }

  void _syncTimers() {
    _countdownTimer?.cancel();
    _serverSyncTimer?.cancel();

    if (_activeJourney != null && _activeJourney!.isOngoing) {
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      _serverSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        _refreshActiveOnly();
      });
    }
  }

  Future<void> _refreshActiveOnly() async {
    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) return;
      final active = await _journeyService.getActiveJourney(token);
      if (!mounted) return;
      if (active?.status != _activeJourney?.status ||
          active?.id != _activeJourney?.id) {
        setState(() => _activeJourney = active);
        widget.onActiveJourneyChanged?.call(active);
        _syncTimers();
      }
    } catch (_) {
      // Background refresh failure should not disrupt UI
    }
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Authentication required. Please log in.');
      }

      final active = await _journeyService.getActiveJourney(token);
      final history = await _journeyService.listJourneys(token);

      if (!mounted) return;
      setState(() {
        _activeJourney = active;
        _history = history;
        _isLoading = false;
      });
      widget.onActiveJourneyChanged?.call(active);
      _syncTimers();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load journey status: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _pickEtaDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedEta.isAfter(now) ? _selectedEta : now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 30)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedEta = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _selectedEta.hour,
        _selectedEta.minute,
      );
    });
  }

  Future<void> _pickEtaTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_selectedEta),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedEta = DateTime(
        _selectedEta.year,
        _selectedEta.month,
        _selectedEta.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  void _applyQuickEtaOffset(Duration offset) {
    setState(() {
      _selectedEta = DateTime.now().add(offset);
    });
  }

  Future<void> _openDestinationPicker() async {
    final result = await Navigator.of(context).push<SelectDestinationResult>(
      MaterialPageRoute(
        builder: (_) => SelectDestinationScreen(
          initialName: _destinationController.text.trim(),
          initialLatitude: _capturedLat,
          initialLongitude: _capturedLon,
          geocodingService: widget.geocodingService,
          locationService: _locationService,
          tileProvider: widget.mapTileProvider,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _destinationController.text = result.name;
      _capturedLat = result.latitude;
      _capturedLon = result.longitude;
      _manualDestinationMode = false;
    });
  }

  void _openActiveJourneyMap(Journey journey) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => JourneyMapScreen(
          destinationName: journey.destination,
          latitude: journey.destinationLatitude,
          longitude: journey.destinationLongitude,
          status: journey.status,
          expectedArrivalTime: journey.expectedArrivalTime,
          senderName: journey.senderName,
          tileProvider: widget.mapTileProvider,
        ),
      ),
    );
  }

  Future<void> _handleStartJourney() async {
    if (!_formKey.currentState!.validate()) return;

    if (!_selectedEta.toUtc().isAfter(DateTime.now().toUtc())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
              'Please choose an expected arrival time in the future.'),
          backgroundColor: Colors.red.shade800,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Authentication required. Please log in.');
      }

      final created = await _journeyService.startJourney(
        token: token,
        destination: _destinationController.text.trim(),
        expectedArrivalTime: _selectedEta,
        destinationLatitude: _capturedLat,
        destinationLongitude: _capturedLon,
      );

      final history = await _journeyService.listJourneys(token);

      if (!mounted) return;
      setState(() {
        _activeJourney = created;
        _history = history;
        _destinationController.clear();
        _capturedLat = null;
        _capturedLon = null;
        _manualDestinationMode = false;
        _isSubmitting = false;
      });
      widget.onActiveJourneyChanged?.call(created);
      _syncTimers();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Safe Journey started! Your trusted contacts have been notified.',
          ),
          backgroundColor: Colors.deepPurple,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red.shade800),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to start journey: $e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    }
  }

  Future<void> _handleCompleteJourney() async {
    final active = _activeJourney;
    if (active == null) return;

    setState(() => _isSubmitting = true);
    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Authentication required. Please log in.');
      }

      await _journeyService.completeJourney(
        token: token,
        journeyId: active.id,
      );
      final history = await _journeyService.listJourneys(token);

      if (!mounted) return;
      setState(() {
        _activeJourney = null;
        _history = history;
        _isSubmitting = false;
      });
      widget.onActiveJourneyChanged?.call(null);
      _syncTimers();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Safe arrival confirmed! Trusted contacts notified.'),
          backgroundColor: Colors.teal,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red.shade800),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to confirm arrival: $e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    }
  }

  Future<void> _handleCancelJourney() async {
    final active = _activeJourney;
    if (active == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Journey?'),
        content: const Text(
          'Cancelling will end active monitoring for this journey and notify your trusted contacts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Monitoring'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel Journey'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isSubmitting = true);
    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Authentication required. Please log in.');
      }

      await _journeyService.cancelJourney(
        token: token,
        journeyId: active.id,
      );
      final history = await _journeyService.listJourneys(token);

      if (!mounted) return;
      setState(() {
        _activeJourney = null;
        _history = history;
        _isSubmitting = false;
      });
      widget.onActiveJourneyChanged?.call(null);
      _syncTimers();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Journey cancelled. Trusted contacts notified.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red.shade800),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to cancel journey: $e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final body = SafeArea(
      top: !widget.embedded,
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_errorMessage != null) ...[
                      MaterialBanner(
                        content: Text(_errorMessage!),
                        actions: [
                          TextButton(
                            onPressed: _loadData,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_activeJourney != null && _activeJourney!.isOngoing)
                      _buildActiveJourneyCard(_activeJourney!, theme, colorScheme)
                    else
                      _buildStartJourneyCard(theme, colorScheme),
                    const SizedBox(height: 24),
                    _buildHistorySection(theme, colorScheme),
                  ],
                ),
              ),
            ),
    );

    if (widget.embedded) {
      return Column(
        children: [
          AppBar(
            automaticallyImplyLeading: false,
            title: const Text('Safe Journey'),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
                onPressed: _isLoading ? null : _loadData,
              ),
            ],
          ),
          Expanded(child: body),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Safe Journey'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadData,
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildStartJourneyCard(ThemeData theme, ColorScheme colorScheme) {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    'Start a Safe Journey',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Share your destination and expected arrival time with your trusted contacts.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _destinationController,
                readOnly: !_manualDestinationMode,
                onTap: !_manualDestinationMode ? _openDestinationPicker : null,
                decoration: InputDecoration(
                  labelText: 'Destination *',
                  hintText: _manualDestinationMode
                      ? 'e.g., Home, Central Station, Office'
                      : 'Tap to select destination on map',
                  prefixIcon: const Icon(Icons.place_outlined),
                  suffixIcon: IconButton(
                    tooltip: 'Select on Map',
                    icon: const Icon(Icons.map_outlined),
                    onPressed: _openDestinationPicker,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                textInputAction: TextInputAction.done,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please select or enter a destination.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Text(
                'Expected Arrival Time (ETA)',
                style: theme.textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('+15 min'),
                    onPressed: () =>
                        _applyQuickEtaOffset(const Duration(minutes: 15)),
                  ),
                  ActionChip(
                    label: const Text('+30 min'),
                    onPressed: () =>
                        _applyQuickEtaOffset(const Duration(minutes: 30)),
                  ),
                  ActionChip(
                    label: const Text('+1 hour'),
                    onPressed: () =>
                        _applyQuickEtaOffset(const Duration(hours: 1)),
                  ),
                  ActionChip(
                    label: const Text('+2 hours'),
                    onPressed: () =>
                        _applyQuickEtaOffset(const Duration(hours: 2)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickEtaDate,
                      icon: const Icon(Icons.calendar_today, size: 16),
                      label: Text(
                        '${_selectedEta.year}-${_selectedEta.month.toString().padLeft(2, '0')}-${_selectedEta.day.toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickEtaTime,
                      icon: const Icon(Icons.access_time, size: 16),
                      label: Text(
                        '${_selectedEta.hour.toString().padLeft(2, '0')}:${_selectedEta.minute.toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (isValidMapCoordinate(_capturedLat, _capturedLon))
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Chip(
                      avatar: Icon(
                        Icons.pin_drop_outlined,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                      label: const Text(
                        'Destination pinned on map',
                        style: TextStyle(fontSize: 12),
                      ),
                      deleteIcon: const Icon(Icons.close, size: 16),
                      deleteButtonTooltipMessage: 'Clear map location',
                      onDeleted: () => setState(() {
                        _capturedLat = null;
                        _capturedLon = null;
                      }),
                    ),
                    TextButton.icon(
                      onPressed: _openDestinationPicker,
                      icon: const Icon(Icons.edit_location_alt_outlined, size: 16),
                      label: const Text(
                        'Adjust on Map',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: _openDestinationPicker,
                      icon: const Icon(Icons.map_outlined, size: 16),
                      label: const Text(
                        'Select on Map',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _manualDestinationMode = !_manualDestinationMode;
                      }),
                      child: Text(
                        _manualDestinationMode
                            ? 'Use Map Picker on Tap'
                            : 'Type Destination Manually',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _isSubmitting ? null : _handleStartJourney,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: Text(
                  _isSubmitting ? 'Starting Journey...' : 'Start Journey',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveJourneyCard(
    Journey journey,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final countdownText =
        formatRemainingOrOverdue(journey.expectedArrivalTime);
    final isOverdue = journey.isOverdue ||
        journey.expectedArrivalTime.isBefore(DateTime.now().toUtc());

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            JourneyStatusBanner(status: journey.status),
            const SizedBox(height: 16),
            Text(
              journey.destination,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isOverdue
                    ? Colors.red.shade50
                    : colorScheme.primaryContainer.withAlpha(110),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    isOverdue ? Icons.timer_off_outlined : Icons.timer_outlined,
                    color: isOverdue ? Colors.red.shade800 : colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    countdownText,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: isOverdue
                          ? Colors.red.shade900
                          : colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'ETA: ${formatJourneyDateTime(journey.expectedArrivalTime)}',
              style: theme.textTheme.bodyMedium,
            ),
            Text(
              'Started: ${formatJourneyDateTime(journey.startedAt)}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            if (isValidMapCoordinate(
              journey.destinationLatitude,
              journey.destinationLongitude,
            )) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _openActiveJourneyMap(journey),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.map_outlined),
                label: const Text('View Destination on Map'),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _isSubmitting ? null : _handleCompleteJourney,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: const Text(
                'I Am Safe',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _isSubmitting ? null : _handleCancelJourney,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancel Journey'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistorySection(ThemeData theme, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Journey History',
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        if (_history.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(
                'No past journeys recorded yet.',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else
          ..._history.map((journey) {
            final statusColor = _statusBadgeColor(journey.status);
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: Icon(Icons.route, color: statusColor),
                title: Text(
                  journey.destination,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'ETA: ${formatJourneyDateTime(journey.expectedArrivalTime)}',
                ),
                trailing: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    journey.status.toBackendString(),
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Color _statusBadgeColor(JourneyStatus status) {
    switch (status) {
      case JourneyStatus.completed:
        return Colors.teal.shade700;
      case JourneyStatus.overdue:
        return Colors.red.shade700;
      case JourneyStatus.cancelled:
        return Colors.grey.shade700;
      case JourneyStatus.active:
        return Colors.deepPurple;
    }
  }
}
