/// Possible status values of an emergency event.
enum EmergencyStatus {
  active,
  cancelled,
  resolved;

  static EmergencyStatus fromString(String value) {
    switch (value.toUpperCase()) {
      case 'ACTIVE':
        return EmergencyStatus.active;
      case 'CANCELLED':
        return EmergencyStatus.cancelled;
      case 'RESOLVED':
        return EmergencyStatus.resolved;
      default:
        return EmergencyStatus.active;
    }
  }

  String toBackendString() {
    switch (this) {
      case EmergencyStatus.active:
        return 'ACTIVE';
      case EmergencyStatus.cancelled:
        return 'CANCELLED';
      case EmergencyStatus.resolved:
        return 'RESOLVED';
    }
  }
}

/// Model representing an SOS emergency event matching the backend
/// EmergencyResponse schema.
class Emergency {
  final String id;
  final String userId;
  final double latitude;
  final double longitude;
  final double? locationAccuracy;
  final EmergencyStatus status;
  final String? emergencyMessage;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? senderName;

  const Emergency({
    required this.id,
    required this.userId,
    required this.latitude,
    required this.longitude,
    this.locationAccuracy,
    required this.status,
    this.emergencyMessage,
    required this.createdAt,
    required this.updatedAt,
    this.senderName,
  });

  factory Emergency.fromJson(Map<String, dynamic> json) {
    return Emergency(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      locationAccuracy: (json['location_accuracy'] as num?)?.toDouble(),
      status: EmergencyStatus.fromString(json['status'] as String),
      emergencyMessage: json['emergency_message'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      senderName: json['sender_name'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'latitude': latitude,
      'longitude': longitude,
      'location_accuracy': locationAccuracy,
      'status': status.toBackendString(),
      'emergency_message': emergencyMessage,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      if (senderName != null) 'sender_name': senderName,
    };
  }

  bool get isActive => status == EmergencyStatus.active;

  @override
  String toString() =>
      'Emergency(id: $id, status: ${status.name}, lat: $latitude, lon: $longitude)';
}
