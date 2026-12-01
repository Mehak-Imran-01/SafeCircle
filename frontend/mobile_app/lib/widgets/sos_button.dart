import 'dart:async';
import 'package:flutter/material.dart';

import '../models/emergency.dart';
import '../services/auth_service.dart';
import '../services/emergency_service.dart';
import '../services/location_service.dart';
import '../services/token_storage.dart';

/// Deliberate interactive SOS button widget.
///
/// Features:
/// 1. Prominent visual styling tailored for high-stress emergency situations.
/// 2. Deliberate activation: requires a 2-second continuous hold to prevent
///    accidental taps (with an animated filling circular ring).
/// 3. Instant GPS acquisition and backend dispatch.
/// 4. Transforms into an "Active Emergency" alert panel when an emergency is ongoing.
/// 5. Safe emergency cancellation with user confirmation.
class SosButton extends StatefulWidget {
  final Emergency? activeEmergency;
  final EmergencyService emergencyService;
  final LocationService locationService;
  final TokenStorage tokenStorage;
  final ValueChanged<Emergency?> onEmergencyChanged;

  const SosButton({
    super.key,
    required this.activeEmergency,
    required this.emergencyService,
    required this.locationService,
    required this.tokenStorage,
    required this.onEmergencyChanged,
  });

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _holdController;
  bool _isHolding = false;
  bool _isTriggering = false;
  bool _isCancelling = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    // 2-second hold required for deliberate SOS activation
    _holdController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _triggerEmergency();
        }
      });
  }

  @override
  void dispose() {
    _holdController.dispose();
    super.dispose();
  }

  void _onHoldStart() {
    if (_isTriggering || widget.activeEmergency != null) return;
    setState(() {
      _isHolding = true;
      _statusMessage = 'Keep holding to activate SOS...';
    });
    _holdController.forward();
  }

  void _onHoldEnd() {
    if (!_isHolding) return;
    if (_holdController.isAnimating) {
      _holdController.reverse();
      setState(() {
        _isHolding = false;
        _statusMessage = 'Hold cancelled.';
      });
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && !_isHolding && !_isTriggering) {
          setState(() => _statusMessage = null);
        }
      });
    }
  }

  Future<void> _triggerEmergency() async {
    setState(() {
      _isHolding = false;
      _isTriggering = true;
      _statusMessage = 'Acquiring GPS location...';
    });

    try {
      final token = await widget.tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Please log in again to send an emergency alert.');
      }

      // 1. Acquire current location
      final location = await widget.locationService.getCurrentLocation(
        timeLimit: const Duration(seconds: 12),
      );

      if (!mounted) return;
      setState(() => _statusMessage = 'Broadcasting SOS to trusted contacts...');

      // 2. Dispatch to backend
      final emergency = await widget.emergencyService.triggerSOS(
        token: token,
        latitude: location.latitude,
        longitude: location.longitude,
        locationAccuracy: location.accuracy,
        emergencyMessage: 'Immediate SOS triggered! Need assistance.',
      );

      if (!mounted) return;
      widget.onEmergencyChanged(emergency);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🚨 SOS Alert dispatched! Trusted contacts have been notified.'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 5),
        ),
      );
    } on LocationServiceException catch (e) {
      _showErrorDialog('Location Error', e.message);
    } on ApiException catch (e) {
      _showErrorDialog('SOS Dispatch Error', e.message);
    } catch (e) {
      _showErrorDialog('Emergency Alert Failed', 'An unexpected error occurred: $e');
    } finally {
      if (mounted) {
        _holdController.reset();
        setState(() {
          _isTriggering = false;
          _statusMessage = null;
        });
      }
    }
  }

  Future<void> _handleCancelEmergency() async {
    final active = widget.activeEmergency;
    if (active == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Emergency?'),
        content: const Text(
          'Are you safe? Cancelling will deactivate this SOS alert. '
          'Your trusted contacts will know the emergency has ended.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Active'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.teal,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text("Yes, I'm Safe"),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isCancelling = true);

    try {
      final token = await widget.tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Session expired. Please log in again.');
      }

      await widget.emergencyService.cancelEmergency(
        token: token,
        emergencyId: active.id,
      );

      if (!mounted) return;
      widget.onEmergencyChanged(null);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Emergency cancelled. You are marked as safe."),
          backgroundColor: Colors.teal,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      _showErrorDialog('Cancellation Failed', e.message);
    } catch (e) {
      _showErrorDialog('Error', 'Failed to cancel emergency: $e');
    } finally {
      if (mounted) {
        setState(() => _isCancelling = false);
      }
    }
  }

  void _showErrorDialog(String title, String message) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.activeEmergency != null) {
      return _buildActiveEmergencyCard(widget.activeEmergency!);
    }
    return _buildIdleSosButton();
  }

  Widget _buildIdleSosButton() {
    const crimsonColor = Color(0xFFD32F2F);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Holding ring + Button
        GestureDetector(
          onTapDown: (_) => _onHoldStart(),
          onTapUp: (_) => _onHoldEnd(),
          onTapCancel: () => _onHoldEnd(),
          child: AnimatedBuilder(
            animation: _holdController,
            builder: (context, child) {
              final scale = 1.0 + (_holdController.value * 0.08);

              return Transform.scale(
                scale: scale,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Outer progress circle indicator
                    SizedBox(
                      width: 172,
                      height: 172,
                      child: CircularProgressIndicator(
                        value: _isHolding ? _holdController.value : 0.0,
                        strokeWidth: 6,
                        backgroundColor: crimsonColor.withAlpha(40),
                        valueColor: const AlwaysStoppedAnimation<Color>(crimsonColor),
                      ),
                    ),
                    // Inner Circular SOS Button
                    Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        color: crimsonColor,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: crimsonColor.withAlpha(_isHolding ? 180 : 100),
                            blurRadius: _isHolding ? 24 : 14,
                            spreadRadius: _isHolding ? 6 : 2,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Center(
                        child: _isTriggering
                            ? const CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 3,
                              )
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.notification_important,
                                    color: Colors.white,
                                    size: 38,
                                  ),
                                  const SizedBox(height: 4),
                                  const Text(
                                    'SOS',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 2,
                                    ),
                                  ),
                                  Text(
                                    _isHolding ? 'HOLDING...' : 'HOLD 2s',
                                    style: TextStyle(
                                      color: Colors.white.withAlpha(220),
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),

        // Status instruction message
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Text(
            _statusMessage ?? 'Press and hold for 2 seconds to alert trusted contacts',
            key: ValueKey<String>(_statusMessage ?? 'default_hint'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: _statusMessage != null ? FontWeight.bold : FontWeight.normal,
              color: _isHolding ? crimsonColor : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveEmergencyCard(Emergency emergency) {
    const activeRed = Color(0xFFC62828);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEBEE),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: activeRed, width: 2),
        boxShadow: [
          BoxShadow(
            color: activeRed.withAlpha(60),
            blurRadius: 16,
            spreadRadius: 2,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: activeRed,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'EMERGENCY ACTIVE',
                style: TextStyle(
                  color: activeRed,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Your trusted contacts have been alerted with your live location coordinates.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF424242),
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          // Location details pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.location_on, size: 16, color: activeRed),
                const SizedBox(width: 6),
                Text(
                  '${emergency.latitude.toStringAsFixed(4)}°, ${emergency.longitude.toStringAsFixed(4)}°',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Cancel Emergency Button
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isCancelling ? null : _handleCancelEmergency,
              icon: _isCancelling
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline, size: 20),
              label: Text(
                _isCancelling ? 'Cancelling SOS...' : "I AM SAFE — CANCEL SOS",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF00796B),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
