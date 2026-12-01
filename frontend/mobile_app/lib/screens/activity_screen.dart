import 'package:flutter/material.dart';

import '../models/emergency.dart';
import '../models/journey.dart';
import '../services/auth_service.dart';
import '../services/emergency_service.dart';
import '../services/journey_service.dart';
import '../services/token_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/journey_status_banner.dart';
import 'emergency_details_screen.dart';
import 'journey_details_screen.dart';

enum _ActivityFilter { all, emergencies, journeys }

/// Dedicated Emergency & Safe Journey activity history screen.
class ActivityScreen extends StatefulWidget {
  final EmergencyService emergencyService;
  final JourneyService journeyService;
  final TokenStorage tokenStorage;
  final bool embedded;

  const ActivityScreen({
    super.key,
    required this.emergencyService,
    required this.journeyService,
    required this.tokenStorage,
    this.embedded = false,
  });

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  List<Emergency> _emergencies = [];
  List<Journey> _journeys = [];
  _ActivityFilter _filter = _ActivityFilter.all;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadActivity();
  }

  Future<void> _loadActivity() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await widget.tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Authentication required. Please log in.');
      }

      final results = await Future.wait([
        widget.emergencyService.listEmergencies(token),
        widget.journeyService.listJourneys(token),
      ]);

      if (!mounted) return;
      setState(() {
        _emergencies = results[0] as List<Emergency>;
        _journeys = results[1] as List<Journey>;
        _isLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unable to load activity history: $e';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final body = SafeArea(
      top: !widget.embedded,
      child: RefreshIndicator(
        onRefresh: _loadActivity,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SegmentedButton<_ActivityFilter>(
                segments: const [
                  ButtonSegment(
                    value: _ActivityFilter.all,
                    label: Text('All'),
                    icon: Icon(Icons.history, size: 18),
                  ),
                  ButtonSegment(
                    value: _ActivityFilter.emergencies,
                    label: Text('Emergencies'),
                    icon: Icon(Icons.warning_amber_rounded, size: 18),
                  ),
                  ButtonSegment(
                    value: _ActivityFilter.journeys,
                    label: Text('Journeys'),
                    icon: Icon(Icons.directions_walk, size: 18),
                  ),
                ],
                selected: {_filter},
                onSelectionChanged: (selection) {
                  setState(() => _filter = selection.first);
                },
              ),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorMessage != null
                      ? ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
                            EmptyStateView(
                              icon: Icons.cloud_off_outlined,
                              title: 'Could Not Load Activity',
                              message: _errorMessage!,
                              actionLabel: 'Retry',
                              onAction: _loadActivity,
                            ),
                          ],
                        )
                      : _buildTimelineList(theme),
            ),
          ],
        ),
      ),
    );

    if (widget.embedded) {
      return Column(
        children: [
          AppBar(
            automaticallyImplyLeading: false,
            title: const Text('Safety Activity'),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh activity',
                onPressed: _isLoading ? null : _loadActivity,
              ),
            ],
          ),
          Expanded(child: body),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Safety Activity'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh activity',
            onPressed: _isLoading ? null : _loadActivity,
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildTimelineList(ThemeData theme) {
    final items = <_TimelineItem>[];

    if (_filter == _ActivityFilter.all ||
        _filter == _ActivityFilter.emergencies) {
      for (final e in _emergencies) {
        items.add(_TimelineItem(timestamp: e.createdAt, emergency: e));
      }
    }
    if (_filter == _ActivityFilter.all || _filter == _ActivityFilter.journeys) {
      for (final j in _journeys) {
        items.add(_TimelineItem(timestamp: j.createdAt, journey: j));
      }
    }

    items.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    if (items.isEmpty) {
      final isEmergencyOnly = _filter == _ActivityFilter.emergencies;
      final isJourneyOnly = _filter == _ActivityFilter.journeys;
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          EmptyStateView(
            icon: isEmergencyOnly
                ? Icons.shield_outlined
                : isJourneyOnly
                    ? Icons.route_outlined
                    : Icons.history_toggle_off,
            title: isEmergencyOnly
                ? 'No Emergency Alerts'
                : isJourneyOnly
                    ? 'No Safe Journeys Yet'
                    : 'No Activity Recorded Yet',
            message: isEmergencyOnly
                ? 'Your SOS alert history will appear here whenever an emergency is triggered.'
                : isJourneyOnly
                    ? 'Start a Safe Journey from the Journey tab to track your trips here.'
                    : 'Past SOS alerts and Safe Journeys will appear here for quick review.',
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = items[index];
        if (item.emergency != null) {
          return _buildEmergencyTile(item.emergency!, theme);
        }
        return _buildJourneyTile(item.journey!, theme);
      },
    );
  }

  Widget _buildEmergencyTile(Emergency emergency, ThemeData theme) {
    final color = _emergencyColor(emergency.status);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: color.withAlpha(26),
          child: Icon(Icons.sos_rounded, color: color),
        ),
        title: Row(
          children: [
            const Expanded(
              child: Text(
                'SOS Emergency Alert',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            _statusPill(emergency.status.toBackendString(), color),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${formatJourneyDateTime(emergency.createdAt)} • '
            '${emergency.latitude.toStringAsFixed(4)}, ${emergency.longitude.toStringAsFixed(4)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: SafeCircleTheme.mutedGrey,
            ),
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => EmergencyDetailsScreen(
                emergencyId: emergency.id,
                emergencyService: widget.emergencyService,
                tokenStorage: widget.tokenStorage,
              ),
            ),
          );
          _loadActivity();
        },
      ),
    );
  }

  Widget _buildJourneyTile(Journey journey, ThemeData theme) {
    final color = _journeyColor(journey.status);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: color.withAlpha(26),
          child: Icon(Icons.directions_walk, color: color),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                journey.destination,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            _statusPill(journey.status.toBackendString(), color),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Started ${formatJourneyDateTime(journey.startedAt)} • ETA ${formatJourneyDateTime(journey.expectedArrivalTime)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: SafeCircleTheme.mutedGrey,
            ),
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => JourneyDetailsScreen(
                journeyId: journey.id,
                journeyService: widget.journeyService,
                tokenStorage: widget.tokenStorage,
              ),
            ),
          );
          _loadActivity();
        },
      ),
    );
  }

  Widget _statusPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Color _emergencyColor(EmergencyStatus status) {
    switch (status) {
      case EmergencyStatus.active:
        return SafeCircleTheme.sosCrimson;
      case EmergencyStatus.resolved:
        return SafeCircleTheme.safeTeal;
      case EmergencyStatus.cancelled:
        return SafeCircleTheme.mutedGrey;
    }
  }

  Color _journeyColor(JourneyStatus status) {
    switch (status) {
      case JourneyStatus.active:
        return SafeCircleTheme.deepPlum;
      case JourneyStatus.overdue:
        return SafeCircleTheme.sosCrimson;
      case JourneyStatus.completed:
        return SafeCircleTheme.safeTeal;
      case JourneyStatus.cancelled:
        return SafeCircleTheme.mutedGrey;
    }
  }
}

class _TimelineItem {
  final DateTime timestamp;
  final Emergency? emergency;
  final Journey? journey;

  const _TimelineItem({
    required this.timestamp,
    this.emergency,
    this.journey,
  });
}
