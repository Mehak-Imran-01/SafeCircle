/// Represents a geographic location captured by the device.
class UserLocation {
  final double latitude;
  final double longitude;
  final double accuracy;
  final DateTime timestamp;

  const UserLocation({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.timestamp,
  });

  @override
  String toString() =>
      'UserLocation(lat: $latitude, lon: $longitude, acc: ${accuracy}m, time: $timestamp)';
}
