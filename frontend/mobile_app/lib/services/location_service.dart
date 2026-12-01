import 'dart:async';
import 'package:geolocator/geolocator.dart';
import '../models/user_location.dart';

/// Categories of location failures for clear UI feedback.
enum LocationErrorType {
  serviceDisabled,
  permissionDenied,
  permissionPermanentlyDenied,
  timeout,
  unknown,
}

/// Custom exception thrown by [LocationService] for predictable error handling.
class LocationServiceException implements Exception {
  final LocationErrorType type;
  final String message;

  const LocationServiceException(this.type, this.message);

  @override
  String toString() => message;
}

/// Service that encapsulates GPS checking, permission negotiation,
/// and location retrieval.
class LocationService {
  const LocationService();

  /// Checks whether GPS or location services are enabled on the device.
  Future<bool> isLocationServiceEnabled() async {
    return await Geolocator.isLocationServiceEnabled();
  }

  /// Checks current location permission state.
  Future<LocationPermission> checkPermission() async {
    return await Geolocator.checkPermission();
  }

  /// Requests location permission from the user.
  Future<LocationPermission> requestPermission() async {
    return await Geolocator.requestPermission();
  }

  /// Opens the device settings page for the app to allow manual permission changes.
  Future<bool> openAppSettings() async {
    return await Geolocator.openAppSettings();
  }

  /// Opens the device location settings page so the user can turn on GPS.
  Future<bool> openLocationSettings() async {
    return await Geolocator.openLocationSettings();
  }

  /// Fetches the current location with permissions check and timeout handling.
  ///
  /// Throws [LocationServiceException] with specific [LocationErrorType]
  /// if services are disabled, permissions denied, or a timeout occurs.
  Future<UserLocation> getCurrentLocation({
    Duration timeLimit = const Duration(seconds: 15),
  }) async {
    // 1. Verify if location services are enabled on the device
    final serviceEnabled = await isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationServiceException(
        LocationErrorType.serviceDisabled,
        'Location services (GPS) are disabled on your device. Please enable GPS to retrieve your coordinates.',
      );
    }

    // 2. Check and request permissions if needed
    var permission = await checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await requestPermission();
      if (permission == LocationPermission.denied) {
        throw const LocationServiceException(
          LocationErrorType.permissionDenied,
          'Location permission was denied. SafeCircle requires location access to pinpoint your position during an emergency.',
        );
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationServiceException(
        LocationErrorType.permissionPermanentlyDenied,
        'Location permissions are permanently denied. Please grant location access from your device app settings.',
      );
    }

    // 3. Acquire current location
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
        ),
      );

      return UserLocation(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        timestamp: position.timestamp,
      );
    } on TimeoutException {
      throw const LocationServiceException(
        LocationErrorType.timeout,
        'GPS request timed out. Please check your signal and GPS connection, then try again.',
      );
    } catch (e) {
      throw LocationServiceException(
        LocationErrorType.unknown,
        'Failed to obtain location: $e',
      );
    }
  }
}
