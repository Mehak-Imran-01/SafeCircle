import 'package:flutter/material.dart';

import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/location_card.dart';

/// Dedicated My Location screen displaying GPS coordinates, accuracy,
/// permission diagnostics, and manual refresh controls.
class LocationScreen extends StatelessWidget {
  final LocationService locationService;

  const LocationScreen({
    super.key,
    this.locationService = const LocationService(),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Location'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: SafeCircleTheme.softBlush.withAlpha(150),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: SafeCircleTheme.rosePink.withAlpha(70),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.privacy_tip_outlined,
                      color: SafeCircleTheme.deepPlum,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Your GPS position is shared with trusted contacts only when you trigger an SOS alert or explicitly attach coordinates to a Safe Journey.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: SafeCircleTheme.darkText,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              LocationCard(locationService: locationService),
            ],
          ),
        ),
      ),
    );
  }
}
