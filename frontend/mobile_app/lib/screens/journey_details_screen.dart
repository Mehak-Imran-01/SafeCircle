import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../models/journey.dart';
import '../services/auth_service.dart';
import '../services/journey_service.dart';
import '../services/token_storage.dart';
import '../widgets/journey_status_banner.dart';
import '../widgets/safe_circle_map_view.dart';
import 'journey_map_screen.dart';

/// Read/action details screen for a specific Safe Journey, including
/// when opened by a trusted contact tapping a journey FCM notification.
class JourneyDetailsScreen extends StatefulWidget {
  final String journeyId;
  final String? initialSenderName;
  final String? initialDestination;
  final String? currentUserId;
  final JourneyService? journeyService;
  final TokenStorage? tokenStorage;
  final TileProvider? mapTileProvider;

  const JourneyDetailsScreen({
    super.key,
    required this.journeyId,
    this.initialSenderName,
    this.initialDestination,
    this.currentUserId,
    this.journeyService,
    this.tokenStorage,
    this.mapTileProvider,
  });

  @override
  State<JourneyDetailsScreen> createState() => _JourneyDetailsScreenState();
}

class _JourneyDetailsScreenState extends State<JourneyDetailsScreen> {
  late final JourneyService _journeyService;
  late final TokenStorage _tokenStorage;

  Journey? _journey;
  String? _currentUserId;
  bool _isLoading = true;
  bool _isUpdating = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _journeyService = widget.journeyService ?? JourneyService();
    _tokenStorage = widget.tokenStorage ?? const TokenStorage();
    _currentUserId = widget.currentUserId;
    _loadJourneyDetails();
  }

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
      // Ignore non-JWT tokens in unit tests
    }
    return null;
  }

  Future<void> _loadJourneyDetails() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        setState(() {
          _errorMessage =
              'Authentication required. Please log into SafeCircle.';
          _isLoading = false;
        });
        return;
      }

      final resolvedUserId =
          widget.currentUserId ?? _extractUserIdFromToken(token);
      final details = await _journeyService.getJourneyDetails(
        token: token,
        journeyId: widget.journeyId,
      );

      if (!mounted) return;
      setState(() {
        _currentUserId = resolvedUserId;
        _journey = details;
        _isLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load journey details. Please try again.';
        _isLoading = false;
      });
    }
  }

  Future<void> _handleOwnerAction({required bool complete}) async {
    setState(() => _isUpdating = true);
    try {
      final token = await _tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Authentication required. Please log in.');
      }

      final updated = complete
          ? await _journeyService.completeJourney(
              token: token,
              journeyId: widget.journeyId,
            )
          : await _journeyService.cancelJourney(
              token: token,
              journeyId: widget.journeyId,
            );

      if (!mounted) return;
      setState(() {
        _journey = updated;
        _isUpdating = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            complete
                ? 'Safe arrival confirmed! Trusted contacts have been notified.'
                : 'Journey cancelled.',
          ),
          backgroundColor: complete ? Colors.teal : Colors.blueGrey.shade700,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isUpdating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red.shade800),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update journey: $e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    }
  }

  void _openInAppMap(Journey journey) {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final senderName =
        _journey?.senderName ?? widget.initialSenderName ?? 'SafeCircle Contact';
    final destination =
        _journey?.destination ?? widget.initialDestination ?? 'Destination';
    final isOwner = _journey != null &&
        _currentUserId != null &&
        _journey!.userId == _currentUserId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Journey Details'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh journey',
            onPressed: _isLoading ? null : _loadJourneyDetails,
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading && _journey == null
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null && _journey == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline,
                              size: 56, color: colorScheme.error),
                          const SizedBox(height: 12),
                          Text(
                            'Unable to Load Journey',
                            style: theme.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          Text(_errorMessage!, textAlign: TextAlign.center),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: _loadJourneyDetails,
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
                        JourneyStatusBanner(status: _journey!.status),
                        const SizedBox(height: 16),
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
                                  senderName,
                                  style: theme.textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 12),
                                _detailRow(
                                  Icons.place_outlined,
                                  'Destination',
                                  destination,
                                ),
                                const SizedBox(height: 8),
                                _detailRow(
                                  Icons.schedule,
                                  'Expected Arrival',
                                  formatJourneyDateTime(
                                      _journey!.expectedArrivalTime),
                                ),
                                const SizedBox(height: 8),
                                _detailRow(
                                  Icons.play_circle_outline,
                                  'Started At',
                                  formatJourneyDateTime(_journey!.startedAt),
                                ),
                                if (_journey!.completedAt != null) ...[
                                  const SizedBox(height: 8),
                                  _detailRow(
                                    Icons.check_circle_outline,
                                    'Completed At',
                                    formatJourneyDateTime(
                                        _journey!.completedAt!),
                                  ),
                                ],
                                if (isValidMapCoordinate(
                                  _journey!.destinationLatitude,
                                  _journey!.destinationLongitude,
                                )) ...[
                                  const SizedBox(height: 14),
                                  FilledButton.icon(
                                    onPressed: () => _openInAppMap(_journey!),
                                    icon: const Icon(Icons.map_outlined),
                                    label: const Text('View Destination on Map'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (isOwner && _journey!.isOngoing) ...[
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: _isUpdating
                                ? null
                                : () => _handleOwnerAction(complete: true),
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.teal,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text(
                              'I Am Safe',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _isUpdating
                                ? null
                                : () => _handleOwnerAction(complete: false),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            icon: const Icon(Icons.cancel_outlined),
                            label: const Text('Cancel Journey'),
                          ),
                        ],
                      ],
                    ),
                  ),
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey.shade600),
        const SizedBox(width: 8),
        SizedBox(
          width: 118,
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
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
