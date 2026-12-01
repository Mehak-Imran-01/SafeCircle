import 'package:flutter/material.dart';

import '../models/journey.dart';
import '../theme/app_theme.dart';

/// Shared date-time formatter for Safe Journey UI cards.
String formatJourneyDateTime(DateTime dateTime) {
  final local = dateTime.toLocal();
  final y = local.year;
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}

/// Formats a countdown / overdue duration relative to [expectedArrivalTime].
String formatRemainingOrOverdue(DateTime expectedArrivalTime, {DateTime? now}) {
  final diff = expectedArrivalTime.toUtc().difference((now ?? DateTime.now()).toUtc());
  final abs = diff.abs();
  final hours = abs.inHours;
  final minutes = abs.inMinutes.remainder(60);
  final seconds = abs.inSeconds.remainder(60);

  final parts = <String>[];
  if (hours > 0) parts.add('${hours}h');
  if (minutes > 0 || hours > 0) parts.add('${minutes}m');
  parts.add('${seconds}s');
  final formatted = parts.join(' ');

  if (diff.isNegative) {
    return 'Overdue by $formatted';
  }
  return '$formatted remaining';
}

/// Shared status banner displaying a journey's current state.
class JourneyStatusBanner extends StatelessWidget {
  final JourneyStatus status;
  final String? customSubtitle;

  const JourneyStatusBanner({
    super.key,
    required this.status,
    this.customSubtitle,
  });

  @override
  Widget build(BuildContext context) {
    Color bgColor;
    Color borderColor;
    Color textColor;
    IconData iconData;
    String title;
    String subtitle;

    switch (status) {
      case JourneyStatus.overdue:
        bgColor = Colors.red.shade100;
        borderColor = Colors.red.shade600;
        textColor = Colors.red.shade900;
        iconData = Icons.warning_amber_rounded;
        title = 'JOURNEY OVERDUE';
        subtitle = customSubtitle ??
            'Expected arrival time passed without safe arrival confirmation.';
        break;
      case JourneyStatus.completed:
        bgColor = Colors.teal.shade50;
        borderColor = Colors.teal.shade300;
        textColor = Colors.teal.shade900;
        iconData = Icons.check_circle_outline;
        title = 'SAFE ARRIVAL CONFIRMED';
        subtitle = customSubtitle ?? 'Journey completed safely.';
        break;
      case JourneyStatus.cancelled:
        bgColor = Colors.grey.shade200;
        borderColor = Colors.grey.shade400;
        textColor = Colors.grey.shade800;
        iconData = Icons.cancel_outlined;
        title = 'JOURNEY CANCELLED';
        subtitle = customSubtitle ?? 'This journey was cancelled.';
        break;
      case JourneyStatus.active:
        bgColor = SafeCircleTheme.softBlush;
        borderColor = SafeCircleTheme.rosePink.withAlpha(110);
        textColor = SafeCircleTheme.deepPlum;
        iconData = Icons.directions_walk;
        title = 'SAFE JOURNEY ACTIVE';
        subtitle = customSubtitle ??
            'Trusted contacts are aware of your destination and ETA.';
        break;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: 1.5),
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
                  title,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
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
}
